import type { ChatMessage, LlmConfig, ToolCall } from "../events/types.js";

export type StreamChunk =
  | { kind: "content"; text: string }
  | { kind: "tool_call_delta"; index: number; id?: string; name?: string; arguments?: string }
  | { kind: "finish"; reason: string | null };

export type OpenAIToolSpec = {
  type: "function";
  function: {
    name: string;
    description: string;
    parameters: Record<string, unknown>;
  };
};

type AccTool = { id: string; name: string; arguments: string };

export async function* streamChat(opts: {
  config: LlmConfig;
  messages: ChatMessage[];
  tools: OpenAIToolSpec[];
  signal?: AbortSignal;
}): AsyncGenerator<StreamChunk> {
  const base = opts.config.llmBaseURL.replace(/\/$/, "");
  const url = `${base}/chat/completions`;

  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${opts.config.llmApiKey || "none"}`,
    },
    body: JSON.stringify({
      model: opts.config.llmModel,
      messages: opts.messages,
      tools: opts.tools.length ? opts.tools : undefined,
      tool_choice: opts.tools.length ? "auto" : undefined,
      stream: true,
    }),
    signal: opts.signal,
  });

  if (!response.ok || !response.body) {
    const body = await response.text().catch(() => "");
    throw new Error(`LLM HTTP ${response.status}: ${body.slice(0, 500)}`);
  }

  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let finishReason: string | null = null;

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    const parts = buffer.split("\n");
    buffer = parts.pop() ?? "";

    for (const raw of parts) {
      const line = raw.trim();
      if (!line.startsWith("data:")) continue;
      const data = line.slice(5).trim();
      if (data === "[DONE]") {
        yield { kind: "finish", reason: finishReason };
        return;
      }
      let json: any;
      try {
        json = JSON.parse(data);
      } catch {
        continue;
      }
      const choice = json.choices?.[0];
      if (!choice) continue;
      if (choice.finish_reason) finishReason = choice.finish_reason;
      const delta = choice.delta ?? {};
      if (typeof delta.content === "string" && delta.content.length) {
        yield { kind: "content", text: delta.content };
      }
      if (Array.isArray(delta.tool_calls)) {
        for (const tc of delta.tool_calls) {
          yield {
            kind: "tool_call_delta",
            index: tc.index ?? 0,
            id: tc.id,
            name: tc.function?.name,
            arguments: tc.function?.arguments,
          };
        }
      }
    }
  }

  yield { kind: "finish", reason: finishReason };
}

export function assembleToolCalls(
  deltas: Array<{ index: number; id?: string; name?: string; arguments?: string }>,
): ToolCall[] {
  const map = new Map<number, AccTool>();
  for (const d of deltas) {
    const cur = map.get(d.index) ?? { id: "", name: "", arguments: "" };
    if (d.id) cur.id = d.id;
    if (d.name) cur.name += d.name;
    if (d.arguments) cur.arguments += d.arguments;
    map.set(d.index, cur);
  }
  return [...map.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([, v]) => ({
      id: v.id || `call_${Math.random().toString(36).slice(2)}`,
      type: "function" as const,
      function: { name: v.name, arguments: v.arguments || "{}" },
    }));
}
