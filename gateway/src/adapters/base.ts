import { SseEvent, PromptAttachment } from '../../../shared/protocol.js';

export interface AgentAdapterOptions {
  sessionId: string;
  providerId?: string;
  binaryPath: string;
  cwd: string;
  onEvent: (event: SseEvent) => void;
  env?: Record<string, string>;
  /** Extra CLI argv from explicit session options (model/effort). Never forced defaults. */
  launchArgs?: string[];
}

export interface PromptOptions {
  prompt: string;
  attachments?: PromptAttachment[];
  images?: Array<{
    name: string;
    mimeType: string;
    data: string;
    path: string;
  }>;
}

export abstract class BaseAgentAdapter {
  protected sessionId: string;
  protected providerId: string;
  protected binaryPath: string;
  protected cwd: string;
  protected onEvent: (event: SseEvent) => void;
  protected env?: Record<string, string>;
  protected launchArgs: string[];
  /**
   * Provider-owned session/thread id (Orca `providerSession.id`).
   * Captured from CLI JSON (Codex `thread_id`, Claude `session_id`) so follow-up
   * turns can resume instead of starting a fresh one-shot process.
   */
  protected providerSessionId: string | null = null;

  constructor(options: AgentAdapterOptions) {
    this.sessionId = options.sessionId;
    this.providerId = options.providerId || '';
    this.binaryPath = options.binaryPath;
    this.cwd = options.cwd;
    this.onEvent = options.onEvent;
    this.env = options.env;
    this.launchArgs = options.launchArgs || [];
  }

  /** Rebind SSE/event sink for follow-up turns on a reused session. */
  public setEventHandler(handler: (event: SseEvent) => void): void {
    this.onEvent = handler;
  }

  /** Update launch args for subsequent turns / mid-session option switches. */
  public setLaunchArgs(args: string[]): void {
    this.launchArgs = args;
  }

  public getProviderSessionId(): string | null {
    return this.providerSessionId;
  }

  public setProviderSessionId(id: string | null | undefined): void {
    if (id === null || id === undefined) {
      this.providerSessionId = null;
      return;
    }
    this.rememberProviderSessionId(id);
  }

  protected rememberProviderSessionId(id: string | null | undefined): void {
    const trimmed = typeof id === 'string' ? id.trim() : '';
    if (!trimmed || trimmed.startsWith('-') || trimmed.length > 512) return;
    this.providerSessionId = trimmed;
  }

  public abstract start(): Promise<void>;
  public abstract sendPrompt(options: PromptOptions): Promise<void>;
  public abstract handleConfirm(
    confirmationId: string,
    approved: boolean,
    modifiedCommand?: string,
    extra?: {
      optionId?: string;
      answers?: Record<string, string | string[]>;
      feedback?: string;
    }
  ): Promise<void>;
  public abstract cancel(): Promise<void>;
  public abstract stop(): Promise<void>;

  /** Apply mid-session option commands (slash / PTY). Returns false if terminal interaction needed. */
  public async applyMidSessionCommands(_commands: string[]): Promise<{ ok: boolean; needsInteraction?: boolean }> {
    return { ok: false, needsInteraction: true };
  }

  /** Optional native turn/file rollback hook implemented by adapters that support it. */
  public async rollbackTurn(_options: {
    checkpointId?: string;
    numTurns?: number;
  }): Promise<{ success: boolean; message?: string }> {
    return { success: true };
  }

  /**
   * Send a termination signal to a child process and escalate to SIGKILL if it
   * does not exit within `graceMs`, preventing wedged agents from lingering in
   * the background.
   */
  protected killProcessGracefully(
    proc: { pid?: number; exitCode?: number | null; signalCode?: string | null; kill: (sig?: NodeJS.Signals | number) => boolean } | null | undefined,
    signal: NodeJS.Signals = 'SIGTERM',
    graceMs = 1500
  ): void {
    if (!proc) return;
    try {
      if (proc.exitCode !== null && proc.exitCode !== undefined) return;
      if (proc.signalCode !== null && proc.signalCode !== undefined) return;
      proc.kill(signal);
    } catch {
      return;
    }
    const timer = setTimeout(() => {
      try {
        if (proc.exitCode === null || proc.exitCode === undefined) {
          proc.kill('SIGKILL');
        }
      } catch {
        // already exited
      }
    }, graceMs);
    timer.unref?.();
  }
}
