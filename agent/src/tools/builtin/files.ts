import { readFile, writeFile, mkdir, readdir, stat } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { homedir } from "node:os";
import type { Tool } from "../registry.js";

function expand(path: string, cwd: string): string {
  if (path.startsWith("~/")) return join(homedir(), path.slice(2));
  if (path.startsWith("/")) return path;
  return resolve(cwd, path);
}

export const fileTools: Tool[] = [
  {
    name: "read_file",
    source: "agent",
    description: "读取本地文本文件内容。",
    parameters: {
      type: "object",
      properties: {
        path: { type: "string" },
        offset: { type: "number", description: "起始行（1-based，可选）" },
        limit: { type: "number", description: "最多返回行数（可选）" },
      },
      required: ["path"],
    },
    async execute(args, ctx) {
      const path = expand(String(args.path ?? ""), ctx.cwd);
      const text = await readFile(path, "utf8");
      const lines = text.split("\n");
      const offset = Math.max(1, Number(args.offset ?? 1));
      const limit = args.limit != null ? Number(args.limit) : lines.length;
      const slice = lines.slice(offset - 1, offset - 1 + limit);
      return slice.map((l, i) => `${offset + i}|${l}`).join("\n").slice(0, 100_000);
    },
  },
  {
    name: "write_file",
    source: "agent",
    description: "写入（覆盖）本地文本文件。",
    parameters: {
      type: "object",
      properties: {
        path: { type: "string" },
        content: { type: "string" },
      },
      required: ["path", "content"],
    },
    async execute(args, ctx) {
      const path = expand(String(args.path ?? ""), ctx.cwd);
      await mkdir(dirname(path), { recursive: true });
      await writeFile(path, String(args.content ?? ""), "utf8");
      return `wrote ${path}`;
    },
  },
  {
    name: "edit_file",
    source: "agent",
    description: "在文件中把 old_string 替换为 new_string（默认只替换一处）。",
    parameters: {
      type: "object",
      properties: {
        path: { type: "string" },
        old_string: { type: "string" },
        new_string: { type: "string" },
        replace_all: { type: "boolean" },
      },
      required: ["path", "old_string", "new_string"],
    },
    async execute(args, ctx) {
      const path = expand(String(args.path ?? ""), ctx.cwd);
      const oldStr = String(args.old_string ?? "");
      const newStr = String(args.new_string ?? "");
      const raw = await readFile(path, "utf8");
      if (!raw.includes(oldStr)) return "error: old_string not found";
      const next = args.replace_all
        ? raw.split(oldStr).join(newStr)
        : raw.replace(oldStr, newStr);
      await writeFile(path, next, "utf8");
      return `edited ${path}`;
    },
  },
  {
    name: "list_dir",
    source: "agent",
    description: "列出目录条目。",
    parameters: {
      type: "object",
      properties: {
        path: { type: "string" },
      },
      required: ["path"],
    },
    async execute(args, ctx) {
      const path = expand(String(args.path ?? ""), ctx.cwd);
      const entries = await readdir(path, { withFileTypes: true });
      const lines = await Promise.all(
        entries.slice(0, 500).map(async (e) => {
          const full = join(path, e.name);
          try {
            const s = await stat(full);
            const kind = e.isDirectory() ? "dir" : "file";
            return `${kind}\t${e.name}\t${s.size}`;
          } catch {
            return `?\t${e.name}`;
          }
        }),
      );
      return lines.join("\n");
    },
  },
  {
    name: "glob",
    source: "agent",
    description: "在目录下按简单通配（* ?）匹配文件名（非递归或浅递归）。",
    parameters: {
      type: "object",
      properties: {
        pattern: { type: "string", description: "如 *.ts 或 src/**/*.ts（** 限制深度 6）" },
        root: { type: "string", description: "搜索根目录，默认 cwd/home" },
      },
      required: ["pattern"],
    },
    async execute(args, ctx) {
      const root = expand(String(args.root ?? ctx.cwd), ctx.cwd);
      const pattern = String(args.pattern ?? "*");
      const hits = await walkMatch(root, pattern, 6);
      return (hits.slice(0, 200).join("\n") || "(no matches)").slice(0, 80_000);
    },
  },
];

function globToRegExp(pattern: string): RegExp {
  const escaped = pattern
    .replace(/[.+^${}()|[\]\\]/g, "\\$&")
    .replace(/\*\*/g, "{{GLOBSTAR}}")
    .replace(/\*/g, "[^/]*")
    .replace(/\?/g, "[^/]")
    .replace(/{{GLOBSTAR}}/g, ".*");
  return new RegExp(`^${escaped}$`);
}

async function walkMatch(root: string, pattern: string, maxDepth: number): Promise<string[]> {
  const re = globToRegExp(pattern.replace(/^\.\//, ""));
  const out: string[] = [];

  async function walk(dir: string, depth: number, rel: string): Promise<void> {
    if (out.length >= 200 || depth > maxDepth) return;
    let entries;
    try {
      entries = await readdir(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const e of entries) {
      if (e.name.startsWith(".")) continue;
      const nextRel = rel ? `${rel}/${e.name}` : e.name;
      const full = join(dir, e.name);
      if (e.isDirectory()) {
        if (re.test(nextRel) || re.test(e.name)) out.push(full + "/");
        await walk(full, depth + 1, nextRel);
      } else if (re.test(nextRel) || re.test(e.name)) {
        out.push(full);
      }
      if (out.length >= 200) return;
    }
  }

  await walk(root, 0, "");
  return out;
}
