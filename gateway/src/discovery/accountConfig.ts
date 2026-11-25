import { t } from '../i18n.js';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import * as pty from 'node-pty';
import { ChildProcess, execFile, spawn } from 'child_process';
import { promisify } from 'util';
import {
  AgentConnectAuthMethod,
  AgentConnectProvider,
  AgentEditableConfig,
  AgentEditableSetting,
  DiscoveredAgent,
} from '../../../shared/protocol.js';

const execFileAsync = promisify(execFile);

export type { AgentEditableConfig, AgentEditableSetting };

export interface AccountConfigUpdate {
  agentId: string;
  model?: string;
  effort?: string;
  baseUrl?: string;
  apiKey?: string;
  clearApiKey?: boolean;
  settings?: Record<string, string | boolean | null>;
}

export function normalizeAccountAgentId(agentId: string): string {
  const raw = (agentId || '').trim().toLowerCase();
  if (raw === 'claude' || raw === 'claude-code') return 'claude-code';
  if (raw === 'codex' || raw === 'codex-cli' || raw === 'openai') return 'codex';
  if (raw === 'opencode') return 'opencode';
  if (raw === 'antigravity' || raw === 'agy' || raw === 'gemini' || raw === 'gemini-cli') {
    return 'antigravity';
  }
  if (raw === 'cursor' || raw === 'cursor-agent') return 'cursor';
  if (raw === 'pi' || raw === 'pi-coding-agent') return 'pi';
  if (raw === 'copilot' || raw === 'github-copilot' || raw === 'copilot-cli') return 'copilot';
  if (raw === 'aider') return 'aider';
  return raw;
}

interface LiveCatalogProvider {
  id: string;
  name: string;
  methods: AgentConnectAuthMethod[];
  env?: string[];
  preferredMethod?: string;
}

interface LiveConnectCatalog {
  ok: boolean;
  fetchedAt: number;
  providers: LiveCatalogProvider[];
  connectedIds: Set<string>;
  models: string[];
  oauthLabelByProvider?: Record<string, string>;
  oauthPromptsByProvider?: Record<string, boolean>;
  error?: string;
}

const LIVE_CATALOG_TTL_MS = 30_000;
const liveCatalogCache = new Map<string, LiveConnectCatalog>();
const liveCatalogInFlight = new Map<string, Promise<LiveConnectCatalog>>();

export function invalidateConnectCatalogCache(agentId?: string): void {
  if (!agentId) {
    liveCatalogCache.clear();
    return;
  }
  liveCatalogCache.delete(normalizeAccountAgentId(agentId));
}

function getCachedLiveCatalog(agentId: string): LiveConnectCatalog | undefined {
  const id = normalizeAccountAgentId(agentId);
  const cached = liveCatalogCache.get(id);
  if (!cached) return undefined;
  if (Date.now() - cached.fetchedAt > LIVE_CATALOG_TTL_MS) return undefined;
  return cached;
}

function resolveBinary(defaultBin: string, binaryPath?: string): string | undefined {
  const candidates = [
    binaryPath,
    defaultBin === 'opencode' ? path.join(os.homedir(), '.opencode', 'bin', 'opencode') : undefined,
    path.join(os.homedir(), '.local', 'bin', defaultBin),
    `/opt/homebrew/bin/${defaultBin}`,
    `/usr/local/bin/${defaultBin}`,
    defaultBin,
  ].filter((x): x is string => Boolean(x));

  for (const c of candidates) {
    if (c === defaultBin) return c;
    try {
      if (fs.existsSync(c)) return c;
    } catch {
      // ignore
    }
  }
  return undefined;
}

async function fetchOpenCodeLiveCatalog(binaryPath?: string): Promise<LiveConnectCatalog> {
  const cached = getCachedLiveCatalog('opencode');
  if (cached) return cached;

  const existing = liveCatalogInFlight.get('opencode');
  if (existing) return existing;

  const promise = (async (): Promise<LiveConnectCatalog> => {
    const bin = resolveBinary('opencode', binaryPath);
    if (!bin) {
      return {
        ok: false,
        fetchedAt: Date.now(),
        providers: [],
        connectedIds: new Set(),
        models: [],
        error: 'opencode binary not found',
      };
    }

    let child: ChildProcess | undefined;
    try {
      const baseUrl = await new Promise<string>((resolve, reject) => {
        child = spawn(bin, ['serve', '--port', '0'], {
          stdio: ['ignore', 'pipe', 'pipe'],
          env: { ...process.env, NO_COLOR: '1' },
        });
        let stdout = '';
        let stderr = '';
        const timer = setTimeout(() => {
          reject(new Error(`opencode serve timeout: ${stderr.slice(0, 200)}`));
        }, 7000);

        child.stdout?.on('data', (chunk: Buffer) => {
          stdout += chunk.toString();
          const m = stdout.match(/http:\/\/127\.0\.0\.1:\d+/);
          if (m) {
            clearTimeout(timer);
            resolve(m[0]);
          }
        });
        child.stderr?.on('data', (chunk: Buffer) => {
          stderr += chunk.toString();
        });
        child.on('error', (err) => {
          clearTimeout(timer);
          reject(err);
        });
        child.on('exit', (code) => {
          clearTimeout(timer);
          reject(new Error(`opencode serve exited early (${code}): ${stderr.slice(0, 200)}`));
        });
      });

      const [provRes, authRes] = await Promise.all([
        fetch(`${baseUrl}/provider`, { signal: AbortSignal.timeout(5000) }),
        fetch(`${baseUrl}/provider/auth`, { signal: AbortSignal.timeout(5000) }),
      ]);
      if (!provRes.ok) {
        throw new Error(`/provider HTTP ${provRes.status}`);
      }
      const provJson = (await provRes.json()) as {
        all?: Array<{
          id?: string;
          name?: string;
          env?: string[];
          models?: Record<string, unknown>;
        }>;
        connected?: string[];
      };
      const authJson = authRes.ok
        ? ((await authRes.json()) as Record<
            string,
            Array<{ type?: string; label?: string; prompts?: unknown[] }>
          >)
        : {};

      const connectedIds = new Set<string>(
        Array.isArray(provJson.connected) ? provJson.connected : []
      );
      const models: string[] = [];
      const providers: LiveCatalogProvider[] = [];
      const oauthLabelByProvider: Record<string, string> = {};
      const oauthPromptsByProvider: Record<string, boolean> = {};

      for (const item of provJson.all || []) {
        if (!item?.id) continue;
        const pid = item.id;
        const authEntries = Array.isArray(authJson[pid]) ? authJson[pid] : [];
        const methodSet = new Set<AgentConnectAuthMethod>();
        let preferredMethod: string | undefined;

        for (const entry of authEntries) {
          if (entry.type === 'oauth') {
            methodSet.add('oauth');
            if (!oauthLabelByProvider[pid] && typeof entry.label === 'string' && entry.label) {
              oauthLabelByProvider[pid] = entry.label;
              if (Array.isArray(entry.prompts) && entry.prompts.length > 0) {
                oauthPromptsByProvider[pid] = true;
              }
            }
          } else if (entry.type === 'api') {
            methodSet.add('api_key');
          }
          if (!preferredMethod && typeof entry.label === 'string' && entry.label) {
            preferredMethod = entry.label;
          }
        }
        if (methodSet.size === 0) {
          methodSet.add('api_key');
        }

        providers.push({
          id: pid,
          name: item.name || titleCaseProviderId(pid),
          methods: Array.from(methodSet),
          env: Array.isArray(item.env) ? item.env : undefined,
          preferredMethod,
        });

        if (connectedIds.has(pid) && item.models && typeof item.models === 'object') {
          for (const modelId of Object.keys(item.models)) {
            models.push(modelId.includes('/') ? modelId : `${pid}/${modelId}`);
          }
        }
      }

      const result: LiveConnectCatalog = {
        ok: true,
        fetchedAt: Date.now(),
        providers,
        connectedIds,
        models,
        oauthLabelByProvider,
        oauthPromptsByProvider,
      };
      liveCatalogCache.set('opencode', result);
      return result;
    } catch (err) {
      return {
        ok: false,
        fetchedAt: Date.now(),
        providers: [],
        connectedIds: new Set(),
        models: [],
        error: err instanceof Error ? err.message : String(err),
      };
    } finally {
      try {
        child?.kill('SIGKILL');
      } catch {
        // ignore
      }
      liveCatalogInFlight.delete('opencode');
    }
  })();

  liveCatalogInFlight.set('opencode', promise);
  return promise;
}

function findPiAiPackageDir(binaryPath?: string): string | undefined {
  const bin = resolveBinary('pi', binaryPath);
  if (!bin) return undefined;

  const candidates: string[] = [];
  try {
    const real = fs.realpathSync(bin);
    let dir = path.dirname(real);
    for (let i = 0; i < 6; i++) {
      candidates.push(path.join(dir, 'node_modules', '@earendil-works', 'pi-ai'));
      candidates.push(path.join(dir, 'lib', 'node_modules', '@earendil-works', 'pi-ai'));
      candidates.push(path.join(dir, '..', '@earendil-works', 'pi-ai'));
      const parent = path.dirname(dir);
      if (parent === dir) break;
      dir = parent;
    }
  } catch {
    return undefined;
  }

  for (const dir of candidates) {
    try {
      if (fs.existsSync(path.join(dir, 'dist', 'providers', 'all.js'))) {
        return dir;
      }
    } catch {
      // ignore
    }
  }

  // Managed Pi installer layout: ~/.pi/agent/install/releases/<version>/node_modules/@earendil-works/pi-ai
  const installRoots = new Set<string>([
    path.join(os.homedir(), '.pi', 'agent', 'install'),
  ]);
  try {
    const real = fs.realpathSync(bin);
    installRoots.add(path.resolve(path.dirname(real), '..', 'install'));
  } catch {
    // ignore
  }
  for (const installRoot of installRoots) {
    try {
      const versionFile = path.join(installRoot, 'current-version');
      if (fs.existsSync(versionFile)) {
        const ver = fs.readFileSync(versionFile, 'utf8').trim();
        if (ver) {
          const pkgDir = path.join(installRoot, 'releases', ver, 'node_modules', '@earendil-works', 'pi-ai');
          if (fs.existsSync(path.join(pkgDir, 'dist', 'providers', 'all.js'))) {
            return pkgDir;
          }
        }
      }
      const releasesDir = path.join(installRoot, 'releases');
      if (fs.existsSync(releasesDir)) {
        for (const entry of fs.readdirSync(releasesDir)) {
          const pkgDir = path.join(releasesDir, entry, 'node_modules', '@earendil-works', 'pi-ai');
          if (fs.existsSync(path.join(pkgDir, 'dist', 'providers', 'all.js'))) {
            return pkgDir;
          }
        }
      }
    } catch {
      // ignore
    }
  }
  return undefined;
}

async function fetchPiLiveCatalog(binaryPath?: string): Promise<LiveConnectCatalog> {
  const cached = getCachedLiveCatalog('pi');
  if (cached) return cached;

  const existing = liveCatalogInFlight.get('pi');
  if (existing) return existing;

  const promise = (async (): Promise<LiveConnectCatalog> => {
    const bin = resolveBinary('pi', binaryPath);
    if (!bin) {
      return {
        ok: false,
        fetchedAt: Date.now(),
        providers: [],
        connectedIds: new Set(),
        models: [],
        error: 'pi binary not found',
      };
    }

    const piAiDir = findPiAiPackageDir(bin);
    try {
      let builtinList: string[] = [];
      let oauthList: string[] = [];

      if (piAiDir) {
        const script = `
          import * as fs from 'fs';
          import * as path from 'path';
          const piAiDir = process.argv[1];
          const allMod = await import(path.join(piAiDir, 'dist/providers/all.js'));
          const builtin = typeof allMod.getBuiltinProviders === 'function' ? allMod.getBuiltinProviders() : [];
          const lazyPath = path.join(piAiDir, 'dist/lazy-oauth.js');
          const lazyText = fs.existsSync(lazyPath) ? fs.readFileSync(lazyPath, 'utf8') : '';
          const oauthMatches = new Set();
          const keyMap = {
            anthropic: 'anthropic',
            openaiCodex: 'openai-codex',
            openaiChatGPT: 'openai',
            githubCopilot: 'github-copilot',
            openrouter: 'openrouter',
            kimiCoding: 'kimi-coding',
            meta: 'meta',
            xai: 'xai',
            radius: 'radius',
          };
          for (const [k, pid] of Object.entries(keyMap)) {
            if (lazyText.includes(k)) oauthMatches.add(pid);
          }
          process.stdout.write(JSON.stringify({ builtin, oauth: Array.from(oauthMatches) }));
        `;
        const { stdout } = await execFileAsync(
          'node',
          ['--input-type=module', '-e', script, piAiDir],
          { timeout: 5000 }
        );
        const parsed = JSON.parse(stdout || '{}') as {
          builtin?: string[];
          oauth?: string[];
        };
        builtinList = parsed.builtin || [];
        oauthList = parsed.oauth || [];
      } else {
        // Fallback for bundled/single-file pi binaries: parse `pi auth login __probe__` provider list.
        let probeText = '';
        try {
          const { stdout, stderr } = await execFileAsync(bin, ['auth', 'login', '__probe__'], {
            timeout: 5000,
          });
          probeText = `${stdout || ''}\n${stderr || ''}`;
        } catch (err: any) {
          probeText = `${err?.stdout || ''}\n${err?.stderr || ''}`;
        }
        const match = probeText.match(/Providers:\s*([^\n]+)/);
        if (match) {
          builtinList = match[1]
            .split(',')
            .map((s) => s.trim())
            .filter(Boolean);
        }
      }

      const oauthSet = new Set(oauthList);
      const providers: LiveCatalogProvider[] = builtinList.map((pid) => ({
        id: pid,
        name: titleCaseProviderId(pid),
        methods: oauthSet.has(pid) ? ['oauth', 'api_key'] : ['api_key'],
      }));

      let models: string[] = [];
      try {
        const { stdout: modelOut } = await execFileAsync(bin, ['--list-models'], {
          timeout: 5000,
        });
        models = modelOut
          .split('\n')
          .map((l) => l.trim())
          .filter((l) => l && !l.startsWith('No models available') && !l.startsWith('/'));
      } catch {
        // ignore if pi --list-models returns no models
      }

      const result: LiveConnectCatalog = {
        ok: true,
        fetchedAt: Date.now(),
        providers,
        connectedIds: new Set(),
        models,
      };
      liveCatalogCache.set('pi', result);
      return result;
    } catch (err) {
      return {
        ok: false,
        fetchedAt: Date.now(),
        providers: [],
        connectedIds: new Set(),
        models: [],
        error: err instanceof Error ? err.message : String(err),
      };
    } finally {
      liveCatalogInFlight.delete('pi');
    }
  })();

  liveCatalogInFlight.set('pi', promise);
  return promise;
}

function titleCaseProviderId(id: string): string {
  return id
    .split(/[-_./]+/)
    .filter(Boolean)
    .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
    .join(' ');
}

function authEntryType(entry: Record<string, unknown>): 'oauth' | 'api' | 'api_key' | 'environment' | undefined {
  const type = typeof entry.type === 'string' ? entry.type : '';
  if (type === 'oauth') return 'oauth';
  if (type === 'environment' || type === 'env') return 'environment';
  if (type === 'api_key') return 'api_key';
  if (type === 'api' || entry.key || entry.apiKey) return 'api';
  return undefined;
}

function envPresent(names?: string[]): boolean {
  if (!names || names.length === 0) return false;
  return names.some((name) => Boolean(process.env[name] && String(process.env[name]).trim()));
}

/**
 * Build `/connect` provider list strictly from real agent data (live CLI/daemon query)
 * merged with local auth.json / env vars. Never fabricates hardcoded provider lists.
 */
export function buildConnectProviders(
  agentId: string,
  auth: Record<string, unknown> | null | undefined,
  liveCatalog?: LiveConnectCatalog,
  isAgentAvailable: boolean = true,
  customProviderIds?: Set<string>
): { connectProviders: AgentConnectProvider[]; connectHint: string } {
  const id = normalizeAccountAgentId(agentId);
  const label = id === 'pi' ? 'Pi' : 'OpenCode';

  const authMap = new Map<string, { authType?: AgentConnectProvider['authType'] }>();
  for (const [key, raw] of Object.entries(auth || {})) {
    if (!raw || typeof raw !== 'object') continue;
    authMap.set(key, { authType: authEntryType(raw as Record<string, unknown>) });
  }

  const rows: AgentConnectProvider[] = [];
  const seen = new Set<string>();

  if (liveCatalog?.ok) {
    for (const item of liveCatalog.providers) {
      seen.add(item.id);
      const saved = authMap.get(item.id);
      const isCustomDefined = customProviderIds?.has(item.id) ?? false;
      const isLiveConnected = liveCatalog.connectedIds.has(item.id);
      const hasEnv = !saved && !isLiveConnected && envPresent(item.env);
      rows.push({
        id: item.id,
        name: item.name,
        methods: item.methods,
        status: saved || isLiveConnected ? 'connected' : hasEnv ? 'env' : 'new',
        authType: saved?.authType || (isCustomDefined ? 'api_key' : isLiveConnected ? 'environment' : undefined),
        preferredMethod: item.preferredMethod,
      });
    }
  }

  // Surface any locally saved credentials not present in the live catalog (or when live catalog is unavailable).
  for (const [providerId, saved] of authMap) {
    if (seen.has(providerId)) continue;
    seen.add(providerId);
    rows.push({
      id: providerId,
      name: titleCaseProviderId(providerId),
      methods: saved.authType === 'oauth' ? ['oauth'] : ['api_key'],
      status: 'connected',
      authType: saved.authType,
    });
  }

  // Sort: connected first, then env, then OAuth-capable, then alphabetical by name.
  const rank = (row: AgentConnectProvider) => {
    if (row.status === 'connected') return 0;
    if (row.status === 'env') return 1;
    if (row.methods.includes('oauth')) return 2;
    return 3;
  };
  rows.sort((a, b) => {
    const r = rank(a) - rank(b);
    if (r !== 0) return r;
    return a.name.localeCompare(b.name);
  });

  rows.push({
    id: 'other',
    name: t('Other / 自定义 API', 'Other / Custom API'),
    methods: ['other'],
    status: 'new',
    isCustom: true,
  });

  let connectHint: string;
  if (!isAgentAvailable) {
    connectHint = t(`未检测到 ${label} CLI，仅显示本地配置文件中的凭据`, `${label} CLI not detected; showing local credentials only`);
  } else if (liveCatalog?.ok) {
    connectHint = t(`实时读取自 ${label}：共 ${liveCatalog.providers.length} 个 Provider`, `Live from ${label}: ${liveCatalog.providers.length} providers`);
  } else {
    connectHint = t(`未能从 ${label} 实时获取 Provider 目录，仅显示本地已配置凭据`, `Could not fetch live providers from ${label}; showing local credentials`);
  }

  return { connectProviders: rows, connectHint };
}

function readJsonFile<T = Record<string, unknown>>(filePath: string): T | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    return JSON.parse(fs.readFileSync(filePath, 'utf8')) as T;
  } catch {
    return null;
  }
}

export function readJsoncFile<T = Record<string, unknown>>(filePath: string): T | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    const raw = fs.readFileSync(filePath, 'utf8');
    // Strip // and /* */ comments outside JSON strings, then trailing commas
    let out = '';
    let inString = false;
    let escaped = false;
    for (let i = 0; i < raw.length; i++) {
      const ch = raw[i];
      const next = raw[i + 1];
      if (inString) {
        out += ch;
        if (escaped) {
          escaped = false;
        } else if (ch === '\\') {
          escaped = true;
        } else if (ch === '"') {
          inString = false;
        }
        continue;
      }
      if (ch === '"') {
        inString = true;
        out += ch;
        continue;
      }
      if (ch === '/' && next === '/') {
        while (i < raw.length && raw[i] !== '\n') i++;
        out += '\n';
        continue;
      }
      if (ch === '/' && next === '*') {
        i += 2;
        while (i < raw.length && !(raw[i] === '*' && raw[i + 1] === '/')) i++;
        i++;
        continue;
      }
      out += ch;
    }
    const noTrailingCommas = out.replace(/,\s*([}\]])/g, '$1');
    return JSON.parse(noTrailingCommas) as T;
  } catch {
    return null;
  }
}

export function resolveOpenCodeConfigPath(home: string): string {
  const jsonPath = path.join(home, '.config', 'opencode', 'opencode.json');
  if (fs.existsSync(jsonPath)) return jsonPath;
  const jsoncPath = path.join(home, '.config', 'opencode', 'opencode.jsonc');
  if (fs.existsSync(jsoncPath)) return jsoncPath;
  return jsonPath;
}

export function readAntigravityMergedSettings(home: string): Record<string, any> {
  const legacy = readJsonFile<any>(path.join(home, '.gemini', 'settings.json')) || {};
  const primary = readJsonFile<any>(path.join(home, '.gemini', 'antigravity-cli', 'settings.json')) || {};
  return {
    ...legacy,
    ...primary,
    env: {
      ...(legacy.env && typeof legacy.env === 'object' ? legacy.env : {}),
      ...(primary.env && typeof primary.env === 'object' ? primary.env : {}),
    },
    security: {
      ...(legacy.security && typeof legacy.security === 'object' ? legacy.security : {}),
      ...(primary.security && typeof primary.security === 'object' ? primary.security : {}),
    },
    ui: {
      ...(legacy.ui && typeof legacy.ui === 'object' ? legacy.ui : {}),
      ...(primary.ui && typeof primary.ui === 'object' ? primary.ui : {}),
    },
  };
}

export function resolveCursorModelId(config: Record<string, any>): string | undefined {
  if (typeof config.model === 'string' && config.model) return config.model;
  if (config.model && typeof config.model === 'object' && typeof config.model.modelId === 'string') {
    return config.model.modelId;
  }
  if (typeof config.selectedModel === 'string' && config.selectedModel) return config.selectedModel;
  return undefined;
}

function writeJsonFile(filePath: string, data: unknown): void {
  const dir = path.dirname(filePath);
  if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2) + '\n', 'utf8');
}

function readText(filePath: string): string {
  try {
    return fs.existsSync(filePath) ? fs.readFileSync(filePath, 'utf8') : '';
  } catch {
    return '';
  }
}

function writeText(filePath: string, text: string): void {
  const dir = path.dirname(filePath);
  if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(filePath, text, 'utf8');
}

function splitTomlTop(text: string): { head: string; tail: string } {
  const sectionIdx = text.search(/^\[/m);
  if (sectionIdx === -1) return { head: text, tail: '' };
  return { head: text.slice(0, sectionIdx), tail: text.slice(sectionIdx) };
}

function upsertTomlTopRaw(text: string, key: string, rawLiteral: string): string {
  const line = `${key} = ${rawLiteral}`;
  const { head, tail } = splitTomlTop(text);
  const re = new RegExp(`^${key}\\s*=\\s*.*$`, 'm');
  if (re.test(head)) return head.replace(re, line) + tail;
  const prefix = head.trimEnd() ? head.trimEnd() + '\n' : '';
  return prefix + line + '\n' + tail;
}

function upsertTomlTopKey(text: string, key: string, value: string): string {
  return upsertTomlTopRaw(text, key, JSON.stringify(value));
}

function upsertTomlSectionRaw(
  text: string,
  section: string,
  key: string,
  rawLiteral: string
): string {
  const sectionHeader = `[${section}]`;
  const line = `${key} = ${rawLiteral}`;
  const sectionStart = text.indexOf(sectionHeader);
  if (sectionStart === -1) {
    const block = `\n${sectionHeader}\n${line}\n`;
    return text.trimEnd() + block;
  }
  const afterHeader = sectionStart + sectionHeader.length;
  const nextSection = text.slice(afterHeader).search(/\n\[/);
  const sectionEnd = nextSection === -1 ? text.length : afterHeader + nextSection;
  const body = text.slice(afterHeader, sectionEnd);
  const keyRe = new RegExp(`^${key}\\s*=\\s*.*$`, 'm');
  let newBody: string;
  if (keyRe.test(body)) {
    newBody = body.replace(keyRe, line);
  } else {
    newBody = body.replace(/^\n?/, '\n') + (body.endsWith('\n') ? '' : '\n') + line + '\n';
  }
  return text.slice(0, afterHeader) + newBody + text.slice(sectionEnd);
}

function deleteTomlSectionKey(text: string, section: string, key: string): string {
  const sectionHeader = `[${section}]`;
  const sectionStart = text.indexOf(sectionHeader);
  if (sectionStart === -1) return text;
  const afterHeader = sectionStart + sectionHeader.length;
  const nextSection = text.slice(afterHeader).search(/\n\[/);
  const sectionEnd = nextSection === -1 ? text.length : afterHeader + nextSection;
  const body = text.slice(afterHeader, sectionEnd);
  const keyRe = new RegExp(`^${key}\\s*=\\s*.*(?:\\r?\\n)?`, 'm');
  return text.slice(0, afterHeader) + body.replace(keyRe, '') + text.slice(sectionEnd);
}

function deleteTomlTopKey(text: string, key: string): string {
  const { head, tail } = splitTomlTop(text);
  const re = new RegExp(`^${key}\\s*=\\s*.*(?:\\r?\\n)?`, 'm');
  return head.replace(re, '') + tail;
}

function upsertTomlSectionKey(
  text: string,
  section: string,
  key: string,
  value: string
): string {
  return upsertTomlSectionRaw(text, section, key, JSON.stringify(value));
}

function parseTomlTopValue(text: string, key: string): string | undefined {
  const { head } = splitTomlTop(text);
  const m = head.match(new RegExp(`^${key}\\s*=\\s*(.+)$`, 'm'));
  if (!m) return undefined;
  let v = m[1].trim();
  if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
    v = v.slice(1, -1);
  }
  return v;
}

function parseTomlSectionValue(text: string, section: string, key: string): string | undefined {
  const sectionHeader = `[${section}]`;
  const sectionStart = text.indexOf(sectionHeader);
  if (sectionStart === -1) return undefined;
  const afterHeader = sectionStart + sectionHeader.length;
  const nextSection = text.slice(afterHeader).search(/\n\[/);
  const sectionEnd = nextSection === -1 ? text.length : afterHeader + nextSection;
  const body = text.slice(afterHeader, sectionEnd);
  const m = body.match(new RegExp(`^${key}\\s*=\\s*(.+)$`, 'm'));
  if (!m) return undefined;
  let v = m[1].trim();
  if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
    v = v.slice(1, -1);
  }
  return v;
}

function parseTomlArray(text: string, key: string): string[] {
  const m = text.match(new RegExp(`^${key}\\s*=\\s*\\[(.*)\\]\\s*$`, 'm'));
  if (!m) return [];
  return m[1]
    .split(',')
    .map((p) => p.trim().replace(/^["']|["']$/g, ''))
    .filter(Boolean);
}

function catalogModels(agent: DiscoveredAgent | undefined): string[] {
  const models = agent?.sessionOptions?.models || [];
  return models.map((m) => m.id).filter(Boolean);
}

function catalogEffortChoices(agent: DiscoveredAgent | undefined): string[] {
  const models = agent?.sessionOptions?.models || [];
  for (const model of models) {
    const opt = (model.options || []).find((o) => o.id === 'effort' || o.id === 'thinking');
    if (opt?.choices?.length) {
      return opt.choices.map((c) => c.value).filter(Boolean);
    }
  }
  return [];
}

function parseBooleanSetting(val: unknown): boolean | undefined {
  if (typeof val === 'boolean') return val;
  if (val === 'true') return true;
  if (val === 'false') return false;
  return undefined;
}

function buildClaudeSettings(settings: Record<string, any>): AgentEditableSetting[] {
  const permissions =
    settings.permissions && typeof settings.permissions === 'object' ? settings.permissions : {};
  const env = settings.env && typeof settings.env === 'object' ? settings.env : {};
  const defaultMode = typeof permissions.defaultMode === 'string' ? permissions.defaultMode : '';
  const language = typeof settings.language === 'string' ? settings.language : '';
  const authEnvVar =
    typeof env.ANTHROPIC_AUTH_TOKEN === 'string' &&
    env.ANTHROPIC_AUTH_TOKEN &&
    !(typeof env.ANTHROPIC_API_KEY === 'string' && env.ANTHROPIC_API_KEY)
      ? 'ANTHROPIC_AUTH_TOKEN'
      : 'ANTHROPIC_API_KEY';

  return [
    {
      key: 'env.authVar',
      label: t('认证凭据变量', 'Auth Env Var'),
      description: t('仅使用 API Key / 第三方代理端点时需要；官方订阅登录无需修改', 'Only needed for API Key / third-party endpoints; leave blank for official subscription'),
      kind: 'select',
      value: authEnvVar,
      choices: [
        { value: 'ANTHROPIC_API_KEY', label: 'ANTHROPIC_API_KEY' },
        { value: 'ANTHROPIC_AUTH_TOKEN', label: 'ANTHROPIC_AUTH_TOKEN' },
      ],
    },
    {
      key: 'permissions.defaultMode',
      label: t('默认权限模式', 'Default Permission Mode'),
      description: t('控制文件修改与命令执行的确认方式', 'Controls how file edits and commands are confirmed'),
      kind: 'select',
      value: defaultMode,
      choices: [
        { value: '', label: t('跟随 CLI 默认', 'Follow CLI Default') },
        { value: 'default', label: t('默认 (每次询问)', 'Default (Ask Every Time)') },
        { value: 'acceptEdits', label: t('自动接受编辑 (acceptEdits)', 'Auto Accept Edits (acceptEdits)') },
        { value: 'plan', label: t('规划只读 (plan)', 'Plan Read-Only (plan)') },
        { value: 'dontAsk', label: t('不主动询问 (dontAsk)', 'Do Not Ask (dontAsk)') },
        { value: 'bypassPermissions', label: t('跳过权限检查 (bypass)', 'Bypass Permissions (bypass)') },
      ],
    },
    {
      key: 'alwaysThinkingEnabled',
      label: t('始终开启思考', 'Always Thinking'),
      description: t('新会话默认启用扩展思考', 'Enable extended thinking by default in new sessions'),
      kind: 'toggle',
      value: settings.alwaysThinkingEnabled === true ? 'true' : 'false',
    },
    {
      key: 'autoCompactEnabled',
      label: t('自动压缩上下文', 'Auto Compact Context'),
      description: t('接近上下文上限时自动摘要压缩', 'Automatically summarize when approaching context limit'),
      kind: 'toggle',
      value: settings.autoCompactEnabled === false ? 'false' : 'true',
    },
    {
      key: 'language',
      label: t('回复语言', 'Response Language'),
      description: t('指定 Claude 回复使用的偏好语言', 'Preferred language for Claude responses'),
      kind: 'select',
      value: language,
      choices: [
        { value: '', label: t('默认', 'Default') },
        { value: 'chinese', label: t('中文 (chinese)', 'Chinese (chinese)') },
        { value: 'english', label: 'English (english)' },
        { value: 'japanese', label: '日本語 (japanese)' },
      ],
    },
    {
      key: 'env.ANTHROPIC_DEFAULT_HAIKU_MODEL',
      label: t('Haiku 模型', 'Haiku Model'),
      description: t('仅第三方端点需映射子任务模型名时填写；官方登录可留空', 'Optional model mapping for third-party endpoints; leave blank for official login'),
      kind: 'text',
      value: typeof env.ANTHROPIC_DEFAULT_HAIKU_MODEL === 'string' ? env.ANTHROPIC_DEFAULT_HAIKU_MODEL : '',
      placeholder: t('留空默认', 'Leave blank for default'),
    },
    {
      key: 'env.ANTHROPIC_DEFAULT_SONNET_MODEL',
      label: t('Sonnet 模型', 'Sonnet Model'),
      description: t('仅第三方端点需映射 Sonnet 模型名时填写；官方登录可留空', 'Optional Sonnet model mapping for third-party endpoints; leave blank for official login'),
      kind: 'text',
      value: typeof env.ANTHROPIC_DEFAULT_SONNET_MODEL === 'string' ? env.ANTHROPIC_DEFAULT_SONNET_MODEL : '',
      placeholder: t('留空默认', 'Leave blank for default'),
    },
    {
      key: 'env.ANTHROPIC_DEFAULT_OPUS_MODEL',
      label: t('Opus 模型', 'Opus Model'),
      description: t('仅第三方端点需映射 Opus 模型名时填写；官方登录可留空', 'Optional Opus model mapping for third-party endpoints; leave blank for official login'),
      kind: 'text',
      value: typeof env.ANTHROPIC_DEFAULT_OPUS_MODEL === 'string' ? env.ANTHROPIC_DEFAULT_OPUS_MODEL : '',
      placeholder: t('留空默认', 'Leave blank for default'),
    },
    {
      key: 'env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC',
      label: t('禁用非必要流量', 'Disable Nonessential Traffic'),
      description: t('仅自定义/代理端点建议开启；官方登录可保持关闭', 'Recommended for custom/proxy endpoints; keep off for official login'),
      kind: 'toggle',
      value: env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC === '1' || env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC === 'true' ? 'true' : 'false',
    },
  ];
}

function buildCodexSettings(text: string): AgentEditableSetting[] {
  const providerId = parseTomlTopValue(text, 'model_provider') || '';
  const wireApi = providerId
    ? parseTomlSectionValue(text, `model_providers.${providerId}`, 'wire_api') || ''
    : '';
  return [
    {
      key: 'preferred_auth_method',
      label: t('认证方式', 'Auth Method'),
      description: t('仅同时存在订阅与 API Key 时需指定；单一登录方式保持默认即可', 'Only needed when both subscription and API Key exist'),
      kind: 'select',
      value: parseTomlTopValue(text, 'preferred_auth_method') || '',
      choices: [
        { value: '', label: '默认 (自动)' },
        { value: 'chatgpt', label: 'ChatGPT 登录 (chatgpt)' },
        { value: 'apikey', label: 'API Key (apikey)' },
      ],
    },
    {
      key: 'wire_api',
      label: t('协议格式', 'Wire Protocol'),
      description: t('仅配置自定义/第三方端点时需要；ChatGPT 订阅登录无需设置', 'Only for custom/third-party endpoints; not needed for ChatGPT subscription'),
      kind: 'select',
      value: wireApi,
      choices: [
        { value: '', label: '默认' },
        { value: 'responses', label: 'Responses API (responses)' },
        { value: 'chat', label: 'Chat Completions (chat)' },
      ],
    },
    {
      key: 'approval_policy',
      label: t('审批策略', 'Approval Policy'),
      description: t('执行命令或修改文件前何时请求确认', 'When to ask confirmation before running commands or editing files'),
      kind: 'select',
      value: parseTomlTopValue(text, 'approval_policy') || '',
      choices: [
        { value: '', label: '跟随 CLI 默认' },
        { value: 'on-request', label: t('按需询问 (on-request)', 'On Request (on-request)') },
        { value: 'untrusted', label: t('仅信任只读 (untrusted)', 'Untrusted (untrusted)') },
        { value: 'on-failure', label: t('失败时询问 (on-failure)', 'On Failure (on-failure)') },
        { value: 'never', label: t('从不询问 (never)', 'Never (never)') },
      ],
    },
    {
      key: 'sandbox_mode',
      label: t('沙盒模式', 'Sandbox Mode'),
      description: t('限制文件写入与系统命令的访问边界', 'Restricts file write and shell access boundaries'),
      kind: 'select',
      value: parseTomlTopValue(text, 'sandbox_mode') || '',
      choices: [
        { value: '', label: '跟随 CLI 默认' },
        { value: 'read-only', label: t('只读 (read-only)', 'Read-Only (read-only)') },
        { value: 'workspace-write', label: t('工作区可写 (workspace-write)', 'Workspace Write (workspace-write)') },
        { value: 'danger-full-access', label: t('完全访问 (danger-full-access)', 'Full Access (danger-full-access)') },
      ],
    },
    {
      key: 'approvals_reviewer',
      label: t('审批方式', 'Approval Reviewer'),
      description: t('由用户手动确认或 Guardian 自动审查', 'Manual user confirmation or Guardian auto review'),
      kind: 'select',
      value: parseTomlTopValue(text, 'approvals_reviewer') || '',
      choices: [
        { value: '', label: '默认' },
        { value: 'user', label: t('人工审批 (user)', 'User (user)') },
        { value: 'auto_review', label: t('自动审查 (auto_review)', 'Auto Review (auto_review)') },
      ],
    },
    {
      key: 'web_search',
      label: t('联网搜索', 'Web Search'),
      description: t('控制 Codex 是否允许使用网页搜索工具', 'Controls whether Codex can use web search'),
      kind: 'select',
      value: parseTomlTopValue(text, 'web_search') || '',
      choices: [
        { value: '', label: '默认' },
        { value: 'cached', label: t('缓存搜索 (cached)', 'Cached (cached)') },
        { value: 'live', label: t('实时搜索 (live)', 'Live (live)') },
        { value: 'disabled', label: t('禁用 (disabled)', 'Disabled (disabled)') },
      ],
    },
    {
      key: 'personality',
      label: t('交互风格', 'Personality'),
      description: t('调整 Codex 回复的语气与详略程度', 'Adjusts tone and verbosity of Codex responses'),
      kind: 'select',
      value: parseTomlTopValue(text, 'personality') || '',
      choices: [
        { value: '', label: '默认' },
        { value: 'pragmatic', label: t('务实简洁 (pragmatic)', 'Pragmatic (pragmatic)') },
        { value: 'friendly', label: t('友好详细 (friendly)', 'Friendly (friendly)') },
        { value: 'none', label: t('无设定 (none)', 'None (none)') },
      ],
    },
    {
      key: 'model_auto_compact_token_limit',
      label: t('自动压缩阈值', 'Auto Compact Limit'),
      description: t('达到指定 Token 数时触发自动上下文压缩', 'Token threshold to trigger automatic context compaction'),
      kind: 'text',
      value: parseTomlTopValue(text, 'model_auto_compact_token_limit') || '',
      placeholder: '如 200000',
    },
    {
      key: 'model_context_window',
      label: t('上下文窗口', 'Context Window'),
      description: t('自定义端点可显式指定模型上下文 Token 上限', 'Explicit context token limit for custom endpoints'),
      kind: 'text',
      value: parseTomlTopValue(text, 'model_context_window') || '',
      placeholder: '如 128000',
    },
    {
      key: 'review_model',
      label: t('代码审查模型', 'Review Model'),
      description: t('用于 /review 任务的模型 ID（留空则跟随默认模型）', 'Model ID for /review tasks (defaults to main model)'),
      kind: 'text',
      value: parseTomlTopValue(text, 'review_model') || '',
      placeholder: '留空默认',
    },
  ];
}

export function parseSimpleYaml(text: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const colon = line.indexOf(':');
    if (colon <= 0) continue;
    const key = line.slice(0, colon).trim();
    let val = line.slice(colon + 1).trim();
    // Strip inline comment if unquoted
    if (!val.startsWith('"') && !val.startsWith("'")) {
      const hash = val.indexOf(' #');
      if (hash !== -1) val = val.slice(0, hash).trim();
    }
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    if (key) out[key] = val;
  }
  return out;
}

function upsertSimpleYamlKey(text: string, key: string, value: string | boolean): string {
  const formatted = typeof value === 'boolean' ? String(value) : JSON.stringify(value);
  const line = `${key}: ${formatted}`;
  const re = new RegExp(`^${key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\s*:.*$`, 'm');
  if (re.test(text)) return text.replace(re, line);
  const prefix = text.trimEnd() ? text.trimEnd() + '\n' : '';
  return prefix + line + '\n';
}

function deleteSimpleYamlKey(text: string, key: string): string {
  const re = new RegExp(`^${key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\s*:.*(?:\\r?\\n)?`, 'm');
  return text.replace(re, '');
}

export interface OpenCodeProviderEntry {
  providerId: string;
  baseUrl?: string;
  hasApiKey: boolean;
  apiKey?: string;
  models: string[];
}

export function listOpenCodeCustomProviders(config: Record<string, any>): OpenCodeProviderEntry[] {
  const providers =
    config.provider && typeof config.provider === 'object'
      ? (config.provider as Record<string, any>)
      : {};
  const list: OpenCodeProviderEntry[] = [];
  for (const [pid, entry] of Object.entries(providers)) {
    if (!entry || typeof entry !== 'object') continue;
    const opts =
      entry.options && typeof entry.options === 'object'
        ? (entry.options as Record<string, any>)
        : {};
    const baseUrl =
      typeof opts.baseURL === 'string' && opts.baseURL.trim()
        ? opts.baseURL.trim()
        : typeof opts.baseUrl === 'string' && opts.baseUrl.trim()
          ? opts.baseUrl.trim()
          : undefined;
    const apiKey = typeof opts.apiKey === 'string' && opts.apiKey.trim() ? opts.apiKey.trim() : '';
    const modelsObj =
      entry.models && typeof entry.models === 'object'
        ? (entry.models as Record<string, unknown>)
        : {};
    const models = Object.keys(modelsObj);
    if (baseUrl || apiKey || models.length > 0) {
      list.push({
        providerId: pid,
        baseUrl,
        hasApiKey: Boolean(apiKey),
        apiKey: apiKey || undefined,
        models,
      });
    }
  }
  return list;
}

export function resolveOpenCodeCustomProvider(config: Record<string, any>): {
  providerId: string;
  baseUrl?: string;
  hasApiKey: boolean;
  models: string[];
} {
  const list = listOpenCodeCustomProviders(config);
  const modelStr = typeof config.model === 'string' ? config.model.trim() : '';
  const modelPrefix = modelStr.includes('/') ? modelStr.split('/')[0] : '';
  if (modelPrefix) {
    const matched = list.find((p) => p.providerId === modelPrefix);
    if (matched) return matched;
  }
  if (list.length > 0) return list[0];
  return { providerId: 'custom', baseUrl: undefined, hasApiKey: false, models: [] };
}

function buildOpenCodeSettings(
  config: Record<string, any>
): AgentEditableSetting[] {
  const defaultAgent = typeof config.default_agent === 'string' ? config.default_agent : '';
  const compaction =
    config.compaction && typeof config.compaction === 'object' ? config.compaction : {};
  return [
    {
      key: 'default_agent',
      label: t('默认 Agent', 'Default Agent'),
      description: t('启动 OpenCode 时的默认角色模式（build / plan）', 'Default OpenCode mode on startup (build / plan)'),
      kind: 'select',
      value: defaultAgent,
      choices: [
        { value: '', label: '默认 (build)' },
        { value: 'build', label: 'Build (默认执行)' },
        { value: 'plan', label: 'Plan (只读规划)' },
      ],
    },
    {
      key: 'small_model',
      label: t('轻量模型', 'Lightweight Model'),
      description: t('用于标题生成、摘要等后台轻量任务的模型（opencode.json small_model）', 'Model for background tasks like title generation (opencode.json small_model)'),
      kind: 'text',
      value: typeof config.small_model === 'string' ? config.small_model : '',
      placeholder: '留空默认',
    },
    {
      key: 'compaction.auto',
      label: t('自动压缩上下文', 'Auto Compact Context'),
      description: t('接近上下文上限时自动摘要压缩会话历史', 'Automatically summarize history when approaching context limit'),
      kind: 'toggle',
      value: compaction.auto === false ? 'false' : 'true',
    },
  ];
}

function buildAntigravitySettings(): AgentEditableSetting[] {
  return [];
}

function buildCursorSettings(config: Record<string, any>): AgentEditableSetting[] {
  const sandbox = config.sandbox && typeof config.sandbox === 'object' ? config.sandbox : {};
  return [
    {
      key: 'approvalMode',
      label: t('审批策略', 'Approval Policy'),
      description: t('控制 Cursor Agent 执行工具与命令的默认审批模式', 'Default approval mode for Cursor Agent tools and commands'),
      kind: 'select',
      value: typeof config.approvalMode === 'string' ? config.approvalMode : '',
      choices: [
        { value: '', label: '默认' },
        { value: 'ask', label: t('每次询问 (ask)', 'Ask Every Time (ask)') },
        { value: 'unrestricted', label: t('自动执行 (unrestricted)', 'Unrestricted (unrestricted)') },
      ],
    },
    {
      key: 'sandbox.mode',
      label: t('沙箱模式', 'Sandbox Mode'),
      description: t('控制 Cursor Agent 命令执行的沙箱隔离', 'Controls sandbox isolation for Cursor Agent commands'),
      kind: 'select',
      value: typeof sandbox.mode === 'string' ? sandbox.mode : '',
      choices: [
        { value: '', label: '默认' },
        { value: 'enabled', label: t('启用沙箱 (enabled)', 'Enabled (enabled)') },
        { value: 'disabled', label: t('禁用沙箱 (disabled)', 'Disabled (disabled)') },
      ],
    },
  ];
}

function buildAiderSettings(kv: Record<string, string>): AgentEditableSetting[] {
  const hasAnthropic = Boolean(kv['anthropic-api-key'] || process.env.ANTHROPIC_API_KEY);
  const hasOpenai = Boolean(kv['openai-api-key'] || process.env.OPENAI_API_KEY);
  const apiKeyVar = hasAnthropic && !hasOpenai ? 'anthropic-api-key' : 'openai-api-key';
  return [
    {
      key: 'apiKeyVar',
      label: 'Key 字段',
      description: '指定写入 ~/.aider.conf.yml 的 API Key 字段',
      kind: 'select',
      value: apiKeyVar,
      choices: [
        { value: 'openai-api-key', label: 'openai-api-key' },
        { value: 'anthropic-api-key', label: 'anthropic-api-key' },
      ],
    },
    {
      key: 'weak-model',
      label: '辅助模型',
      description: '用于生成 commit 信息与仓库摘要的轻量模型（weak-model）',
      kind: 'text',
      value: kv['weak-model'] || '',
      placeholder: '留空默认',
    },
    {
      key: 'edit-format',
      label: '代码编辑格式',
      description: '控制 Aider 应用代码修改的 diff 格式',
      kind: 'select',
      value: kv['edit-format'] || '',
      choices: [
        { value: '', label: '默认 (自动)' },
        { value: 'diff', label: 'diff' },
        { value: 'whole', label: 'whole' },
        { value: 'udiff', label: 'udiff' },
        { value: 'diff-fenced', label: 'diff-fenced' },
      ],
    },
    {
      key: 'auto-commits',
      label: '自动 Git 提交',
      description: '每次修改文件后自动创建 Git commit',
      kind: 'toggle',
      value: kv['auto-commits'] === 'false' ? 'false' : 'true',
    },
    {
      key: 'auto-lint',
      label: '自动 Lint 检查',
      description: '每次编辑后自动运行语法/Lint 检查',
      kind: 'toggle',
      value: kv['auto-lint'] === 'false' ? 'false' : 'true',
    },
    {
      key: 'stream',
      label: '流式输出',
      description: '实时流式输出模型响应',
      kind: 'toggle',
      value: kv['stream'] === 'false' ? 'false' : 'true',
    },
  ];
}

export interface PiProviderEntry {
  providerId: string;
  baseUrl?: string;
  apiType?: string;
  hasApiKey: boolean;
  apiKey?: string;
  models: string[];
}

export function listPiCustomProviders(modelsConfig: Record<string, any>): PiProviderEntry[] {
  const providers =
    modelsConfig.providers && typeof modelsConfig.providers === 'object'
      ? (modelsConfig.providers as Record<string, any>)
      : {};
  const list: PiProviderEntry[] = [];
  for (const [pid, entry] of Object.entries(providers)) {
    if (!entry || typeof entry !== 'object') continue;
    const baseUrl =
      typeof entry.baseUrl === 'string' && entry.baseUrl.trim()
        ? entry.baseUrl.trim()
        : typeof entry.baseURL === 'string' && entry.baseURL.trim()
          ? entry.baseURL.trim()
          : undefined;
    const apiType =
      typeof entry.apiType === 'string'
        ? entry.apiType
        : typeof entry.api === 'string'
          ? entry.api
          : undefined;
    const apiKey = typeof entry.apiKey === 'string' && entry.apiKey.trim() ? entry.apiKey.trim() : '';
    const modelsArr = Array.isArray(entry.models) ? entry.models : [];
    const models = modelsArr
      .map((m: any) => (m && typeof m === 'object' && typeof m.id === 'string' ? m.id : typeof m === 'string' ? m : ''))
      .filter(Boolean);
    if (baseUrl || apiKey || models.length > 0) {
      list.push({
        providerId: pid,
        baseUrl,
        apiType,
        hasApiKey: Boolean(apiKey),
        apiKey: apiKey || undefined,
        models,
      });
    }
  }
  return list;
}

export function resolvePiCustomProvider(
  modelsConfig: Record<string, any>,
  preferredProvider?: string
): {
  providerId: string;
  baseUrl?: string;
  apiType?: string;
  hasApiKey: boolean;
  models: string[];
} {
  const list = listPiCustomProviders(modelsConfig);
  if (preferredProvider) {
    const matched = list.find((p) => p.providerId === preferredProvider);
    if (matched) return matched;
  }
  if (list.length > 0) return list[0];
  return { providerId: 'custom', baseUrl: undefined, apiType: undefined, hasApiKey: false, models: [] };
}

function buildPiSettings(
  settings: Record<string, any>
): AgentEditableSetting[] {
  const defaultProvider = typeof settings.defaultProvider === 'string' ? settings.defaultProvider : '';
  const compaction =
    settings.compaction && typeof settings.compaction === 'object' ? settings.compaction : {};
  return [
    {
      key: 'defaultProvider',
      label: t('默认 Provider', 'Default Provider'),
      description: t('Pi 启动时默认使用的 Provider（如 anthropic / openai / ollama）', 'Default Provider when Pi starts (e.g. anthropic / openai / ollama)'),
      kind: 'text',
      value: defaultProvider,
      placeholder: '留空默认',
    },
    {
      key: 'compaction.enabled',
      label: t('自动压缩上下文', 'Auto Compact Context'),
      description: t('接近上下文上限时自动摘要压缩会话历史', 'Automatically summarize history when approaching context limit'),
      kind: 'toggle',
      value: compaction.enabled === false ? 'false' : 'true',
    },
  ];
}

const DEFAULT_MODEL_CHOICES: Record<string, string[]> = {
  antigravity: [
    'gemini-2.5-pro',
    'gemini-2.5-flash',
    'gemini-2.0-flash',
  ],
  cursor: [
    'claude-4-sonnet',
    'claude-4-opus',
    'gpt-5',
    'gemini-2.5-pro',
    'auto',
  ],
};

function resolveModelChoices(
  agentId: string,
  agent?: DiscoveredAgent,
  configuredModel?: string
): string[] {
  return Array.from(
    new Set([
      ...catalogModels(agent),
      ...(DEFAULT_MODEL_CHOICES[agentId] || []),
      ...(configuredModel ? [configuredModel] : []),
    ])
  );
}

export async function getEditableConfigAsync(
  agentId: string,
  agent?: DiscoveredAgent,
  homeDir: string = os.homedir()
): Promise<AgentEditableConfig> {
  const id = normalizeAccountAgentId(agentId);
  const available = agent ? agent.isAvailable : Boolean(resolveBinary(id === 'pi' ? 'pi' : 'opencode'));
  let liveCatalog: LiveConnectCatalog | undefined;
  if (id === 'opencode' && available) {
    liveCatalog = await fetchOpenCodeLiveCatalog(agent?.binaryPath);
  } else if (id === 'pi' && available) {
    liveCatalog = await fetchPiLiveCatalog(agent?.binaryPath);
  }
  return getEditableConfig(agentId, agent, homeDir, liveCatalog);
}

export function getEditableConfig(
  agentId: string,
  agent?: DiscoveredAgent,
  homeDir: string = os.homedir(),
  liveCatalogOverride?: LiveConnectCatalog
): AgentEditableConfig {
  const home = homeDir;
  const id = normalizeAccountAgentId(agentId);

  if (id === 'claude-code') {
    const settings = readJsonFile<any>(path.join(home, '.claude', 'settings.json')) || {};
    const env = (settings.env && typeof settings.env === 'object' ? settings.env : {}) as Record<
      string,
      unknown
    >;
    const modelChoices = Array.from(
      new Set([
        ...catalogModels(agent),
        ...(typeof settings.model === 'string' ? [settings.model] : []),
      ])
    );
    const effortChoices = Array.from(
      new Set([
        ...catalogEffortChoices(agent),
        'low',
        'medium',
        'high',
        ...(typeof settings.effortLevel === 'string' ? [settings.effortLevel] : []),
      ])
    );
    return {
      model: typeof settings.model === 'string' ? settings.model : undefined,
      effort: typeof settings.effortLevel === 'string' ? settings.effortLevel : undefined,
      baseUrl:
        typeof env.ANTHROPIC_BASE_URL === 'string' ? env.ANTHROPIC_BASE_URL : undefined,
      hasApiKey: Boolean(
        (typeof env.ANTHROPIC_API_KEY === 'string' && env.ANTHROPIC_API_KEY) ||
          (typeof env.ANTHROPIC_AUTH_TOKEN === 'string' && env.ANTHROPIC_AUTH_TOKEN) ||
          process.env.ANTHROPIC_API_KEY ||
          process.env.ANTHROPIC_AUTH_TOKEN
      ),
      modelChoices,
      effortChoices,
      canEditModel: true,
      canEditEffort: true,
      canEditBaseUrl: true,
      canEditApiKey: true,
      settings: buildClaudeSettings(settings),
    };
  }

  if (id === 'codex') {
    const text = readText(path.join(home, '.codex', 'config.toml'));
    const providerId = parseTomlTopValue(text, 'model_provider') || '';
    const section = providerId ? `model_providers.${providerId}` : '';
    const baseUrl = section ? parseTomlSectionValue(text, section, 'base_url') : undefined;
    const effortFromConfig = parseTomlTopValue(text, 'model_reasoning_effort');
    const effortChoices = Array.from(
      new Set([
        ...parseTomlArray(text, 'enabled-reasoning-efforts'),
        ...catalogEffortChoices(agent),
        'low',
        'medium',
        'high',
        'xhigh',
        ...(effortFromConfig ? [effortFromConfig] : []),
      ])
    );
    const model = parseTomlTopValue(text, 'model');
    const modelChoices = Array.from(new Set([...catalogModels(agent), ...(model ? [model] : [])]));
    const auth = readJsonFile<any>(path.join(home, '.codex', 'auth.json')) || {};
    return {
      model,
      effort: effortFromConfig,
      baseUrl,
      hasApiKey: Boolean(
        (typeof auth.OPENAI_API_KEY === 'string' && auth.OPENAI_API_KEY) ||
          process.env.OPENAI_API_KEY
      ),
      modelChoices,
      effortChoices,
      canEditModel: true,
      canEditEffort: true,
      canEditBaseUrl: true,
      canEditApiKey: true,
      canLogin: true,
      settings: buildCodexSettings(text),
    };
  }

  if (id === 'opencode') {
    const configPath = resolveOpenCodeConfigPath(home);
    const config = readJsoncFile<any>(configPath) || {};
    const auth = readJsonFile<any>(path.join(home, '.local', 'share', 'opencode', 'auth.json')) || {};
    const custom = resolveOpenCodeCustomProvider(config);
    const allCustomProviders = listOpenCodeCustomProviders(config);
    const providerModels = allCustomProviders.flatMap((p) =>
      p.models.map((m) => (m.includes('/') ? m : `${p.providerId}/${m}`))
    );
    const liveCatalog = liveCatalogOverride ?? getCachedLiveCatalog('opencode');
    const isAgentAvailable = agent ? agent.isAvailable : Boolean(resolveBinary('opencode'));
    const model = typeof config.model === 'string' ? config.model : undefined;
    const modelChoices = Array.from(
      new Set([
        ...(liveCatalog?.ok ? liveCatalog.models : []),
        ...providerModels,
        ...resolveModelChoices('opencode', agent, model),
      ])
    );
    const hasAuthApiKey = Object.values(auth).some(
      (entry: any) => entry && typeof entry === 'object' && entry.type === 'api' && Boolean(entry.key)
    );
    const connect = buildConnectProviders(
      'opencode',
      auth,
      liveCatalog,
      isAgentAvailable,
      new Set(allCustomProviders.map((p) => p.providerId))
    );
    return {
      model,
      baseUrl: custom.baseUrl,
      hasApiKey: Boolean(
        custom.hasApiKey ||
          hasAuthApiKey ||
          process.env.OPENAI_API_KEY ||
          process.env.ANTHROPIC_API_KEY ||
          process.env.OPENROUTER_API_KEY
      ),
      modelChoices,
      effortChoices: [],
      canEditModel: true,
      canEditEffort: false,
      canEditBaseUrl: true,
      canEditApiKey: true,
      canLogin: true,
      supportsMultiProvider: true,
      customProviders: allCustomProviders.map((p) => ({
        id: p.providerId,
        baseUrl: p.baseUrl,
        hasApiKey: p.hasApiKey,
        models: p.models,
      })),
      connectProviders: connect.connectProviders,
      connectHint: connect.connectHint,
      settings: buildOpenCodeSettings(config),
    };
  }

  if (id === 'antigravity') {
    const settings = readAntigravityMergedSettings(home);
    const env = (settings.env && typeof settings.env === 'object' ? settings.env : {}) as Record<
      string,
      unknown
    >;
    const model =
      (typeof settings.model === 'string' && settings.model) ||
      (settings.model && typeof settings.model === 'object' && typeof settings.model.name === 'string'
        ? settings.model.name
        : '') ||
      (typeof settings.selectedModel === 'string' && settings.selectedModel) ||
      undefined;
    const modelChoices = resolveModelChoices('antigravity', agent, model);
    return {
      model,
      baseUrl: undefined,
      hasApiKey: false,
      modelChoices,
      effortChoices: [],
      canEditModel: true,
      canEditEffort: false,
      canEditBaseUrl: false,
      canEditApiKey: false,
      canLogin: true,
      settings: buildAntigravitySettings(),
    };
  }

  if (id === 'cursor') {
    const config = readJsonFile<any>(path.join(home, '.cursor', 'cli-config.json')) || {};
    const model = resolveCursorModelId(config);
    const modelChoices = resolveModelChoices('cursor', agent, model);
    return {
      model,
      hasApiKey: false,
      modelChoices,
      effortChoices: [],
      canEditModel: true,
      canEditEffort: false,
      canEditBaseUrl: false,
      canEditApiKey: false,
      canLogin: true,
      settings: buildCursorSettings(config),
    };
  }

  if (id === 'pi') {
    const settings = readJsonFile<any>(path.join(home, '.pi', 'agent', 'settings.json')) || {};
    const auth = readJsonFile<any>(path.join(home, '.pi', 'agent', 'auth.json')) || {};
    const modelsConfig = readJsonFile<any>(path.join(home, '.pi', 'agent', 'models.json')) || {};
    const custom = resolvePiCustomProvider(
      modelsConfig,
      typeof settings.defaultProvider === 'string' ? settings.defaultProvider : undefined
    );
    const allCustomProviders = listPiCustomProviders(modelsConfig);
    const providerModels = allCustomProviders.flatMap((p) => p.models);
    const liveCatalog = liveCatalogOverride ?? getCachedLiveCatalog('pi');
    const isAgentAvailable = agent ? agent.isAvailable : Boolean(resolveBinary('pi'));
    const model =
      (typeof settings.defaultModel === 'string' && settings.defaultModel) ||
      (typeof settings.model === 'string' && settings.model) ||
      undefined;
    const effort =
      typeof settings.defaultThinkingLevel === 'string'
        ? settings.defaultThinkingLevel
        : undefined;
    const modelChoices = Array.from(
      new Set([
        ...(liveCatalog?.ok ? liveCatalog.models : []),
        ...providerModels,
        ...resolveModelChoices('pi', agent, model),
      ])
    );
    const effortChoices = Array.from(
      new Set([
        ...catalogEffortChoices(agent),
        'off',
        'minimal',
        'low',
        'medium',
        'high',
        'xhigh',
        ...(effort ? [effort] : []),
      ])
    );
    const hasAuthKey = Object.values(auth).some(
      (entry: any) =>
        entry &&
        typeof entry === 'object' &&
        (entry.type === 'api_key' || Boolean(entry.key) || Boolean(entry.apiKey))
    );
    const connect = buildConnectProviders('pi', auth, liveCatalog, isAgentAvailable);
    return {
      model,
      effort,
      baseUrl: custom.baseUrl,
      hasApiKey: Boolean(custom.hasApiKey || hasAuthKey),
      modelChoices,
      effortChoices,
      canEditModel: true,
      canEditEffort: true,
      canEditBaseUrl: true,
      canEditApiKey: true,
      canLogin: true,
      supportsMultiProvider: true,
      customProviders: allCustomProviders.map((p) => ({
        id: p.providerId,
        baseUrl: p.baseUrl,
        apiType: p.apiType,
        hasApiKey: p.hasApiKey,
        models: p.models,
      })),
      connectProviders: connect.connectProviders,
      connectHint: connect.connectHint,
      settings: buildPiSettings(settings),
    };
  }

  return {
    canEditModel: false,
    canEditEffort: false,
    canEditBaseUrl: false,
    canEditApiKey: false,
    canLogin: false,
  };
}

const CLAUDE_ENV_TEXT_KEYS = [
  'ANTHROPIC_DEFAULT_HAIKU_MODEL',
  'ANTHROPIC_DEFAULT_SONNET_MODEL',
  'ANTHROPIC_DEFAULT_OPUS_MODEL',
] as const;

function applyClaudeSettingsUpdate(
  settings: Record<string, any>,
  extra: Record<string, string | boolean | null> | undefined
): 'ANTHROPIC_API_KEY' | 'ANTHROPIC_AUTH_TOKEN' {
  const env = (settings.env && typeof settings.env === 'object' ? settings.env : {}) as Record<
    string,
    any
  >;
  settings.env = env;

  let targetAuthVar: 'ANTHROPIC_API_KEY' | 'ANTHROPIC_AUTH_TOKEN' =
    typeof env.ANTHROPIC_AUTH_TOKEN === 'string' &&
    env.ANTHROPIC_AUTH_TOKEN &&
    !(typeof env.ANTHROPIC_API_KEY === 'string' && env.ANTHROPIC_API_KEY)
      ? 'ANTHROPIC_AUTH_TOKEN'
      : 'ANTHROPIC_API_KEY';

  if (!extra) return targetAuthVar;

  if (Object.prototype.hasOwnProperty.call(extra, 'env.authVar')) {
    const requested = extra['env.authVar'];
    if (requested === 'ANTHROPIC_AUTH_TOKEN' || requested === 'ANTHROPIC_API_KEY') {
      const otherVar =
        requested === 'ANTHROPIC_AUTH_TOKEN' ? 'ANTHROPIC_API_KEY' : 'ANTHROPIC_AUTH_TOKEN';
      if (!env[requested] && typeof env[otherVar] === 'string' && env[otherVar]) {
        env[requested] = env[otherVar];
        delete env[otherVar];
      }
      targetAuthVar = requested;
    }
  }

  if (Object.prototype.hasOwnProperty.call(extra, 'permissions.defaultMode')) {
    const raw = extra['permissions.defaultMode'];
    const val = typeof raw === 'string' ? raw.trim() : '';
    if (val) {
      if (!settings.permissions || typeof settings.permissions !== 'object') {
        settings.permissions = {};
      }
      settings.permissions.defaultMode = val;
    } else if (settings.permissions && typeof settings.permissions === 'object') {
      delete settings.permissions.defaultMode;
    }
  }

  for (const boolKey of ['alwaysThinkingEnabled', 'autoCompactEnabled'] as const) {
    if (Object.prototype.hasOwnProperty.call(extra, boolKey)) {
      const parsed = parseBooleanSetting(extra[boolKey]);
      if (parsed !== undefined) {
        settings[boolKey] = parsed;
      } else if (extra[boolKey] === null || extra[boolKey] === '') {
        delete settings[boolKey];
      }
    }
  }

  if (Object.prototype.hasOwnProperty.call(extra, 'language')) {
    const raw = extra.language;
    const val = typeof raw === 'string' ? raw.trim() : '';
    if (val) settings.language = val;
    else delete settings.language;
  }

  for (const envKey of CLAUDE_ENV_TEXT_KEYS) {
    const extraKey = `env.${envKey}`;
    if (Object.prototype.hasOwnProperty.call(extra, extraKey)) {
      const raw = extra[extraKey];
      const val = typeof raw === 'string' ? raw.trim() : '';
      if (val) env[envKey] = val;
      else delete env[envKey];
    }
  }

  if (Object.prototype.hasOwnProperty.call(extra, 'env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC')) {
    const parsed = parseBooleanSetting(extra['env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC']);
    if (parsed === true) env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1';
    else if (parsed === false || extra['env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'] === null) {
      delete env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC;
    }
  }

  return targetAuthVar;
}

const CODEX_TOP_SETTING_KEYS = new Set([
  'preferred_auth_method',
  'approval_policy',
  'sandbox_mode',
  'approvals_reviewer',
  'web_search',
  'personality',
  'review_model',
]);

function applyCodexSettingsUpdate(
  text: string,
  extra: Record<string, string | boolean | null> | undefined
): string {
  if (!extra) return text;
  let next = text;
  for (const [key, raw] of Object.entries(extra)) {
    if (CODEX_TOP_SETTING_KEYS.has(key)) {
      const val = typeof raw === 'string' ? raw.trim() : '';
      next = val ? upsertTomlTopKey(next, key, val) : deleteTomlTopKey(next, key);
    } else if (key === 'model_auto_compact_token_limit' || key === 'model_context_window') {
      const val = typeof raw === 'string' ? raw.trim() : '';
      if (val && /^\d+$/.test(val)) {
        next = upsertTomlTopRaw(next, key, val);
      } else {
        next = deleteTomlTopKey(next, key);
      }
    } else if (key === 'wire_api') {
      const val = typeof raw === 'string' ? raw.trim() : '';
      const providerId = parseTomlTopValue(next, 'model_provider');
      if (providerId) {
        next = val
          ? upsertTomlSectionKey(next, `model_providers.${providerId}`, 'wire_api', val)
          : deleteTomlSectionKey(next, `model_providers.${providerId}`, 'wire_api');
      }
    }
  }
  return next;
}

export function updateAccountConfig(
  update: AccountConfigUpdate,
  homeDir: string = os.homedir()
): {
  ok: boolean;
  editable: AgentEditableConfig;
  message?: string;
} {
  const home = homeDir;
  const id = normalizeAccountAgentId(update.agentId);
  invalidateConnectCatalogCache(id);

  if (id === 'claude-code') {
    const file = path.join(home, '.claude', 'settings.json');
    const settings = readJsonFile<any>(file) || {};
    if (!settings.env || typeof settings.env !== 'object') settings.env = {};

    if (typeof update.model === 'string') {
      const trimmed = update.model.trim();
      if (trimmed) settings.model = trimmed;
    }
    if (typeof update.effort === 'string') {
      const trimmed = update.effort.trim();
      if (trimmed) settings.effortLevel = trimmed;
    }
    if (typeof update.baseUrl === 'string') {
      const trimmed = update.baseUrl.trim();
      if (trimmed) settings.env.ANTHROPIC_BASE_URL = trimmed.replace(/\/$/, '');
      else delete settings.env.ANTHROPIC_BASE_URL;
    }
    const targetAuthVar = applyClaudeSettingsUpdate(settings, update.settings);
    if (update.clearApiKey) {
      delete settings.env.ANTHROPIC_API_KEY;
      delete settings.env.ANTHROPIC_AUTH_TOKEN;
    } else if (typeof update.apiKey === 'string' && update.apiKey.trim()) {
      const otherVar =
        targetAuthVar === 'ANTHROPIC_AUTH_TOKEN' ? 'ANTHROPIC_API_KEY' : 'ANTHROPIC_AUTH_TOKEN';
      settings.env[targetAuthVar] = update.apiKey.trim();
      delete settings.env[otherVar];
    }

    writeJsonFile(file, settings);
    return { ok: true, editable: getEditableConfig(id, undefined, home), message: '已写入 ~/.claude/settings.json' };
  }

  if (id === 'codex') {
    const file = path.join(home, '.codex', 'config.toml');
    let text = readText(file);
    if (typeof update.model === 'string' && update.model.trim()) {
      text = upsertTomlTopKey(text, 'model', update.model.trim());
      const providerId = parseTomlTopValue(text, 'model_provider');
      if (providerId) {
        text = upsertTomlSectionKey(
          text,
          `model_providers.${providerId}`,
          'model',
          update.model.trim()
        );
      }
    }
    if (typeof update.effort === 'string' && update.effort.trim()) {
      text = upsertTomlTopKey(text, 'model_reasoning_effort', update.effort.trim());
    }
    if (typeof update.baseUrl === 'string') {
      const trimmed = update.baseUrl.trim().replace(/\/$/, '');
      let providerId = parseTomlTopValue(text, 'model_provider');
      if (trimmed) {
        if (!providerId || providerId === 'openai') {
          providerId = 'custom';
          text = upsertTomlTopKey(text, 'model_provider', providerId);
        }
        const section = `model_providers.${providerId}`;
        if (!parseTomlSectionValue(text, section, 'name')) {
          text = upsertTomlSectionKey(text, section, 'name', providerId);
        }
        text = upsertTomlSectionKey(text, section, 'base_url', trimmed);
        if (!parseTomlSectionValue(text, section, 'wire_api')) {
          text = upsertTomlSectionKey(text, section, 'wire_api', 'responses');
        }
        if (!parseTomlSectionValue(text, section, 'requires_openai_auth')) {
          text = upsertTomlSectionRaw(text, section, 'requires_openai_auth', 'true');
        }
      } else if (providerId && providerId !== 'openai') {
        text = deleteTomlTopKey(text, 'model_provider');
      }
    }
    text = applyCodexSettingsUpdate(text, update.settings);
    writeText(file, text);

    if (update.clearApiKey || (typeof update.apiKey === 'string' && update.apiKey.trim())) {
      const authFile = path.join(home, '.codex', 'auth.json');
      const auth = readJsonFile<any>(authFile) || {};
      if (update.clearApiKey) {
        delete auth.OPENAI_API_KEY;
      } else if (typeof update.apiKey === 'string' && update.apiKey.trim()) {
        auth.OPENAI_API_KEY = update.apiKey.trim();
      }
      writeJsonFile(authFile, auth);
    }

    return { ok: true, editable: getEditableConfig(id, undefined, home), message: '已写入 ~/.codex/config.toml' };
  }

  if (id === 'opencode') {
    const file = resolveOpenCodeConfigPath(home);
    const config = readJsoncFile<any>(file) || {};
    if (!config.$schema) {
      config.$schema = 'https://opencode.ai/config.json';
    }
    if (typeof update.model === 'string') {
      const trimmed = update.model.trim();
      if (trimmed) config.model = trimmed;
      else delete config.model;
    }

    const extra = update.settings || {};
    if (Object.prototype.hasOwnProperty.call(extra, 'default_agent')) {
      const val = typeof extra.default_agent === 'string' ? extra.default_agent.trim() : '';
      if (val) config.default_agent = val;
      else delete config.default_agent;
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'small_model')) {
      const val = typeof extra.small_model === 'string' ? extra.small_model.trim() : '';
      if (val) config.small_model = val;
      else delete config.small_model;
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'share')) {
      const val = typeof extra.share === 'string' ? extra.share.trim() : '';
      if (val) config.share = val;
      else delete config.share;
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'compaction.auto')) {
      const parsed = parseBooleanSetting(extra['compaction.auto']);
      if (parsed === false) {
        if (!config.compaction || typeof config.compaction !== 'object') config.compaction = {};
        config.compaction.auto = false;
      } else if (parsed === true && config.compaction && typeof config.compaction === 'object') {
        delete config.compaction.auto;
        if (Object.keys(config.compaction).length === 0) delete config.compaction;
      }
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'autoupdate')) {
      const parsed = parseBooleanSetting(extra.autoupdate);
      if (parsed === false) config.autoupdate = false;
      else if (parsed === true) delete config.autoupdate;
    }

    const existing = resolveOpenCodeCustomProvider(config);
    const requestedPid =
      typeof extra.provider_id === 'string' && extra.provider_id.trim()
        ? extra.provider_id.trim()
        : existing.providerId || 'custom';

    const hasBaseUrlUpdate = typeof update.baseUrl === 'string';
    const trimmedBaseUrl = hasBaseUrlUpdate ? update.baseUrl!.trim().replace(/\/$/, '') : undefined;
    const hasApiKeyUpdate =
      update.clearApiKey || (typeof update.apiKey === 'string' && update.apiKey.trim());
    const hasCustomModelsUpdate = Object.prototype.hasOwnProperty.call(extra, 'custom_models');

    if (hasBaseUrlUpdate || hasApiKeyUpdate || hasCustomModelsUpdate) {
      if (!config.provider || typeof config.provider !== 'object') config.provider = {};
      if (!config.provider[requestedPid] || typeof config.provider[requestedPid] !== 'object') {
        config.provider[requestedPid] = {};
      }
      if (hasBaseUrlUpdate || hasApiKeyUpdate) {
        if (
          !config.provider[requestedPid].options ||
          typeof config.provider[requestedPid].options !== 'object'
        ) {
          config.provider[requestedPid].options = {};
        }
        const opts = config.provider[requestedPid].options as Record<string, any>;

        if (hasBaseUrlUpdate) {
          if (trimmedBaseUrl) {
            opts.baseURL = trimmedBaseUrl;
            delete opts.baseUrl;
          } else {
            delete opts.baseURL;
            delete opts.baseUrl;
          }
        }
        if (update.clearApiKey) {
          delete opts.apiKey;
        } else if (typeof update.apiKey === 'string' && update.apiKey.trim()) {
          opts.apiKey = update.apiKey.trim();
        }
        if (Object.keys(opts).length === 0) {
          delete config.provider[requestedPid].options;
        }
      }

      if (hasCustomModelsUpdate) {
        const rawList = typeof extra.custom_models === 'string' ? extra.custom_models : '';
        const modelIds = rawList
          .split(',')
          .map((s) => s.trim())
          .filter(Boolean);
        if (modelIds.length > 0) {
          const prevModels =
            config.provider[requestedPid].models &&
            typeof config.provider[requestedPid].models === 'object'
              ? (config.provider[requestedPid].models as Record<string, any>)
              : {};
          const nextModels: Record<string, any> = {};
          for (const mid of modelIds) {
            nextModels[mid] = prevModels[mid] || { name: mid };
          }
          config.provider[requestedPid].models = nextModels;
        } else {
          delete config.provider[requestedPid].models;
        }
      }

      if (Object.keys(config.provider[requestedPid]).length === 0) {
        delete config.provider[requestedPid];
      }
      if (Object.keys(config.provider).length === 0) {
        delete config.provider;
      }
    }

    writeJsonFile(file, config);

    const authProvider = typeof extra['auth.provider'] === 'string' ? extra['auth.provider'].trim() : '';
    const authApiKey = typeof extra['auth.apiKey'] === 'string' ? extra['auth.apiKey'].trim() : '';
    if (authProvider && authApiKey) {
      const authFile = path.join(home, '.local', 'share', 'opencode', 'auth.json');
      const authJson = readJsonFile<Record<string, any>>(authFile) || {};
      authJson[authProvider] = { type: 'api', key: authApiKey };
      writeJsonFile(authFile, authJson);
      try { fs.chmodSync(authFile, 0o600); } catch {}
      return {
        ok: true,
        editable: getEditableConfig(id, undefined, home),
        message: `已保存 ${authProvider} API Key 到 ~/.local/share/opencode/auth.json`,
      };
    }

    return {
      ok: true,
      editable: getEditableConfig(id, undefined, home),
      message: '已写入 ~/.config/opencode/opencode.json',
    };
  }

  if (id === 'antigravity') {
    const file = path.join(home, '.gemini', 'antigravity-cli', 'settings.json');
    const settings = readJsonFile<any>(file) || {};
    if (!settings.env || typeof settings.env !== 'object') settings.env = {};

    if (typeof update.model === 'string') {
      const trimmed = update.model.trim();
      if (trimmed) settings.model = trimmed;
      else delete settings.model;
    }
    if (typeof update.baseUrl === 'string') {
      const trimmed = update.baseUrl.trim().replace(/\/$/, '');
      if (trimmed) settings.env.GOOGLE_GEMINI_BASE_URL = trimmed;
      else delete settings.env.GOOGLE_GEMINI_BASE_URL;
    }
    if (update.clearApiKey) {
      delete settings.env.GEMINI_API_KEY;
      delete settings.env.GOOGLE_API_KEY;
    } else if (typeof update.apiKey === 'string' && update.apiKey.trim()) {
      settings.env.GEMINI_API_KEY = update.apiKey.trim();
    }

    const extra = update.settings || {};
    if (Object.prototype.hasOwnProperty.call(extra, 'selectedAuthType')) {
      const val = typeof extra.selectedAuthType === 'string' ? extra.selectedAuthType.trim() : '';
      if (val) settings.selectedAuthType = val;
      else delete settings.selectedAuthType;
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'theme')) {
      const val = typeof extra.theme === 'string' ? extra.theme.trim() : '';
      if (val) settings.theme = val;
      else delete settings.theme;
    }
    for (const gKey of ['general.vimMode', 'general.previewFeatures'] as const) {
      if (Object.prototype.hasOwnProperty.call(extra, gKey)) {
        const parsed = parseBooleanSetting(extra[gKey]);
        const field = gKey.replace('general.', '');
        if (parsed === true) {
          if (!settings.general || typeof settings.general !== 'object') settings.general = {};
          settings.general[field] = true;
        } else if (parsed === false && settings.general && typeof settings.general === 'object') {
          delete settings.general[field];
        }
      }
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'general.checkpointing.enabled')) {
      const parsed = parseBooleanSetting(extra['general.checkpointing.enabled']);
      if (parsed === true) {
        if (!settings.general || typeof settings.general !== 'object') settings.general = {};
        if (!settings.general.checkpointing || typeof settings.general.checkpointing !== 'object') {
          settings.general.checkpointing = {};
        }
        settings.general.checkpointing.enabled = true;
      } else if (
        parsed === false &&
        settings.general?.checkpointing &&
        typeof settings.general.checkpointing === 'object'
      ) {
        delete settings.general.checkpointing.enabled;
      }
    }

    if (Object.keys(settings.env).length === 0) delete settings.env;
    writeJsonFile(file, settings);
    return {
      ok: true,
      editable: getEditableConfig(id, undefined, home),
      message: '已写入 ~/.gemini/antigravity-cli/settings.json',
    };
  }

  if (id === 'cursor') {
    const file = path.join(home, '.cursor', 'cli-config.json');
    const config = readJsonFile<any>(file) || {};
    if (typeof config.version !== 'number') config.version = 1;

    if (typeof update.model === 'string') {
      const trimmed = update.model.trim();
      if (trimmed) {
        if (config.model && typeof config.model === 'object') {
          config.model = {
            ...config.model,
            modelId: trimmed,
            displayModelId: trimmed,
            displayName: trimmed,
          };
        } else {
          config.model = trimmed;
        }
      } else {
        delete config.model;
      }
    }

    const extra = update.settings || {};
    if (Object.prototype.hasOwnProperty.call(extra, 'approvalMode')) {
      const val = typeof extra.approvalMode === 'string' ? extra.approvalMode.trim() : '';
      if (val) config.approvalMode = val;
      else delete config.approvalMode;
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'sandbox.mode')) {
      const val = typeof extra['sandbox.mode'] === 'string' ? extra['sandbox.mode'].trim() : '';
      if (val) {
        if (!config.sandbox || typeof config.sandbox !== 'object') config.sandbox = {};
        config.sandbox.mode = val;
      } else if (config.sandbox && typeof config.sandbox === 'object') {
        delete config.sandbox.mode;
      }
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'sandbox.networkAccess')) {
      const val =
        typeof extra['sandbox.networkAccess'] === 'string'
          ? extra['sandbox.networkAccess'].trim()
          : '';
      if (val) {
        if (!config.sandbox || typeof config.sandbox !== 'object') config.sandbox = {};
        config.sandbox.networkAccess = val;
      } else if (config.sandbox && typeof config.sandbox === 'object') {
        delete config.sandbox.networkAccess;
      }
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'autoAcceptWebSearch')) {
      const parsed = parseBooleanSetting(extra.autoAcceptWebSearch);
      if (parsed !== undefined) config.autoAcceptWebSearch = parsed;
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'editor.vimMode')) {
      const parsed = parseBooleanSetting(extra['editor.vimMode']);
      if (parsed !== undefined) {
        if (!config.editor || typeof config.editor !== 'object') config.editor = {};
        config.editor.vimMode = parsed;
      }
    }
    for (const boolKey of ['notifications', 'hints'] as const) {
      if (Object.prototype.hasOwnProperty.call(extra, boolKey)) {
        const parsed = parseBooleanSetting(extra[boolKey]);
        if (parsed !== undefined) config[boolKey] = parsed;
      }
    }

    writeJsonFile(file, config);
    return {
      ok: true,
      editable: getEditableConfig(id, undefined, home),
      message: '已写入 ~/.cursor/cli-config.json',
    };
  }

  if (id === 'pi') {
    const settingsFile = path.join(home, '.pi', 'agent', 'settings.json');
    const modelsFile = path.join(home, '.pi', 'agent', 'models.json');
    const settings = readJsonFile<any>(settingsFile) || {};
    const modelsConfig = readJsonFile<any>(modelsFile) || {};

    if (typeof update.model === 'string') {
      const trimmed = update.model.trim();
      if (trimmed) settings.defaultModel = trimmed;
      else delete settings.defaultModel;
    }
    if (typeof update.effort === 'string') {
      const trimmed = update.effort.trim();
      if (trimmed) settings.defaultThinkingLevel = trimmed;
      else delete settings.defaultThinkingLevel;
    }

    const extra = update.settings || {};
    for (const strKey of ['defaultProvider', 'theme', 'steeringMode', 'followUpMode'] as const) {
      if (Object.prototype.hasOwnProperty.call(extra, strKey)) {
        const val = typeof extra[strKey] === 'string' ? extra[strKey].trim() : '';
        if (val) settings[strKey] = val;
        else delete settings[strKey];
      }
    }
    if (Object.prototype.hasOwnProperty.call(extra, 'compaction.enabled')) {
      const parsed = parseBooleanSetting(extra['compaction.enabled']);
      if (parsed === false) {
        if (!settings.compaction || typeof settings.compaction !== 'object') settings.compaction = {};
        settings.compaction.enabled = false;
      } else if (parsed === true && settings.compaction && typeof settings.compaction === 'object') {
        delete settings.compaction.enabled;
        if (Object.keys(settings.compaction).length === 0) delete settings.compaction;
      }
    }
    for (const boolKey of ['hideThinkingBlock', 'quietStartup'] as const) {
      if (Object.prototype.hasOwnProperty.call(extra, boolKey)) {
        const parsed = parseBooleanSetting(extra[boolKey]);
        if (parsed === true) settings[boolKey] = true;
        else if (parsed === false) delete settings[boolKey];
      }
    }

    writeJsonFile(settingsFile, settings);

    const existing = resolvePiCustomProvider(modelsConfig);
    const requestedPid =
      typeof extra.provider_id === 'string' && extra.provider_id.trim()
        ? extra.provider_id.trim()
        : existing.providerId || 'custom';
    const hasBaseUrlUpdate = typeof update.baseUrl === 'string';
    const trimmedBaseUrl = hasBaseUrlUpdate ? update.baseUrl!.trim().replace(/\/$/, '') : undefined;
    const hasApiKeyUpdate =
      update.clearApiKey || (typeof update.apiKey === 'string' && update.apiKey.trim());
    const hasApiTypeUpdate = Object.prototype.hasOwnProperty.call(extra, 'api_type');
    const hasCustomModelsUpdate = Object.prototype.hasOwnProperty.call(extra, 'custom_models');

    if (hasBaseUrlUpdate || hasApiKeyUpdate || hasApiTypeUpdate || hasCustomModelsUpdate) {
      if (!modelsConfig.providers || typeof modelsConfig.providers !== 'object') {
        modelsConfig.providers = {};
      }
      if (
        !modelsConfig.providers[requestedPid] ||
        typeof modelsConfig.providers[requestedPid] !== 'object'
      ) {
        modelsConfig.providers[requestedPid] = {};
      }
      const entry = modelsConfig.providers[requestedPid] as Record<string, any>;

      if (hasBaseUrlUpdate) {
        if (trimmedBaseUrl) {
          entry.baseUrl = trimmedBaseUrl;
          delete entry.baseURL;
        } else {
          delete entry.baseUrl;
          delete entry.baseURL;
        }
      }
      if (update.clearApiKey) {
        delete entry.apiKey;
      } else if (typeof update.apiKey === 'string' && update.apiKey.trim()) {
        entry.apiKey = update.apiKey.trim();
      }
      if (hasApiTypeUpdate) {
        const val = typeof extra.api_type === 'string' ? extra.api_type.trim() : '';
        entry.api = val || 'openai-completions';
        delete entry.apiType;
      } else if (!entry.api && (entry.baseUrl || entry.models)) {
        entry.api = (typeof entry.apiType === 'string' && entry.apiType.trim()) || 'openai-completions';
        delete entry.apiType;
      }
      if (hasCustomModelsUpdate) {
        const rawList = typeof extra.custom_models === 'string' ? extra.custom_models : '';
        const modelIds = rawList
          .split(',')
          .map((s) => s.trim())
          .filter(Boolean);
        if (modelIds.length > 0) {
          const prevArr = Array.isArray(entry.models) ? entry.models : [];
          const byId = new Map<string, any>();
          for (const m of prevArr) {
            if (m && typeof m === 'object' && typeof m.id === 'string') byId.set(m.id, m);
          }
          entry.models = modelIds.map((mid) => byId.get(mid) || { id: mid, name: mid });
        } else {
          delete entry.models;
        }
      }

      if (Object.keys(entry).length === 0) {
        delete modelsConfig.providers[requestedPid];
      }
      if (Object.keys(modelsConfig.providers).length === 0) {
        delete modelsConfig.providers;
      }
      writeJsonFile(modelsFile, modelsConfig);
    }

    const authProvider = typeof extra['auth.provider'] === 'string' ? extra['auth.provider'].trim() : '';
    const authApiKey = typeof extra['auth.apiKey'] === 'string' ? extra['auth.apiKey'].trim() : '';
    if (authProvider && authApiKey) {
      const authFile = path.join(home, '.pi', 'agent', 'auth.json');
      const authJson = readJsonFile<Record<string, any>>(authFile) || {};
      authJson[authProvider] = { type: 'api_key', key: authApiKey };
      writeJsonFile(authFile, authJson);
      try { fs.chmodSync(authFile, 0o600); } catch {}
      return {
        ok: true,
        editable: getEditableConfig(id, undefined, home),
        message: `已保存 ${authProvider} API Key 到 ~/.pi/agent/auth.json`,
      };
    }

    return {
      ok: true,
      editable: getEditableConfig(id, undefined, home),
      message: '已写入 ~/.pi/agent/settings.json',
    };
  }

  return {
    ok: false,
    editable: getEditableConfig(id, undefined, home),
    message: `暂不支持编辑 ${id}`,
  };
}

export type AccountAuthAction =
  | 'login'
  | 'logout'
  | 'switch_account'
  | 'install'
  | 'cancel_install';

export interface AgentInstallStatus {
  agentId: string;
  status: 'idle' | 'installing' | 'done' | 'error';
  progress: number; // 0..1
  stage: string;
  message?: string;
}

interface InternalInstallState extends AgentInstallStatus {
  startedAt: number;
  floorProgress: number;
  child?: ChildProcess;
  cancelled?: boolean;
  timeoutTimer?: NodeJS.Timeout;
}

const installStates = new Map<string, InternalInstallState>();

function killInstallProcessTree(child: ChildProcess | undefined, immediateSigkill: boolean = false): void {
  if (!child) return;
  try {
    child.stdout?.removeAllListeners();
    child.stderr?.removeAllListeners();
    child.stdout?.destroy();
    child.stderr?.destroy();
  } catch {}
  const pid = child.pid;
  if (pid && pid > 0) {
    const signal = immediateSigkill ? 'SIGKILL' : 'SIGTERM';
    try {
      process.kill(-pid, signal);
    } catch {
      try {
        child.kill(signal);
      } catch {}
    }
    if (!immediateSigkill) {
      const forceTimer = setTimeout(() => {
        try {
          process.kill(-pid, 'SIGKILL');
        } catch {
          try {
            child.kill('SIGKILL');
          } catch {}
        }
      }, 250);
      forceTimer.unref?.();
    }
  }
  try {
    child.unref();
  } catch {}
}

export function getInstallStatus(agentId: string): AgentInstallStatus {
  const id = normalizeAccountAgentId(agentId);
  const st = installStates.get(id);
  if (!st) {
    return { agentId: id, status: 'idle', progress: 0, stage: '' };
  }
  if (st.status === 'installing') {
    const elapsedSec = Math.max(0, (Date.now() - st.startedAt) / 1000);
    // Smooth asymptotic curve from floorProgress toward 0.92 over ~25s
    const timeProgress = 0.1 + 0.82 * (1 - Math.exp(-elapsedSec / 10));
    const progress = Math.min(0.94, Math.max(st.floorProgress, timeProgress));
    return {
      agentId: st.agentId,
      status: st.status,
      progress,
      stage: st.stage,
      message: st.message,
    };
  }
  return {
    agentId: st.agentId,
    status: st.status,
    progress: st.progress,
    stage: st.stage,
    message: st.message,
  };
}

export interface AccountActionOptions {
  /** Provider id for OpenCode `auth login -p` / Pi `/login <provider>`. */
  provider?: string;
  /** Auth method label for OpenCode `--method` (e.g. key / oauth). */
  method?: string;
}

export async function performAccountAction(
  agentId: string,
  action: AccountAuthAction,
  binaryPath?: string,
  options: AccountActionOptions = {}
): Promise<{ ok: boolean; message: string }> {
  const id = normalizeAccountAgentId(agentId);
  invalidateConnectCatalogCache(id);
  const providerOpt = (options.provider || '').trim();
  const methodOpt = (options.method || '').trim();

  const meta: Record<
    string,
    {
      defaultBin: string;
      label: string;
      loginArgs: string[];
      logoutArgs: string[];
      interactiveLogout?: boolean;
      installCmd: string;
    }
  > = {
    'claude-code': {
      defaultBin: 'claude',
      label: 'Claude Code',
      loginArgs: ['auth', 'login'],
      logoutArgs: ['auth', 'logout'],
      installCmd: 'curl -fsSL https://claude.ai/install.sh | bash',
    },
    codex: {
      defaultBin: 'codex',
      label: 'Codex',
      loginArgs: ['login'],
      logoutArgs: ['logout'],
      installCmd: 'npm install -g @openai/codex',
    },
    opencode: {
      defaultBin: 'opencode',
      label: 'OpenCode',
      loginArgs: ['auth', 'login'],
      logoutArgs: ['auth', 'logout'],
      interactiveLogout: true,
      installCmd: 'curl -fsSL https://opencode.ai/install | bash',
    },
    antigravity: {
      defaultBin: 'agy',
      label: 'Antigravity',
      loginArgs: [],
      logoutArgs: [],
      installCmd: 'curl -fsSL https://antigravity.google/cli/install.sh | bash',
    },
    cursor: {
      defaultBin: 'cursor-agent',
      label: 'Cursor Agent',
      loginArgs: ['login'],
      logoutArgs: ['logout'],
      installCmd: 'curl https://cursor.com/install -fsS | bash',
    },
    pi: {
      defaultBin: 'pi',
      label: 'Pi',
      loginArgs: [],
      logoutArgs: [],
      installCmd: 'curl -fsSL https://pi.dev/install.sh | sh',
    },
  };

  const cfg = meta[id];
  if (!cfg) {
    return { ok: false, message: `暂不支持 ${id} 的账户或安装操作` };
  }

  const label = cfg.label;

  if (action === 'cancel_install') {
    const existing = installStates.get(id);
    if (existing) {
      existing.cancelled = true;
      if (existing.timeoutTimer) {
        clearTimeout(existing.timeoutTimer);
        existing.timeoutTimer = undefined;
      }
      killInstallProcessTree(existing.child);
      existing.child = undefined;
      existing.status = 'idle';
      existing.progress = 0;
      existing.stage = '';
      existing.message = `已取消 ${label} 安装`;
    }
    return { ok: true, message: `已取消 ${label} 安装` };
  }

  if (action === 'install') {
    const existing = installStates.get(id);
    if (existing && existing.status === 'installing') {
      return { ok: true, message: `${label} 正在下载安装中…` };
    }

    const state: InternalInstallState = {
      agentId: id,
      status: 'installing',
      progress: 0.1,
      floorProgress: 0.1,
      stage: '准备下载…',
      startedAt: Date.now(),
    };
    installStates.set(id, state);

    const child = spawn('/bin/zsh', ['-l', '-c', cfg.installCmd], {
      detached: true,
      stdio: ['ignore', 'pipe', 'pipe'],
      env: { ...process.env, TERM: 'dumb', CI: '1' },
    });
    state.child = child;

    // Hard 5-minute timeout cap so hung installers never linger
    state.timeoutTimer = setTimeout(() => {
      if (state.status === 'installing') {
        state.status = 'error';
        state.progress = 0;
        state.stage = '安装超时';
        state.message = `${label} 安装超时，已自动终止`;
        killInstallProcessTree(state.child);
        state.child = undefined;
      }
    }, 300_000);
    state.timeoutTimer.unref?.();

    let lastLine = '';
    const onOutput = (chunk: Buffer) => {
      if (state.cancelled || state.status !== 'installing') return;
      const text = chunk.toString('utf8');
      const lines = text
        .split(/\r?\n/)
        .map((l) => l.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '').trim())
        .filter(Boolean);
      if (lines.length) lastLine = lines[lines.length - 1];

      const lower = text.toLowerCase();
      if (/added \d+ package|successfully installed|installed|complete|done/i.test(lower)) {
        state.floorProgress = Math.max(state.floorProgress, 0.88);
        state.stage = '完成配置…';
      } else if (/extract|unpack|tar|unzip|link|symlink|install/i.test(lower)) {
        state.floorProgress = Math.max(state.floorProgress, 0.62);
        state.stage = '正在安装…';
      } else if (/download|fetch|curl|http|resolving|receiving/i.test(lower)) {
        state.floorProgress = Math.max(state.floorProgress, 0.35);
        state.stage = '正在下载…';
      }
    };

    child.stdout?.on('data', onOutput);
    child.stderr?.on('data', onOutput);

    const cleanupChild = () => {
      if (state.timeoutTimer) {
        clearTimeout(state.timeoutTimer);
        state.timeoutTimer = undefined;
      }
      killInstallProcessTree(state.child);
      state.child = undefined;
    };

    child.on('error', (err: any) => {
      cleanupChild();
      if (state.cancelled) return;
      state.status = 'error';
      state.progress = 0;
      state.stage = '安装失败';
      state.message = err?.message || `启动 ${label} 安装失败`;
    });

    child.on('exit', (code) => {
      cleanupChild();
      if (state.cancelled || state.status === 'error') return;
      if (code === 0) {
        state.status = 'done';
        state.progress = 1;
        state.floorProgress = 1;
        state.stage = '安装完成';
        state.message = `${label} 安装完成`;
      } else {
        state.status = 'error';
        state.progress = 0;
        state.stage = '安装失败';
        state.message = lastLine ? `${label} 安装失败: ${lastLine.slice(0, 80)}` : `${label} 安装退出 (${code})`;
      }
    });

    return { ok: true, message: `开始下载安装 ${label}…` };
  }

  const bin = binaryPath && binaryPath.trim() ? binaryPath.trim() : cfg.defaultBin;

  if (action === 'logout' && id === 'antigravity') {
    try {
      const home = os.homedir();
      const agyToken = path.join(home, '.gemini', 'antigravity-cli', 'antigravity-oauth-token');
      const oauthCreds = path.join(home, '.gemini', 'oauth_creds.json');
      const googleAccounts = path.join(home, '.gemini', 'google_accounts.json');
      if (fs.existsSync(agyToken)) fs.unlinkSync(agyToken);
      if (fs.existsSync(oauthCreds)) fs.unlinkSync(oauthCreds);
      if (fs.existsSync(googleAccounts)) {
        const parsed = readJsonFile<any>(googleAccounts) || {};
        if (parsed.active) {
          const oldList = Array.isArray(parsed.old) ? parsed.old : [];
          if (!oldList.includes(parsed.active)) oldList.push(parsed.active);
          parsed.old = oldList;
        }
        delete parsed.active;
        writeJsonFile(googleAccounts, parsed);
      }
      return { ok: true, message: '已清除 Antigravity / Google 本地登录凭据' };
    } catch (err: any) {
      return { ok: false, message: err?.message || '清除本地登录凭据失败' };
    }
  }

  if (action === 'logout' && id === 'pi') {
    cancelMatchingAuthTasks(id, providerOpt || undefined);
    invalidateConnectCatalogCache(id);
    try {
      const authFile = path.join(os.homedir(), '.pi', 'agent', 'auth.json');
      if (providerOpt && providerOpt !== 'other') {
        const parsed = readJsonFile<Record<string, any>>(authFile) || {};
        if (Object.prototype.hasOwnProperty.call(parsed, providerOpt)) {
          delete parsed[providerOpt];
          writeJsonFile(authFile, parsed);
        }
        return { ok: true, message: `已断开 Pi Provider: ${providerOpt}` };
      }
      if (fs.existsSync(authFile)) {
        fs.unlinkSync(authFile);
      }
      return { ok: true, message: '已清除 Pi 本地登录凭据 (~/.pi/agent/auth.json)' };
    } catch (err: any) {
      return { ok: false, message: err?.message || '清除 Pi 凭据失败' };
    }
  }

  if (action === 'logout' && id === 'opencode') {
    cancelMatchingAuthTasks(id, providerOpt || undefined);
    invalidateConnectCatalogCache(id);
    try {
      const home = os.homedir();
      const authFile = path.join(home, '.local', 'share', 'opencode', 'auth.json');
      if (providerOpt && providerOpt !== 'other') {
        const parsed = readJsonFile<Record<string, any>>(authFile) || {};
        if (Object.prototype.hasOwnProperty.call(parsed, providerOpt)) {
          delete parsed[providerOpt];
          writeJsonFile(authFile, parsed);
        }
        const configFile = resolveOpenCodeConfigPath(home);
        const cfgJson = readJsoncFile<Record<string, any>>(configFile);
        if (cfgJson && cfgJson.provider && typeof cfgJson.provider === 'object') {
          let changed = false;
          if (Object.prototype.hasOwnProperty.call(cfgJson.provider, providerOpt)) {
            delete cfgJson.provider[providerOpt];
            changed = true;
          }
          if (typeof cfgJson.model === 'string' && cfgJson.model.startsWith(`${providerOpt}/`)) {
            delete cfgJson.model;
            changed = true;
          }
          if (changed) {
            writeJsonFile(configFile, cfgJson);
          }
        }
        return { ok: true, message: `已断开 OpenCode Provider: ${providerOpt}` };
      }
      if (fs.existsSync(authFile)) {
        fs.unlinkSync(authFile);
      }
      return { ok: true, message: '已清除 OpenCode 本地凭据 (~/.local/share/opencode/auth.json)' };
    } catch (err: any) {
      return { ok: false, message: err?.message || '断开 OpenCode 凭据失败' };
    }
  }

  if (action === 'logout' && !cfg.interactiveLogout) {
    cancelMatchingAuthTasks(id, providerOpt || undefined);
    invalidateConnectCatalogCache(id);
    try {
      await execFileAsync(bin, cfg.logoutArgs, { timeout: 10000 });
      return { ok: true, message: `已退出 ${label} 账户` };
    } catch (err: any) {
      return {
        ok: false,
        message: err?.stderr?.trim() || err?.message || `退出 ${label} 失败`,
      };
    }
  }

  // All login / switch_account flows run strictly in the background (no Terminal popup).
  const resolvedBin = resolveBinary(cfg.defaultBin, bin) || bin;
  const targetSuffix = providerOpt && providerOpt !== 'other' ? ` · ${providerOpt}` : '';

  if (action === 'switch_account' && !cfg.interactiveLogout && cfg.logoutArgs.length > 0) {
    try {
      await execFileAsync(resolvedBin, cfg.logoutArgs, { timeout: 10000 });
    } catch {
      // ignore logout error before re-login
    }
  }

  if (id === 'opencode') {
    if (!providerOpt || providerOpt === 'other') {
      return {
        ok: false,
        message: '请在 Provider 列表中选择具体 Provider，或在「Other / 自定义 API」中填写端点信息',
      };
    }
    if (methodOpt === 'api_key') {
      return {
        ok: false,
        message: `请在 Provider 列表中直接输入 ${providerOpt} 的 API Key 并保存`,
      };
    }

    // Resolve exact OAuth method label from live OpenCode `/provider/auth` (e.g. "ChatGPT Pro/Plus (browser)").
    const live = await fetchOpenCodeLiveCatalog(resolvedBin);
    const exactLabel =
      live.oauthLabelByProvider?.[providerOpt] ||
      (methodOpt && methodOpt !== 'oauth' ? methodOpt : undefined);
    if (!exactLabel) {
      return {
        ok: false,
        message: `${providerOpt} 当前不支持后台 OAuth 登录，请直接填写 API Key`,
      };
    }
    if (live.oauthPromptsByProvider?.[providerOpt]) {
      return {
        ok: false,
        message: `${providerOpt} 的 OAuth 需要额外交互参数（如实例 URL/部署类型），请在面板填写 API Key 或在终端执行 opencode auth login -p ${providerOpt}`,
      };
    }

    if (action === 'switch_account') {
      try {
        const authFile = path.join(os.homedir(), '.local', 'share', 'opencode', 'auth.json');
        const parsed = readJsonFile<Record<string, any>>(authFile) || {};
        if (Object.prototype.hasOwnProperty.call(parsed, providerOpt)) {
          delete parsed[providerOpt];
          writeJsonFile(authFile, parsed);
        }
      } catch {
        // ignore
      }
    }

    return startOpenCodeServeOAuth({
      agentId: id,
      provider: providerOpt,
      action,
      bin: resolvedBin,
      preferredMethodLabel: exactLabel,
      label: `${label}${targetSuffix}`,
      timeoutMs: 120_000,
    });
  }

  if (id === 'pi') {
    if (!providerOpt || providerOpt === 'other') {
      return {
        ok: false,
        message: '请在列表中选择具体 Provider 后再执行登录',
      };
    }
    if (methodOpt === 'api_key') {
      return {
        ok: false,
        message: `请在 Provider 列表中直接输入 ${providerOpt} 的 API Key 并保存`,
      };
    }
    return spawnBackgroundAuthCommand({
      agentId: id,
      provider: providerOpt,
      action,
      bin: resolvedBin,
      args: ['auth', 'login', providerOpt],
      label: `${label}${targetSuffix}`,
      timeoutMs: 120_000,
      usePty: true,
    });
  }

  if (cfg.loginArgs.length === 0) {
    return { ok: false, message: `${label} 暂不支持后台 CLI 登录` };
  }

  return spawnBackgroundAuthCommand({
    agentId: id,
    provider: providerOpt || undefined,
    action,
    bin: resolvedBin,
    args: cfg.loginArgs,
    label,
    timeoutMs: 120_000,
  });
}

interface ActiveAuthTask {
  key: string;
  agentId: string;
  provider?: string;
  action: AccountAuthAction;
  child?: ChildProcess;
  ptyProcess?: pty.IPty;
  timeoutTimer?: NodeJS.Timeout;
  cancelled: boolean;
}

const activeAuthTasks = new Map<string, ActiveAuthTask>();

function authTaskKey(agentId: string, provider?: string): string {
  return `${agentId}:${provider || '_default'}`;
}

function cancelAuthTaskByKey(key: string): void {
  const existing = activeAuthTasks.get(key);
  if (!existing) return;
  existing.cancelled = true;
  if (existing.timeoutTimer) {
    clearTimeout(existing.timeoutTimer);
    existing.timeoutTimer = undefined;
  }
  killInstallProcessTree(existing.child, true);
  existing.child = undefined;
  try {
    existing.ptyProcess?.kill();
  } catch {}
  existing.ptyProcess = undefined;
  activeAuthTasks.delete(key);
}

function cancelMatchingAuthTasks(agentId: string, provider?: string): void {
  if (provider) {
    cancelAuthTaskByKey(authTaskKey(agentId, provider));
    return;
  }
  for (const [key, task] of Array.from(activeAuthTasks.entries())) {
    if (task.agentId === agentId) {
      cancelAuthTaskByKey(key);
    }
  }
}

export function cleanupAccountBackgroundTasks(): void {
  for (const key of Array.from(activeAuthTasks.keys())) {
    cancelAuthTaskByKey(key);
  }
  for (const state of installStates.values()) {
    state.cancelled = true;
    if (state.timeoutTimer) {
      clearTimeout(state.timeoutTimer);
      state.timeoutTimer = undefined;
    }
    killInstallProcessTree(state.child);
    state.child = undefined;
  }
  installStates.clear();
}

async function startOpenCodeServeOAuth(opts: {
  agentId: string;
  provider: string;
  action: AccountAuthAction;
  bin: string;
  preferredMethodLabel?: string;
  label: string;
  timeoutMs: number;
}): Promise<{ ok: boolean; message: string }> {
  const key = authTaskKey(opts.agentId, opts.provider);
  cancelAuthTaskByKey(key);

  const task: ActiveAuthTask = {
    key,
    agentId: opts.agentId,
    provider: opts.provider,
    action: opts.action,
    cancelled: false,
  };
  activeAuthTasks.set(key, task);

  const releaseTask = (killChild: boolean) => {
    if (task.timeoutTimer) {
      clearTimeout(task.timeoutTimer);
      task.timeoutTimer = undefined;
    }
    if (killChild && task.child) {
      killInstallProcessTree(task.child, true);
      task.child = undefined;
    }
    if (activeAuthTasks.get(key) === task) {
      activeAuthTasks.delete(key);
    }
    invalidateConnectCatalogCache(opts.agentId);
  };

  let child: ChildProcess;
  try {
    const env: NodeJS.ProcessEnv = { ...process.env, NO_COLOR: '1' };
    delete env.CI;
    child = spawn(opts.bin, ['serve', '--port', '0'], {
      detached: true,
      stdio: ['ignore', 'pipe', 'pipe'],
      env,
    });
  } catch (err: any) {
    releaseTask(false);
    return { ok: false, message: err?.message || `无法启动 ${opts.label} 授权服务` };
  }

  task.child = child;
  task.timeoutTimer = setTimeout(() => {
    if (task.cancelled) return;
    task.cancelled = true;
    releaseTask(true);
  }, opts.timeoutMs);
  task.timeoutTimer.unref?.();

  try {
    const baseUrl = await new Promise<string>((resolve, reject) => {
      let stdout = '';
      let stderr = '';
      const bootTimer = setTimeout(() => {
        reject(new Error(`opencode serve 启动超时: ${stderr.slice(0, 200)}`));
      }, 8000);

      child.stdout?.on('data', (chunk: Buffer) => {
        stdout += chunk.toString();
        const m = stdout.match(/http:\/\/127\.0\.0\.1:\d+/);
        if (m) {
          clearTimeout(bootTimer);
          resolve(m[0]);
        }
      });
      child.stderr?.on('data', (chunk: Buffer) => {
        stderr += chunk.toString();
      });
      child.on('error', (err) => {
        clearTimeout(bootTimer);
        reject(err);
      });
      child.on('exit', (code) => {
        clearTimeout(bootTimer);
        if (!task.cancelled) {
          reject(new Error(`opencode serve 提前退出 (${code}): ${stderr.slice(0, 200)}`));
        }
      });
    });

    if (task.cancelled) {
      releaseTask(true);
      return { ok: false, message: `${opts.label} 授权已取消` };
    }

    const authMapRes = await fetch(`${baseUrl}/provider/auth`, {
      signal: AbortSignal.timeout(5000),
    });
    const authMap = authMapRes.ok
      ? ((await authMapRes.json()) as Record<string, Array<{ type?: string; label?: string }>>)
      : {};
    const entries = Array.isArray(authMap[opts.provider]) ? authMap[opts.provider] : [];
    let methodIndex = entries.findIndex(
      (e) => e.type === 'oauth' && (!opts.preferredMethodLabel || e.label === opts.preferredMethodLabel)
    );
    if (methodIndex < 0) {
      methodIndex = entries.findIndex((e) => e.type === 'oauth');
    }
    if (methodIndex < 0) {
      releaseTask(true);
      return { ok: false, message: `${opts.provider} 未提供可用的 OAuth 登录方式` };
    }

    const authzRes = await fetch(
      `${baseUrl}/provider/${encodeURIComponent(opts.provider)}/oauth/authorize`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ method: methodIndex }),
        signal: AbortSignal.timeout(8000),
      }
    );
    if (!authzRes.ok) {
      const errText = await authzRes.text().catch(() => '');
      releaseTask(true);
      return {
        ok: false,
        message: `${opts.label} 启动 OAuth 失败 (${authzRes.status}): ${errText.slice(0, 160)}`,
      };
    }

    const authz = (await authzRes.json()) as {
      url?: string;
      method?: string;
      instructions?: string;
    };
    if (!authz.url) {
      releaseTask(true);
      return { ok: false, message: `${opts.label} 未返回 OAuth 授权链接` };
    }

    await execFileAsync('open', [authz.url], { timeout: 5000 });

    if (authz.method === 'auto') {
      // Wait in the background for the localhost OAuth callback to complete and persist auth.json.
      void fetch(`${baseUrl}/provider/${encodeURIComponent(opts.provider)}/oauth/callback`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ method: methodIndex }),
        signal: AbortSignal.timeout(opts.timeoutMs),
      })
        .catch(() => undefined)
        .finally(() => {
          releaseTask(true);
        });
    } else {
      releaseTask(true);
    }

    return {
      ok: true,
      message: authz.instructions
        ? `已在浏览器打开 ${opts.label} 授权：${authz.instructions}`
        : `已在浏览器打开 ${opts.label} 授权，完成后请点击刷新`,
    };
  } catch (err: any) {
    releaseTask(true);
    return {
      ok: false,
      message: err?.message || `${opts.label} OAuth 启动失败`,
    };
  }
}

async function spawnBackgroundAuthCommand(opts: {
  agentId: string;
  provider?: string;
  action: AccountAuthAction;
  bin: string;
  args: string[];
  label: string;
  timeoutMs: number;
  usePty?: boolean;
}): Promise<{ ok: boolean; message: string }> {
  const key = authTaskKey(opts.agentId, opts.provider);
  // Supersede any previous unfinished task for the same (agent, provider) cleanly.
  cancelAuthTaskByKey(key);

  const task: ActiveAuthTask = {
    key,
    agentId: opts.agentId,
    provider: opts.provider,
    action: opts.action,
    cancelled: false,
  };
  activeAuthTasks.set(key, task);

  const env: NodeJS.ProcessEnv = {
    ...process.env,
    TERM: opts.usePty ? 'xterm-256color' : 'dumb',
    NO_COLOR: '1',
  };
  delete env.CI;

  let outputTail = '';
  const appendOutput = (text: string) => {
    const clean = text.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '').trim();
    if (clean) {
      outputTail = (outputTail ? outputTail + '\n' + clean : clean).slice(-500);
    }
  };

  const releaseTask = () => {
    if (task.timeoutTimer) {
      clearTimeout(task.timeoutTimer);
      task.timeoutTimer = undefined;
    }
    if (activeAuthTasks.get(key) === task) {
      activeAuthTasks.delete(key);
    }
    invalidateConnectCatalogCache(opts.agentId);
  };

  if (opts.usePty) {
    let ptyProc: pty.IPty;
    try {
      const ptyEnv: Record<string, string> = {};
      for (const [k, v] of Object.entries(env)) {
        if (typeof v === 'string') ptyEnv[k] = v;
      }
      ptyProc = pty.spawn(opts.bin, opts.args, {
        name: 'xterm-256color',
        cols: 100,
        rows: 30,
        cwd: os.homedir(),
        env: ptyEnv,
      });
    } catch (err: any) {
      activeAuthTasks.delete(key);
      return { ok: false, message: err?.message || `无法启动 ${opts.label} 登录进程` };
    }

    task.ptyProcess = ptyProc;
    ptyProc.onData((data) => appendOutput(data));

    task.timeoutTimer = setTimeout(() => {
      if (task.cancelled) return;
      task.cancelled = true;
      try {
        task.ptyProcess?.kill();
      } catch {}
      task.ptyProcess = undefined;
      releaseTask();
    }, opts.timeoutMs);
    task.timeoutTimer.unref?.();

    return await new Promise<{ ok: boolean; message: string }>((resolve) => {
      let settled = false;
      const finish = (res: { ok: boolean; message: string }) => {
        if (settled) return;
        settled = true;
        resolve(res);
      };

      const earlyTimer = setTimeout(() => {
        finish({
          ok: true,
          message: `已在后台启动 ${opts.label} 授权，请在浏览器中完成后点击刷新`,
        });
      }, 1500);
      earlyTimer.unref?.();

      ptyProc.onExit(({ exitCode }) => {
        clearTimeout(earlyTimer);
        releaseTask();
        if (task.cancelled) {
          finish({ ok: false, message: `${opts.label} 授权已取消或超时` });
          return;
        }
        if (exitCode === 0) {
          finish({ ok: true, message: `${opts.label} 授权已完成` });
        } else {
          const errLine = outputTail
            .split('\n')
            .map((l) => l.trim())
            .filter(Boolean)
            .pop();
          finish({
            ok: false,
            message: errLine ? `${opts.label} 授权失败: ${errLine}` : `${opts.label} 授权退出 (${exitCode})`,
          });
        }
      });
    });
  }

  let child: ChildProcess;
  try {
    child = spawn(opts.bin, opts.args, {
      detached: true,
      stdio: ['ignore', 'pipe', 'pipe'],
      env,
    });
  } catch (err: any) {
    activeAuthTasks.delete(key);
    return { ok: false, message: err?.message || `无法启动 ${opts.label} 登录进程` };
  }

  task.child = child;
  child.stdout?.on('data', (chunk: Buffer) => appendOutput(chunk.toString('utf8')));
  child.stderr?.on('data', (chunk: Buffer) => appendOutput(chunk.toString('utf8')));

  task.timeoutTimer = setTimeout(() => {
    if (task.cancelled) return;
    task.cancelled = true;
    killInstallProcessTree(task.child);
    task.child = undefined;
    releaseTask();
  }, opts.timeoutMs);
  task.timeoutTimer.unref?.();

  // Wait briefly for immediate failures (bad flag, missing binary, quick exit) before returning.
  return await new Promise<{ ok: boolean; message: string }>((resolve) => {
    let settled = false;
    const finish = (res: { ok: boolean; message: string }) => {
      if (settled) return;
      settled = true;
      resolve(res);
    };

    const earlyTimer = setTimeout(() => {
      finish({
        ok: true,
        message: `已在后台启动 ${opts.label} 授权，请在浏览器中完成后点击刷新`,
      });
    }, 1200);
    earlyTimer.unref?.();

    child.on('error', (err: any) => {
      clearTimeout(earlyTimer);
      releaseTask();
      killInstallProcessTree(child);
      finish({ ok: false, message: err?.message || `${opts.label} 授权启动失败` });
    });

    child.on('exit', (code) => {
      clearTimeout(earlyTimer);
      releaseTask();
      if (task.cancelled) {
        finish({ ok: false, message: `${opts.label} 授权已取消或超时` });
        return;
      }
      if (code === 0) {
        finish({ ok: true, message: `${opts.label} 授权已完成` });
      } else {
        const errLine = outputTail
          .split('\n')
          .map((l) => l.trim())
          .filter(Boolean)
          .pop();
        finish({
          ok: false,
          message: errLine ? `${opts.label} 授权失败: ${errLine}` : `${opts.label} 授权退出 (${code})`,
        });
      }
    });
  });
}

export async function testProviderConnection(opts: {
  agentId?: string;
  providerId?: string;
  baseUrl?: string;
  apiKey?: string;
  apiType?: string;
  model?: string;
  homeDir?: string;
}): Promise<{ ok: boolean; message: string; latencyMs?: number; modelCount?: number }> {
  const home = opts.homeDir || os.homedir();
  const id = normalizeAccountAgentId(opts.agentId || '');
  const pid = (opts.providerId || '').trim();

  let baseUrl = (opts.baseUrl || '').trim().replace(/\/+$/, '');
  let apiKey = (opts.apiKey || '').trim();
  let apiType = (opts.apiType || '').trim();

  // Fall back to saved provider config when editing without re-typing API key
  if ((!apiKey || !baseUrl || !apiType) && pid) {
    if (id === 'opencode') {
      const cfg = readJsoncFile<any>(resolveOpenCodeConfigPath(home));
      const prov = cfg?.provider?.[pid];
      if (prov && typeof prov === 'object') {
        if (!baseUrl && typeof prov.options?.baseURL === 'string') {
          baseUrl = prov.options.baseURL.trim().replace(/\/+$/, '');
        }
        if (!apiKey && typeof prov.options?.apiKey === 'string') {
          apiKey = prov.options.apiKey.trim();
        }
      }
    } else if (id === 'pi') {
      const modelsJson = readJsonFile<any>(path.join(home, '.pi', 'agent', 'models.json'));
      const prov = modelsJson?.providers?.[pid];
      if (prov && typeof prov === 'object') {
        if (!baseUrl && typeof prov.baseUrl === 'string') {
          baseUrl = prov.baseUrl.trim().replace(/\/+$/, '');
        }
        if (!apiKey && typeof prov.apiKey === 'string') {
          apiKey = prov.apiKey.trim();
        }
        if (!apiType && typeof prov.api === 'string') {
          apiType = prov.api.trim();
        }
      }
    }
  }

  if (!baseUrl) {
    return { ok: false, message: '请先填写 Base URL' };
  }
  if (!/^https?:\/\//i.test(baseUrl)) {
    return { ok: false, message: 'Base URL 需以 http:// 或 https:// 开头' };
  }

  const v1Base = /\/v\d+$/i.test(baseUrl) ? baseUrl : `${baseUrl}/v1`;
  const isAnthropic = apiType === 'anthropic-messages';
  const modelsUrl = `${v1Base}/models`;
  const headers: Record<string, string> = isAnthropic
    ? {
        'anthropic-version': '2023-06-01',
        ...(apiKey ? { 'x-api-key': apiKey } : {}),
      }
    : {
        ...(apiKey ? { Authorization: `Bearer ${apiKey}` } : {}),
      };

  const startedAt = Date.now();
  try {
    const res = await fetch(modelsUrl, {
      method: 'GET',
      headers,
      signal: AbortSignal.timeout(8000),
    });
    const latencyMs = Date.now() - startedAt;

    if (res.ok) {
      let modelCount: number | undefined;
      try {
        const json = (await res.json()) as { data?: unknown[] };
        if (Array.isArray(json?.data)) {
          modelCount = json.data.length;
        }
      } catch {}
      const suffix = modelCount !== undefined ? ` · 发现 ${modelCount} 个模型` : '';
      return {
        ok: true,
        latencyMs,
        modelCount,
        message: `连接成功 (${latencyMs}ms${suffix})`,
      };
    }

    if (res.status === 401 || res.status === 403) {
      return {
        ok: false,
        latencyMs,
        message: `鉴权失败：API Key 无效或无权限 (HTTP ${res.status})`,
      };
    }

    // Some relays disable GET /models (404/405); try minimal POST probe if a model is specified
    if ((res.status === 404 || res.status === 405) && opts.model?.trim()) {
      const modelId = opts.model.trim();
      const postUrl = isAnthropic
        ? `${v1Base}/messages`
        : apiType === 'openai-responses'
          ? `${v1Base}/responses`
          : `${v1Base}/chat/completions`;
      const body = isAnthropic
        ? { model: modelId, max_tokens: 1, messages: [{ role: 'user', content: 'hi' }] }
        : apiType === 'openai-responses'
          ? { model: modelId, input: 'hi', max_output_tokens: 16 }
          : { model: modelId, max_tokens: 1, messages: [{ role: 'user', content: 'hi' }] };
      const postRes = await fetch(postUrl, {
        method: 'POST',
        headers: { ...headers, 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(8000),
      });
      const totalMs = Date.now() - startedAt;
      if (postRes.ok) {
        return { ok: true, latencyMs: totalMs, message: `连接成功 (${totalMs}ms)` };
      }
      if (postRes.status === 401 || postRes.status === 403) {
        return { ok: false, latencyMs: totalMs, message: `鉴权失败 (HTTP ${postRes.status})` };
      }
      if (postRes.status === 400) {
        return {
          ok: true,
          latencyMs: totalMs,
          message: `端点可达且鉴权通过 (${totalMs}ms · HTTP 400 请核对模型 ID)`,
        };
      }
      return { ok: false, latencyMs: totalMs, message: `端点返回异常 (HTTP ${postRes.status})` };
    }

    return {
      ok: false,
      latencyMs,
      message: `连接失败 (HTTP ${res.status})`,
    };
  } catch (err: any) {
    const latencyMs = Date.now() - startedAt;
    const isTimeout = err?.name === 'TimeoutError' || /timeout|aborted/i.test(String(err?.message || ''));
    return {
      ok: false,
      latencyMs,
      message: isTimeout ? '连接超时 (8s)，请检查 Base URL 或网络' : `无法连接: ${err?.message || '网络错误'}`,
    };
  }
}
