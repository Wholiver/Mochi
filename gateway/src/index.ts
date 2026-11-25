import http from 'http';
import path from 'path';
import fs from 'fs';
import os from 'os';
import express, { Request, Response } from 'express';
import cors from 'cors';
import { WebSocketServer, WebSocket } from 'ws';
import {
  HealthResponse,
  AgentsListResponse,
  AccountCenterResponse,
  ChatRequestBody,
  ConfirmRequestBody,
  ConfirmResponse,
  CancelRequestBody,
  CancelResponse,
  SessionOptionsRequestBody,
  AgentProfile,
  DiscoveredAgent,
  SseEvent,
} from '../../shared/protocol.js';
import { AgentDiscoveryService } from './discovery/agents.js';
import { collectAccountBindings } from './discovery/accountBinding.js';
import {
  AccountAuthAction,
  cleanupAccountBackgroundTasks,
  getInstallStatus,
  invalidateConnectCatalogCache,
  performAccountAction,
  testProviderConnection,
  updateAccountConfig,
} from './discovery/accountConfig.js';
import { LocalTelemetryAggregator } from './telemetry/aggregator.js';
import { PtyMultiplexer } from './multiplexer/pty.js';
import { GitWorktreeManager } from './session/worktree.js';
import { SessionManager } from './session/manager.js';
import { generateAgentSessionTitle } from './session/sessionTitle.js';
import { detectAgentSessions, detectAgentSessionsWithMeta } from './session/agentSessionHarvester.js';
import {
  getAgentSessionOptionCatalog,
  normalizeProviderId,
  setRuntimeSessionOptionCatalog,
} from './discovery/sessionOptionCatalog.js';
import { discoverSessionOptions } from './discovery/sessionOptionDiscovery.js';
import { discoverSlashCatalog } from './discovery/slashCatalog.js';
import {
  getExtensionCatalog,
  installExtension,
  uninstallExtension,
} from './discovery/extensionInstaller.js';
import { normalizeLang, runWithLang, t } from './i18n.js';

const PORT = parseInt(process.env.PORT || '4096', 10);
const HOST = '127.0.0.1';

const app = express();
app.use(cors());
app.use(express.json({ limit: '50mb' }));
app.use((req, _res, next) => {
  const lang = normalizeLang(req.headers['x-mochi-lang'] ?? req.query?.lang);
  runWithLang(lang, next);
});



const server = http.createServer(app);
const wss = new WebSocketServer({ noServer: true });

// Services
const discoveryService = new AgentDiscoveryService();
const telemetryAggregator = new LocalTelemetryAggregator();
const ptyMultiplexer = new PtyMultiplexer();
const worktreeManager = new GitWorktreeManager();
const sessionManager = new SessionManager(discoveryService, ptyMultiplexer, worktreeManager);
const SETTINGS_FILE = path.join(os.homedir(), '.cache', 'mochi', 'settings.json');

// 1. Health (instant liveness check — never block on CLI discovery)
app.get('/health', (_req: Request, res: Response) => {
  const cached = discoveryService.getCachedAgents();
  const availableCount = cached ? cached.filter((a) => a.isAvailable).length : 0;

  const payload: HealthResponse = {
    status: 'ok',
    uptime: Math.floor(process.uptime()),
    version: '2.0.0',
    activeSessions: sessionManager.getActiveSessionsCount(),
    detectedAgentsCount: availableCount,
  };
  res.json(payload);
});

function loadSettingsFile(): Record<string, unknown> {
  try {
    if (fs.existsSync(SETTINGS_FILE)) {
      const parsed = JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8'));
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        return parsed as Record<string, unknown>;
      }
    }
  } catch {}
  return {};
}

function hydrateProfilesFromSettings(): void {
  const settings = loadSettingsFile();
  const profiles = Array.isArray(settings.agentProfiles)
    ? (settings.agentProfiles as AgentProfile[])
    : [];
  sessionManager.setAgentProfiles(profiles);
}

async function expandAgentsWithProfiles(agents: DiscoveredAgent[]): Promise<DiscoveredAgent[]> {
  const profiles = sessionManager.getAgentProfiles();
  const expanded = [...agents];
  for (const profile of profiles) {
    const base = agents.find((a) => a.id === normalizeProviderId(profile.baseAgentId));
    if (!base) continue;
    let sessionOptions = getAgentSessionOptionCatalog(base.id) || base.sessionOptions;
    let sessionOptionsSource = base.sessionOptionsSource;
    if (profile.command && (!sessionOptions || sessionOptions.models.length === 0)) {
      try {
        const discovered = await discoverSessionOptions(base.id, profile.command);
        if (discovered.catalog.models.length > 0 || !sessionOptions) {
          sessionOptions = discovered.catalog;
          sessionOptionsSource = discovered.source;
          setRuntimeSessionOptionCatalog(base.id, discovered.catalog);
        }
      } catch {}
    }
    expanded.push({
      ...base,
      id: profile.id,
      name: profile.label || `${base.name} (${profile.id})`,
      tag: 'Profile',
      isAvailable: Boolean(profile.command || base.isAvailable),
      isProfile: true,
      baseAgentId: base.id,
      sessionOptions,
      sessionOptionsSource,
      binaryPath: profile.command || base.binaryPath,
    });
  }
  return expanded;
}

// 2. Discover Agents
app.get('/api/agents', async (req: Request, res: Response) => {
  const force = req.query.force === 'true';
  hydrateProfilesFromSettings();
  const agents = await discoveryService.discoverAgents(force);
  const expanded = await expandAgentsWithProfiles(agents);
  const settings = loadSettingsFile();
  const configuredId =
    typeof settings.activeProviderId === 'string'
      ? normalizeProviderId(settings.activeProviderId)
      : '';
  const firstAvailable = expanded.find((a) => a.isAvailable);
  const activeProviderId =
    (configuredId && expanded.some((a) => a.id === configuredId) ? configuredId : '') ||
    (firstAvailable ? firstAvailable.id : 'claude-code');

  const payload: AgentsListResponse = {
    activeProviderId,
    agents: expanded,
    profiles: sessionManager.getAgentProfiles(),
  };
  res.json(payload);
});

// 2a. User Center — plan / limits / local API bindings for Claude & Codex
app.get('/api/account', async (req: Request, res: Response) => {
  try {
    const force = req.query.force === 'true';
    if (force) {
      invalidateConnectCatalogCache();
    }
    hydrateProfilesFromSettings();
    const agents = await discoveryService.discoverAgents(force);
    const settings = loadSettingsFile();
    const configuredId =
      typeof settings.activeProviderId === 'string'
        ? normalizeProviderId(settings.activeProviderId)
        : '';
    const firstAvailable = agents.find((a) => a.isAvailable);
    const activeProviderId =
      (configuredId && agents.some((a) => a.id === configuredId) ? configuredId : '') ||
      (firstAvailable ? firstAvailable.id : 'claude-code');

    const bindings = await collectAccountBindings(agents);
    const payload: AccountCenterResponse = {
      activeProviderId,
      gatewayConnected: true,
      bindings,
      refreshedAt: new Date().toISOString(),
    };
    res.json(payload);
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Failed to collect account bindings' });
  }
});

// 2a2. Update Claude / Codex local config from User Center
app.post('/api/account/config', async (req: Request, res: Response) => {
  try {
    const agentId = normalizeProviderId(String(req.body?.agentId || ''));
    if (!agentId) {
      return res.status(400).json({ ok: false, message: 'Missing agentId' });
    }

    const rawSettings =
      req.body?.settings && typeof req.body.settings === 'object' && !Array.isArray(req.body.settings)
        ? (req.body.settings as Record<string, string | boolean | null>)
        : undefined;

    const result = updateAccountConfig({
      agentId,
      model: typeof req.body?.model === 'string' ? req.body.model : undefined,
      effort: typeof req.body?.effort === 'string' ? req.body.effort : undefined,
      baseUrl: typeof req.body?.baseUrl === 'string' ? req.body.baseUrl : undefined,
      apiKey: typeof req.body?.apiKey === 'string' ? req.body.apiKey : undefined,
      clearApiKey: req.body?.clearApiKey === true,
      settings: rawSettings,
    });

    if (result.ok) {
      discoveryService.invalidateCache();
    }

    let activeProviderId: string | undefined;
    if (req.body?.setActive === true && result.ok) {
      const existing = loadSettingsFile();
      const merged = { ...existing, activeProviderId: agentId };
      const dir = path.dirname(SETTINGS_FILE);
      if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
      fs.writeFileSync(SETTINGS_FILE, JSON.stringify(merged, null, 2), 'utf8');
      activeProviderId = agentId;
    }

    // Return immediately after local writes. Full agent discovery + Codex live
    // account probes can take 15–20s and would trip the client's save timeout;
    // the app refreshes /api/account asynchronously after this response.
    res.json({
      ok: result.ok,
      message: result.message,
      activeProviderId,
      editable: result.editable,
    });
  } catch (err: any) {
    res.status(500).json({ ok: false, message: err?.message || 'Failed to update account config' });
  }
});

// 2a3. Account OAuth & install actions: login / switch_account / logout / install
app.post('/api/account/action', async (req: Request, res: Response) => {
  try {
    const agentId = normalizeProviderId(String(req.body?.agentId || ''));
    const action = String(req.body?.action || '') as AccountAuthAction;
    if (!agentId || !['login', 'logout', 'switch_account', 'install', 'cancel_install'].includes(action)) {
      return res.status(400).json({ ok: false, message: 'Invalid agentId or action' });
    }

    const agents = await discoveryService.discoverAgents(false);
    const matched = agents.find((a) => normalizeProviderId(a.id) === agentId);
    const provider =
      typeof req.body?.provider === 'string' ? req.body.provider.trim() : undefined;
    const method = typeof req.body?.method === 'string' ? req.body.method.trim() : undefined;
    const result = await performAccountAction(agentId, action, matched?.binaryPath, {
      provider,
      method,
    });
    if (result.ok) {
      discoveryService.invalidateCache();
    }

    const refreshedAgents = await discoveryService.discoverAgents(action === 'install');
    const targetAgents = refreshedAgents.filter((a) => normalizeProviderId(a.id) === agentId);
    const bindings = await collectAccountBindings(targetAgents.length ? targetAgents : refreshedAgents);
    const binding = bindings.find((b) => b.agentId === agentId);

    res.json({
      ok: result.ok,
      message: result.message,
      binding,
    });
  } catch (err: any) {
    res.status(500).json({ ok: false, message: err?.message || 'Failed to run account action' });
  }
});

// 2a4. Poll background CLI install progress
app.get('/api/account/install-status', (req: Request, res: Response) => {
  const agentId = normalizeProviderId(String(req.query.agentId || ''));
  if (!agentId) {
    return res.status(400).json({ error: 'agentId required' });
  }
  res.json(getInstallStatus(agentId));
});

// 2a5. Test custom provider endpoint & credentials
app.post('/api/account/test-provider', async (req: Request, res: Response) => {
  try {
    const result = await testProviderConnection({
      agentId: typeof req.body?.agentId === 'string' ? req.body.agentId : undefined,
      providerId: typeof req.body?.providerId === 'string' ? req.body.providerId : undefined,
      baseUrl: typeof req.body?.baseUrl === 'string' ? req.body.baseUrl : undefined,
      apiKey: typeof req.body?.apiKey === 'string' ? req.body.apiKey : undefined,
      apiType: typeof req.body?.apiType === 'string' ? req.body.apiType : undefined,
      model: typeof req.body?.model === 'string' ? req.body.model : undefined,
    });
    res.json(result);
  } catch (err: any) {
    res.status(500).json({ ok: false, message: err?.message || t('测试连接失败', 'Connection test failed') });
  }
});

// 2b. Providers list & doctor test for UI settings
app.get('/api/providers', async (req: Request, res: Response) => {
  const force = req.query.force === 'true';
  const agents = await discoveryService.discoverAgents(force);
  res.json({
    ok: true,
    providers: agents.map((a) => ({
      id: a.id,
      name: a.name,
      available: a.isAvailable,
      path: a.binaryPath,
      version: a.version,
    })),
  });
});

app.post('/api/test-provider', async (req: Request, res: Response) => {
  const providerId = normalizeProviderId((req.body?.providerId as string) || '');
  const agents = await discoveryService.discoverAgents(false);
  const profiles = sessionManager.getAgentProfiles();
  const profile = profiles.find((p) => p.id === providerId || p.id.toLowerCase() === providerId);
  const lookupId = profile ? normalizeProviderId(profile.baseAgentId) : providerId;
  const matched = agents.find(
    (a) =>
      a.id.toLowerCase() === lookupId ||
      a.name.toLowerCase().includes(lookupId) ||
      lookupId.includes(a.id.toLowerCase())
  );
  if (matched && matched.isAvailable) {
    res.json({ ok: true, version: matched.version, binaryPath: profile?.command || matched.binaryPath });
  } else if (matched) {
    res.json({ ok: false, error: t(`${matched.name} 已发现但未就绪: ${matched.binaryPath}`, `${matched.name} was found but is not ready: ${matched.binaryPath}`) });
  } else {
    res.json({ ok: false, error: t(`未在本机 PATH 或常用路径检测到 ${providerId} CLI`, `${providerId} CLI not found in PATH or common locations`) });
  }
});

// 2c. Mid-session option apply (model / effort slash commands)
app.post('/api/session-options', async (req: Request, res: Response) => {
  const body = req.body as SessionOptionsRequestBody;
  if (!body?.sessionId || !body.sessionOptions) {
    res.status(400).json({ error: 'Missing sessionId or sessionOptions' });
    return;
  }
  const result = await sessionManager.applySessionOptions(body.sessionId, body.sessionOptions);
  res.json(result);
});

// 2d. Slash Command / Skill / Plugin / MCP Catalog (per agent platform)
app.get('/api/slash-catalog', (req: Request, res: Response) => {
  try {
    const rawAgentId = String(req.query.agentId || 'claude-code').trim();
    const cwd = typeof req.query.cwd === 'string' ? req.query.cwd : undefined;
    const profiles = sessionManager.getAgentProfiles();
    const matchedProfile = profiles.find(
      (p) => p.id === rawAgentId || p.id.toLowerCase() === rawAgentId.toLowerCase()
    );
    const baseAgentId = matchedProfile ? matchedProfile.baseAgentId : rawAgentId;
    const catalog = discoverSlashCatalog(baseAgentId, cwd);
    res.json(catalog);
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Failed to discover slash catalog' });
  }
});

// 2e. Extension (Skill / Plugin / MCP) Catalog & Installer (per agent platform)
app.get('/api/extensions/catalog', async (req: Request, res: Response) => {
  try {
    const rawAgentId = String(req.query.agentId || 'claude-code').trim();
    const cwd = typeof req.query.cwd === 'string' ? req.query.cwd : undefined;
    const query = typeof req.query.q === 'string' ? req.query.q : undefined;
    const cursor = typeof req.query.cursor === 'string' ? req.query.cursor : undefined;
    const skillPage =
      typeof req.query.skillPage === 'string' && !isNaN(Number(req.query.skillPage))
        ? Number(req.query.skillPage)
        : undefined;
    const pluginPage =
      typeof req.query.pluginPage === 'string' && !isNaN(Number(req.query.pluginPage))
        ? Number(req.query.pluginPage)
        : undefined;
    const rawCategory = typeof req.query.category === 'string' ? req.query.category : 'all';
    const category =
      rawCategory === 'skill' || rawCategory === 'plugin' || rawCategory === 'mcp'
        ? rawCategory
        : 'all';
    const profiles = sessionManager.getAgentProfiles();
    const matchedProfile = profiles.find(
      (p) => p.id === rawAgentId || p.id.toLowerCase() === rawAgentId.toLowerCase()
    );
    const baseAgentId = matchedProfile ? matchedProfile.baseAgentId : rawAgentId;
    const result = await getExtensionCatalog({
      agentId: baseAgentId,
      cwd,
      query,
      category,
      cursor,
      skillPage,
      pluginPage,
    });
    res.json(result);
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Failed to load extension catalog' });
  }
});

app.post('/api/extensions/install', async (req: Request, res: Response) => {
  try {
    const body = req.body || {};
    const rawAgentId = String(body.agentId || 'claude-code').trim();
    const profiles = sessionManager.getAgentProfiles();
    const matchedProfile = profiles.find(
      (p) => p.id === rawAgentId || p.id.toLowerCase() === rawAgentId.toLowerCase()
    );
    const baseAgentId = matchedProfile ? matchedProfile.baseAgentId : rawAgentId;
    const result = await installExtension({
      ...body,
      agentId: baseAgentId,
    });
    res.status(result.ok ? 200 : 400).json(result);
  } catch (err: any) {
    res.status(500).json({ ok: false, message: err?.message || 'Failed to install extension' });
  }
});

app.post('/api/extensions/uninstall', async (req: Request, res: Response) => {
  try {
    const body = req.body || {};
    const rawAgentId = String(body.agentId || 'claude-code').trim();
    const profiles = sessionManager.getAgentProfiles();
    const matchedProfile = profiles.find(
      (p) => p.id === rawAgentId || p.id.toLowerCase() === rawAgentId.toLowerCase()
    );
    const baseAgentId = matchedProfile ? matchedProfile.baseAgentId : rawAgentId;
    const result = await uninstallExtension({
      ...body,
      agentId: baseAgentId,
    });
    res.status(result.ok ? 200 : 400).json(result);
  } catch (err: any) {
    res.status(500).json({ ok: false, message: err?.message || 'Failed to uninstall extension' });
  }
});

// 3. Telemetry Heatmap
app.get('/api/telemetry/heatmap', async (req: Request, res: Response) => {
  const weeksParam = parseInt(req.query.weeks as string, 10);
  const weeks = isNaN(weeksParam) || weeksParam <= 0 ? 22 : weeksParam;

  try {
    const data = await telemetryAggregator.getHeatmap(weeks);
    res.json(data);
  } catch (err: any) {
    console.error('[Gateway] Failed to aggregate telemetry:', err);
    res.status(500).json({ error: err.message || 'Failed to aggregate telemetry' });
  }
});

// 4. Chat SSE Stream
app.post('/api/chat', async (req: Request, res: Response) => {
  const body = req.body as ChatRequestBody;

  if (!body || !body.prompt) {
    res.status(400).json({ error: 'Missing prompt in request body' });
    return;
  }

  telemetryAggregator.clearCache();

  const sessionId = body.sessionId || `sess-${Date.now()}`;
  body.sessionId = sessionId;

  // Set SSE Headers
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache, no-transform');
  res.setHeader('Connection', 'keep-alive');
  res.setHeader('X-Accel-Buffering', 'no');
  res.flushHeaders?.();

  let isClientConnected = true;
  let turnEnded = false;
  res.on('close', () => {
    isClientConnected = false;
    if (!turnEnded) {
      console.warn(`[Gateway] SSE client disconnected mid-turn for ${sessionId}, cancelling active turn`);
      sessionManager.cancel(sessionId).catch(() => {});
    }
  });

  // Periodic SSE comment heartbeat prevents idle URLSession/proxy timeouts during long tool runs.
  const keepaliveTimer = setInterval(() => {
    if (!isClientConnected || turnEnded) return;
    try {
      res.write(': keepalive\n\n');
    } catch {
      isClientConnected = false;
    }
  }, 15_000);
  keepaliveTimer.unref?.();

  const sendSse = (event: SseEvent) => {
    if (!isClientConnected) return;
    try {
      const data = `data: ${JSON.stringify(event)}\n\n`;
      res.write(data);
    } catch {}
  };

  try {
    await sessionManager.startChat(body, sendSse);
  } catch (err: any) {
    console.error(`[Gateway] Error during chat session ${sessionId}:`, err);
    sendSse({
      type: 'error',
      message: err.message || 'Agent chat error',
    });
    sendSse({ type: 'done' });
  } finally {
    turnEnded = true;
    clearInterval(keepaliveTimer);
    // Close SSE so the client finishes the turn and can send the next prompt.
    try {
      if (isClientConnected) res.end();
    } catch {}
  }
});

// 5. Confirm Tool / Command
app.post('/api/confirm', async (req: Request, res: Response) => {
  const body = req.body as ConfirmRequestBody;
  if (!body || !body.confirmationId) {
    res.status(400).json({ error: 'Missing confirmationId' });
    return;
  }

  const success = await sessionManager.confirm(body);
  const response: ConfirmResponse = {
    success,
    confirmationId: body.confirmationId,
    approved: Boolean(body.approved),
  };
  res.json(response);
});

// 6. Cancel Session
app.post('/api/cancel', async (req: Request, res: Response) => {
  const body = req.body as CancelRequestBody;
  const success = await sessionManager.cancel(body?.sessionId);
  const response: CancelResponse = {
    success,
    sessionId: body?.sessionId,
  };
  res.json(response);
});

// 6a. Safe Checkpoint Rollback
app.post('/api/rollback', async (req: Request, res: Response) => {
  const body = req.body as { sessionId?: string; checkpointId?: string; numTurns?: number };
  if (!body?.sessionId) {
    res.status(400).json({ success: false, sessionId: '', message: 'Missing sessionId' });
    return;
  }
  const response = await sessionManager.rollback({
    sessionId: body.sessionId,
    checkpointId: body.checkpointId,
    numTurns: body.numTurns,
  });
  res.json(response);
});

// 6b. Generate / Resolve Agent Session Title
app.post('/api/session/title', async (req: Request, res: Response) => {
  const body = (req.body || {}) as {
    providerId?: string;
    providerSessionId?: string;
    userPrompt?: string;
    assistantReply?: string;
  };
  const providerId = typeof body.providerId === 'string' ? body.providerId : '';
  const agents = await discoveryService.discoverAgents(false);
  const agent = agents.find((a) => a.id === providerId || a.baseAgentId === providerId);
  const primaryProviderId = agent?.baseAgentId || providerId;
  const fallbackProviders = agents
    .filter((a) => Boolean(a.binaryPath) && (a.baseAgentId || a.id) !== primaryProviderId)
    .map((a) => ({ providerId: a.baseAgentId || a.id, binaryPath: a.binaryPath as string }))
    .sort((a, b) => (a.providerId === 'codex' ? -1 : b.providerId === 'codex' ? 1 : 0));
  const title = await generateAgentSessionTitle({
    providerId: primaryProviderId,
    providerSessionId: body.providerSessionId,
    binaryPath: agent?.binaryPath,
    fallbackProviders,
    userPrompt: body.userPrompt,
    assistantReply: body.assistantReply,
  });
  res.json({ title: title ?? null });
});

// 6c. Harvest / Auto-detect External Agent Sessions
app.get('/api/agent-sessions', async (req: Request, res: Response) => {
  const workspacePath = typeof req.query.workspace === 'string' ? req.query.workspace : undefined;
  const providerId = typeof req.query.providerId === 'string' ? req.query.providerId : undefined;
  const limit = req.query.limit ? parseInt(String(req.query.limit), 10) : 50;
  try {
    let providerIds: string[] | undefined = providerId ? [providerId] : undefined;
    if (!providerIds) {
      const agents = await discoveryService.discoverAgents(false);
      const installed = agents.filter((a) => Boolean(a.binaryPath)).map((a) => a.id);
      if (installed.length > 0) {
        providerIds = installed;
      }
    }
    const result = await detectAgentSessionsWithMeta({
      workspacePath,
      providerIds,
      limit: Number.isFinite(limit) ? limit : 50,
    });
    res.json({ sessions: result.sessions, activeIdsByProvider: result.activeIdsByProvider });
  } catch (err: any) {
    res.status(500).json({ error: err.message, sessions: [] });
  }
});

app.post('/api/agent-sessions/detect', async (req: Request, res: Response) => {
  const body = req.body || {};
  const workspacePath = typeof body.workspacePath === 'string' ? body.workspacePath : undefined;
  const providerIds = Array.isArray(body.providerIds) ? body.providerIds : undefined;
  const limit = body.limit ? parseInt(String(body.limit), 10) : 50;
  try {
    const result = await detectAgentSessionsWithMeta({
      workspacePath,
      providerIds,
      limit: Number.isFinite(limit) ? limit : 50,
    });
    res.json({ sessions: result.sessions, activeIdsByProvider: result.activeIdsByProvider });
  } catch (err: any) {
    res.status(500).json({ error: err.message, sessions: [] });
  }
});

// 7. Active Sessions List
app.get('/api/sessions', (_req: Request, res: Response) => {
  res.json({ sessions: sessionManager.getAllSessions() });
});

// 8. Settings Management
app.get('/api/settings', (_req: Request, res: Response) => {
  const data = loadSettingsFile();
  if (Object.keys(data).length > 0) {
    return res.json(data);
  }
  res.json({
    activeProviderId: 'claude-code',
    workspacePath: process.cwd(),
    globalHotkey: '⌥Space',
    mascotShape: 'squircle',
    soundEnabled: true,
    autoExpandOnHover: true,
    defaultExecutionMode: 'act',
    defaultThinkingEffort: 'med',
    securitySandboxLevel: 'standard',
    agentProfiles: [],
  });
});

app.post('/api/settings', (req: Request, res: Response) => {
  try {
    const dir = path.dirname(SETTINGS_FILE);
    if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
    const body = req.body || {};
    if (typeof body.activeProviderId === 'string') {
      body.activeProviderId = normalizeProviderId(body.activeProviderId);
    }
    const existing = loadSettingsFile();
    const merged = { ...existing, ...body };
    fs.writeFileSync(SETTINGS_FILE, JSON.stringify(merged, null, 2), 'utf8');
    if (Array.isArray(merged.agentProfiles)) {
      sessionManager.setAgentProfiles(merged.agentProfiles as AgentProfile[]);
    }
    res.json({ success: true, settings: merged });
  } catch (err: any) {
    res.status(500).json({ error: err.message || 'Failed to save settings' });
  }
});

// WebSocket Upgrade Handling: /ws/pty/:sessionId
server.on('upgrade', (request, socket, head) => {
  const url = request.url || '';
  const match = url.match(/^\/ws\/pty\/([^/?#]+)/);

  if (match) {
    try {
      const sessionId = decodeURIComponent(match[1]);
      wss.handleUpgrade(request, socket, head, (ws: WebSocket) => {
        ptyMultiplexer.attachWebSocket(sessionId, ws);
      });
    } catch {
      socket.destroy();
    }
  } else {
    socket.destroy();
  }
});

// Graceful Teardown
let isShuttingDown = false;
const shutdown = async () => {
  if (isShuttingDown) return;
  isShuttingDown = true;
  console.log('\n🛑 [Gateway] Gracefully shutting down daemon...');
  await sessionManager.teardownAll();
  ptyMultiplexer.killAllSessions('SIGTERM');
  cleanupAccountBackgroundTasks();
  server.close(() => {
    console.log('✅ [Gateway] Server stopped.');
    process.exit(0);
  });
  setTimeout(() => {
    process.exit(0);
  }, 3000);
};

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

// Disable default 5m Node request timeout for long SSE agent turns and extend keep-alive
// beyond client idle intervals to avoid half-closed socket races.
server.requestTimeout = 0;
server.keepAliveTimeout = 65_000;
server.headersTimeout = 66_000;

server.listen(PORT, HOST, () => {
  console.log(`🚀 [Mochi Gateway] Listening on http://${HOST}:${PORT}`);
  console.log(`🔌 [Mochi Gateway] WebSocket PTY on ws://${HOST}:${PORT}/ws/pty/:sessionId`);
});
