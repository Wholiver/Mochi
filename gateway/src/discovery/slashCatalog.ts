import * as fs from 'fs';
import { t } from '../i18n.js';
import * as os from 'os';
import * as path from 'path';
import { SlashCatalogItem, SlashCatalogResponse } from '../../../shared/protocol.js';
import { normalizeProviderId } from './sessionOptionCatalog.js';

interface SkillDirSpec {
  dir: string;
  source: string;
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

function readJsonSafe<T = Record<string, unknown>>(filePath: string): T | null {
  const raw = readTextSafe(filePath);
  if (!raw) return null;
  try {
    return JSON.parse(stripJsonComments(raw)) as T;
  } catch {
    return null;
  }
}

function parseSkillMarkdown(
  raw: string,
  fallbackName: string
): { name: string; description: string; hidden: boolean } {
  const lines = raw.split(/\r?\n/);
  let name = fallbackName;
  let description = '';
  let hidden = false;
  let bodyStartIdx = 0;

  if (lines[0]?.trim() === '---') {
    let endIdx = -1;
    for (let i = 1; i < Math.min(lines.length, 60); i++) {
      if (lines[i].trim() === '---') {
        endIdx = i;
        break;
      }
    }

    if (endIdx > 0) {
      bodyStartIdx = endIdx + 1;
      for (let i = 1; i < endIdx; i++) {
        const line = lines[i];
        if (
          /^(?:user[-_]invocable):\s*false\s*$/i.test(line.trim()) ||
          /^(?:internal|hidden):\s*true\s*$/i.test(line.trim())
        ) {
          hidden = true;
          continue;
        }
        const nameMatch = line.match(/^name:\s*(.+)$/);
        if (nameMatch) {
          const val = nameMatch[1].trim().replace(/^["']|["']$/g, '');
          if (val) name = val;
          continue;
        }

        const descMatch = line.match(/^description:\s*(.*)$/);
        if (descMatch) {
          const inline = descMatch[1].trim();
          if (inline === '>-' || inline === '|' || inline === '>' || inline === '|-') {
            const parts: string[] = [];
            for (let j = i + 1; j < endIdx; j++) {
              const sub = lines[j];
              if (/^\s+/.test(sub)) {
                parts.push(sub.trim());
                i = j;
              } else {
                break;
              }
            }
            description = parts.join(' ').trim();
          } else {
            description = inline.replace(/^["']|["']$/g, '');
          }
        }
      }
    }
  }

  if (!description) {
    for (let i = bodyStartIdx; i < Math.min(lines.length, bodyStartIdx + 20); i++) {
      const trimmed = lines[i].trim();
      if (!trimmed || trimmed.startsWith('#')) continue;
      description = trimmed;
      break;
    }
  }

  return { name, description: description || 'Skill', hidden };
}

export interface ResolvedSkill {
  name: string;
  path: string;
}

function collectSkillRecordsFromDirs(
  specs: SkillDirSpec[]
): Array<{ item: SlashCatalogItem; skillFile: string }> {
  const seen = new Set<string>();
  const records: Array<{ item: SlashCatalogItem; skillFile: string }> = [];

  for (const spec of specs) {
    if (!fs.existsSync(spec.dir)) continue;
    let entries: fs.Dirent[];
    try {
      entries = fs.readdirSync(spec.dir, { withFileTypes: true });
    } catch {
      continue;
    }

    for (const entry of entries) {
      if (!entry.isDirectory() && !entry.isSymbolicLink()) continue;
      const skillDir = path.join(spec.dir, entry.name);
      const skillFile = path.join(skillDir, 'SKILL.md');
      const raw = readTextSafe(skillFile);
      if (!raw) continue;

      const parsed = parseSkillMarkdown(raw, entry.name);
      if (parsed.hidden) continue;
      const id = parsed.name || entry.name;
      const key = id.toLowerCase();
      if (seen.has(key)) continue;
      seen.add(key);

      records.push({
        skillFile,
        item: {
          id,
          name: id,
          description: parsed.description,
          category: 'skill',
          insertText: `/${id} `,
          source: spec.source,
          enabled: true,
        },
      });
    }
  }

  return records.sort((a, b) => a.item.name.localeCompare(b.item.name));
}

function collectSkillsFromDirs(specs: SkillDirSpec[]): SlashCatalogItem[] {
  return collectSkillRecordsFromDirs(specs).map((r) => r.item);
}

function getSkillSpecsForAgent(agentId: string, home: string, cwd?: string): SkillDirSpec[] {
  const specs: SkillDirSpec[] = [];
  switch (agentId) {
    case 'codex':
      if (cwd) {
        specs.push({ dir: path.join(cwd, '.codex', 'skills'), source: 'project' });
        specs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
      }
      specs.push({ dir: path.join(home, '.codex', 'skills'), source: 'codex' });
      return specs;
    case 'opencode':
      if (cwd) {
        specs.push({ dir: path.join(cwd, '.opencode', 'skills'), source: 'project' });
        specs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
      }
      specs.push({ dir: path.join(home, '.config', 'opencode', 'skills'), source: 'opencode' });
      return specs;
    case 'antigravity': {
      if (cwd) {
        specs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
      }
      specs.push({ dir: path.join(home, '.gemini', 'skills'), source: 'antigravity' });
      specs.push({ dir: path.join(home, '.gemini', 'antigravity', 'skills'), source: 'antigravity' });
      const agyPluginsDir = path.join(home, '.gemini', 'antigravity', 'plugins');
      if (fs.existsSync(agyPluginsDir)) {
        try {
          for (const entry of fs.readdirSync(agyPluginsDir, { withFileTypes: true })) {
            if (!entry.isDirectory() && !entry.isSymbolicLink()) continue;
            const pluginSkillsDir = path.join(agyPluginsDir, entry.name, 'skills');
            if (fs.existsSync(pluginSkillsDir)) {
              specs.push({ dir: pluginSkillsDir, source: `plugin:${entry.name}` });
            }
          }
        } catch {
          // ignore
        }
      }
      return specs;
    }
    case 'cursor':
      if (cwd) {
        specs.push({ dir: path.join(cwd, '.cursor', 'skills'), source: 'project' });
        specs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
      }
      specs.push({ dir: path.join(home, '.cursor', 'skills'), source: 'cursor' });
      return specs;
    case 'pi':
      if (cwd) {
        specs.push({ dir: path.join(cwd, '.pi', 'skills'), source: 'project' });
        specs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
      }
      specs.push({ dir: path.join(home, '.pi', 'agent', 'skills'), source: 'pi' });
      return specs;
    case 'claude-code':
    default:
      if (cwd) {
        specs.push({ dir: path.join(cwd, '.claude', 'skills'), source: 'project' });
        specs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
      }
      specs.push({ dir: path.join(home, '.claude', 'skills'), source: 'claude' });
      return specs;
  }
}

export function resolveSkillPaths(
  rawAgentId: string,
  cwd?: string,
  homeDir: string = os.homedir()
): Map<string, ResolvedSkill> {
  const agentId = normalizeProviderId(rawAgentId || 'claude-code');
  const specs = getSkillSpecsForAgent(agentId, homeDir, cwd?.trim() || undefined);
  const map = new Map<string, ResolvedSkill>();
  for (const record of collectSkillRecordsFromDirs(specs)) {
    map.set(record.item.name.toLowerCase(), {
      name: record.item.name,
      path: record.skillFile,
    });
  }
  return map;
}

export interface PromptReferencesResult {
  prompt: string;
  matchedSkills: ResolvedSkill[];
  matchedPlugins: SlashCatalogItem[];
  matchedMcps: SlashCatalogItem[];
}

export function extractMatchedSkillsFromPrompt(
  prompt: string,
  rawAgentId: string,
  cwd?: string,
  options?: { rewritePrefix?: string }
): { prompt: string; matchedSkills: ResolvedSkill[] } {
  const skillMap = resolveSkillPaths(rawAgentId, cwd);
  const matchedSkills: ResolvedSkill[] = [];
  const seenSkills = new Set<string>();
  const rewritten = prompt.replace(/(^|\s)\/([A-Za-z0-9._:-]+)(?=$|\s)/g, (full, prefix, name) => {
    const hit = skillMap.get(String(name).toLowerCase());
    if (!hit) return full;
    if (!seenSkills.has(hit.name.toLowerCase())) {
      seenSkills.add(hit.name.toLowerCase());
      matchedSkills.push(hit);
    }
    return options?.rewritePrefix ? `${prefix}${options.rewritePrefix}${hit.name}` : full;
  });
  return { prompt: rewritten, matchedSkills };
}

export function extractPromptReferences(
  prompt: string,
  rawAgentId: string,
  cwd?: string,
  options?: { skillRewritePrefix?: string }
): PromptReferencesResult {
  const { prompt: rewrittenPrompt, matchedSkills } = extractMatchedSkillsFromPrompt(
    prompt,
    rawAgentId,
    cwd,
    { rewritePrefix: options?.skillRewritePrefix }
  );

  const catalog = discoverSlashCatalog(rawAgentId, cwd).items;
  const pluginMap = new Map<string, SlashCatalogItem>();
  const mcpMap = new Map<string, SlashCatalogItem>();
  for (const item of catalog) {
    const key = item.name.toLowerCase();
    if (item.category === 'plugin' && !pluginMap.has(key)) {
      pluginMap.set(key, item);
    } else if (item.category === 'mcp' && !mcpMap.has(key)) {
      mcpMap.set(key, item);
    }
  }

  const matchedPlugins: SlashCatalogItem[] = [];
  const matchedMcps: SlashCatalogItem[] = [];
  const seenPlugins = new Set<string>();
  const seenMcps = new Set<string>();

  const atRegex = /(?:^|\s)@([A-Za-z0-9._:-]+)(?=$|\s)/g;
  let m: RegExpExecArray | null;
  while ((m = atRegex.exec(rewrittenPrompt)) !== null) {
    const key = m[1].toLowerCase();
    const pluginHit = pluginMap.get(key);
    if (pluginHit && !seenPlugins.has(key)) {
      seenPlugins.add(key);
      matchedPlugins.push(pluginHit);
    }
    const mcpHit = mcpMap.get(key);
    if (mcpHit && !seenMcps.has(key)) {
      seenMcps.add(key);
      matchedMcps.push(mcpHit);
    }
  }

  return {
    prompt: rewrittenPrompt,
    matchedSkills,
    matchedPlugins,
    matchedMcps,
  };
}

export function formatPromptReferenceHints(refs: {
  skills?: ResolvedSkill[];
  plugins?: SlashCatalogItem[];
  mcps?: SlashCatalogItem[];
  includeSkills?: boolean;
}): string {
  const parts: string[] = [];
  if (refs.includeSkills && refs.skills && refs.skills.length > 0) {
    const lines = refs.skills.map((s) => `- ${s.name}: ${s.path}`).join('\n');
    parts.push(`Referenced skills (read and follow their SKILL.md):\n${lines}`);
  }
  if (refs.plugins && refs.plugins.length > 0) {
    const lines = refs.plugins
      .map((p) => `- ${p.name}${p.description ? `: ${p.description}` : ''}`)
      .join('\n');
    parts.push(
      `Referenced plugins (use the tools, skills, or capabilities provided by these plugins):\n${lines}`
    );
  }
  if (refs.mcps && refs.mcps.length > 0) {
    const lines = refs.mcps
      .map((m) => `- ${m.name}${m.description ? `: ${m.description}` : ''}`)
      .join('\n');
    parts.push(
      `Referenced MCP servers (invoke the MCP tools provided by these servers to fulfill the request):\n${lines}`
    );
  }
  return parts.length > 0 ? `\n\n${parts.join('\n\n')}` : '';
}

function summarizeMcpConfig(cfg: Record<string, unknown>): string {
  if (!cfg || typeof cfg !== 'object') return 'MCP Server';
  if (typeof cfg.url === 'string' && cfg.url) {
    return cfg.url;
  }
  if (typeof cfg.serverUrl === 'string' && cfg.serverUrl) {
    return cfg.serverUrl;
  }
  if (typeof cfg.command === 'string' && cfg.command) {
    const args = Array.isArray(cfg.args)
      ? cfg.args.slice(0, 2).map(String).join(' ')
      : '';
    return args ? `${cfg.command} ${args}` : cfg.command;
  }
  if (Array.isArray(cfg.command) && cfg.command.length > 0) {
    return cfg.command.slice(0, 3).map(String).join(' ');
  }
  return 'MCP Server';
}

function collectMcpFromMap(
  map: unknown,
  source: string,
  items: SlashCatalogItem[],
  seen: Set<string>
): void {
  if (!map || typeof map !== 'object' || Array.isArray(map)) return;
  for (const [name, rawCfg] of Object.entries(map as Record<string, unknown>)) {
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    const cfg = (rawCfg && typeof rawCfg === 'object' ? rawCfg : {}) as Record<string, unknown>;
    if (cfg.disabled === true || cfg.enabled === false) continue;
    seen.add(key);
    items.push({
      id: name,
      name,
      description: summarizeMcpConfig(cfg),
      category: 'mcp',
      insertText: `/${name} `,
      source,
      enabled: true,
    });
  }
}

function parseCodexTomlSections(
  toml: string,
  source: string = 'codex'
): {
  plugins: SlashCatalogItem[];
  mcps: SlashCatalogItem[];
} {
  const plugins: SlashCatalogItem[] = [];
  const mcps: SlashCatalogItem[] = [];
  const seenPlugins = new Set<string>();
  const seenMcps = new Set<string>();

  const lines = toml.split(/\r?\n/);
  let currentKind: 'plugin' | 'mcp' | null = null;
  let currentName = '';
  let currentProps: Record<string, string> = {};

  const flush = () => {
    if (!currentKind || !currentName) return;
    if (currentProps.enabled === 'false') return;

    if (currentKind === 'plugin') {
      const display = currentName.split('@')[0] || currentName;
      const key = display.toLowerCase();
      if (!seenPlugins.has(key)) {
        seenPlugins.add(key);
        const marketplace = currentName.includes('@') ? currentName.split('@')[1] : 'Codex';
        plugins.push({
          id: display,
          name: display,
          description: t(`Codex 插件 (${marketplace})`, `Codex Plugin (${marketplace})`),
          category: 'plugin',
          insertText: `/${display} `,
          source,
          enabled: true,
        });
      }
    } else if (currentKind === 'mcp') {
      const key = currentName.toLowerCase();
      if (!seenMcps.has(key)) {
        seenMcps.add(key);
        const cmd = currentProps.command?.replace(/^["']|["']$/g, '');
        const url = currentProps.url?.replace(/^["']|["']$/g, '');
        mcps.push({
          id: currentName,
          name: currentName,
          description: url || cmd || 'Codex MCP Server',
          category: 'mcp',
          insertText: `/${currentName} `,
          source,
          enabled: true,
        });
      }
    }
  };

  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;

    const sectionMatch = trimmed.match(/^\[+([^\]]+)\]+$/);
    if (sectionMatch) {
      flush();
      currentKind = null;
      currentName = '';
      currentProps = {};

      const header = sectionMatch[1].trim();
      const pluginMatch = header.match(/^plugins\."([^"]+)"$/);
      if (pluginMatch) {
        currentKind = 'plugin';
        currentName = pluginMatch[1];
        continue;
      }

      const mcpQuoted = header.match(/^mcp_servers\."([^"]+)"$/);
      const mcpPlain = header.match(/^mcp_servers\.([A-Za-z0-9_-]+)$/);
      if (mcpQuoted || mcpPlain) {
        currentKind = 'mcp';
        currentName = (mcpQuoted?.[1] || mcpPlain?.[1] || '').trim();
      }
      continue;
    }

    if (currentKind) {
      const kv = trimmed.match(/^([A-Za-z0-9_-]+)\s*=\s*(.+)$/);
      if (kv) {
        currentProps[kv[1]] = kv[2].trim();
      }
    }
  }
  flush();

  return {
    plugins: plugins.sort((a, b) => a.name.localeCompare(b.name)),
    mcps: mcps.sort((a, b) => a.name.localeCompare(b.name)),
  };
}

function discoverClaudeCatalog(home: string, cwd?: string): SlashCatalogItem[] {
  const skillSpecs: SkillDirSpec[] = [];
  if (cwd) {
    skillSpecs.push({ dir: path.join(cwd, '.claude', 'skills'), source: 'project' });
    skillSpecs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
  }
  skillSpecs.push({ dir: path.join(home, '.claude', 'skills'), source: 'claude' });

  const skills = collectSkillsFromDirs(skillSpecs);

  const plugins: SlashCatalogItem[] = [];
  const seenPlugins = new Set<string>();

  const claudeSettings = readJsonSafe<{ enabledPlugins?: Record<string, boolean> }>(
    path.join(home, '.claude', 'settings.json')
  );
  if (claudeSettings?.enabledPlugins) {
    for (const [rawKey, enabled] of Object.entries(claudeSettings.enabledPlugins)) {
      if (enabled === false) continue;
      const name = rawKey.split('@')[0] || rawKey;
      const key = name.toLowerCase();
      if (seenPlugins.has(key)) continue;
      seenPlugins.add(key);
      const marketplace = rawKey.includes('@') ? rawKey.split('@')[1] : 'Claude';
      plugins.push({
        id: name,
        name,
        description: t(`Claude Code 插件 (${marketplace})`, `Claude Code Plugin (${marketplace})`),
        category: 'plugin',
        insertText: `/${name} `,
        source: 'claude',
        enabled: true,
      });
    }
  }

  const installedPlugins = readJsonSafe<{ plugins?: Record<string, unknown> | unknown[] }>(
    path.join(home, '.claude', 'plugins', 'installed_plugins.json')
  );
  if (installedPlugins?.plugins && !Array.isArray(installedPlugins.plugins)) {
    for (const rawKey of Object.keys(installedPlugins.plugins)) {
      const name = rawKey.split('@')[0] || rawKey;
      const key = name.toLowerCase();
      if (seenPlugins.has(key)) continue;
      seenPlugins.add(key);
      plugins.push({
        id: name,
        name,
        description: t('已安装的 Claude Code 插件', 'Installed Claude Code Plugin'),
        category: 'plugin',
        insertText: `/${name} `,
        source: 'claude',
        enabled: true,
      });
    }
  }

  const mcps: SlashCatalogItem[] = [];
  const seenMcps = new Set<string>();
  if (cwd) {
    const projectMcp = readJsonSafe<{ mcpServers?: Record<string, unknown> }>(
      path.join(cwd, '.mcp.json')
    );
    collectMcpFromMap(projectMcp?.mcpServers, 'project', mcps, seenMcps);
  }
  const claudeJson = readJsonSafe<{
    mcpServers?: Record<string, unknown>;
    projects?: Record<string, { mcpServers?: Record<string, unknown> }>;
  }>(path.join(home, '.claude.json'));
  if (cwd && claudeJson?.projects?.[cwd]?.mcpServers) {
    collectMcpFromMap(claudeJson.projects[cwd].mcpServers, 'project', mcps, seenMcps);
  }
  collectMcpFromMap(claudeJson?.mcpServers, 'claude', mcps, seenMcps);

  return [
    ...skills,
    ...plugins.sort((a, b) => a.name.localeCompare(b.name)),
    ...mcps.sort((a, b) => a.name.localeCompare(b.name)),
  ];
}

function discoverCodexCatalog(home: string, cwd?: string): SlashCatalogItem[] {
  const skillSpecs: SkillDirSpec[] = [];
  if (cwd) {
    skillSpecs.push({ dir: path.join(cwd, '.codex', 'skills'), source: 'project' });
    skillSpecs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
  }
  skillSpecs.push({ dir: path.join(home, '.codex', 'skills'), source: 'codex' });

  const skills = collectSkillsFromDirs(skillSpecs);
  const plugins: SlashCatalogItem[] = [];
  const mcps: SlashCatalogItem[] = [];
  const seenPlugins = new Set<string>();
  const seenMcps = new Set<string>();

  const tomlSources: Array<{ filePath: string; source: string }> = [];
  if (cwd) {
    tomlSources.push({ filePath: path.join(cwd, '.codex', 'config.toml'), source: 'project' });
  }
  tomlSources.push({ filePath: path.join(home, '.codex', 'config.toml'), source: 'codex' });

  for (const entry of tomlSources) {
    const toml = readTextSafe(entry.filePath);
    if (!toml) continue;
    const parsed = parseCodexTomlSections(toml, entry.source);
    for (const p of parsed.plugins) {
      const key = p.name.toLowerCase();
      if (!seenPlugins.has(key)) {
        seenPlugins.add(key);
        plugins.push(p);
      }
    }
    for (const m of parsed.mcps) {
      const key = m.name.toLowerCase();
      if (!seenMcps.has(key)) {
        seenMcps.add(key);
        mcps.push(m);
      }
    }
  }

  return [
    ...skills,
    ...plugins.sort((a, b) => a.name.localeCompare(b.name)),
    ...mcps.sort((a, b) => a.name.localeCompare(b.name)),
  ];
}

function discoverOpenCodeCatalog(home: string, cwd?: string): SlashCatalogItem[] {
  const skillSpecs: SkillDirSpec[] = [];
  if (cwd) {
    skillSpecs.push({ dir: path.join(cwd, '.opencode', 'skills'), source: 'project' });
    skillSpecs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
  }
  skillSpecs.push({ dir: path.join(home, '.config', 'opencode', 'skills'), source: 'opencode' });

  const skills = collectSkillsFromDirs(skillSpecs);

  type OpenCodeConfigShape = {
    mcp?: Record<string, unknown>;
    mcpServers?: Record<string, unknown>;
    plugin?: string[];
  };

  const configSources: Array<{ config: OpenCodeConfigShape | null; pluginsDir: string; source: string }> = [];
  if (cwd) {
    configSources.push({
      config:
        readJsonSafe<OpenCodeConfigShape>(path.join(cwd, 'opencode.jsonc')) ||
        readJsonSafe<OpenCodeConfigShape>(path.join(cwd, 'opencode.json')),
      pluginsDir: path.join(cwd, '.opencode', 'plugins'),
      source: 'project',
    });
  }
  configSources.push({
    config:
      readJsonSafe<OpenCodeConfigShape>(path.join(home, '.config', 'opencode', 'opencode.jsonc')) ||
      readJsonSafe<OpenCodeConfigShape>(path.join(home, '.config', 'opencode', 'opencode.json')),
    pluginsDir: path.join(home, '.config', 'opencode', 'plugins'),
    source: 'opencode',
  });

  const plugins: SlashCatalogItem[] = [];
  const seenPlugins = new Set<string>();
  const mcps: SlashCatalogItem[] = [];
  const seenMcps = new Set<string>();

  for (const entry of configSources) {
    if (Array.isArray(entry.config?.plugin)) {
      for (const rawPlugin of entry.config.plugin) {
        const name = String(rawPlugin).trim();
        if (!name || seenPlugins.has(name.toLowerCase())) continue;
        seenPlugins.add(name.toLowerCase());
        plugins.push({
          id: name,
          name,
          description: t('OpenCode 插件', 'OpenCode Plugin'),
          category: 'plugin',
          insertText: `/${name} `,
          source: entry.source,
          enabled: true,
        });
      }
    }

    if (fs.existsSync(entry.pluginsDir)) {
      try {
        for (const dirEntry of fs.readdirSync(entry.pluginsDir, { withFileTypes: true })) {
          if (dirEntry.name.startsWith('.')) continue;
          const name = dirEntry.name.replace(/\.(ts|js|mjs|cjs)$/, '');
          if (seenPlugins.has(name.toLowerCase())) continue;
          seenPlugins.add(name.toLowerCase());
          plugins.push({
            id: name,
            name,
            description: t('OpenCode 本地插件', 'OpenCode Local Plugin'),
            category: 'plugin',
            insertText: `/${name} `,
            source: entry.source,
            enabled: true,
          });
        }
      } catch {
        // ignore
      }
    }

    collectMcpFromMap(entry.config?.mcp, entry.source, mcps, seenMcps);
    collectMcpFromMap(entry.config?.mcpServers, entry.source, mcps, seenMcps);
  }

  return [
    ...skills,
    ...plugins.sort((a, b) => a.name.localeCompare(b.name)),
    ...mcps.sort((a, b) => a.name.localeCompare(b.name)),
  ];
}

function discoverAntigravityCatalog(home: string, cwd?: string): SlashCatalogItem[] {
  const skillSpecs: SkillDirSpec[] = [];
  if (cwd) {
    skillSpecs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
  }
  skillSpecs.push({ dir: path.join(home, '.gemini', 'skills'), source: 'antigravity' });
  skillSpecs.push({ dir: path.join(home, '.gemini', 'antigravity', 'skills'), source: 'antigravity' });

  const plugins: SlashCatalogItem[] = [];
  const mcps: SlashCatalogItem[] = [];
  const seenMcps = new Set<string>();

  const pluginsRoot = path.join(home, '.gemini', 'config', 'plugins');
  if (fs.existsSync(pluginsRoot)) {
    try {
      for (const entry of fs.readdirSync(pluginsRoot, { withFileTypes: true })) {
        if (!entry.isDirectory() && !entry.isSymbolicLink()) continue;
        const pluginDir = path.join(pluginsRoot, entry.name);
        const manifest = readJsonSafe<{ name?: string; description?: string; version?: string }>(
          path.join(pluginDir, 'plugin.json')
        );
        const pluginName = manifest?.name || entry.name;
        plugins.push({
          id: pluginName,
          name: pluginName,
          description: manifest?.description || t('Antigravity 插件', 'Antigravity Plugin'),
          category: 'plugin',
          insertText: `/${pluginName} `,
          source: 'antigravity',
          enabled: true,
        });

        const pluginSkillsDir = path.join(pluginDir, 'skills');
        if (fs.existsSync(pluginSkillsDir)) {
          skillSpecs.push({ dir: pluginSkillsDir, source: `plugin:${pluginName}` });
        }

        const pluginMcp = readJsonSafe<{ mcpServers?: Record<string, unknown> }>(
          path.join(pluginDir, 'mcp_config.json')
        );
        collectMcpFromMap(pluginMcp?.mcpServers, `plugin:${pluginName}`, mcps, seenMcps);
      }
    } catch {
      // ignore
    }
  }

  const agyMcp = readJsonSafe<{ mcpServers?: Record<string, unknown> }>(
    path.join(home, '.gemini', 'antigravity', 'mcp_config.json')
  );
  collectMcpFromMap(agyMcp?.mcpServers, 'antigravity', mcps, seenMcps);

  const skills = collectSkillsFromDirs(skillSpecs);

  return [
    ...skills,
    ...plugins.sort((a, b) => a.name.localeCompare(b.name)),
    ...mcps.sort((a, b) => a.name.localeCompare(b.name)),
  ];
}

function discoverCursorCatalog(home: string, cwd?: string): SlashCatalogItem[] {
  const skillSpecs: SkillDirSpec[] = [];
  if (cwd) {
    skillSpecs.push({ dir: path.join(cwd, '.cursor', 'skills'), source: 'project' });
    skillSpecs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
  }
  skillSpecs.push({ dir: path.join(home, '.cursor', 'skills'), source: 'cursor' });

  const skills = collectSkillsFromDirs(skillSpecs);

  const plugins: SlashCatalogItem[] = [];
  const pluginsDir = path.join(home, '.cursor', 'plugins');
  if (fs.existsSync(pluginsDir)) {
    try {
      for (const entry of fs.readdirSync(pluginsDir, { withFileTypes: true })) {
        if (!entry.isDirectory() && !entry.isSymbolicLink()) continue;
        if (entry.name.startsWith('.')) continue;
        plugins.push({
          id: entry.name,
          name: entry.name,
          description: t('Cursor 插件', 'Cursor Plugin'),
          category: 'plugin',
          insertText: `/${entry.name} `,
          source: 'cursor',
          enabled: true,
        });
      }
    } catch {
      // ignore
    }
  }

  const mcps: SlashCatalogItem[] = [];
  const seenMcps = new Set<string>();
  if (cwd) {
    const projectMcp = readJsonSafe<{ mcpServers?: Record<string, unknown> }>(
      path.join(cwd, '.cursor', 'mcp.json')
    );
    collectMcpFromMap(projectMcp?.mcpServers, 'project', mcps, seenMcps);
  }
  const userMcp = readJsonSafe<{ mcpServers?: Record<string, unknown> }>(
    path.join(home, '.cursor', 'mcp.json')
  );
  collectMcpFromMap(userMcp?.mcpServers, 'cursor', mcps, seenMcps);

  return [
    ...skills,
    ...plugins.sort((a, b) => a.name.localeCompare(b.name)),
    ...mcps.sort((a, b) => a.name.localeCompare(b.name)),
  ];
}

function discoverPiCatalog(home: string, cwd?: string): SlashCatalogItem[] {
  const skillSpecs: SkillDirSpec[] = [];
  if (cwd) {
    skillSpecs.push({ dir: path.join(cwd, '.pi', 'skills'), source: 'project' });
    skillSpecs.push({ dir: path.join(cwd, '.agents', 'skills'), source: 'project' });
  }
  skillSpecs.push({ dir: path.join(home, '.pi', 'agent', 'skills'), source: 'pi' });

  const skills = collectSkillsFromDirs(skillSpecs);

  type PiSettingsShape = {
    packages?: unknown[];
    extensions?: unknown[];
    plugins?: unknown[];
    mcpServers?: Record<string, unknown>;
  };

  const settingsSources: Array<{ dir: string; source: string }> = [];
  if (cwd) {
    settingsSources.push({ dir: path.join(cwd, '.pi'), source: 'project' });
  }
  settingsSources.push({ dir: path.join(home, '.pi', 'agent'), source: 'pi' });

  const plugins: SlashCatalogItem[] = [];
  const seenPlugins = new Set<string>();
  const mcps: SlashCatalogItem[] = [];
  const seenMcps = new Set<string>();

  for (const entry of settingsSources) {
    const piSettings = readJsonSafe<PiSettingsShape>(path.join(entry.dir, 'settings.json'));
    for (const list of [piSettings?.packages, piSettings?.extensions, piSettings?.plugins]) {
      if (!Array.isArray(list)) continue;
      for (const raw of list) {
        const name = typeof raw === 'string' ? raw : String((raw as any)?.name || '');
        if (!name || seenPlugins.has(name.toLowerCase())) continue;
        seenPlugins.add(name.toLowerCase());
        plugins.push({
          id: name,
          name,
          description: t('Pi 扩展/包', 'Pi Extension/Package'),
          category: 'plugin',
          insertText: `/${name} `,
          source: entry.source,
          enabled: true,
        });
      }
    }

    const piMcp = readJsonSafe<{ mcpServers?: Record<string, unknown> }>(
      path.join(entry.dir, 'mcp.json')
    );
    collectMcpFromMap(piMcp?.mcpServers, entry.source, mcps, seenMcps);
    collectMcpFromMap(piSettings?.mcpServers, entry.source, mcps, seenMcps);
  }

  return [
    ...skills,
    ...plugins.sort((a, b) => a.name.localeCompare(b.name)),
    ...mcps.sort((a, b) => a.name.localeCompare(b.name)),
  ];
}

export function discoverSlashCatalog(
  rawAgentId: string,
  cwd?: string,
  homeDir: string = os.homedir()
): SlashCatalogResponse {
  const agentId = normalizeProviderId(rawAgentId || 'claude-code');
  const cleanCwd = cwd?.trim() ? cwd.trim() : undefined;

  let items: SlashCatalogItem[];
  switch (agentId) {
    case 'claude-code':
      items = discoverClaudeCatalog(homeDir, cleanCwd);
      break;
    case 'codex':
      items = discoverCodexCatalog(homeDir, cleanCwd);
      break;
    case 'opencode':
      items = discoverOpenCodeCatalog(homeDir, cleanCwd);
      break;
    case 'antigravity':
      items = discoverAntigravityCatalog(homeDir, cleanCwd);
      break;
    case 'cursor':
      items = discoverCursorCatalog(homeDir, cleanCwd);
      break;
    case 'pi':
      items = discoverPiCatalog(homeDir, cleanCwd);
      break;
    default:
      items = discoverClaudeCatalog(homeDir, cleanCwd);
      break;
  }

  return {
    agentId,
    cwd: cleanCwd,
    items,
  };
}
