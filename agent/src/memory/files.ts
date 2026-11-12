import { mkdir, readFile, writeFile, readdir } from "node:fs/promises";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { homedir } from "node:os";

export function botRoot(): string {
  return join(homedir(), ".config", "notch-agent", "bot");
}

export function memoryDir(): string {
  return join(botRoot(), "memory");
}

export async function ensureMemoryDir(): Promise<string> {
  const dir = memoryDir();
  await mkdir(dir, { recursive: true });
  const main = join(dir, "MEMORY.md");
  if (!existsSync(main)) {
    await writeFile(
      main,
      "# Memory\n\n长期偏好、人物与项目笔记写在这里。\n",
      "utf8",
    );
  }
  return dir;
}

export async function readMemory(name = "MEMORY.md"): Promise<string> {
  const dir = await ensureMemoryDir();
  const safe = name.replace(/[^a-zA-Z0-9._-]/g, "_") || "MEMORY.md";
  const path = join(dir, safe);
  if (!existsSync(path)) return "";
  return readFile(path, "utf8");
}

export async function writeMemory(name: string, content: string): Promise<string> {
  const dir = await ensureMemoryDir();
  const safe = name.replace(/[^a-zA-Z0-9._-]/g, "_") || "MEMORY.md";
  const path = join(dir, safe);
  await writeFile(path, content, "utf8");
  return path;
}

export async function searchMemory(query: string): Promise<string> {
  const dir = await ensureMemoryDir();
  const files = await readdir(dir);
  const q = query.toLowerCase();
  const hits: string[] = [];
  for (const file of files) {
    if (!file.endsWith(".md")) continue;
    const text = await readFile(join(dir, file), "utf8");
    const lines = text.split("\n");
    lines.forEach((line, i) => {
      if (line.toLowerCase().includes(q)) {
        hits.push(`${file}:${i + 1}: ${line.trim()}`);
      }
    });
  }
  return hits.length ? hits.slice(0, 80).join("\n") : "(no matches)";
}
