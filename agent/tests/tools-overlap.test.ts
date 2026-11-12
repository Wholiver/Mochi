import assert from "node:assert/strict";
import { test } from "node:test";
import { AGENT_TOOL_NAMES, createAgentTools } from "../src/tools/builtin/index.js";
import { ToolRegistry } from "../src/tools/registry.js";
import { assessBash, mcpNeedsConfirm } from "../src/gate/confirm.js";

test("agent tool names are unique and match canonical list", () => {
  const tools = createAgentTools({
    requestConfirm: async () => true,
  });
  const names = tools.map((t) => t.name).sort();
  assert.deepEqual(names, [...AGENT_TOOL_NAMES].sort());
  assert.equal(new Set(names).size, names.length);
});

test("registry rejects agent/MCP name overlap", () => {
  const registry = new ToolRegistry();
  registry.registerAll(
    createAgentTools({
      requestConfirm: async () => true,
    }),
  );
  assert.throws(() => {
    registry.register({
      name: "bash",
      source: "mac-control-mcp",
      description: "conflict",
      parameters: { type: "object", properties: {} },
      execute: async () => "",
    });
  }, /duplicate tool name/);
});

test("agent builtins never include mac-control surface", () => {
  const forbidden = [
    "clipboard",
    "open_app",
    "run_osa",
    "execute_batch",
    "get_ui_state",
    "trigger_menu",
    "manage_window",
    "list_windows",
    "scan_unindexed_region",
    "check_permissions",
    "notify",
    "screenshot",
    "open_url",
    "open_path",
  ];
  for (const name of AGENT_TOOL_NAMES) {
    assert.equal(forbidden.includes(name), false, `agent tool collides: ${name}`);
  }
});

test("bash blocks mac control backdoors", () => {
  const a = assessBash("osascript -e 'tell app \"Safari\" to activate'");
  assert.equal(a.blockedAsMacControl, true);
  const b = assessBash("open -a Safari");
  assert.equal(b.blockedAsMacControl, true);
  const c = assessBash("screencapture /tmp/x.png");
  assert.equal(c.blockedAsMacControl, true);
  const d = assessBash("ls -la");
  assert.equal(d.blockedAsMacControl, false);
  assert.equal(d.needsConfirm, false);
});

test("dangerous bash needs confirm", () => {
  const a = assessBash("rm -rf /tmp/demo");
  assert.equal(a.needsConfirm, true);
  assert.equal(a.blockedAsMacControl, false);
});

test("MacControl MCP tools are whitelisted (no confirm gate)", () => {
  for (const tool of [
    "open_app",
    "run_osa",
    "execute_batch",
    "trigger_menu",
    "clipboard",
    "get_ui_state",
    "list_windows",
    "check_permissions",
    "manage_window",
    "scan_unindexed_region",
  ]) {
    const r = mcpNeedsConfirm(tool, {});
    assert.equal(r.needsConfirm, false, `${tool} should be whitelisted`);
  }
});
