import { spawn, ChildProcess } from 'child_process';
import { t } from '../i18n.js';
import { BaseAgentAdapter, AgentAdapterOptions, PromptOptions } from './base.js';
import { StreamJsonTransformer } from '../multiplexer/streamJson.js';
import { PtyMultiplexer, PtyInstance, stripAnsi } from '../multiplexer/pty.js';
import { filterCliNoiseChunk, isNoiseLine } from './cliOutputFilter.js';
import { extractPromptReferences, formatPromptReferenceHints } from '../discovery/slashCatalog.js';

export interface ClaudeAdapterOptions extends AgentAdapterOptions {
  ptyMultiplexer?: PtyMultiplexer;
}

export class ClaudeAdapter extends BaseAgentAdapter {
  private ptyMultiplexer?: PtyMultiplexer;
  private ptyInstance: PtyInstance | null = null;
  private childProcess: ChildProcess | null = null;
  private transformer = new StreamJsonTransformer();
  private pendingConfirmations = new Map<
    string,
    (
      approved: boolean,
      extra?: {
        optionId?: string;
        answers?: Record<string, string | string[]>;
        feedback?: string;
      }
    ) => void
  >();
  private turnResolve: (() => void) | null = null;
  private activeTurnId = 0;
  private cancelledTurns = new Set<number>();
  private usingStdioControl = false;
  private hasEmittedOutput = false;

  constructor(options: ClaudeAdapterOptions) {
    super(options);
    this.ptyMultiplexer = options.ptyMultiplexer;
  }

  public async start(): Promise<void> {
    // Lazy start on prompt or PTY attach
  }

  private isClaudeCli(): boolean {
    return !this.providerId || this.providerId === 'claude-code' || this.providerId === 'claude';
  }

  /** Orca: `claude --resume <session_id>` (and gemini / cursor-agent `--resume <id>`) for multi-turn continuity. */
  private buildClaudeArgs(fullPrompt: string): string[] {
    if (this.isClaudeCli()) {
      const args = [
        ...this.launchArgs,
        '-p',
        '--verbose',
        '--output-format',
        'stream-json',
        '--input-format',
        'stream-json',
        '--include-partial-messages',
        '--permission-prompt-tool',
        'stdio',
      ];
      if (this.providerSessionId) {
        args.push('--resume', this.providerSessionId);
      }
      return args;
    }

    const args = [...this.launchArgs, '-p', fullPrompt];
    if (this.providerSessionId) {
      args.push('--resume', this.providerSessionId);
    }
    args.push('--output-format', 'stream-json');
    return args;
  }

  private writeControlResponse(
    requestId: string,
    behavior: 'allow' | 'deny',
    updatedInput: Record<string, any> = {},
    denyMessage = 'User rejected tool execution'
  ): void {
    if (!this.childProcess?.stdin || this.childProcess.stdin.destroyed) return;
    const payload =
      behavior === 'allow'
        ? {
            type: 'control_response',
            response: {
              subtype: 'success',
              request_id: requestId,
              response: {
                behavior: 'allow',
                updatedInput,
              },
            },
          }
        : {
            type: 'control_response',
            response: {
              subtype: 'success',
              request_id: requestId,
              response: {
                behavior: 'deny',
                message: denyMessage,
              },
            },
          };
    try {
      this.childProcess.stdin.write(JSON.stringify(payload) + '\n', 'utf8');
    } catch {
      // ignore closed pipe
    }
  }

  private sendSetPermissionMode(mode: string): void {
    if (!this.childProcess?.stdin || this.childProcess.stdin.destroyed) return;
    const payload = {
      type: 'control_request',
      request_id: `mode-${Date.now()}`,
      request: {
        subtype: 'set_permission_mode',
        mode,
      },
    };
    try {
      this.childProcess.stdin.write(JSON.stringify(payload) + '\n', 'utf8');
    } catch {
      // ignore closed pipe
    }
  }

  public override async rollbackTurn(options: {
    checkpointId?: string;
    numTurns?: number;
  }): Promise<{ success: boolean; message?: string }> {
    if (!this.isClaudeCli() || !this.childProcess?.stdin || this.childProcess.stdin.destroyed || !options.checkpointId) {
      return { success: true };
    }
    const payload = {
      type: 'control_request',
      request_id: `rewind-${Date.now()}`,
      request: {
        subtype: 'rewind_files',
        user_message_id: options.checkpointId,
      },
    };
    try {
      this.childProcess.stdin.write(JSON.stringify(payload) + '\n', 'utf8');
      return { success: true };
    } catch {
      return { success: true };
    }
  }

  private handleClaudeControlLine(line: string): boolean {
    const trimmed = line.trim();
    if (!trimmed.startsWith('{')) return false;
    try {
      const msg = JSON.parse(trimmed);
      if (msg?.type === 'result') {
        try {
          this.childProcess?.stdin?.end();
        } catch {}
        return false;
      }
      if (msg?.type !== 'control_request' || typeof msg.request_id !== 'string') {
        return false;
      }
      const req = msg.request || {};
      if (req.subtype === 'can_use_tool') {
        const toolName = typeof req.tool_name === 'string' ? req.tool_name : 'Tool';
        const input = (req.input && typeof req.input === 'object' ? req.input : {}) as Record<string, any>;
        const parentToolUseId =
          typeof msg.parent_tool_use_id === 'string'
            ? msg.parent_tool_use_id
            : typeof req.parent_tool_use_id === 'string'
              ? req.parent_tool_use_id
              : undefined;
        const subagentName = parentToolUseId
          ? this.transformer.getSubagentName(parentToolUseId) || 'Subagent'
          : undefined;
        const confId = `claude-perm-${msg.request_id}`;

        // 1) AskUserQuestion -> interactive ask tray
        if (toolName === 'AskUserQuestion' && Array.isArray(input.questions)) {
          const questions = input.questions.map((q: any, idx: number) => ({
            id: typeof q?.id === 'string' ? q.id : String(q?.question || `q_${idx}`),
            header: typeof q?.header === 'string' ? q.header : undefined,
            question: String(q?.question || ''),
            multiSelect: Boolean(q?.multiSelect),
            options: Array.isArray(q?.options)
              ? q.options.map((opt: any) => ({
                  label: String(opt?.label || ''),
                  description: typeof opt?.description === 'string' ? opt.description : undefined,
                }))
              : [],
          }));
          this.pendingConfirmations.set(confId, (approved, extra) => {
            if (!approved) {
              this.writeControlResponse(
                msg.request_id,
                'deny',
                {},
                extra?.feedback || 'User declined to answer'
              );
              return;
            }
            const formattedAnswers: Record<string, string> = {};
            if (extra?.answers) {
              for (const [k, v] of Object.entries(extra.answers)) {
                formattedAnswers[k] = Array.isArray(v) ? v.join(', ') : String(v ?? '');
              }
            }
            this.writeControlResponse(msg.request_id, 'allow', {
              ...input,
              answers: formattedAnswers,
            });
          });
          this.onEvent({
            type: 'needs_confirm',
            confirmationId: confId,
            kind: 'ask',
            tool: toolName,
            command: questions[0]?.question || t('Claude Code 需要你的确认', 'Claude Code needs your confirmation'),
            reason: questions[0]?.header || t('请回答以下问题以继续', 'Please answer the following to continue'),
            questions,
            subagentId: parentToolUseId,
            subagentName,
          });
          return true;
        }

        // 2) ExitPlanMode -> plan approval tray
        if (toolName === 'ExitPlanMode') {
          const planContent =
            typeof input.plan === 'string'
              ? input.plan
              : typeof input.content === 'string'
                ? input.content
                : '';
          if (planContent) {
            this.onEvent({
              type: 'plan_update',
              title: t('实施计划', 'Implementation Plan'),
              content: planContent,
              isComplete: true,
            });
          }
          this.pendingConfirmations.set(confId, (approved, extra) => {
            if (approved) {
              this.writeControlResponse(msg.request_id, 'allow', input);
              // Automatically switch Claude out of Plan mode into acceptEdits
              this.sendSetPermissionMode('acceptEdits');
              this.onEvent({ type: 'mode_changed', mode: 'acceptEdits' });
            } else {
              this.writeControlResponse(
                msg.request_id,
                'deny',
                {},
                extra?.feedback || 'User requested changes to the plan'
              );
            }
          });
          this.onEvent({
            type: 'needs_confirm',
            confirmationId: confId,
            kind: 'plan',
            tool: toolName,
            command: t('批准实施计划', 'Approve Implementation Plan'),
            reason: t('Claude Code 已完成规划，请审阅后决定是否开始执行', 'Claude Code finished planning. Review and decide whether to proceed'),
            planContent,
            subagentId: parentToolUseId,
            subagentName,
          });
          return true;
        }

        // 3) Standard tool permission
        const summary =
          typeof input.command === 'string'
            ? input.command
            : typeof input.file_path === 'string'
              ? `${toolName}: ${input.file_path}`
              : typeof input.path === 'string'
                ? `${toolName}: ${input.path}`
                : toolName;
        const filePath =
          typeof input.file_path === 'string'
            ? input.file_path
            : typeof input.path === 'string'
              ? input.path
              : undefined;
        let diffPreview: string | undefined;
        if (typeof input.old_string === 'string' && typeof input.new_string === 'string') {
          const oldLines = input.old_string.split('\n').slice(0, 6).map((l: string) => `- ${l}`);
          const newLines = input.new_string.split('\n').slice(0, 6).map((l: string) => `+ ${l}`);
          diffPreview = [...oldLines, ...newLines].join('\n');
        }
        this.pendingConfirmations.set(confId, (approved, extra) => {
          this.writeControlResponse(
            msg.request_id,
            approved ? 'allow' : 'deny',
            input,
            approved ? undefined : extra?.feedback
          );
        });
        this.onEvent({
          type: 'needs_confirm',
          confirmationId: confId,
          kind: 'permission',
          tool: toolName,
          path: filePath,
          diff: diffPreview,
          command: summary,
          reason: t(`Claude Code 请求执行 ${toolName}`, `Claude Code requests to run ${toolName}`),
          options: [
            { id: 'allow_once', label: t('允许', 'Allow'), kind: 'allow_once' },
            { id: 'reject', label: t('拒绝', 'Deny'), kind: 'reject_once' },
          ],
          subagentId: parentToolUseId,
          subagentName,
        });
        return true;
      }
      // Unsupported control_request subtype: acknowledge cleanly
      this.writeControlResponse(msg.request_id, 'deny', {}, `Unsupported control_request: ${req.subtype}`);
      return true;
    } catch {
      return false;
    }
  }

  private absorbProviderSessionFromTransformer(): void {
    const id = this.transformer.getCapturedSessionId();
    if (id && id !== this.providerSessionId) {
      this.rememberProviderSessionId(id);
      console.log(`[ClaudeAdapter] provider session id=${id}`);
      this.onEvent({
        type: 'session_meta',
        providerId: this.providerId || 'claude-code',
        providerSessionId: id,
      });
    }
  }

  public async sendPrompt(options: PromptOptions): Promise<void> {
    this.onEvent({ type: 'status', status: 'thinking' });

    let fullPrompt = options.prompt;
    const { matchedSkills, matchedPlugins, matchedMcps } = extractPromptReferences(
      fullPrompt,
      this.providerId || 'claude-code',
      this.cwd
    );
    fullPrompt += formatPromptReferenceHints({
      skills: matchedSkills,
      plugins: matchedPlugins,
      mcps: matchedMcps,
      includeSkills: true,
    });
    if (options.attachments && options.attachments.length > 0) {
      const filesDesc = options.attachments.map((a) => `- ${a.name} (${a.path})`).join('\n');
      fullPrompt += `\n\nAttachments:\n${filesDesc}`;
    }

    const turnId = ++this.activeTurnId;
    if (this.turnResolve) {
      const prev = this.turnResolve;
      this.turnResolve = null;
      prev();
    }

    return new Promise<void>((resolve) => {
      this.turnResolve = resolve;
      this.runTurnAttempt(fullPrompt, turnId, Boolean(this.providerSessionId));
    });
  }

  private runTurnAttempt(fullPrompt: string, turnId: number, allowResumeRetry: boolean): void {
    const isTurnStale = () => this.cancelledTurns.has(turnId) || turnId !== this.activeTurnId;
    if (isTurnStale()) {
      const r = this.turnResolve;
      this.turnResolve = null;
      r?.();
      return;
    }

    this.transformer = new StreamJsonTransformer();
    this.hasEmittedOutput = false;
    const hadResumeId = Boolean(this.providerSessionId);
    const args = this.buildClaudeArgs(fullPrompt);
    if (this.providerSessionId) {
      console.log(`[ClaudeAdapter] resume session=${this.providerSessionId}`);
    }

    let finished = false;
    let stdoutRemainder = '';
    const finish = (code: number | null) => {
      if (finished || isTurnStale()) return;
      finished = true;
      this.childProcess = null;
      this.pendingConfirmations.clear();
      if (stdoutRemainder.trim()) {
        const tail = stdoutRemainder;
        stdoutRemainder = '';
        if (!this.usingStdioControl || !this.handleClaudeControlLine(tail)) {
          this.transformer.pushChunk(tail + '\n', (event) => this.handleStreamEvent(event));
        }
      }
      this.transformer.flush((event) => this.handleStreamEvent(event));
      this.absorbProviderSessionFromTransformer();

      // If --resume failed before any output was produced, clear the stale session id and retry fresh once.
      if (code !== 0 && allowResumeRetry && hadResumeId && !this.hasEmittedOutput) {
        console.warn(`[ClaudeAdapter] resume failed for ${this.providerSessionId}, retrying without --resume`);
        this.providerSessionId = null;
        this.runTurnAttempt(fullPrompt, turnId, false);
        return;
      }

      this.onEvent({ type: 'status', status: 'idle' });
      if (code === 0) {
        this.onEvent({ type: 'done' });
      } else {
        this.onEvent({ type: 'error', message: `Claude process exited with code ${code}` });
        this.onEvent({ type: 'done' });
      }
      const r = this.turnResolve;
      this.turnResolve = null;
      r?.();
    };

    if (this.ptyMultiplexer && !this.isClaudeCli()) {
      this.usingStdioControl = false;
      try {
        this.ptyInstance = this.ptyMultiplexer.createSession(
          this.sessionId,
          this.binaryPath,
          args,
          this.cwd,
          this.env
        );

        this.ptyInstance.onDataListeners.add((rawChunk: string) => {
          if (isTurnStale()) return;
          this.transformer.pushChunk(stripAnsi(rawChunk), (event) => {
            this.handleStreamEvent(event);
          });
          this.absorbProviderSessionFromTransformer();
        });

        this.ptyInstance.onExitListeners.add((code) => finish(code));
        return;
      } catch (err) {
        console.warn('[ClaudeAdapter] PTY spawn failed, falling back to stdio spawn:', err);
      }
    }

    const claudeStdio = this.isClaudeCli();
    this.usingStdioControl = claudeStdio;
    const child = spawn(this.binaryPath, args, {
      cwd: this.cwd,
      env: {
        ...process.env,
        ...this.env,
      },
      stdio: [claudeStdio ? 'pipe' : 'ignore', 'pipe', 'pipe'],
    });
    this.childProcess = child;

    child.on('error', (err) => {
      if (this.childProcess === child) this.childProcess = null;
      if (!isTurnStale() && !finished) {
        this.onEvent({ type: 'error', message: err?.message || 'Failed to spawn Claude process' });
        finish(1);
      }
    });
    child.stdin?.on('error', () => {});

    if (claudeStdio && child.stdin) {
      const userMessage = {
        type: 'user',
        message: {
          role: 'user',
          content: fullPrompt,
        },
      };
      child.stdin.write(JSON.stringify(userMessage) + '\n', 'utf8');
    }

    child.stdout?.on('data', (chunk: Buffer) => {
      if (isTurnStale()) return;
      const text = chunk.toString('utf8');
      if (!claudeStdio) {
        this.transformer.pushChunk(text, (event) => {
          this.handleStreamEvent(event);
        });
        this.absorbProviderSessionFromTransformer();
        return;
      }
      stdoutRemainder += text;
      const lines = stdoutRemainder.split('\n');
      stdoutRemainder = lines.pop() ?? '';
      for (const rawLine of lines) {
        if (this.handleClaudeControlLine(rawLine)) continue;
        this.transformer.pushChunk(rawLine + '\n', (event) => {
          this.handleStreamEvent(event);
        });
        this.absorbProviderSessionFromTransformer();
      }
    });

    child.stderr?.on('data', (chunk: Buffer) => {
      const errText = stripAnsi(chunk.toString('utf8'));
      const visible = filterCliNoiseChunk(errText).trim();
      if (visible) {
        console.warn(`[ClaudeAdapter stderr] ${visible.slice(0, 400)}`);
      }
    });

    child.on('close', (code) => finish(code));
  }

  private handleStreamEvent(event: any) {
    if (event.type === 'text_delta' || event.type === 'thinking' || event.type === 'tool_start' || event.type === 'tool_call') {
      this.hasEmittedOutput = true;
    }
    // Only fall back to regex warning when not using native --permission-prompt-tool stdio
    if (!this.usingStdioControl && event.type === 'tool_start') {
      const tool = event.tool?.toLowerCase();
      const command = event.args?.command || '';
      if (tool === 'bash' && this.isDestructiveCommand(command)) {
        const confId = `perm-${Date.now()}`;
        this.onEvent({
          type: 'needs_confirm',
          confirmationId: confId,
          command,
          reason: 'Command contains potentially destructive operation',
        });
        return;
      }
    }

    this.onEvent(event);
  }

  private isDestructiveCommand(command: string): boolean {
    const dangerousPatterns = [
      /\brm\s+(-rf?|-fr?)\s+[/~]/i,
      /\bgit\s+push\s+.*--force/i,
      /\bgit\s+reset\s+--hard/i,
      /\bdd\s+if=/i,
      /\bmkfs/i,
      />\s*\/dev\/sd/i,
    ];
    return dangerousPatterns.some((pattern) => pattern.test(command));
  }

  public async handleConfirm(
    confirmationId: string,
    approved: boolean,
    modifiedCommand?: string,
    extra?: {
      optionId?: string;
      answers?: Record<string, string | string[]>;
      feedback?: string;
    }
  ): Promise<void> {
    const resolver = this.pendingConfirmations.get(confirmationId);
    if (resolver) {
      this.pendingConfirmations.delete(confirmationId);
      resolver(approved, extra);
    }

    if (approved) {
      this.onEvent({ type: 'status', status: 'acting' });
      if (this.ptyInstance && modifiedCommand) {
        this.ptyInstance.ptyProcess.write(`${modifiedCommand}\r`);
      }
    } else {
      // Turn continues after a denied tool request until Claude emits result
      this.onEvent({ type: 'status', status: 'thinking' });
    }
  }

  public async applyMidSessionCommands(commands: string[]): Promise<{ ok: boolean; needsInteraction?: boolean }> {
    if (this.isClaudeCli()) {
      // Claude CLI spawns per-turn with --resume + latest launchArgs (model, effort, --permission-mode)
      return { ok: true, needsInteraction: false };
    }
    if (!this.ptyInstance?.isAlive || commands.length === 0) {
      return { ok: false, needsInteraction: true };
    }
    for (const cmd of commands) {
      this.ptyInstance.ptyProcess.write(`${cmd}\r`);
    }
    return { ok: true };
  }

  public async cancel(): Promise<void> {
    if (this.activeTurnId > 0) {
      this.cancelledTurns.add(this.activeTurnId);
    }
    this.pendingConfirmations.clear();
    if (this.ptyInstance && this.ptyInstance.isAlive) {
      this.ptyInstance.ptyProcess.kill('SIGINT');
      this.ptyInstance = null;
    }
    if (this.childProcess) {
      const proc = this.childProcess;
      this.childProcess = null;
      this.killProcessGracefully(proc, 'SIGINT');
    }
    this.onEvent({ type: 'status', status: 'idle' });
    this.onEvent({ type: 'done' });
    const r = this.turnResolve;
    this.turnResolve = null;
    r?.();
  }

  public async stop(): Promise<void> {
    this.pendingConfirmations.clear();
    if (this.ptyInstance && this.ptyInstance.isAlive) {
      this.ptyInstance.ptyProcess.kill('SIGTERM');
      this.ptyInstance = null;
    }
    if (this.childProcess) {
      const proc = this.childProcess;
      this.childProcess = null;
      this.killProcessGracefully(proc, 'SIGTERM');
    }
    const r = this.turnResolve;
    this.turnResolve = null;
    r?.();
  }
}
