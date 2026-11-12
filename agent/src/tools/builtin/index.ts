import type { Tool } from "../registry.js";
import { createBashTool } from "./bash.js";
import { fileTools } from "./files.js";
import { searchTools } from "./search.js";
import { webTools } from "./web.js";
import { memoryTools } from "./memory.js";
import { todoTools } from "./todo.js";
import { datetimeTools } from "./datetime.js";
import { createRoutineTools } from "./routines.js";

export function createAgentTools(opts: {
  requestConfirm: (command: string, reason: string) => Promise<boolean>;
}): Tool[] {
  return [
    createBashTool(opts),
    ...fileTools,
    ...searchTools,
    ...webTools,
    ...memoryTools,
    ...todoTools,
    ...datetimeTools,
    ...createRoutineTools(opts),
  ];
}

/** Canonical agent tool names — used by overlap tests. */
export const AGENT_TOOL_NAMES = [
  "bash",
  "read_file",
  "write_file",
  "edit_file",
  "list_dir",
  "glob",
  "grep",
  "find_files",
  "web_search",
  "web_fetch",
  "http_request",
  "memory_read",
  "memory_write",
  "memory_search",
  "todo_update",
  "datetime_now",
  "routine_list",
  "routine_upsert",
  "routine_delete",
] as const;
