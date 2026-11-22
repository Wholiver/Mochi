/**
 * Shared CLI output sanitization for Chat UI.
 * Drops process banners, model-manager ERROR spam, and Electron noise so only
 * user-facing agent replies reach text_delta / narrate.
 */

const NOISE_LINE_PATTERNS: RegExp[] = [
  /^\d{4}-\d{2}-\d{2}T[\d:.]+Z\s+(ERROR|WARN|WARNING|INFO|DEBUG)\b/i,
  /\bcodex_models_manager::/i,
  /^OpenAI Codex v/i,
  /^--------+$/,
  /^(workdir|model|provider|approval|sandbox|reasoning effort|reasoning summaries|session id)\s*:/i,
  /^tokens used$/i,
  /^Reading additional input from stdin/i,
  /^Warning: '.*' is not in the list of known options/i,
  /^\[main \d{4}-\d{2}-\d{2}T.*\] PolicyConfiguration/i,
  /^\[main \d{4}-\d{2}-\d{2}T.*\]/i,
  /^ExperimentalWarning:/i,
  /^\(node:\d+\)\s/i,
  /^DeprecationWarning:/i,
  /^npm WARN/i,
];

/** Soft Codex item.error messages that should not become chat bubbles. */
const SOFT_WARNING_PATTERNS: RegExp[] = [
  /Model metadata for .* not found/i,
  /Skill descriptions were shortened/i,
  /Defaulting to fallback metadata/i,
  /degrade performance/i,
];

export function isNoiseLine(line: string): boolean {
  const trimmed = line.trim();
  if (!trimmed) return true;
  return NOISE_LINE_PATTERNS.some((re) => re.test(trimmed));
}

export function isSoftWarningMessage(message: string): boolean {
  return SOFT_WARNING_PATTERNS.some((re) => re.test(message));
}

/**
 * Filter a multi-line chunk. Returns remaining user-visible text (may be empty).
 * Keeps internal newlines for non-noise lines.
 */
export function filterCliNoiseChunk(chunk: string): string {
  if (!chunk) return '';
  const endsWithNewline = chunk.endsWith('\n');
  const lines = chunk.split('\n');
  // If chunk ends with \n, last split element is ''; keep that semantics
  const kept: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const isLast = i === lines.length - 1;
    if (isLast && line === '' && endsWithNewline) {
      // trailing newline marker — only keep if we already kept something
      if (kept.length > 0) kept.push('');
      continue;
    }
    if (isNoiseLine(line)) continue;
    kept.push(line);
  }
  if (kept.length === 0) return '';
  let out = kept.join('\n');
  if (endsWithNewline && !out.endsWith('\n') && kept[kept.length - 1] !== '') {
    out += '\n';
  }
  return out;
}

/**
 * Codex plain-text transcript parser (fallback when --json unavailable).
 * Emits only the agent reply after a standalone `codex` marker line.
 */
export class CodexTranscriptExtractor {
  private mode: 'skip' | 'reply' = 'skip';
  private pending = '';

  public push(chunk: string): string {
    this.pending += chunk;
    const lines = this.pending.split('\n');
    this.pending = lines.pop() ?? '';
    const kept: string[] = [];
    for (const line of lines) {
      const piece = this.consumeLine(line);
      if (piece !== null) kept.push(piece);
    }
    return kept.length ? kept.join('\n') + '\n' : '';
  }

  public flush(): string {
    if (!this.pending) return '';
    const line = this.pending;
    this.pending = '';
    const piece = this.consumeLine(line);
    return piece !== null ? piece : '';
  }

  /** null = drop line; string = keep (may be empty string for blank reply lines) */
  private consumeLine(line: string): string | null {
    const trimmed = line.trim();
    if (trimmed === 'codex') {
      this.mode = 'reply';
      return null;
    }
    if (trimmed === 'tokens used' || /^tokens used\b/i.test(trimmed)) {
      this.mode = 'skip';
      return null;
    }
    if (this.mode !== 'reply') return null;
    if (isNoiseLine(line)) return null;
    return line;
  }
}

export type CodexJsonEmit =
  | { kind: 'text'; text: string }
  | { kind: 'error'; message: string }
  | { kind: 'session'; id: string }
  | { kind: 'thinking'; content: string; duration?: number }
  | {
      kind: 'tool_call';
      callId: string;
      tool: string;
      summary: string;
      status: 'running' | 'completed' | 'failed';
      duration?: number;
      output?: string;
    }
  | { kind: 'ignore' };

export function formatArgsSummary(args: any): string {
  if (!args) return '';
  if (typeof args === 'string') return args;
  if (typeof args !== 'object') return String(args);
  if (typeof args.command === 'string') return args.command;
  if (typeof args.cmd === 'string') return args.cmd;
  if (typeof args.path === 'string') return args.path;
  if (typeof args.file_path === 'string') return args.file_path;
  if (typeof args.pattern === 'string') return args.pattern;
  if (typeof args.query === 'string') return args.query;
  if (typeof args.title === 'string') return args.title;
  try {
    const keys = Object.keys(args);
    if (keys.length === 0) return '';
    if (keys.length === 1) {
      if (args[keys[0]] === undefined) return '';
      return `${keys[0]}: ${JSON.stringify(args[keys[0]])}`;
    }
    return Object.entries(args)
      .map(([k, v]) => `${k}: ${typeof v === 'string' ? v : JSON.stringify(v)}`)
      .join(', ');
  } catch {
    return '';
  }
}

/** Parse one Codex `exec --json` NDJSON object into a chat-facing emit. */
export function classifyCodexJsonEvent(item: any): CodexJsonEmit {
  if (!item || typeof item !== 'object') return { kind: 'ignore' };

  // Orca-style provider session capture: thread.started → resume target
  const threadId =
    (typeof item.thread_id === 'string' && item.thread_id) ||
    (typeof item.session_id === 'string' && item.session_id) ||
    (item.type === 'thread.started' && typeof item.id === 'string' && item.id) ||
    '';
  if (
    (item.type === 'thread.started' || item.type === 'session.created' || item.type === 'thread.created') &&
    threadId
  ) {
    return { kind: 'session', id: threadId };
  }

  // item.completed with nested item
  const nested = item.type === 'item.completed' || item.type === 'item.started' ? (item.item || item) : item;
  if (!nested || typeof nested !== 'object') return { kind: 'ignore' };

  // Thinking / Reasoning detection
  if (
    nested.type === 'reasoning' ||
    nested.type === 'thought' ||
    nested.type === 'plan' ||
    item.type === 'reasoning' ||
    item.type === 'thought'
  ) {
    const text = nested.text || nested.summary || nested.content || item.text || item.summary || item.content || '';
    if (typeof text === 'string' && text.trim()) {
      return { kind: 'thinking', content: text };
    }
  }

  // Tool Call detection: command_execution, tool_call, function_call, file_change
  if (
    nested.type === 'command_execution' ||
    nested.type === 'tool_call' ||
    nested.type === 'function_call' ||
    nested.type === 'file_change' ||
    item.type === 'command_execution' ||
    item.type === 'tool_call'
  ) {
    const target = (nested.type ? nested : item) || {};
    const callId = String(target.id || target.call_id || target.callId || `codex-tool-${Date.now()}`);
    const tool = String(target.name || target.tool || (target.type === 'command_execution' ? 'bash' : 'tool'));
    const summary = formatArgsSummary(target.arguments || target.args || target.input || (target.command ? { command: target.command } : undefined));
    const isStarted = item.type === 'item.started' || target.status === 'running' || target.status === 'in_progress';
    if (isStarted) {
      return {
        kind: 'tool_call',
        callId,
        tool,
        summary,
        status: 'running',
      };
    } else {
      const isFailed = target.exit_code !== undefined ? target.exit_code !== 0 : Boolean(target.error);
      const rawOutput = target.output || target.aggregated_output || target.result || target.error || '';
      const output = typeof rawOutput === 'string' ? rawOutput.slice(0, 300) : JSON.stringify(rawOutput).slice(0, 300);
      return {
        kind: 'tool_call',
        callId,
        tool,
        summary,
        status: isFailed ? 'failed' : 'completed',
        output,
      };
    }
  }

  if (nested.type === 'agent_message') {
    const text = nested.text || nested.content || '';
    if (typeof text === 'string' && text.length > 0) {
      return { kind: 'text', text };
    }
    return { kind: 'ignore' };
  }

  if (nested.type === 'error') {
    const message = String(nested.message || nested.error || '');
    if (!message || isSoftWarningMessage(message) || isNoiseLine(message)) {
      return { kind: 'ignore' };
    }
    return { kind: 'error', message };
  }

  // Some builds emit message directly
  if (item.type === 'agent_message' || item.type === 'message') {
    const text = item.text || item.content || item.message?.content;
    if (typeof text === 'string' && text.trim()) return { kind: 'text', text };
  }

  return { kind: 'ignore' };
}

/**
 * Line-oriented NDJSON reader for Codex --json (and similar) streams mixed with noise.
 */
export class JsonLineChatExtractor {
  private buffer = '';

  public push(chunk: string, onEmit: (emit: CodexJsonEmit) => void): void {
    this.buffer += chunk;
    const lines = this.buffer.split('\n');
    this.buffer = lines.pop() ?? '';
    for (const raw of lines) {
      this.handleLine(raw, onEmit);
    }
  }

  public flush(onEmit: (emit: CodexJsonEmit) => void): void {
    if (this.buffer.trim()) {
      this.handleLine(this.buffer, onEmit);
      this.buffer = '';
    }
  }

  private handleLine(raw: string, onEmit: (emit: CodexJsonEmit) => void): void {
    const line = raw.trim();
    if (!line) return;
    if (isNoiseLine(line)) return;
    if (!line.startsWith('{')) return;
    try {
      const obj = JSON.parse(line);
      onEmit(classifyCodexJsonEvent(obj));
    } catch {
      // Incomplete / non-json — ignore
    }
  }
}
