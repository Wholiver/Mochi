import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { execFileSync, spawn } from 'child_process';
import { normalizeProviderId } from '../discovery/sessionOptionCatalog.js';

const SAFE_ID_PATTERN = /^[a-zA-Z0-9_-]+$/;
const TITLE_GEN_TIMEOUT_MS = 25000;
const TITLE_GEN_MAX_BUFFER = 256 * 1024;
export const TITLE_GEN_PROMPT_PREFIX = 'Generate a concise 4-10 word conversation title';

function runCliWithIgnoredStdin(
  binaryPath: string,
  args: string[],
  timeoutMs: number
): Promise<string> {
  return new Promise((resolve, reject) => {
    const child = spawn(binaryPath, args, {
      stdio: ['ignore', 'pipe', 'pipe'],
      cwd: os.tmpdir(),
      env: { ...process.env, NO_COLOR: '1' },
    });
    child.stderr?.resume();

    let stdout = '';
    let settled = false;

    const timer = setTimeout(() => {
      if (settled) return;
      settled = true;
      try {
        child.kill('SIGKILL');
      } catch {
        // Ignore kill errors
      }
      reject(new Error(`Title generation timed out after ${timeoutMs}ms`));
    }, timeoutMs);

    child.stdout?.on('data', (chunk: Buffer | string) => {
      if (stdout.length >= TITLE_GEN_MAX_BUFFER) return;
      stdout += chunk.toString();
    });

    child.on('error', (err) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      reject(err);
    });

    child.on('close', (code) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      if (code === 0) {
        resolve(stdout);
      } else {
        reject(new Error(`Title generation exited with code ${code}`));
      }
    });
  });
}

function querySqliteSingleValue(dbPath: string, sql: string): string | null {
  if (!fs.existsSync(dbPath)) return null;
  try {
    const out = execFileSync('sqlite3', ['-readonly', dbPath, sql], {
      encoding: 'utf8',
      timeout: 1500,
    }).trim();
    return out.length > 0 ? out : null;
  } catch {
    return null;
  }
}

function resolveCodexTitle(providerSessionId: string): string | null {
  if (!SAFE_ID_PATTERN.test(providerSessionId)) return null;
  const dbPath = path.join(os.homedir(), '.codex', 'state_5.sqlite');
  const sql = `SELECT COALESCE(NULLIF(TRIM(name), ''), NULLIF(TRIM(title), '')) FROM threads WHERE id = '${providerSessionId}' LIMIT 1;`;
  return querySqliteSingleValue(dbPath, sql);
}

function resolveOpenCodeTitle(providerSessionId: string): string | null {
  if (!SAFE_ID_PATTERN.test(providerSessionId)) return null;
  const dbPath = path.join(os.homedir(), '.local', 'share', 'opencode', 'opencode.db');
  const sql = `SELECT NULLIF(TRIM(title), '') FROM session WHERE id = '${providerSessionId}' LIMIT 1;`;
  const title = querySqliteSingleValue(dbPath, sql);
  if (!title || /^New session\b/i.test(title)) return null;
  return title;
}

function resolveClaudeTitle(providerSessionId: string): string | null {
  if (!SAFE_ID_PATTERN.test(providerSessionId)) return null;
  const projectsDir = path.join(os.homedir(), '.claude', 'projects');
  if (!fs.existsSync(projectsDir)) return null;

  try {
    const dirs = fs.readdirSync(projectsDir, { withFileTypes: true });
    for (const dir of dirs) {
      if (!dir.isDirectory()) continue;
      const candidate = path.join(projectsDir, dir.name, `${providerSessionId}.jsonl`);
      if (!fs.existsSync(candidate)) continue;

      const content = fs.readFileSync(candidate, 'utf8');
      const lines = content.split('\n');
      let latestTitle: string | null = null;
      for (let i = lines.length - 1; i >= 0; i--) {
        const line = lines[i].trim();
        if (!line) continue;
        try {
          const parsed = JSON.parse(line);
          if (parsed?.type === 'custom-title' && typeof parsed.customTitle === 'string' && parsed.customTitle.trim()) {
            return parsed.customTitle.trim();
          }
          if (!latestTitle && parsed?.type === 'summary' && typeof parsed.summary === 'string' && parsed.summary.trim()) {
            latestTitle = parsed.summary.trim();
          }
        } catch {
          // Ignore malformed partial lines
        }
      }
      return latestTitle;
    }
  } catch {
    return null;
  }
  return null;
}

/**
 * Resolves the session title generated/stored by the underlying agent CLI
 * (Codex, OpenCode, Claude Code) using its provider session/thread ID.
 */
export function resolveAgentSessionTitle(
  providerId: string,
  providerSessionId?: string | null
): string | null {
  if (!providerSessionId) return null;
  const trimmedId = providerSessionId.trim();
  if (!trimmedId) return null;

  switch (normalizeProviderId(providerId)) {
    case 'codex':
      return resolveCodexTitle(trimmedId);
    case 'opencode':
      return resolveOpenCodeTitle(trimmedId);
    case 'claude-code':
      return resolveClaudeTitle(trimmedId);
    default:
      return null;
  }
}

function cleanGeneratedTitle(raw: string): string | null {
  const firstLine = raw
    .split(/\r?\n/)
    .map((l) => l.trim())
    .find((l) => l.length > 0 && !l.startsWith('```'));
  if (!firstLine) return null;
  const cleaned = firstLine
    .replace(/^#+\s*/, '')
    .replace(/^["'「『]+|["'」』.。!！?？]+$/g, '')
    .trim();
  if (!cleaned) return null;
  return cleaned.length > 28 ? `${cleaned.slice(0, 27)}…` : cleaned;
}

function normalizeForPromptComparison(text: string): string {
  return text
    .replace(/\r?\n/g, ' ')
    .replace(/\s+/g, ' ')
    .replace(/^["'「『#]+|["'」』.。!！?？…]+$/g, '')
    .trim();
}

function isSameAsPrompt(nativeTitle: string, userPrompt: string): boolean {
  const normTitle = normalizeForPromptComparison(nativeTitle);
  const normPrompt = normalizeForPromptComparison(userPrompt);
  if (!normTitle || !normPrompt) return false;
  if (normTitle === normPrompt) return true;
  return normTitle.length >= 10 && normPrompt.startsWith(normTitle);
}

function buildTitleGenArgs(providerId: string, instruction: string): string[] | null {
  switch (normalizeProviderId(providerId)) {
    case 'codex':
      return ['exec', '--skip-git-repo-check', '--ephemeral', '-c', 'model_reasoning_effort="low"', instruction];
    case 'claude-code':
      return ['-p', '--no-session-persistence', instruction];
    default:
      // Providers without an ephemeral/no-persistence flag (e.g. opencode, antigravity)
      // would pollute the user's session history DB on every title generation call.
      return null;
  }
}

/**
 * Resolves a native agent title first; if the agent CLI didn't produce one
 * distinct from the user's raw prompt, asks the corresponding agent CLI to
 * generate a concise summary title (falling back to other installed CLIs if needed).
 */
export async function generateAgentSessionTitle(params: {
  providerId: string;
  providerSessionId?: string | null;
  binaryPath?: string | null;
  fallbackProviders?: Array<{ providerId: string; binaryPath: string }>;
  userPrompt?: string;
  assistantReply?: string;
}): Promise<string | null> {
  const {
    providerId,
    providerSessionId,
    binaryPath,
    fallbackProviders = [],
    userPrompt = '',
    assistantReply = '',
  } = params;
  const nativeTitle = resolveAgentSessionTitle(providerId, providerSessionId);
  const trimmedPrompt = userPrompt.trim();
  if (nativeTitle && !isSameAsPrompt(nativeTitle, trimmedPrompt)) {
    return nativeTitle;
  }

  if (!trimmedPrompt || trimmedPrompt.startsWith(TITLE_GEN_PROMPT_PREFIX)) {
    return nativeTitle;
  }

  const replyPart = assistantReply.trim().slice(0, 400);
  const snippet = replyPart
    ? `User: ${trimmedPrompt.slice(0, 300)}\nAssistant: ${replyPart}`
    : `User: ${trimmedPrompt.slice(0, 400)}`;
  const instruction =
    `${TITLE_GEN_PROMPT_PREFIX} in the same language as the user. Output ONLY the title text, no quotes or extra explanation.\n\n` +
    snippet;

  const candidates: Array<{ providerId: string; binaryPath: string }> = [];
  if (binaryPath) {
    candidates.push({ providerId, binaryPath });
  }
  for (const fb of fallbackProviders) {
    if (fb.binaryPath && !candidates.some((c) => c.providerId === fb.providerId)) {
      candidates.push(fb);
    }
  }

  for (const candidate of candidates) {
    const args = buildTitleGenArgs(candidate.providerId, instruction);
    if (!args) continue;
    try {
      const stdout = await runCliWithIgnoredStdin(candidate.binaryPath, args, TITLE_GEN_TIMEOUT_MS);
      const cleaned = cleanGeneratedTitle(stdout);
      if (cleaned) return cleaned;
    } catch {
      // Try next fallback provider
    }
  }

  return nativeTitle;
}
