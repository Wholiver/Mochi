# NotchAgent（macOS 刘海私人助手）

NotchAgent 常驻 macOS 刘海：Bloub 吉祥物 + 对话面板 + 本地 Agent Runtime + **MacControl MCP**（独占桌面操控）。

## 架构

- **Agent Runtime**（`agent/`，TypeScript）：单循环 `while (tool_calls)`、JSONL 会话、人性化 `narrate` 旁白、例行任务。
- **Agent 工具**：bash / 文件 / 搜索 / 网络 / 记忆 / todo / 时间 / routines（**不含** Mac 操控）。
- **MacControl MCP**（`Sources/MacControl*` + `skills/mac-control`）：App / GUI / OSA / 剪贴板 / 窗口 / OCR。职责与 Agent 工具零重叠。
- **刘海 UI**（Swift）：SSE 消费 `status` / `narrate` / `text_delta` / `tool_*` / `needs_confirm`。

## 开发运行

```bash
# 构建 runtime
cd agent && npm install && npm run build && cd ..

# 可选：先单独跑 runtime
PORT=4096 node agent/dist/index.cjs

# 启动刘海应用
swift run NotchAgent
```

热键：`⌥ + Space` 展开/收起。

## 打包

```bash
./scripts/package-app.sh
open ./build/NotchAgent.app
```

会嵌入 `agent/dist/index.js`、`mac-control-mcp` 与 `skills/`。

## 配置

`~/.config/notch-agent/config.json`：

```json
{
  "llmBaseURL": "https://api.openai.com/v1",
  "llmApiKey": "sk-...",
  "llmModel": "gpt-4o",
  "characterShape": "hexagon",
  "characterColor": "#0f172a",
  "globalHotkey": "⌥Space",
  "autoExpandOnHover": true
}
```

记忆与例行：`~/.config/notch-agent/bot/`。会话 JSONL：`~/.config/notch-agent/sessions/`。

可选心跳：`HEARTBEAT=1 LLM_BASE_URL=... LLM_API_KEY=... LLM_MODEL=... node agent/dist/index.cjs`

## 测试

```bash
cd agent && npm test
swift test
```
