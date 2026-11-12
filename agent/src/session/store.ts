import { mkdir, appendFile, readFile, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { homedir } from "node:os";
import type { ChatMessage } from "../events/types.js";

export type SessionPaths = {
  root: string;
  fileFor(sessionId: string): string;
};

export function defaultSessionPaths(): SessionPaths {
  const root = join(homedir(), ".config", "notch-agent", "sessions");
  return {
    root,
    fileFor(sessionId: string) {
      const safe = sessionId.replace(/[^a-zA-Z0-9_-]/g, "_");
      return join(root, `${safe}.jsonl`);
    },
  };
}

export class SessionStore {
  private memory = new Map<string, ChatMessage[]>();
  private cancelled = new Set<string>();

  constructor(private readonly paths: SessionPaths = defaultSessionPaths()) {}

  async ensureReady(): Promise<void> {
    await mkdir(this.paths.root, { recursive: true });
  }

  cancel(sessionId: string): void {
    this.cancelled.add(sessionId);
  }

  clearCancel(sessionId: string): void {
    this.cancelled.delete(sessionId);
  }

  isCancelled(sessionId: string): boolean {
    return this.cancelled.has(sessionId);
  }

  async load(sessionId: string): Promise<ChatMessage[]> {
    if (this.memory.has(sessionId)) {
      return [...(this.memory.get(sessionId) as ChatMessage[])];
    }
    const file = this.paths.fileFor(sessionId);
    if (!existsSync(file)) {
      this.memory.set(sessionId, []);
      return [];
    }
    const raw = await readFile(file, "utf8");
    const messages: ChatMessage[] = [];
    for (const line of raw.split("\n")) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      try {
        messages.push(JSON.parse(trimmed) as ChatMessage);
      } catch {
        // skip corrupt lines
      }
    }
    this.memory.set(sessionId, messages);
    return [...messages];
  }

  async append(sessionId: string, message: ChatMessage): Promise<void> {
    const current = await this.load(sessionId);
    current.push(message);
    this.memory.set(sessionId, current);
    await mkdir(dirname(this.paths.fileFor(sessionId)), { recursive: true });
    await appendFile(this.paths.fileFor(sessionId), `${JSON.stringify(message)}\n`, "utf8");
  }

  async replaceSystem(sessionId: string, system: ChatMessage): Promise<void> {
    const current = await this.load(sessionId);
    const withoutSystem = current.filter((m) => m.role !== "system");
    const next = [system, ...withoutSystem];
    this.memory.set(sessionId, next);
    await writeFile(
      this.paths.fileFor(sessionId),
      next.map((m) => JSON.stringify(m)).join("\n") + (next.length ? "\n" : ""),
      "utf8",
    );
  }
}
