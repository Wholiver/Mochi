# Mochi

[![Platform: macOS 14+](https://img.shields.io/badge/Platform-macOS%2014%2B-black?logo=apple)](https://www.apple.com/macos/)
[![Version: 2.0.0](https://img.shields.io/badge/Version-2.0.0-blue.svg)](version.json)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange.svg?logo=swift)](https://swift.org)
[![TypeScript 5.7](https://img.shields.io/badge/TypeScript-5.7-blue.svg?logo=typescript)](https://www.typescriptlang.org)

> macOS 刘海协同工作台 · 多 Agent 统一入口与本地控制面

**Mochi** 是一款常驻 macOS 顶部刘海区域的轻量级多 Agent 桌面工作台。它不重复造轮子实现底层推理循环，而是通过原生 Swift/AppKit 刘海交互界面与本地 TypeScript Gateway，统一聚合、调度与管理本机已安装的各类 CLI 编码 Agent。

---

## ✨ 核心特性

- **🏔 原生刘海交互**：贴合 MacBook 刘海人机工程的悬浮工作台，支持全局快捷键唤出（默认 `⌥ + Space`）、悬停自动展开、全屏应用自动收起、开机自启以及中/英文界面切换（`zh-Hans` / `en`）。
- **🤖 多 Agent 统一调度**：自动扫描本机已安装的 CLI Agent 与认证状态，支持在会话中动态切换模型、推理强度（Effort）、运行模式与审批策略，并提供 `/` 斜杠命令补全与自定义 Agent Profile 扩展。
- **💬 流式富文本与审查**：支持思维链（Reasoning）折叠展示、Markdown 代码块高亮与复制、工具调用状态追踪，以及高危操作（文件写入、命令执行等）二次确认弹窗。
- **🧩 扩展与账号中心**：内置 Extensions 管理器（支持 Skills、Plugins 与 MCP 服务的浏览、安装与卸载）及账号中心（CLI 安装引导、登录状态检测、本地活跃度热力图统计）。
- **🌿 工作区隔离与回滚**：支持 Git Worktree 独立分支运行与 Checkpoint 检查点回滚，避免 Agent 实验性改动直接污染主开发分支。
- **💻 内置双向终端**：基于 `xterm.js` 与 `node-pty` 的嵌入式终端视图，支持实时查看与接管底层命令行交互。
- **🔄 自动更新检查**：内置更新检查器，定期通过 `version.json`（支持 GitHub / Gitee 镜像）检测新版本并提示下载。

---

## 🤖 支持的 Agent 引擎

Mochi 本地 Gateway 内置对以下 6 款 CLI Agent 的自动发现与适配（定义于 [`gateway/src/discovery/agents.ts`](gateway/src/discovery/agents.ts)）：

| Agent | Provider ID | CLI 命令 | 支持能力 |
| :--- | :--- | :--- | :--- |
| **Claude Code** | `claude-code` | `claude` | Stream JSON / PTY / MCP |
| **Codex CLI** | `codex` | `codex` | ACP / Stream JSON / PTY / MCP |
| **OpenCode** | `opencode` | `opencode` | ACP / Stream JSON / PTY / MCP |
| **Antigravity** | `antigravity` | `agy`, `antigravity` | ACP / PTY / MCP |
| **Cursor Agent** | `cursor` | `cursor-agent`, `agent` | PTY / MCP |
| **Pi** | `pi` | `pi` | ACP / Stream JSON / PTY / MCP |

此外，你也可以在设置中配置自定义 **Agent Profile**，基于已有底层引擎挂载自定义启动命令与环境变量。

---

## 📐 系统架构

```text
┌────────────────────────────────────────────────────────┐
│            Mochi 客户端 (macOS / Swift / AppKit)         │
│   刘海悬浮窗 · 全局热键 · Markdown/Diff 渲染 · 终端 · 设置   │
└───────────────────────────┬────────────────────────────┘
                            │ HTTP / SSE / WebSocket (127.0.0.1:4096)
┌───────────────────────────▼────────────────────────────┐
│            本地守护网关 Gateway (Node.js / TypeScript)     │
│  Agent 发现 · 会话与选项管理 · Worktree/Checkpoint · PTY  │
└───────────────────────────┬────────────────────────────┘
                            │ ACP / Stream JSON / PTY stdio
┌───────────────────────────▼────────────────────────────┐
│     本机 CLI Agent 引擎 (Claude Code / Codex / OpenCode 等) │
└────────────────────────────────────────────────────────┘
```

---

## 🚀 快速上手

### 环境要求

- **操作系统**：macOS 14.0 (Sonoma) 或更高版本
- **编译工具**：Swift 5.9+ / Xcode 15+（或 Xcode Command Line Tools）
- **Node.js**：Node.js 20+（推荐，最低 18+）及 npm（仅源码构建/开发时需要；打包后的 `Mochi.app` 已内置精简版 Node.js 运行时）

### 方式一：打包独立桌面应用 (`Mochi.app`)

```bash
# 1. 安装网关依赖
npm install --prefix gateway

# 2. 构建并打包 Mochi.app（会自动编译 Gateway、Swift Release 版并内嵌 Node.js）
npm run package
# 或直接执行: ./scripts/package-app.sh

# 3. 启动应用
open ./build/Mochi.app
```

### 方式二：本地源码运行与调试

```bash
# 1. 安装依赖并构建 Gateway 与 Swift 客户端
npm install --prefix gateway
npm run build:all

# 2. 启动 macOS 客户端（会自动拉起本地 Gateway）
swift run Mochi
```

> **提示**：使用前请确保本机至少已安装并完成登录授权一款受支持的 CLI Agent（例如 `claude`、`codex`、`opencode` 或 `agy`），也可以在 Mochi 首次引导页或用户中心中查看检测与安装状态。

---

## 📂 目录结构

```text
.
├── Sources/Mochi/          # macOS 原生客户端（SwiftUI / AppKit / Resources）
│   ├── AgentBridge/        # Gateway 进程托管、HTTP/SSE/WS 客户端与系统通知
│   ├── Config/             # 本地配置、多语言 L10n、生命周期与自动更新
│   └── UI/                 # 刘海窗口、会话列表、Markdown/Diff、终端、扩展与设置界面
├── gateway/                # 本地后台守护网关（TypeScript / Express / ws / node-pty）
│   ├── src/adapters/       # ACP、Claude、Codex、Pi 等协议适配器
│   ├── src/discovery/      # Agent 自动发现、账号绑定、会话选项、Slash 目录与扩展安装
│   ├── src/multiplexer/    # PTY 与 Stream JSON 多路复用
│   ├── src/session/        # 会话管理、Worktree 隔离、Checkpoint 回滚与历史采集
│   └── src/telemetry/      # 本地使用活跃度热力图统计
├── shared/                 # 客户端与网关共享的通讯协议类型定义 (protocol.ts)
├── Tests/MochiTests/       # Swift 客户端单元测试
├── gateway/tests/          # Gateway 单元测试与 E2E 测试
├── scripts/                # 应用打包脚本 (package-app.sh)
├── docs/                   # 架构调研、设计演进与验证报告索引
└── version.json            # 自动更新检查清单
```

---

## ⚙️ 配置文件

- **客户端配置**：`~/.config/mochi/config.json`

```json
{
  "activeProviderId": "codex",
  "workspacePath": "/Users/yourname/your-project",
  "globalHotkey": "⌥Space",
  "autoExpandOnHover": true,
  "autoCollapseOnFullScreen": true,
  "appLanguage": "system",
  "autoCheckForUpdates": true,
  "characterShape": "squircle",
  "characterColor": "#ffffff"
}
```

- **Gateway 运行时设置**（如自定义 `agentProfiles`）：`~/.cache/mochi/settings.json`
- **本地会话记录**：`~/.config/mochi/sessions.json`

---

## 🧪 测试与构建命令

```bash
# 运行全部测试（Gateway 单元测试 + Swift 单元测试）
npm test

# 仅运行 Gateway 类型检查与测试
cd gateway && npm run typecheck && npm test

# 仅运行 Swift 测试
swift test
```

---

## 📄 开源协议与社区文档

- **许可协议**：[MIT License](LICENSE)
- **贡献指南**：[CONTRIBUTING.md](CONTRIBUTING.md)
- **行为准则**：[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)
- **安全策略**：[SECURITY.md](SECURITY.md)
- **架构文档**：[docs/README.md](docs/README.md)
