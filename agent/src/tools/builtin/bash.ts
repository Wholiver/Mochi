import { spawn } from "node:child_process";
import type { Tool } from "../registry.js";
import { assessBash } from "../../gate/confirm.js";

export function createBashTool(opts: {
  requestConfirm: (command: string, reason: string) => Promise<boolean>;
}): Tool {
  return {
    name: "bash",
    source: "agent",
    description:
      "在非 GUI 场景执行 shell 命令（构建、git、脚本等）。禁止用它操控 macOS GUI/App/剪贴板/截屏；那些必须走 MacControl MCP。",
    parameters: {
      type: "object",
      properties: {
        command: { type: "string", description: "要执行的 shell 命令" },
        timeoutMs: { type: "number", description: "超时毫秒，默认 60000" },
      },
      required: ["command"],
    },
    async execute(args) {
      const command = String(args.command ?? "");
      if (!command.trim()) return "error: empty command";
      const assessed = assessBash(command);
      if (assessed.blockedAsMacControl) {
        return `blocked: ${assessed.reason}`;
      }
      if (assessed.needsConfirm) {
        const ok = await opts.requestConfirm(command, assessed.reason);
        if (!ok) return "user rejected dangerous bash command";
      }
      const timeoutMs = Number(args.timeoutMs ?? 60_000);
      return runShell(command, timeoutMs);
    },
  };
}

function runShell(command: string, timeoutMs: number): Promise<string> {
  return new Promise((resolve) => {
    const child = spawn("/bin/zsh", ["-lc", command], {
      env: process.env,
      cwd: process.env.HOME || process.cwd(),
    });
    let stdout = "";
    let stderr = "";
    const timer = setTimeout(() => {
      child.kill("SIGKILL");
      resolve(`timeout after ${timeoutMs}ms\n${stdout}${stderr}`.slice(0, 80_000));
    }, timeoutMs);
    child.stdout.on("data", (d) => {
      stdout += d.toString();
    });
    child.stderr.on("data", (d) => {
      stderr += d.toString();
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      const body = `${stdout}${stderr ? `\n[stderr]\n${stderr}` : ""}`.trim();
      resolve(`exit ${code}\n${body}`.slice(0, 100_000));
    });
  });
}
