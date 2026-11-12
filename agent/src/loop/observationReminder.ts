/** Closed-loop MacControl markers that mean the tool already verified OS state. */
const VERIFIED_MARKERS = [
  "[Status: VERIFIED]",
  "[Read-Back Verification: VERIFIED]",
  "[Execution: SUCCESS]",
  "[Status: OK]",
  "[Status: LAUNCHED]",
  "[TASK_COMPLETE_HINT]",
];

const ERROR_MARKERS = [
  "[Execution: PARTIAL/ERROR]",
  "[Error:",
  "permission not granted",
  "Accessibility permission",
];

/**
 * Build the tool-observation suffix shown to the LLM.
 * Prefer "trust & stop" when MacControl already closed the loop;
 * never nag "keep using tools" after a verified success.
 */
export function buildObservationReminder(result: string, toolName?: string): string {
  const text = result ?? "";
  const lower = text.toLowerCase();
  const isMacTool = isMacControlTool(toolName);
  const verified = VERIFIED_MARKERS.some((m) => text.includes(m));
  const errored =
    lower.startsWith("error:") ||
    lower.startsWith("blocked:") ||
    ERROR_MARKERS.some((m) => text.includes(m));

  if (verified && !errored) {
    return (
      "\n\n[reminder] Tool result already includes verified post-action state. " +
      "If the user goal is satisfied, STOP calling tools and reply now. " +
      "Do NOT call check_permissions / get_ui_state / list_windows just to re-confirm. " +
      "Mac GUI must stay on MacControl MCP (not bash)."
    );
  }

  if (errored && isMacTool) {
    return (
      "\n\n[reminder] Previous MacControl step failed or is incomplete. " +
      "Fix with the next needed MacControl action only. " +
      "Call check_permissions ONLY if the error explicitly cites missing Accessibility/Screen Recording. " +
      "Do not probe permissions preemptively."
    );
  }

  if (isMacTool) {
    return (
      "\n\n[reminder] Continue only if the user goal is still unmet. " +
      "Trust structured MacControl results; avoid extra verification tools. " +
      "Mac GUI/App/clipboard must use MacControl MCP, not bash."
    );
  }

  return (
    "\n\n[reminder] Continue only if the user goal is still unmet. " +
    "Mac GUI/App/clipboard actions must use MacControl MCP tools, not bash."
  );
}

export function isMacControlTool(toolName?: string): boolean {
  if (!toolName) return false;
  return [
    "get_ui_state",
    "execute_batch",
    "scan_unindexed_region",
    "open_app",
    "run_osa",
    "clipboard",
    "trigger_menu",
    "manage_window",
    "list_windows",
    "check_permissions",
  ].includes(toolName);
}
