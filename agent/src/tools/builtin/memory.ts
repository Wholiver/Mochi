import type { Tool } from "../registry.js";
import { readMemory, searchMemory, writeMemory } from "../../memory/files.js";

export const memoryTools: Tool[] = [
  {
    name: "memory_read",
    source: "agent",
    description: "读取长期记忆 Markdown（默认 MEMORY.md）。",
    parameters: {
      type: "object",
      properties: {
        name: { type: "string", description: "文件名，默认 MEMORY.md" },
      },
    },
    async execute(args) {
      return (await readMemory(String(args.name ?? "MEMORY.md"))) || "(empty)";
    },
  },
  {
    name: "memory_write",
    source: "agent",
    description: "写入/覆盖长期记忆 Markdown。",
    parameters: {
      type: "object",
      properties: {
        name: { type: "string" },
        content: { type: "string" },
      },
      required: ["content"],
    },
    async execute(args) {
      const path = await writeMemory(String(args.name ?? "MEMORY.md"), String(args.content ?? ""));
      return `saved ${path}`;
    },
  },
  {
    name: "memory_search",
    source: "agent",
    description: "在记忆文件中按关键字搜索。",
    parameters: {
      type: "object",
      properties: {
        query: { type: "string" },
      },
      required: ["query"],
    },
    async execute(args) {
      return searchMemory(String(args.query ?? ""));
    },
  },
];
