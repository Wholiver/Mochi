import { t } from '../i18n.js';
import {
  SseEvent,
  ChatRequestBody,
  ConfirmRequestBody,
  ExplicitSessionOptions,
  AgentProfile,
  SessionOptionsResponse,
  RollbackRequestBody,
  RollbackResponse,
} from '../../../shared/protocol.js';
import { AgentDiscoveryService } from '../discovery/agents.js';
import { PtyMultiplexer } from '../multiplexer/pty.js';
import { GitWorktreeManager } from './worktree.js';
import { resolveAgentSessionTitle } from './sessionTitle.js';
import {
  CheckpointSnapshot,
  captureWorkingTreeSnapshot,
  restoreWorkingTreeSnapshot,
} from './checkpoint.js';
import { BaseAgentAdapter } from '../adapters/base.js';
import { ClaudeAdapter } from '../adapters/claudeAdapter.js';
import { CodexAdapter } from '../adapters/codexAdapter.js';
import { AcpAdapter } from '../adapters/acpAdapter.js';
import { PiAdapter } from '../adapters/piAdapter.js';
import {
  normalizeProviderId,
  resolveAgentSessionOptionLaunch,
  coerceLegacyThinkingEffort,
  buildMidSessionCommands,
  getAgentSessionOptionCatalog,
} from '../discovery/sessionOptionCatalog.js';

export interface ActiveSession {
  sessionId: string;
  providerId: string;
  cwd: string;
  worktreePath?: string;
  branchName?: string;
  originalRepoRoot?: string;
  adapter: BaseAgentAdapter;
  createdAt: number;
  status: 'running' | 'waiting_confirm' | 'idle' | 'cancelled';
  sessionOptions?: ExplicitSessionOptions;
  /** Provider CLI session/thread id used for Orca-style resume (if any). */
  providerSessionId?: string;
  checkpoints?: CheckpointSnapshot[];
  currentTurn?: {
    thinking?: { content: string; duration: number };
    toolCalls?: Array<{
      callId: string;
      tool: string;
      summary: string;
      status: string;
      duration: number;
      output?: string;
    }>;
  };
}

export class SessionManager {
  private sessions = new Map<string, ActiveSession>();
  private discovery: AgentDiscoveryService;
  private ptyMultiplexer: PtyMultiplexer;
  private worktreeManager: GitWorktreeManager;
  private confirmationToSession = new Map<string, string>();
  private agentProfiles: AgentProfile[] = [];

  constructor(
    discovery: AgentDiscoveryService,
    ptyMultiplexer: PtyMultiplexer,
    worktreeManager: GitWorktreeManager
  ) {
    this.discovery = discovery;
    this.ptyMultiplexer = ptyMultiplexer;
    this.worktreeManager = worktreeManager;
  }

  public setAgentProfiles(profiles: AgentProfile[]): void {
    this.agentProfiles = Array.isArray(profiles) ? profiles : [];
  }

  public getAgentProfiles(): AgentProfile[] {
    return this.agentProfiles;
  }

  public getSession(sessionId: string): ActiveSession | undefined {
    return this.sessions.get(sessionId);
  }

  public getActiveSessionsCount(): number {
    return this.sessions.size;
  }

  public getAllSessions(): Array<{
    sessionId: string;
    providerId: string;
    cwd: string;
    createdAt: number;
    status: string;
    sessionOptions?: ExplicitSessionOptions;
  }> {
    return Array.from(this.sessions.values()).map((s) => ({
      sessionId: s.sessionId,
      providerId: s.providerId,
      cwd: s.cwd,
      createdAt: s.createdAt,
      status: s.status,
      sessionOptions: s.sessionOptions,
    }));
  }

  private resolveProfile(providerId: string): {
    baseAgentId: string;
    profile?: AgentProfile;
  } {
    const profile = this.agentProfiles.find((p) => p.id === providerId);
    if (profile) {
      return { baseAgentId: normalizeProviderId(profile.baseAgentId), profile };
    }
    return { baseAgentId: normalizeProviderId(providerId) };
  }

  public async startChat(
    req: ChatRequestBody,
    onEvent: (event: SseEvent) => void
  ): Promise<void> {
    const { sessionId, prompt, cwd, images, attachments, executionMode, thinkingEffort, worktreeIsolated, providerSessionId } = req;
    const rawProviderId = req.providerId || (req as any).provider || '';
    const { baseAgentId, profile } = this.resolveProfile(rawProviderId);
    const providerId = baseAgentId;
    let workingCwd = cwd || process.cwd();

    // Check if session already exists
    let session = this.sessions.get(sessionId);

    // Always (re)bind the live SSE sink — follow-up turns use a new HTTP response.
    const bindEventSink = (target: ActiveSession) => {
      const wrappedOnEvent = (event: SseEvent) => {
        if (!target.currentTurn) {
          target.currentTurn = { toolCalls: [] };
        }
        if (event.type === 'thinking') {
          target.currentTurn.thinking = {
            content: event.content,
            duration: event.duration || 0,
          };
        } else if (event.type === 'tool_call') {
          if (!target.currentTurn.toolCalls) target.currentTurn.toolCalls = [];
          const existing = target.currentTurn.toolCalls.find((t) => t.callId === event.callId);
          if (existing) {
            existing.status = event.status;
            existing.duration = event.duration !== undefined ? event.duration : existing.duration;
            if (event.output) existing.output = event.output;
            if (event.summary) existing.summary = event.summary;
          } else {
            target.currentTurn.toolCalls.push({
              callId: event.callId,
              tool: event.tool,
              summary: event.summary,
              status: event.status,
              duration: event.duration || 0,
              output: event.output,
            });
          }
        } else if (event.type === 'status') {
          if (event.status === 'thinking' || event.status === 'acting') {
            target.status = 'running';
          } else if (event.status === 'waiting_confirm') {
            target.status = 'waiting_confirm';
          } else if (event.status === 'idle') {
            target.status = 'idle';
          }
        } else if (event.type === 'needs_confirm') {
          target.status = 'waiting_confirm';
          this.confirmationToSession.set(event.confirmationId, sessionId);
        }
        onEvent(event);
      };
      target.adapter.setEventHandler(wrappedOnEvent);
      return wrappedOnEvent;
    };

    if (!session) {
      // If worktree isolation requested, provision an isolated branch
      let worktreeBranch: string | undefined;
      let isolatedPath: string | undefined;
      let originalRepoRoot: string | undefined;
      const catalog = getAgentSessionOptionCatalog(providerId);
      const allowWorktree = catalog?.supportsWorktree !== false && worktreeIsolated;

      if (allowWorktree) {
        try {
          const wt = await this.worktreeManager.createWorktree(sessionId, workingCwd);
          if (wt.worktreePath && wt.worktreePath !== workingCwd) {
            originalRepoRoot = workingCwd;
            isolatedPath = wt.worktreePath;
            worktreeBranch = wt.branchName;
            workingCwd = isolatedPath;
            console.log(`[SessionManager] Spawned isolated worktree at ${isolatedPath} on branch ${worktreeBranch}`);
          }
        } catch (err: any) {
          console.warn('[SessionManager] Worktree creation skipped:', err.message);
        }
      }

      // Discover agent binary
      const agents = await this.discovery.discoverAgents();
      let matchedAgent = providerId ? agents.find((a) => a.id === providerId) : undefined;

      if (!matchedAgent && providerId) {
        // Fallback matching by name or primary binary / alias
        matchedAgent = agents.find(
          (a) =>
            a.id === normalizeProviderId(providerId) ||
            a.name.toLowerCase().includes(providerId.toLowerCase()) ||
            a.id.toLowerCase().includes(providerId.toLowerCase())
        );
      }

      // If user explicitly picked an agent that is not available on this machine
      if (providerId && matchedAgent && (!matchedAgent.isAvailable || !matchedAgent.binaryPath)) {
        const installedList = agents
          .filter((a) => a.isAvailable)
          .map((a) => `• **${a.name}** (${a.tag})`)
          .join('\n');

        onEvent({
          type: 'provider',
          providerId: matchedAgent.id,
        });
        onEvent({
          type: 'text_delta',
          content: t(
            `⚠️ **${matchedAgent.name}** 当前未在本机安装或未配置到系统 PATH 中。\n\n当前系统检测到可用的 CLI Agent：\n${installedList || '（暂无可用 Agent）'}\n\n👉 请在右下角切换到已安装的 Agent（例如 **Claude Code**、**Codex CLI** 或 **OpenCode**）后继续对话。`,
            `⚠️ **${matchedAgent.name}** is not installed or not in PATH.\n\nDetected available CLI Agents:\n${installedList || '(No available Agents)'}\n\n👉 Switch to an installed Agent (e.g. **Claude Code**, **Codex CLI**, or **OpenCode**) in the bottom-left selector to continue.`
          ),
        });
        onEvent({ type: 'status', status: 'idle' });
        onEvent({ type: 'done' });
        return;
      }

      // If still not found, pick first available agent
      if (!matchedAgent || !matchedAgent.isAvailable) {
        matchedAgent = agents.find((a) => a.isAvailable) || agents[0];
      }

      const binaryPath =
        profile?.command ||
        matchedAgent?.binaryPath ||
        this.discovery.findBinary('claude') ||
        'claude';
      const actualProviderId = matchedAgent?.id || 'claude-code';

      // Explicit session options only — never force catalog defaults
      const explicit = coerceLegacyThinkingEffort(
        actualProviderId,
        thinkingEffort,
        req.sessionOptions
      );
      const launchPlan = resolveAgentSessionOptionLaunch(actualProviderId, explicit);
      const profileArgs = profile?.args || [];
      const launchArgs = [...profileArgs, ...launchPlan.args];
      const profileEnv = profile?.env;

      // Notify frontend which provider is active
      onEvent({
        type: 'provider',
        providerId: profile?.id || actualProviderId,
      });

      // Placeholder; rebound via bindEventSink after session object exists
      const adapterOpts = {
        sessionId,
        providerId: actualProviderId,
        binaryPath,
        cwd: workingCwd,
        onEvent,
        launchArgs,
        env: profileEnv,
        ptyMultiplexer: this.ptyMultiplexer,
      };

      // Select adapter based on agent capabilities
      let adapter: BaseAgentAdapter;

      if (matchedAgent?.capabilities.supportsAcp && (actualProviderId === 'opencode' || actualProviderId === 'antigravity')) {
        adapter = new AcpAdapter(adapterOpts);
      } else if (actualProviderId === 'codex') {
        adapter = new CodexAdapter(adapterOpts);
      } else if (
        actualProviderId === 'claude-code' ||
        actualProviderId === 'claude' ||
        actualProviderId === 'cursor'
      ) {
        adapter = new ClaudeAdapter(adapterOpts);
      } else if (actualProviderId === 'pi') {
        adapter = new PiAdapter(adapterOpts);
      } else {
        // Generic CLI runner for other agents (e.g. aider)
        adapter = new CodexAdapter(adapterOpts);
      }

      session = {
        sessionId,
        providerId: profile?.id || actualProviderId,
        cwd: workingCwd,
        worktreePath: isolatedPath,
        branchName: worktreeBranch,
        originalRepoRoot,
        adapter,
        createdAt: Date.now(),
        status: 'running',
        sessionOptions: launchPlan.applied.model || launchPlan.applied.mode || launchPlan.applied.approvalMode || launchPlan.applied.options
          ? launchPlan.applied
          : explicit,
        providerSessionId: providerSessionId || undefined,
      };

      if (providerSessionId) {
        adapter.setProviderSessionId(providerSessionId);
      }

      this.sessions.set(sessionId, session);
      bindEventSink(session);
    } else {
      // If a previous turn on this session is still running or awaiting confirmation,
      // cancel it before rebinding the SSE sink so two turns never race on the same adapter.
      if (session.status === 'running' || session.status === 'waiting_confirm') {
        try {
          await session.adapter.cancel();
        } catch (err: any) {
          console.warn(`[SessionManager] Failed to cancel prior turn on ${sessionId}:`, err?.message || err);
        }
      }
      // Follow-up turn on existing session: point adapter events at this request's SSE.
      bindEventSink(session);
      session.status = 'running';
      if (providerSessionId && !session.providerSessionId) {
        session.providerSessionId = providerSessionId;
        session.adapter.setProviderSessionId(providerSessionId);
      }
      if (req.sessionOptions !== undefined || thinkingEffort !== undefined) {
        const resolved = this.resolveProfile(session.providerId);
        const rawOpts = req.sessionOptions ?? session.sessionOptions;
        const normalizedOpts: ExplicitSessionOptions | undefined = rawOpts
          ? {
              ...(rawOpts.model && rawOpts.model !== '__cli_default__' ? { model: rawOpts.model } : {}),
              ...(rawOpts.mode ? { mode: rawOpts.mode } : {}),
              ...(rawOpts.approvalMode && rawOpts.approvalMode !== '__cli_default__'
                ? { approvalMode: rawOpts.approvalMode }
                : {}),
              ...(rawOpts.options && Object.keys(rawOpts.options).length > 0 ? { options: rawOpts.options } : {}),
            }
          : undefined;
        const explicit = coerceLegacyThinkingEffort(
          resolved.baseAgentId,
          thinkingEffort,
          normalizedOpts
        );
        const launchPlan = resolveAgentSessionOptionLaunch(resolved.baseAgentId, explicit);
        const profileArgs = resolved.profile?.args || [];
        session.adapter.setLaunchArgs([...profileArgs, ...launchPlan.args]);
        session.sessionOptions =
          launchPlan.applied.model || launchPlan.applied.mode || launchPlan.applied.approvalMode || launchPlan.applied.options
            ? launchPlan.applied
            : explicit;
      }
    }

    let effectivePrompt = prompt;
    if (req.contextMentions && req.contextMentions.length > 0) {
      const mentionsDesc = req.contextMentions.map((m) => `[@${m.type}: ${m.label} => ${m.value}]`).join(' ');
      effectivePrompt = `${mentionsDesc}\n\n${effectivePrompt}`;
    }

    // Emit initial session metadata so the UI immediately knows the active agent
    onEvent({
      type: 'session_meta',
      providerId: session.providerId,
      providerSessionId: session.providerSessionId,
    });

    // Pass prompt to adapter (adapters resolve when the turn finishes).
    // Follow-ups reuse the same adapter instance so Codex/Claude can resume
    // via providerSessionId (Orca getAgentResumeArgv pattern).
    const priorProviderSession = session.adapter.getProviderSessionId();
    if (priorProviderSession) {
      console.log(
        `[SessionManager] follow-up with provider resume id=${priorProviderSession} agent=${session.providerId}`
      );
    }
    // Capture a non-invasive pre-turn Git working tree snapshot for safe rollback
    const cpId = `cp-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
    const snapshot = await captureWorkingTreeSnapshot(session.cwd, cpId);
    if (!session.checkpoints) session.checkpoints = [];
    if (snapshot) {
      session.checkpoints.push(snapshot);
      if (session.checkpoints.length > 20) {
        session.checkpoints.shift();
      }
    }
    onEvent({
      type: 'checkpoint',
      checkpointId: cpId,
      turnIndex: session.checkpoints.length,
      canRevertFiles: Boolean(snapshot),
      providerId: session.providerId,
    });

    try {
      await session.adapter.sendPrompt({
        prompt: effectivePrompt,
        images,
        attachments: attachments?.map((a) => ({
          type: a.type,
          name: a.name,
          path: a.path,
          mimeType: a.mimeType,
          data: a.data,
          content: a.content,
        })),
      });
    } finally {
      if (session.status === 'running' || session.status === 'waiting_confirm') {
        session.status = 'idle';
      }
    }
    const nextProviderSession = session.adapter.getProviderSessionId();
    if (nextProviderSession) {
      session.providerSessionId = nextProviderSession;
    }

    const agentTitle = resolveAgentSessionTitle(
      session.providerId,
      session.providerSessionId
    );
    if (session.providerSessionId || agentTitle) {
      onEvent({
        type: 'session_meta',
        providerId: session.providerId,
        providerSessionId: session.providerSessionId,
        ...(agentTitle ? { title: agentTitle } : {}),
      });
    }
  }

  public async applySessionOptions(
    sessionId: string,
    sessionOptions: ExplicitSessionOptions
  ): Promise<SessionOptionsResponse> {
    const session = this.sessions.get(sessionId);
    if (!session) {
      return {
        success: false,
        sessionId,
        applied: sessionOptions,
        needsTerminalInteraction: true,
      };
    }

    const { baseAgentId, profile } = this.resolveProfile(session.providerId);
    const nextModel =
      sessionOptions.model === '__cli_default__'
        ? undefined
        : sessionOptions.model ?? session.sessionOptions?.model;
    const nextApprovalMode =
      sessionOptions.approvalMode === '__cli_default__'
        ? undefined
        : sessionOptions.approvalMode ?? session.sessionOptions?.approvalMode;
    const merged: ExplicitSessionOptions = {
      ...(nextModel ? { model: nextModel } : {}),
      ...(sessionOptions.mode ?? session.sessionOptions?.mode
        ? { mode: sessionOptions.mode ?? session.sessionOptions?.mode }
        : {}),
      ...(nextApprovalMode ? { approvalMode: nextApprovalMode } : {}),
      options: {
        ...(session.sessionOptions?.options || {}),
        ...(sessionOptions.options || {}),
      },
    };
    if (merged.options && Object.keys(merged.options).length === 0) {
      delete merged.options;
    }

    session.sessionOptions = merged;
    const launchPlan = resolveAgentSessionOptionLaunch(baseAgentId, merged);
    const profileArgs = profile?.args || [];
    session.adapter.setLaunchArgs([...profileArgs, ...launchPlan.args]);
    const commands = buildMidSessionCommands(baseAgentId, sessionOptions);
    const result = await session.adapter.applyMidSessionCommands(commands);

    return {
      success: result.ok,
      sessionId,
      applied: merged,
      midSessionCommands: commands,
      needsTerminalInteraction: result.needsInteraction,
    };
  }

  public async confirm(body: ConfirmRequestBody): Promise<boolean> {
    const { confirmationId, approved, modifiedCommand, optionId, answers, feedback } = body;
    const sessionId = this.confirmationToSession.get(confirmationId);
    if (!sessionId) {
      console.warn(`[SessionManager] Confirmation ${confirmationId} has no associated session`);
      return false;
    }

    const session = this.sessions.get(sessionId);
    if (!session) {
      this.confirmationToSession.delete(confirmationId);
      return false;
    }

    await session.adapter.handleConfirm(confirmationId, approved, modifiedCommand, {
      optionId,
      answers,
      feedback,
    });
    this.confirmationToSession.delete(confirmationId);
    return true;
  }

  public async rollback(body: RollbackRequestBody): Promise<RollbackResponse> {
    const { sessionId, checkpointId, numTurns } = body;
    const session = this.sessions.get(sessionId);
    if (!session) {
      return {
        success: false,
        sessionId,
        message: t('会话未在网关激活（可能已重启）', 'Session is not active on the gateway (it may have restarted)'),
      };
    }

    const snapshots = session.checkpoints || [];
    const targetIdx = checkpointId
      ? snapshots.findIndex((s) => s.id === checkpointId)
      : snapshots.length - 1;

    if (targetIdx < 0 || !snapshots[targetIdx]) {
      return {
        success: false,
        sessionId,
        message: t('当前工作区未处于 Git 仓库中或没有可用的安全快照', 'Workspace is not a Git repository or has no safe snapshot'),
      };
    }

    const targetSnapshot = snapshots[targetIdx];
    const turnsToDrop = Math.max(1, numTurns ?? snapshots.length - targetIdx);

    // 1. Trigger native provider turn/file rollback (Codex thread/rollback or Claude rewind_files)
    const adapterRes = await session.adapter.rollbackTurn({
      checkpointId: targetSnapshot.id,
      numTurns: turnsToDrop,
    });
    if (!adapterRes.success) {
      return {
        success: false,
        sessionId,
        message: adapterRes.message || t('Agent 协议回滚失败', 'Agent protocol rollback failed'),
      };
    }

    // 2. Safely restore only the working tree files modified since targetSnapshot
    const restoreRes = await restoreWorkingTreeSnapshot(targetSnapshot);
    if (!restoreRes.success) {
      return {
        success: false,
        sessionId,
        message: restoreRes.error || t('工作区文件快照恢复失败', 'Failed to restore workspace file snapshot'),
      };
    }

    // Trim snapshots after the restored checkpoint
    session.checkpoints = snapshots.slice(0, targetIdx);

    return {
      success: true,
      sessionId,
      revertedFiles: restoreRes.revertedFiles,
    };
  }

  public async cancel(sessionId?: string): Promise<boolean> {
    if (sessionId) {
      const session = this.sessions.get(sessionId);
      if (session) {
        session.status = 'cancelled';
        for (const [confId, sid] of this.confirmationToSession.entries()) {
          if (sid === sessionId) this.confirmationToSession.delete(confId);
        }
        await session.adapter.cancel();
        this.ptyMultiplexer.killSession(sessionId, 'SIGINT');
        return true;
      }
      return false;
    }

    // Cancel all active sessions
    this.confirmationToSession.clear();
    for (const [id, session] of this.sessions.entries()) {
      session.status = 'cancelled';
      await session.adapter.cancel();
      this.ptyMultiplexer.killSession(id, 'SIGINT');
    }
    return true;
  }

  public async teardownSession(sessionId: string): Promise<void> {
    const session = this.sessions.get(sessionId);
    if (session) {
      try {
        await session.adapter.stop();
      } catch (err: any) {
        console.warn(`[SessionManager] Error stopping adapter for ${sessionId}:`, err?.message || err);
      }
      try {
        this.ptyMultiplexer.killSession(sessionId, 'SIGTERM');
      } catch (err: any) {
        console.warn(`[SessionManager] Error killing pty for ${sessionId}:`, err?.message || err);
      }
      if (session.worktreePath) {
        try {
          await this.worktreeManager.cleanupWorktree(sessionId, session.originalRepoRoot || session.cwd);
        } catch (err: any) {
          console.warn(`[SessionManager] Error cleaning worktree for ${sessionId}:`, err?.message || err);
        }
      }
      this.sessions.delete(sessionId);
    }
  }

  public async teardownAll(): Promise<void> {
    for (const id of Array.from(this.sessions.keys())) {
      await this.teardownSession(id);
    }
  }
}
