import * as fs from 'fs';
import { t } from '../i18n.js';
import * as os from 'os';
import * as path from 'path';
import { execFileSync } from 'child_process';
import { TITLE_GEN_PROMPT_PREFIX } from './sessionTitle.js';

export interface HarvestedThinking {
  content: string;
  duration: number;
  isComplete: boolean;
}

export interface HarvestedToolCall {
  id: string;
  tool: string;
  summary: string;
  status: 'running' | 'completed' | 'failed';
  duration: number;
  output?: string;
}

export interface HarvestedMessage {
  id?: string;
  role: 'user' | 'assistant';
  content: string;
  timestamp?: string;
  thinking?: HarvestedThinking;
  toolCalls?: HarvestedToolCall[];
  workDuration?: number;
}

function summarizeToolInput(rawInput: unknown): string {
  if (!rawInput) return '';
  let obj: Record<string, unknown> | null = null;
  if (typeof rawInput === 'string') {
    const trimmed = rawInput.trim();
    if (!trimmed) return '';
    try {
      const parsed = JSON.parse(trimmed);
      if (parsed && typeof parsed === 'object') {
        obj = parsed as Record<string, unknown>;
      }
    } catch {
      return trimmed.length > 80 ? trimmed.slice(0, 79) + '…' : trimmed;
    }
  } else if (typeof rawInput === 'object') {
    obj = rawInput as Record<string, unknown>;
  }
  if (!obj) return '';
  const priorityKeys = ['command', 'cmd', 'file_path', 'path', 'pattern', 'query', 'url', 'filePath'];
  for (const k of priorityKeys) {
    const v = obj[k];
    if (typeof v === 'string' && v.trim()) {
      const s = v.trim().replace(/\s+/g, ' ');
      return s.length > 80 ? s.slice(0, 79) + '…' : s;
    }
  }
  for (const v of Object.values(obj)) {
    if (typeof v === 'string' && v.trim()) {
      const s = v.trim().replace(/\s+/g, ' ');
      return s.length > 80 ? s.slice(0, 79) + '…' : s;
    }
  }
  return '';
}

function truncateToolOutput(raw: unknown): string | undefined {
  if (typeof raw !== 'string') {
    if (Array.isArray(raw)) {
      const joined = raw
        .map((b: any) => (typeof b?.text === 'string' ? b.text : typeof b === 'string' ? b : ''))
        .filter(Boolean)
        .join('\n');
      if (!joined) return undefined;
      return joined.length > 300 ? joined.slice(0, 300) + '...' : joined;
    }
    return undefined;
  }
  const t = raw.trim();
  if (!t) return undefined;
  return t.length > 300 ? t.slice(0, 300) + '...' : t;
}

export interface DiscoveredAgentSession {
  id: string;
  providerId: 'codex' | 'claude-code' | 'opencode' | string;
  providerSessionId: string;
  title: string;
  cwd: string;
  createdAt: number;
  updatedAt: number;
  messages: HarvestedMessage[];
}

export interface DetectAgentSessionsOptions {
  workspacePath?: string;
  providerIds?: string[];
  limit?: number;
}

export interface DetectAgentSessionsResult {
  sessions: DiscoveredAgentSession[];
  activeIdsByProvider: Record<string, string[]>;
}

const INJECTED_PREFIXES = [
  '# AGENTS.md instructions',
  '<environment_context>',
  '<recommended_plugins>',
  '<permissions instructions>',
  '<collaboration_mode>',
  '<app-context>',
  '<user_instructions>',
  '<turn_aborted>',
  '<INSTRUCTIONS>',
  'caveman-mode:',
  '<local-command-',
  '<command-name>',
];

function isInjectedSystemMessage(raw?: string | null): boolean {
  if (!raw) return false;
  const trimmed = raw.trimStart();
  return INJECTED_PREFIXES.some((prefix) => trimmed.startsWith(prefix));
}

export function isInternalHelperPrompt(raw?: string | null): boolean {
  if (!raw) return false;
  return raw.trimStart().startsWith(TITLE_GEN_PROMPT_PREFIX);
}

export function isInternalHelperSessionMessages(messages: HarvestedMessage[]): boolean {
  const firstUser = messages.find((m) => m.role === 'user');
  return Boolean(firstUser && isInternalHelperPrompt(firstUser.content));
}

/**
 * Normalizes a path for consistent cross-platform and case-insensitive comparison on macOS.
 */
function normalizePath(rawPath?: string | null): string | null {
  if (!rawPath) return null;
  let p = rawPath.trim();
  if (!p) return null;
  if (p.startsWith('~')) {
    p = path.join(os.homedir(), p.slice(1));
  }
  try {
    p = path.resolve(p);
  } catch {
    // Keep unresolvable paths as is
  }
  return p.normalize('NFC').replace(/[/\\]+$/, '').toLowerCase();
}

/**
 * Checks whether sessionCwd matches the target workspace directory.
 * If targetWorkspace is omitted or empty, matches all.
 */
export function isPathMatching(sessionCwd: string, targetWorkspace?: string | null): boolean {
  if (!targetWorkspace || !targetWorkspace.trim()) {
    return true;
  }
  const normSession = normalizePath(sessionCwd);
  const normTarget = normalizePath(targetWorkspace);
  if (!normSession || !normTarget) {
    return true;
  }
  const normHome = normalizePath(os.homedir());
  if (normTarget === normHome) {
    return true;
  }
  if (normSession === normTarget || normSession.startsWith(normTarget + path.sep)) {
    return true;
  }
  // Allow parent match only when sessionCwd is a real project directory (not `/` or `~`)
  if (normSession !== normHome && normSession.length > 1) {
    return normTarget.startsWith(normSession + path.sep);
  }
  return false;
}

function cleanTitle(raw?: string | null, fallback = t('新对话', 'New Chat')): string {
  if (!raw) return fallback;
  const firstLine = raw
    .split(/\r?\n/)
    .map((l) => l.trim())
    .find((l) => l.length > 0 && !l.startsWith('```') && !l.startsWith('#!'));
  if (!firstLine) return fallback;
  const cleaned = firstLine
    .replace(/^#+\s*/, '')
    .replace(/^["'「『]+|["'」』.。!！?？]+$/g, '')
    .trim();
  if (!cleaned) return fallback;
  return cleaned.length > 36 ? `${cleaned.slice(0, 35)}…` : cleaned;
}

// ============================================================================
// 1. Codex Harvester
// ============================================================================

function harvestCodexRollout(rolloutPath: string): HarvestedMessage[] {
  if (!fs.existsSync(rolloutPath)) return [];
  try {
    const content = fs.readFileSync(rolloutPath, 'utf8');
    const lines = content.split(/\r?\n/);
    const eventMsgs: HarvestedMessage[] = [];
    const responseMsgs: HarvestedMessage[] = [];

    let pendingThinking: string[] = [];
    let pendingTools: HarvestedToolCall[] = [];
    const toolById = new Map<string, HarvestedToolCall>();

    const flushPendingAssistant = (timestamp?: string) => {
      if (pendingThinking.length === 0 && pendingTools.length === 0) return;
      eventMsgs.push({
        role: 'assistant',
        content: '',
        timestamp,
        ...(pendingThinking.length > 0
          ? { thinking: { content: pendingThinking.join('\n\n'), duration: 0.5, isComplete: true } }
          : {}),
        ...(pendingTools.length > 0 ? { toolCalls: pendingTools } : {}),
      });
      pendingThinking = [];
      pendingTools = [];
    };

    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      try {
        const item = JSON.parse(trimmed);
        if (item.type === 'event_msg' && item.payload) {
          const payload = item.payload;
          if (payload.type === 'user_message' && typeof payload.message === 'string') {
            const text = payload.message.trim();
            if (text && !isInjectedSystemMessage(text)) {
              flushPendingAssistant(item.timestamp);
              eventMsgs.push({
                role: 'user',
                content: text,
                timestamp: item.timestamp,
              });
            }
          } else if (payload.type === 'agent_reasoning' && typeof payload.text === 'string') {
            const t = payload.text.trim();
            if (t) pendingThinking.push(t);
          } else if (payload.type === 'agent_message' && typeof payload.message === 'string') {
            const text = payload.message.trim();
            if (text) {
              const msg: HarvestedMessage = {
                role: 'assistant',
                content: text,
                timestamp: item.timestamp,
              };
              if (pendingThinking.length > 0) {
                msg.thinking = { content: pendingThinking.join('\n\n'), duration: 0.5, isComplete: true };
                pendingThinking = [];
              }
              if (pendingTools.length > 0) {
                msg.toolCalls = pendingTools;
                pendingTools = [];
              }
              eventMsgs.push(msg);
            }
          } else if (payload.type === 'task_complete' && typeof payload.duration_ms === 'number') {
            flushPendingAssistant(item.timestamp);
            const lastAssistant = [...eventMsgs].reverse().find((m) => m.role === 'assistant');
            if (lastAssistant) {
              lastAssistant.workDuration = Math.max(0.1, Math.round((payload.duration_ms / 1000) * 10) / 10);
            }
          }
        } else if (item.type === 'response_item' && item.payload) {
          const p = item.payload;
          if ((p.type === 'function_call' || p.type === 'custom_tool_call') && typeof p.name === 'string') {
            const callId = (typeof p.call_id === 'string' && p.call_id) || (typeof p.id === 'string' && p.id) || `tool-${pendingTools.length}`;
            const tc: HarvestedToolCall = {
              id: callId,
              tool: p.name,
              summary: summarizeToolInput(p.arguments ?? p.input),
              status: 'completed',
              duration: 0.2,
            };
            pendingTools.push(tc);
            toolById.set(callId, tc);
          } else if ((p.type === 'function_call_output' || p.type === 'custom_tool_call_output') && typeof p.call_id === 'string') {
            const existing = toolById.get(p.call_id);
            if (existing) {
              existing.output = truncateToolOutput(p.output);
            }
          } else if (p.type === 'message' && (p.role === 'user' || p.role === 'assistant')) {
            const contentBlocks = Array.isArray(p.content) ? p.content : [];
            const textParts = contentBlocks
              .filter((b: any) => b && (b.type === 'input_text' || b.type === 'output_text') && typeof b.text === 'string')
              .map((b: any) => b.text as string);
            const joined = textParts.join('\n').trim();
            if (joined && !isInjectedSystemMessage(joined)) {
              const last = responseMsgs[responseMsgs.length - 1];
              if (!last || last.content !== joined) {
                responseMsgs.push({
                  role: p.role,
                  content: joined,
                  timestamp: item.timestamp,
                });
              }
            }
          }
        }
      } catch {
        // Skip malformed lines
      }
    }
    flushPendingAssistant();
    return eventMsgs.length > 0 ? eventMsgs : responseMsgs;
  } catch {
    return [];
  }
}

interface ProviderHarvestResult {
  sessions: DiscoveredAgentSession[];
  activeIds: string[];
}

function harvestCodexSessions(targetWorkspace?: string, limit = 50): ProviderHarvestResult {
  const dbPath = path.join(os.homedir(), '.codex', 'state_5.sqlite');
  if (!fs.existsSync(dbPath)) return { sessions: [], activeIds: [] };

  try {
    const sql = `SELECT id, title, name, preview, first_user_message, cwd, created_at, updated_at, rollout_path FROM threads WHERE archived = 0 ORDER BY updated_at DESC;`;
    const out = execFileSync('sqlite3', ['-json', dbPath, sql], {
      encoding: 'utf8',
      timeout: 3000,
    }).trim();
    if (!out) return { sessions: [], activeIds: [] };

    const rows: Array<{
      id: string;
      title?: string;
      name?: string;
      preview?: string;
      first_user_message?: string;
      cwd?: string;
      created_at?: number;
      updated_at?: number;
      rollout_path?: string;
    }> = JSON.parse(out);

    const results: DiscoveredAgentSession[] = [];
    const activeIds: string[] = [];

    for (const row of rows) {
      if (!row.id || !row.cwd) continue;
      // If rollout_path is missing or deleted from disk, treat as deleted on platform.
      if (!row.rollout_path || !fs.existsSync(row.rollout_path)) continue;

      if (isInternalHelperPrompt(row.first_user_message)) continue;

      activeIds.push(row.id);

      if (results.length >= limit) continue;
      if (!isPathMatching(row.cwd, targetWorkspace)) continue;

      const messages = harvestCodexRollout(row.rollout_path);
      if (messages.length === 0 || isInternalHelperSessionMessages(messages)) {
        if (messages.length > 0) activeIds.pop();
        continue;
      }

      const safeFirstUser =
        row.first_user_message && !isInjectedSystemMessage(row.first_user_message)
          ? row.first_user_message
          : undefined;
      const safeRowTitle =
        row.title && !isInjectedSystemMessage(row.title) ? row.title : undefined;
      const rawTitle = row.name || safeRowTitle || safeFirstUser || messages[0]?.content;
      const title = cleanTitle(rawTitle, t('Codex 对话', 'Codex Chat'));
      const createdAt = (row.created_at || row.updated_at || Math.floor(Date.now() / 1000)) * 1000;
      const updatedAt = (row.updated_at || row.created_at || Math.floor(Date.now() / 1000)) * 1000;

      results.push({
        id: row.id,
        providerId: 'codex',
        providerSessionId: row.id,
        title,
        cwd: row.cwd,
        createdAt,
        updatedAt,
        messages,
      });
    }
    return { sessions: results, activeIds };
  } catch (err: any) {
    console.warn('[AgentSessionHarvester] Codex harvesting error:', err.message);
    return { sessions: [], activeIds: [] };
  }
}

// ============================================================================
// 2. Claude Code Harvester
// ============================================================================

function harvestClaudeSessionFile(
  filePath: string
): DiscoveredAgentSession | null {
  try {
    const filename = path.basename(filePath);
    if (filename.startsWith('agent-')) return null;
    const sessionId = filename.replace(/\.jsonl$/i, '');
    const stat = fs.statSync(filePath);
    const content = fs.readFileSync(filePath, 'utf8');
    const lines = content.split(/\r?\n/);

    let sessionCwd = '';
    let customTitle: string | null = null;
    let summaryTitle: string | null = null;
    let isSidechain = false;
    const messages: HarvestedMessage[] = [];

    let pendingThinkingParts: string[] = [];
    let pendingTools: HarvestedToolCall[] = [];
    const toolIndexById = new Map<string, number>();
    let pendingTimestamp: string | undefined;
    let turnStartMs: number | null = null;

    const parseTsMs = (ts?: string): number | null => {
      if (!ts) return null;
      const ms = Date.parse(ts);
      return Number.isFinite(ms) ? ms : null;
    };

    const flushPendingAssistant = (content: string, ts?: string) => {
      const thinkingText = pendingThinkingParts.join('\n\n').trim();
      const hasProcess = Boolean(thinkingText || pendingTools.length > 0);
      if (!content && !hasProcess) return;

      const endMs = parseTsMs(ts ?? pendingTimestamp);
      const workDuration =
        turnStartMs !== null && endMs !== null && endMs > turnStartMs
          ? (endMs - turnStartMs) / 1000
          : undefined;

      messages.push({
        role: 'assistant',
        content,
        timestamp: ts ?? pendingTimestamp,
        ...(thinkingText ? { thinking: { content: thinkingText, duration: 0, isComplete: true } } : {}),
        ...(pendingTools.length > 0 ? { toolCalls: pendingTools } : {}),
        ...(workDuration !== undefined ? { workDuration } : {}),
      });

      pendingThinkingParts = [];
      pendingTools = [];
      toolIndexById.clear();
      pendingTimestamp = undefined;
    };

    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      try {
        const item = JSON.parse(trimmed);
        if (item.isSidechain === true) {
          isSidechain = true;
        }
        if (!sessionCwd && typeof item.cwd === 'string' && item.cwd.trim()) {
          sessionCwd = item.cwd.trim();
        }
        if (item.type === 'custom-title' && typeof item.customTitle === 'string' && item.customTitle.trim()) {
          customTitle = item.customTitle.trim();
        }
        if (!summaryTitle && item.type === 'summary' && typeof item.summary === 'string' && item.summary.trim()) {
          summaryTitle = item.summary.trim();
        }
        if (item.type === 'user' && item.message && !item.isMeta) {
          const raw = item.message.content;
          if (Array.isArray(raw)) {
            const userTextParts: string[] = [];
            for (const b of raw) {
              if (b?.type === 'tool_result' && typeof b.tool_use_id === 'string') {
                const idx = toolIndexById.get(b.tool_use_id);
                if (idx !== undefined && pendingTools[idx]) {
                  const rawOut =
                    typeof b.content === 'string'
                      ? b.content
                      : Array.isArray(b.content)
                      ? b.content.map((c: any) => (typeof c?.text === 'string' ? c.text : '')).join('\n')
                      : '';
                  pendingTools[idx].output = truncateToolOutput(rawOut);
                  pendingTools[idx].status = b.is_error ? 'failed' : 'completed';
                }
              } else if (b?.type === 'text' && typeof b.text === 'string') {
                userTextParts.push(b.text);
              }
            }
            const trimmedText = userTextParts.join('').trim();
            if (trimmedText && !isInjectedSystemMessage(trimmedText)) {
              flushPendingAssistant('', item.timestamp);
              messages.push({
                role: 'user',
                content: trimmedText,
                timestamp: item.timestamp,
              });
              turnStartMs = parseTsMs(item.timestamp);
            }
          } else if (typeof raw === 'string') {
            const trimmedText = raw.trim();
            if (trimmedText && !isInjectedSystemMessage(trimmedText)) {
              flushPendingAssistant('', item.timestamp);
              messages.push({
                role: 'user',
                content: trimmedText,
                timestamp: item.timestamp,
              });
              turnStartMs = parseTsMs(item.timestamp);
            }
          }
        } else if (item.type === 'assistant' && item.message) {
          const raw = item.message.content;
          if (typeof item.timestamp === 'string') {
            pendingTimestamp = item.timestamp;
          }
          if (typeof raw === 'string') {
            const trimmedText = raw.trim();
            if (trimmedText) {
              flushPendingAssistant(trimmedText, item.timestamp);
            }
          } else if (Array.isArray(raw)) {
            const textParts: string[] = [];
            for (const b of raw) {
              if (b?.type === 'thinking' && typeof b.thinking === 'string') {
                const t = b.thinking.trim();
                if (t) pendingThinkingParts.push(t);
              } else if (b?.type === 'tool_use' && typeof b.name === 'string') {
                const callId = typeof b.id === 'string' && b.id ? b.id : `claude-${pendingTools.length}`;
                const tc: HarvestedToolCall = {
                  id: callId,
                  tool: b.name,
                  summary: summarizeToolInput(b.input),
                  status: 'completed',
                  duration: 0,
                };
                toolIndexById.set(callId, pendingTools.length);
                pendingTools.push(tc);
              } else if (b?.type === 'text' && typeof b.text === 'string') {
                textParts.push(b.text);
              }
            }
            const trimmedText = textParts.join('').trim();
            if (trimmedText) {
              flushPendingAssistant(trimmedText, item.timestamp);
            }
          }
        }
      } catch {
        // Skip malformed lines
      }
    }

    flushPendingAssistant('', pendingTimestamp);

    if (isSidechain || messages.length === 0 || isInternalHelperSessionMessages(messages)) {
      return null;
    }

    const rawTitle = customTitle || summaryTitle || messages[0]?.content;
    const title = cleanTitle(rawTitle, t('Claude Code 对话', 'Claude Code Chat'));
    const updatedAt = stat.mtimeMs;
    const createdAt = stat.birthtimeMs || updatedAt;

    return {
      id: sessionId,
      providerId: 'claude-code',
      providerSessionId: sessionId,
      title,
      cwd: sessionCwd || process.cwd(),
      createdAt,
      updatedAt,
      messages,
    };
  } catch {
    return null;
  }
}

function harvestClaudeSessions(targetWorkspace?: string, limit = 50): ProviderHarvestResult {
  const projectsDir = path.join(os.homedir(), '.claude', 'projects');
  if (!fs.existsSync(projectsDir)) return { sessions: [], activeIds: [] };

  const results: DiscoveredAgentSession[] = [];
  const activeIds: string[] = [];
  try {
    const projectEntries = fs.readdirSync(projectsDir, { withFileTypes: true });
    const jsonlFiles: Array<{ path: string; mtime: number }> = [];

    for (const pe of projectEntries) {
      if (!pe.isDirectory()) continue;
      const projPath = path.join(projectsDir, pe.name);
      try {
        const files = fs.readdirSync(projPath);
        for (const f of files) {
          if (!f.endsWith('.jsonl') || f.startsWith('agent-')) continue;
          const full = path.join(projPath, f);
          try {
            const st = fs.statSync(full);
            jsonlFiles.push({ path: full, mtime: st.mtimeMs });
          } catch {}
        }
      } catch {}
    }

    jsonlFiles.sort((a, b) => b.mtime - a.mtime);

    for (const f of jsonlFiles) {
      const session = harvestClaudeSessionFile(f.path);
      if (!session) continue;
      activeIds.push(session.providerSessionId);
      if (results.length >= limit) continue;
      if (session.cwd && !isPathMatching(session.cwd, targetWorkspace)) continue;
      results.push(session);
    }
    return { sessions: results, activeIds };
  } catch (err: any) {
    console.warn('[AgentSessionHarvester] Claude harvesting error:', err.message);
    return { sessions: [], activeIds: [] };
  }
}

// ============================================================================
// 3. OpenCode Harvester
// ============================================================================

function harvestOpenCodeSessions(targetWorkspace?: string, limit = 50): ProviderHarvestResult {
  const dbPath = path.join(os.homedir(), '.local', 'share', 'opencode', 'opencode.db');
  if (!fs.existsSync(dbPath)) return { sessions: [], activeIds: [] };

  try {
    const sql = `SELECT id, title, directory, time_created, time_updated FROM session WHERE time_archived IS NULL AND parent_id IS NULL ORDER BY time_updated DESC;`;
    const out = execFileSync('sqlite3', ['-json', dbPath, sql], {
      encoding: 'utf8',
      timeout: 3000,
    }).trim();
    if (!out) return { sessions: [], activeIds: [] };

    const rows: Array<{
      id: string;
      title?: string;
      directory?: string;
      time_created?: number;
      time_updated?: number;
    }> = JSON.parse(out);

    const results: DiscoveredAgentSession[] = [];
    const activeIds: string[] = [];

    for (const row of rows) {
      if (!row.id || !row.directory) continue;
      activeIds.push(row.id);

      if (results.length >= limit) continue;
      if (!isPathMatching(row.directory, targetWorkspace)) continue;

      // Extract messages grouped by message id
      const msgs: HarvestedMessage[] = [];
      try {
        const msgSql = `SELECT m.id as mid, json_extract(m.data, '$.role') as role, p.data as part_data, m.time_created as tc FROM message m JOIN part p ON m.id = p.message_id WHERE m.session_id = '${row.id.replace(/'/g, "''")}' ORDER BY m.time_created ASC, p.time_created ASC;`;
        const msgOut = execFileSync('sqlite3', ['-json', dbPath, msgSql], {
          encoding: 'utf8',
          timeout: 2000,
        }).trim();
        if (msgOut) {
          const partRows = JSON.parse(msgOut);
          const grouped = new Map<
            string,
            {
              role: 'user' | 'assistant';
              textParts: string[];
              thinkingParts: string[];
              toolCalls: HarvestedToolCall[];
              tc?: number;
              minStart?: number;
              maxEnd?: number;
            }
          >();
          for (const pr of partRows) {
            if (pr.role !== 'user' && pr.role !== 'assistant') continue;
            let entry = grouped.get(pr.mid);
            if (!entry) {
              entry = { role: pr.role, textParts: [], thinkingParts: [], toolCalls: [], tc: pr.tc };
              grouped.set(pr.mid, entry);
            }
            try {
              const parsed = JSON.parse(pr.part_data);
              const tStart = typeof parsed?.time?.start === 'number' ? parsed.time.start : undefined;
              const tEnd = typeof parsed?.time?.end === 'number' ? parsed.time.end : undefined;
              if (tStart !== undefined) {
                entry.minStart = entry.minStart === undefined ? tStart : Math.min(entry.minStart, tStart);
              }
              if (tEnd !== undefined) {
                entry.maxEnd = entry.maxEnd === undefined ? tEnd : Math.max(entry.maxEnd, tEnd);
              }

              if (parsed?.type === 'reasoning' && typeof parsed.text === 'string') {
                const t = parsed.text.trim();
                if (t) entry.thinkingParts.push(t);
              } else if (parsed?.type === 'tool') {
                const toolName = typeof parsed.tool === 'string' && parsed.tool ? parsed.tool : 'tool';
                const state = parsed.state || {};
                const summary =
                  typeof state.title === 'string' && state.title.trim()
                    ? state.title.trim()
                    : summarizeToolInput(state.input);
                const duration =
                  typeof state.time?.start === 'number' &&
                  typeof state.time?.end === 'number' &&
                  state.time.end > state.time.start
                    ? (state.time.end - state.time.start) / 1000
                    : 0;
                const status: 'completed' | 'failed' = state.status === 'error' ? 'failed' : 'completed';
                const output = typeof state.output === 'string' ? truncateToolOutput(state.output) : undefined;
                entry.toolCalls.push({
                  id: typeof parsed.callID === 'string' && parsed.callID ? parsed.callID : `oc-${entry.toolCalls.length}`,
                  tool: toolName,
                  summary,
                  status,
                  duration,
                  ...(output ? { output } : {}),
                });
              } else if (typeof parsed?.text === 'string') {
                const t = parsed.text.trim();
                if (t) entry.textParts.push(t);
              }
            } catch {}
          }
          for (const entry of grouped.values()) {
            const joined = entry.textParts.join('\n').trim();
            const thinkingText = entry.thinkingParts.join('\n\n').trim();
            const hasProcess = Boolean(thinkingText || entry.toolCalls.length > 0);
            if (joined || hasProcess) {
              const workDuration =
                entry.minStart !== undefined && entry.maxEnd !== undefined && entry.maxEnd > entry.minStart
                  ? (entry.maxEnd - entry.minStart) / 1000
                  : undefined;
              msgs.push({
                role: entry.role,
                content: joined,
                timestamp: entry.tc ? new Date(entry.tc).toISOString() : undefined,
                ...(thinkingText ? { thinking: { content: thinkingText, duration: 0, isComplete: true } } : {}),
                ...(entry.toolCalls.length > 0 ? { toolCalls: entry.toolCalls } : {}),
                ...(workDuration !== undefined ? { workDuration } : {}),
              });
            }
          }
        }
      } catch {}

      if (msgs.length === 0 || isInternalHelperSessionMessages(msgs)) {
        if (msgs.length > 0) activeIds.pop();
        continue;
      }

      const usableRowTitle =
        row.title && !/^New session\b/i.test(row.title.trim()) ? row.title : undefined;
      const title = cleanTitle(usableRowTitle || msgs[0]?.content, t('OpenCode 对话', 'OpenCode Chat'));
      const createdAt = row.time_created || Date.now();
      const updatedAt = row.time_updated || createdAt;

      results.push({
        id: row.id,
        providerId: 'opencode',
        providerSessionId: row.id,
        title,
        cwd: row.directory,
        createdAt,
        updatedAt,
        messages: msgs,
      });
    }
    return { sessions: results, activeIds };
  } catch (err: any) {
    console.warn('[AgentSessionHarvester] OpenCode harvesting error:', err.message);
    return { sessions: [], activeIds: [] };
  }
}

// ============================================================================
// Main Aggregate Harvester
// ============================================================================

export async function detectAgentSessionsWithMeta(
  options: DetectAgentSessionsOptions = {}
): Promise<DetectAgentSessionsResult> {
  const { workspacePath, providerIds, limit = 50 } = options;
  const providers = providerIds && providerIds.length > 0 ? providerIds : ['codex', 'claude-code', 'opencode'];

  const all: DiscoveredAgentSession[] = [];
  const activeIdsByProvider: Record<string, string[]> = {};

  if (providers.includes('codex')) {
    const res = harvestCodexSessions(workspacePath, limit);
    all.push(...res.sessions);
    activeIdsByProvider['codex'] = res.activeIds;
  }
  if (providers.includes('claude-code') || providers.includes('claude')) {
    const res = harvestClaudeSessions(workspacePath, limit);
    all.push(...res.sessions);
    activeIdsByProvider['claude-code'] = res.activeIds;
  }
  if (providers.includes('opencode')) {
    const res = harvestOpenCodeSessions(workspacePath, limit);
    all.push(...res.sessions);
    activeIdsByProvider['opencode'] = res.activeIds;
  }

  // Sort descending by recency
  all.sort((a, b) => b.updatedAt - a.updatedAt);
  return { sessions: all, activeIdsByProvider };
}

export async function detectAgentSessions(
  options: DetectAgentSessionsOptions = {}
): Promise<DiscoveredAgentSession[]> {
  const { limit = 50 } = options;
  const res = await detectAgentSessionsWithMeta(options);
  return res.sessions.slice(0, Math.max(limit * 3, 150));
}
