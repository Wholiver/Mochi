import assert from "node:assert/strict";
import { test } from "node:test";
import { mkdtemp, rm } from "node:fs/promises";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { SessionStore } from "../src/session/store.js";
import { buildUserMessageParts } from "../src/loop/runTurn.js";
import type { AttachmentItem, ChatContentPart } from "../src/events/types.js";

test("session jsonl roundtrip", async () => {
  const root = await mkdtemp(join(tmpdir(), "notch-sess-"));
  try {
    const store = new SessionStore({
      root,
      fileFor: (id) => join(root, `${id}.jsonl`),
    });
    await store.ensureReady();
    await store.replaceSystem("s1", { role: "system", content: "sys" });
    await store.append("s1", { role: "user", content: "hi" });
    await store.append("s1", { role: "assistant", content: "hello" });

    const fresh = new SessionStore({
      root,
      fileFor: (id) => join(root, `${id}.jsonl`),
    });
    const msgs = await fresh.load("s1");
    assert.equal(msgs.length, 3);
    assert.equal(msgs[0]?.role, "system");
    assert.equal(msgs[1]?.content, "hi");
    assert.equal(msgs[2]?.content, "hello");

    // Test multimodal image content part roundtrip
    await store.append("s1", {
      role: "user",
      content: [
        { type: "text", text: "what is this" },
        { type: "image_url", image_url: { url: "data:image/png;base64,abc123==" } },
      ],
    });
    const fresh2 = new SessionStore({
      root,
      fileFor: (id) => join(root, `${id}.jsonl`),
    });
    const updated = await fresh2.load("s1");
    assert.equal(updated.length, 4);
    assert.ok(Array.isArray(updated[3]?.content));
    assert.equal((updated[3]?.content as any[])[0]?.text, "what is this");
    assert.equal((updated[3]?.content as any[])[1]?.image_url?.url, "data:image/png;base64,abc123==");
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("buildUserMessageParts maintains capsule order and handles inline placeholders", () => {
  const attachments: AttachmentItem[] = [
    {
      index: 1,
      name: "screen1.png",
      path: "/path/screen1.png",
      type: "image",
      mimeType: "image/png",
      data: "base64_screen1",
    },
    {
      index: 2,
      name: "screen2.png",
      path: "/path/screen2.png",
      type: "image",
      mimeType: "image/png",
      data: "base64_screen2",
    },
  ];

  // 1. Interleaved test: "这是第一个文件 【第一个胶囊】，这是第二个文件【第二个胶囊】"
  const interleavedPrompt = "这是第一个文件 【第一个胶囊】，这是第二个文件【第二个胶囊】";
  const interleavedParts = buildUserMessageParts({
    prompt: interleavedPrompt,
    attachments,
  }) as ChatContentPart[];

  assert.ok(Array.isArray(interleavedParts));
  // Check sequence: text 1, label 1, image 1, text 2, label 2, image 2
  assert.equal(interleavedParts[0]?.type, "text");
  assert.match((interleavedParts[0] as any).text, /这是第一个文件/);
  assert.equal(interleavedParts[1]?.type, "text");
  assert.match((interleavedParts[1] as any).text, /胶囊 1: screen1.png/);
  assert.equal(interleavedParts[2]?.type, "image_url");
  assert.match((interleavedParts[2] as any).image_url.url, /base64_screen1/);

  assert.equal(interleavedParts[3]?.type, "text");
  assert.match((interleavedParts[3] as any).text, /这是第二个文件/);
  assert.equal(interleavedParts[4]?.type, "text");
  assert.match((interleavedParts[4] as any).text, /胶囊 2: screen2.png/);
  assert.equal(interleavedParts[5]?.type, "image_url");
  assert.match((interleavedParts[5] as any).image_url.url, /base64_screen2/);

  // 2. Sequential fallback test: prompt without placeholders
  const generalPrompt = "对比这两个文件";
  const generalParts = buildUserMessageParts({
    prompt: generalPrompt,
    attachments,
  }) as ChatContentPart[];

  assert.ok(Array.isArray(generalParts));
  assert.match((generalParts[0] as any).text, /对比这两个文件/);
  assert.match((generalParts[1] as any).text, /第 1 个胶囊.*screen1.png/);
  assert.match((generalParts[2] as any).image_url.url, /base64_screen1/);
  assert.match((generalParts[3] as any).text, /第 2 个胶囊.*screen2.png/);
  assert.match((generalParts[4] as any).image_url.url, /base64_screen2/);
});
