/**
 * Live per-agent session option discovery.
 * Prefers CLI output / on-disk CLI caches. Never invents model ids.
 */
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { execFile, spawn } from 'child_process';
import { promisify } from 'util';
import type {
  AgentModeOption,
  AgentSessionOptionCatalog,
  CatalogModel,
  CatalogOption,
  CatalogOptionChoice,
} from '../../../shared/protocol.js';
import { normalizeProviderId } from './sessionOptionCatalog.js';
import { t } from '../i18n.js';

const execFileAsync = promisify(execFile);

export type SessionOptionsSource = 'live' | 'cache' | 'help' | 'empty';

export interface DiscoveredSessionOptions {
  catalog: AgentSessionOptionCatalog;
  source: SessionOptionsSource;
}

function effortChoices(values: string[]): CatalogOptionChoice[] {
  const labels: Record<string, string> = {
    none: t('无', 'None'),
    minimal: 'Minimal',
    low: 'Low',
    medium: 'Medium',
    med: t('中', 'Med'),
    high: 'High',
    xhigh: 'Extra high',
    max: 'Max',
    ultra: 'Ultra',
  };
  return values.map((value) => ({ value, label: labels[value] || value }));
}

function makeEffortOption(
  choices: string[],
  launch: CatalogOption['launch'],
  midSessionCommand: string | undefined,
  defaultValue?: string
): CatalogOption {
  return {
    id: 'effort',
    label: 'Effort',
    choices: effortChoices(choices),
    launch,
    midSessionCommand,
    defaultValue,
  };
}

function makeFastOption(): CatalogOption {
  return {
    id: 'fastMode',
    label: 'Fast',
    choices: [
      { value: 'false', label: 'Off' },
      { value: 'true', label: 'On' },
    ],
    launch: { flag: '-c', valuePrefix: 'service_tier=' },
    defaultValue: 'false',
  };
}

async function runCmd(
  binary: string,
  args: string[],
  timeoutMs = 12_000
): Promise<{ stdout: string; stderr: string; code: number }> {
  try {
    const { stdout, stderr } = await execFileAsync(binary, args, {
      timeout: timeoutMs,
      maxBuffer: 8 * 1024 * 1024,
      env: process.env,
    });
    return { stdout: stdout || '', stderr: stderr || '', code: 0 };
  } catch (err: any) {
    return {
      stdout: err?.stdout?.toString?.() || '',
      stderr: err?.stderr?.toString?.() || String(err?.message || ''),
      code: typeof err?.code === 'number' ? err.code : 1,
    };
  }
}

function readJsonFile<T = unknown>(filePath: string): T | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    return JSON.parse(fs.readFileSync(filePath, 'utf8')) as T;
  } catch {
    return null;
  }
}

function emptyCatalog(agentId: string): AgentSessionOptionCatalog {
  const id = normalizeProviderId(agentId);
  let modelLaunchFlag: string | undefined;
  let modelMidSessionCommand: string | undefined;
  switch (id) {
    case 'codex':
      modelLaunchFlag = '-m';
      break;
    case 'claude-code':
      modelLaunchFlag = '--model';
      modelMidSessionCommand = '/model {value}';
      break;
    case 'opencode':
    case 'cursor':
    case 'antigravity':
    case 'aider':
      modelLaunchFlag = '--model';
      break;
    default:
      break;
  }
  return {
    agentId: id,
    supportsExecutionMode: false,
    supportsWorktree: true,
    modes: [],
    modelLaunchFlag,
    modelMidSessionCommand,
    models: [],
  };
}

// ---------------------------------------------------------------------------
// Codex
// ---------------------------------------------------------------------------

interface CodexModelRow {
  slug?: string;
  display_name?: string;
  visibility?: string;
  default_reasoning_level?: string;
  supported_reasoning_levels?: Array<{ effort?: string }>;
  additional_speed_tiers?: string[];
  service_tiers?: string[];
  priority?: number;
}

function parseCodexModelsPayload(payload: { models?: CodexModelRow[] } | null): CatalogModel[] {
  if (!payload?.models?.length) return [];
  const listed = payload.models
    .filter((m) => m.visibility === 'list' && m.slug)
    .slice()
    .sort((a, b) => (a.priority ?? 999) - (b.priority ?? 999));

  return listed.map((m, index) => {
    const efforts = (m.supported_reasoning_levels || [])
      .map((e) => e.effort)
      .filter((e): e is string => Boolean(e));
    const options: CatalogOption[] = [];
    if (efforts.length > 0) {
      options.push(
        makeEffortOption(
          efforts,
          { flag: '-c', configKey: 'model_reasoning_effort', valuePrefix: 'model_reasoning_effort=' },
          undefined,
          m.default_reasoning_level
        )
      );
    }
    const speedTiers = [...(m.additional_speed_tiers || []), ...(m.service_tiers || [])];
    if (speedTiers.includes('fast')) {
      options.push(makeFastOption());
    }
    return {
      id: m.slug!,
      label: m.display_name || m.slug!,
      isDefault: index === 0 || m.priority === 1,
      options,
    };
  });
}

function readCodexTomlKey(key: string): string | undefined {
  try {
    const tomlPath = path.join(os.homedir(), '.codex', 'config.toml');
    if (fs.existsSync(tomlPath)) {
      const toml = fs.readFileSync(tomlPath, 'utf8');
      const re = new RegExp(`^\\s*${key}\\s*=\\s*["']([^"']+)["']`, 'm');
      const match = toml.match(re);
      if (match) return match[1];
    }
  } catch {
    // ignore
  }
  return undefined;
}

function buildCodexApprovalModes(helpText: string, hasAppServer: boolean): AgentModeOption[] {
  const m = helpText.match(/--sandbox\s+<[^>]+>[\s\S]{0,400}?\[possible values:\s*([^\]]+)\]/i);
  const sandboxValues = m
    ? m[1]
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean)
    : [];
  if (sandboxValues.length === 0) return [];

  // Codex permission levels combine sandbox_mode + approval_policy (+ approvals_reviewer in app-server),
  // matching Codex official app, t3code (CodexAdapterV2.ts), and codex-acp (AgentMode.ts):
  // - read-only: approval_policy="untrusted", sandbox_mode="read-only"
  // - workspace-write: approval_policy="on-request", approvals_reviewer="user", sandbox_mode="workspace-write"
  // - auto: approval_policy="on-request", approvals_reviewer="auto_review", sandbox_mode="workspace-write"
  // - danger-full-access: approval_policy="never", sandbox_mode="danger-full-access"
  // - __cli_default__: do not inject overrides; honor ~/.codex/config.toml
  const orderedIds: string[] = [];
  if (sandboxValues.includes('read-only')) orderedIds.push('read-only');
  if (sandboxValues.includes('workspace-write')) orderedIds.push('workspace-write');
  if (hasAppServer && sandboxValues.includes('workspace-write')) orderedIds.push('auto');
  if (sandboxValues.includes('danger-full-access')) orderedIds.push('danger-full-access');
  for (const extra of sandboxValues) {
    if (!orderedIds.includes(extra)) orderedIds.push(extra);
  }
  orderedIds.push('__cli_default__');

  const configuredSandbox = readCodexTomlKey('sandbox_mode');
  const configuredApproval = readCodexTomlKey('approval_policy');
  const configuredReviewer = readCodexTomlKey('approvals_reviewer');
  const configuredProfile = readCodexTomlKey('default_permissions');

  let defaultId: string;
  if (configuredProfile) {
    defaultId = '__cli_default__';
  } else if (
    (configuredReviewer === 'auto_review' || configuredReviewer === 'guardian_subagent') &&
    orderedIds.includes('auto')
  ) {
    defaultId = 'auto';
  } else if (
    configuredApproval === 'never' &&
    configuredSandbox === 'danger-full-access' &&
    orderedIds.includes('danger-full-access')
  ) {
    defaultId = 'danger-full-access';
  } else if (configuredApproval === 'never' && configuredSandbox !== 'danger-full-access') {
    defaultId = '__cli_default__';
  } else if (configuredSandbox === 'read-only' && orderedIds.includes('read-only')) {
    defaultId = 'read-only';
  } else if (configuredSandbox === 'workspace-write' && orderedIds.includes('workspace-write')) {
    defaultId = 'workspace-write';
  } else if (!configuredSandbox && !configuredApproval && orderedIds.includes('workspace-write')) {
    defaultId = 'workspace-write';
  } else {
    defaultId = '__cli_default__';
  }

  const labels: Record<string, string> = {
    'read-only': 'Read-only',
    'workspace-write': 'Ask before edits/network',
    auto: 'Approve for me',
    'danger-full-access': 'Full Access',
    __cli_default__: 'Custom (config.toml)',
  };

  const descriptions: Record<string, string> = {
    'read-only': t('仅限只读；修改文件、执行命令和联网前均请求批准', 'Read-only; asks before editing files, running commands, or network access'),
    'workspace-write': t('编辑外部文件和使用互联网时始终询问', 'Asks before editing outside workspace or using network'),
    auto: t('仅对检测到的风险操作请求批准', 'Only asks for approval on detected risky operations'),
    'danger-full-access': t('可不受限制地访问互联网和你电脑上的任何文件', 'Unrestricted access to network and any files on your computer'),
    __cli_default__: t('使用 config.toml 中定义的权限', 'Uses permissions defined in config.toml'),
  };

  return orderedIds.map((v) => ({
    id: v,
    label: labels[v] || v,
    description: descriptions[v],
    isDefault: v === defaultId,
  }));
}

async function probeCodexCollaborationModes(binaryPath: string): Promise<AgentModeOption[]> {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (modes: AgentModeOption[]) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try {
        proc.stdin?.destroy();
        proc.stdout?.destroy();
        proc.stderr?.destroy();
        proc.kill('SIGKILL');
        proc.unref();
      } catch {
        // ignore
      }
      resolve(modes);
    };

    const proc = spawn(binaryPath, ['app-server'], {
      cwd: os.tmpdir(),
      env: process.env,
      stdio: ['pipe', 'pipe', 'pipe'],
    });

    proc.stdin?.on('error', () => {});

    const timer = setTimeout(() => finish([]), 8_000);
    proc.on('error', () => finish([]));
    proc.on('exit', () => finish([]));

    let buf = '';
    proc.stdout?.on('data', (chunk: Buffer) => {
      buf += chunk.toString('utf8');
      const lines = buf.split('\n');
      buf = lines.pop() || '';
      for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed) continue;
        try {
          const msg = JSON.parse(trimmed);
          if (msg.id === 1 && msg.result) {
            proc.stdin?.write(
              JSON.stringify({
                jsonrpc: '2.0',
                id: 2,
                method: 'collaborationMode/list',
                params: {},
              }) + '\n'
            );
          } else if (msg.id === 2 && msg.result) {
            const data = Array.isArray(msg.result.data) ? msg.result.data : [];
            const rawModes: Array<{ id: string; label: string }> = [];
            for (const row of data) {
              const id = typeof row?.mode === 'string' ? row.mode.trim() : '';
              if (!id || rawModes.some((x) => x.id === id)) continue;
              const label = typeof row?.name === 'string' && row.name.trim() ? row.name.trim() : id;
              rawModes.push({ id, label });
            }
            // Order 'default' first, 'plan' second, then any new collaboration modes added by Codex
            const order = ['default', 'plan'];
            rawModes.sort((a, b) => {
              const ia = order.indexOf(a.id);
              const ib = order.indexOf(b.id);
              if (ia !== -1 && ib !== -1) return ia - ib;
              if (ia !== -1) return -1;
              if (ib !== -1) return 1;
              return 0;
            });
            const modeDescriptions: Record<string, string> = {
              default: t('正常协作模式，可直接读写文件并执行命令', 'Normal collaboration mode; can read/write files and run commands'),
              plan: t('只读规划模式，先制定执行计划再动手修改', 'Read-only planning mode; creates a plan before making edits'),
            };
            const defaultId = rawModes.some((m) => m.id === 'default')
              ? 'default'
              : rawModes[0]?.id;
            finish(
              rawModes.map((m) => ({
                id: m.id,
                label: m.label,
                description: modeDescriptions[m.id],
                isDefault: m.id === defaultId,
              }))
            );
            return;
          }
        } catch {
          // ignore non-json lines
        }
      }
    });

    proc.stdin?.write(
      JSON.stringify({
        jsonrpc: '2.0',
        id: 1,
        method: 'initialize',
        params: {
          protocolVersion: 1,
          clientInfo: { name: 'Mochi', version: '0.0.1' },
          capabilities: { experimentalApi: true },
        },
      }) + '\n'
    );
  });
}

async function discoverCodex(binaryPath: string): Promise<DiscoveredSessionOptions> {
  const agentId = 'codex';
  // Prefer live refresh from CLI
  const [live, execHelp, rootHelp, probedModes] = await Promise.all([
    runCmd(binaryPath, ['debug', 'models'], 20_000),
    runCmd(binaryPath, ['exec', '--help'], 8_000),
    runCmd(binaryPath, ['--help'], 8_000),
    probeCodexCollaborationModes(binaryPath),
  ]);
  let models = parseCodexModelsPayload(safeJson(live.stdout));
  let source: SessionOptionsSource = 'live';
  const rootHelpText = `${rootHelp.stdout}\n${rootHelp.stderr}`;
  const hasAppServer = /\bapp-server\b/i.test(rootHelpText) || probedModes.length > 0;
  const modes: AgentModeOption[] =
    probedModes.length > 0
      ? probedModes
      : hasAppServer
        ? [
            {
              id: 'default',
              label: 'Default',
              description: t('正常协作模式，可直接读写文件并执行命令', 'Normal collaboration mode; can read/write files and run commands'),
              isDefault: true,
            },
            {
              id: 'plan',
              label: 'Plan',
              description: t('只读规划模式，先制定执行计划再动手修改', 'Read-only planning mode; creates a plan before making edits'),
              isDefault: false,
            },
          ]
        : [];
  const approvalModes = buildCodexApprovalModes(`${execHelp.stdout}\n${execHelp.stderr}`, hasAppServer);

  if (models.length === 0) {
    const cachePath = path.join(os.homedir(), '.codex', 'models_cache.json');
    models = parseCodexModelsPayload(readJsonFile(cachePath));
    source = models.length > 0 ? 'cache' : 'empty';
  }

  // Ensure only one isDefault
  let sawDefault = false;
  models = models.map((m) => {
    if (m.isDefault && !sawDefault) {
      sawDefault = true;
      return m;
    }
    return { ...m, isDefault: false };
  });
  if (!sawDefault && models[0]) models[0] = { ...models[0], isDefault: true };

  return {
    source,
    catalog: {
      agentId,
      supportsExecutionMode: modes.length > 0,
      supportsWorktree: true,
      modes,
      approvalModes,
      modelLaunchFlag: '-m',
      models,
    },
  };
}

function safeJson(text: string): any {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Claude Code
// ---------------------------------------------------------------------------

function parseEffortFromClaudeHelp(helpText: string): string[] {
  // `--effort <level> ... (low, medium, high, xhigh, max)`
  const m = helpText.match(/--effort\s+<level>[\s\S]{0,120}?\(([^)]+)\)/i);
  if (!m) return [];
  return m[1]
    .split(',')
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);
}

function parseModelAliasesFromClaudeHelp(helpText: string): string[] {
  // e.g. alias for the latest model (e.g. 'fable', 'opus', or 'sonnet')
  const aliases: string[] = [];
  const re = /'([a-z0-9][a-z0-9._-]*)'/gi;
  const section = helpText.match(/--model\s+<model>[\s\S]{0,400}/i)?.[0] || '';
  let match: RegExpExecArray | null;
  while ((match = re.exec(section))) {
    const id = match[1];
    if (id.includes('claude') || ['fable', 'opus', 'sonnet', 'haiku', 'default'].includes(id)) {
      if (!aliases.includes(id)) aliases.push(id);
    }
  }
  return aliases;
}

function parsePermissionModesFromClaudeHelp(
  helpText: string,
  settings?: {
    defaultMode?: string;
    disableAutoMode?: boolean;
    disableBypassPermissionsMode?: boolean;
  }
): { modes: AgentModeOption[]; approvalModes: AgentModeOption[] } {
  const m = helpText.match(/--permission-mode\s+<mode>[\s\S]{0,250}?(?:\(choices:\s*([^)]+)\))/i);
  if (!m) return { modes: [], approvalModes: [] };
  const values: string[] = [];
  for (const match of m[1].matchAll(/"([^"]+)"/g)) {
    if (match[1] && !values.includes(match[1])) {
      values.push(match[1]);
    }
  }

  const defaultMode = settings?.defaultMode;

  // Claude Code collaboration/workflow modes: Default (normal execution) vs Plan (read-only planning).
  // All other interactive --permission-mode values (manual/default, acceptEdits, auto, bypassPermissions, plus any
  // future choices added by Claude Code) are permission/approval levels.
  // "dontAsk" silently auto-denies unapproved tools (CI-only), so exclude unless configured as defaultMode.
  const hasPlan = values.includes('plan');
  const modes: AgentModeOption[] = hasPlan
    ? [
        {
          id: 'default',
          label: 'Default',
          description: t('正常执行模式，按所选权限等级运行', 'Normal execution mode using the selected permission level'),
          isDefault: defaultMode !== 'plan',
        },
        {
          id: 'plan',
          label: 'Plan',
          description: t('只读规划模式，执行修改前先输出计划方案', 'Read-only planning mode; outputs a plan before editing'),
          isDefault: defaultMode === 'plan',
        },
      ]
    : [];

  const approvalValues = values.filter((v) => {
    if (v === 'plan') return false;
    if (v === 'dontAsk' && defaultMode !== 'dontAsk') return false;
    if (v === 'auto' && settings?.disableAutoMode) return false;
    if (v === 'bypassPermissions' && settings?.disableBypassPermissionsMode) return false;
    return true;
  });
  const preferredOrder = ['manual', 'default', 'acceptEdits', 'auto', 'bypassPermissions'];
  approvalValues.sort((a, b) => {
    const ia = preferredOrder.indexOf(a);
    const ib = preferredOrder.indexOf(b);
    if (ia !== -1 && ib !== -1) return ia - ib;
    if (ia !== -1) return -1;
    if (ib !== -1) return 1;
    return 0;
  });

  const normalizedDefault =
    defaultMode === 'default' && approvalValues.includes('manual') ? 'manual' : defaultMode;
  const defaultApprovalMode =
    normalizedDefault && approvalValues.includes(normalizedDefault)
      ? normalizedDefault
      : '__cli_default__';

  const claudeApprovalLabels: Record<string, string> = {
    manual: 'Manual',
    default: 'Manual',
    acceptEdits: 'Accept Edits',
    auto: 'Approve for me',
    bypassPermissions: 'Full Access',
    dontAsk: 'Dont Ask',
  };
  const claudeApprovalDescriptions: Record<string, string> = {
    manual: t('修改文件或执行命令前每次请求批准', 'Ask for approval before editing files or running commands'),
    default: t('修改文件或执行命令前每次请求批准', 'Ask for approval before editing files or running commands'),
    acceptEdits: t('自动接受工作区文件编辑，执行命令等仍请求批准', 'Auto-accept workspace file edits; still ask before running commands'),
    auto: t('仅对检测到的风险操作请求批准', 'Only ask for approval on detected risky operations'),
    bypassPermissions: t('跳过常规权限提示直接执行（仍保留安全规则拦截）', 'Bypass normal permission prompts (security guardrails still apply)'),
    dontAsk: t('未预先允许的工具自动拒绝（非交互模式）', 'Auto-deny unallowlisted tools (non-interactive)'),
  };

  const approvalModes: AgentModeOption[] = [
    ...approvalValues.map((v) => ({
      id: v,
      label: claudeApprovalLabels[v] || v,
      description: claudeApprovalDescriptions[v],
      isDefault: v === defaultApprovalMode,
    })),
    ...(approvalValues.length > 0
      ? [
          {
            id: '__cli_default__',
            label: 'Default (settings.json)',
            description: t('使用 ~/.claude/settings.json 中定义的权限', 'Uses permissions defined in ~/.claude/settings.json'),
            isDefault: defaultApprovalMode === '__cli_default__',
          },
        ]
      : []),
  ];

  return {
    modes,
    approvalModes,
  };
}

function loadClaudeSettings(): {
  model?: string;
  effortLevel?: string;
  baseUrl?: string;
  defaultMode?: string;
  disableAutoMode?: boolean;
  disableBypassPermissionsMode?: boolean;
} {
  const settings = readJsonFile<any>(path.join(os.homedir(), '.claude', 'settings.json')) || {};
  const defaultMode =
    typeof settings?.permissions?.defaultMode === 'string'
      ? settings.permissions.defaultMode
      : typeof settings?.defaultMode === 'string'
        ? settings.defaultMode
        : undefined;
  return {
    model: typeof settings.model === 'string' ? settings.model : undefined,
    effortLevel: typeof settings.effortLevel === 'string' ? settings.effortLevel : undefined,
    defaultMode,
    disableAutoMode:
      settings?.disableAutoMode === 'disable' ||
      settings?.permissions?.disableAutoMode === 'disable',
    disableBypassPermissionsMode: settings?.permissions?.disableBypassPermissionsMode === 'disable',
    baseUrl:
      typeof settings?.env?.ANTHROPIC_BASE_URL === 'string'
        ? settings.env.ANTHROPIC_BASE_URL
        : process.env.ANTHROPIC_BASE_URL,
  };
}

function loadClaudeGatewayModelsCache(): string[] {
  const cache = readJsonFile<{ models?: Array<{ id?: string }> }>(
    path.join(os.homedir(), '.claude', 'cache', 'gateway-models.json')
  );
  return (cache?.models || []).map((m) => m.id).filter((id): id is string => Boolean(id));
}

async function fetchOpenAICompatibleModels(baseUrl: string): Promise<string[]> {
  let timer: NodeJS.Timeout | undefined;
  try {
    const url = new URL('/v1/models', baseUrl.replace(/\/$/, '') + '/');
    const controller = new AbortController();
    timer = setTimeout(() => controller.abort(), 2500);
    const res = await fetch(url, { signal: controller.signal });
    if (!res.ok) return [];
    const json = (await res.json()) as any;
    const data = Array.isArray(json?.data) ? json.data : Array.isArray(json?.models) ? json.models : [];
    return data
      .map((row: any) => row?.id || row?.name)
      .filter((id: unknown): id is string => typeof id === 'string' && id.length > 0);
  } catch {
    return [];
  } finally {
    if (timer) clearTimeout(timer);
  }
}

async function discoverClaude(binaryPath: string): Promise<DiscoveredSessionOptions> {
  const agentId = 'claude-code';
  const settings = loadClaudeSettings();
  const help = await runCmd(binaryPath, ['--help'], 8_000);
  const helpText = `${help.stdout}\n${help.stderr}`;
  const effortLevels = parseEffortFromClaudeHelp(helpText);
  const aliases = parseModelAliasesFromClaudeHelp(helpText);
  const { modes, approvalModes } = parsePermissionModesFromClaudeHelp(helpText, settings);

  let modelIds: string[] = [];
  let source: SessionOptionsSource = 'empty';

  if (settings.baseUrl) {
    const live = await fetchOpenAICompatibleModels(settings.baseUrl);
    if (live.length > 0) {
      modelIds = live;
      source = 'live';
    }
  }

  if (modelIds.length === 0) {
    const cached = loadClaudeGatewayModelsCache();
    if (cached.length > 0) {
      modelIds = cached;
      source = 'cache';
    }
  }

  // Only merge --help aliases when no gateway/API inventory exists (aliases are real CLI selectors)
  if (modelIds.length === 0) {
    for (const alias of aliases) {
      if (!modelIds.includes(alias)) modelIds.push(alias);
    }
    if (aliases.length > 0) source = 'help';
  }

  // Ensure configured default model appears
  if (settings.model && !modelIds.includes(settings.model)) {
    modelIds.unshift(settings.model);
  }

  const effortOption =
    effortLevels.length > 0
      ? makeEffortOption(
          effortLevels,
          { flag: '--effort' },
          '/effort {value}',
          settings.effortLevel && effortLevels.includes(settings.effortLevel)
            ? settings.effortLevel
            : effortLevels.includes('medium')
              ? 'medium'
              : effortLevels[0]
        )
      : null;

  const defaultId = settings.model || aliases[0] || modelIds[0];
  const models: CatalogModel[] = modelIds.map((id) => ({
    id,
    label: id,
    isDefault: id === defaultId,
    options: effortOption ? [effortOption] : [],
  }));

  if (models.length === 0 && effortOption) {
    // No model inventory available — still expose effort against CLI default (no model id invented)
    return {
      source: effortLevels.length ? 'help' : 'empty',
      catalog: {
        agentId,
        supportsExecutionMode: modes.length > 0,
        supportsWorktree: true,
        modes,
        approvalModes,
        modeLaunchFlag: modes.length > 0 || approvalModes.length > 0 ? '--permission-mode' : undefined,
        modelLaunchFlag: '--model',
        modelMidSessionCommand: '/model {value}',
        models: [
          {
            id: '__cli_default__',
            label: t('CLI 默认', 'CLI Default'),
            isDefault: true,
            options: [effortOption],
          },
        ],
      },
    };
  }

  // Strip sentinel if somehow present with real models
  const cleaned = models.filter((m) => m.id !== '__cli_default__');

  return {
    source: cleaned.length ? source : 'empty',
    catalog: {
      agentId,
      supportsExecutionMode: modes.length > 0,
      supportsWorktree: true,
      modes,
      approvalModes,
      modeLaunchFlag: modes.length > 0 || approvalModes.length > 0 ? '--permission-mode' : undefined,
      modelLaunchFlag: '--model',
      modelMidSessionCommand: '/model {value}',
      models: cleaned,
    },
  };
}

// ---------------------------------------------------------------------------
// OpenCode
// ---------------------------------------------------------------------------

interface AcpProbedSessionInfo {
  modes: AgentModeOption[];
  models: CatalogModel[];
}

async function probeAcpSessionInfo(binaryPath: string): Promise<AcpProbedSessionInfo> {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (info: AcpProbedSessionInfo) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try {
        proc.stdin?.destroy();
        proc.stdout?.destroy();
        proc.stderr?.destroy();
        proc.kill('SIGKILL');
        proc.unref();
      } catch {
        // ignore
      }
      resolve(info);
    };

    const proc = spawn(binaryPath, ['acp'], {
      cwd: os.tmpdir(),
      env: process.env,
      stdio: ['pipe', 'pipe', 'pipe'],
    });

    proc.stdin?.on('error', () => {});

    const timer = setTimeout(() => finish({ modes: [], models: [] }), 12_000);
    proc.on('error', () => finish({ modes: [], models: [] }));
    proc.on('exit', () => finish({ modes: [], models: [] }));

    let buf = '';
    proc.stdout?.on('data', (chunk: Buffer) => {
      buf += chunk.toString('utf8');
      const lines = buf.split('\n');
      buf = lines.pop() || '';
      for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed) continue;
        try {
          const msg = JSON.parse(trimmed);
          if (msg.id === 1 && msg.result) {
            proc.stdin?.write(
              JSON.stringify({
                jsonrpc: '2.0',
                id: 2,
                method: 'session/new',
                params: { cwd: os.tmpdir(), mcpServers: [] },
              }) + '\n'
            );
          } else if (msg.id === 2 && msg.result) {
            const configOptions = Array.isArray(msg.result.configOptions)
              ? msg.result.configOptions
              : [];

            let modes: AgentModeOption[] = [];
            const modeConfig = configOptions.find(
              (o: any) => o?.id === 'mode' || o?.category === 'mode'
            );
            if (modeConfig && Array.isArray(modeConfig.options)) {
              const current = modeConfig.currentValue;
              modes = modeConfig.options
                .filter((o: any) => typeof o?.value === 'string' && o.value.length > 0)
                .map((o: any) => ({
                  id: o.value,
                  label: typeof o.name === 'string' && o.name ? o.name : o.value,
                  description: typeof o.description === 'string' ? o.description : undefined,
                  isDefault: o.value === current,
                }));
            } else if (msg.result.modes && Array.isArray(msg.result.modes.availableModes)) {
              const acpModes = msg.result.modes;
              const current = acpModes.currentModeId;
              modes = acpModes.availableModes
                .filter((m: any) => typeof m?.id === 'string' && m.id.length > 0)
                .map((m: any) => ({
                  id: m.id,
                  label: typeof m.name === 'string' && m.name ? m.name : m.id,
                  description: typeof m.description === 'string' ? m.description : undefined,
                  isDefault: m.id === current,
                }));
            }

            let models: CatalogModel[] = [];
            const modelConfig = configOptions.find(
              (o: any) => o?.id === 'model' || o?.category === 'model'
            );
            if (modelConfig && Array.isArray(modelConfig.options)) {
              const current = modelConfig.currentValue;
              models = modelConfig.options
                .filter((o: any) => typeof o?.value === 'string' && o.value.length > 0)
                .map((o: any, idx: number) => ({
                  id: o.value,
                  label: typeof o.name === 'string' && o.name ? o.name : o.value,
                  description: typeof o.description === 'string' ? o.description : undefined,
                  isDefault: current ? o.value === current : idx === 0,
                  options: [],
                }));
            } else if (msg.result.models && Array.isArray(msg.result.models.availableModels)) {
              const acpModels = msg.result.models;
              const current = acpModels.currentModelId;
              models = acpModels.availableModels
                .filter((m: any) => typeof m?.modelId === 'string' && m.modelId.length > 0)
                .map((m: any, idx: number) => ({
                  id: m.modelId,
                  label: typeof m.name === 'string' && m.name ? m.name : m.modelId,
                  description: typeof m.description === 'string' ? m.description : undefined,
                  isDefault: current ? m.modelId === current : idx === 0,
                  options: [],
                }));
            }

            finish({ modes, models });
            return;
          }
        } catch {
          // ignore non-json lines
        }
      }
    });

    proc.stdin?.write(
      JSON.stringify({
        jsonrpc: '2.0',
        id: 1,
        method: 'initialize',
        params: {
          protocolVersion: 1,
          clientInfo: { name: 'Mochi', version: '0.0.1' },
          capabilities: {},
        },
      }) + '\n'
    );
  });
}

async function discoverOpenCode(binaryPath: string): Promise<DiscoveredSessionOptions> {
  const agentId = 'opencode';
  const [result, help, acpInfo] = await Promise.all([
    runCmd(binaryPath, ['models'], 25_000),
    runCmd(binaryPath, ['run', '--help'], 8_000),
    probeAcpSessionInfo(binaryPath),
  ]);
  const probedModes = acpInfo.modes;
  const lines = `${result.stdout}\n${result.stderr}`
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l && !l.startsWith('Error') && l.includes('/'));

  const helpText = `${help.stdout}\n${help.stderr}`;
  const modeDescriptions: Record<string, string> = {
    build: t('默认代理，按当前权限规则执行工具与修改', 'Default agent; runs tools and edits per current permission rules'),
    plan: t('只读规划模式，禁用文件编辑工具', 'Read-only planning mode; file editing tools disabled'),
  };
  const modes: AgentModeOption[] =
    probedModes.length > 0
      ? probedModes.map((m) => ({
          ...m,
          description: m.description || modeDescriptions[m.id.toLowerCase()],
        }))
      : /--agent\b/i.test(helpText)
        ? [
            { id: 'build', label: 'build', description: modeDescriptions.build, isDefault: true },
            { id: 'plan', label: 'plan', description: modeDescriptions.plan, isDefault: false },
          ]
        : [];
  // OpenCode CLI only exposes default (opencode.json rules) and `--auto` (when supported by CLI --help).
  const hasAutoFlag = /--auto\b/i.test(helpText);
  const approvalModes: AgentModeOption[] = hasAutoFlag
    ? [
        {
          id: '__cli_default__',
          label: 'Custom (opencode.json)',
          description: t('使用 opencode.json 中定义的权限（默认）', 'Uses permissions defined in opencode.json (default)'),
          isDefault: true,
        },
        {
          id: 'autoApprove',
          label: 'Full Access',
          description: t('自动批准未显式拒绝的权限请求（--auto）', 'Auto-approve non-denied permission requests (--auto)'),
          isDefault: false,
        },
      ]
    : [];
  const hasVariant = /--variant\b/i.test(helpText);
  const effortOption = hasVariant
    ? makeEffortOption(
        ['minimal', 'low', 'medium', 'high', 'max'],
        { flag: '--variant' },
        undefined
      )
    : null;

  // Prefer configured providers first: keep order from CLI
  const models: CatalogModel[] = lines.map((id, index) => ({
    id,
    label: id,
    isDefault: index === 0,
    options: effortOption ? [effortOption] : [],
  }));

  return {
    source: models.length > 0 ? 'live' : 'empty',
    catalog: {
      agentId,
      supportsExecutionMode: modes.length > 0,
      supportsWorktree: true,
      modes,
      approvalModes,
      modelLaunchFlag: '--model',
      models,
    },
  };
}

// ---------------------------------------------------------------------------
// Pi Coding Agent
// ---------------------------------------------------------------------------

function parsePiModelsOutput(text: string): Array<{ id: string; supportsThinking: boolean }> {
  const clean = text.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '');
  const lines = clean.split('\n');
  let headerIdx = -1;
  let thinkingCol = -1;

  for (let i = 0; i < lines.length; i++) {
    const trimmed = lines[i].trim();
    if (/^provider\s+model\b/i.test(trimmed)) {
      headerIdx = i;
      const cols = trimmed.split(/\s+/);
      thinkingCol = cols.findIndex((c) => c.toLowerCase() === 'thinking');
      break;
    }
  }

  const results: Array<{ id: string; supportsThinking: boolean }> = [];
  const seen = new Set<string>();
  const start = headerIdx >= 0 ? headerIdx + 1 : 0;

  for (let i = start; i < lines.length; i++) {
    const trimmed = lines[i].trim();
    if (!trimmed) continue;
    if (trimmed.startsWith('Warning:') || trimmed.startsWith('File:') || trimmed.startsWith('-')) continue;
    const cols = trimmed.split(/\s+/);
    if (cols.length < 2) continue;
    const provider = cols[0];
    const model = cols[1];
    if (!provider || !model || provider.toLowerCase() === 'provider') continue;
    const id = model.includes('/') ? model : `${provider}/${model}`;
    if (seen.has(id)) continue;
    seen.add(id);
    const thinkingRaw = thinkingCol >= 0 ? (cols[thinkingCol] || '').toLowerCase() : '';
    const supportsThinking = thinkingCol < 0 || thinkingRaw === 'yes' || thinkingRaw === 'true';
    results.push({ id, supportsThinking });
  }
  return results;
}

async function discoverPi(binaryPath: string): Promise<DiscoveredSessionOptions> {
  const agentId = 'pi';
  const [modelsRes, helpRes] = await Promise.all([
    runCmd(binaryPath, ['--list-models'], 15_000),
    runCmd(binaryPath, ['--help'], 8_000),
  ]);

  const parsedModels = parsePiModelsOutput(`${modelsRes.stdout}\n${modelsRes.stderr}`);
  const helpText = `${helpRes.stdout}\n${helpRes.stderr}`;

  const hasApprove = /--approve\b/i.test(helpText);
  const approvalModes: AgentModeOption[] = hasApprove
    ? [
        {
          id: '__cli_default__',
          label: 'Default',
          description: t('按 Pi 默认权限配置运行', 'Runs with Pi default permission config'),
          isDefault: true,
        },
        {
          id: 'autoApprove',
          label: 'Trust Project (--approve)',
          description: t('自动信任项目本地文件与扩展（--approve）', 'Auto-trust local project files and extensions (--approve)'),
          isDefault: false,
        },
      ]
    : [];

  const hasThinking = /--thinking\b/i.test(helpText);
  const effortOption = hasThinking
    ? makeEffortOption(
        ['off', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max'],
        { flag: '--thinking' },
        undefined
      )
    : null;

  const models: CatalogModel[] = [];
  const seenModelIds = new Set<string>();

  // Include custom provider models from ~/.pi/agent/models.json first so user-configured models are prominent.
  try {
    const modelsJsonPath = path.join(os.homedir(), '.pi', 'agent', 'models.json');
    if (fs.existsSync(modelsJsonPath)) {
      const parsed = JSON.parse(fs.readFileSync(modelsJsonPath, 'utf8')) as {
        providers?: Record<string, { models?: Array<{ id?: string; reasoning?: boolean } | string> }>;
      };
      if (parsed?.providers && typeof parsed.providers === 'object') {
        for (const [pid, prov] of Object.entries(parsed.providers)) {
          const arr = Array.isArray(prov?.models) ? prov.models : [];
          for (const m of arr) {
            const rawId = typeof m === 'string' ? m : typeof m?.id === 'string' ? m.id : '';
            if (!rawId) continue;
            const fullId = rawId.includes('/') ? rawId : `${pid}/${rawId}`;
            if (seenModelIds.has(fullId)) continue;
            seenModelIds.add(fullId);
            models.push({
              id: fullId,
              label: fullId,
              isDefault: models.length === 0,
              options: effortOption ? [effortOption] : [],
            });
          }
        }
      }
    }
  } catch {
    // ignore malformed models.json
  }

  for (const item of parsedModels) {
    if (seenModelIds.has(item.id)) continue;
    seenModelIds.add(item.id);
    models.push({
      id: item.id,
      label: item.id,
      isDefault: models.length === 0,
      options: effortOption && item.supportsThinking ? [effortOption] : [],
    });
  }

  return {
    source: models.length > 0 ? 'live' : 'empty',
    catalog: {
      agentId,
      supportsExecutionMode: false,
      supportsWorktree: true,
      modes: [],
      approvalModes,
      modelLaunchFlag: '--model',
      models,
    },
  };
}

// ---------------------------------------------------------------------------
// Cursor Agent
// ---------------------------------------------------------------------------

const CURSOR_FALLBACK_MODELS: string[] = [
  'auto',
  'claude-4-sonnet',
  'claude-4-opus',
  'gpt-5',
  'gemini-2.5-pro',
];

function parseCursorModelsOutput(text: string): CatalogModel[] {
  const clean = text.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '');
  const models: CatalogModel[] = [];
  for (const line of clean.split('\n')) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    if (/^(error|usage|tip|available models)\b[:\s]/i.test(trimmed)) continue;
    // Formats: "model-id - Display Name" OR plain id
    let id = '';
    let label = '';
    let isDefault = false;
    if (trimmed.includes(' - ')) {
      const [left, ...rest] = trimmed.split(' - ');
      id = left.trim();
      const rawLabel = rest.join(' - ').trim();
      isDefault = /\((?:default|current)\)/i.test(rawLabel);
      label = rawLabel.replace(/\s*\((?:default|current)\)\s*/gi, '').trim() || id;
    } else if (/^[a-zA-Z0-9][a-zA-Z0-9._:[\]=-]*$/.test(trimmed)) {
      id = trimmed;
      label = trimmed;
    }
    if (!id) continue;
    if (models.some((m) => m.id === id)) continue;
    models.push({ id, label, isDefault: isDefault || models.length === 0, options: [] });
  }
  return models;
}

function readCursorCliConfigModels(homeDir: string = os.homedir()): CatalogModel[] {
  const configPath = path.join(homeDir, '.cursor', 'cli-config.json');
  const config = readJsonFile<any>(configPath);
  if (!config || typeof config !== 'object') return [];

  const models: CatalogModel[] = [];
  const addModel = (rawId: unknown, rawLabel?: unknown, isDefault = false) => {
    const id = typeof rawId === 'string' ? rawId.trim() : '';
    if (!id || id === 'default') return;
    if (models.some((m) => m.id === id)) return;
    const label =
      typeof rawLabel === 'string' && rawLabel.trim() ? rawLabel.trim() : id;
    models.push({ id, label, isDefault, options: [] });
  };

  const primaryId =
    (typeof config.model?.modelId === 'string' && config.model.modelId) ||
    (typeof config.model?.displayModelId === 'string' && config.model.displayModelId) ||
    (typeof config.selectedModel?.modelId === 'string' && config.selectedModel.modelId) ||
    '';
  const primaryLabel =
    (typeof config.model?.displayNameShort === 'string' && config.model.displayNameShort) ||
    (typeof config.model?.displayName === 'string' && config.model.displayName) ||
    primaryId;
  if (primaryId) {
    addModel(primaryId, primaryLabel, true);
  }

  if (Array.isArray(config.modelSelectionHistory)) {
    for (const item of config.modelSelectionHistory) {
      addModel(item, undefined, models.length === 0);
    }
  }

  if (config.exploreSubagentModel?.modelId) {
    addModel(
      config.exploreSubagentModel.modelId,
      config.exploreSubagentModel.displayNameShort || config.exploreSubagentModel.displayName,
      models.length === 0
    );
  }

  return models;
}

function parseCursorModesFromHelp(helpText: string): {
  modes: AgentModeOption[];
  approvalModes: AgentModeOption[];
} {
  const modeDescriptions: Record<string, string> = {
    agent: t('默认代理模式，可执行代码编辑与命令', 'Default agent mode; can edit code and run commands'),
    plan: t('只读规划模式，先制定方案再实施', 'Read-only planning mode; plan before implementing'),
    ask: t('只读问答模式，仅读取与分析代码', 'Read-only Q&A mode; read and analyze code only'),
  };
  const modes: AgentModeOption[] = [];
  const modeMatch = helpText.match(/--mode\s+<[^>]+>[\s\S]{0,250}?(?:\(choices:\s*([^)]+)\)|\[possible values:\s*([^\]]+)\])/i);
  if (modeMatch) {
    const raw = modeMatch[1] || modeMatch[2] || '';
    const vals = raw
      .split(',')
      .map((s) => s.replace(/["']/g, '').trim())
      .filter(Boolean);
    for (const v of vals) {
      if (!modes.some((m) => m.id === v)) {
        modes.push({
          id: v,
          label: v,
          description: modeDescriptions[v.toLowerCase()],
          isDefault: v === 'agent' || modes.length === 0,
        });
      }
    }
  } else if (/--mode\b/i.test(helpText) || /--plan\b/i.test(helpText)) {
    modes.push(
      { id: 'agent', label: 'agent', description: modeDescriptions.agent, isDefault: true },
      { id: 'plan', label: 'plan', description: modeDescriptions.plan, isDefault: false },
      { id: 'ask', label: 'ask', description: modeDescriptions.ask, isDefault: false }
    );
  }

  const approvalModes: AgentModeOption[] =
    /--force\b|-f\b/i.test(helpText)
      ? [
          {
            id: 'default',
            label: 'Manual',
            description: t('修改或执行命令前请求确认', 'Ask confirmation before editing or running commands'),
            isDefault: true,
          },
          {
            id: 'force',
            label: 'Full Access',
            description: t('自动批准命令与文件修改（--force）', 'Auto-approve commands and file edits (--force)'),
            isDefault: false,
          },
        ]
      : [];

  return { modes, approvalModes };
}

async function discoverCursor(
  binaryPath: string,
  homeDir: string = os.homedir()
): Promise<DiscoveredSessionOptions> {
  const agentId = 'cursor';
  const [help, listModelsResult] = await Promise.all([
    runCmd(binaryPath, ['--help'], 8_000),
    runCmd(binaryPath, ['--list-models'], 10_000),
  ]);
  const { modes, approvalModes } = parseCursorModesFromHelp(`${help.stdout}\n${help.stderr}`);

  let models: CatalogModel[] = [];
  let source: SessionOptionsSource = 'empty';

  if (listModelsResult.code === 0) {
    models = parseCursorModelsOutput(`${listModelsResult.stdout}\n${listModelsResult.stderr}`);
  } else {
    const combined = `${listModelsResult.stdout}\n${listModelsResult.stderr}`;
    const needsAuth = /authentication required|auth(?:entication)?|login/i.test(combined);
    if (!needsAuth) {
      const modelsCmd = await runCmd(binaryPath, ['models'], 10_000);
      if (modelsCmd.code === 0) {
        models = parseCursorModelsOutput(`${modelsCmd.stdout}\n${modelsCmd.stderr}`);
      }
    }
  }

  if (models.length > 0) {
    source = 'live';
  } else {
    const cachedModels = readCursorCliConfigModels(homeDir);
    const merged: CatalogModel[] = [...cachedModels];
    for (const fallbackId of CURSOR_FALLBACK_MODELS) {
      if (!merged.some((m) => m.id === fallbackId)) {
        merged.push({
          id: fallbackId,
          label: fallbackId,
          isDefault: merged.length === 0,
          options: [],
        });
      }
    }
    models = merged;
    source = cachedModels.length > 0 ? 'cache' : 'help';
  }

  return {
    source,
    catalog: {
      agentId,
      supportsExecutionMode: modes.length > 0,
      supportsWorktree: true,
      modes,
      approvalModes,
      modeLaunchFlag: '--mode',
      modelLaunchFlag: '--model',
      models,
    },
  };
}

// ---------------------------------------------------------------------------
// Antigravity (agy)
// ---------------------------------------------------------------------------

async function discoverAntigravity(binaryPath: string): Promise<DiscoveredSessionOptions> {
  const agentId = 'antigravity';
  const [acpInfo, modelsCmd] = await Promise.all([
    probeAcpSessionInfo(binaryPath),
    runCmd(binaryPath, ['models'], 15_000),
  ]);

  const modeDescriptions: Record<string, string> = {
    default: t('正常执行模式，按所选权限等级运行', 'Normal execution mode using the selected permission level'),
    plan: t('只读规划模式，先制定方案再实施（--mode plan）', 'Read-only planning mode; plan before implementing (--mode plan)'),
  };

  // Collaboration modes: prefer live ACP modes if they include default/plan, else standard default + plan
  const acpCollabModes = acpInfo.modes.filter(
    (m) => m.id === 'default' || m.id === 'plan'
  );
  const modes: AgentModeOption[] =
    acpCollabModes.length > 0
      ? acpCollabModes.map((m) => ({
          ...m,
          description: m.description || modeDescriptions[m.id],
        }))
      : [
          {
            id: 'default',
            label: 'Default',
            description: modeDescriptions.default,
            isDefault: true,
          },
          {
            id: 'plan',
            label: 'Plan',
            description: modeDescriptions.plan,
            isDefault: false,
          },
        ];

  const approvalModes: AgentModeOption[] = [
    {
      id: '__cli_default__',
      label: 'Custom (settings.json)',
      description: t('使用 ~/.gemini/antigravity-cli/settings.json 中定义的权限（默认）', 'Uses permissions defined in ~/.gemini/antigravity-cli/settings.json (default)'),
      isDefault: true,
    },
    {
      id: 'default',
      label: 'Manual',
      description: t('修改文件或执行命令前请求批准', 'Ask for approval before editing files or running commands'),
      isDefault: false,
    },
    {
      id: 'accept-edits',
      label: 'Accept Edits',
      description: t('自动批准文件编辑，执行命令等仍请求批准', 'Auto-approve file edits; still ask before running commands'),
      isDefault: false,
    },
    {
      id: 'auto',
      label: 'Auto',
      description: t('自动批准文件编辑与常规命令，高风险操作仍请求确认', 'Auto-approve file edits and normal commands; ask for high-risk actions'),
      isDefault: false,
    },
    {
      id: 'yolo',
      label: 'Full Access',
      description: t('自动批准所有操作，不再弹窗确认', 'Auto-approve all actions without prompting'),
      isDefault: false,
    },
  ];

  let models: CatalogModel[] = [...acpInfo.models];
  if (models.length === 0) {
    const lines = `${modelsCmd.stdout}\n${modelsCmd.stderr}`
      .split('\n')
      .map((l) => l.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '').trim())
      .filter(Boolean);
    for (const line of lines) {
      const m =
        line.match(/\b((?:gemini|claude|gpt)-[a-z0-9._-]+)\b/i) ||
        line.match(/^([a-z0-9][a-z0-9._/-]*)$/i);
      if (!m) continue;
      const id = m[1];
      if (models.some((x) => x.id === id)) continue;
      models.push({ id, label: id, isDefault: models.length === 0, options: [] });
    }
  }

  // ~/.gemini/antigravity-cli/settings.json (or legacy ~/.gemini/settings.json) selected model
  const agySettings = readJsonFile<any>(
    path.join(os.homedir(), '.gemini', 'antigravity-cli', 'settings.json')
  );
  const legacySettings = readJsonFile<any>(path.join(os.homedir(), '.gemini', 'settings.json'));
  const selected =
    agySettings?.model ||
    agySettings?.selectedModel ||
    legacySettings?.model ||
    legacySettings?.selectedModel;
  if (typeof selected === 'string' && selected && !models.some((m) => m.id === selected)) {
    models.unshift({ id: selected, label: selected, isDefault: true, options: [] });
  }

  return {
    source: models.length > 0 || acpInfo.modes.length > 0 ? 'live' : 'empty',
    catalog: {
      agentId,
      supportsExecutionMode: modes.length > 0,
      supportsWorktree: true,
      modes,
      approvalModes,
      modeLaunchFlag: '--mode',
      modelLaunchFlag: '--model',
      models,
    },
  };
}

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

function parseAiderModesFromHelp(helpText: string): {
  modes: AgentModeOption[];
  approvalModes: AgentModeOption[];
} {
  const modeValues: string[] = [];
  const m = helpText.match(/--chat-mode\s+\{([^}]+)\}/i) || helpText.match(/--chat-mode\b[\s\S]{0,200}?\[([^\]]+)\]/i);
  if (m && m[1]) {
    for (const token of m[1].split(',')) {
      const cleaned = token.replace(/["']/g, '').trim();
      // 'help' mode in Aider requires local docs embeddings; filter to real coding/planning modes
      if (cleaned && cleaned !== 'help' && !modeValues.includes(cleaned)) {
        modeValues.push(cleaned);
      }
    }
  } else if (/--chat-mode\b/i.test(helpText) || /--architect\b/i.test(helpText)) {
    modeValues.push('code', 'architect', 'ask');
  }

  const aiderModeDescriptions: Record<string, string> = {
    code: t('正常编码模式，可直接修改工作区文件', 'Normal coding mode; can edit workspace files directly'),
    architect: t('架构规划模式，先讨论架构与改动方案', 'Architect planning mode; discuss architecture and changes first'),
    ask: t('只读问答模式，仅分析与回答问题', 'Read-only Q&A mode; analyze and answer questions only'),
  };
  const modes: AgentModeOption[] = modeValues.map((v, idx) => ({
    id: v,
    label: v,
    description: aiderModeDescriptions[v.toLowerCase()],
    isDefault: v === 'code' || idx === 0,
  }));

  const approvalModes: AgentModeOption[] =
    /--yes-always\b/i.test(helpText)
      ? [
          {
            id: 'default',
            label: 'Manual',
            description: t('应用修改或执行命令前请求确认', 'Ask confirmation before applying edits or running commands'),
            isDefault: true,
          },
          {
            id: 'yes-always',
            label: 'Full Access',
            description: t('对所有确认提示自动回答 Yes（--yes-always）', 'Automatically answer Yes to all prompts (--yes-always)'),
            isDefault: false,
          },
        ]
      : [];

  return { modes, approvalModes };
}

async function discoverAider(binaryPath: string): Promise<DiscoveredSessionOptions> {
  const agentId = 'aider';
  const help = await runCmd(binaryPath, ['--help'], 8_000);
  const text = `${help.stdout}\n${help.stderr}`;
  const { modes, approvalModes } = parseAiderModesFromHelp(text);
  const models: CatalogModel[] = [];

  // Parse --model choices / examples from help when present.
  const modelSection = text.match(/--model\b[\s\S]{0,800}/i)?.[0] || '';
  for (const m of modelSection.matchAll(/\b([a-z0-9][\w./:-]{2,})\b/gi)) {
    const id = m[1];
    if (!id || /^(model|the|and|for|with|default)$/i.test(id)) continue;
    if (models.some((x) => x.id === id)) continue;
    models.push({ id, label: id, isDefault: models.length === 0, options: [] });
    if (models.length >= 40) break;
  }

  return {
    source: models.length > 0 ? 'help' : 'empty',
    catalog: {
      agentId,
      supportsExecutionMode: modes.length > 0,
      supportsWorktree: true,
      modes,
      approvalModes,
      modeLaunchFlag: '--chat-mode',
      modelLaunchFlag: '--model',
      models,
    },
  };
}

export async function discoverSessionOptions(
  agentId: string,
  binaryPath: string | undefined
): Promise<DiscoveredSessionOptions> {
  const canonical = normalizeProviderId(agentId);
  if (!binaryPath) {
    return { source: 'empty', catalog: emptyCatalog(canonical) };
  }

  switch (canonical) {
    case 'codex':
      return discoverCodex(binaryPath);
    case 'claude-code':
      return discoverClaude(binaryPath);
    case 'opencode':
      return discoverOpenCode(binaryPath);
    case 'cursor':
      return discoverCursor(binaryPath);
    case 'antigravity':
      return discoverAntigravity(binaryPath);
    case 'aider':
      return discoverAider(binaryPath);
    case 'pi':
      return discoverPi(binaryPath);
    default:
      return { source: 'empty', catalog: emptyCatalog(canonical) };
  }
}
