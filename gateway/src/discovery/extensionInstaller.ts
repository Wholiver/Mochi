import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { execFile } from 'child_process';
import { promisify } from 'util';
import {
  AgentExtensionCapabilities,
  CatalogExtensionItem,
  ExtensionActionResponse,
  ExtensionCatalogResponse,
  ExtensionCategory,
  ExtensionInstallRequest,
  ExtensionScope,
  ExtensionUninstallRequest,
  InstallableMcpSpec,
  InstalledExtensionItem,
} from '../../../shared/protocol.js';
import { normalizeProviderId } from './sessionOptionCatalog.js';
import { discoverSlashCatalog } from './slashCatalog.js';

const execFileAsync = promisify(execFile);

// ============================================================================
// 1. Per-Agent Capabilities & Protocol Metadata
// ============================================================================

const AGENT_CAPABILITIES: Record<string, AgentExtensionCapabilities> = {
  'claude-code': {
    agentId: 'claude-code',
    supportsSkill: true,
    supportsPlugin: true,
    supportsMcp: true,
    supportsProjectScope: true,
    skillFormat: 'SKILL.md (~/.claude/skills 或 .claude/skills)',
    mcpFormat: 'mcpServers JSON (~/.claude.json 或 .mcp.json)',
    pluginFormat: 'claude plugin install <name>@<marketplace>',
  },
  codex: {
    agentId: 'codex',
    supportsSkill: true,
    supportsPlugin: false,
    supportsMcp: true,
    supportsProjectScope: true,
    pluginNote: 'Codex CLI 暂不支持命令行插件安装，仅支持 Skills 与 MCP',
    skillFormat: 'SKILL.md (~/.codex/skills 或 .codex/skills)',
    mcpFormat: 'TOML [mcp_servers.<name>] (~/.codex/config.toml)',
  },
  opencode: {
    agentId: 'opencode',
    supportsSkill: true,
    supportsPlugin: true,
    supportsMcp: true,
    supportsProjectScope: true,
    skillFormat: 'SKILL.md (~/.config/opencode/skills 或 .opencode/skills)',
    mcpFormat: 'opencode.json mcp.{local|remote}',
    pluginFormat: 'opencode.json plugin[] (npm 包或本地路径)',
  },
  antigravity: {
    agentId: 'antigravity',
    supportsSkill: true,
    supportsPlugin: true,
    supportsMcp: true,
    supportsProjectScope: true,
    skillFormat: 'SKILL.md (~/.gemini/antigravity/skills 或 .agents/skills)',
    mcpFormat: 'mcpServers JSON (~/.gemini/antigravity/mcp_config.json)',
    pluginFormat: '~/.gemini/config/plugins/<name>/plugin.json',
  },
  cursor: {
    agentId: 'cursor',
    supportsSkill: true,
    supportsPlugin: true,
    supportsMcp: true,
    supportsProjectScope: true,
    skillFormat: 'SKILL.md (~/.cursor/skills 或 .cursor/skills)',
    mcpFormat: 'mcpServers JSON (~/.cursor/mcp.json 或 .cursor/mcp.json)',
    pluginFormat: '~/.cursor/plugins/<name>/',
  },
  pi: {
    agentId: 'pi',
    supportsSkill: true,
    supportsPlugin: true,
    supportsMcp: true,
    supportsProjectScope: true,
    skillFormat: 'SKILL.md (~/.pi/agent/skills 或 .pi/skills)',
    mcpFormat: 'mcpServers JSON (~/.pi/agent/mcp.json)',
    pluginFormat: 'pi install (npm:<pkg> 或 git:<repo>)',
  },
};

export function getAgentExtensionCapabilities(rawAgentId: string): AgentExtensionCapabilities {
  const agentId = normalizeProviderId(rawAgentId || 'claude-code');
  return AGENT_CAPABILITIES[agentId] || AGENT_CAPABILITIES['claude-code'];
}

// ============================================================================
// 2. Curated Open-Source Catalogs (Agent Skills, MCP Registry, Agent Plugins)
// ============================================================================

const CURATED_SKILLS: CatalogExtensionItem[] = [
  {
    id: 'web-design-guidelines',
    name: 'web-design-guidelines',
    description: 'Vercel 开源前端/Web 设计规范检查与 UI 最佳实践指南',
    category: 'skill',
    source: 'vercel-labs/agent-skills',
    repository: 'https://github.com/vercel-labs/agent-skills',
    author: 'vercel-labs',
    installed: false,
    skillSource: 'vercel-labs/agent-skills@web-design-guidelines',
  },
  {
    id: 'vercel-react-best-practices',
    name: 'vercel-react-best-practices',
    description: 'React / Next.js 性能优化与架构最佳实践（Vercel Agent Skills）',
    category: 'skill',
    source: 'vercel-labs/agent-skills',
    repository: 'https://github.com/vercel-labs/agent-skills',
    author: 'vercel-labs',
    installed: false,
    skillSource: 'vercel-labs/agent-skills@vercel-react-best-practices',
  },
  {
    id: 'frontend-design',
    name: 'frontend-design',
    description: 'Anthropic 官方高质量前端界面与视觉设计 Skill',
    category: 'skill',
    source: 'anthropics/skills',
    repository: 'https://github.com/anthropics/skills',
    author: 'anthropics',
    installed: false,
    skillSource: 'anthropics/skills@frontend-design',
  },
  {
    id: 'skill-creator',
    name: 'skill-creator',
    description: 'Anthropic 官方 Skill 创建与结构校验向导',
    category: 'skill',
    source: 'anthropics/skills',
    repository: 'https://github.com/anthropics/skills',
    author: 'anthropics',
    installed: false,
    skillSource: 'anthropics/skills@skill-creator',
  },
  {
    id: 'mcp-builder',
    name: 'mcp-builder',
    description: '设计与构建高质量 MCP Server 的官方指南 Skill',
    category: 'skill',
    source: 'anthropics/skills',
    repository: 'https://github.com/anthropics/skills',
    author: 'anthropics',
    installed: false,
    skillSource: 'anthropics/skills@mcp-builder',
  },
  {
    id: 'webapp-testing',
    name: 'webapp-testing',
    description: '使用 Playwright 进行 Web 应用自动化测试与调试',
    category: 'skill',
    source: 'anthropics/skills',
    repository: 'https://github.com/anthropics/skills',
    author: 'anthropics',
    installed: false,
    skillSource: 'anthropics/skills@webapp-testing',
  },
  {
    id: 'pdf',
    name: 'pdf',
    description: 'PDF 文档解析、表单填充与内容提取工作流',
    category: 'skill',
    source: 'anthropics/skills',
    repository: 'https://github.com/anthropics/skills',
    author: 'anthropics',
    installed: false,
    skillSource: 'anthropics/skills@pdf',
  },
];

const CURATED_MCPS: CatalogExtensionItem[] = [
  {
    id: 'filesystem',
    name: 'filesystem',
    description: '官方文件系统 MCP Server（安全读写目录与文件检索）',
    category: 'mcp',
    source: 'modelcontextprotocol/servers',
    repository: 'https://github.com/modelcontextprotocol/servers',
    author: 'Anthropic / MCP',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@modelcontextprotocol/server-filesystem', os.homedir()],
    },
  },
  {
    id: 'memory',
    name: 'memory',
    description: '基于知识图谱的持久化记忆 MCP Server',
    category: 'mcp',
    source: 'modelcontextprotocol/servers',
    repository: 'https://github.com/modelcontextprotocol/servers',
    author: 'Anthropic / MCP',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@modelcontextprotocol/server-memory'],
    },
  },
  {
    id: 'sequential-thinking',
    name: 'sequential-thinking',
    description: '结构化分步推理与问题拆解 MCP Server',
    category: 'mcp',
    source: 'modelcontextprotocol/servers',
    repository: 'https://github.com/modelcontextprotocol/servers',
    author: 'Anthropic / MCP',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@modelcontextprotocol/server-sequential-thinking'],
    },
  },
  {
    id: 'fetch',
    name: 'fetch',
    description: '网页抓取与 Markdown 转换 MCP Server (uvx mcp-server-fetch)',
    category: 'mcp',
    source: 'modelcontextprotocol/servers',
    repository: 'https://github.com/modelcontextprotocol/servers',
    author: 'Anthropic / MCP',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'uvx',
      args: ['mcp-server-fetch'],
    },
  },
  {
    id: 'playwright',
    name: 'playwright',
    description: 'Microsoft 官方浏览器自动化与端到端测试 MCP Server',
    category: 'mcp',
    source: 'microsoft/playwright-mcp',
    repository: 'https://github.com/microsoft/playwright-mcp',
    author: 'Microsoft',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@playwright/mcp@latest'],
    },
  },
  {
    id: 'chrome-devtools',
    name: 'chrome-devtools',
    description: 'Chrome DevTools 调试、性能分析与页面检查 MCP Server',
    category: 'mcp',
    source: 'ChromeDevTools/chrome-devtools-mcp',
    repository: 'https://github.com/ChromeDevTools/chrome-devtools-mcp',
    author: 'ChromeDevTools',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', 'chrome-devtools-mcp@latest'],
    },
  },
  {
    id: 'context7',
    name: 'context7',
    description: 'Upstash 开源最新库文档实时检索 MCP Server',
    category: 'mcp',
    source: 'upstash/context7',
    repository: 'https://github.com/upstash/context7',
    author: 'Upstash',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@upstash/context7-mcp@latest'],
    },
  },
  {
    id: 'github',
    name: 'github',
    description: 'GitHub 官方 MCP Server（需配置 GITHUB_PERSONAL_ACCESS_TOKEN）',
    category: 'mcp',
    source: 'github/github-mcp-server',
    repository: 'https://github.com/github/github-mcp-server',
    author: 'GitHub',
    installed: false,
    mcpSpec: {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@modelcontextprotocol/server-github'],
      env: { GITHUB_PERSONAL_ACCESS_TOKEN: '' },
    },
  },
];

const CURATED_PLUGINS_BY_AGENT: Record<string, CatalogExtensionItem[]> = {
  'claude-code': [
    {
      id: 'code-review',
      name: 'code-review',
      description: 'Claude Code 官方 PR 与代码审查插件',
      category: 'plugin',
      source: 'claude-plugins-official',
      repository: 'https://github.com/anthropics/claude-plugins-official',
      author: 'Anthropic',
      installed: false,
      pluginSpec: 'code-review@claude-plugins-official',
    },
    {
      id: 'security-guidance',
      name: 'security-guidance',
      description: '编码安全检查与漏洞防护提示插件',
      category: 'plugin',
      source: 'claude-plugins-official',
      repository: 'https://github.com/anthropics/claude-plugins-official',
      author: 'Anthropic',
      installed: false,
      pluginSpec: 'security-guidance@claude-plugins-official',
    },
    {
      id: 'frontend-design',
      name: 'frontend-design',
      description: '前端界面设计与美学增强插件',
      category: 'plugin',
      source: 'claude-plugins-official',
      repository: 'https://github.com/anthropics/claude-plugins-official',
      author: 'Anthropic',
      installed: false,
      pluginSpec: 'frontend-design@claude-plugins-official',
    },
    {
      id: 'pr-review-toolkit',
      name: 'pr-review-toolkit',
      description: '多维度 PR 自动化审查工具集插件',
      category: 'plugin',
      source: 'claude-plugins-official',
      repository: 'https://github.com/anthropics/claude-plugins-official',
      author: 'Anthropic',
      installed: false,
      pluginSpec: 'pr-review-toolkit@claude-plugins-official',
    },
    {
      id: 'typescript-lsp',
      name: 'typescript-lsp',
      description: 'TypeScript / JavaScript 语言服务器集成插件',
      category: 'plugin',
      source: 'claude-plugins-official',
      repository: 'https://github.com/anthropics/claude-plugins-official',
      author: 'Anthropic',
      installed: false,
      pluginSpec: 'typescript-lsp@claude-plugins-official',
    },
    {
      id: 'pyright-lsp',
      name: 'pyright-lsp',
      description: 'Python Pyright 类型检查与语言服务器插件',
      category: 'plugin',
      source: 'claude-plugins-official',
      repository: 'https://github.com/anthropics/claude-plugins-official',
      author: 'Anthropic',
      installed: false,
      pluginSpec: 'pyright-lsp@claude-plugins-official',
    },
  ],
  opencode: [
    {
      id: 'opencode-browser',
      name: 'opencode-browser',
      description: 'OpenCode 浏览器自动化与页面交互插件',
      category: 'plugin',
      source: 'npm',
      author: 'OpenCode Community',
      installed: false,
      pluginSpec: 'opencode-browser',
    },
    {
      id: 'opencode-helicone-session',
      name: 'opencode-helicone-session',
      description: 'OpenCode 会话观测与 Helicone 追踪插件',
      category: 'plugin',
      source: 'npm',
      author: 'OpenCode Community',
      installed: false,
      pluginSpec: 'opencode-helicone-session',
    },
  ],
  pi: [
    {
      id: 'pi-mcp-adapter',
      name: 'pi-mcp-adapter',
      description: 'Pi 官方生态 MCP 代理与懒加载适配器扩展',
      category: 'plugin',
      source: 'npm',
      repository: 'https://github.com/nicobailon/pi-mcp-adapter',
      author: 'Pi Community',
      installed: false,
      pluginSpec: 'npm:pi-mcp-adapter',
    },
  ],
  antigravity: [],
  cursor: [],
  codex: [],
};

// ============================================================================
// 3. Low-level File, JSON/JSONC, TOML & GitHub Helpers
// ============================================================================

function ensureDir(dirPath: string): void {
  if (!fs.existsSync(dirPath)) {
    fs.mkdirSync(dirPath, { recursive: true });
  }
}

function readTextSafe(filePath: string): string | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    return fs.readFileSync(filePath, 'utf8');
  } catch {
    return null;
  }
}

function stripJsonComments(raw: string): string {
  let out = '';
  let inString = false;
  let escaped = false;
  let inLineComment = false;
  let inBlockComment = false;

  for (let i = 0; i < raw.length; i++) {
    const ch = raw[i];
    const next = raw[i + 1];

    if (inLineComment) {
      if (ch === '\n') {
        inLineComment = false;
        out += ch;
      }
      continue;
    }
    if (inBlockComment) {
      if (ch === '*' && next === '/') {
        inBlockComment = false;
        i++;
      }
      continue;
    }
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
      inLineComment = true;
      i++;
      continue;
    }
    if (ch === '/' && next === '*') {
      inBlockComment = true;
      i++;
      continue;
    }
    out += ch;
  }
  return out;
}

function readJsonRecord(filePath: string): Record<string, any> {
  const raw = readTextSafe(filePath);
  if (!raw || !raw.trim()) return {};
  try {
    const parsed = JSON.parse(stripJsonComments(raw));
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

function writeJsonRecord(filePath: string, data: Record<string, any>): void {
  ensureDir(path.dirname(filePath));
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2) + '\n', 'utf8');
}

export function sanitizeExtensionId(raw: string): string {
  const cleaned = raw
    .trim()
    .replace(/[^A-Za-z0-9._-]+/g, '-')
    .replace(/^-+|-+$/g, '');
  return cleaned || 'custom-extension';
}

function escapeTomlKey(key: string): string {
  return /^[A-Za-z0-9_-]+$/.test(key) ? key : `"${key.replace(/"/g, '\\"')}"`;
}

function escapeTomlString(value: string): string {
  return `"${value.replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, '\\n')}"`;
}

/**
 * Upserts or removes `[mcp_servers.<id>]` (and `[mcp_servers.<id>.env]`) in Codex `config.toml`
 * while preserving all other TOML sections and comments.
 */
export function updateCodexTomlMcp(
  tomlContent: string,
  id: string,
  spec: InstallableMcpSpec | null
): string {
  const lines = tomlContent ? tomlContent.split(/\r?\n/) : [];
  const filtered: string[] = [];
  const targetEscaped = id.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const sectionRe = new RegExp(`^\\[+mcp_servers\\.(?:"${targetEscaped}"|${targetEscaped})(?:\\.[^\\]]+)?\\]+$`);

  let skipping = false;
  for (const line of lines) {
    const trimmed = line.trim();
    if (/^\[+[^\]]+\]+$/.test(trimmed)) {
      skipping = sectionRe.test(trimmed);
    }
    if (!skipping) {
      filtered.push(line);
    }
  }

  while (filtered.length > 0 && filtered[filtered.length - 1].trim() === '') {
    filtered.pop();
  }

  if (spec) {
    if (filtered.length > 0) filtered.push('');
    const key = escapeTomlKey(id);
    filtered.push(`[mcp_servers.${key}]`);
    if (spec.transport === 'stdio' && spec.command) {
      filtered.push(`command = ${escapeTomlString(spec.command)}`);
      const args = Array.isArray(spec.args) ? spec.args : [];
      filtered.push(`args = [${args.map((a) => escapeTomlString(a)).join(', ')}]`);
      filtered.push('enabled = true');
      if (spec.env && Object.keys(spec.env).length > 0) {
        filtered.push('');
        filtered.push(`[mcp_servers.${key}.env]`);
        for (const [envKey, envVal] of Object.entries(spec.env)) {
          filtered.push(`${escapeTomlKey(envKey)} = ${escapeTomlString(envVal)}`);
        }
      }
    } else if (spec.url) {
      filtered.push(`url = ${escapeTomlString(spec.url)}`);
      if (spec.bearerTokenEnvVar) {
        filtered.push(`bearer_token_env_var = ${escapeTomlString(spec.bearerTokenEnvVar)}`);
      }
      filtered.push('enabled = true');
    }
  }

  return filtered.length > 0 ? filtered.join('\n') + '\n' : '';
}

async function fetchJsonWithTimeout<T>(url: string, timeoutMs = 4000): Promise<T | null> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      signal: controller.signal,
      headers: {
        Accept: 'application/json',
        'User-Agent': 'mochi-gateway/2.0',
      },
    });
    if (!res.ok) return null;
    return (await res.json()) as T;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function fetchTextWithTimeout(url: string, timeoutMs = 6000): Promise<string | null> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      signal: controller.signal,
      headers: {
        'User-Agent': 'mochi-gateway/2.0',
      },
    });
    if (!res.ok) return null;
    return await res.text();
  } catch {
    return null;
  }
}

// ============================================================================
// 4. Live Open-Source Registry Queries (MCP Registry & Skills)
// ============================================================================

interface McpRegistryServerResponse {
  servers?: Array<{
    server?: {
      name?: string;
      title?: string;
      description?: string;
      websiteUrl?: string;
      icons?: Array<{ src?: string }>;
      repository?: { url?: string };
      packages?: Array<{
        registryType?: string;
        identifier?: string;
        runtimeHint?: string;
        packageArguments?: Array<{ name?: string; value?: string; default?: string }>;
        environmentVariables?: Array<{ name?: string }>;
      }>;
      remotes?: Array<{
        type?: string;
        url?: string;
      }>;
    };
  }>;
  metadata?: {
    nextCursor?: string;
  };
}

function parseMcpRegistryItem(entry: NonNullable<McpRegistryServerResponse['servers']>[number]): CatalogExtensionItem | null {
  const srv = entry?.server;
  if (!srv?.name) return null;

  const rawTail = srv.name.includes('/') ? srv.name.split('/').pop() || srv.name : srv.name;
  const isGenericTail = /^(mcp|server|index|api)$/i.test(rawTail);
  const displayName = srv.title?.trim() || (isGenericTail ? srv.name : rawTail);
  const id = sanitizeExtensionId(isGenericTail ? srv.name : rawTail);
  let mcpSpec: InstallableMcpSpec | undefined;

  const pkg = srv.packages?.[0];
  if (pkg?.identifier) {
    const env: Record<string, string> = {};
    for (const v of pkg.environmentVariables || []) {
      if (v.name) env[v.name] = '';
    }
    const envObj = Object.keys(env).length > 0 ? env : undefined;

    if (pkg.registryType === 'npm') {
      mcpSpec = {
        transport: 'stdio',
        command: 'npx',
        args: ['-y', pkg.identifier],
        env: envObj,
      };
    } else if (pkg.registryType === 'pypi') {
      mcpSpec = {
        transport: 'stdio',
        command: 'uvx',
        args: [pkg.identifier],
        env: envObj,
      };
    } else if (pkg.registryType === 'oci' || pkg.registryType === 'docker') {
      mcpSpec = {
        transport: 'stdio',
        command: 'docker',
        args: ['run', '-i', '--rm', pkg.identifier],
        env: envObj,
      };
    }
  }

  if (!mcpSpec && srv.remotes?.[0]?.url) {
    const remote = srv.remotes[0];
    mcpSpec = {
      transport: remote.type === 'sse' ? 'sse' : 'http',
      url: remote.url,
    };
  }

  if (!mcpSpec) return null;

  const ghOwnerMatch = srv.repository?.url?.match(/github\.com\/([A-Za-z0-9_.-]+)/i);
  const inferredAuthor = ghOwnerMatch?.[1] || (srv.name.includes('/') ? srv.name.split('/')[0] : undefined);

  return {
    id,
    name: displayName,
    description: srv.description || srv.name,
    category: 'mcp',
    source: 'registry.modelcontextprotocol.io',
    repository: srv.repository?.url,
    homepage: srv.websiteUrl,
    author: inferredAuthor,
    iconUrl: resolveExtensionIconUrl({
      explicitIcon: srv.icons?.[0]?.src,
      repository: srv.repository?.url,
      homepage: srv.websiteUrl,
      remoteUrl: srv.remotes?.[0]?.url,
      fallbackOwner: ghOwnerMatch?.[1],
    }),
    installed: false,
    mcpSpec,
  };
}

// ============================================================================
// 4. Live Network-Wide Registry Queries (skills.sh, MCP Registry, npm, GitHub)
// ============================================================================

interface LiveCacheEntry<T> {
  expiresAt: number;
  data: T;
}

const LIVE_CACHE = new Map<string, LiveCacheEntry<CatalogExtensionItem[]>>();
const LIVE_CACHE_TTL_MS = 5 * 60 * 1000;
const SKILL_DESC_CACHE = new Map<string, string>();
const WELL_KNOWN_DOMAIN_FETCHED = new Set<string>();

const MULTILINGUAL_SEARCH_RULES: Array<[RegExp, string[]]> = [
  [/飞书|lark/i, ['lark', 'feishu']],
  [/浏览器|网页|ブラウザ|브라우저/i, ['browser', 'playwright', 'puppeteer']],
  [/前端|界面|页面|设计|ui|ux|デザイン/i, ['frontend', 'design', 'ui', 'react']],
  [/数据库|sql|mysql|postgres|sqlite|redis|mongo|データベース/i, ['database', 'sql', 'postgres', 'sqlite']],
  [/文档|pdf|word|markdown|docs|ドキュメント/i, ['docs', 'pdf', 'markdown', 'documentation']],
  [/表格|电子表格|多维表格|excel|sheets/i, ['sheets', 'excel', 'base']],
  [/云盘|网盘|云空间|存储|drive/i, ['drive', 'storage']],
  [/消息|聊天|群聊|即时通讯|slack|discord/i, ['im', 'chat', 'slack', 'discord']],
  [/日历|日程|会议|calendar/i, ['calendar', 'meeting']],
  [/任务|待办|项目管理|task|todo|jira/i, ['task', 'todo', 'linear', 'jira']],
  [/审批/i, ['approval', 'lark']],
  [/知识库|笔记|wiki|notion|obsidian/i, ['wiki', 'notion', 'obsidian', 'notes']],
  [/代码审查|代码评审|评审|review/i, ['code-review', 'review', 'pr']],
  [/测试|单元测试|端到端|e2e|テスト/i, ['test', 'testing', 'playwright', 'e2e']],
  [/调试|控制台|性能|devtools|debug/i, ['debug', 'devtools', 'chrome', 'performance']],
  [/安全|漏洞|审计|权限|security/i, ['security', 'audit', 'auth']],
  [/自动化|工作流|workflow|automation/i, ['automation', 'workflow']],
  [/爬虫|抓取|采集|fetch|scrape|crawl/i, ['fetch', 'scrape', 'crawl']],
  [/搜索|检索|联网|search|検索|검색/i, ['search', 'web', 'context7']],
  [/记忆|上下文|知识图谱|memory/i, ['memory', 'knowledge']],
  [/文件|目录|读写|filesystem|file/i, ['filesystem', 'file']],
  [/终端|命令行|shell|cli|terminal/i, ['terminal', 'shell', 'cli']],
  [/邮件|邮箱|email|mail/i, ['email', 'gmail', 'mail']],
  [/视频|剪辑|音视频|video|ffmpeg/i, ['video', 'ffmpeg', 'media']],
  [/图片|图像|视觉|绘图|图表|image|figma|mermaid/i, ['image', 'figma', 'diagram', 'mermaid']],
  [/思维|推理|思考|规划|thinking|plan/i, ['thinking', 'reasoning', 'plan']],
  [/翻译|多语言|translate/i, ['translate', 'i18n']],
  [/部署|云|cloudflare|vercel|docker|容器/i, ['deploy', 'vercel', 'cloudflare', 'docker']],
  [/监控|日志|追踪|monitor|sentry/i, ['monitor', 'sentry', 'observability']],
  [/支付|stripe/i, ['stripe', 'payment']],
  [/地图|位置|map/i, ['map', 'google-maps']],
  [/天气|weather/i, ['weather']],
  [/创建|构建|脚手架|生成器|creator|builder/i, ['creator', 'builder', 'scaffold']],
];

interface ExpandedSearchQuery {
  rawLower: string;
  registryQuery: string;
  matchTokens: string[];
}

function expandMultilingualSearch(rawQuery: string): ExpandedSearchQuery {
  const trimmed = rawQuery.trim();
  const rawLower = trimmed.toLowerCase();
  if (!trimmed) {
    return { rawLower: '', registryQuery: '', matchTokens: [] };
  }

  const asciiWords = trimmed
    .match(/[A-Za-z0-9._-]+/g)
    ?.map((w) => w.toLowerCase())
    .filter((w) => w.length > 0) || [];

  const expanded: string[] = [];
  const seen = new Set<string>(asciiWords);

  for (const [pattern, terms] of MULTILINGUAL_SEARCH_RULES) {
    if (pattern.test(trimmed)) {
      for (const t of terms) {
        if (!seen.has(t)) {
          seen.add(t);
          expanded.push(t);
        }
      }
    }
  }

  const hasNonAscii = /[^\x00-\x7F]/.test(trimmed);
  let registryQuery = trimmed;
  if (hasNonAscii && (asciiWords.length > 0 || expanded.length > 0)) {
    // Upstream registries (skills.sh, npm, MCP Registry, GitHub) index in English;
    // send concise English keywords while preserving original query for local CJK matching.
    registryQuery = [...asciiWords, ...expanded].slice(0, 3).join(' ');
  }

  const matchTokens = Array.from(new Set([rawLower, ...asciiWords, ...expanded].filter(Boolean)));
  return { rawLower, registryQuery, matchTokens };
}

function isDomainSource(sourceRepo: string): boolean {
  return !sourceRepo.includes('/') && sourceRepo.includes('.');
}

async function fetchWellKnownSkillsDomain(domain: string): Promise<void> {
  const cleanDomain = domain.trim().toLowerCase();
  if (!cleanDomain || WELL_KNOWN_DOMAIN_FETCHED.has(cleanDomain)) return;
  WELL_KNOWN_DOMAIN_FETCHED.add(cleanDomain);
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3000);
  try {
    const res = await fetch(`https://${cleanDomain}/.well-known/skills/index.json`, {
      signal: controller.signal,
      headers: { Accept: 'application/json' },
    });
    if (!res.ok) return;
    const data = (await res.json()) as { skills?: Array<{ name?: string; description?: string }> };
    for (const s of data.skills || []) {
      const name = (s.name || '').trim().toLowerCase();
      const desc = (s.description || '').trim();
      if (name && desc) {
        SKILL_DESC_CACHE.set(`${cleanDomain}/${name}`, desc);
      }
    }
  } catch {
    // ignore network error for domain well-known index
  } finally {
    clearTimeout(timer);
  }
}

function decodeHtmlEntities(input: string): string {
  return input
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&#x27;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .trim();
}

async function fetchSkillsShDescription(sourceRepo: string, skillId: string): Promise<string | null> {
  const key = `${sourceRepo.toLowerCase()}/${skillId.toLowerCase()}`;
  const cached = SKILL_DESC_CACHE.get(key);
  if (cached !== undefined) {
    return cached || null;
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 2500);
  try {
    const res = await fetch(`https://www.skills.sh/${sourceRepo}/${encodeURIComponent(skillId)}`, {
      signal: controller.signal,
      headers: { Accept: 'text/html' },
    });
    if (!res.ok) {
      SKILL_DESC_CACHE.set(key, '');
      return null;
    }
    const html = await res.text();
    const match =
      html.match(/<meta\s+name=["']description["']\s+content=["']([^"']+)["']/i) ??
      html.match(/<meta\s+content=["']([^"']+)["']\s+name=["']description["']/i) ??
      html.match(/<meta\s+property=["']og:description["']\s+content=["']([^"']+)["']/i);
    const raw = match?.[1] ? decodeHtmlEntities(match[1]) : '';
    const isGeneric =
      !raw ||
      raw.length < 6 ||
      /^discover and install/i.test(raw) ||
      raw.toLowerCase() === skillId.toLowerCase();
    const finalDesc = isGeneric ? '' : raw;
    SKILL_DESC_CACHE.set(key, finalDesc);
    return finalDesc || null;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function enrichSkillsShDescriptions(items: CatalogExtensionItem[]): Promise<void> {
  // 1. Batch-fetch any domain-hosted .well-known/skills/index.json (e.g., open.feishu.cn)
  const domains = new Set<string>();
  for (const item of items) {
    if (item.category !== 'skill' || !item.skillSource || !item.source.startsWith('skills.sh · ')) continue;
    const atIdx = item.skillSource.indexOf('@');
    if (atIdx <= 0) continue;
    const sourceRepo = item.skillSource.slice(0, atIdx);
    if (isDomainSource(sourceRepo)) {
      domains.add(sourceRepo);
    }
  }
  if (domains.size > 0) {
    await Promise.allSettled([...domains].map((d) => fetchWellKnownSkillsDomain(d)));
  }

  // 2. Apply cached descriptions & collect remaining repo-hosted skills
  const targets: Array<{ item: CatalogExtensionItem; sourceRepo: string; skillId: string }> = [];
  for (const item of items) {
    if (item.category !== 'skill' || !item.skillSource || !item.source.startsWith('skills.sh · ')) {
      continue;
    }
    const atIdx = item.skillSource.indexOf('@');
    if (atIdx <= 0) continue;
    const sourceRepo = item.skillSource.slice(0, atIdx);
    const skillId = item.skillSource.slice(atIdx + 1);
    const cacheKey = `${sourceRepo.toLowerCase()}/${skillId.toLowerCase()}`;
    const cached = SKILL_DESC_CACHE.get(cacheKey);
    if (cached) {
      item.description = cached;
    } else if (cached === undefined && !isDomainSource(sourceRepo)) {
      targets.push({ item, sourceRepo, skillId });
    }
  }

  const immediate = targets.slice(0, 36);
  for (let i = 0; i < immediate.length; i += 9) {
    const chunk = immediate.slice(i, i + 9);
    await Promise.allSettled(
      chunk.map(async ({ item, sourceRepo, skillId }) => {
        const desc = await fetchSkillsShDescription(sourceRepo, skillId);
        if (desc) {
          item.description = desc;
        }
      })
    );
  }

  const background = targets.slice(36, 72);
  if (background.length > 0) {
    void (async () => {
      for (let i = 0; i < background.length; i += 6) {
        const chunk = background.slice(i, i + 6);
        await Promise.allSettled(
          chunk.map(({ item, sourceRepo, skillId }) =>
            fetchSkillsShDescription(sourceRepo, skillId).then((desc) => {
              if (desc) item.description = desc;
            })
          )
        );
      }
    })();
  }
}

function getCachedLive(key: string): CatalogExtensionItem[] | null {
  const entry = LIVE_CACHE.get(key);
  if (entry && entry.expiresAt > Date.now()) {
    return entry.data;
  }
  return null;
}

function setCachedLive(key: string, data: CatalogExtensionItem[]): void {
  if (data.length > 0) {
    LIVE_CACHE.set(key, { expiresAt: Date.now() + LIVE_CACHE_TTL_MS, data });
  }
}

function githubAvatarFromRepoOrUrl(repoOrUrl?: string): string | undefined {
  if (!repoOrUrl) return undefined;
  const ghMatch = repoOrUrl.match(/github\.com\/([A-Za-z0-9_.-]+)/i);
  if (ghMatch?.[1]) {
    return `https://github.com/${ghMatch[1]}.png?size=64`;
  }
  const ownerRepo = repoOrUrl.match(/^([A-Za-z0-9_.-]+)\/[A-Za-z0-9_.-]+$/);
  if (ownerRepo?.[1]) {
    return `https://github.com/${ownerRepo[1]}.png?size=64`;
  }
  return undefined;
}

function faviconFromUrl(rawUrl?: string): string | undefined {
  if (!rawUrl) return undefined;
  try {
    const parsed = new URL(rawUrl);
    if (parsed.hostname && !parsed.hostname.includes('localhost')) {
      return `https://www.google.com/s2/favicons?domain=${encodeURIComponent(parsed.hostname)}&sz=64`;
    }
  } catch {
    // ignore
  }
  return undefined;
}

function resolveExtensionIconUrl(opts: {
  explicitIcon?: string;
  repository?: string;
  homepage?: string;
  remoteUrl?: string;
  fallbackOwner?: string;
}): string | undefined {
  if (opts.explicitIcon && /^https?:\/\//i.test(opts.explicitIcon)) {
    return opts.explicitIcon;
  }
  return (
    githubAvatarFromRepoOrUrl(opts.repository) ||
    githubAvatarFromRepoOrUrl(opts.homepage) ||
    faviconFromUrl(opts.homepage) ||
    faviconFromUrl(opts.remoteUrl) ||
    (opts.fallbackOwner ? `https://github.com/${opts.fallbackOwner}.png?size=64` : undefined)
  );
}

interface SkillsShSearchResponse {
  skills?: Array<{
    id?: string;
    source?: string;
    skillId?: string;
    name?: string;
    installs?: number;
  }>;
  total?: number;
  hasMore?: boolean;
  page?: number;
}

interface GitHubRepoSearchResponse {
  items?: Array<{
    full_name?: string;
    name?: string;
    description?: string;
    html_url?: string;
    stargazers_count?: number;
    owner?: { login?: string };
  }>;
}

interface NpmSearchResponse {
  objects?: Array<{
    package?: {
      name?: string;
      description?: string;
      version?: string;
      links?: { homepage?: string; repository?: string; npm?: string };
      publisher?: { username?: string };
    };
  }>;
}

interface ClaudeMarketplaceResponse {
  plugins?: Array<{
    name?: string;
    description?: string;
    category?: string;
    homepage?: string;
    source?: { url?: string } | string;
    author?: { name?: string };
  }>;
}

async function queryLiveSkillsRegistry(
  query: string,
  page = 0
): Promise<{ items: CatalogExtensionItem[]; nextSkillPage?: number; totalSkills?: number }> {
  const cleanQ = query.trim();
  const cacheKey = `skills:${cleanQ.toLowerCase() || '__all__'}:${page}`;
  const cached = LIVE_CACHE.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) {
    return {
      items: cached.data,
      nextSkillPage: (cached as any).nextSkillPage,
      totalSkills: (cached as any).totalSkills,
    };
  }

  const results: CatalogExtensionItem[] = [];
  const seen = new Set<string>();
  let nextSkillPage: number | undefined;
  let totalSkills: number | undefined;

  if (!cleanQ) {
    // Parallel batch of 5 pages (5 x 200 = 1,000 skills per batch) from skills.sh global leaderboard
    const batchPages = [page, page + 1, page + 2, page + 3, page + 4];
    const responses = await Promise.all(
      batchPages.map((p) =>
        fetchJsonWithTimeout<SkillsShSearchResponse>(
          `https://skills.sh/api/skills/all-time/${p}`,
          10000
        )
      )
    );
    let anyHasMore = false;
    for (const data of responses) {
      if (!data) continue;
      if (typeof data.total === 'number') totalSkills = data.total;
      if (data.hasMore) anyHasMore = true;
      for (const s of data.skills || []) {
        const skillName = (s.name || s.skillId || '').trim();
        const sourceRepo = (s.source || '').trim();
        if (!skillName || !sourceRepo) continue;
        const id = sanitizeExtensionId(skillName);
        const key = `${sourceRepo.toLowerCase()}:${id.toLowerCase()}`;
        if (seen.has(key)) continue;
        seen.add(key);
        const domainHost = isDomainSource(sourceRepo);
        const owner = domainHost ? sourceRepo : sourceRepo.split('/')[0];
        const installsLabel =
          typeof s.installs === 'number' && s.installs > 0
            ? ` · ${s.installs.toLocaleString()} 安装`
            : '';
        results.push({
          id,
          name: skillName,
          description: `skills.sh · ${sourceRepo}${installsLabel}`,
          category: 'skill',
          source: `skills.sh · ${sourceRepo}`,
          repository: domainHost ? undefined : `https://github.com/${sourceRepo}`,
          homepage: domainHost ? `https://${sourceRepo}` : undefined,
          author: owner,
          iconUrl: domainHost
            ? resolveExtensionIconUrl({ homepage: `https://${sourceRepo}` })
            : resolveExtensionIconUrl({ repository: sourceRepo, fallbackOwner: owner }),
          installed: false,
          skillSource: `${sourceRepo}@${s.skillId || skillName}`,
        });
      }
    }
    if (anyHasMore) nextSkillPage = page + batchPages.length;
  } else {
    const [shData, ghData] = await Promise.all([
      fetchJsonWithTimeout<SkillsShSearchResponse>(
        `https://skills.sh/api/search?q=${encodeURIComponent(cleanQ)}&limit=50`,
        4500
      ),
      fetchJsonWithTimeout<GitHubRepoSearchResponse>(
        `https://api.github.com/search/repositories?q=${encodeURIComponent(
          `${cleanQ} SKILL.md`
        )}&sort=stars&per_page=30`,
        4500
      ),
    ]);

    for (const s of shData?.skills || []) {
      const skillName = (s.name || s.skillId || '').trim();
      const sourceRepo = (s.source || '').trim();
      if (!skillName || !sourceRepo) continue;
      const id = sanitizeExtensionId(skillName);
      const key = `${sourceRepo.toLowerCase()}:${id.toLowerCase()}`;
      if (seen.has(key)) continue;
      seen.add(key);
      const domainHost = isDomainSource(sourceRepo);
      const owner = domainHost ? sourceRepo : sourceRepo.split('/')[0];
      const installsLabel =
        typeof s.installs === 'number' && s.installs > 0
          ? ` · ${s.installs.toLocaleString()} 安装`
          : '';
      results.push({
        id,
        name: skillName,
        description: `skills.sh · ${sourceRepo}${installsLabel}`,
        category: 'skill',
        source: `skills.sh · ${sourceRepo}`,
        repository: domainHost ? undefined : `https://github.com/${sourceRepo}`,
        homepage: domainHost ? `https://${sourceRepo}` : undefined,
        author: owner,
        iconUrl: domainHost
          ? resolveExtensionIconUrl({ homepage: `https://${sourceRepo}` })
          : resolveExtensionIconUrl({ repository: sourceRepo, fallbackOwner: owner }),
        installed: false,
        skillSource: `${sourceRepo}@${s.skillId || skillName}`,
      });
    }

    for (const repo of ghData?.items || []) {
      if (!repo.full_name || !repo.name) continue;
      const id = sanitizeExtensionId(repo.name);
      const key = `gh:${repo.full_name.toLowerCase()}`;
      if (seen.has(key)) continue;
      seen.add(key);
      results.push({
        id,
        name: repo.name,
        description: repo.description || `GitHub ${repo.full_name}`,
        category: 'skill',
        source: `github · ${repo.full_name}`,
        repository: repo.html_url,
        author: repo.owner?.login,
        iconUrl: resolveExtensionIconUrl({ repository: repo.html_url, fallbackOwner: repo.owner?.login }),
        installed: false,
        skillSource: repo.full_name,
      });
    }
  }

  if (results.length > 0) {
    await enrichSkillsShDescriptions(results);
    LIVE_CACHE.set(cacheKey, {
      expiresAt: Date.now() + LIVE_CACHE_TTL_MS,
      data: results,
      ...(nextSkillPage !== undefined ? { nextSkillPage } : {}),
      ...(totalSkills !== undefined ? { totalSkills } : {}),
    } as any);
  }
  return { items: results, nextSkillPage, totalSkills };
}

async function queryLiveMcpRegistry(
  query: string,
  cursor?: string
): Promise<{ items: CatalogExtensionItem[]; nextCursor?: string }> {
  const q = query.trim();
  const cleanCursor = cursor?.trim() || '';
  const cacheKey = `mcp:${q.toLowerCase()}:${cleanCursor}`;
  const cached = LIVE_CACHE.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) {
    return { items: cached.data, nextCursor: (cached as any).nextCursor };
  }

  const params = new URLSearchParams({ limit: '100' });
  if (q) {
    params.set('q', q);
  }
  if (cleanCursor) {
    params.set('cursor', cleanCursor);
  }
  const url = `https://registry.modelcontextprotocol.io/v0.1/servers?${params.toString()}`;
  const npmOffsets = !cleanCursor ? [0, 250, 500, 750] : [];
  const npmSearchText = q ? `${q} mcp` : 'mcp-server';

  const [data, ...npmPages] = await Promise.all([
    fetchJsonWithTimeout<McpRegistryServerResponse>(url, 10000),
    ...npmOffsets.map((offset) =>
      fetchJsonWithTimeout<NpmSearchResponse>(
        `https://registry.npmjs.org/-/v1/search?text=${encodeURIComponent(
          npmSearchText
        )}&size=250&from=${offset}`,
        10000
      )
    ),
  ]);

  const results: CatalogExtensionItem[] = [];
  const seen = new Set<string>();
  for (const entry of data?.servers || []) {
    const parsed = parseMcpRegistryItem(entry);
    if (!parsed) continue;
    const key = parsed.id.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    results.push(parsed);
  }

  for (const npmData of npmPages) {
    for (const obj of npmData?.objects || []) {
      const pkg = obj.package;
      if (!pkg?.name) continue;
      const mcpRelevant =
        /mcp/i.test(pkg.name) ||
        /model.?context.?protocol|\bmcp\b/i.test(pkg.description || '');
      if (!mcpRelevant) continue;
      const id = sanitizeExtensionId(pkg.name);
      if (seen.has(id.toLowerCase())) continue;
      seen.add(id.toLowerCase());
      results.push({
        id,
        name: pkg.name,
        description: pkg.description || `npm MCP package (${pkg.version || 'latest'})`,
        category: 'mcp',
        source: 'registry.npmjs.org',
        repository: pkg.links?.repository || pkg.links?.npm,
        homepage: pkg.links?.homepage,
        author: pkg.publisher?.username,
        iconUrl: resolveExtensionIconUrl({
          repository: pkg.links?.repository,
          homepage: pkg.links?.homepage,
          fallbackOwner: pkg.name.startsWith('@') ? pkg.name.slice(1).split('/')[0] : undefined,
        }),
        installed: false,
        mcpSpec: {
          transport: 'stdio',
          command: 'npx',
          args: ['-y', pkg.name],
        },
      });
    }
  }

  const nextCursor = data?.metadata?.nextCursor;
  if (results.length > 0) {
    LIVE_CACHE.set(cacheKey, {
      expiresAt: Date.now() + LIVE_CACHE_TTL_MS,
      data: results,
      ...(nextCursor ? { nextCursor } : {}),
    } as any);
  }
  return { items: results, nextCursor };
}

async function queryLivePluginsForAgent(
  agentId: string,
  query: string,
  page = 0
): Promise<{ items: CatalogExtensionItem[]; nextPluginPage?: number }> {
  const q = query.trim().toLowerCase();
  const cacheKey = `plugin:${agentId}:${q}:${page}`;
  const cached = LIVE_CACHE.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) {
    return { items: cached.data, nextPluginPage: (cached as any).nextPluginPage };
  }

  const results: CatalogExtensionItem[] = [];
  const seen = new Set<string>();

  if (agentId === 'claude-code') {
    const mktCacheKey = 'plugin:claude-marketplace-all';
    let allPlugins = getCachedLive(mktCacheKey);
    if (!allPlugins) {
      const mktUrl =
        'https://raw.githubusercontent.com/anthropics/claude-plugins-official/main/.claude-plugin/marketplace.json';
      const data = await fetchJsonWithTimeout<ClaudeMarketplaceResponse>(mktUrl, 10000);
      allPlugins = [];
      for (const p of data?.plugins || []) {
        if (!p.name) continue;
        const srcUrl = typeof p.source === 'object' ? p.source?.url : undefined;
        allPlugins.push({
          id: sanitizeExtensionId(p.name),
          name: p.name,
          description: p.description || 'Claude Code 官方市场插件',
          category: 'plugin',
          source: 'claude-plugins-official',
          repository: srcUrl || 'https://github.com/anthropics/claude-plugins-official',
          homepage: p.homepage,
          author: p.author?.name || 'Anthropic',
          iconUrl: resolveExtensionIconUrl({
            repository: srcUrl,
            homepage: p.homepage,
            fallbackOwner: 'anthropics',
          }),
          installed: false,
          pluginSpec: `${p.name}@claude-plugins-official`,
        });
      }
      setCachedLive(mktCacheKey, allPlugins);
    }
    const filtered = q
      ? allPlugins.filter(
          (p) =>
            p.name.toLowerCase().includes(q) ||
            p.description.toLowerCase().includes(q) ||
            (p.author || '').toLowerCase().includes(q)
        )
      : allPlugins;

    const officialSlice = page === 0 ? filtered : [];

    // Pull community Claude Code plugins from GitHub (3 pages x 100 = up to 300 per batch)
    const ghQuery = q ? `"claude-code" plugin ${q}` : '("claude-code" plugin OR "claude-plugin")';
    const ghStartPage = page * 3 + 1;
    const ghPages = await Promise.all(
      [ghStartPage, ghStartPage + 1, ghStartPage + 2].map((ghP) =>
        fetchJsonWithTimeout<GitHubRepoSearchResponse>(
          `https://api.github.com/search/repositories?q=${encodeURIComponent(
            ghQuery
          )}&sort=stars&per_page=100&page=${ghP}`,
          8000
        )
      )
    );

    for (const item of officialSlice) {
      if (seen.has(item.id.toLowerCase())) continue;
      seen.add(item.id.toLowerCase());
      results.push(item);
    }
    let hasMoreGh = false;
    for (const ghData of ghPages) {
      if ((ghData?.items?.length || 0) >= 100) hasMoreGh = true;
      for (const repo of ghData?.items || []) {
        if (!repo.full_name || !repo.name) continue;
        const repoText = `${repo.full_name} ${repo.description || ''}`.toLowerCase();
        if (!repoText.includes('claude')) continue;
        const id = sanitizeExtensionId(repo.name);
        if (seen.has(id.toLowerCase())) continue;
        seen.add(id.toLowerCase());
        results.push({
          id,
          name: repo.name,
          description: repo.description || `GitHub ${repo.full_name}`,
          category: 'plugin',
          source: `github · ${repo.full_name}`,
          repository: repo.html_url,
          author: repo.owner?.login,
          iconUrl: resolveExtensionIconUrl({
            repository: repo.html_url,
            fallbackOwner: repo.owner?.login,
          }),
          installed: false,
          pluginSpec: repo.full_name,
        });
      }
    }

    const nextPluginPage = hasMoreGh && ghStartPage + 2 < 10 ? page + 1 : undefined;
    if (results.length > 0) {
      LIVE_CACHE.set(cacheKey, {
        expiresAt: Date.now() + LIVE_CACHE_TTL_MS,
        data: results,
        ...(nextPluginPage !== undefined ? { nextPluginPage } : {}),
      } as any);
    }
    return { items: results, nextPluginPage };
  }

  if (agentId === 'opencode' || agentId === 'pi') {
    const searchTerm =
      agentId === 'opencode'
        ? q
          ? `opencode ${q}`
          : 'opencode-plugin'
        : q
        ? `pi-coding-agent ${q}`
        : 'pi-mcp OR pi-coding-agent';
    const npmBaseOffset = page * 1000;
    const npmPages = await Promise.all(
      [0, 250, 500, 750].map((delta) =>
        fetchJsonWithTimeout<NpmSearchResponse>(
          `https://registry.npmjs.org/-/v1/search?text=${encodeURIComponent(
            searchTerm
          )}&size=250&from=${npmBaseOffset + delta}`,
          10000
        )
      )
    );
    const ghUrl = `https://api.github.com/search/repositories?q=${encodeURIComponent(
      agentId === 'opencode'
        ? q
          ? `"opencode" plugin ${q}`
          : '"opencode" plugin'
        : q
        ? `"pi-coding-agent" ${q}`
        : '"pi-coding-agent" OR "pi-mcp"'
    )}&sort=stars&per_page=100&page=${page + 1}`;

    const ghData = await fetchJsonWithTimeout<GitHubRepoSearchResponse>(ghUrl, 7000);

    const isRelevantAgentPlugin = (name: string, desc?: string): boolean => {
      const text = `${name} ${desc || ''}`.toLowerCase();
      if (agentId === 'opencode') {
        return text.includes('opencode');
      }
      if (/raspberry|gpio|wiringpi/.test(text)) return false;
      return text.includes('pi-coding-agent') || text.includes('pi-mcp') || text.includes('pi-agent');
    };

    let hasMoreNpm = false;
    for (const data of npmPages) {
      if ((data?.objects?.length || 0) >= 250) hasMoreNpm = true;
      for (const obj of data?.objects || []) {
        const pkg = obj.package;
        if (!pkg?.name) continue;
        if (!isRelevantAgentPlugin(pkg.name, pkg.description)) continue;
        const id = sanitizeExtensionId(pkg.name);
        if (seen.has(id.toLowerCase())) continue;
        seen.add(id.toLowerCase());
        results.push({
          id,
          name: pkg.name,
          description: pkg.description || `npm package (${pkg.version || 'latest'})`,
          category: 'plugin',
          source: 'registry.npmjs.org',
          repository: pkg.links?.repository || pkg.links?.npm,
          homepage: pkg.links?.homepage,
          author: pkg.publisher?.username,
          iconUrl: resolveExtensionIconUrl({
            repository: pkg.links?.repository,
            homepage: pkg.links?.homepage,
            fallbackOwner: pkg.name.startsWith('@') ? pkg.name.slice(1).split('/')[0] : undefined,
          }),
          installed: false,
          pluginSpec: agentId === 'pi' ? `npm:${pkg.name}` : pkg.name,
        });
      }
    }

    for (const repo of ghData?.items || []) {
      if (!repo.full_name || !repo.name) continue;
      if (!isRelevantAgentPlugin(repo.full_name, repo.description)) continue;
      const id = sanitizeExtensionId(repo.name);
      if (seen.has(id.toLowerCase())) continue;
      seen.add(id.toLowerCase());
      results.push({
        id,
        name: repo.name,
        description: repo.description || `GitHub ${repo.full_name}`,
        category: 'plugin',
        source: `github · ${repo.full_name}`,
        repository: repo.html_url,
        author: repo.owner?.login,
        iconUrl: resolveExtensionIconUrl({
          repository: repo.html_url,
          fallbackOwner: repo.owner?.login,
        }),
        installed: false,
        pluginSpec: agentId === 'pi' ? `git:github.com/${repo.full_name}` : repo.full_name,
      });
    }

    const nextPluginPage =
      hasMoreNpm || (ghData?.items?.length || 0) >= 100
        ? page + 1
        : undefined;
    if (results.length > 0) {
      LIVE_CACHE.set(cacheKey, {
        expiresAt: Date.now() + LIVE_CACHE_TTL_MS,
        data: results,
        ...(nextPluginPage !== undefined ? { nextPluginPage } : {}),
      } as any);
    }
    return { items: results, nextPluginPage };
  }

  if (agentId === 'cursor' || agentId === 'antigravity') {
    const ghQuery =
      agentId === 'cursor'
        ? q
          ? `"cursor" cursor-rules ${q}`
          : 'cursor-rules'
        : q
        ? `"gemini-cli" extension ${q}`
        : '"gemini-cli" extension';
    const ghUrl = `https://api.github.com/search/repositories?q=${encodeURIComponent(
      ghQuery
    )}&sort=stars&per_page=100&page=${page + 1}`;
    const ghData = await fetchJsonWithTimeout<GitHubRepoSearchResponse>(ghUrl, 7000);
    for (const repo of ghData?.items || []) {
      if (!repo.full_name || !repo.name) continue;
      const repoText = `${repo.full_name} ${repo.description || ''}`.toLowerCase();
      if (agentId === 'cursor' && !repoText.includes('cursor')) continue;
      if (agentId === 'antigravity' && !repoText.includes('gemini') && !repoText.includes('antigravity')) continue;
      const id = sanitizeExtensionId(repo.name);
      if (seen.has(id.toLowerCase())) continue;
      seen.add(id.toLowerCase());
      results.push({
        id,
        name: repo.name,
        description: repo.description || `GitHub ${repo.full_name}`,
        category: 'plugin',
        source: `github · ${repo.full_name}`,
        repository: repo.html_url,
        author: repo.owner?.login,
        iconUrl: resolveExtensionIconUrl({
          repository: repo.html_url,
          fallbackOwner: repo.owner?.login,
        }),
        installed: false,
        pluginSpec: repo.full_name,
      });
    }
    const nextPluginPage = (ghData?.items?.length || 0) >= 100 ? page + 1 : undefined;
    if (results.length > 0) {
      LIVE_CACHE.set(cacheKey, {
        expiresAt: Date.now() + LIVE_CACHE_TTL_MS,
        data: results,
        ...(nextPluginPage !== undefined ? { nextPluginPage } : {}),
      } as any);
    }
    return { items: results, nextPluginPage };
  }

  return { items: [] };
}

// ============================================================================
// 5. Installed Discovery (with Scope & Location Metadata)
// ============================================================================

function getSkillTargetDir(
  agentId: string,
  scope: ExtensionScope,
  homeDir: string,
  cwd?: string
): string {
  if (scope === 'project' && cwd) {
    switch (agentId) {
      case 'claude-code':
        return path.join(cwd, '.claude', 'skills');
      case 'codex':
        return path.join(cwd, '.codex', 'skills');
      case 'opencode':
        return path.join(cwd, '.opencode', 'skills');
      case 'cursor':
        return path.join(cwd, '.cursor', 'skills');
      case 'pi':
        return path.join(cwd, '.pi', 'skills');
      case 'antigravity':
      default:
        return path.join(cwd, '.agents', 'skills');
    }
  }

  switch (agentId) {
    case 'claude-code':
      return path.join(homeDir, '.claude', 'skills');
    case 'codex':
      return path.join(homeDir, '.codex', 'skills');
    case 'opencode':
      return path.join(homeDir, '.config', 'opencode', 'skills');
    case 'antigravity':
      return path.join(homeDir, '.gemini', 'antigravity', 'skills');
    case 'cursor':
      return path.join(homeDir, '.cursor', 'skills');
    case 'pi':
      return path.join(homeDir, '.pi', 'agent', 'skills');
    default:
      return path.join(homeDir, '.claude', 'skills');
  }
}

function getOpenCodeConfigPath(homeDir: string, scope: ExtensionScope, cwd?: string): string {
  if (scope === 'project' && cwd) {
    const jsonc = path.join(cwd, 'opencode.jsonc');
    if (fs.existsSync(jsonc)) return jsonc;
    return path.join(cwd, 'opencode.json');
  }
  const jsonc = path.join(homeDir, '.config', 'opencode', 'opencode.jsonc');
  if (fs.existsSync(jsonc)) return jsonc;
  return path.join(homeDir, '.config', 'opencode', 'opencode.json');
}

function getMcpConfigPath(
  agentId: string,
  scope: ExtensionScope,
  homeDir: string,
  cwd?: string
): { filePath: string; format: 'mcpServers' | 'opencode' | 'codex_toml' } {
  if (scope === 'project' && cwd) {
    switch (agentId) {
      case 'claude-code':
        return { filePath: path.join(cwd, '.mcp.json'), format: 'mcpServers' };
      case 'codex':
        return { filePath: path.join(cwd, '.codex', 'config.toml'), format: 'codex_toml' };
      case 'opencode':
        return { filePath: getOpenCodeConfigPath(homeDir, 'project', cwd), format: 'opencode' };
      case 'cursor':
        return { filePath: path.join(cwd, '.cursor', 'mcp.json'), format: 'mcpServers' };
      case 'pi':
        return { filePath: path.join(cwd, '.pi', 'mcp.json'), format: 'mcpServers' };
      case 'antigravity':
        return { filePath: path.join(homeDir, '.gemini', 'antigravity', 'mcp_config.json'), format: 'mcpServers' };
    }
  }

  switch (agentId) {
    case 'claude-code':
      return { filePath: path.join(homeDir, '.claude.json'), format: 'mcpServers' };
    case 'codex':
      return { filePath: path.join(homeDir, '.codex', 'config.toml'), format: 'codex_toml' };
    case 'opencode':
      return { filePath: getOpenCodeConfigPath(homeDir, 'user', cwd), format: 'opencode' };
    case 'antigravity':
      return { filePath: path.join(homeDir, '.gemini', 'antigravity', 'mcp_config.json'), format: 'mcpServers' };
    case 'cursor':
      return { filePath: path.join(homeDir, '.cursor', 'mcp.json'), format: 'mcpServers' };
    case 'pi':
    default:
      return { filePath: path.join(homeDir, '.pi', 'agent', 'mcp.json'), format: 'mcpServers' };
  }
}

export function listInstalledExtensions(
  rawAgentId: string,
  cwd?: string,
  homeDir: string = os.homedir()
): InstalledExtensionItem[] {
  const agentId = normalizeProviderId(rawAgentId || 'claude-code');
  const slash = discoverSlashCatalog(agentId, cwd, homeDir);

  return slash.items
    .filter((item): item is typeof item & { category: ExtensionCategory } =>
      item.category === 'skill' || item.category === 'plugin' || item.category === 'mcp'
    )
    .map((item) => {
      const scope: ExtensionScope = item.source === 'project' ? 'project' : 'user';
      const removable =
        !String(item.source || '').startsWith('plugin:') &&
        !(agentId === 'codex' && item.category === 'plugin');

      return {
        id: item.id,
        name: item.name,
        description: item.description,
        category: item.category,
        scope,
        source: item.source || agentId,
        removable,
      };
    });
}

// ============================================================================
// 6. Catalog Endpoint Logic
// ============================================================================

export async function getExtensionCatalog(options: {
  agentId: string;
  cwd?: string;
  query?: string;
  category?: ExtensionCategory | 'all';
  cursor?: string;
  skillPage?: number;
  pluginPage?: number;
  homeDir?: string;
}): Promise<ExtensionCatalogResponse> {
  const agentId = normalizeProviderId(options.agentId || 'claude-code');
  const homeDir = options.homeDir || os.homedir();
  const cleanCwd = options.cwd?.trim() ? options.cwd.trim() : undefined;
  const query = (options.query || '').trim();
  const categoryFilter = options.category || 'all';
  const cursor = options.cursor?.trim() ? options.cursor.trim() : undefined;
  const skillPage = options.skillPage ?? 0;
  const pluginPage = options.pluginPage ?? 0;

  const capabilities = getAgentExtensionCapabilities(agentId);
  const installed = listInstalledExtensions(agentId, cleanCwd, homeDir);
  const installedKeys = new Set(installed.map((i) => `${i.category}:${i.id.toLowerCase()}`));

  const isPaginating = Boolean(cursor) || options.skillPage !== undefined || options.pluginPage !== undefined;
  const wantSkill =
    (!isPaginating || options.skillPage !== undefined) &&
    capabilities.supportsSkill &&
    (categoryFilter === 'all' || categoryFilter === 'skill');
  const wantPlugin =
    (!isPaginating || options.pluginPage !== undefined) &&
    capabilities.supportsPlugin &&
    (categoryFilter === 'all' || categoryFilter === 'plugin');
  const wantMcp =
    (!isPaginating || Boolean(cursor)) &&
    capabilities.supportsMcp &&
    (categoryFilter === 'all' || categoryFilter === 'mcp');

  const expandedSearch = expandMultilingualSearch(query);
  const registryQ = expandedSearch.registryQuery;

  const [liveSkillPage, livePluginPage, liveMcpPage] = await Promise.all([
    wantSkill
      ? queryLiveSkillsRegistry(registryQ, skillPage)
      : Promise.resolve({
          items: [] as CatalogExtensionItem[],
          nextSkillPage: undefined as number | undefined,
          totalSkills: undefined as number | undefined,
        }),
    wantPlugin
      ? queryLivePluginsForAgent(agentId, registryQ, pluginPage)
      : Promise.resolve({
          items: [] as CatalogExtensionItem[],
          nextPluginPage: undefined as number | undefined,
        }),
    wantMcp
      ? queryLiveMcpRegistry(registryQ, cursor)
      : Promise.resolve({
          items: [] as CatalogExtensionItem[],
          nextCursor: undefined as string | undefined,
        }),
  ]);

  const qLower = expandedSearch.rawLower;
  const scoreItem = (item: CatalogExtensionItem): number => {
    if (!qLower) return 1;
    const nameL = item.name.toLowerCase();
    const descL = item.description.toLowerCase();
    const srcL = item.source.toLowerCase();
    if (nameL === qLower) return 100;
    if (nameL.includes(qLower)) return 80;
    if (descL.includes(qLower) || srcL.includes(qLower)) return 60;
    let tokenHits = 0;
    for (const tok of expandedSearch.matchTokens) {
      if (nameL.includes(tok)) tokenHits += 3;
      else if (descL.includes(tok) || srcL.includes(tok)) tokenHits += 1;
    }
    return tokenHits;
  };
  const matchesQuery = (item: CatalogExtensionItem) => scoreItem(item) > 0;

function shuffleSlice<T>(arr: T[]): T[] {
  const copy = [...arr];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

/**
 * Keeps high-star / top-ranked items in front while randomizing within tiers
 * so users see a fresh ordering on each visit without burying popular items.
 */
function tieredShuffle<T>(items: T[]): T[] {
  if (items.length <= 2) return items;
  const tier1 = shuffleSlice(items.slice(0, 12));
  const tier2 = shuffleSlice(items.slice(12, 36));
  const tier3 = shuffleSlice(items.slice(36));
  return [...tier1, ...tier2, ...tier3];
}

  const catalog: CatalogExtensionItem[] = [];
  const seenKeys = new Set<string>();
  const makeEntry = (item: CatalogExtensionItem): CatalogExtensionItem | null => {
    const key = `${item.category}:${item.id.toLowerCase()}`;
    if (seenKeys.has(key)) return null;
    seenKeys.add(key);
    const enrichedIcon =
      item.iconUrl ||
      resolveExtensionIconUrl({
        repository: item.repository,
        homepage: item.homepage,
        fallbackOwner: item.author,
      });
    return {
      ...item,
      iconUrl: enrichedIcon,
      installed: installedKeys.has(key),
    };
  };

  const skillItems: CatalogExtensionItem[] = [];
  if (wantSkill) {
    if (skillPage === 0) {
      CURATED_SKILLS.filter(matchesQuery).forEach((item) => {
        const entry = makeEntry(item);
        if (entry) skillItems.push(entry);
      });
    }
    if (qLower) {
      // Also surface cached items (e.g. Feishu Chinese descriptions) matching original CJK query
      const cachedAllSkills = LIVE_CACHE.get('skills:__all__:0')?.data || [];
      cachedAllSkills.filter(matchesQuery).forEach((item) => {
        const entry = makeEntry(item);
        if (entry) skillItems.push(entry);
      });
    }
    liveSkillPage.items.forEach((item) => {
      const entry = makeEntry(item);
      if (entry) skillItems.push(entry);
    });
  }

  const pluginItems: CatalogExtensionItem[] = [];
  if (wantPlugin) {
    if (pluginPage === 0) {
      (CURATED_PLUGINS_BY_AGENT[agentId] || []).filter(matchesQuery).forEach((item) => {
        const entry = makeEntry(item);
        if (entry) pluginItems.push(entry);
      });
    }
    livePluginPage.items.forEach((item) => {
      const entry = makeEntry(item);
      if (entry) pluginItems.push(entry);
    });
  }

  const mcpItems: CatalogExtensionItem[] = [];
  if (wantMcp) {
    if (!cursor) {
      CURATED_MCPS.filter(matchesQuery).forEach((item) => {
        const entry = makeEntry(item);
        if (entry) mcpItems.push(entry);
      });
    }
    liveMcpPage.items.forEach((item) => {
      const entry = makeEntry(item);
      if (entry) mcpItems.push(entry);
    });
  }

  if (!qLower && !isPaginating) {
    const s = tieredShuffle(skillItems);
    const p = tieredShuffle(pluginItems);
    const m = tieredShuffle(mcpItems);
    if (categoryFilter === 'all') {
      // Interleave top high-star items across Skills, Plugins, and MCP
      const buckets = [s, p, m].filter((b) => b.length > 0);
      const indices = buckets.map(() => 0);
      let added = 0;
      while (added < 36) {
        let progressed = false;
        for (let b = 0; b < buckets.length; b++) {
          for (let k = 0; k < 2 && indices[b] < buckets[b].length; k++) {
            catalog.push(buckets[b][indices[b]++]);
            added++;
            progressed = true;
          }
        }
        if (!progressed) break;
      }
      for (let b = 0; b < buckets.length; b++) {
        while (indices[b] < buckets[b].length) {
          catalog.push(buckets[b][indices[b]++]);
        }
      }
    } else {
      catalog.push(...s, ...p, ...m);
    }
  } else {
    const merged = [...skillItems, ...pluginItems, ...mcpItems];
    if (qLower) {
      merged.sort((a, b) => scoreItem(b) - scoreItem(a));
    }
    catalog.push(...merged);
  }

  return {
    agentId,
    cwd: cleanCwd,
    capabilities,
    installed:
      categoryFilter === 'all'
        ? installed
        : installed.filter((i) => i.category === categoryFilter),
    catalog,
    nextCursor: liveMcpPage.nextCursor,
    nextSkillPage: liveSkillPage.nextSkillPage,
    totalSkills: liveSkillPage.totalSkills,
    nextPluginPage: livePluginPage.nextPluginPage,
  };
}

// ============================================================================
// 7. Skill Installer (Agent Skills Standard: SKILL.md + Optional Assets)
// ============================================================================

function parseSkillSourceSpec(raw: string): {
  owner?: string;
  repo?: string;
  skillName?: string;
  rawUrl?: string;
} {
  const trimmed = raw.trim();
  if (/^https?:\/\/raw\.githubusercontent\.com\//i.test(trimmed)) {
    return { rawUrl: trimmed };
  }
  const ghUrlMatch = trimmed.match(/^https?:\/\/github\.com\/([^/]+)\/([^/#?]+)(?:\/tree\/[^/]+\/(.+))?/i);
  if (ghUrlMatch) {
    const owner = ghUrlMatch[1];
    const repo = ghUrlMatch[2].replace(/\.git$/, '');
    const subPath = ghUrlMatch[3]?.replace(/^skills\//, '').replace(/\/$/, '');
    return { owner, repo, skillName: subPath };
  }
  const atMatch = trimmed.match(/^([^/@\s]+)\/([^/@\s]+)@(.+)$/);
  if (atMatch) {
    return { owner: atMatch[1], repo: atMatch[2], skillName: atMatch[3] };
  }
  const repoMatch = trimmed.match(/^([^/@\s]+)\/([^/@\s]+)$/);
  if (repoMatch) {
    return { owner: repoMatch[1], repo: repoMatch[2] };
  }
  return {};
}

async function fetchSkillMarkdownFromGitHub(
  owner: string,
  repo: string,
  skillName?: string
): Promise<{ content: string; resolvedName: string } | null> {
  const candidates: string[] = [];
  if (skillName) {
    candidates.push(`skills/${skillName}/SKILL.md`, `${skillName}/SKILL.md`);
  } else {
    candidates.push('SKILL.md', `skills/${repo}/SKILL.md`);
  }

  for (const branch of ['main', 'master']) {
    for (const relPath of candidates) {
      const rawUrl = `https://raw.githubusercontent.com/${owner}/${repo}/${branch}/${relPath}`;
      const text = await fetchTextWithTimeout(rawUrl, 5000);
      if (text && text.trim().length > 0) {
        return { content: text, resolvedName: skillName || repo };
      }
    }
  }
  return null;
}

async function installSkill(
  agentId: string,
  req: ExtensionInstallRequest,
  scope: ExtensionScope,
  homeDir: string
): Promise<ExtensionActionResponse> {
  const targetRoot = getSkillTargetDir(agentId, scope, homeDir, req.cwd);
  const sourceSpec = (req.skillSource || req.id).trim();
  const parsed = parseSkillSourceSpec(sourceSpec);
  const skillId = sanitizeExtensionId(req.name || parsed.skillName || req.id);
  const skillDir = path.join(targetRoot, skillId);
  const skillFile = path.join(skillDir, 'SKILL.md');

  // 1. Direct raw URL
  if (parsed.rawUrl) {
    const text = await fetchTextWithTimeout(parsed.rawUrl, 6000);
    if (!text) {
      return { ok: false, message: `无法下载 Skill: ${parsed.rawUrl}` };
    }
    ensureDir(skillDir);
    fs.writeFileSync(skillFile, text, 'utf8');
    return {
      ok: true,
      message: `已安装 Skill "${skillId}" 到 ${skillDir}`,
      item: {
        id: skillId,
        name: skillId,
        description: req.description || '已安装的 Skill',
        category: 'skill',
        scope,
        source: scope === 'project' ? 'project' : agentId,
        location: skillFile,
        removable: true,
      },
    };
  }

  // 2. GitHub repo (prefer direct SKILL.md fetch; fallback to npx skills add)
  if (parsed.owner && parsed.repo) {
    const fetched = await fetchSkillMarkdownFromGitHub(parsed.owner, parsed.repo, parsed.skillName);
    if (fetched) {
      ensureDir(skillDir);
      fs.writeFileSync(skillFile, fetched.content, 'utf8');
      return {
        ok: true,
        message: `已从 ${parsed.owner}/${parsed.repo} 安装 Skill "${skillId}"`,
        item: {
          id: skillId,
          name: skillId,
          description: req.description || `来自 ${parsed.owner}/${parsed.repo}`,
          category: 'skill',
          scope,
          source: scope === 'project' ? 'project' : agentId,
          location: skillFile,
          removable: true,
        },
      };
    }

    // Fallback: npx skills add (vercel-labs/skills CLI)
    const agentFlagMap: Record<string, string> = {
      'claude-code': 'claude-code',
      codex: 'codex',
      opencode: 'opencode',
      cursor: 'cursor',
      pi: 'pi',
      antigravity: 'antigravity',
    };
    const args = ['--yes', 'skills', 'add', `${parsed.owner}/${parsed.repo}`, '-y'];
    if (parsed.skillName) args.push('--skill', parsed.skillName);
    if (agentFlagMap[agentId]) args.push('-a', agentFlagMap[agentId]);
    if (scope === 'user') args.push('-g');

    try {
      await execFileAsync('npx', args, {
        cwd: scope === 'project' && req.cwd ? req.cwd : homeDir,
        timeout: 45000,
      });
      return {
        ok: true,
        message: `已通过 skills CLI 安装 "${skillId}"`,
      };
    } catch (err: any) {
      return {
        ok: false,
        message: `未在 ${parsed.owner}/${parsed.repo} 找到 SKILL.md，且 skills CLI 执行失败: ${err?.message || 'unknown error'}`,
      };
    }
  }

  // 3. Create minimal valid SKILL.md template if user specified a local custom name
  ensureDir(skillDir);
  const desc = req.description?.trim() || `${skillId} custom skill`;
  const template = `---\nname: ${skillId}\ndescription: ${desc}\n---\n\n# ${skillId}\n\n${desc}\n`;
  fs.writeFileSync(skillFile, template, 'utf8');
  return {
    ok: true,
    message: `已创建本地 Skill "${skillId}" (${skillFile})`,
    item: {
      id: skillId,
      name: skillId,
      description: desc,
      category: 'skill',
      scope,
      source: scope === 'project' ? 'project' : agentId,
      location: skillFile,
      removable: true,
    },
  };
}

// ============================================================================
// 8. MCP Installer (Per-Agent Protocol Formatting)
// ============================================================================

function formatMcpEntryForAgent(
  agentId: string,
  spec: InstallableMcpSpec
): Record<string, unknown> {
  if (agentId === 'opencode') {
    if (spec.transport === 'stdio' && spec.command) {
      const cmdArray = [spec.command, ...(spec.args || [])];
      const entry: Record<string, unknown> = {
        type: 'local',
        command: cmdArray,
        enabled: true,
      };
      if (spec.env && Object.keys(spec.env).length > 0) {
        entry.environment = spec.env;
      }
      return entry;
    }
    const remoteEntry: Record<string, unknown> = {
      type: 'remote',
      url: spec.url || '',
      enabled: true,
    };
    if (spec.headers && Object.keys(spec.headers).length > 0) {
      remoteEntry.headers = spec.headers;
    }
    return remoteEntry;
  }

  if (spec.transport === 'stdio') {
    const entry: Record<string, unknown> = {
      command: spec.command || '',
      args: spec.args || [],
    };
    if (spec.env && Object.keys(spec.env).length > 0) {
      entry.env = spec.env;
    }
    if (agentId === 'pi') {
      entry.lifecycle = 'lazy';
    }
    return entry;
  }

  // Remote HTTP / SSE
  if (agentId === 'antigravity') {
    const entry: Record<string, unknown> = {
      serverUrl: spec.url || '',
    };
    if (spec.headers && Object.keys(spec.headers).length > 0) {
      entry.headers = spec.headers;
    }
    return entry;
  }

  const entry: Record<string, unknown> = {
    url: spec.url || '',
  };
  if (agentId === 'claude-code') {
    entry.type = spec.transport === 'sse' ? 'sse' : 'http';
  }
  if (spec.headers && Object.keys(spec.headers).length > 0) {
    entry.headers = spec.headers;
  }
  return entry;
}

function installMcp(
  agentId: string,
  req: ExtensionInstallRequest,
  scope: ExtensionScope,
  homeDir: string
): ExtensionActionResponse {
  const spec = req.mcpSpec;
  if (!spec) {
    return { ok: false, message: '缺少 MCP 配置 (mcpSpec)' };
  }
  if (spec.transport === 'stdio' && !spec.command?.trim()) {
    return { ok: false, message: 'Stdio MCP 需要指定 command' };
  }
  if (spec.transport !== 'stdio' && !spec.url?.trim()) {
    return { ok: false, message: 'Remote MCP 需要指定 url' };
  }

  const id = sanitizeExtensionId(req.name || req.id);
  const target = getMcpConfigPath(agentId, scope, homeDir, req.cwd);

  if (target.format === 'codex_toml') {
    const existing = readTextSafe(target.filePath) || '';
    const updated = updateCodexTomlMcp(existing, id, spec);
    ensureDir(path.dirname(target.filePath));
    fs.writeFileSync(target.filePath, updated, 'utf8');
  } else if (target.format === 'opencode') {
    const cfg = readJsonRecord(target.filePath);
    if (!cfg.mcp || typeof cfg.mcp !== 'object' || Array.isArray(cfg.mcp)) {
      cfg.mcp = {};
    }
    cfg.mcp[id] = formatMcpEntryForAgent('opencode', spec);
    writeJsonRecord(target.filePath, cfg);
  } else {
    const cfg = readJsonRecord(target.filePath);
    if (!cfg.mcpServers || typeof cfg.mcpServers !== 'object' || Array.isArray(cfg.mcpServers)) {
      cfg.mcpServers = {};
    }
    cfg.mcpServers[id] = formatMcpEntryForAgent(agentId, spec);
    writeJsonRecord(target.filePath, cfg);
  }

  return {
    ok: true,
    message: `已将 MCP "${id}" 写入 ${target.filePath}`,
    item: {
      id,
      name: id,
      description: spec.url || [spec.command, ...(spec.args || [])].join(' '),
      category: 'mcp',
      scope,
      source: scope === 'project' ? 'project' : agentId,
      location: target.filePath,
      removable: true,
    },
  };
}

// ============================================================================
// 9. Plugin Installer (Per-Agent Protocol & CLI)
// ============================================================================

async function installPlugin(
  agentId: string,
  req: ExtensionInstallRequest,
  scope: ExtensionScope,
  homeDir: string
): Promise<ExtensionActionResponse> {
  const caps = getAgentExtensionCapabilities(agentId);
  if (!caps.supportsPlugin) {
    return {
      ok: false,
      message: caps.pluginNote || `${agentId} 不支持插件安装`,
    };
  }

  const pluginSpec = (req.pluginSpec || req.id).trim();
  if (!pluginSpec) {
    return { ok: false, message: '缺少插件标识 (pluginSpec)' };
  }

  if (agentId === 'claude-code') {
    const args = ['plugin', 'install', pluginSpec];
    if (scope === 'project') {
      args.push('--scope', 'project');
    }
    try {
      await execFileAsync('claude', args, {
        cwd: scope === 'project' && req.cwd ? req.cwd : homeDir,
        timeout: 45000,
      });
      return {
        ok: true,
        message: `已通过 Claude CLI 安装插件 "${pluginSpec}"`,
      };
    } catch (err: any) {
      return {
        ok: false,
        message: `Claude 插件安装失败: ${err?.stderr || err?.message || '请确认 claude CLI 已登录且插件名正确'}`,
      };
    }
  }

  if (agentId === 'opencode') {
    const cfgPath = getOpenCodeConfigPath(homeDir, scope, req.cwd);
    const cfg = readJsonRecord(cfgPath);
    const list: string[] = Array.isArray(cfg.plugin) ? cfg.plugin.map(String) : [];
    if (!list.includes(pluginSpec)) {
      list.push(pluginSpec);
    }
    cfg.plugin = list;
    writeJsonRecord(cfgPath, cfg);
    return {
      ok: true,
      message: `已将 OpenCode 插件 "${pluginSpec}" 添加到 ${cfgPath}`,
    };
  }

  if (agentId === 'pi') {
    try {
      await execFileAsync('pi', ['install', pluginSpec], {
        cwd: scope === 'project' && req.cwd ? req.cwd : homeDir,
        timeout: 45000,
      });
      return {
        ok: true,
        message: `已通过 Pi CLI 安装扩展 "${pluginSpec}"`,
      };
    } catch {
      const settingsPath = path.join(homeDir, '.pi', 'agent', 'settings.json');
      const cfg = readJsonRecord(settingsPath);
      const packages: unknown[] = Array.isArray(cfg.packages) ? cfg.packages : [];
      if (!packages.includes(pluginSpec)) {
        packages.push(pluginSpec);
      }
      cfg.packages = packages;
      writeJsonRecord(settingsPath, cfg);
      return {
        ok: true,
        message: `已将 Pi 扩展 "${pluginSpec}" 写入 ${settingsPath}`,
      };
    }
  }

  if (agentId === 'antigravity' || agentId === 'cursor') {
    const pluginId = sanitizeExtensionId(req.name || pluginSpec.split('/').pop() || req.id);
    const baseDir =
      agentId === 'antigravity'
        ? path.join(homeDir, '.gemini', 'config', 'plugins', pluginId)
        : path.join(homeDir, '.cursor', 'plugins', pluginId);

    // Support cloning GitHub repo `owner/repo` or `https://github.com/owner/repo`
    const ghMatch = pluginSpec.match(/^(?:https?:\/\/github\.com\/)?([^/\s]+\/[^/\s#?]+?)(?:\.git)?$/);
    if (ghMatch) {
      const repoUrl = `https://github.com/${ghMatch[1]}.git`;
      try {
        if (fs.existsSync(baseDir)) {
          fs.rmSync(baseDir, { recursive: true, force: true });
        }
        ensureDir(path.dirname(baseDir));
        await execFileAsync('git', ['clone', '--depth', '1', repoUrl, baseDir], {
          timeout: 45000,
        });
        return {
          ok: true,
          message: `已克隆插件 "${pluginId}" 到 ${baseDir}`,
        };
      } catch (err: any) {
        return {
          ok: false,
          message: `克隆插件仓库失败: ${err?.message || 'unknown error'}`,
        };
      }
    }

    ensureDir(baseDir);
    if (agentId === 'antigravity') {
      writeJsonRecord(path.join(baseDir, 'plugin.json'), {
        name: pluginId,
        description: req.description || `${pluginId} plugin`,
        version: '0.1.0',
      });
    }
    return {
      ok: true,
      message: `已创建插件目录 ${baseDir}`,
    };
  }

  return { ok: false, message: `暂不支持为 ${agentId} 安装插件` };
}

// ============================================================================
// 10. Public Install & Uninstall Entrypoints
// ============================================================================

export async function installExtension(
  req: ExtensionInstallRequest,
  homeDir: string = os.homedir()
): Promise<ExtensionActionResponse> {
  const agentId = normalizeProviderId(req.agentId || 'claude-code');
  const scope: ExtensionScope = req.scope === 'project' && req.cwd ? 'project' : 'user';
  const caps = getAgentExtensionCapabilities(agentId);

  if (req.category === 'skill') {
    if (!caps.supportsSkill) return { ok: false, message: `${agentId} 不支持 Skills` };
    return installSkill(agentId, req, scope, homeDir);
  }
  if (req.category === 'mcp') {
    if (!caps.supportsMcp) return { ok: false, message: `${agentId} 不支持 MCP` };
    return installMcp(agentId, req, scope, homeDir);
  }
  if (req.category === 'plugin') {
    if (!caps.supportsPlugin) {
      return { ok: false, message: caps.pluginNote || `${agentId} 不支持插件` };
    }
    return installPlugin(agentId, req, scope, homeDir);
  }

  return { ok: false, message: `未知扩展类型: ${req.category}` };
}

export async function uninstallExtension(
  req: ExtensionUninstallRequest,
  homeDir: string = os.homedir()
): Promise<ExtensionActionResponse> {
  const agentId = normalizeProviderId(req.agentId || 'claude-code');
  const scope: ExtensionScope = req.scope === 'project' && req.cwd ? 'project' : 'user';
  const id = req.id.trim();
  if (!id) return { ok: false, message: '缺少扩展 ID' };

  if (req.category === 'skill') {
    const candidates = [
      path.join(getSkillTargetDir(agentId, scope, homeDir, req.cwd), id),
      ...(scope === 'project' && req.cwd ? [path.join(req.cwd, '.agents', 'skills', id)] : []),
      ...(agentId === 'antigravity' && scope === 'user' ? [path.join(homeDir, '.gemini', 'skills', id)] : []),
    ];
    for (const dir of candidates) {
      if (fs.existsSync(dir)) {
        fs.rmSync(dir, { recursive: true, force: true });
        return { ok: true, message: `已卸载 Skill "${id}"` };
      }
    }
    return { ok: false, message: `未找到 Skill "${id}"` };
  }

  if (req.category === 'mcp') {
    const target = getMcpConfigPath(agentId, scope, homeDir, req.cwd);
    if (!fs.existsSync(target.filePath)) {
      return { ok: false, message: `未找到配置文件 ${target.filePath}` };
    }

    if (target.format === 'codex_toml') {
      const existing = readTextSafe(target.filePath) || '';
      const updated = updateCodexTomlMcp(existing, id, null);
      fs.writeFileSync(target.filePath, updated, 'utf8');
      return { ok: true, message: `已从 Codex 配置移除 MCP "${id}"` };
    }

    if (target.format === 'opencode') {
      const cfg = readJsonRecord(target.filePath);
      if (cfg.mcp && typeof cfg.mcp === 'object') delete cfg.mcp[id];
      if (cfg.mcpServers && typeof cfg.mcpServers === 'object') delete cfg.mcpServers[id];
      writeJsonRecord(target.filePath, cfg);
      return { ok: true, message: `已从 OpenCode 配置移除 MCP "${id}"` };
    }

    const cfg = readJsonRecord(target.filePath);
    if (cfg.mcpServers && typeof cfg.mcpServers === 'object') {
      delete cfg.mcpServers[id];
    }
    writeJsonRecord(target.filePath, cfg);
    return { ok: true, message: `已移除 MCP "${id}"` };
  }

  if (req.category === 'plugin') {
    if (agentId === 'claude-code') {
      const settingsPath = path.join(homeDir, '.claude', 'settings.json');
      const cfg = readJsonRecord(settingsPath);
      let fullKey = id;
      if (cfg.enabledPlugins && typeof cfg.enabledPlugins === 'object') {
        const matchedKey = Object.keys(cfg.enabledPlugins).find(
          (k) => k === id || k.split('@')[0] === id
        );
        if (matchedKey) fullKey = matchedKey;
      }
      try {
        await execFileAsync('claude', ['plugin', 'uninstall', fullKey], {
          cwd: homeDir,
          timeout: 30000,
        });
        return { ok: true, message: `已卸载 Claude 插件 "${fullKey}"` };
      } catch {
        if (cfg.enabledPlugins && typeof cfg.enabledPlugins === 'object') {
          delete cfg.enabledPlugins[fullKey];
          writeJsonRecord(settingsPath, cfg);
          return { ok: true, message: `已从 settings.json 禁用插件 "${fullKey}"` };
        }
        return { ok: false, message: `卸载 Claude 插件 "${fullKey}" 失败` };
      }
    }

    if (agentId === 'opencode') {
      const cfgPath = getOpenCodeConfigPath(homeDir, scope, req.cwd);
      const cfg = readJsonRecord(cfgPath);
      if (Array.isArray(cfg.plugin)) {
        cfg.plugin = cfg.plugin.filter((p: unknown) => String(p) !== id);
        writeJsonRecord(cfgPath, cfg);
      }
      return { ok: true, message: `已移除 OpenCode 插件 "${id}"` };
    }

    if (agentId === 'pi') {
      try {
        await execFileAsync('pi', ['remove', id], { cwd: homeDir, timeout: 30000 });
        return { ok: true, message: `已卸载 Pi 扩展 "${id}"` };
      } catch {
        const settingsPath = path.join(homeDir, '.pi', 'agent', 'settings.json');
        const cfg = readJsonRecord(settingsPath);
        if (Array.isArray(cfg.packages)) {
          cfg.packages = cfg.packages.filter((p: unknown) => String(p) !== id);
          writeJsonRecord(settingsPath, cfg);
        }
        return { ok: true, message: `已从 Pi 配置移除扩展 "${id}"` };
      }
    }

    if (agentId === 'antigravity' || agentId === 'cursor') {
      const dir =
        agentId === 'antigravity'
          ? path.join(homeDir, '.gemini', 'config', 'plugins', id)
          : path.join(homeDir, '.cursor', 'plugins', id);
      if (fs.existsSync(dir)) {
        fs.rmSync(dir, { recursive: true, force: true });
        return { ok: true, message: `已删除插件 "${id}"` };
      }
      return { ok: false, message: `未找到插件目录 "${id}"` };
    }
  }

  return { ok: false, message: `无法卸载 ${req.category}:${id}` };
}
