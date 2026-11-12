import type { OpenAIToolSpec } from "../llm/openaiStream.js";
import type { TodoItem } from "../events/types.js";

export type ToolSource = "agent" | "mac-control-mcp";

export type ToolContext = {
  cwd: string;
  sessionId: string;
  syncTodos: (todos: TodoItem[]) => void;
};

export type Tool = {
  name: string;
  description: string;
  parameters: Record<string, unknown>;
  source: ToolSource;
  execute: (args: Record<string, unknown>, ctx: ToolContext) => Promise<string>;
};

export class ToolRegistry {
  private tools = new Map<string, Tool>();

  register(tool: Tool): void {
    if (this.tools.has(tool.name)) {
      throw new Error(`duplicate tool name: ${tool.name}`);
    }
    this.tools.set(tool.name, tool);
  }

  registerAll(tools: Tool[]): void {
    for (const t of tools) this.register(t);
  }

  get(name: string): Tool | undefined {
    return this.tools.get(name);
  }

  list(): Tool[] {
    return [...this.tools.values()];
  }

  namesBySource(source: ToolSource): string[] {
    return this.list().filter((t) => t.source === source).map((t) => t.name);
  }

  assertNoOverlap(): void {
    const agent = new Set(this.namesBySource("agent"));
    const mac = this.namesBySource("mac-control-mcp");
    const overlap = mac.filter((n) => agent.has(n));
    if (overlap.length) {
      throw new Error(`agent/MCP tool name overlap: ${overlap.join(", ")}`);
    }
  }

  toOpenAITools(): OpenAIToolSpec[] {
    return this.list().map((t) => ({
      type: "function",
      function: {
        name: t.name,
        description: t.description,
        parameters: t.parameters,
      },
    }));
  }
}
