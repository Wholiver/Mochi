import { readdir, readFile, stat } from "node:fs/promises";
import { join, resolve } from "node:path";
import { homedir } from "node:os";
import type { Tool } from "../registry.js";

function expand(path: string, cwd: string): string {
  if (path.startsWith("~/")) return join(homedir(), path.slice(2));
  if (path.startsWith("/")) return path;
  return resolve(cwd, path);
}

export const searchTools: Tool[] = [
  {
    name: "grep",
    source: "agent",
    description: "在目录中按正则/关键字搜索文件内容。",
    parameters: {
      type: "object",
      properties: {
        pattern: { type: "string" },
        path: { type: "string", description: "搜索根，默认 home/cwd" },
        glob: { type: "string", description: "可选文件后缀过滤，如 .ts" },
        maxResults: { type: "number" },
      },
      required: ["pattern"],
    },
    async execute(args, ctx) {
      const root = expand(String(args.path ?? ctx.cwd), ctx.cwd);
      const pattern = String(args.pattern ?? "");
      let re: RegExp;
      try {
        re = new RegExp(pattern, "i");
      } catch {
        return "error: invalid regex";
      }
      const suffix = args.glob ? String(args.glob) : "";
      const max = Number(args.maxResults ?? 80);
      const hits: string[] = [];
      await walk(root, 0, 5, async (file) => {
        if (hits.length >= max) return;
        if (suffix && !file.endsWith(suffix.replace(/^\*/, ""))) return;
        try {
          const s = await stat(file);
          if (!s.isFile() || s.size > 1_000_000) return;
          const text = await readFile(file, "utf8");
          const lines = text.split("\n");
          for (let i = 0; i < lines.length; i++) {
            if (re.test(lines[i]!)) {
              hits.push(`${file}:${i + 1}: ${lines[i]!.trim().slice(0, 240)}`);
              if (hits.length >= max) break;
            }
          }
        } catch {
          // ignore
        }
      });
      return hits.join("\n") || "(no matches)";
    },
  },
  {
    name: "find_files",
    source: "agent",
    description: "按文件名关键字查找文件路径。",
    parameters: {
      type: "object",
      properties: {
        query: { type: "string" },
        path: { type: "string" },
        maxResults: { type: "number" },
      },
      required: ["query"],
    },
    async execute(args, ctx) {
      const root = expand(String(args.path ?? ctx.cwd), ctx.cwd);
      const q = String(args.query ?? "").toLowerCase();
      const max = Number(args.maxResults ?? 100);
      const hits: string[] = [];
      await walk(root, 0, 6, async (file) => {
        if (hits.length >= max) return;
        if (file.toLowerCase().includes(q)) hits.push(file);
      });
      return hits.join("\n") || "(no matches)";
    },
  },
];

async function walk(
  dir: string,
  depth: number,
  maxDepth: number,
  onFile: (path: string) => Promise<void>,
): Promise<void> {
  if (depth > maxDepth) return;
  let entries;
  try {
    entries = await readdir(dir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const e of entries) {
    if (e.name.startsWith(".") || e.name === "node_modules" || e.name === ".git") continue;
    const full = join(dir, e.name);
    if (e.isDirectory()) await walk(full, depth + 1, maxDepth, onFile);
    else await onFile(full);
  }
}
