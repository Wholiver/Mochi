import { existsSync } from "node:fs";
import { join } from "node:path";
import { homedir } from "node:os";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import type { Tool } from "../registry.js";
import { mcpNeedsConfirm } from "../../gate/confirm.js";

export type MacControlHandle = {
  tools: Tool[];
  close: () => Promise<void>;
};

type LiveSession = {
  client: Client;
  transport: StdioClientTransport;
  command: string;
};

/**
 * Connect to mac-control-mcp over stdio and keep a reconnectable session.
 * Stale orphan runtimes often keep HTTP /health alive after the MCP child dies,
 * which previously surfaced every tool call as "Not connected".
 */
export async function connectMacControlMcp(opts: {
  requestConfirm: (command: string, reason: string, tool: string) => Promise<boolean>;
  binaryPath?: string;
}): Promise<MacControlHandle | null> {
  const command = opts.binaryPath ?? findMacControlBinary();
  if (!command) {
    console.warn("[mac-control-mcp] binary not found; Mac tools unavailable this session");
    return null;
  }

  let session = await openSession(command);
  let closed = false;

  const ensureSession = async (): Promise<Client> => {
    if (closed) throw new Error("mac-control-mcp session closed");
    try {
      // Cheap liveness probe — listTools fails fast when transport is dead.
      await session.client.listTools();
      return session.client;
    } catch (err) {
      console.warn("[mac-control-mcp] session dead, reconnecting:", err);
      await safeClose(session);
      session = await openSession(command);
      return session.client;
    }
  };

  const listed = await session.client.listTools();
  const tools: Tool[] = (listed.tools ?? []).map((t) => {
    const name = t.name;
    return {
      name,
      source: "mac-control-mcp" as const,
      description: `${t.description ?? name} [MacControl MCP — macOS 操控专用]`,
      parameters: (t.inputSchema as Record<string, unknown>) ?? {
        type: "object",
        properties: {},
      },
      async execute(args) {
        const gate = mcpNeedsConfirm(name, args);
        if (gate.needsConfirm) {
          const ok = await opts.requestConfirm(gate.command, gate.reason, name);
          if (!ok) return "user rejected mac control action";
        }

        try {
          return await callTool(await ensureSession(), name, args);
        } catch (err: any) {
          const msg = err?.message ?? String(err);
          if (!/not connected/i.test(msg)) {
            return `error: ${msg}`.slice(0, 100_000);
          }
          console.warn(`[mac-control-mcp] ${name} got Not connected; forcing reconnect`);
          await safeClose(session);
          session = await openSession(command);
          try {
            return await callTool(session.client, name, args);
          } catch (err2: any) {
            return `error: ${err2?.message ?? String(err2)}`.slice(0, 100_000);
          }
        }
      },
    };
  });

  return {
    tools,
    async close() {
      closed = true;
      await safeClose(session);
    },
  };
}

async function openSession(command: string): Promise<LiveSession> {
  const transport = new StdioClientTransport({
    command,
    args: [],
    env: {
      ...process.env,
      HOME: process.env.HOME || homedir(),
    },
  });
  const client = new Client({ name: "notch-agent", version: "1.0.0" }, { capabilities: {} });
  await client.connect(transport);
  console.log(`[mac-control-mcp] connected via ${command}`);
  return { client, transport, command };
}

async function callTool(
  client: Client,
  name: string,
  args: Record<string, unknown>,
): Promise<string> {
  const result = await client.callTool({ name, arguments: args });
  const content = Array.isArray((result as any).content)
    ? (result as any).content
        .map((c: any) => (c.type === "text" ? c.text : JSON.stringify(c)))
        .join("\n")
    : JSON.stringify(result);
  if ((result as any).isError) {
    return `error: ${content}`.slice(0, 100_000);
  }
  return String(content).slice(0, 100_000);
}

async function safeClose(session: LiveSession): Promise<void> {
  try {
    await session.client.close();
  } catch {
    // ignore
  }
  try {
    await session.transport.close();
  } catch {
    // ignore
  }
}

function findMacControlBinary(): string | undefined {
  const envPath = process.env.MAC_CONTROL_MCP_PATH;
  if (envPath && existsSync(envPath)) return envPath;

  const cwd = process.cwd();
  const candidates = [
    // Bundled agent: Resources/agent/index.cjs → ../MacOS/mac-control-mcp
    process.argv[1] ? join(process.argv[1], "../../MacOS/mac-control-mcp") : "",
    join(homedir(), ".local/bin/mac-control-mcp"),
    join(cwd, ".build/release/mac-control-mcp"),
    join(cwd, ".build/debug/mac-control-mcp"),
    join(cwd, "build/NotchAgent.app/Contents/MacOS/mac-control-mcp"),
  ].filter(Boolean);

  for (const c of candidates) {
    if (existsSync(c)) return c;
  }
  return undefined;
}
