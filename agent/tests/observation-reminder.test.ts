import assert from "node:assert/strict";
import { test } from "node:test";
import { buildObservationReminder } from "../src/loop/observationReminder.js";
import { summarizeMacSkill } from "../src/bot/persona.js";
import { readFileSync } from "node:fs";
import { join } from "node:path";

test("verified open_app result tells model to stop, not keep tooling", () => {
  const result = `[SUCCESS] Application 'Safari' is active
[Status: VERIFIED] Window is ready and interactive.
[TASK_COMPLETE_HINT] STOP and reply now.`;
  const reminder = buildObservationReminder(result, "open_app");
  assert.match(reminder, /STOP calling tools/i);
  assert.doesNotMatch(reminder, /Keep using tools/i);
  assert.match(reminder, /check_permissions/);
});

test("failed mac result allows targeted recovery without preemptive permission probes", () => {
  const reminder = buildObservationReminder(
    "[Execution: PARTIAL/ERROR] click failed",
    "execute_batch",
  );
  assert.match(reminder, /explicitly cites missing Accessibility/i);
  assert.doesNotMatch(reminder, /Keep using tools/i);
});

test("generic agent tool reminder no longer forces endless tooling", () => {
  const reminder = buildObservationReminder("file written", "write_file");
  assert.match(reminder, /Continue only if the user goal is still unmet/i);
  assert.doesNotMatch(reminder, /Keep using tools until the user goal is done/i);
});

test("skill summary prioritizes closed-loop rules even under truncation", () => {
  const skillPath = join(process.cwd(), "../skills/mac-control/SKILL.md");
  const text = readFileSync(skillPath, "utf8");
  const summary = summarizeMacSkill(text, 1800);
  assert.match(summary, /Closed-Loop|VERIFIED|check_permissions/i);
  assert.match(summary, /STOP|禁止|do NOT|Do not/i);
  assert.ok(summary.length <= 1800);
});
