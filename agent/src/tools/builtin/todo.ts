import type { Tool } from "../registry.js";
import type { TodoItem } from "../../events/types.js";

export const todoTools: Tool[] = [
  {
    name: "todo_update",
    source: "agent",
    description:
      "创建或更新当前任务的完整待办列表。每次传入完整列表。完成后继续下一项。",
    parameters: {
      type: "object",
      properties: {
        todos: {
          type: "array",
          items: {
            type: "object",
            properties: {
              id: { type: "string" },
              content: { type: "string" },
              status: {
                type: "string",
                enum: ["pending", "in_progress", "completed", "cancelled"],
              },
            },
            required: ["id", "content", "status"],
          },
        },
      },
      required: ["todos"],
    },
    async execute(args, ctx) {
      const todos = (args.todos as TodoItem[]) ?? [];
      ctx.syncTodos(todos);
      return (
        `todos synced (${todos.length}). Keep using todo_update to track progress and do the next in_progress item.`
      );
    },
  },
];
