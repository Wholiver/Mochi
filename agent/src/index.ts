import { serve } from "@hono/node-server";
import { homedir } from "node:os";
import { SessionStore } from "./session/store.js";
import { ToolRegistry } from "./tools/registry.js";
import { ConfirmationGate } from "./gate/confirm.js";
import { createAgentTools } from "./tools/builtin/index.js";
import { connectMacControlMcp } from "./tools/mcp/macControl.js";
import { createApp, createConfirmBridge } from "./gateway/http.js";
import { startHeartbeat } from "./heartbeat/timer.js";
import { ensureMemoryDir } from "./memory/files.js";

async function main() {
  process.env.HOME = process.env.HOME || homedir();

  const store = new SessionStore();
  await store.ensureReady();
  await ensureMemoryDir();

  const gate = new ConfirmationGate();
  const confirmBridge = createConfirmBridge(gate);
  const registry = new ToolRegistry();

  registry.registerAll(
    createAgentTools({
      requestConfirm: (command, reason) => confirmBridge.request(command, reason, "bash"),
    }),
  );

  let macClose: (() => Promise<void>) | null = null;
  try {
    const mac = await connectMacControlMcp({
      requestConfirm: (command, reason, tool) => confirmBridge.request(command, reason, tool),
    });
    if (mac) {
      registry.registerAll(mac.tools);
      macClose = mac.close;
      console.log(`[mac-control-mcp] registered ${mac.tools.length} tools`);
    }
  } catch (err) {
    console.warn("[mac-control-mcp] failed to connect:", err);
  }

  registry.assertNoOverlap();

  const aborts = new Map<string, AbortController>();
  const app = createApp({ store, registry, gate, confirmBridge, aborts });

  const port = Number(process.env.PORT ?? 4096);
  const host = process.env.HOST ?? "127.0.0.1";

  serve({ fetch: app.fetch, port, hostname: host }, (info) => {
    console.log(
      `NotchAgent runtime listening on http://${host}:${info.port} (agent=${registry.namesBySource("agent").length} mac=${registry.namesBySource("mac-control-mcp").length})`,
    );
  });

  const heartbeatEnabled = process.env.HEARTBEAT === "1" || process.env.HEARTBEAT === "true";
  const heartbeat = startHeartbeat({
    enabled: heartbeatEnabled,
    onFire: async (prompt, routineId) => {
      console.log(`[heartbeat] fire ${routineId}`);
      // Heartbeat uses the same loop via internal chat when enabled;
      // requires LLM config in env for unattended runs.
      const config = {
        llmBaseURL: process.env.LLM_BASE_URL || "",
        llmApiKey: process.env.LLM_API_KEY || "",
        llmModel: process.env.LLM_MODEL || "",
      };
      if (!config.llmBaseURL || !config.llmModel) {
        console.warn("[heartbeat] skip: LLM_* env not set");
        return;
      }
      const { runTurn } = await import("./loop/runTurn.js");
      const sessionId = `heartbeat_${routineId}`;
      await runTurn({
        sessionId,
        prompt: `[routine:${routineId}]\n${prompt}`,
        config,
        store,
        registry,
        gate,
        emit: (e) => console.log("[heartbeat-event]", e.type),
      });
    },
  });

  const shutdown = async () => {
    heartbeat.stop();
    if (macClose) await macClose();
    process.exit(0);
  };
  process.on("SIGINT", () => void shutdown());
  process.on("SIGTERM", () => void shutdown());
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
