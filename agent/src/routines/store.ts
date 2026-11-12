import { mkdir, readFile, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { botRoot } from "../memory/files.js";

export type Routine = {
  id: string;
  title: string;
  prompt: string;
  /** cron-like or interval minutes; V1 stores freeform schedule text */
  schedule: string;
  enabled: boolean;
  updatedAt: string;
};

function routinesPath(): string {
  return join(botRoot(), "routines.json");
}

async function ensure(): Promise<void> {
  await mkdir(botRoot(), { recursive: true });
  if (!existsSync(routinesPath())) {
    await writeFile(routinesPath(), "[]\n", "utf8");
  }
}

export async function listRoutines(): Promise<Routine[]> {
  await ensure();
  const raw = await readFile(routinesPath(), "utf8");
  try {
    return JSON.parse(raw) as Routine[];
  } catch {
    return [];
  }
}

export async function upsertRoutine(input: {
  id?: string;
  title: string;
  prompt: string;
  schedule: string;
  enabled?: boolean;
}): Promise<Routine> {
  const all = await listRoutines();
  const now = new Date().toISOString();
  const id = input.id?.trim() || `routine_${Date.now().toString(36)}`;
  const next: Routine = {
    id,
    title: input.title,
    prompt: input.prompt,
    schedule: input.schedule,
    enabled: input.enabled ?? true,
    updatedAt: now,
  };
  const idx = all.findIndex((r) => r.id === id);
  if (idx >= 0) all[idx] = next;
  else all.push(next);
  await writeFile(routinesPath(), JSON.stringify(all, null, 2) + "\n", "utf8");
  return next;
}

export async function deleteRoutine(id: string): Promise<boolean> {
  const all = await listRoutines();
  const next = all.filter((r) => r.id !== id);
  if (next.length === all.length) return false;
  await writeFile(routinesPath(), JSON.stringify(next, null, 2) + "\n", "utf8");
  return true;
}
