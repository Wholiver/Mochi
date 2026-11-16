import { spawn, ChildProcess } from 'child_process';
import { BaseAgentAdapter, AgentAdapterOptions, PromptOptions } from './base.js';
import { StreamJsonTransformer } from '../multiplexer/streamJson.js';
import { PtyMultiplexer, PtyInstance, stripAnsi } from '../multiplexer/pty.js';
import { filterCliNoiseChunk, isNoiseLine } from './cliOutputFilter.js';

export interface ClaudeAdapterOptions extends AgentAdapterOptions {
  ptyMultiplexer?: PtyMultiplexer;
}

export class ClaudeAdapter extends BaseAgentAdapter {
  private ptyMultiplexer?: PtyMultiplexer;
  private ptyInstance: PtyInstance | null = null;
  private childProcess: ChildProcess | null = null;
  private transformer = new StreamJsonTransformer();
  private pendingConfirmations = new Map<string, (approved: boolean) => void>();
  private turnResolve: (() => void) | null = null;
  private activeTurnId = 0;
  private cancelledTurns = new Set<number>();
  private usingStdioControl = false;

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
        // Note: When bypassPermissions is active, Claude CLI itself skips normal tool prompts;
        // any can_use_tool still forwarded over stdio is an explicit ask rule, safety check,
        // ExitPlanMode, or AskUserQuestion that must be presented to the user.
        const confId = `claude-perm-${msg.request_id}`;
        const summary =
          typeof input.command === 'string'
            ? input.command
            : typeof input.file_path === 'string'
              ? `${toolName}: ${input.file_path}`
              : typeof input.path === 'string'
                ? `${toolName}: ${input.path}`
                : toolName;
        this.pendingConfirmations.set(confId, (approved: boolean) => {
          this.writeControlResponse(msg.request_id, approved ? 'allow' : 'deny', input);
        });
        this.onEvent({
          type: 'needs_confirm',
          confirmationId: confId,
          command: summary,
          reason: `Claude Code 请求执行 ${toolName}`,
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
    this.transformer = new StreamJsonTransformer();

    let fullPrompt = options.prompt;
    if (options.attachments && options.attachments.length > 0) {
      const filesDesc = options.attachments.map((a) => `- ${a.name} (${a.path})`).join('\n');
      fullPrompt += `\n\nAttachments:\n${filesDesc}`;
    }

    const args = this.buildClaudeArgs(fullPrompt);
    if (this.providerSessionId) {
      console.log(`[ClaudeAdapter] resume session=${this.providerSessionId}`);
    }

    const turnId = ++this.activeTurnId;
    const isTurnStale = () => this.cancelledTurns.has(turnId) || turnId !== this.activeTurnId;

    return new Promise<void>((resolve) => {
      this.turnResolve = resolve;

      const finish = (code: number | null) => {
        if (isTurnStale()) return;
        this.transformer.flush((event) => this.handleStreamEvent(event));
        this.absorbProviderSessionFromTransformer();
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
      this.childProcess = spawn(this.binaryPath, args, {
        cwd: this.cwd,
        env: {
          ...process.env,
          ...this.env,
        },
        stdio: [claudeStdio ? 'pipe' : 'ignore', 'pipe', 'pipe'],
      });

      if (claudeStdio && this.childProcess.stdin) {
        const userMessage = {
          type: 'user',
          message: {
            role: 'user',
            content: fullPrompt,
          },
        };
        this.childProcess.stdin.write(JSON.stringify(userMessage) + '\n', 'utf8');
      }

      let stdoutRemainder = '';
      this.childProcess.stdout?.on('data', (chunk: Buffer) => {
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

      this.childProcess.stderr?.on('data', (chunk: Buffer) => {
        const errText = stripAnsi(chunk.toString('utf8'));
        const visible = filterCliNoiseChunk(errText).trim();
        if (visible) {
          console.warn(`[ClaudeAdapter stderr] ${visible.slice(0, 400)}`);
        }
      });

      this.childProcess.on('exit', (code) => finish(code));
    });
  }

  private handleStreamEvent(event: any) {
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

  public async handleConfirm(confirmationId: string, approved: boolean, modifiedCommand?: string): Promise<void> {
    const resolver = this.pendingConfirmations.get(confirmationId);
    if (resolver) {
      this.pendingConfirmations.delete(confirmationId);
      resolver(approved);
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
    if (this.ptyInstance && this.ptyInstance.isAlive) {
      this.ptyInstance.ptyProcess.kill('SIGINT');
      this.ptyInstance = null;
    }
    if (this.childProcess) {
      this.childProcess.kill('SIGINT');
      this.childProcess = null;
    }
    this.onEvent({ type: 'status', status: 'idle' });
    this.onEvent({ type: 'done' });
    const r = this.turnResolve;
    this.turnResolve = null;
    r?.();
  }

  public async stop(): Promise<void> {
    if (this.ptyInstance && this.ptyInstance.isAlive) {
      this.ptyInstance.ptyProcess.kill('SIGTERM');
      this.ptyInstance = null;
    }
    if (this.childProcess) {
      this.childProcess.kill('SIGTERM');
      this.childProcess = null;
    }
  }
}
