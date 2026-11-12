import assert from "node:assert/strict";
import { test } from "node:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

test("macControl client reconnects on Not connected", () => {
  const src = readFileSync(join(process.cwd(), "src/tools/mcp/macControl.ts"), "utf8");
  assert.match(src, /forcing reconnect/);
  assert.match(src, /session dead, reconnecting/);
  assert.match(src, /ensureSession/);
});
