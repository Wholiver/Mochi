import { spawn, ChildProcess } from 'child_process';
import * as readline from 'readline';
import { BaseAgentAdapter, AgentAdapterOptions, PromptOptions } from './base.js';
import { t } from '../i18n.js';
import { extractPromptReferences, formatPromptReferenceHints } from '../discovery/slashCatalog.js';
import {
  JsonRpcRequest,
  JsonRpcResponse,
  JsonRpcNotification,
  ACP_PROTOCOL_VERSION,
  SessionUpdateParams,
  RequestPermissionParams,
} from '../../../shared/protocol.js';
import { isNoiseLine, formatArgsSummary } from './cliOutputFilter.js';

export class AcpAdapter extends BaseAgentAdapter {
  private process: ChildProcess | null = null;
  private messageIdCounter = 1;
  private pendingRequests = new Map<number | string, { resolve: (res: any) => void; reject: (err: any) => void }>();
  private pendingPermissions = new Map<
    string,
    {
      id: number | string;
      options: Array<{ optionId?: string; kind?: string; name?: string }>;
      resolve: (approved: boolean) => void;
    }
  >();
  private isInitialized = false;
  private isLoadingSession = false;
  private acpSessionId: string | null = null;
  private approvalMode: string | undefined = undefined;
  private collaborationMode: string | undefined = undefined;
  private turnCompleted = true;
  private turnInProgress = false;
  private turnCancelled = false;
  private startPromise: Promise<void> | null = null;
  private activePromptRequestId: number | null = null;
  private thinkingStartTime: number | null = null;
  private thinkingContent = '';
  private toolStartTimes = new Map<string, { tool: string; summary: string; startTime: number }>();

  constructor(options: AgentAdapterOptions) {
    super(options);
    const { mode, approvalMode } = this.extractLaunchOptions();
    this.collaborationMode = mode;
    this.approvalMode = approvalMode;
  }

  private buildOpenCodePermissionEnv(): string | undefined {
    if (this.providerId !== 'opencode') {
      return undefined;
    }
    // When unset or __cli_default__, omit OPENCODE_PERMISSION so OpenCode uses opencode.json(c)
    if (!this.approvalMode || this.approvalMode === '__cli_default__') {
      return undefined;
    }
    const isPlan = this.collaborationMode?.toLowerCase() === 'plan';
    if (this.approvalMode === 'autoApprove') {
      if (isPlan) {
        return JSON.stringify({
          '*': 'allow',
          external_directory: 'allow',
          edit: 'deny',
        });
      }
      return JSON.stringify({ '*': 'allow', external_directory: 'allow' });
    }
    if (this.approvalMode === 'acceptEdits') {
      return JSON.stringify({
        '*': 'ask',
        read: 'allow',
        glob: 'allow',
        grep: 'allow',
        list: 'allow',
        todowrite: 'allow',
        question: 'allow',
        edit: isPlan ? 'deny' : 'allow',
        bash: 'ask',
        webfetch: 'ask',
        websearch: 'ask',
        codesearch: 'ask',
        doom_loop: 'ask',
        external_directory: 'ask',
      });
    }
    // manual: ask for edits, shell commands, web access, and external dirs
    return JSON.stringify({
      '*': 'ask',
      read: 'allow',
      glob: 'allow',
      grep: 'allow',
      list: 'allow',
      todowrite: 'allow',
      question: 'allow',
      edit: isPlan ? 'deny' : 'ask',
      bash: 'ask',
      webfetch: 'ask',
      websearch: 'ask',
      codesearch: 'ask',
      doom_loop: 'ask',
      external_directory: 'ask',
    });
  }

  public async start(): Promise<void> {
    if (this.process && this.isInitialized) return;
    if (this.startPromise) return this.startPromise;
    this.startPromise = this.startInternal().finally(() => {
      this.startPromise = null;
    });
    return this.startPromise;
  }

  private recycleProcess(reason?: string): void {
    const proc = this.process;
    this.process = null;
    this.isInitialized = false;
    this.acpSessionId = null;
    this.turnInProgress = false;
    this.activePromptRequestId = null;
    if (proc) {
      console.warn(`[AcpAdapter] Recycling ACP process (${reason || 'reset'})`);
      this.killProcessGracefully(proc, 'SIGTERM');
    }
    for (const [, pending] of this.pendingRequests) {
      pending.reject(new Error(`ACP process recycled (${reason || 'reset'})`));
    }
    this.pendingRequests.clear();
    this.pendingPermissions.clear();
  }

  private async startInternal(): Promise<void> {
    if (this.process) return;

    const args = ['acp'];
    const openCodePerm = this.buildOpenCodePermissionEnv();
    const spawnedProc = spawn(this.binaryPath, args, {
      cwd: this.cwd,
      env: {
        ...process.env,
        ...this.env,
        ...(openCodePerm && !this.env?.OPENCODE_PERMISSION ? { OPENCODE_PERMISSION: openCodePerm } : {}),
      },
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    this.process = spawnedProc;

    if (spawnedProc.stdout) {
      const rl = readline.createInterface({ input: spawnedProc.stdout, crlfDelay: Infinity });
      rl.on('line', (line) => {
        this.handleStdoutLine(line);
      });
    }

    if (spawnedProc.stderr) {
      spawnedProc.stderr.on('data', (data) => {
        const text = data.toString('utf8');
        console.warn(`[AcpAdapter stderr]: ${text.trim()}`);
      });
    }

    spawnedProc.on('exit', (code, signal) => {
      console.log(`[AcpAdapter] Process exited with code ${code}, signal ${signal}`);
      if (this.process !== spawnedProc) {
        return;
      }
      for (const [, pending] of this.pendingRequests) {
        pending.reject(new Error(`ACP process exited with code ${code}, signal ${signal}`));
      }
      this.pendingRequests.clear();
      this.pendingPermissions.clear();
      this.process = null;
      this.isInitialized = false;
      this.turnInProgress = false;
      if (!this.turnCompleted) {
        this.turnCompleted = true;
        this.onEvent({ type: 'done' });
      }
    });

    spawnedProc.on('error', (err) => {
      console.warn(`[AcpAdapter] Process error: ${err.message}`);
      if (this.process !== spawnedProc) {
        return;
      }
      this.process = null;
      this.isInitialized = false;
      this.acpSessionId = null;
      this.turnInProgress = false;
      for (const [, pending] of this.pendingRequests) {
        pending.reject(err);
      }
      this.pendingRequests.clear();
      this.pendingPermissions.clear();
      if (!this.turnCompleted) {
        this.turnCompleted = true;
        this.onEvent({ type: 'error', message: err.message || 'ACP process error' });
        this.onEvent({ type: 'status', status: 'idle' });
        this.onEvent({ type: 'done' });
      }
    });

    spawnedProc.stdin?.on('error', () => {});

    try {
      // Send initialize
      const initResult = await this.sendRequest(
        'initialize',
        {
          protocolVersion: ACP_PROTOCOL_VERSION,
          clientInfo: {
            name: 'Mochi',
            version: '2.0.0',
          },
          capabilities: {
            streaming: true,
            notifications: true,
            tools: { interception: true },
          },
        },
        45_000
      );

      // Extract explicit --model / -m, --variant, --agent (mode), and --approval-mode from launchArgs when present
      const { model, variant, mode, approvalMode } = this.extractLaunchOptions();
      this.collaborationMode = mode;
      this.approvalMode = approvalMode;

      let loaded = false;
      const canLoadSession = initResult?.agentCapabilities?.loadSession !== false;
      if (this.providerSessionId && canLoadSession) {
        this.isLoadingSession = true;
        try {
          console.log(`[AcpAdapter] resume session=${this.providerSessionId}`);
          await this.sendRequest(
            'session/load',
            {
              sessionId: this.providerSessionId,
              cwd: this.cwd,
              mcpServers: [],
            },
            90_000
          );
          this.acpSessionId = this.providerSessionId;
          loaded = true;
        } catch (err: any) {
          console.warn(`[AcpAdapter] session/load failed for ${this.providerSessionId}, falling back to session/new: ${err?.message || err}`);
          this.providerSessionId = null;
        } finally {
          this.isLoadingSession = false;
        }
      }

      if (!loaded) {
        // Send session/new
        const newResult = await this.sendRequest(
          'session/new',
          {
            sessionId: this.sessionId,
            cwd: this.cwd,
            ...(model ? { model } : {}),
            ...(variant ? { variant } : {}),
            mcpServers: [],
          },
          90_000
        );
        const createdId = typeof newResult?.sessionId === 'string' && newResult.sessionId.trim()
          ? newResult.sessionId.trim()
          : this.sessionId;
        this.acpSessionId = createdId;
        if (!this.providerSessionId) {
          this.providerSessionId = createdId;
          this.onEvent({
            type: 'session_meta',
            providerSessionId: createdId,
          });
        }
      }

      if (this.acpSessionId) {
        if (mode) {
          await this.sendRequest('session/set_config_option', {
            sessionId: this.acpSessionId,
            configId: 'mode',
            value: mode,
          }).catch(() =>
            this.sendRequest('session/set_mode', {
              sessionId: this.acpSessionId,
              modeId: mode,
            }).catch(() => {})
          );
        }
        if (model) {
          await this.sendRequest('session/set_config_option', {
            sessionId: this.acpSessionId,
            configId: 'model',
            value: model,
          }).catch(() => {});
        }
        if (variant) {
          await this.sendRequest('session/set_config_option', {
            sessionId: this.acpSessionId,
            configId: 'effort',
            value: variant,
          }).catch(() => {});
        }
      }

      this.isInitialized = true;
    } catch (err) {
      if (this.process === spawnedProc) {
        this.process = null;
      }
      this.isInitialized = false;
      this.acpSessionId = null;
      try {
        spawnedProc.kill('SIGTERM');
      } catch {}
      throw err;
    }
  }

  private extractLaunchOptions(): {
    model?: string;
    variant?: string;
    mode?: string;
    approvalMode?: string;
  } {
    let model: string | undefined;
    let variant: string | undefined;
    let mode: string | undefined;
    let approvalMode: string | undefined;
    for (let i = 0; i < this.launchArgs.length - 1; i++) {
      if ((this.launchArgs[i] === '--model' || this.launchArgs[i] === '-m') && !model) {
        model = this.launchArgs[i + 1];
      } else if (this.launchArgs[i] === '--variant' && !variant) {
        variant = this.launchArgs[i + 1];
      } else if ((this.launchArgs[i] === '--agent' || this.launchArgs[i] === '--mode') && !mode) {
        mode = this.launchArgs[i + 1];
      } else if (this.launchArgs[i] === '--approval-mode' && !approvalMode) {
        approvalMode = this.launchArgs[i + 1];
      }
    }
    return { model, variant, mode, approvalMode };
  }

  public override setLaunchArgs(args: string[]): void {
    const prev = this.extractLaunchOptions();
    const prevPermEnv = this.buildOpenCodePermissionEnv();
    super.setLaunchArgs(args);
    const next = this.extractLaunchOptions();
    this.collaborationMode = next.mode;
    this.approvalMode = next.approvalMode;
    const nextPermEnv = this.buildOpenCodePermissionEnv();

    // OPENCODE_PERMISSION is read on process launch; if effective permission env changed while idle, recycle ACP process cleanly.
    if (nextPermEnv !== prevPermEnv && this.process && !this.turnInProgress) {
      const oldProc = this.process;
      this.process = null;
      this.isInitialized = false;
      this.acpSessionId = null;
      try {
        oldProc.kill('SIGTERM');
      } catch {}
      return;
    }

    if (this.isInitialized && this.acpSessionId) {
      if (next.model && next.model !== prev.model) {
        this.sendRequest('session/set_config_option', {
          sessionId: this.acpSessionId,
          configId: 'model',
          value: next.model,
        }).catch(() => {});
      }
      if (next.variant && next.variant !== prev.variant) {
        this.sendRequest('session/set_config_option', {
          sessionId: this.acpSessionId,
          configId: 'effort',
          value: next.variant,
        }).catch(() => {});
      }
      if (next.mode && next.mode !== prev.mode) {
        this.sendRequest('session/set_config_option', {
          sessionId: this.acpSessionId,
          configId: 'mode',
          value: next.mode,
        }).catch(() =>
          this.sendRequest('session/set_mode', {
            sessionId: this.acpSessionId!,
            modeId: next.mode,
          }).catch(() => {})
        );
      }
    }
  }

  public override async applyMidSessionCommands(_commands: string[]): Promise<{ ok: boolean; needsInteraction?: boolean }> {
    if (this.isInitialized && this.acpSessionId) {
      return { ok: true, needsInteraction: false };
    }
    return { ok: false, needsInteraction: true };
  }

  private completeThinkingIfActive(): void {
    if (this.thinkingStartTime) {
      const thinkDur = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
      this.onEvent({
        type: 'thinking',
        content: this.thinkingContent,
        duration: thinkDur,
        isComplete: true,
      });
      this.thinkingStartTime = null;
    }
  }

  public async sendPrompt(options: PromptOptions): Promise<void> {
    if (!this.process || !this.isInitialized) {
      await this.start();
    }

    this.thinkingStartTime = null;
    this.thinkingContent = '';
    this.toolStartTimes.clear();
    this.turnCompleted = false;
    this.turnInProgress = true;
    this.turnCancelled = false;
    this.onEvent({ type: 'status', status: 'thinking' });

    const { matchedSkills, matchedPlugins, matchedMcps } = extractPromptReferences(
      options.prompt,
      this.providerId || 'opencode',
      this.cwd
    );
    const acpPromptText =
      options.prompt +
      formatPromptReferenceHints({
        skills: matchedSkills,
        plugins: matchedPlugins,
        mcps: matchedMcps,
        includeSkills: true,
      });

    const promptBlocks: Array<Record<string, unknown>> = [
      { type: 'text', text: acpPromptText },
    ];
    const attachedUris = new Set<string>();
    if (options.images && options.images.length > 0) {
      for (const img of options.images) {
        if (img.data) {
          promptBlocks.push({
            type: 'image',
            data: img.data,
            mimeType: img.mimeType || 'image/png',
          });
        }
      }
    }
    if (options.attachments && options.attachments.length > 0) {
      for (const att of options.attachments) {
        if (att.type === 'image' && att.data) {
          promptBlocks.push({
            type: 'image',
            data: att.data,
            mimeType: att.mimeType || 'image/png',
          });
        } else if (att.path) {
          const uri = att.path.startsWith('file://') ? att.path : `file://${att.path}`;
          attachedUris.add(uri);
          promptBlocks.push({
            type: 'resource_link',
            uri,
            name: att.name || att.path,
            mimeType: att.mimeType,
          });
        }
      }
    }
    for (const skill of matchedSkills) {
      const uri = `file://${skill.path}`;
      if (attachedUris.has(uri)) continue;
      attachedUris.add(uri);
      promptBlocks.push({
        type: 'resource_link',
        uri,
        name: skill.name,
        mimeType: 'text/markdown',
      });
    }

    try {
      await this.sendRequest(
        'session/prompt',
        {
          sessionId: this.acpSessionId || this.sessionId,
          prompt: promptBlocks,
          attachments: options.attachments,
        },
        600_000,
        (reqId) => {
          this.activePromptRequestId = reqId;
        }
      );
      this.activePromptRequestId = null;
      this.turnInProgress = false;
      this.completeThinkingIfActive();
      if (!this.turnCompleted) {
        this.turnCompleted = true;
        this.onEvent({ type: 'status', status: 'idle' });
        this.onEvent({ type: 'done' });
      }
    } catch (err: any) {
      this.activePromptRequestId = null;
      this.turnInProgress = false;
      this.completeThinkingIfActive();
      if (this.turnCancelled) {
        // cancel() already emitted status: idle & done
        return;
      }
      const msg = err?.message || 'Failed to send prompt to ACP agent';
      if (
        msg.includes('timed out') ||
        msg.includes('not running') ||
        msg.includes('exited') ||
        msg.includes('EPIPE') ||
        msg.includes('destroyed')
      ) {
        this.recycleProcess(msg);
      }
      if (!this.turnCompleted) {
        this.turnCompleted = true;
        this.onEvent({
          type: 'error',
          message: msg,
        });
        this.onEvent({ type: 'status', status: 'idle' });
        this.onEvent({ type: 'done' });
      }
    }
  }

  private pickPermissionOptionId(
    options: Array<{ optionId?: string; kind?: string; name?: string }>,
    preferredKinds: string[],
    fallback: string
  ): string {
    for (const kind of preferredKinds) {
      const match = options.find((opt) => (opt.kind === kind || opt.optionId === kind) && typeof opt.optionId === 'string' && opt.optionId);
      if (match?.optionId) return match.optionId;
    }
    return fallback;
  }

  public async handleConfirm(
    confirmationId: string,
    approved: boolean,
    _modifiedCommand?: string,
    extra?: {
      optionId?: string;
      answers?: Record<string, string | string[]>;
      feedback?: string;
    }
  ): Promise<void> {
    const pending = this.pendingPermissions.get(confirmationId);
    if (!pending) return;

    this.pendingPermissions.delete(confirmationId);

    const optionId = extra?.optionId
      ? extra.optionId
      : approved
        ? this.pickPermissionOptionId(pending.options, ['allow_once', 'allow_always'], 'once')
        : this.pickPermissionOptionId(pending.options, ['reject_once', 'reject_always'], 'reject');

    const response: JsonRpcResponse = {
      jsonrpc: '2.0',
      id: pending.id,
      result: {
        outcome: {
          outcome: 'selected',
          optionId,
        },
      },
    };

    this.writeMessage(response);
    if (approved) {
      this.onEvent({ type: 'status', status: 'acting' });
    } else {
      // Turn continues after a rejected permission request until session/prompt completes
      this.onEvent({ type: 'status', status: 'thinking' });
    }
  }

  public async cancel(): Promise<void> {
    this.turnCancelled = true;
    this.turnCompleted = true;
    this.turnInProgress = false;
    this.pendingPermissions.clear();

    const promptReqId = this.activePromptRequestId;
    this.activePromptRequestId = null;
    if (promptReqId !== null) {
      const pending = this.pendingRequests.get(promptReqId);
      if (pending) {
        this.pendingRequests.delete(promptReqId);
        pending.reject(new Error('ACP turn cancelled'));
      }
    }

    this.onEvent({ type: 'status', status: 'idle' });
    this.onEvent({ type: 'done' });

    if (!this.process) return;

    try {
      await this.sendRequest(
        'session/cancel',
        {
          sessionId: this.acpSessionId || this.sessionId,
          reason: 'user_cancelled',
        },
        2_500
      );
    } catch {
      // If session/cancel fails or times out, the ACP process may be wedged; recycle it cleanly.
      this.recycleProcess('cancel_timeout');
    }
  }

  public async stop(): Promise<void> {
    this.turnCancelled = true;
    this.turnCompleted = true;
    this.turnInProgress = false;
    this.activePromptRequestId = null;
    if (this.process) {
      const proc = this.process;
      this.process = null;
      this.killProcessGracefully(proc, 'SIGTERM');
    }
    this.isInitialized = false;
    this.acpSessionId = null;
    for (const [, pending] of this.pendingRequests) {
      pending.reject(new Error('ACP adapter stopped'));
    }
    this.pendingRequests.clear();
    this.pendingPermissions.clear();
  }

  private sendRequest(
    method: string,
    params: any,
    timeoutMs = 30_000,
    onId?: (id: number) => void
  ): Promise<any> {
    return new Promise((resolve, reject) => {
      if (!this.process?.stdin || this.process.stdin.destroyed) {
        reject(new Error(`ACP agent process is not running (${method})`));
        return;
      }
      const id = this.messageIdCounter++;
      onId?.(id);
      const timer = setTimeout(() => {
        if (this.pendingRequests.delete(id)) {
          reject(new Error(`ACP request ${method} (id=${id}) timed out after ${Math.round(timeoutMs / 1000)}s`));
        }
      }, timeoutMs);

      this.pendingRequests.set(id, {
        resolve: (res) => {
          clearTimeout(timer);
          resolve(res);
        },
        reject: (err) => {
          clearTimeout(timer);
          reject(err);
        },
      });

      const request: JsonRpcRequest = {
        jsonrpc: '2.0',
        id,
        method,
        params,
      };

      this.writeMessage(request);
    });
  }

  private writeMessage(obj: any) {
    if (!this.process || !this.process.stdin || this.process.stdin.destroyed) return;
    const str = JSON.stringify(obj) + '\n';
    this.process.stdin.write(str, 'utf8');
  }

  private handleStdoutLine(line: string) {
    const trimmed = line.trim();
    if (!trimmed) return;

    try {
      const message = JSON.parse(trimmed);

      // JSON-RPC Response
      if (message.id !== undefined && (message.result !== undefined || message.error !== undefined)) {
        const pending = this.pendingRequests.get(message.id) ?? (typeof message.id === 'string' ? this.pendingRequests.get(Number(message.id)) : undefined);
        if (pending) {
          this.pendingRequests.delete(message.id);
          if (typeof message.id === 'string') {
            this.pendingRequests.delete(Number(message.id));
          }
          if (message.error) {
            pending.reject(new Error(message.error.message || 'ACP error'));
          } else {
            pending.resolve(message.result);
          }
        }
        return;
      }

      // JSON-RPC Notification: session/update
      if (message.method === 'session/update' && message.params) {
        this.handleSessionUpdate(message.params as SessionUpdateParams);
        return;
      }

      // JSON-RPC Request from Agent: session/request_permission
      if (message.method === 'session/request_permission' && message.id !== undefined) {
        const params = (message.params || {}) as Record<string, any>;
        const options = Array.isArray(params.options) ? params.options : [];
        const toolCall = (params.toolCall || {}) as Record<string, any>;
        const isPlanEdit =
          this.collaborationMode?.toLowerCase() === 'plan' && toolCall.kind === 'edit';
        const isAutoAll =
          this.approvalMode === 'autoApprove' ||
          this.approvalMode === 'yolo' ||
          this.approvalMode === 'auto';
        const isAcceptEdits =
          (this.approvalMode === 'accept-edits' || this.approvalMode === 'acceptEdits') &&
          toolCall.kind === 'edit';
        if ((isAutoAll || isAcceptEdits) && !isPlanEdit) {
          const optionId = this.pickPermissionOptionId(options, ['allow_always', 'allow_once'], 'always');
          this.writeMessage({
            jsonrpc: '2.0',
            id: message.id,
            result: {
              outcome: {
                outcome: 'selected',
                optionId,
              },
            },
          });
          return;
        }

        const rawInput = (toolCall.rawInput || {}) as Record<string, any>;
        const confId = params.permissionId || toolCall.toolCallId || `perm-${message.id}`;
        this.pendingPermissions.set(confId, {
          id: message.id,
          options,
          resolve: () => {},
        });

        const command =
          params.command ||
          (typeof rawInput.command === 'string' ? rawInput.command : undefined) ||
          toolCall.title ||
          params.tool ||
          'Tool execution';
        const reason =
          params.reason ||
          (toolCall.kind ? `Permission: ${toolCall.kind}` : undefined) ||
          (params.riskLevel ? `Risk level: ${params.riskLevel}` : 'Approval required');

        const mappedOptions = options
          .filter((o: any) => o && (o.optionId || o.name))
          .map((o: any) => ({
            id: String(o.optionId || o.kind || o.name || 'allow_once'),
            label: String(o.name || o.optionId || o.kind || t('允许', 'Allow')),
            kind: typeof o.kind === 'string' ? o.kind : undefined,
          }));

        this.onEvent({
          type: 'needs_confirm',
          confirmationId: confId,
          kind: 'permission',
          tool: typeof toolCall.kind === 'string' ? toolCall.kind : params.tool,
          path: typeof rawInput.path === 'string' ? rawInput.path : typeof rawInput.file_path === 'string' ? rawInput.file_path : undefined,
          command: String(command),
          reason: String(reason),
          options: mappedOptions.length > 0 ? mappedOptions : undefined,
        });
        return;
      }
    } catch {
      // Non-JSON line from agent — drop CLI banners / ERROR spam
      if (!isNoiseLine(line)) {
        this.onEvent({
          type: 'narrate',
          content: line + '\n',
        });
      }
    }
  }

  private handleSessionUpdate(params: SessionUpdateParams) {
    if (this.isLoadingSession) {
      return;
    }
    const rawParams = params as unknown as Record<string, any>;
    const inner = (rawParams.update && typeof rawParams.update === 'object' ? rawParams.update : rawParams) as Record<string, any>;
    const kind: string = inner.sessionUpdate || inner.updateType || '';

    switch (kind) {
      case 'agent_message_chunk': {
        this.completeThinkingIfActive();
        const text =
          typeof inner.content === 'string'
            ? inner.content
            : typeof inner.content?.text === 'string'
              ? inner.content.text
              : '';
        if (text) {
          this.onEvent({
            type: 'text_delta',
            content: text,
          });
        }
        break;
      }

      case 'agent_thought_chunk':
      case 'thought_chunk': {
        const thought =
          typeof inner.thought === 'string'
            ? inner.thought
            : typeof inner.content === 'string'
              ? inner.content
              : typeof inner.content?.text === 'string'
                ? inner.content.text
                : '';
        if (!thought) break;
        if (!this.thinkingStartTime) this.thinkingStartTime = Date.now();
        this.thinkingContent += thought;
        const thinkDur = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
        this.onEvent({
          type: 'thinking',
          content: this.thinkingContent,
          duration: thinkDur,
          isComplete: false,
        });
        this.onEvent({
          type: 'status',
          status: 'thinking',
        });
        break;
      }

      case 'tool_call': {
        this.completeThinkingIfActive();
        this.onEvent({
          type: 'status',
          status: 'acting',
        });
        const callId = String(inner.toolCallId || inner.callId || `call-${Date.now()}`);
        const tool = String(inner.title || inner.tool || inner.kind || 'tool');
        const args = (inner.rawInput && typeof inner.rawInput === 'object' ? inner.rawInput : inner.args) || {};
        const summary = formatArgsSummary(args);
        this.toolStartTimes.set(callId, {
          tool,
          summary,
          startTime: Date.now(),
        });
        this.onEvent({
          type: 'tool_call',
          callId,
          tool,
          summary,
          status: 'running',
          duration: 0,
        });
        this.onEvent({
          type: 'tool_start',
          tool,
          callId,
          args,
        });
        break;
      }

      case 'tool_call_update':
      case 'tool_result': {
        const callId = String(inner.toolCallId || inner.callId || '');
        const stored = this.toolStartTimes.get(callId);
        const tool = String(inner.title || stored?.tool || 'tool');
        const args = (inner.rawInput && typeof inner.rawInput === 'object' ? inner.rawInput : undefined);
        const summary = args ? formatArgsSummary(args) : stored?.summary || '';

        if (kind === 'tool_call_update' && inner.status === 'in_progress') {
          if (!stored) {
            this.toolStartTimes.set(callId, {
              tool,
              summary,
              startTime: Date.now(),
            });
          }
          break;
        }

        const duration = stored ? Math.max(0.1, Math.round(((Date.now() - stored.startTime) / 1000) * 10) / 10) : 0.5;
        let resultText = '';
        if (typeof inner.result === 'string') {
          resultText = inner.result;
        } else if (Array.isArray(inner.content)) {
          resultText = inner.content
            .map((c: any) => c?.content?.text || c?.text || '')
            .filter(Boolean)
            .join('\n');
        } else if (inner.rawOutput) {
          resultText =
            typeof inner.rawOutput.output === 'string'
              ? inner.rawOutput.output
              : JSON.stringify(inner.rawOutput);
        }
        const isError = Boolean(inner.isError || inner.status === 'failed');
        const shortOutput = resultText.length > 300 ? resultText.slice(0, 300) + '...' : resultText;
        this.onEvent({
          type: 'tool_call',
          callId,
          tool,
          summary,
          status: isError ? 'failed' : 'completed',
          duration,
          output: shortOutput,
        });
        this.onEvent({
          type: 'tool_result',
          callId,
          result: resultText,
          isError,
        });
        break;
      }

      case 'plan':
      case 'plan_update': {
        const todos = Array.isArray(inner.todos)
          ? inner.todos
          : Array.isArray(inner.entries)
            ? inner.entries.map((e: any, idx: number) => ({
                id: String(idx + 1),
                content: String(e?.content || ''),
                status:
                  e?.status === 'completed' || e?.status === 'in_progress'
                    ? e.status
                    : 'pending',
              }))
            : [];
        this.onEvent({
          type: 'todo_sync',
          todos,
        });
        break;
      }

      case 'turn_complete':
        this.turnCompleted = true;
        this.onEvent({
          type: 'status',
          status: 'idle',
        });
        this.onEvent({
          type: 'done',
        });
        break;

      default: {
        if (
          kind === 'session_info_update' &&
          typeof inner.title === 'string' &&
          inner.title.trim().length > 0
        ) {
          this.onEvent({
            type: 'session_meta',
            providerSessionId: this.providerSessionId ?? undefined,
            title: inner.title.trim(),
          });
        }
        break;
      }
    }
  }
}
