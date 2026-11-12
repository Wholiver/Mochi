import { Hono } from "hono";
import { streamSSE } from "hono/streaming";
import type { AgentEvent, ChatRequest, EmitFn, LlmConfig } from "../events/types.js";
import type { SessionStore } from "../session/store.js";
import type { ToolRegistry } from "../tools/registry.js";
import type { ConfirmationGate } from "../gate/confirm.js";
import { makeConfirmRequester, runTurn } from "../loop/runTurn.js";

export type Runtime = {
  store: SessionStore;
  registry: ToolRegistry;
  gate: ConfirmationGate;
  confirmBridge: {
    request: (command: string, reason: string, tool?: string) => Promise<boolean>;
    setEmit: (emit: EmitFn | null) => void;
  };
  aborts: Map<string, AbortController>;
};

export function createApp(runtime: Runtime): Hono {
  const app = new Hono();

  app.get("/health", (c) =>
    c.json({
      status: "ok",
      agentTools: runtime.registry.namesBySource("agent").length,
      macTools: runtime.registry.namesBySource("mac-control-mcp").length,
    }),
  );

  app.post("/api/chat", async (c) => {
    const body = (await c.req.json()) as ChatRequest;
    if (!body?.sessionId || typeof body?.prompt !== "string" || !body?.config) {
      return c.json({ error: "sessionId, prompt, config required" }, 400);
    }

    const effectivePrompt =
      body.prompt.trim() ||
      (body.attachments?.length || body.images?.length
        ? "请查看附带的附件内容。"
        : "");
    if (!effectivePrompt) {
      return c.json({ error: "prompt cannot be empty" }, 400);
    }

    const config: LlmConfig = {
      llmBaseURL: body.config.llmBaseURL,
      llmApiKey: body.config.llmApiKey,
      llmModel: body.config.llmModel,
    };

    const existing = runtime.aborts.get(body.sessionId);
    existing?.abort();
    const ac = new AbortController();
    runtime.aborts.set(body.sessionId, ac);

    return streamSSE(c, async (stream) => {
      const emit: EmitFn = (event: AgentEvent) => {
        void stream.writeSSE({ data: JSON.stringify(event) });
      };
      runtime.confirmBridge.setEmit(emit);
      try {
        await runTurn({
          sessionId: body.sessionId,
          prompt: effectivePrompt,
          config,
          images: body.images,
          attachments: body.attachments,
          store: runtime.store,
          registry: runtime.registry,
          gate: runtime.gate,
          emit,
          signal: ac.signal,
        });
      } catch (err: any) {
        emit({ type: "error", message: err?.message ?? String(err) });
      } finally {
        runtime.confirmBridge.setEmit(null);
        if (runtime.aborts.get(body.sessionId) === ac) {
          runtime.aborts.delete(body.sessionId);
        }
      }
    });
  });

  app.post("/api/confirm", async (c) => {
    const body = (await c.req.json()) as { confirmationId?: string; approved?: boolean };
    if (!body.confirmationId) return c.json({ error: "confirmationId required" }, 400);
    const ok = runtime.gate.resolve(body.confirmationId, Boolean(body.approved));
    return c.json({ ok });
  });

  app.post("/api/cancel", async (c) => {
    const body = (await c.req.json().catch(() => ({}))) as { sessionId?: string };
    if (body.sessionId) {
      runtime.store.cancel(body.sessionId);
      runtime.aborts.get(body.sessionId)?.abort();
      runtime.aborts.delete(body.sessionId);
    } else {
      for (const [sid, ac] of runtime.aborts) {
        runtime.store.cancel(sid);
        ac.abort();
      }
      runtime.aborts.clear();
    }
    return c.json({ ok: true });
  });

  app.post("/api/test-model", async (c) => {
    const body = (await c.req.json()) as { config?: LlmConfig };
    const config = body.config;
    if (!config?.llmBaseURL || !config.llmModel) {
      return c.json({ ok: false, error: "config required" }, 400);
    }
    try {
      const base = config.llmBaseURL.replace(/\/$/, "");
      const res = await fetch(`${base}/models`, {
        headers: { Authorization: `Bearer ${config.llmApiKey || "none"}` },
      });
      return c.json({ ok: res.ok, status: res.status });
    } catch (err: any) {
      return c.json({ ok: false, error: err?.message ?? String(err) });
    }
  });

  return app;
}

export function createConfirmBridge(gate: ConfirmationGate) {
  let currentEmit: EmitFn | null = null;
  return {
    setEmit(emit: EmitFn | null) {
      currentEmit = emit;
    },
    async request(command: string, reason: string, tool?: string) {
      if (!currentEmit) return false;
      return makeConfirmRequester(gate, currentEmit)(command, reason, tool);
    },
  };
}
