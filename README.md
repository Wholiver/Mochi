# Mochi

[![Platform: macOS 14+](https://img.shields.io/badge/Platform-macOS%2014%2B-black?logo=apple)](https://www.apple.com/macos/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange.svg?logo=swift)](https://swift.org)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.7-blue.svg?logo=typescript)](https://www.typescriptlang.org)

> macOS 刘海协同工作台 · 多 Agent 统一入口与控制面

Mochi 是一款常驻 macOS 顶部刘海区域的轻量级 AI 交互中枢。它不重新造轮子实现 Agent 内部推理环，而是作为本地原生桌面入口，统一聚合与调度本机已安装的各类 CLI 编码 Agent（如 Claude Code、Codex、OpenCode、Cursor 等）。

---

## 🌟 核心特性

- 🏔 **原生刘海集成**：贴合 MacBook 刘海人机工程，支持平滑展开与隐藏，快捷键随时唤出 (`⌥ + Space`)。
- 🤖 **多 Agent 适配**：通过本地 Gateway 支持 ACP (Agent Client Protocol) 与标准流式输出，解耦底层模型能力。
- 💬 **丰富交互展示**：内置思维链折叠展示、代码块高亮复制、工具调用状态追踪以及行级代码 Diff 确认。
- 🌿 **工作区隔离防护**：支持 Git Worktree 独立运行分支，避免对主开发分支造成非预期变更。
- 💻 **内置双向终端**：集成终端会话视图，方便实时观察与接管底层命令行交互。

---

## 📐 系统架构

```
┌──────────────────────────────────────────────┐
│        Mochi 客户端 (macOS / Swift)       │
│    (常驻刘海面板、热键监听、流式 Markdown 与 Diff)   │
└──────────────────────┬───────────────────────┘
                       │ HTTP / SSE / WebSocket (Port: 4096)
┌──────────────────────▼───────────────────────┐
│        本地网关 Gateway (Node.js / TS)         │
│     (Provider 注册、进程管控、Worktree 管理)     │
└──────────────────────┬───────────────────────┘
                       │ stdio / CLI / ACP
┌──────────────────────▼───────────────────────┐
│ 外部 Agent 引擎 (Claude Code / Codex / OpenCode 等) │
└──────────────────────────────────────────────┘
```

---

## 🚀 快速上手

### 环境要求

- macOS 14.0 (Sonoma) 或更高版本
- Node.js 18+
- Swift 5.9+ / Xcode 命令行工具

### 本地编译运行

```bash
# 1. 安装网关依赖并构建
cd gateway
npm install
npm run build
cd ..

# 2. 运行 Swift 原生程序
swift run Mochi
```

> **提示**：首次使用前，请确保本机已安装并登录了相应的 CLI 工具（例如通过 `claude` 或 `codex` 完成初始授权）。

### 构建独立应用 (.app)

```bash
./scripts/package-app.sh
open ./build/Mochi.app
```

---

## ⚙️ 配置文件

应用配置保存在用户主目录下：`~/.config/mochi/config.json`

```json
{
  "activeProviderId": "codex",
  "workspacePath": "~/your-project",
  "globalHotkey": "⌥Space",
  "autoExpandOnHover": true
}
```

如需扩展或调整支持的 Agent 列表，可参考 `gateway/agents.default.json`。

---

## 📄 社区与开源

- **许可协议**：[MIT License](LICENSE)
- **贡献指南**：[CONTRIBUTING.md](CONTRIBUTING.md)
- **行为规范**：[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)
- **安全说明**：[SECURITY.md](SECURITY.md)
