# NotchAgent（macOS 刘海 · 多 Agent 入口）

NotchAgent 常驻 macOS 刘海：Bloub + 对话面板 + **ACP Gateway**（接入外部编码 Agent）+ **MacControl MCP**（独占桌面操控）。

> 本应用**不再自研** `while (tool_calls)` Agent 环。推理与工具由 Codex / Claude Code / Cursor / Gemini / OpenCode / Copilot / Pi 等外部平台完成；刘海只做入口、权限确认与状态渲染。

## 架构

```
刘海 UI (Swift)
    │  SSE :4096
    ▼
gateway/  ACP Hub (TypeScript)
    │  stdio ACP
    ▼
外部 Agent（codex-acp / claude-agent-acp / cursor-agent / …）
```

- **Gateway**（`gateway/`）：Provider Registry + ACP Client；把 `session/update` 映射为既有 SSE 事件。
- **Providers（T1）**：Codex、Claude Code、Cursor Agent、Gemini CLI、OpenCode、GitHub Copilot、Pi。
- **刘海 UI**：消费 `status` / `narrate` / `text_delta` / `tool_*` / `needs_confirm` / `provider`。

## 开发运行

```bash
# 构建 gateway
cd gateway && npm install && npm run build && cd ..

# 可选：单独跑 gateway
PORT=4096 node gateway/dist/index.cjs

# 启动刘海应用
swift run NotchAgent
```

热键：`⌥ + Space` 展开/收起。

各 Agent 需本机已安装并完成各自登录（例如 `codex login`、`claude auth login`、`agent login`）。

## 打包

```bash
./scripts/package-app.sh
open ./build/NotchAgent.app
```

会嵌入 `gateway/dist/index.cjs`。

## 配置

`~/.config/notch-agent/config.json`：

```json
{
  "activeProviderId": "codex",
  "workspacePath": "/Users/you/project",
  "characterShape": "squircle",
  "characterColor": "#ffffff",
  "globalHotkey": "⌥Space",
  "autoExpandOnHover": true,
  "autoCollapseOnFullScreen": true
}
```

可选覆盖 Provider 表：`~/.config/notch-agent/agents.json`（默认见 `gateway/agents.default.json`）。

## 测试

```bash
cd gateway && npm test
swift test
```
