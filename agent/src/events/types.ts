export type AgentStatus = "idle" | "thinking" | "acting" | "waiting_confirm";

export type AgentEvent =
  | { type: "status"; status: AgentStatus }
  | { type: "narrate"; content: string }
  | { type: "text_delta"; content: string }
  | { type: "tool_start"; callId: string; tool: string; args: Record<string, unknown> }
  | { type: "tool_result"; callId: string; tool: string; result: string; isError?: boolean }
  | { type: "todo_sync"; todos: TodoItem[] }
  | {
      type: "needs_confirm";
      confirmationId: string;
      command: string;
      reason: string;
      tool?: string;
    }
  | { type: "done" }
  | { type: "error"; message: string };

export type TodoItem = {
  id: string;
  content: string;
  status: "pending" | "in_progress" | "completed" | "cancelled";
};

export type ChatRole = "system" | "user" | "assistant" | "tool";

export type TextContentPart = {
  type: "text";
  text: string;
};

export type ImageContentPart = {
  type: "image_url";
  image_url: {
    url: string;
    detail?: "auto" | "low" | "high";
  };
};

export type ChatContentPart = TextContentPart | ImageContentPart;

export type ToolCall = {
  id: string;
  type: "function";
  function: { name: string; arguments: string };
};

export type ChatMessage = {
  role: ChatRole;
  content: string | ChatContentPart[] | null;
  tool_calls?: ToolCall[];
  tool_call_id?: string;
  name?: string;
};

export type LlmConfig = {
  llmBaseURL: string;
  llmApiKey: string;
  llmModel: string;
};

export type AttachmentItem = {
  index: number;
  name: string;
  path: string;
  type: "image" | "file";
  mimeType?: string;
  data?: string;
  content?: string;
};

export type ChatRequest = {
  prompt: string;
  sessionId: string;
  images?: Array<{ data: string; mimeType: string; name?: string; path?: string }>;
  attachments?: AttachmentItem[];
  config: LlmConfig;
};

export type EmitFn = (event: AgentEvent) => void;
