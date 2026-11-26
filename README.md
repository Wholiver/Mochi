# Mochi

macOS 刘海区域的本地多 Agent 工作台。

Mochi 常驻于 MacBook 顶部刘海，通过本地 Gateway（`127.0.0.1:4096`）直接调度本机已安装的 CLI 编码 Agent，将多 Agent 会话、内置终端、代码审查与工作区隔离整合到同一个原生桌面入口中，复用本机 CLI 自身的登录凭证，不经过云端中转。

## 支持的 Agent

Gateway 启动时会自动扫描本机已安装的 CLI 工具与认证状态（定义于 [`gateway/src/discovery/agents.ts`](gateway/src/discovery/agents.ts)）：

| Agent | Provider ID | CLI 命令 | 接入方式 |
| :--- | :--- | :--- | :--- |
| Claude Code | `claude-code` | `claude` | Stream JSON / PTY / MCP |
| Codex CLI | `codex` | `codex` | ACP / Stream JSON / PTY / MCP |
| OpenCode | `opencode` | `opencode` | ACP / Stream JSON / PTY / MCP |
| Antigravity | `antigravity` | `agy`, `antigravity` | ACP / PTY / MCP |
| Cursor Agent | `cursor` | `cursor-agent`, `agent` | PTY / MCP |
| Pi | `pi` | `pi` | ACP / Stream JSON / PTY / MCP |

也可以在设置中添加自定义 **Agent Profile**，基于已有引擎覆盖启动命令与环境变量。

## 功能概览

- **刘海面板与快捷键**：默认使用 `⌥ + Space` 唤出，支持悬停展开、全屏应用自动收起、开机自启以及中/英文界面切换。
- **统一会话控制**：支持在对话中切换模型、推理强度、运行模式与审批策略，提供 `/` 斜杠命令补全、思维链折叠与 Markdown 代码高亮。
- **隔离与安全确认**：支持 Git Worktree 独立分支运行与 Checkpoint 检查点回滚，文件写入及命令执行等高危操作会触发交互式二次确认。
- **内置终端与扩展**：内嵌基于 `xterm.js` 与 `node-pty` 的双向终端，支持 Skills / Plugins / MCP 扩展安装管理及本地使用热力图统计。
- **更新检查**：通过仓库根目录的 [`version.json`](version.json) 检查新版本。

## 快速开始

### 环境要求

- macOS 14.0 (Sonoma) 或更高版本
- Swift 5.9+（Xcode 15+ 或 Command Line Tools）
- Node.js 20+ 与 npm（仅源码构建时需要；打包生成的 `Mochi.app` 已内嵌精简版 Node.js 运行时）

### 打包独立应用

```bash
npm install --prefix gateway
npm run package
open ./build/Mochi.app
```

打包脚本 [`scripts/package-app.sh`](scripts/package-app.sh) 会编译 Gateway 产物与 Swift Release 二进制，并将 Node.js 运行时一并打入 `build/Mochi.app`。

### 源码调试与测试

```bash
# 构建 Gateway 与 Swift 客户端
npm install --prefix gateway
npm run build:all

# 启动桌面客户端（会自动拉起本地 Gateway）
swift run Mochi

# 运行全部测试（Gateway 类型检查/单测 + Swift 单测）
npm test
```

## 项目结构

- [`Sources/Mochi/`](Sources/Mochi)：Swift / AppKit / SwiftUI 原生客户端（刘海窗口、会话视图、终端、设置、更新检查与 Gateway 进程管理）。
- [`gateway/`](gateway)：TypeScript 本地守护网关（Agent 发现、ACP/CLI 适配、PTY 多路复用、Worktree 与 Checkpoint 管理、扩展安装与本地统计）。
- [`shared/protocol.ts`](shared/protocol.ts)：客户端与网关共享的接口与事件协议定义。
- [`Tests/MochiTests/`](Tests/MochiTests) 与 [`gateway/tests/`](gateway/tests)：客户端与网关测试套件。

## 配置文件

- `~/.config/mochi/config.json`：客户端偏好设置（`activeProviderId`、`workspacePath`、`globalHotkey`、`appLanguage`、`autoExpandOnHover`、`autoCollapseOnFullScreen`、`autoCheckForUpdates` 等）。
- `~/.cache/mochi/settings.json`：Gateway 运行时配置（如自定义 `agentProfiles`）。
- `~/.config/mochi/sessions.json`：本地会话历史记录。

## 相关文档

- [架构与演进文档索引](docs/README.md)
- [贡献指南](CONTRIBUTING.md)
- [安全策略](SECURITY.md)
- [行为准则](CODE_OF_CONDUCT.md)
- [MIT License](LICENSE)
