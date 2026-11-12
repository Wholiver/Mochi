import assert from "node:assert/strict";
import { test } from "node:test";
import { mkdtemp, rm, mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { tmpdir } from "node:os";

test("routine upsert list delete", async () => {
  const root = await mkdtemp(join(tmpdir(), "notch-bot-"));
  const prevHome = process.env.HOME;
  process.env.HOME = root;
  try {
    // Ensure config root exists for botRoot()
    await mkdir(join(root, ".config/notch-agent/bot"), { recursive: true });
    await writeFile(join(root, ".config/notch-agent/bot/routines.json"), "[]\n");

    const { upsertRoutine, listRoutines, deleteRoutine } = await import(
      "../src/routines/store.js"
    );
    const r = await upsertRoutine({
      title: "晨报",
      prompt: "汇总今日重点",
      schedule: "every 30m",
    });
    assert.ok(r.id);
    const all = await listRoutines();
    assert.equal(all.length, 1);
    const deleted = await deleteRoutine(r.id);
    assert.equal(deleted, true);
    assert.equal((await listRoutines()).length, 0);
  } finally {
    process.env.HOME = prevHome;
    await rm(root, { recursive: true, force: true });
  }
});
