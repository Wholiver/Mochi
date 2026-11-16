import { SseEvent } from '../../../shared/protocol.js';
import { isNoiseLine } from '../adapters/cliOutputFilter.js';

export interface ActiveToolBlock {
  id: string;
  name: string;
  rawJson: string;
  args: Record<string, any>;
  startTime: number;
}

export function formatArgsSummary(args: Record<string, any>): string {
  if (!args) return '';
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
    if (keys.length === 1) return `${keys[0]}: ${JSON.stringify(args[keys[0]])}`;
    return Object.entries(args)
      .map(([k, v]) => `${k}: ${typeof v === 'string' ? v : JSON.stringify(v)}`)
      .join(', ');
  } catch {
    return '';
  }
}

export class StreamJsonTransformer {
  private buffer = '';
  private activeTools = new Map<number, ActiveToolBlock>();
  /** Claude / stream-json provider session id (system init). */
  private capturedSessionId: string | null = null;
  private thinkingStartTime: number | null = null;
  private thinkingContent = '';

  public getCapturedSessionId(): string | null {
    return this.capturedSessionId;
  }

  public pushChunk(chunk: string, onEvent: (event: SseEvent) => void) {
    this.buffer += chunk;
    const lines = this.buffer.split('\n');
    // Keep trailing unterminated fragment
    this.buffer = lines.pop() ?? '';

    for (const rawLine of lines) {
      const line = rawLine.trim();
      if (!line) continue;

      try {
        const item = JSON.parse(line);
        this.processItem(item, onEvent);
      } catch {
        // Fallback: non-JSON lines — drop CLI banners / ERROR spam
        if (line.length > 0 && !line.startsWith('{') && !isNoiseLine(line)) {
          onEvent({
            type: 'narrate',
            content: line + '\n',
          });
        }
      }
    }
  }

  public flush(onEvent: (event: SseEvent) => void) {
    if (this.buffer.trim()) {
      try {
        const item = JSON.parse(this.buffer.trim());
        this.processItem(item, onEvent);
      } catch {
        if (!isNoiseLine(this.buffer)) {
          onEvent({
            type: 'text_delta',
            content: this.buffer,
          });
        }
      }
      this.buffer = '';
    }
  }

  private captureSessionIdFromItem(item: any): void {
    if (this.capturedSessionId) return;
    const candidates = [
      item?.session_id,
      item?.sessionId,
      item?.message?.session_id,
      item?.data?.session_id,
    ];
    for (const c of candidates) {
      if (typeof c === 'string' && c.trim() && !c.trim().startsWith('-')) {
        this.capturedSessionId = c.trim();
        return;
      }
    }
  }

  private completeThinkingIfActive(onEvent: (event: SseEvent) => void) {
    if (this.thinkingStartTime) {
      const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
      onEvent({
        type: 'thinking',
        content: this.thinkingContent,
        duration,
        isComplete: true,
      });
      this.thinkingStartTime = null;
    }
  }

  private processItem(item: any, onEvent: (event: SseEvent) => void) {
    this.captureSessionIdFromItem(item);

    // Orca-style: Claude system init carries session_id for --resume
    if (item.type === 'system' && (item.subtype === 'init' || item.session_id)) {
      this.captureSessionIdFromItem(item);
      return;
    }

    // 1. Anthropic / Claude Code content blocks
    if (item.type === 'content_block_start') {
      const block = item.content_block;
      if (block?.type === 'thinking' || block?.type === 'redacted_thinking') {
        if (!this.thinkingStartTime) this.thinkingStartTime = Date.now();
        const text = block.thinking || '';
        this.thinkingContent += text;
        const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
        onEvent({
          type: 'thinking',
          content: this.thinkingContent,
          duration,
          isComplete: false,
        });
        return;
      }

      if (block?.type === 'text') {
        this.completeThinkingIfActive(onEvent);
        if (block.text) {
          onEvent({
            type: 'text_delta',
            content: block.text,
          });
        }
      } else if (block?.type === 'tool_use') {
        this.completeThinkingIfActive(onEvent);
        const toolBlock: ActiveToolBlock = {
          id: block.id || `tool-${item.index}`,
          name: block.name || 'tool',
          rawJson: '',
          args: block.input || {},
          startTime: Date.now(),
        };
        this.activeTools.set(item.index, toolBlock);
        onEvent({
          type: 'status',
          status: 'acting',
        });
        onEvent({
          type: 'tool_call',
          callId: toolBlock.id,
          tool: toolBlock.name,
          summary: formatArgsSummary(toolBlock.args),
          status: 'running',
          duration: 0,
        });
        onEvent({
          type: 'tool_start',
          tool: toolBlock.name,
          callId: toolBlock.id,
          args: toolBlock.args,
        });
      }
      return;
    }

    if (item.type === 'content_block_delta') {
      const delta = item.delta;
      if (delta?.type === 'thinking_delta') {
        if (!this.thinkingStartTime) this.thinkingStartTime = Date.now();
        this.thinkingContent += delta.thinking || '';
        const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
        onEvent({
          type: 'thinking',
          content: this.thinkingContent,
          duration,
          isComplete: false,
        });
        return;
      }

      if (delta?.type === 'text_delta') {
        this.completeThinkingIfActive(onEvent);
        onEvent({
          type: 'text_delta',
          content: delta.text,
        });
      } else if (delta?.type === 'input_json_delta') {
        const toolBlock = this.activeTools.get(item.index);
        if (toolBlock) {
          toolBlock.rawJson += delta.partial_json || '';
        }
      }
      return;
    }

    if (item.type === 'content_block_stop') {
      const toolBlock = this.activeTools.get(item.index);
      if (toolBlock) {
        if (toolBlock.rawJson) {
          try {
            toolBlock.args = JSON.parse(toolBlock.rawJson);
          } catch {}
        }
        const duration = Math.max(0.1, Math.round(((Date.now() - toolBlock.startTime) / 1000) * 10) / 10);
        onEvent({
          type: 'tool_call',
          callId: toolBlock.id,
          tool: toolBlock.name,
          summary: formatArgsSummary(toolBlock.args),
          status: 'running',
          duration,
        });
        onEvent({
          type: 'tool_start',
          tool: toolBlock.name,
          callId: toolBlock.id,
          args: toolBlock.args,
        });
      }
      return;
    }

    // 2. Tool Results (from tool_result blocks)
    if (item.type === 'tool_result' || (item.role === 'tool' && item.content)) {
      const callId = item.tool_use_id || item.callId || 'unknown';
      const resultText = typeof item.content === 'string' ? item.content : JSON.stringify(item.content);
      const isError = Boolean(item.is_error || item.isError);
      let foundBlock: ActiveToolBlock | undefined;
      for (const b of this.activeTools.values()) {
        if (b.id === callId) {
          foundBlock = b;
          break;
        }
      }
      const duration = foundBlock ? Math.max(0.1, Math.round(((Date.now() - foundBlock.startTime) / 1000) * 10) / 10) : 0.5;
      const shortOutput = resultText.length > 300 ? resultText.slice(0, 300) + '...' : resultText;
      onEvent({
        type: 'tool_call',
        callId,
        tool: foundBlock?.name || 'tool',
        summary: foundBlock ? formatArgsSummary(foundBlock.args) : '',
        status: isError ? 'failed' : 'completed',
        duration,
        output: shortOutput,
      });
      onEvent({
        type: 'tool_result',
        callId,
        result: resultText,
        isError,
      });
      return;
    }

    // 3. User block containing tool results
    if (item.type === 'user' && item.message?.content && Array.isArray(item.message.content)) {
      for (const sub of item.message.content) {
        if (sub.type === 'tool_result') {
          const resultStr = typeof sub.content === 'string' ? sub.content : JSON.stringify(sub.content);
          const isError = Boolean(sub.is_error);
          const callId = sub.tool_use_id || 'unknown';
          let foundBlock: ActiveToolBlock | undefined;
          for (const b of this.activeTools.values()) {
            if (b.id === callId) {
              foundBlock = b;
              break;
            }
          }
          const duration = foundBlock ? Math.max(0.1, Math.round(((Date.now() - foundBlock.startTime) / 1000) * 10) / 10) : 0.5;
          const shortOutput = resultStr.length > 300 ? resultStr.slice(0, 300) + '...' : resultStr;
          onEvent({
            type: 'tool_call',
            callId,
            tool: foundBlock?.name || 'tool',
            summary: foundBlock ? formatArgsSummary(foundBlock.args) : '',
            status: isError ? 'failed' : 'completed',
            duration,
            output: shortOutput,
          });
          onEvent({
            type: 'tool_result',
            callId,
            result: resultStr,
            isError,
          });
        }
      }
      return;
    }

    // 4. Message completion
    if (item.type === 'message_stop' || (item.type === 'message_delta' && item.delta?.stop_reason)) {
      this.completeThinkingIfActive(onEvent);
      onEvent({
        type: 'status',
        status: 'idle',
      });
    }

    // 5. High-level assistant/thought message chunks
    if (item.type === 'thought' || item.type === 'thought_chunk') {
      if (!this.thinkingStartTime) this.thinkingStartTime = Date.now();
      const thought = item.thought || item.content || '';
      this.thinkingContent += thought;
      const duration = Math.max(0.1, Math.round(((Date.now() - this.thinkingStartTime) / 1000) * 10) / 10);
      onEvent({
        type: 'thinking',
        content: this.thinkingContent,
        duration,
        isComplete: false,
      });
      return;
    }

    if (item.type === 'agent_message_chunk' || item.type === 'text') {
      this.completeThinkingIfActive(onEvent);
      onEvent({
        type: 'text_delta',
        content: item.content || item.text || '',
      });
      return;
    }

    // 6. Permission requests
    if (item.type === 'permission_request' || item.method === 'session/request_permission') {
      const params = item.params || item;
      onEvent({
        type: 'needs_confirm',
        confirmationId: params.permissionId || params.id || String(Date.now()),
        command: params.command || params.tool || 'Tool Execution',
        reason: params.reason || 'Agent requested execution permission',
      });
    }
  }
}
