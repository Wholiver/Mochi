import { spawn, ChildProcess } from 'child_process';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { BaseAgentAdapter, AgentAdapterOptions, PromptOptions } from './base.js';
import { extractPromptReferences, formatPromptReferenceHints } from '../discovery/slashCatalog.js';

/**
 * Adapter for the Pi coding agent CLI (`pi -p --mode json`).
 * Splits stdout strictly on LF (`\n`) per Pi's JSONL framing spec.
 */
export class PiAdapter extends BaseAgentAdapter {
  private childProcess: ChildProcess | null = null;
  private activeTurnId = 0;
  private cancelledTurns = new Set<number>();
  private turnResolve: (() => void) | null = null;

  private thinkingStartTime: number | null = null;
  private thinkingContent = '';
  private streamedTextThisTurn = false;

  constructor(options: AgentAdapterOptions) {
    super(options);
  }

  public async start(): Promise<void> {
    // Lazy spawn per prompt turn; session continuity is preserved via --session-id / --session.
  }

  /**
   * Ensure ~/.pi/agent/models.json providers use `api` (required by Pi CLI) rather than legacy `apiType`.
   */
  private ensurePiModelsJsonValid(): void {
    try {
      const modelsFile = path.join(os.homedir(), '.pi', 'agent', 'models.json');
      if (!fs.existsSync(modelsFile)) return;
      const parsed = JSON.parse(fs.readFileSync(modelsFile, 'utf8'));
      if (!parsed?.providers || typeof parsed.providers !== 'object') return;
      let dirty = false;
      for (const entry of Object.values(parsed.providers) as Array<Record<string, any>>) {
        if (!entry || typeof entry !== 'object') continue;
        if (!entry.api && (entry.baseUrl || entry.models)) {
          entry.api =
            typeof entry.apiType === 'string' && entry.apiType.trim()
              ? entry.apiType.trim()
              : 'openai-completions';
          dirty = true;
        }
        if (Object.prototype.hasOwnProperty.call(entry, 'apiType')) {
          delete entry.apiType;
          dirty = true;
        }
      }
      if (dirty) {
        fs.writeFileSync(modelsFile, JSON.stringify(parsed, null, 2), 'utf8');
      }
    } catch {
      // ignore
    }
  }

  private completeThinkingIfActive(): void {
    if (this.thinkingStartTime !== null) {
      const duration = Math.max(
        0.1,
        Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10
      );
      this.onEvent({
        type: 'thinking',
        content: this.thinkingContent,
        duration,
        isComplete: true,
      });
      this.thinkingStartTime = null;
    }
  }

  private extractTextContent(content: unknown): string {
    if (typeof content === 'string') return content;
    if (!Array.isArray(content)) return '';
    return content
      .map((block: any) => (block && block.type === 'text' && typeof block.text === 'string' ? block.text : ''))
      .filter(Boolean)
      .join('');
  }

  private handleJsonLine(line: string, turnId: number): void {
    if (this.cancelledTurns.has(turnId)) return;
    const trimmed = line.endsWith('\r') ? line.slice(0, -1) : line;
    if (!trimmed.trim()) return;

    let msg: any;
    try {
      msg = JSON.parse(trimmed);
    } catch {
      return;
    }

    if (!msg || typeof msg !== 'object') return;

    switch (msg.type) {
      case 'session': {
        if (typeof msg.id === 'string' && msg.id.trim()) {
          const prev = this.providerSessionId;
          this.rememberProviderSessionId(msg.id);
          if (this.providerSessionId && this.providerSessionId !== prev) {
            this.onEvent({
              type: 'session_meta',
              providerSessionId: this.providerSessionId,
            });
          }
        }
        break;
      }

      case 'message_start': {
        if (msg.message?.role === 'assistant') {
          this.streamedTextThisTurn = false;
        }
        break;
      }

      case 'message_update': {
        const ev = msg.assistantMessageEvent;
        if (!ev || typeof ev !== 'object') break;

        if (ev.type === 'text_delta' && typeof ev.delta === 'string' && ev.delta) {
          this.completeThinkingIfActive();
          this.streamedTextThisTurn = true;
          this.onEvent({ type: 'text_delta', content: ev.delta });
        } else if (ev.type === 'thinking_start') {
          if (this.thinkingStartTime === null) {
            this.thinkingStartTime = Date.now();
          }
          this.onEvent({ type: 'thinking', content: this.thinkingContent, isComplete: false });
        } else if (ev.type === 'thinking_delta' && typeof ev.delta === 'string' && ev.delta) {
          if (this.thinkingStartTime === null) {
            this.thinkingStartTime = Date.now();
          }
          this.thinkingContent += ev.delta;
          this.onEvent({ type: 'thinking', content: this.thinkingContent, isComplete: false });
        } else if (ev.type === 'thinking_end') {
          if (typeof ev.content === 'string' && ev.content.length > this.thinkingContent.length) {
            this.thinkingContent = ev.content;
          }
          this.completeThinkingIfActive();
        } else if (ev.type === 'error') {
          const errText =
            (typeof ev.error === 'string' && ev.error) ||
            (typeof ev.error?.message === 'string' && ev.error.message) ||
            'Pi stream error';
          this.onEvent({ type: 'error', message: errText });
        }
        break;
      }

      case 'message_end': {
        const message = msg.message;
        if (!message || message.role !== 'assistant') break;
        this.completeThinkingIfActive();

        if (message.stopReason === 'error') {
          const errMsg =
            typeof message.errorMessage === 'string' && message.errorMessage.trim()
              ? message.errorMessage.trim()
              : 'Pi model request failed';
          this.onEvent({ type: 'error', message: errMsg });
          break;
        }

        if (!this.streamedTextThisTurn) {
          const fallbackText = this.extractTextContent(message.content);
          if (fallbackText) {
            this.streamedTextThisTurn = true;
            this.onEvent({ type: 'text_delta', content: fallbackText });
          }
        }
        break;
      }

      case 'tool_execution_start': {
        this.completeThinkingIfActive();
        const callId = String(msg.toolCallId || `pi-tool-${Date.now()}`);
        const tool = String(msg.toolName || 'tool');
        const args = msg.args && typeof msg.args === 'object' ? (msg.args as Record<string, any>) : {};
        this.onEvent({ type: 'status', status: 'acting' });
        this.onEvent({
          type: 'tool_start',
          tool,
          callId,
          args,
        });
        break;
      }

      case 'tool_execution_end': {
        const callId = String(msg.toolCallId || `pi-tool-${Date.now()}`);
        const output = this.extractTextContent(msg.result?.content);
        this.onEvent({
          type: 'tool_result',
          callId,
          result: output ? output.slice(0, 4000) : '',
          isError: Boolean(msg.isError),
        });
        break;
      }

      default:
        break;
    }
  }

  public async sendPrompt(options: PromptOptions): Promise<void> {
    this.ensurePiModelsJsonValid();
    const turnId = ++this.activeTurnId;
    this.thinkingStartTime = null;
    this.thinkingContent = '';
    this.streamedTextThisTurn = false;

    this.onEvent({ type: 'status', status: 'thinking' });

    const args: string[] = [...this.launchArgs, '-p', '--mode', 'json'];
    if (this.providerSessionId) {
      args.push('--session', this.providerSessionId);
    } else if (this.sessionId) {
      args.push('--session-id', this.sessionId);
    }

    const { matchedSkills, matchedPlugins, matchedMcps } = extractPromptReferences(
      options.prompt,
      'pi',
      this.cwd
    );
    const piPrompt =
      options.prompt +
      formatPromptReferenceHints({
        plugins: matchedPlugins,
        mcps: matchedMcps,
        includeSkills: false,
      });
    const fileArgs: string[] = [];
    const seenPaths = new Set<string>();
    if (options.images) {
      for (const img of options.images) {
        if (img.path && !seenPaths.has(img.path)) {
          seenPaths.add(img.path);
          fileArgs.push(`@${img.path}`);
        }
      }
    }
    if (options.attachments) {
      for (const att of options.attachments) {
        if (att.path && !seenPaths.has(att.path)) {
          seenPaths.add(att.path);
          fileArgs.push(`@${att.path}`);
        }
      }
    }
    for (const skill of matchedSkills) {
      if (!seenPaths.has(skill.path)) {
        seenPaths.add(skill.path);
        fileArgs.push(`@${skill.path}`);
      }
    }
    if (fileArgs.length > 0) {
      args.push(...fileArgs);
    }

    args.push('--', piPrompt);

    await new Promise<void>((resolve) => {
      this.turnResolve = resolve;
      let finished = false;
      const finish = () => {
        if (finished) return;
        finished = true;
        if (this.turnResolve === resolve) {
          this.turnResolve = null;
        }
        this.completeThinkingIfActive();
        if (!this.cancelledTurns.has(turnId)) {
          this.onEvent({ type: 'status', status: 'idle' });
          this.onEvent({ type: 'done' });
        }
        resolve();
      };

      const child = spawn(this.binaryPath, args, {
        cwd: this.cwd,
        env: { ...process.env, ...this.env, NO_COLOR: '1' },
        stdio: ['ignore', 'pipe', 'pipe'],
      });
      this.childProcess = child;

      let stdoutBuf = '';
      let stderrBuf = '';

      child.stdout?.on('data', (chunk: Buffer) => {
        stdoutBuf += chunk.toString('utf8');
        let nlIdx = stdoutBuf.indexOf('\n');
        while (nlIdx !== -1) {
          const line = stdoutBuf.slice(0, nlIdx);
          stdoutBuf = stdoutBuf.slice(nlIdx + 1);
          this.handleJsonLine(line, turnId);
          nlIdx = stdoutBuf.indexOf('\n');
        }
      });

      child.stderr?.on('data', (chunk: Buffer) => {
        stderrBuf += chunk.toString('utf8');
      });

      child.on('error', (err) => {
        if (this.childProcess === child) this.childProcess = null;
        if (!this.cancelledTurns.has(turnId)) {
          this.onEvent({ type: 'error', message: err.message || 'Failed to spawn pi process' });
        }
        finish();
      });

      child.on('close', (code) => {
        if (this.childProcess === child) this.childProcess = null;
        if (stdoutBuf.trim()) {
          this.handleJsonLine(stdoutBuf, turnId);
          stdoutBuf = '';
        }
        if (code !== 0 && code !== null && !this.cancelledTurns.has(turnId)) {
          if (this.providerSessionId && !this.streamedTextThisTurn) {
            console.warn(`[PiAdapter] Clearing failed resume session=${this.providerSessionId}`);
            this.providerSessionId = null;
          }
          const detail = stderrBuf.trim().slice(-400);
          this.onEvent({
            type: 'error',
            message: detail ? `Pi exited with code ${code}: ${detail}` : `Pi exited with code ${code}`,
          });
        }
        finish();
      });
    });
  }

  public async handleConfirm(): Promise<void> {
    // Pi -p --mode json runs non-interactively; no mid-turn confirmation prompt.
  }

  public async cancel(): Promise<void> {
    const turnId = this.activeTurnId;
    this.cancelledTurns.add(turnId);
    const proc = this.childProcess;
    this.childProcess = null;
    if (proc) {
      this.killProcessGracefully(proc, 'SIGTERM');
    }
    this.onEvent({ type: 'status', status: 'idle' });
    this.onEvent({ type: 'done' });
    this.turnResolve?.();
    this.turnResolve = null;
  }

  public async stop(): Promise<void> {
    await this.cancel();
  }
}
