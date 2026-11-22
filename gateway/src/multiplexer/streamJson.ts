import { SseEvent } from '../../../shared/protocol.js';
import { isNoiseLine } from '../adapters/cliOutputFilter.js';

export interface ActiveToolBlock {
  id: string;
  name: string;
  rawJson: string;
  args: Record<string, any>;
  startTime: number;
  parentCallId?: string;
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
  private toolById = new Map<string, ActiveToolBlock>();
  private subagentNames = new Map<string, string>();
  /** Claude / stream-json provider session id (system init). */
  private capturedSessionId: string | null = null;
  private thinkingStartTime: number | null = null;
  private thinkingContent = '';

  public getCapturedSessionId(): string | null {
    return this.capturedSessionId;
  }

  public getSubagentName(subagentId?: string): string | undefined {
    if (!subagentId) return undefined;
    return this.subagentNames.get(subagentId);
  }

  private registerSubagentIfNeeded(block: ActiveToolBlock) {
    const lower = block.name.toLowerCase();
    if (lower === 'task' || lower === 'agent' || lower === 'subagent') {
      const label =
        (typeof block.args?.subagent_type === 'string' && block.args.subagent_type.trim()) ||
        (typeof block.args?.description === 'string' && block.args.description.trim()) ||
        (typeof block.args?.name === 'string' && block.args.name.trim()) ||
        'Subagent';
      this.subagentNames.set(block.id, label);
    }
  }

  private emitDerivedToolEvents(block: ActiveToolBlock, onEvent: (event: SseEvent) => void) {
    const lower = block.name.toLowerCase();
    // TodoWrite -> todo_sync
    if (lower === 'todowrite' && Array.isArray(block.args?.todos)) {
      const todos = block.args.todos.map((t: any, idx: number) => ({
        id: String(t?.id || `todo-${idx}`),
        content: String(t?.content || t?.activeForm || ''),
        status:
          t?.status === 'in_progress' || t?.status === 'completed' || t?.status === 'cancelled'
            ? t.status
            : ('pending' as const),
      }));
      onEvent({
        type: 'todo_sync',
        todos,
        subagentId: block.parentCallId,
      });
    }

    // Edit / Write -> diff_hunk
    if ((lower === 'edit' || lower === 'multiedit' || lower === 'write') && (block.args?.file_path || block.args?.path)) {
      const filePath = String(block.args.file_path || block.args.path);
      let patchLines: string[] = [];
      let additions = 0;
      let deletions = 0;

      if (lower === 'write' && typeof block.args.content === 'string') {
        const lines = block.args.content.split('\n');
        additions = lines.length;
        patchLines = lines.slice(0, 80).map((l: string) => `+${l}`);
      } else if (typeof block.args.old_string === 'string' && typeof block.args.new_string === 'string') {
        const oldLines = block.args.old_string.split('\n');
        const newLines = block.args.new_string.split('\n');
        deletions = oldLines.length;
        additions = newLines.length;
        patchLines = [
          ...oldLines.slice(0, 40).map((l: string) => `-${l}`),
          ...newLines.slice(0, 40).map((l: string) => `+${l}`),
        ];
      }

      if (patchLines.length > 0) {
        onEvent({
          type: 'diff_hunk',
          hunk: {
            filePath,
            status: lower === 'write' ? 'added' : 'modified',
            additions,
            deletions,
            patch: patchLines.join('\n'),
          },
        });
      }
    }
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
    if (!item || typeof item !== 'object') return;
    this.captureSessionIdFromItem(item);
    const parentCallId =
      typeof item.parent_tool_use_id === 'string' && item.parent_tool_use_id
        ? item.parent_tool_use_id
        : undefined;
    const subagentName = parentCallId ? this.subagentNames.get(parentCallId) : undefined;

    // Orca-style: Claude system init carries session_id for --resume
    if (item.type === 'system' && (item.subtype === 'init' || item.session_id)) {
      this.captureSessionIdFromItem(item);
      return;
    }

    // 0. Verbose Claude assistant message envelope (especially for subagent messages with parent_tool_use_id)
    if (item.type === 'assistant' && Array.isArray(item.message?.content)) {
      for (const block of item.message.content) {
        if (block?.type === 'thinking' && block.thinking) {
          onEvent({
            type: 'thinking',
            content: block.thinking,
            duration: 0.5,
            isComplete: true,
            parentCallId,
            subagentId: parentCallId,
            subagentName,
          });
        } else if (block?.type === 'text' && block.text) {
          onEvent({
            type: 'text_delta',
            content: block.text,
            parentCallId,
            subagentId: parentCallId,
            subagentName,
          });
        } else if (block?.type === 'tool_use') {
          const id = block.id || `tool-${Date.now()}`;
          if (!this.toolById.has(id)) {
            const toolBlock: ActiveToolBlock = {
              id,
              name: block.name || 'tool',
              rawJson: '',
              args: block.input || {},
              startTime: Date.now(),
              parentCallId,
            };
            this.toolById.set(id, toolBlock);
            this.registerSubagentIfNeeded(toolBlock);
            this.emitDerivedToolEvents(toolBlock, onEvent);
            onEvent({
              type: 'tool_call',
              callId: toolBlock.id,
              tool: toolBlock.name,
              summary: formatArgsSummary(toolBlock.args),
              status: 'running',
              duration: 0,
              parentCallId,
              subagentId: parentCallId,
              subagentName,
            });
          }
        }
      }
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
          parentCallId,
        };
        this.activeTools.set(item.index, toolBlock);
        this.toolById.set(toolBlock.id, toolBlock);
        this.registerSubagentIfNeeded(toolBlock);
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
          parentCallId,
          subagentId: parentCallId,
          subagentName,
        });
        onEvent({
          type: 'tool_start',
          tool: toolBlock.name,
          callId: toolBlock.id,
          args: toolBlock.args,
          parentCallId,
          subagentId: parentCallId,
          subagentName,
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
        this.registerSubagentIfNeeded(toolBlock);
        this.emitDerivedToolEvents(toolBlock, onEvent);
        const duration = Math.max(0.1, Math.round(((Date.now() - toolBlock.startTime) / 1000) * 10) / 10);
        const effectiveParent = toolBlock.parentCallId || parentCallId;
        const effectiveSubName = effectiveParent ? this.subagentNames.get(effectiveParent) : undefined;
        onEvent({
          type: 'tool_call',
          callId: toolBlock.id,
          tool: toolBlock.name,
          summary: formatArgsSummary(toolBlock.args),
          status: 'running',
          duration,
          parentCallId: effectiveParent,
          subagentId: effectiveParent,
          subagentName: effectiveSubName,
        });
        onEvent({
          type: 'tool_start',
          tool: toolBlock.name,
          callId: toolBlock.id,
          args: toolBlock.args,
          parentCallId: effectiveParent,
          subagentId: effectiveParent,
          subagentName: effectiveSubName,
        });
      }
      return;
    }

    // 2. Tool Results (from tool_result blocks)
    if (item.type === 'tool_result' || (item.role === 'tool' && item.content)) {
      const callId = item.tool_use_id || item.callId || 'unknown';
      const resultText = typeof item.content === 'string' ? item.content : JSON.stringify(item.content);
      const isError = Boolean(item.is_error || item.isError);
      let foundBlock: ActiveToolBlock | undefined = this.toolById.get(callId);
      if (!foundBlock) {
        for (const b of this.activeTools.values()) {
          if (b.id === callId) {
            foundBlock = b;
            break;
          }
        }
      }
      const effectiveParent = foundBlock?.parentCallId || parentCallId;
      const effectiveSubName = effectiveParent ? this.subagentNames.get(effectiveParent) : undefined;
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
        parentCallId: effectiveParent,
        subagentId: effectiveParent,
        subagentName: effectiveSubName,
      });
      onEvent({
        type: 'tool_result',
        callId,
        result: resultText,
        isError,
        parentCallId: effectiveParent,
        subagentId: effectiveParent,
        subagentName: effectiveSubName,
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
          let foundBlock: ActiveToolBlock | undefined = this.toolById.get(callId);
          if (!foundBlock) {
            for (const b of this.activeTools.values()) {
              if (b.id === callId) {
                foundBlock = b;
                break;
              }
            }
          }
          const effectiveParent = foundBlock?.parentCallId || parentCallId;
          const effectiveSubName = effectiveParent ? this.subagentNames.get(effectiveParent) : undefined;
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
            parentCallId: effectiveParent,
            subagentId: effectiveParent,
            subagentName: effectiveSubName,
          });
          onEvent({
            type: 'tool_result',
            callId,
            result: resultStr,
            isError,
            parentCallId: effectiveParent,
            subagentId: effectiveParent,
            subagentName: effectiveSubName,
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
