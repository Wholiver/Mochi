import type {
  AttachmentItem,
  ChatContentPart,
  ChatMessage,
  EmitFn,
  LlmConfig,
  TodoItem,
  ToolCall,
} from "../events/types.js";
import { assembleToolCalls, streamChat } from "../llm/openaiStream.js";
import type { SessionStore } from "../session/store.js";
import type { ToolRegistry, ToolContext } from "../tools/registry.js";
import type { ConfirmationGate } from "../gate/confirm.js";
import { buildSystemPrompt } from "../bot/persona.js";
import { buildObservationReminder } from "./observationReminder.js";
import { homedir } from "node:os";

const MAX_STEPS = 40;

export async function runTurn(opts: {
  sessionId: string;
  prompt: string;
  config: LlmConfig;
  images?: Array<{ data: string; mimeType: string; name?: string; path?: string }>;
  attachments?: AttachmentItem[];
  store: SessionStore;
  registry: ToolRegistry;
  gate: ConfirmationGate;
  emit: EmitFn;
  signal?: AbortSignal;
}): Promise<void> {
  const { sessionId, store, registry, emit } = opts;
  store.clearCancel(sessionId);

  const cwd = process.env.HOME || homedir();
  const macNames = registry.namesBySource("mac-control-mcp");
  const systemText = await buildSystemPrompt({ cwd, macToolNames: macNames });
  await store.replaceSystem(sessionId, { role: "system", content: systemText });

  const userContent = buildUserMessageParts(opts);
  await store.append(sessionId, { role: "user", content: userContent });

  emit({ type: "status", status: "thinking" });

  for (let step = 0; step < MAX_STEPS; step++) {
    if (store.isCancelled(sessionId) || opts.signal?.aborted) {
      emit({ type: "error", message: "cancelled" });
      return;
    }

    const messages = await store.load(sessionId);
    const tools = registry.toOpenAITools();

    let content = "";
    const toolDeltas: Array<{ index: number; id?: string; name?: string; arguments?: string }> =
      [];

    try {
      for await (const chunk of streamChat({
        config: opts.config,
        messages,
        tools,
        signal: opts.signal,
      })) {
        if (store.isCancelled(sessionId)) break;
        if (chunk.kind === "content") {
          content += chunk.text;
        } else if (chunk.kind === "tool_call_delta") {
          toolDeltas.push(chunk);
        }
      }
    } catch (err: any) {
      emit({ type: "error", message: err?.message ?? String(err) });
      return;
    }

    if (store.isCancelled(sessionId)) {
      emit({ type: "error", message: "cancelled" });
      return;
    }

    const toolCalls = assembleToolCalls(toolDeltas);

    if (!toolCalls.length) {
      if (content) emitChunked(emit, "text_delta", content);
      await store.append(sessionId, { role: "assistant", content: content || "" });
      emit({ type: "status", status: "idle" });
      emit({ type: "done" });
      return;
    }

    if (content) emitChunked(emit, "narrate", content);

    const assistantMsg: ChatMessage = {
      role: "assistant",
      content: content || null,
      tool_calls: toolCalls,
    };
    await store.append(sessionId, assistantMsg);

    emit({ type: "status", status: "acting" });

    for (const call of toolCalls) {
      if (store.isCancelled(sessionId)) {
        emit({ type: "error", message: "cancelled" });
        return;
      }
      await executeOneTool({
        call,
        sessionId,
        cwd,
        registry,
        gate: opts.gate,
        store,
        emit,
      });
    }

    emit({ type: "status", status: "thinking" });
  }

  emit({ type: "error", message: `max steps (${MAX_STEPS}) reached` });
}

async function executeOneTool(opts: {
  call: ToolCall;
  sessionId: string;
  cwd: string;
  registry: ToolRegistry;
  gate: ConfirmationGate;
  store: SessionStore;
  emit: EmitFn;
}): Promise<void> {
  const { call, registry, emit, store } = opts;
  const name = call.function.name;
  let args: Record<string, unknown> = {};
  try {
    args = JSON.parse(call.function.arguments || "{}") as Record<string, unknown>;
  } catch {
    args = { raw: call.function.arguments };
  }

  emit({ type: "tool_start", callId: call.id, tool: name, args });

  const tool = registry.get(name);
  if (!tool) {
    const msg = `unknown tool: ${name}`;
    emit({ type: "tool_result", callId: call.id, tool: name, result: msg, isError: true });
    await store.append(opts.sessionId, {
      role: "tool",
      tool_call_id: call.id,
      name,
      content: msg,
    });
    return;
  }

  const ctx: ToolContext = {
    cwd: opts.cwd,
    sessionId: opts.sessionId,
    syncTodos: (todos: TodoItem[]) => emit({ type: "todo_sync", todos }),
  };

  // Inject confirm helper via closure tools already closed over gate in createAgentTools —
  // For MCP tools they use their own confirm. Here we just execute.
  // Bash/routine confirm is inside tool.execute via injected requestConfirm.

  // Re-bind requestConfirm for tools that need the emit of needs_confirm:
  // Tools were created with a shared confirm callback from bootstrap.

  let result: string;
  let isError = false;
  try {
    result = await tool.execute(args, ctx);
    if (result.startsWith("blocked:") || result.startsWith("error:")) isError = true;
  } catch (err: any) {
    result = `error: ${err?.message ?? String(err)}`;
    isError = true;
  }

  const observation = `${result}${buildObservationReminder(result, name)}`;
  emit({
    type: "tool_result",
    callId: call.id,
    tool: name,
    result: result.slice(0, 100_000),
    isError,
  });
  await store.append(opts.sessionId, {
    role: "tool",
    tool_call_id: call.id,
    name,
    content: observation.slice(0, 100_000),
  });
}

/** Wire confirmation UI events into the gate used by tools. */
export function makeConfirmRequester(
  gate: ConfirmationGate,
  emit: EmitFn,
): (command: string, reason: string, tool?: string) => Promise<boolean> {
  return async (command, reason, tool = "bash") => {
    const { id, promise } = gate.create({ command, reason, tool });
    emit({ type: "status", status: "waiting_confirm" });
    emit({
      type: "needs_confirm",
      confirmationId: id,
      command,
      reason,
      tool,
    });
    return promise;
  };
}

function emitChunked(
  emit: EmitFn,
  type: "narrate" | "text_delta",
  content: string,
  size = 48,
): void {
  for (let i = 0; i < content.length; i += size) {
    const slice = content.slice(i, i + size);
    if (type === "narrate") emit({ type: "narrate", content: slice });
    else emit({ type: "text_delta", content: slice });
  }
}

const CHINESE_NUM_MAP: Record<string, number> = {
  一: 1,
  二: 2,
  两: 2,
  三: 3,
  四: 4,
  五: 5,
  六: 6,
  七: 7,
  八: 8,
  九: 9,
  十: 10,
};

function parseChineseOrArabicIndex(raw: string): number | null {
  const trimmed = raw.trim();
  if (CHINESE_NUM_MAP[trimmed] != null) return CHINESE_NUM_MAP[trimmed];
  const n = parseInt(trimmed, 10);
  return isNaN(n) ? null : n;
}

export function buildUserMessageParts(opts: {
  prompt: string;
  attachments?: AttachmentItem[];
  images?: Array<{ data: string; mimeType: string; name?: string; path?: string }>;
}): string | ChatContentPart[] {
  let attachments = opts.attachments ? [...opts.attachments] : [];

  if (!attachments.length && opts.images?.length) {
    attachments = opts.images.map((img, i) => ({
      index: i + 1,
      name: img.name || `image_${i + 1}.png`,
      path: img.path || `image_${i + 1}.png`,
      type: "image" as const,
      mimeType: img.mimeType || "image/jpeg",
      data: img.data,
    }));
  }

  if (!attachments.length) {
    return opts.prompt;
  }

  // Ensure attachments are sorted by capsule order (1, 2, ...)
  attachments.sort((a, b) => a.index - b.index);

  const rawPrompt = opts.prompt?.trim() || "";
  const placeholderRegex =
    /[【\[](?:第?([一二两三四五六七八九十\d]+)个?(?:胶囊|文件|附件)|(?:胶囊|文件|附件)\s*([一二两三四五六七八九十\d]+))[】\]]|@([一二两三四五六七八九十\d]+)/g;

  const matches: Array<{
    full: string;
    index: number;
    length: number;
    capsuleIndex: number;
  }> = [];

  let match: RegExpExecArray | null;
  while ((match = placeholderRegex.exec(rawPrompt)) !== null) {
    const rawIdx = match[1] || match[2] || match[3];
    if (rawIdx) {
      const parsed = parseChineseOrArabicIndex(rawIdx);
      if (parsed != null && parsed >= 1 && parsed <= attachments.length) {
        matches.push({
          full: match[0],
          index: match.index,
          length: match[0].length,
          capsuleIndex: parsed,
        });
      }
    }
  }

  const parts: ChatContentPart[] = [];
  const usedIndices = new Set<number>();

  if (matches.length > 0) {
    let cursor = 0;
    for (const m of matches) {
      if (m.index > cursor) {
        const textSlice = rawPrompt.slice(cursor, m.index);
        if (textSlice) parts.push({ type: "text", text: textSlice });
      }

      const att = attachments.find((a) => a.index === m.capsuleIndex);
      if (att) {
        usedIndices.add(att.index);
        appendAttachmentInOrder(parts, att, true);
      }
      cursor = m.index + m.length;
    }

    if (cursor < rawPrompt.length) {
      const rest = rawPrompt.slice(cursor);
      if (rest) parts.push({ type: "text", text: rest });
    }

    const unreferenced = attachments.filter((a) => !usedIndices.has(a.index));
    if (unreferenced.length > 0) {
      parts.push({ type: "text", text: "\n\n[其它未在正文中引用的胶囊附件]:" });
      for (const att of unreferenced) {
        appendAttachmentInOrder(parts, att, false);
      }
    }
  } else {
    const header = rawPrompt
      ? `${rawPrompt}\n\n[用户附带的附件列表，与胶囊顺序一致]:`
      : `[用户附带的附件列表，与胶囊顺序一致]:`;
    parts.push({ type: "text", text: header });

    for (const att of attachments) {
      appendAttachmentInOrder(parts, att, false);
    }
  }

  return parts;
}

function appendAttachmentInOrder(
  parts: ChatContentPart[],
  att: AttachmentItem,
  isInline: boolean,
): void {
  const prefix = isInline
    ? `【胶囊 ${att.index}: ${att.name}】`
    : `\n【第 ${att.index} 个胶囊 / 附件 ${att.index}】: ${att.name}`;

  if (att.type === "image" && att.data) {
    const mime = att.mimeType || "image/jpeg";
    const url = att.data.startsWith("data:")
      ? att.data
      : `data:${mime};base64,${att.data}`;
    parts.push({
      type: "text",
      text: prefix,
    });
    parts.push({
      type: "image_url",
      image_url: { url },
    });
  } else {
    let desc = `${prefix}\n路径: ${att.path}`;
    if (att.content) {
      desc += `\n内容:\n${att.content}`;
    } else {
      desc += `\n（提示：可通过 read_file 工具读取该文件）`;
    }
    parts.push({ type: "text", text: desc });
  }
}
