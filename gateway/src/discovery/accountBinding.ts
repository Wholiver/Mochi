import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { execFile, spawn } from 'child_process';
import { promisify } from 'util';
import {
  AgentAccountBinding,
  AgentAccountDetailRow,
  AgentBindingKind,
  AgentLocalApiInfo,
  AgentUsageLimit,
  DiscoveredAgent,
} from '../../../shared/protocol.js';
import {
  getEditableConfig,
  getEditableConfigAsync,
  listOpenCodeCustomProviders,
  listPiCustomProviders,
  readAntigravityMergedSettings,
  readJsoncFile,
  resolveCursorModelId,
  resolveOpenCodeConfigPath,
  resolveOpenCodeCustomProvider,
  resolvePiCustomProvider,
} from './accountConfig.js';

const execFileAsync = promisify(execFile);

type Json = Record<string, unknown>;

function readJsonFile<T = Json>(filePath: string): T | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    return JSON.parse(fs.readFileSync(filePath, 'utf8')) as T;
  } catch {
    return null;
  }
}

function readTextFile(filePath: string): string | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    return fs.readFileSync(filePath, 'utf8');
  } catch {
    return null;
  }
}

function isLocalhostUrl(url: string): boolean {
  try {
    const u = new URL(url);
    return u.hostname === '127.0.0.1' || u.hostname === 'localhost' || u.hostname === '::1';
  } catch {
    return /127\.0\.0\.1|localhost/i.test(url);
  }
}

function maskEmail(email: string): string {
  const [user, domain] = email.split('@');
  if (!domain) return '***';
  if (user.length <= 2) return `*@${domain}`;
  return `${user.slice(0, 2)}***@${domain}`;
}

function maskId(id: string): string {
  if (id.length <= 8) return `${id.slice(0, 2)}***`;
  return `${id.slice(0, 6)}…${id.slice(-4)}`;
}

function decodeJwtPayload(token: string): Json | null {
  try {
    const parts = token.split('.');
    if (parts.length < 2) return null;
    let payload = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const pad = payload.length % 4;
    if (pad) payload += '='.repeat(4 - pad);
    return JSON.parse(Buffer.from(payload, 'base64').toString('utf8')) as Json;
  } catch {
    return null;
  }
}

function openaiAuthClaims(token: string | undefined): Json | null {
  if (!token || typeof token !== 'string') return null;
  const payload = decodeJwtPayload(token);
  if (!payload) return null;
  const auth = payload['https://api.openai.com/auth'];
  return auth && typeof auth === 'object' ? (auth as Json) : null;
}

function parseTomlSimple(text: string): {
  top: Record<string, string>;
  sections: Record<string, Record<string, string>>;
} {
  const top: Record<string, string> = {};
  const sections: Record<string, Record<string, string>> = {};
  let current: string | null = null;
  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const sectionMatch = line.match(/^\[([^\]]+)\]$/);
    if (sectionMatch) {
      current = sectionMatch[1].trim();
      if (!sections[current]) sections[current] = {};
      continue;
    }
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const key = line.slice(0, eq).trim();
    let value = line.slice(eq + 1).trim();
    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      value = value.slice(1, -1);
    }
    if (current) {
      sections[current][key] = value;
    } else {
      top[key] = value;
    }
  }
  return { top, sections };
}

async function probeLocalApi(
  baseUrl: string,
  authHeaders?: Record<string, string>
): Promise<AgentLocalApiInfo> {
  const normalized = baseUrl.replace(/\/$/, '');
  const candidates = [
    `${normalized}/v1/models`,
    `${normalized}/models`,
    `${normalized}/health`,
    normalized,
  ];

  let lastStatus: number | undefined;
  let modelCount: number | undefined;
  let reachable = false;
  let statusLabel = '离线';

  for (const url of candidates) {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 1800);
      const res = await fetch(url, {
        signal: controller.signal,
        headers: authHeaders,
      });
      clearTimeout(timer);
      lastStatus = res.status;
      reachable = res.status > 0 && res.status < 500;
      if (res.status === 401 || res.status === 403) {
        statusLabel = '需鉴权';
        reachable = true;
        break;
      }
      if (res.status >= 500) {
        statusLabel = '服务异常';
        reachable = true;
        // keep trying other paths for models
        continue;
      }
      if (res.ok) {
        statusLabel = '在线';
        try {
          const json = (await res.json()) as any;
          const data = Array.isArray(json?.data)
            ? json.data
            : Array.isArray(json?.models)
              ? json.models
              : null;
          if (data) {
            modelCount = data.length;
          }
        } catch {
          // HTML or non-json — still online
        }
        break;
      }
    } catch {
      // try next
    }
  }

  if (!reachable) statusLabel = '离线';

  return {
    baseUrl: normalized,
    reachable,
    statusCode: lastStatus,
    modelCount,
    statusLabel,
  };
}

async function probeClaudeAuthStatus(
  agent: DiscoveredAgent
): Promise<Record<string, unknown> | null> {
  if (!agent.isAvailable || !agent.binaryPath || agent.version === 'test') return null;
  try {
    const { stdout } = await execFileAsync(agent.binaryPath, ['auth', 'status'], {
      timeout: 2500,
    });
    const parsed = JSON.parse(stdout.trim());
    return parsed && typeof parsed === 'object' ? (parsed as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

interface CodexLiveAccountResult {
  account?: {
    type?: string;
    email?: string;
    planType?: string;
  } | null;
  rateLimits?: {
    primary?: { usedPercent?: number; windowDurationMins?: number; resetsAt?: number } | null;
    secondary?: { usedPercent?: number; windowDurationMins?: number; resetsAt?: number } | null;
    planType?: string | null;
  } | null;
}

async function probeCodexLiveAccount(
  agent: DiscoveredAgent
): Promise<CodexLiveAccountResult | null> {
  if (!agent.isAvailable || !agent.binaryPath || agent.version === 'test') return null;
  return new Promise((resolve) => {
    let settled = false;
    let buffer = '';
    const out: CodexLiveAccountResult = {};
    let gotAccount = false;
    let gotLimits = false;

    const child = spawn(agent.binaryPath, ['app-server'], {
      stdio: ['pipe', 'pipe', 'ignore'],
    });

    const finish = (result: CodexLiveAccountResult | null) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try {
        child.kill();
      } catch {}
      resolve(result);
    };

    const timer = setTimeout(() => {
      finish(gotAccount || gotLimits ? out : null);
    }, 3500);

    child.on('error', () => finish(null));
    child.on('exit', () => finish(gotAccount || gotLimits ? out : null));

    child.stdout?.on('data', (chunk: Buffer) => {
      buffer += chunk.toString('utf8');
      let nl = buffer.indexOf('\n');
      while (nl !== -1) {
        const line = buffer.slice(0, nl).trim();
        buffer = buffer.slice(nl + 1);
        if (line) {
          try {
            const msg = JSON.parse(line) as any;
            if (msg?.id === 2) {
              gotAccount = true;
              out.account = msg?.result?.account ?? null;
            } else if (msg?.id === 3) {
              gotLimits = true;
              out.rateLimits = msg?.result?.rateLimits ?? null;
            }
            if (gotAccount && gotLimits) {
              finish(out);
              return;
            }
          } catch {}
        }
        nl = buffer.indexOf('\n');
      }
    });

    try {
      child.stdin?.write(
        JSON.stringify({
          jsonrpc: '2.0',
          id: 1,
          method: 'initialize',
          params: { clientInfo: { name: 'mochi', version: '2.0' }, capabilities: {} },
        }) + '\n'
      );
      child.stdin?.write(JSON.stringify({ jsonrpc: '2.0', method: 'initialized', params: {} }) + '\n');
      child.stdin?.write(
        JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'account/read', params: { refreshToken: true } }) + '\n'
      );
      child.stdin?.write(
        JSON.stringify({ jsonrpc: '2.0', id: 3, method: 'account/rateLimits/read', params: {} }) + '\n'
      );
    } catch {
      finish(null);
    }
  });
}

function formatRateWindowLabel(mins: number | undefined, fallback: string): string {
  if (!mins || !Number.isFinite(mins)) return fallback;
  if (mins >= 40320 && mins <= 44640) return '30 天额度用量';
  if (mins >= 1440) return `${Math.round(mins / 1440)} 天额度用量`;
  if (mins >= 60) return `${Math.round(mins / 60)} 小时额度用量`;
  return `${mins} 分钟额度用量`;
}

function isFutureIsoDate(iso: string | undefined): boolean {
  if (!iso) return false;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) && ms > Date.now();
}

function planDisplayName(planType: string | undefined): string | undefined {
  if (!planType) return undefined;
  const map: Record<string, string> = {
    free: 'ChatGPT Free',
    plus: 'ChatGPT Plus',
    pro: 'ChatGPT Pro',
    team: 'ChatGPT Team',
    enterprise: 'ChatGPT Enterprise',
    go: 'ChatGPT Go',
  };
  return map[planType.toLowerCase()] || `ChatGPT ${planType}`;
}

function claudePlanDisplayName(
  subscriptionType?: string,
  rateLimitTier?: string
): string | undefined {
  const tier = (rateLimitTier || '').toLowerCase();
  if (tier.includes('max_20x')) return 'Claude Max 20x';
  if (tier.includes('max_5x')) return 'Claude Max 5x';
  const sub = (subscriptionType || '').toLowerCase();
  const map: Record<string, string> = {
    pro: 'Claude Pro',
    max: 'Claude Max',
    team: 'Claude Team',
    enterprise: 'Claude Enterprise',
    free: 'Claude Free',
  };
  if (sub && map[sub]) return map[sub];
  if (sub) return `Claude ${sub}`;
  return undefined;
}

async function collectClaudeBinding(agent: DiscoveredAgent): Promise<AgentAccountBinding> {
  const home = os.homedir();
  const liveAuth = await probeClaudeAuthStatus(agent);
  const settings =
    readJsonFile<any>(path.join(home, '.claude', 'settings.json')) || {};
  const claudeState =
    readJsonFile<any>(path.join(home, '.claude.json')) || {};
  const credentials =
    readJsonFile<any>(path.join(home, '.claude', '.credentials.json')) || {};

  const oauthAccount =
    (claudeState.oauthAccount && typeof claudeState.oauthAccount === 'object'
      ? claudeState.oauthAccount
      : {}) as Record<string, unknown>;
  const claudeAiOauth =
    (credentials.claudeAiOauth && typeof credentials.claudeAiOauth === 'object'
      ? credentials.claudeAiOauth
      : {}) as Record<string, unknown>;

  const liveLoggedIn = liveAuth ? liveAuth.loggedIn === true : undefined;
  const liveIsOAuth =
    liveAuth && typeof liveAuth.authMethod === 'string'
      ? liveAuth.authMethod !== 'api_key' && liveLoggedIn === true
      : undefined;

  const email =
    (liveAuth && typeof liveAuth.email === 'string' && liveAuth.email) ||
    (liveLoggedIn !== false && typeof oauthAccount.emailAddress === 'string' && oauthAccount.emailAddress
      ? oauthAccount.emailAddress
      : undefined);
  const accountId =
    (liveAuth && typeof liveAuth.orgId === 'string' && liveAuth.orgId) ||
    (liveLoggedIn !== false
      ? (typeof oauthAccount.accountUuid === 'string' && oauthAccount.accountUuid) ||
        (typeof oauthAccount.organizationUuid === 'string' && oauthAccount.organizationUuid) ||
        undefined
      : undefined);
  const orgName =
    (liveAuth && typeof liveAuth.orgName === 'string' && liveAuth.orgName) ||
    (liveLoggedIn !== false && typeof oauthAccount.organizationName === 'string' && oauthAccount.organizationName
      ? oauthAccount.organizationName
      : undefined);
  const subscriptionType =
    (liveAuth && typeof liveAuth.subscriptionType === 'string' && liveAuth.subscriptionType) ||
    (liveLoggedIn !== false
      ? (typeof claudeAiOauth.subscriptionType === 'string' && claudeAiOauth.subscriptionType
          ? claudeAiOauth.subscriptionType
          : typeof oauthAccount.billingType === 'string' && oauthAccount.billingType
            ? oauthAccount.billingType
            : undefined)
      : undefined);
  const rateLimitTier =
    liveLoggedIn !== false
      ? (typeof claudeAiOauth.rateLimitTier === 'string' && claudeAiOauth.rateLimitTier
          ? claudeAiOauth.rateLimitTier
          : typeof oauthAccount.rateLimitTier === 'string' && oauthAccount.rateLimitTier
            ? oauthAccount.rateLimitTier
            : undefined)
      : undefined;
  const expiresAtMs =
    typeof claudeAiOauth.expiresAt === 'number' && Number.isFinite(claudeAiOauth.expiresAt)
      ? claudeAiOauth.expiresAt
      : undefined;
  const activeUntil =
    expiresAtMs && expiresAtMs > Date.now() ? new Date(expiresAtMs).toISOString() : undefined;
  const oauthPlanLabel = claudePlanDisplayName(subscriptionType, rateLimitTier);

  const env = (settings.env && typeof settings.env === 'object' ? settings.env : {}) as Record<
    string,
    unknown
  >;
  const baseUrl =
    (typeof env.ANTHROPIC_BASE_URL === 'string' && env.ANTHROPIC_BASE_URL) ||
    process.env.ANTHROPIC_BASE_URL ||
    '';
  const apiKeyValue =
    (typeof env.ANTHROPIC_API_KEY === 'string' && env.ANTHROPIC_API_KEY) ||
    process.env.ANTHROPIC_API_KEY ||
    '';
  const authTokenValue =
    (typeof env.ANTHROPIC_AUTH_TOKEN === 'string' && env.ANTHROPIC_AUTH_TOKEN) ||
    process.env.ANTHROPIC_AUTH_TOKEN ||
    '';
  const hasApiKey = Boolean(apiKeyValue || authTokenValue);
  const hasOAuthLogin =
    liveIsOAuth !== undefined
      ? liveIsOAuth
      : Boolean(email || oauthAccount.accountUuid || claudeAiOauth.accessToken);
  const hasAuthProbe =
    liveLoggedIn !== undefined ? liveLoggedIn : agent.authStatus === 'authenticated' || hasOAuthLogin;
  const details: AgentAccountDetailRow[] = [];
  const limits: AgentUsageLimit[] = [];

  if (typeof settings.model === 'string' && settings.model) {
    details.push({ label: '默认模型', value: settings.model });
  }
  if (typeof settings.effortLevel === 'string' && settings.effortLevel) {
    details.push({ label: '思考强度', value: settings.effortLevel });
  }
  if (orgName) {
    details.push({ label: '所属组织', value: orgName });
  }
  if (rateLimitTier) {
    details.push({ label: '限额等级', value: rateLimitTier });
  }
  if (agent.version && agent.version !== 'unknown') {
    details.push({ label: 'CLI 版本', value: agent.version });
  }

  let kind: AgentBindingKind = 'unknown';
  let planName: string | undefined;
  let localApi: AgentLocalApiInfo | undefined;
  let isBound = false;

  if (baseUrl) {
    isBound = true;
    const probeHeaders: Record<string, string> = {};
    if (apiKeyValue) probeHeaders['x-api-key'] = apiKeyValue;
    if (authTokenValue) probeHeaders['authorization'] = `Bearer ${authTokenValue}`;
    const local = await probeLocalApi(
      baseUrl,
      Object.keys(probeHeaders).length ? probeHeaders : undefined
    );
    local.providerLabel = 'Anthropic-compatible';
    localApi = local;
    kind = isLocalhostUrl(baseUrl) ? 'local_api' : hasApiKey ? 'api_key' : 'local_api';
    planName = kind === 'local_api' ? '本地 API' : '自定义 API 端点';
    details.unshift({ label: '接入方式', value: kind === 'local_api' ? '本地 / 代理 API' : '自定义 Base URL' });
    details.push({ label: 'Base URL', value: local.baseUrl });
    details.push({ label: '连通性', value: local.statusLabel });
    if (typeof local.modelCount === 'number') {
      details.push({ label: '可用模型', value: `${local.modelCount}` });
      limits.push({
        label: '模型目录',
        used: local.modelCount,
        unit: 'models',
      });
    }
    if (hasApiKey) {
      details.push({ label: 'API Key', value: '已配置（已隐藏）' });
    }
    if (oauthPlanLabel) {
      details.push({ label: 'Claude 订阅（登录态）', value: oauthPlanLabel });
    }
  } else if (hasApiKey) {
    isBound = true;
    kind = 'api_key';
    planName = authTokenValue && !apiKeyValue ? 'Anthropic Auth Token' : 'Anthropic API Key';
    details.unshift({ label: '接入方式', value: '官方 API Key' });
    details.push({ label: 'API Key', value: '已配置（已隐藏）' });
    if (oauthPlanLabel) {
      details.push({ label: 'Claude 订阅（登录态）', value: oauthPlanLabel });
    }
  } else if (hasAuthProbe) {
    isBound = true;
    kind = 'subscription';
    planName = oauthPlanLabel || 'Claude 订阅 / 登录态';
    details.unshift({ label: '接入方式', value: 'Claude 账号登录' });
    if (!oauthPlanLabel) {
      details.push({
        label: '说明',
        value: '已检测到本地 Claude 凭证；实时套餐限额需在 Claude Code 内查看',
      });
    }
  } else if (agent.isAvailable) {
    kind = 'unauthenticated';
    planName = '未绑定';
    details.unshift({ label: '接入方式', value: '未配置' });
  }

  return {
    agentId: 'claude-code',
    agentName: agent.name || 'Claude Code',
    kind,
    isAvailable: agent.isAvailable,
    isBound,
    planName,
    planType: subscriptionType,
    emailMasked: email ? maskEmail(email) : undefined,
    accountIdMasked: accountId ? maskId(accountId) : undefined,
    subscriptionActiveUntil: activeUntil,
    localApi,
    limits: limits.length ? limits : undefined,
    details: details.length ? details : undefined,
    editable: getEditableConfig('claude-code', agent),
    lastCheckedAt: new Date().toISOString(),
  };
}

async function collectCodexBinding(agent: DiscoveredAgent): Promise<AgentAccountBinding> {
  const home = os.homedir();
  // Query live app-server first (with refreshToken: true) so ~/.codex/auth.json & planType are fresh.
  const liveCodex = await probeCodexLiveAccount(agent);
  const auth = readJsonFile<any>(path.join(home, '.codex', 'auth.json')) || {};
  const configText = readTextFile(path.join(home, '.codex', 'config.toml')) || '';
  const { top, sections } = parseTomlSimple(configText);

  const tokens = (auth.tokens && typeof auth.tokens === 'object' ? auth.tokens : {}) as Record<
    string,
    unknown
  >;
  const claims =
    openaiAuthClaims(typeof tokens.id_token === 'string' ? tokens.id_token : undefined) ||
    openaiAuthClaims(typeof tokens.access_token === 'string' ? tokens.access_token : undefined);

  const liveAccount = liveCodex?.account;
  const planType =
    (typeof liveAccount?.planType === 'string' && liveAccount.planType) ||
    (typeof liveCodex?.rateLimits?.planType === 'string' && liveCodex.rateLimits.planType) ||
    (typeof claims?.chatgpt_plan_type === 'string' ? claims.chatgpt_plan_type : undefined);
  const idPayload =
    typeof tokens.id_token === 'string' ? decodeJwtPayload(tokens.id_token) : null;
  const email =
    (typeof liveAccount?.email === 'string' && liveAccount.email) ||
    (typeof idPayload?.email === 'string' ? idPayload.email : undefined);
  const accountId =
    (typeof claims?.chatgpt_account_id === 'string' && claims.chatgpt_account_id) ||
    (typeof tokens.account_id === 'string' ? tokens.account_id : undefined) ||
    (typeof auth.account_id === 'string' ? auth.account_id : undefined);
  const rawActiveUntil =
    typeof claims?.chatgpt_subscription_active_until === 'string'
      ? claims.chatgpt_subscription_active_until
      : undefined;
  const activeUntil = isFutureIsoDate(rawActiveUntil) ? rawActiveUntil : undefined;

  const providerId = top.model_provider || '';
  let customBaseUrl = '';
  if (providerId) {
    const exact = sections[`model_providers.${providerId}`];
    if (exact?.base_url) {
      customBaseUrl = exact.base_url;
    } else {
      for (const [sectionName, kv] of Object.entries(sections)) {
        if (
          sectionName === `model_providers.${providerId}` ||
          sectionName.endsWith(`.${providerId}`)
        ) {
          if (kv.base_url) {
            customBaseUrl = kv.base_url;
            break;
          }
        }
      }
    }
  }

  const openAiKeyValue =
    (typeof auth.OPENAI_API_KEY === 'string' && auth.OPENAI_API_KEY) ||
    process.env.OPENAI_API_KEY ||
    '';
  const hasOpenAiKey = Boolean(openAiKeyValue);
  const authMode = typeof auth.auth_mode === 'string' ? auth.auth_mode : '';
  const details: AgentAccountDetailRow[] = [];
  const limits: AgentUsageLimit[] = [];

  for (const [idx, win] of [liveCodex?.rateLimits?.primary, liveCodex?.rateLimits?.secondary].entries()) {
    if (!win || typeof win.usedPercent !== 'number') continue;
    limits.push({
      label: formatRateWindowLabel(
        win.windowDurationMins,
        idx === 0 ? '主窗口额度' : '次窗口额度'
      ),
      used: win.usedPercent,
      limit: 100,
      unit: '%',
      resetsAt:
        typeof win.resetsAt === 'number' && win.resetsAt > 0
          ? new Date(win.resetsAt * 1000).toISOString()
          : undefined,
    });
  }

  if (top.model) details.push({ label: '默认模型', value: top.model });
  if (top.model_reasoning_effort) {
    details.push({ label: '推理强度', value: top.model_reasoning_effort });
  }
  if (top.model_context_window) {
    details.push({ label: '上下文窗口', value: top.model_context_window });
    const window = Number(top.model_context_window);
    if (Number.isFinite(window) && window > 0) {
      limits.push({ label: '上下文窗口', limit: window, unit: 'tokens' });
    }
  }
  if (top.model_auto_compact_token_limit) {
    details.push({ label: '自动压缩阈值', value: top.model_auto_compact_token_limit });
  }
  if (top.preferred_auth_method) {
    details.push({ label: '认证偏好', value: top.preferred_auth_method });
  }
  if (agent.version && agent.version !== 'unknown') {
    details.push({ label: 'CLI 版本', value: agent.version });
  }

  let kind: AgentBindingKind = 'unknown';
  let planName: string | undefined;
  let localApi: AgentLocalApiInfo | undefined;
  let isBound = false;

  if (customBaseUrl) {
    isBound = true;
    const local = await probeLocalApi(
      customBaseUrl,
      openAiKeyValue ? { authorization: `Bearer ${openAiKeyValue}` } : undefined
    );
    local.providerLabel = providerId || 'custom';
    localApi = local;
    kind = isLocalhostUrl(customBaseUrl) ? 'local_api' : 'api_key';
    planName = kind === 'local_api' ? '本地 API' : '自定义 Provider';
    details.unshift({
      label: '接入方式',
      value: kind === 'local_api' ? '本地 / 代理 API' : '自定义 Provider',
    });
    details.push({ label: 'Provider', value: providerId || 'custom' });
    details.push({ label: 'Base URL', value: local.baseUrl });
    details.push({ label: '连通性', value: local.statusLabel });
    if (typeof local.modelCount === 'number') {
      details.push({ label: '可用模型', value: `${local.modelCount}` });
    }
    // Still surface ChatGPT plan if tokens exist (Codex may keep both)
    if (planType) {
      details.push({ label: 'ChatGPT 套餐（登录态）', value: planDisplayName(planType) || planType });
    }
  } else if (authMode === 'chatgpt' || planType || accountId) {
    isBound = true;
    kind = 'subscription';
    planName = planDisplayName(planType) || 'ChatGPT 订阅';
    details.unshift({ label: '接入方式', value: 'ChatGPT 登录' });
    if (planType) details.push({ label: '套餐类型', value: planType });
    if (activeUntil) details.push({ label: '套餐周期至', value: activeUntil.slice(0, 10) });
    if (authMode) details.push({ label: '认证模式', value: authMode });
  } else if (hasOpenAiKey) {
    isBound = true;
    kind = 'api_key';
    planName = 'OpenAI API Key';
    details.unshift({ label: '接入方式', value: '官方 API Key' });
    details.push({ label: 'API Key', value: '已配置（已隐藏）' });
  } else if (agent.isAvailable) {
    kind = 'unauthenticated';
    planName = '未绑定';
    details.unshift({ label: '接入方式', value: '未配置' });
  }

  return {
    agentId: 'codex',
    agentName: agent.name || 'Codex CLI',
    kind,
    isAvailable: agent.isAvailable,
    isBound,
    planName,
    planType,
    emailMasked: email ? maskEmail(email) : undefined,
    accountIdMasked: accountId ? maskId(String(accountId)) : undefined,
    subscriptionActiveUntil: activeUntil,
    localApi,
    limits: limits.length ? limits : undefined,
    details: details.length ? details : undefined,
    editable: getEditableConfig('codex', agent),
    lastCheckedAt: new Date().toISOString(),
  };
}

async function collectOpenCodeBinding(
  agent: DiscoveredAgent,
  home: string = os.homedir(),
  codexLiveLimits?: AgentUsageLimit[]
): Promise<AgentAccountBinding> {
  const config = readJsoncFile<any>(resolveOpenCodeConfigPath(home)) || {};
  const auth = readJsonFile<any>(path.join(home, '.local', 'share', 'opencode', 'auth.json')) || {};
  const custom = resolveOpenCodeCustomProvider(config);
  const allCustomProviders = listOpenCodeCustomProviders(config);

  const oauthProviders: string[] = [];
  const apiProviders: string[] = [];
  let oauthEmail: string | undefined;
  let oauthAccountId: string | undefined;
  let openaiPlanType: string | undefined;
  let activeUntil: string | undefined;

  for (const [providerKey, rawEntry] of Object.entries(auth)) {
    if (!rawEntry || typeof rawEntry !== 'object') continue;
    const entry = rawEntry as Record<string, unknown>;
    const type = typeof entry.type === 'string' ? entry.type : '';
    if (type === 'oauth') {
      oauthProviders.push(providerKey);
      const accessJwt = typeof entry.access === 'string' ? decodeJwtPayload(entry.access) : null;
      const accessClaims =
        typeof entry.access === 'string' ? openaiAuthClaims(entry.access) : null;
      if (!oauthEmail) {
        if (typeof entry.email === 'string' && entry.email) {
          oauthEmail = entry.email;
        } else if (typeof accessJwt?.email === 'string' && accessJwt.email) {
          oauthEmail = accessJwt.email;
        }
      }
      if (!oauthAccountId) {
        if (typeof entry.accountId === 'string' && entry.accountId) {
          oauthAccountId = entry.accountId;
        } else if (typeof accessClaims?.chatgpt_account_id === 'string') {
          oauthAccountId = accessClaims.chatgpt_account_id;
        }
      }
      if (!openaiPlanType && typeof accessClaims?.chatgpt_plan_type === 'string') {
        openaiPlanType = accessClaims.chatgpt_plan_type;
      }
      if (!activeUntil && typeof entry.expires === 'number' && entry.expires > Date.now()) {
        activeUntil = new Date(entry.expires).toISOString();
      }
    } else if (type === 'api' || entry.key) {
      apiProviders.push(providerKey);
    }
  }

  const hasEnvKey = Boolean(
    process.env.OPENAI_API_KEY ||
      process.env.ANTHROPIC_API_KEY ||
      process.env.OPENROUTER_API_KEY ||
      process.env.GEMINI_API_KEY
  );

  const details: AgentAccountDetailRow[] = [];
  const limits: AgentUsageLimit[] = [];
  if (typeof config.model === 'string' && config.model) {
    details.push({ label: '默认模型', value: config.model });
  }
  if (typeof config.small_model === 'string' && config.small_model) {
    details.push({ label: '轻量模型', value: config.small_model });
  }
  if (oauthProviders.length > 0) {
    details.push({ label: 'OAuth Provider', value: oauthProviders.join(', ') });
  }
  if (apiProviders.length > 0) {
    details.push({ label: 'API Provider', value: apiProviders.join(', ') });
  }
  if (openaiPlanType) {
    details.push({
      label: 'ChatGPT 套餐（登录态）',
      value: planDisplayName(openaiPlanType) || openaiPlanType,
    });
  }
  if (oauthProviders.includes('openai') && codexLiveLimits && codexLiveLimits.length > 0) {
    for (const lim of codexLiveLimits) {
      if (lim.unit === '%') limits.push(lim);
    }
  }
  if (agent.version && agent.version !== 'unknown') {
    details.push({ label: 'CLI 版本', value: agent.version });
  }

  let kind: AgentBindingKind = 'unknown';
  let planName: string | undefined;
  let localApi: AgentLocalApiInfo | undefined;
  let isBound = false;

  const probedList = await Promise.all(
    allCustomProviders
      .filter((p) => Boolean(p.baseUrl))
      .map(async (p) => {
        const local = await probeLocalApi(
          p.baseUrl!,
          p.apiKey ? { authorization: `Bearer ${p.apiKey}` } : undefined
        );
        local.providerLabel = p.providerId;
        return { entry: p, local };
      })
  );

  if (probedList.length > 0) {
    isBound = true;
    const primary =
      probedList.find((x) => x.entry.providerId === custom.providerId) || probedList[0];
    localApi = primary.local;
    kind = isLocalhostUrl(primary.entry.baseUrl!) ? 'local_api' : 'api_key';
    planName =
      kind === 'local_api'
        ? '本地 API'
        : probedList.length > 1
          ? `自定义 (${probedList.length} 个端点)`
          : `自定义 (${primary.entry.providerId})`;
    details.unshift({
      label: '接入方式',
      value: kind === 'local_api' ? '本地 / 代理 API' : '自定义 Provider',
    });
    details.push({ label: 'Provider', value: primary.entry.providerId });
    details.push({ label: 'Base URL', value: primary.local.baseUrl });
    details.push({ label: '连通性', value: primary.local.statusLabel });
    for (const item of probedList) {
      if (probedList.length > 1) {
        details.push({
          label: `端点 (${item.entry.providerId})`,
          value: item.local.statusLabel,
        });
      }
    }
    if (typeof primary.local.modelCount === 'number') {
      details.push({ label: '可用模型', value: `${primary.local.modelCount}` });
      limits.push({
        label: '模型目录',
        used: primary.local.modelCount,
        unit: 'models',
      });
    }
  } else if (oauthProviders.length > 0) {
    isBound = true;
    kind = 'subscription';
    planName = openaiPlanType
      ? planDisplayName(openaiPlanType) || `OAuth (${oauthProviders.join(', ')})`
      : `OAuth (${oauthProviders.join(', ')})`;
    details.unshift({ label: '接入方式', value: 'OpenCode OAuth 登录' });
  } else if (apiProviders.length > 0 || custom.hasApiKey || hasEnvKey) {
    isBound = true;
    kind = 'api_key';
    planName = apiProviders.length > 0 ? `API Key (${apiProviders.join(', ')})` : 'API Key';
    details.unshift({ label: '接入方式', value: 'API Key 凭据' });
  } else if (agent.isAvailable) {
    kind = 'unauthenticated';
    planName = '未绑定';
    details.unshift({ label: '接入方式', value: '未配置' });
  }

  return {
    agentId: 'opencode',
    agentName: agent.name || 'OpenCode',
    kind,
    isAvailable: agent.isAvailable,
    isBound,
    planName,
    planType: openaiPlanType || oauthProviders[0] || apiProviders[0],
    emailMasked: oauthEmail ? maskEmail(oauthEmail) : undefined,
    accountIdMasked: oauthAccountId ? maskId(oauthAccountId) : undefined,
    subscriptionActiveUntil: activeUntil,
    localApi,
    limits: limits.length ? limits : undefined,
    details: details.length ? details : undefined,
    editable: await getEditableConfigAsync('opencode', agent, home),
    lastCheckedAt: new Date().toISOString(),
  };
}

async function collectAntigravityBinding(
  agent: DiscoveredAgent,
  home: string = os.homedir()
): Promise<AgentAccountBinding> {
  const settings = readAntigravityMergedSettings(home);
  const env = (settings.env && typeof settings.env === 'object' ? settings.env : {}) as Record<
    string,
    unknown
  >;

  const googleAccounts = readJsonFile<any>(path.join(home, '.gemini', 'google_accounts.json')) || {};
  const oauthCreds = readJsonFile<any>(path.join(home, '.gemini', 'oauth_creds.json'));
  const agyTokenRaw = readJsonFile<any>(
    path.join(home, '.gemini', 'antigravity-cli', 'antigravity-oauth-token')
  );
  const idJwt =
    typeof oauthCreds?.id_token === 'string' ? decodeJwtPayload(oauthCreds.id_token) : null;
  const email =
    (typeof googleAccounts.active === 'string' && googleAccounts.active
      ? googleAccounts.active
      : undefined) ||
    (typeof agyTokenRaw?.email === 'string' && agyTokenRaw.email ? agyTokenRaw.email : undefined) ||
    (typeof idJwt?.email === 'string' && idJwt.email ? idJwt.email : undefined);

  const hasAgyOauth = fs.existsSync(
    path.join(home, '.gemini', 'antigravity-cli', 'antigravity-oauth-token')
  );
  const hasGeminiOauth = Boolean(oauthCreds && (oauthCreds.access_token || oauthCreds.refresh_token));
  const expiryMs =
    typeof oauthCreds?.expiry_date === 'number' && Number.isFinite(oauthCreds.expiry_date)
      ? oauthCreds.expiry_date
      : undefined;
  const activeUntil =
    expiryMs && expiryMs > Date.now() ? new Date(expiryMs).toISOString() : undefined;

  const selectedAuthType =
    (typeof settings.selectedAuthType === 'string' && settings.selectedAuthType) ||
    (typeof settings.security?.auth?.selectedType === 'string' && settings.security.auth.selectedType) ||
    '';

  const baseUrl =
    (typeof env.GOOGLE_GEMINI_BASE_URL === 'string' && env.GOOGLE_GEMINI_BASE_URL) ||
    process.env.GOOGLE_GEMINI_BASE_URL ||
    '';
  const apiKeyValue =
    (typeof env.GEMINI_API_KEY === 'string' && env.GEMINI_API_KEY) ||
    (typeof env.GOOGLE_API_KEY === 'string' && env.GOOGLE_API_KEY) ||
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    '';

  const details: AgentAccountDetailRow[] = [];
  const limits: AgentUsageLimit[] = [];
  const model =
    (typeof settings.model === 'string' && settings.model) ||
    (settings.model && typeof settings.model === 'object' && typeof settings.model.name === 'string'
      ? settings.model.name
      : '') ||
    (typeof settings.selectedModel === 'string' && settings.selectedModel) ||
    '';
  if (model) details.push({ label: '默认模型', value: model });
  if (selectedAuthType) details.push({ label: '认证类型', value: selectedAuthType });
  if (agent.version && agent.version !== 'unknown') {
    details.push({ label: 'CLI 版本', value: agent.version });
  }

  let kind: AgentBindingKind = 'unknown';
  let planName: string | undefined;
  let localApi: AgentLocalApiInfo | undefined;
  let isBound = false;

  if (baseUrl) {
    isBound = true;
    const local = await probeLocalApi(
      baseUrl,
      apiKeyValue ? { 'x-goog-api-key': apiKeyValue } : undefined
    );
    local.providerLabel = 'Gemini-compatible';
    localApi = local;
    kind = isLocalhostUrl(baseUrl) ? 'local_api' : 'api_key';
    planName = kind === 'local_api' ? '本地 API' : '自定义 API 端点';
    details.unshift({
      label: '接入方式',
      value: kind === 'local_api' ? '本地 / 代理 API' : '自定义 Base URL',
    });
    details.push({ label: 'Base URL', value: local.baseUrl });
    details.push({ label: '连通性', value: local.statusLabel });
    if (typeof local.modelCount === 'number') {
      details.push({ label: '可用模型', value: `${local.modelCount}` });
      limits.push({
        label: '模型目录',
        used: local.modelCount,
        unit: 'models',
      });
    }
  } else if (hasAgyOauth || hasGeminiOauth || selectedAuthType === 'oauth-personal') {
    isBound = true;
    kind = 'subscription';
    planName = 'Google 账号登录';
    details.unshift({ label: '接入方式', value: 'Google OAuth' });
  } else if (apiKeyValue) {
    isBound = true;
    kind = 'api_key';
    planName = 'Gemini API Key';
    details.unshift({ label: '接入方式', value: '官方 API Key' });
    details.push({ label: 'API Key', value: '已配置（已隐藏）' });
  } else if (agent.isAvailable) {
    kind = 'unauthenticated';
    planName = '未绑定';
    details.unshift({ label: '接入方式', value: '未配置' });
  }

  return {
    agentId: 'antigravity',
    agentName: agent.name || 'Antigravity',
    kind,
    isAvailable: agent.isAvailable,
    isBound,
    planName,
    planType: selectedAuthType || (hasAgyOauth || hasGeminiOauth ? 'oauth' : undefined),
    emailMasked: email ? maskEmail(email) : undefined,
    subscriptionActiveUntil: activeUntil,
    localApi,
    limits: limits.length ? limits : undefined,
    details: details.length ? details : undefined,
    editable: getEditableConfig('antigravity', agent, home),
    lastCheckedAt: new Date().toISOString(),
  };
}

async function probeCursorAuthStatus(
  agent: DiscoveredAgent
): Promise<{ loggedIn: boolean; email?: string } | null> {
  if (!agent.isAvailable || !agent.binaryPath || agent.version === 'test') return null;
  try {
    const { stdout, stderr } = await execFileAsync(agent.binaryPath, ['status'], {
      timeout: 2500,
    });
    const text = `${stdout || ''}\n${stderr || ''}`;
    if (/not logged in|unauthenticated|login required/i.test(text)) {
      return { loggedIn: false };
    }
    const emailMatch = text.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/);
    if (/logged in|authenticated|signed in/i.test(text) || emailMatch) {
      return { loggedIn: true, email: emailMatch?.[0] };
    }
    return null;
  } catch {
    return null;
  }
}

async function collectCursorBinding(
  agent: DiscoveredAgent,
  home: string = os.homedir()
): Promise<AgentAccountBinding> {
  const live = await probeCursorAuthStatus(agent);
  const config = readJsonFile<any>(path.join(home, '.cursor', 'cli-config.json')) || {};
  const auth = readJsonFile<any>(path.join(home, '.cursor', 'auth.json')) || {};
  const authInfo =
    config.authInfo && typeof config.authInfo === 'object'
      ? (config.authInfo as Record<string, unknown>)
      : {};
  const hasApiKey = Boolean(process.env.CURSOR_API_KEY);
  const email =
    live?.email ||
    (typeof authInfo.email === 'string' && authInfo.email ? authInfo.email : undefined) ||
    (typeof auth.email === 'string' && auth.email ? auth.email : undefined);
  const accountId =
    (typeof authInfo.userId === 'string' && authInfo.userId ? authInfo.userId : undefined) ||
    (typeof authInfo.authId === 'string' && authInfo.authId ? authInfo.authId : undefined);
  const hasLocalAuthInfo = Boolean(email || accountId);
  const hasTokenFile = Boolean(
    auth.accessToken || auth.token || fs.existsSync(path.join(home, '.cursor', 'auth.json'))
  );

  const details: AgentAccountDetailRow[] = [];
  const modelId = resolveCursorModelId(config);
  if (modelId) {
    details.push({ label: '默认模型', value: modelId });
  }
  if (typeof config.approvalMode === 'string' && config.approvalMode) {
    details.push({ label: '审批策略', value: config.approvalMode });
  }
  if (config.sandbox && typeof config.sandbox.mode === 'string' && config.sandbox.mode) {
    details.push({ label: '沙箱模式', value: config.sandbox.mode });
  }
  if (agent.version && agent.version !== 'unknown') {
    details.push({ label: 'CLI 版本', value: agent.version });
  }

  let kind: AgentBindingKind = 'unknown';
  let planName: string | undefined;
  let isBound = false;

  if (live?.loggedIn || (live?.loggedIn !== false && (hasLocalAuthInfo || hasTokenFile))) {
    isBound = true;
    kind = 'subscription';
    planName = 'Cursor 账号';
    details.unshift({ label: '接入方式', value: 'Cursor 账号登录' });
  } else if (hasApiKey) {
    isBound = true;
    kind = 'api_key';
    planName = 'Cursor API Key';
    details.unshift({ label: '接入方式', value: 'CURSOR_API_KEY' });
  } else if (agent.isAvailable) {
    kind = 'unauthenticated';
    planName = '未绑定';
    details.unshift({ label: '接入方式', value: '未配置' });
  }

  return {
    agentId: 'cursor',
    agentName: agent.name || 'Cursor Agent',
    kind,
    isAvailable: agent.isAvailable,
    isBound,
    planName,
    emailMasked: email ? maskEmail(email) : undefined,
    accountIdMasked: accountId ? maskId(accountId) : undefined,
    details: details.length ? details : undefined,
    editable: getEditableConfig('cursor', agent, home),
    lastCheckedAt: new Date().toISOString(),
  };
}

async function collectPiBinding(
  agent: DiscoveredAgent,
  home: string = os.homedir()
): Promise<AgentAccountBinding> {
  const settings = readJsonFile<any>(path.join(home, '.pi', 'agent', 'settings.json')) || {};
  const auth = readJsonFile<any>(path.join(home, '.pi', 'agent', 'auth.json')) || {};
  const modelsConfig = readJsonFile<any>(path.join(home, '.pi', 'agent', 'models.json')) || {};
  const custom = resolvePiCustomProvider(
    modelsConfig,
    typeof settings.defaultProvider === 'string' ? settings.defaultProvider : undefined
  );
  const allCustomProviders = listPiCustomProviders(modelsConfig);

  const oauthProviders: string[] = [];
  const apiProviders: string[] = [];
  let oauthEmail: string | undefined;
  let oauthAccountId: string | undefined;
  let activeUntil: string | undefined;

  for (const [providerKey, rawEntry] of Object.entries(auth)) {
    if (!rawEntry || typeof rawEntry !== 'object') continue;
    const entry = rawEntry as Record<string, unknown>;
    const type = typeof entry.type === 'string' ? entry.type : '';
    if (type === 'oauth') {
      oauthProviders.push(providerKey);
      const accessJwt = typeof entry.access === 'string' ? decodeJwtPayload(entry.access) : null;
      const accessClaims =
        typeof entry.access === 'string' ? openaiAuthClaims(entry.access) : null;
      if (!oauthEmail) {
        if (typeof entry.email === 'string' && entry.email) {
          oauthEmail = entry.email;
        } else if (typeof accessJwt?.email === 'string' && accessJwt.email) {
          oauthEmail = accessJwt.email;
        }
      }
      if (!oauthAccountId) {
        if (typeof entry.accountId === 'string' && entry.accountId) {
          oauthAccountId = entry.accountId;
        } else if (typeof accessClaims?.chatgpt_account_id === 'string') {
          oauthAccountId = accessClaims.chatgpt_account_id;
        }
      }
      if (!activeUntil && typeof entry.expires === 'number' && entry.expires > Date.now()) {
        activeUntil = new Date(entry.expires).toISOString();
      }
    } else if (type === 'api_key' || entry.key || entry.apiKey) {
      apiProviders.push(providerKey);
    }
  }

  const hasEnvKey = Boolean(
    process.env.ANTHROPIC_API_KEY ||
      process.env.OPENAI_API_KEY ||
      process.env.OPENROUTER_API_KEY ||
      process.env.GEMINI_API_KEY
  );

  const details: AgentAccountDetailRow[] = [];
  const limits: AgentUsageLimit[] = [];
  const model =
    (typeof settings.defaultModel === 'string' && settings.defaultModel) ||
    (typeof settings.model === 'string' && settings.model) ||
    '';
  if (model) details.push({ label: '默认模型', value: model });
  if (typeof settings.defaultThinkingLevel === 'string' && settings.defaultThinkingLevel) {
    details.push({ label: '思考强度', value: settings.defaultThinkingLevel });
  }
  if (oauthProviders.length > 0) {
    details.push({ label: 'OAuth Provider', value: oauthProviders.join(', ') });
  }
  if (apiProviders.length > 0) {
    details.push({ label: 'API Provider', value: apiProviders.join(', ') });
  }
  if (Array.isArray(settings.packages) && settings.packages.length > 0) {
    details.push({ label: '已装扩展包', value: `${settings.packages.length}` });
  }
  if (agent.version && agent.version !== 'unknown') {
    details.push({ label: 'CLI 版本', value: agent.version });
  }

  let kind: AgentBindingKind = 'unknown';
  let planName: string | undefined;
  let localApi: AgentLocalApiInfo | undefined;
  let isBound = false;

  const probedList = await Promise.all(
    allCustomProviders
      .filter((p) => Boolean(p.baseUrl))
      .map(async (p) => {
        const local = await probeLocalApi(
          p.baseUrl!,
          p.apiKey ? { authorization: `Bearer ${p.apiKey}` } : undefined
        );
        local.providerLabel = p.providerId;
        return { entry: p, local };
      })
  );

  if (probedList.length > 0) {
    isBound = true;
    const primary =
      probedList.find((x) => x.entry.providerId === custom.providerId) || probedList[0];
    localApi = primary.local;
    kind = isLocalhostUrl(primary.entry.baseUrl!) ? 'local_api' : 'api_key';
    planName =
      kind === 'local_api'
        ? '本地 API'
        : probedList.length > 1
          ? `自定义 (${probedList.length} 个端点)`
          : `自定义 (${primary.entry.providerId})`;
    details.unshift({
      label: '接入方式',
      value: kind === 'local_api' ? '本地 / 代理 API' : '自定义 Provider',
    });
    details.push({ label: 'Provider', value: primary.entry.providerId });
    details.push({ label: 'Base URL', value: primary.local.baseUrl });
    details.push({ label: '连通性', value: primary.local.statusLabel });
    for (const item of probedList) {
      if (probedList.length > 1) {
        details.push({
          label: `端点 (${item.entry.providerId})`,
          value: item.local.statusLabel,
        });
      }
    }
    if (typeof primary.local.modelCount === 'number') {
      details.push({ label: '可用模型', value: `${primary.local.modelCount}` });
      limits.push({
        label: '模型目录',
        used: primary.local.modelCount,
        unit: 'models',
      });
    }
  } else if (oauthProviders.length > 0) {
    isBound = true;
    kind = 'subscription';
    planName = `OAuth (${oauthProviders.join(', ')})`;
    details.unshift({ label: '接入方式', value: 'Pi OAuth 登录' });
  } else if (apiProviders.length > 0 || custom.hasApiKey || hasEnvKey) {
    isBound = true;
    kind = 'api_key';
    planName = apiProviders.length > 0 ? `API Key (${apiProviders.join(', ')})` : 'API Key';
    details.unshift({ label: '接入方式', value: 'API Key 凭据' });
  } else if (agent.isAvailable) {
    kind = 'unauthenticated';
    planName = '未绑定';
    details.unshift({ label: '接入方式', value: '未配置' });
  }

  return {
    agentId: 'pi',
    agentName: agent.name || 'Pi',
    kind,
    isAvailable: agent.isAvailable,
    isBound,
    planName,
    planType: oauthProviders[0] || apiProviders[0],
    emailMasked: oauthEmail ? maskEmail(oauthEmail) : undefined,
    accountIdMasked: oauthAccountId ? maskId(oauthAccountId) : undefined,
    subscriptionActiveUntil: activeUntil,
    localApi,
    limits: limits.length ? limits : undefined,
    details: details.length ? details : undefined,
    editable: await getEditableConfigAsync('pi', agent, home),
    lastCheckedAt: new Date().toISOString(),
  };
}

/**
 * Collect user-center bindings for all supported coding agents.
 * Never returns secrets — only masked identifiers and non-sensitive config.
 */
export async function collectAccountBindings(
  agents: DiscoveredAgent[],
  homeDir: string = os.homedir()
): Promise<AgentAccountBinding[]> {
  const byId = new Map(agents.map((a) => [a.id, a]));
  const targets: Array<{ id: string; fallbackName: string }> = [
    { id: 'claude-code', fallbackName: 'Claude Code' },
    { id: 'codex', fallbackName: 'Codex CLI' },
    { id: 'opencode', fallbackName: 'OpenCode' },
    { id: 'antigravity', fallbackName: 'Antigravity' },
    { id: 'cursor', fallbackName: 'Cursor Agent' },
    { id: 'pi', fallbackName: 'Pi' },
  ];

  const agentFor = (id: string, fallbackName: string): DiscoveredAgent =>
    byId.get(id) ||
    ({
      id,
      name: fallbackName,
      tag: '',
      binaryPath: '',
      version: 'unknown',
      isAvailable: false,
      capabilities: {
        supportsAcp: false,
        supportsStreamJson: false,
        supportsPty: false,
        supportsMcpInjection: false,
      },
      authStatus: 'unknown',
    } satisfies DiscoveredAgent);

  // Collect Codex first so any live ChatGPT rate-limit quotas can also enrich OpenCode's OpenAI OAuth view
  const codexBinding = await collectCodexBinding(agentFor('codex', 'Codex CLI'));

  const [claudeBinding, opencodeBinding, antigravityBinding, cursorBinding, piBinding] =
    await Promise.all([
      collectClaudeBinding(agentFor('claude-code', 'Claude Code')),
      collectOpenCodeBinding(agentFor('opencode', 'OpenCode'), homeDir, codexBinding.limits),
      collectAntigravityBinding(agentFor('antigravity', 'Antigravity'), homeDir),
      collectCursorBinding(agentFor('cursor', 'Cursor Agent'), homeDir),
      collectPiBinding(agentFor('pi', 'Pi'), homeDir),
    ]);

  const results: AgentAccountBinding[] = [
    claudeBinding,
    codexBinding,
    opencodeBinding,
    antigravityBinding,
    cursorBinding,
    piBinding,
  ];

  // Keep a fixed, deterministic agent order so UI carousel dots never shift when
  // binding status, availability, or local_api mode changes.
  return results;
}
