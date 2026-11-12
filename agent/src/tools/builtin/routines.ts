import type { Tool } from "../registry.js";
import { deleteRoutine, listRoutines, upsertRoutine } from "../../routines/store.js";

export function createRoutineTools(opts: {
  requestConfirm: (command: string, reason: string) => Promise<boolean>;
}): Tool[] {
  return [
    {
      name: "routine_list",
      source: "agent",
      description: "列出已保存的例行任务（Heartbeat 可触发）。",
      parameters: { type: "object", properties: {} },
      async execute() {
        const all = await listRoutines();
        return JSON.stringify(all, null, 2);
      },
    },
    {
      name: "routine_upsert",
      source: "agent",
      description: "创建或更新例行任务。",
      parameters: {
        type: "object",
        properties: {
          id: { type: "string" },
          title: { type: "string" },
          prompt: { type: "string" },
          schedule: { type: "string", description: "如 every 30m / daily 09:00" },
          enabled: { type: "boolean" },
        },
        required: ["title", "prompt", "schedule"],
      },
      async execute(args) {
        const routine = await upsertRoutine({
          id: args.id != null ? String(args.id) : undefined,
          title: String(args.title ?? ""),
          prompt: String(args.prompt ?? ""),
          schedule: String(args.schedule ?? ""),
          enabled: args.enabled != null ? Boolean(args.enabled) : true,
        });
        return JSON.stringify(routine, null, 2);
      },
    },
    {
      name: "routine_delete",
      source: "agent",
      description: "删除例行任务。",
      parameters: {
        type: "object",
        properties: { id: { type: "string" } },
        required: ["id"],
      },
      async execute(args) {
        const id = String(args.id ?? "");
        const ok = await opts.requestConfirm(
          `routine_delete ${id}`,
          "删除例行任务需要确认。",
        );
        if (!ok) return "user rejected routine_delete";
        const deleted = await deleteRoutine(id);
        return deleted ? `deleted ${id}` : `not found: ${id}`;
      },
    },
  ];
}
