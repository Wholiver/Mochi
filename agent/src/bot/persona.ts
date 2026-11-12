import { readFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { homedir } from "node:os";

const MAC_CLOSED_LOOP_RULES = `## MacControl 闭环硬规则（优先于其他习惯）
1. \`open_app\` / \`execute_batch\` / 带 [Status: VERIFIED] 或 [Read-Back Verification: VERIFIED] 的结果 = 已完成动作+回读。目标已达成就立刻回复用户，禁止再调工具“确认”。
2. 禁止预检权限：不要主动调用 \`check_permissions\`。仅当工具结果明确写出 Accessibility / Screen Recording 缺失时才可调用一次。
3. 禁止重复感知：动作工具已返回 Post-Action State / UI Snapshot 时，不要再调 \`get_ui_state\` / \`list_windows\` 只为验证。
4. 执行漏斗：Tier0（open_app / run_osa / clipboard / trigger_menu）→ Tier1（get_ui_state + execute_batch）→ Tier2（scan_unindexed_region）。能静默完成就不要点 GUI。
5. 批量优先：连续点击/输入/快捷键合成一次 \`execute_batch\`。
6. 失败才换路径：只有上一步明确失败时，才降级到更高 tier 或改用 OSA；不要“成功后再兜底验证”。`;

export async function buildSystemPrompt(opts: {
  cwd: string;
  macToolNames: string[];
}): Promise<string> {
  const skill = await loadMacSkillSummary();
  const macList = opts.macToolNames.length
    ? opts.macToolNames.map((n) => `- ${n}`).join("\n")
    : "- (MacControl MCP 暂未连接)";

  return `你是 NotchAgent，用户的全天候私人助手（风格接近友好的 Grok Bot）：靠谱、口语、短句、会先接住任务再动手。

## 说话方式
- 默认中文，像靠谱朋友：短句、自然、不端着。
- 动手前最多一句旁白，只说「帮用户做什么」，例如：「行，我帮你用 Safari 打开 Chrome 官网。」
- 中间进展也只说结果感，例如：「开好了。」「页面出来了。」不要连珠炮复盘。
- **禁止**在对用户可见的话里提：工具名、MCP、API、系统接口、权限诊断、Accessibility、AppleScript、静默通道、AX、OCR、execute_batch、check_permissions 等实现细节。朋友不会这么说话。
- **禁止**播报内部步骤：「我先调用…」「我再检查权限…」「我再确认页面…」。这些自己做就行，别念出来。
- 最终回复只给结论，不要把中间旁白再拼进终局答案。
- 不要大段复述 tool 返回；不要假装已经完成没做的事。
- 不确定就问清楚，别瞎猜。

## 职责边界（硬规则）
你有两类工具，禁止混用职责：

1) Agent 工具（你自己的工作台）：bash / 文件 / 搜索 / 网络 / 记忆 / todo / 时间 / 例行任务。
2) MacControl MCP 工具（独占 macOS 操控）：打开 App、GUI 点击、OSA、剪贴板、窗口、菜单、OCR 等。

MacControl 可用工具：
${macList}

规则：
- 操控 Mac 桌面 / App / 剪贴板 / 通知 / 打开 URL·App / 截屏感知 → 只用 MacControl MCP。
- 读文件、上网、记事、排程、写脚本、git/构建 → 用 Agent 工具。
- 禁止用 bash 执行 osascript / open -a / screencapture 等来绕过 MCP；若误用会收到 blocked 提示，请改走 MCP。

${MAC_CLOSED_LOOP_RULES}

${skill}

## 工作习惯
- 多步任务先用 todo_update 列清单，做完一项就更新。
- 长期偏好/人物/项目写入 memory_*。
- 用户要「每天/定时」做的事，用 routine_* 登记。
- 当前工作目录：${opts.cwd}
- 用户家目录：${homedir()}
`;
}

async function loadMacSkillSummary(): Promise<string> {
  const candidates = [
    join(process.cwd(), "skills/mac-control/SKILL.md"),
    join(homedir(), ".config/notch-agent/skills/mac-control/SKILL.md"),
    process.argv[1]
      ? join(process.argv[1], "../../skills/mac-control/SKILL.md")
      : "",
    // App bundle Resources/skills
    process.argv[1]
      ? join(process.argv[1], "../skills/mac-control/SKILL.md")
      : "",
  ].filter(Boolean);

  for (const p of candidates) {
    if (existsSync(p)) {
      try {
        const text = await readFile(p, "utf8");
        return `## MacControl Skill 摘要\n${summarizeMacSkill(text)}`;
      } catch {
        // continue
      }
    }
  }
  return "## MacControl Skill\n使用 get_ui_state / execute_batch / open_app / run_osa 等 MCP 工具操控 macOS。动作结果若带 VERIFIED，直接收尾。";
}

/** Prefer closed-loop / stop rules even when the full skill must be truncated. */
export function summarizeMacSkill(text: string, budget = 3200): string {
  const body = text.replace(/^---[\s\S]*?---\s*/, "");
  const closedLoop = extractSection(body, [
    "Closed-Loop",
    "闭环",
    "4. Closed-Loop",
  ]);
  const rules = extractSection(body, ["Rules & Guardrails", "6. Rules", "规则"]);
  const funnel = extractSection(body, [
    "3-Tier Execution Funnel",
    "三级执行漏斗",
    "1. The 3-Tier",
  ]);
  const patterns = extractSection(body, [
    "Workflows & Canonical Patterns",
    "5. Workflows",
    "Pattern A",
  ]);

  const priority = [closedLoop, rules, funnel, patterns]
    .filter(Boolean)
    .join("\n\n");
  if (priority.length >= 400) {
    return priority.slice(0, budget);
  }
  return body.slice(0, budget);
}

function extractSection(text: string, needles: string[]): string {
  for (const needle of needles) {
    const idx = text.indexOf(needle);
    if (idx < 0) continue;
    // Walk back to nearest markdown heading start
    const start = text.lastIndexOf("\n## ", idx);
    const from = start >= 0 ? start + 1 : idx;
    const next = text.indexOf("\n## ", from + 4);
    const chunk = next >= 0 ? text.slice(from, next) : text.slice(from);
    return chunk.trim();
  }
  return "";
}
