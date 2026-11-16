import { spawn, ChildProcess } from 'child_process';
import * as readline from 'readline';
import { BaseAgentAdapter, AgentAdapterOptions, PromptOptions } from './base.js';
import { PtyMultiplexer, PtyInstance, stripAnsi } from '../multiplexer/pty.js';
import {
  CodexTranscriptExtractor,
  JsonLineChatExtractor,
  CodexJsonEmit,
  filterCliNoiseChunk,
} from './cliOutputFilter.js';

export interface CodexAdapterOptions extends AgentAdapterOptions {
  ptyMultiplexer?: PtyMultiplexer;
}

interface CodexParsedLaunchOptions {
  model?: string;
  effort?: string;
  serviceTier?: string;
  approvalPolicy?: 'untrusted' | 'on-request' | 'never';
  approvalsReviewer?: 'user' | 'auto_review';
  sandboxMode?: 'read-only' | 'workspace-write' | 'danger-full-access';
  collaborationMode?: string;
}

/**
 * Runs native `codex app-server --listen stdio://` for `codex` (matching t3code and
 * vibe-kanban for true `collaborationMode` Plan support + interactive approval prompts),
 * and preserves direct CLI execution for generic non-Codex CLI providers like `aider`.
 */
export class CodexAdapter extends BaseAgentAdapter {
  private ptyMultiplexer?: PtyMultiplexer;
  private ptyInstance: PtyInstance | null = null;
  private childProcess: ChildProcess | null = null;
  private jsonExtractor = new JsonLineChatExtractor();
  private textExtractor = new CodexTranscriptExtractor();
  private useJson = true;
  private hasEmittedText = false;
  private turnResolve: (() => void) | null = null;
  private activeTurnId = 0;
  private cancelledTurns = new Set<number>();
  private thinkingStartTime: number | null = null;
  private thinkingContent = '';
  private toolStartTimes = new Map<string, number>();

  // Codex app-server state
  private appProcess: ChildProcess | null = null;
  private appRpcId = 1;
  private appPendingRpc = new Map<number, { resolve: (res: any) => void; reject: (err: any) => void }>();
  private appPendingApprovals = new Map<string, (approved: boolean) => void>();
  private appInitialized = false;
  private appThreadId: string | null = null;
  private appResolvedModel: string | null = null;
  private appCurrentTurnId: string | null = null;
  private cancelledAppTurnIds = new Set<string>();
  private streamedItemIds = new Set<string>();
  private activeTurnSettled = false;

  constructor(options: CodexAdapterOptions) {
    super(options);
    this.ptyMultiplexer = options.ptyMultiplexer;
  }

  public async start(): Promise<void> {}

  private isCodexProvider(): boolean {
    return !this.providerId || this.providerId === 'codex';
  }

  private parseCodexLaunchOptions(): CodexParsedLaunchOptions {
    const out: CodexParsedLaunchOptions = {};
    for (let i = 0; i < this.launchArgs.length; i++) {
      const arg = this.launchArgs[i];
      const next = this.launchArgs[i + 1];
      if ((arg === '-m' || arg === '--model') && next) {
        out.model = next;
        i++;
      } else if (arg === '-c' && next) {
        const eq = next.indexOf('=');
        if (eq > 0) {
          const key = next.slice(0, eq).trim();
          const val = next.slice(eq + 1).trim().replace(/^["']|["']$/g, '');
          if (key === 'model_reasoning_effort') out.effort = val;
          else if (key === 'service_tier') out.serviceTier = val;
          else if (key === 'approval_policy' && (val === 'untrusted' || val === 'on-request' || val === 'never')) {
            out.approvalPolicy = val;
          } else if (key === 'approvals_reviewer' && (val === 'user' || val === 'auto_review')) {
            out.approvalsReviewer = val;
          } else if (key === 'sandbox_mode' && (val === 'read-only' || val === 'workspace-write' || val === 'danger-full-access')) {
            out.sandboxMode = val;
          } else if (key === 'collaboration_mode') {
            out.collaborationMode = val;
          }
        }
        i++;
      }
    }
    return out;
  }

  private toCodexSandboxPolicy(sandboxMode?: string): Record<string, any> | undefined {
    if (!sandboxMode) return undefined;
    if (sandboxMode === 'read-only') {
      return { type: 'readOnly', networkAccess: false };
    }
    if (sandboxMode === 'danger-full-access') {
      return { type: 'dangerFullAccess' };
    }
    return {
      type: 'workspaceWrite',
      writableRoots: [this.cwd],
      networkAccess: false,
      excludeTmpdirEnvVar: false,
      excludeSlashTmp: false,
    };
  }

  private writeAppServerMessage(payload: Record<string, any>): void {
    if (!this.appProcess?.stdin || this.appProcess.stdin.destroyed) return;
    try {
      this.appProcess.stdin.write(JSON.stringify(payload) + '\n', 'utf8');
    } catch {
      // ignore closed pipe
    }
  }

  private sendAppServerRequest(method: string, params: Record<string, any>, timeoutMs = 30_000): Promise<any> {
    return new Promise((resolve, reject) => {
      if (!this.appProcess?.stdin || this.appProcess.stdin.destroyed) {
        reject(new Error(`Codex app-server is not running (${method})`));
        return;
      }
      const id = this.appRpcId++;
      const timer = setTimeout(() => {
        if (this.appPendingRpc.delete(id)) {
          reject(new Error(`Codex app-server request ${method} timed out`));
        }
      }, timeoutMs);
      this.appPendingRpc.set(id, {
        resolve: (res) => {
          clearTimeout(timer);
          resolve(res);
        },
        reject: (err) => {
          clearTimeout(timer);
          reject(err);
        },
      });
      this.writeAppServerMessage({ jsonrpc: '2.0', id, method, params });
    });
  }

  private async ensureCodexAppServer(parsed: CodexParsedLaunchOptions): Promise<void> {
    if (!this.appProcess) {
      const proc = spawn(this.binaryPath, ['app-server', '--listen', 'stdio://'], {
        cwd: this.cwd,
        env: { ...process.env, ...this.env },
        stdio: ['pipe', 'pipe', 'pipe'],
      });
      this.appProcess = proc;
      this.appInitialized = false;
      this.appThreadId = null;

      if (proc.stdout) {
        const rl = readline.createInterface({ input: proc.stdout, crlfDelay: Infinity });
        rl.on('line', (line) => this.handleAppServerLine(line));
      }

      if (proc.stderr) {
        proc.stderr.on('data', (chunk: Buffer) => {
          const errText = stripAnsi(chunk.toString('utf8'));
          const visible = filterCliNoiseChunk(errText).trim();
          if (visible) {
            console.warn(`[CodexAppServer stderr] ${visible.slice(0, 400)}`);
          }
        });
      }

      proc.on('exit', (code) => {
        if (this.appProcess !== proc) return;
        this.appProcess = null;
        this.appInitialized = false;
        for (const [id, pending] of this.appPendingRpc) {
          pending.reject(new Error(`Codex app-server exited (code=${code})`));
          this.appPendingRpc.delete(id);
        }
        if (this.turnResolve && !this.activeTurnSettled) {
          this.activeTurnSettled = true;
          this.completeThinkingIfActive();
          this.onEvent({ type: 'status', status: 'idle' });
          if (code !== 0) {
            this.onEvent({ type: 'error', message: `Codex app-server exited with code ${code}` });
          }
          this.onEvent({ type: 'done' });
          const r = this.turnResolve;
          this.turnResolve = null;
          r();
        }
      });
    }

    if (!this.appInitialized) {
      await this.sendAppServerRequest('initialize', {
        clientInfo: { name: 'NotchAgent', version: '2.0.0' },
        capabilities: { experimentalApi: true },
      });
      this.writeAppServerMessage({ jsonrpc: '2.0', method: 'initialized', params: {} });
      this.appInitialized = true;
    }

    if (!this.appThreadId) {
      let threadRes: any = null;
      if (this.providerSessionId) {
        try {
          threadRes = await this.sendAppServerRequest('thread/resume', {
            threadId: this.providerSessionId,
            cwd: this.cwd,
            ...(parsed.model ? { model: parsed.model } : {}),
            ...(parsed.serviceTier ? { serviceTier: parsed.serviceTier } : {}),
            ...(parsed.approvalPolicy ? { approvalPolicy: parsed.approvalPolicy } : {}),
            ...(parsed.approvalsReviewer ? { approvalsReviewer: parsed.approvalsReviewer } : {}),
            ...(parsed.sandboxMode ? { sandbox: parsed.sandboxMode } : {}),
          });
        } catch (err: any) {
          console.warn(`[CodexAdapter] thread/resume failed, starting fresh thread: ${err?.message || err}`);
          this.providerSessionId = null;
        }
      }
      if (!threadRes) {
        threadRes = await this.sendAppServerRequest('thread/start', {
          cwd: this.cwd,
          ...(parsed.model ? { model: parsed.model } : {}),
          ...(parsed.serviceTier ? { serviceTier: parsed.serviceTier } : {}),
          ...(parsed.approvalPolicy ? { approvalPolicy: parsed.approvalPolicy } : {}),
          ...(parsed.approvalsReviewer ? { approvalsReviewer: parsed.approvalsReviewer } : {}),
          ...(parsed.sandboxMode ? { sandbox: parsed.sandboxMode } : {}),
        });
      }
      const threadId = typeof threadRes?.thread?.id === 'string' ? threadRes.thread.id : undefined;
      if (!threadId) {
        throw new Error('Codex app-server did not return a thread id');
      }
      this.appThreadId = threadId;
      this.appResolvedModel = typeof threadRes?.model === 'string' ? threadRes.model : parsed.model || null;
      if (threadId !== this.providerSessionId) {
        this.rememberProviderSessionId(threadId);
        this.onEvent({
          type: 'session_meta',
          providerId: 'codex',
          providerSessionId: threadId,
        });
      }
    }
  }

  private handleAppServerLine(rawLine: string): void {
    const trimmed = rawLine.trim();
    if (!trimmed) return;
    let msg: any;
    try {
      msg = JSON.parse(trimmed);
    } catch {
      return;
    }

    // Response to our JSON-RPC request
    if (msg.id !== undefined && !msg.method && (msg.result !== undefined || msg.error !== undefined)) {
      const pending = this.appPendingRpc.get(Number(msg.id));
      if (pending) {
        this.appPendingRpc.delete(Number(msg.id));
        if (msg.error) {
          pending.reject(new Error(msg.error.message || 'Codex app-server error'));
        } else {
          pending.resolve(msg.result);
        }
      }
      return;
    }

    // Server-initiated JSON-RPC request (approvals / user input)
    if (msg.id !== undefined && typeof msg.method === 'string') {
      this.handleAppServerRequest(msg.id, msg.method, msg.params || {});
      return;
    }

    // Notification
    if (typeof msg.method === 'string') {
      this.handleAppServerNotification(msg.method, msg.params || {});
    }
  }

  private handleAppServerRequest(id: number | string, method: string, params: Record<string, any>): void {
    if (method === 'item/commandExecution/requestApproval' || method === 'item/fileChange/requestApproval') {
      const confId = `codex-perm-${String(id)}`;
      const isCmd = method === 'item/commandExecution/requestApproval';
      const command = isCmd
        ? String(params.command || params.reason || 'Shell command')
        : String(params.grantRoot || params.reason || 'Apply file changes');
      const reason = String(
        params.reason || (isCmd ? 'Codex 请求执行命令需要确认' : 'Codex 请求修改工作区外文件需要确认')
      );
      this.appPendingApprovals.set(confId, (approved: boolean) => {
        this.writeAppServerMessage({
          jsonrpc: '2.0',
          id,
          result: { decision: approved ? 'accept' : 'decline' },
        });
      });
      this.onEvent({
        type: 'needs_confirm',
        confirmationId: confId,
        command,
        reason,
      });
      return;
    }

    if (method === 'execCommandApproval' || method === 'applyPatchApproval') {
      const confId = `codex-perm-${String(id)}`;
      const command = String(params.command || params.reason || 'Action approval');
      this.appPendingApprovals.set(confId, (approved: boolean) => {
        this.writeAppServerMessage({
          jsonrpc: '2.0',
          id,
          result: { decision: approved ? 'approved' : { denied: { rejection: 'User declined' } } },
        });
      });
      this.onEvent({
        type: 'needs_confirm',
        confirmationId: confId,
        command,
        reason: String(params.reason || 'Codex 需要确认'),
      });
      return;
    }

    if (method === 'item/permissions/requestApproval') {
      const confId = `codex-perm-${String(id)}`;
      this.appPendingApprovals.set(confId, (approved: boolean) => {
        this.writeAppServerMessage({
          jsonrpc: '2.0',
          id,
          result: {
            permissions: approved ? (params.permissions || {}) : {},
            scope: 'turn',
          },
        });
      });
      this.onEvent({
        type: 'needs_confirm',
        confirmationId: confId,
        command: String(params.reason || 'Additional permissions'),
        reason: String(params.reason || 'Codex 请求额外权限'),
      });
      return;
    }

    if (method === 'item/tool/requestUserInput') {
      this.writeAppServerMessage({ jsonrpc: '2.0', id, result: { answers: {} } });
      return;
    }

    // Fallback: decline unsupported server requests so RPC never stalls
    this.writeAppServerMessage({
      jsonrpc: '2.0',
      id,
      error: { code: -32601, message: `Unsupported client method: ${method}` },
    });
  }

  private handleAppServerNotification(method: string, params: Record<string, any>): void {
    if (this.activeTurnSettled) return;
    switch (method) {
      case 'item/agentMessage/delta':
      case 'item/plan/delta': {
        const delta = typeof params.delta === 'string' ? params.delta : '';
        if (!delta) break;
        if (typeof params.itemId === 'string') {
          this.streamedItemIds.add(params.itemId);
        }
        this.hasEmittedText = true;
        this.completeThinkingIfActive();
        this.onEvent({ type: 'text_delta', content: delta });
        break;
      }

      case 'item/reasoning/summaryTextDelta':
      case 'item/reasoning/textDelta': {
        const delta = typeof params.delta === 'string' ? params.delta : '';
        if (!delta) break;
        if (!this.thinkingStartTime) this.thinkingStartTime = Date.now();
        this.thinkingContent += delta;
        const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
        this.onEvent({
          type: 'thinking',
          content: this.thinkingContent,
          duration,
          isComplete: false,
        });
        break;
      }

      case 'item/started': {
        const item = params.item || {};
        const itemId = String(item.id || `item-${Date.now()}`);
        if (item.type === 'commandExecution' || item.type === 'fileChange' || item.type === 'mcpToolCall') {
          this.completeThinkingIfActive();
          this.onEvent({ type: 'status', status: 'acting' });
          const tool =
            item.type === 'commandExecution'
              ? 'bash'
              : item.type === 'fileChange'
                ? 'edit'
                : String(item.tool || item.server || 'mcp');
          const summary =
            item.type === 'commandExecution'
              ? String(item.command || '')
              : item.type === 'fileChange'
                ? Array.isArray(item.changes)
                  ? item.changes.map((c: any) => c?.path).filter(Boolean).join(', ')
                  : 'File changes'
                : `${item.server || ''}/${item.tool || ''}`;
          this.toolStartTimes.set(itemId, Date.now());
          this.onEvent({
            type: 'tool_call',
            callId: itemId,
            tool,
            summary,
            status: 'running',
            duration: 0,
          });
          this.onEvent({
            type: 'tool_start',
            tool,
            callId: itemId,
            args: { command: summary },
          });
        }
        break;
      }

      case 'item/completed': {
        const item = params.item || {};
        const itemId = String(item.id || '');
        if ((item.type === 'agentMessage' || item.type === 'plan') && typeof item.text === 'string' && item.text) {
          if (!itemId || !this.streamedItemIds.has(itemId)) {
            this.hasEmittedText = true;
            this.completeThinkingIfActive();
            this.onEvent({ type: 'text_delta', content: item.text });
          }
          break;
        }
        if (item.type === 'commandExecution' || item.type === 'fileChange' || item.type === 'mcpToolCall') {
          const start = this.toolStartTimes.get(itemId) || Date.now() - 300;
          const duration = Math.max(0.1, Math.round(((Date.now() - start) / 1000) * 10) / 10);
          const isFailed =
            item.status === 'failed' ||
            item.status === 'declined' ||
            (typeof item.exitCode === 'number' && item.exitCode !== 0);
          const tool =
            item.type === 'commandExecution'
              ? 'bash'
              : item.type === 'fileChange'
                ? 'edit'
                : String(item.tool || item.server || 'mcp');
          const summary =
            item.type === 'commandExecution'
              ? String(item.command || '')
              : item.type === 'fileChange'
                ? Array.isArray(item.changes)
                  ? item.changes.map((c: any) => c?.path).filter(Boolean).join(', ')
                  : 'File changes'
                : `${item.server || ''}/${item.tool || ''}`;
          const output =
            typeof item.aggregatedOutput === 'string'
              ? item.aggregatedOutput
              : item.error?.message
                ? String(item.error.message)
                : '';
          this.onEvent({
            type: 'tool_call',
            callId: itemId,
            tool,
            summary,
            status: isFailed ? 'failed' : 'completed',
            duration,
            output,
          });
          this.onEvent({
            type: 'tool_result',
            callId: itemId,
            result: output,
            isError: isFailed,
          });
        }
        break;
      }

      case 'turn/completed': {
        if (this.activeTurnSettled) break;
        const completedTurnId = typeof params.turn?.id === 'string' ? params.turn.id : undefined;
        if (completedTurnId && this.cancelledAppTurnIds.has(completedTurnId)) {
          this.cancelledAppTurnIds.delete(completedTurnId);
          break;
        }
        if (this.appCurrentTurnId && completedTurnId && completedTurnId !== this.appCurrentTurnId) {
          break;
        }
        this.activeTurnSettled = true;
        this.appCurrentTurnId = null;
        this.completeThinkingIfActive();
        this.onEvent({ type: 'status', status: 'idle' });
        const turn = params.turn || {};
        if (turn.status === 'failed' && turn.error?.message) {
          this.onEvent({ type: 'error', message: String(turn.error.message) });
        }
        this.onEvent({ type: 'done' });
        const r = this.turnResolve;
        this.turnResolve = null;
        r?.();
        break;
      }
    }
  }

  /**
   * Orca: `codex resume <id>` — headless form is
   * `codex exec resume --skip-git-repo-check --json <id> <prompt>`.
   * Note: `exec resume` does not accept `-C`; cwd comes from the spawn/PTY.
   * `--skip-git-repo-check` is required when that cwd is outside a trusted git repo.
   */
  private buildExecArgs(promptText: string): string[] {
    if (this.providerId === 'aider') {
      return ['--message', promptText, '--no-pretty', '--no-stream', ...this.launchArgs];
    }
    if (this.providerSessionId) {
      return [
        'exec',
        'resume',
        '--skip-git-repo-check',
        '--all',
        '--json',
        ...this.launchArgs,
        this.providerSessionId,
        promptText,
      ];
    }
    return [
      'exec',
      '--skip-git-repo-check',
      '--json',
      '-C',
      this.cwd,
      ...this.launchArgs,
      promptText,
    ];
  }

  private completeThinkingIfActive(): void {
    if (this.thinkingStartTime) {
      const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
      this.onEvent({
        type: 'thinking',
        content: this.thinkingContent,
        duration,
        isComplete: true,
      });
      this.thinkingStartTime = null;
    }
  }

  private handleJsonEmit(emit: CodexJsonEmit): void {
    if (emit.kind === 'session' && emit.id) {
      this.rememberProviderSessionId(emit.id);
      console.log(`[CodexAdapter] provider session id=${emit.id}`);
      this.onEvent({
        type: 'session_meta',
        providerId: 'codex',
        providerSessionId: emit.id,
      });
      return;
    }
    if (emit.kind === 'thinking') {
      if (!this.thinkingStartTime) this.thinkingStartTime = Date.now();
      this.thinkingContent += emit.content;
      const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
      this.onEvent({
        type: 'thinking',
        content: this.thinkingContent,
        duration,
        isComplete: false,
      });
      return;
    }
    if (emit.kind === 'tool_call') {
      this.completeThinkingIfActive();
      if (emit.status === 'running') {
        this.toolStartTimes.set(emit.callId, Date.now());
        this.onEvent({
          type: 'tool_call',
          callId: emit.callId,
          tool: emit.tool,
          summary: emit.summary,
          status: 'running',
          duration: 0,
        });
        this.onEvent({
          type: 'tool_start',
          tool: emit.tool,
          callId: emit.callId,
          args: { command: emit.summary },
        });
      } else {
        const start = this.toolStartTimes.get(emit.callId) || Date.now() - 500;
        const duration = Math.max(0.1, Math.round(((Date.now() - start) / 1000) * 10) / 10);
        this.onEvent({
          type: 'tool_call',
          callId: emit.callId,
          tool: emit.tool,
          summary: emit.summary,
          status: emit.status,
          duration,
          output: emit.output,
        });
        this.onEvent({
          type: 'tool_result',
          callId: emit.callId,
          result: emit.output || '',
          isError: emit.status === 'failed',
        });
      }
      return;
    }
    if (emit.kind === 'text' && emit.text) {
      this.hasEmittedText = true;
      this.completeThinkingIfActive();
      this.onEvent({ type: 'text_delta', content: emit.text });
      return;
    }
    if (emit.kind === 'error' && emit.message) {
      this.onEvent({ type: 'error', message: emit.message });
    }
  }

  public async sendPrompt(options: PromptOptions): Promise<void> {
    this.onEvent({ type: 'status', status: 'thinking' });
    this.jsonExtractor = new JsonLineChatExtractor();
    this.textExtractor = new CodexTranscriptExtractor();
    this.thinkingStartTime = null;
    this.thinkingContent = '';
    this.toolStartTimes.clear();
    this.hasEmittedText = false;

    let promptText = options.prompt;
    if (options.attachments && options.attachments.length > 0) {
      const filesDesc = options.attachments.map((a) => `- ${a.name} (${a.path})`).join('\n');
      promptText += `\n\nAttachments:\n${filesDesc}`;
    }

    if (this.isCodexProvider()) {
      const turnId = ++this.activeTurnId;
      const parsed = this.parseCodexLaunchOptions();
      this.streamedItemIds.clear();
      this.activeTurnSettled = false;
      this.appCurrentTurnId = null;

      try {
        await this.ensureCodexAppServer(parsed);
      } catch (err: any) {
        this.onEvent({ type: 'status', status: 'idle' });
        this.onEvent({ type: 'error', message: err?.message || 'Failed to start Codex app-server' });
        this.onEvent({ type: 'done' });
        return;
      }

      const activeModel = parsed.model || this.appResolvedModel || undefined;
      const sandboxPolicy = this.toCodexSandboxPolicy(parsed.sandboxMode);
      const collaborationMode =
        parsed.collaborationMode && activeModel
          ? {
              mode: parsed.collaborationMode,
              settings: {
                model: activeModel,
                reasoning_effort: parsed.effort || null,
                developer_instructions: null,
              },
            }
          : undefined;

      return new Promise<void>((resolve) => {
        this.turnResolve = resolve;
        this.sendAppServerRequest(
          'turn/start',
          {
            threadId: this.appThreadId,
            input: [{ type: 'text', text: promptText }],
            ...(parsed.approvalPolicy ? { approvalPolicy: parsed.approvalPolicy } : {}),
            ...(parsed.approvalsReviewer ? { approvalsReviewer: parsed.approvalsReviewer } : {}),
            ...(sandboxPolicy ? { sandboxPolicy } : {}),
            ...(parsed.model ? { model: parsed.model } : {}),
            ...(parsed.effort ? { effort: parsed.effort } : {}),
            ...(parsed.serviceTier ? { serviceTier: parsed.serviceTier } : {}),
            ...(collaborationMode ? { collaborationMode } : {}),
          },
          600_000
        )
          .then((res) => {
            if (turnId !== this.activeTurnId || this.cancelledTurns.has(turnId)) return;
            if (typeof res?.turn?.id === 'string') {
              this.appCurrentTurnId = res.turn.id;
            }
          })
          .catch((err) => {
            if (turnId !== this.activeTurnId || this.cancelledTurns.has(turnId) || this.activeTurnSettled) return;
            this.activeTurnSettled = true;
            this.completeThinkingIfActive();
            this.onEvent({ type: 'status', status: 'idle' });
            this.onEvent({ type: 'error', message: err?.message || 'Failed to start Codex turn' });
            this.onEvent({ type: 'done' });
            const r = this.turnResolve;
            this.turnResolve = null;
            r?.();
          });
      });
    }

    const args = this.buildExecArgs(promptText);
    this.useJson = this.providerId !== 'aider';
    if (this.providerSessionId) {
      console.log(`[CodexAdapter] resume thread=${this.providerSessionId}`);
    }

    const turnId = ++this.activeTurnId;
    const isTurnStale = () => this.cancelledTurns.has(turnId) || turnId !== this.activeTurnId;

    return new Promise<void>((resolve) => {
      this.turnResolve = resolve;

      const finish = (code: number | null) => {
        if (isTurnStale()) return;
        if (this.useJson) {
          this.jsonExtractor.flush((emit) => this.handleJsonEmit(emit));
        } else {
          const rest = this.textExtractor.flush();
          if (rest) {
            this.hasEmittedText = true;
            this.onEvent({ type: 'text_delta', content: rest });
          }
        }
        this.completeThinkingIfActive();
        this.onEvent({ type: 'status', status: 'idle' });
        if (code === 0) {
          this.onEvent({ type: 'done' });
          const r = this.turnResolve;
          this.turnResolve = null;
          r?.();
        } else if (this.providerSessionId && !this.hasEmittedText) {
          console.warn(`[CodexAdapter] resume failed for ${this.providerSessionId}, retrying without resume to prevent error`);
          this.providerSessionId = null;
          const freshArgs = this.buildExecArgs(promptText);
          if (this.ptyMultiplexer) {
            try {
              this.ptyInstance = this.ptyMultiplexer.createSession(
                this.sessionId,
                this.binaryPath,
                freshArgs,
                this.cwd,
                this.env
              );
              this.ptyInstance.onDataListeners.add((chunk: string) => handleChunk(chunk));
              this.ptyInstance.onExitListeners.add((newCode) => {
                if (isTurnStale()) return;
                if (newCode === 0) {
                  this.onEvent({ type: 'done' });
                } else {
                  this.onEvent({ type: 'error', message: `Agent process exited with code ${newCode}` });
                  this.onEvent({ type: 'done' });
                }
                const r = this.turnResolve;
                this.turnResolve = null;
                r?.();
              });
              return;
            } catch {}
          }
          this.onEvent({ type: 'error', message: `Agent process exited with code ${code}` });
          this.onEvent({ type: 'done' });
          const r = this.turnResolve;
          this.turnResolve = null;
          r?.();
        } else {
          this.onEvent({ type: 'error', message: `Agent process exited with code ${code}` });
          this.onEvent({ type: 'done' });
          const r = this.turnResolve;
          this.turnResolve = null;
          r?.();
        }
      };

      const handleChunk = (raw: string) => {
        if (isTurnStale()) return;
        const clean = stripAnsi(raw);
        if (!clean) return;

        if (this.useJson) {
          this.jsonExtractor.push(clean, (emit) => this.handleJsonEmit(emit));
          return;
        }

        const reply = this.textExtractor.push(clean);
        if (reply) {
          this.onEvent({ type: 'text_delta', content: reply });
        }
      };

      if (this.ptyMultiplexer) {
        try {
          this.ptyInstance = this.ptyMultiplexer.createSession(
            this.sessionId,
            this.binaryPath,
            args,
            this.cwd,
            this.env
          );

          this.ptyInstance.onDataListeners.add((chunk: string) => handleChunk(chunk));
          this.ptyInstance.onExitListeners.add((code) => finish(code));
          return;
        } catch (err) {
          console.warn('[CodexAdapter] PTY spawn failed, falling back to stdio spawn:', err);
        }
      }

      this.childProcess = spawn(this.binaryPath, args, {
        cwd: this.cwd,
        env: {
          ...process.env,
          ...this.env,
        },
        stdio: ['ignore', 'pipe', 'pipe'],
      });

      this.childProcess.stdout?.on('data', (chunk: Buffer) => {
        handleChunk(chunk.toString('utf8'));
      });

      this.childProcess.stderr?.on('data', (chunk: Buffer) => {
        const errText = stripAnsi(chunk.toString('utf8'));
        const visible = filterCliNoiseChunk(errText).trim();
        if (visible) {
          console.warn(`[CodexAdapter stderr] ${visible.slice(0, 500)}`);
        } else if (errText.trim()) {
          console.warn(`[CodexAdapter stderr-noise] ${errText.trim().slice(0, 200)}`);
        }
      });

      this.childProcess.on('exit', (code) => finish(code));
    });
  }

  public async handleConfirm(confirmationId: string, approved: boolean, modifiedCommand?: string): Promise<void> {
    const resolver = this.appPendingApprovals.get(confirmationId);
    if (resolver) {
      this.appPendingApprovals.delete(confirmationId);
      resolver(approved);
    }
    if (approved) {
      this.onEvent({ type: 'status', status: 'acting' });
      if (this.ptyInstance && modifiedCommand) {
        this.ptyInstance.ptyProcess.write(`${modifiedCommand}\r`);
      }
    } else {
      // Turn continues after a declined tool request until turn/completed
      this.onEvent({ type: 'status', status: 'thinking' });
    }
  }

  public async applyMidSessionCommands(commands: string[]): Promise<{ ok: boolean; needsInteraction?: boolean }> {
    if (this.isCodexProvider()) {
      // Codex app-server applies model, effort, service_tier, collaborationMode, and approval/sandbox on the next turn/start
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
    if (this.appProcess && this.appThreadId && this.appCurrentTurnId) {
      this.cancelledAppTurnIds.add(this.appCurrentTurnId);
      const turnIdToInterrupt = this.appCurrentTurnId;
      this.appCurrentTurnId = null;
      this.sendAppServerRequest('turn/interrupt', {
        threadId: this.appThreadId,
        turnId: turnIdToInterrupt,
      }).catch(() => {});
    }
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
    this.activeTurnSettled = true;
    this.onEvent({ type: 'status', status: 'idle' });
    this.onEvent({ type: 'done' });
    const r = this.turnResolve;
    this.turnResolve = null;
    r?.();
  }

  public async stop(): Promise<void> {
    if (this.appProcess) {
      try {
        this.appProcess.kill('SIGTERM');
      } catch {}
      this.appProcess = null;
      this.appInitialized = false;
      this.appThreadId = null;
    }
    if (this.ptyInstance && this.ptyInstance.isAlive) {
      this.ptyInstance.ptyProcess.kill('SIGTERM');
      this.ptyInstance = null;
    }
    if (this.childProcess) {
      this.childProcess.kill('SIGTERM');
      this.childProcess = null;
    }
    const r = this.turnResolve;
    this.turnResolve = null;
    r?.();
  }
}
