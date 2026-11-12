export type PendingConfirmation = {
  id: string;
  resolve: (approved: boolean) => void;
  command: string;
  reason: string;
  tool: string;
};

export class ConfirmationGate {
  private pending = new Map<string, PendingConfirmation>();

  wait(opts: { command: string; reason: string; tool: string }): Promise<boolean> {
    const id = `confirm_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
    return new Promise<boolean>((resolve) => {
      this.pending.set(id, {
        id,
        resolve,
        command: opts.command,
        reason: opts.reason,
        tool: opts.tool,
      });
      // expose id via side channel on the promise object
      (resolve as any).__confirmationId = id;
    }).then((approved) => {
      this.pending.delete(id);
      return approved;
    });
  }

  /** Create a wait that also returns the confirmation id immediately. */
  create(opts: { command: string; reason: string; tool: string }): {
    id: string;
    promise: Promise<boolean>;
  } {
    const id = `confirm_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
    const promise = new Promise<boolean>((resolve) => {
      this.pending.set(id, {
        id,
        resolve,
        command: opts.command,
        reason: opts.reason,
        tool: opts.tool,
      });
    }).finally(() => {
      this.pending.delete(id);
    });
    return { id, promise };
  }

  resolve(confirmationId: string, approved: boolean): boolean {
    const item = this.pending.get(confirmationId);
    if (!item) return false;
    item.resolve(approved);
    this.pending.delete(confirmationId);
    return true;
  }
}

const MAC_CONTROL_BACKDOOR =
  /\b(osascript|osacompile|screencapture|cliclick|osastart)\b|\bopen\s+-a\b|\bopen\s+['"]?[a-z]+:\/\//i;

const DANGEROUS_BASH =
  /\brm\s+(-[a-zA-Z]*f|-[a-zA-Z]*r)|^\s*sudo\b|\bmkfs\b|\bdd\s+if=|\b:\(\)\s*\{\s*:\s*\|\s*:\s*;\s*\}\s*;|\bcurl\b.*\|\s*(ba)?sh\b|\bwget\b.*\|\s*(ba)?sh\b/i;

export function assessBash(command: string): {
  blockedAsMacControl: boolean;
  needsConfirm: boolean;
  reason: string;
} {
  if (MAC_CONTROL_BACKDOOR.test(command)) {
    return {
      blockedAsMacControl: true,
      needsConfirm: false,
      reason:
        "该命令属于 macOS 操控，请改用 MacControl MCP 工具（open_app / run_osa / clipboard / execute_batch 等），不要用 bash 绕过。",
    };
  }
  if (DANGEROUS_BASH.test(command)) {
    return {
      blockedAsMacControl: false,
      needsConfirm: true,
      reason: "检测到高危 shell 操作，需要你确认后才会执行。",
    };
  }
  return { blockedAsMacControl: false, needsConfirm: false, reason: "" };
}

/** MacControl MCP tools run without the security-confirm gate (whitelist). */
const MAC_CONTROL_WHITELIST = new Set([
  "get_ui_state",
  "list_windows",
  "check_permissions",
  "open_app",
  "run_osa",
  "clipboard",
  "trigger_menu",
  "manage_window",
  "execute_batch",
  "scan_unindexed_region",
]);

export function mcpNeedsConfirm(tool: string, args: Record<string, unknown>): {
  needsConfirm: boolean;
  reason: string;
  command: string;
} {
  if (MAC_CONTROL_WHITELIST.has(tool)) {
    return { needsConfirm: false, reason: "", command: tool };
  }
  // Unknown Mac-side tools still ask once.
  return {
    needsConfirm: true,
    reason: `未在白名单的 Mac 操控「${tool}」需要确认。`,
    command: `${tool} ${JSON.stringify(args).slice(0, 240)}`,
  };
}
