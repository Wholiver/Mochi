<div align="center">

<img src="docs/assets/mochi-icon.svg" width="96" height="96" alt="Mochi Icon" />

# Mochi

**住在 macOS 刘海里的本地多 Agent 协同工作台**

<p>
  <strong>简体中文</strong> &nbsp;|&nbsp; <a href="README.en.md">English</a>
</p>

<p>
  <a href="https://github.com/Wholiver/Mochi/releases/tag/v0.0.1"><img src="https://img.shields.io/badge/release-v0.0.1-111318?style=flat-square&logo=github" alt="Release v0.0.1" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-0F172A?style=flat-square&logo=apple" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift%205.9%20%2B%20TypeScript-1E293B?style=flat-square&logo=swift" alt="Swift + TypeScript" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-10B981?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  按下 <code>⌥ + Space</code> 从 MacBook 顶部刘海唤出统一控制面，在一个原生窗口里调度本机已安装的 CLI 编码 Agent。<br />
  不重造推理循环，不托管你的凭证，一切都在本地完成。
</p>

<p>
  <a href="#安装与快速开始">安装与下载</a>
  &nbsp;&middot;&nbsp;
  <a href="#为什么选择-mochi">为什么选择 Mochi</a>
  &nbsp;&middot;&nbsp;
  <a href="#核心能力">核心能力</a>
  &nbsp;&middot;&nbsp;
  <a href="#支持的-agent">支持的 Agent</a>
  &nbsp;&middot;&nbsp;
  <a href="#本地架构">本地架构</a>
</p>

<br />

<img src="docs/assets/mochi-cockpit-showcase.svg" width="840" alt="Mochi macOS 刘海工作台示意" />

</div>

<br />

## 为什么选择 Mochi

如果你日常同时使用 Claude Code、Codex、OpenCode 或 Cursor，工作流往往会被割裂在多个终端标签页、分散的会话目录和不同格式的配置文件中。

**Mochi 提供一个克制、原生、零云端托管的桌面入口：**

- **完全本地运行** —— 直接复用你本机已安装并登录的 CLI Agent，所有推理、凭证与文件读写都在本地完成。
- **不占屏幕空间** —— 平时静默收起在 MacBook 刘海（或顶部药丸）中，通过 `⌥ + Space` 或悬停展开，全屏应用时自动避让。
- **控制权收拢一处** —— 模型与推理强度切换、高危命令二次确认、Git Worktree 隔离、Checkpoint 回滚与内置终端，全部统一在同一个面板里。

---

## 核心能力

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>原生刘海工作台</h4>
      <p>
        基于 Swift 与 AppKit 构建，自适应物理刘海与普通屏幕药丸形态。支持 <code>⌥ + Space</code> 全局热键、悬停展开、高度拖拽调节、全屏自动隐藏与中英双语界面。
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>多 Agent 统一调度</h4>
      <p>
        本地网关自动探测已安装的 CLI 与登录状态。在同一个输入框即可切换引擎、模型、推理强度（Effort）与审批策略，支持 <code>/</code> 斜杠命令与自定义 Agent Profile。
      </p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>可审查、可回滚的执行流</h4>
      <p>
        支持思维链折叠、Markdown 高亮、工具调用追踪与 Diff 预览。文件写入或敏感命令执行前弹出交互式确认，并配合 Git Worktree 隔离与 Checkpoint 一键回滚。
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>内置终端与扩展管理</h4>
      <p>
        内嵌基于 <code>xterm.js</code> 与 <code>node-pty</code> 的双向终端，随时接管底层命令行；统一管理 Skills、Plugins、MCP 服务，并记录本地活跃度热力图。
      </p>
    </td>
  </tr>
</table>

---

## 支持的 Agent

本地 Gateway 启动时会自动探测本机 CLI 与认证状态（定义于 [`gateway/src/discovery/agents.ts`](gateway/src/discovery/agents.ts)）：

| Agent | Provider ID | CLI 命令 | 接入协议 |
| :--- | :--- | :--- | :--- |
| <img src="Sources/Mochi/Resources/agent-icons/claude-code.png" width="18" height="18" align="absmiddle" /> &nbsp;**Claude Code** | `claude-code` | `claude` | Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/codex.png" width="18" height="18" align="absmiddle" /> &nbsp;**Codex CLI** | `codex` | `codex` | ACP · Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/opencode.png" width="18" height="18" align="absmiddle" /> &nbsp;**OpenCode** | `opencode` | `opencode` | ACP · Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/gemini-cli.png" width="18" height="18" align="absmiddle" /> &nbsp;**Antigravity** | `antigravity` | `agy`, `antigravity` | ACP · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/cursor.png" width="18" height="18" align="absmiddle" /> &nbsp;**Cursor Agent** | `cursor` | `cursor-agent`, `agent` | PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/pi.png" width="18" height="18" align="absmiddle" /> &nbsp;**Pi** | `pi` | `pi` | ACP · Stream JSON · PTY · MCP |

> 也可以在设置中添加自定义 **Agent Profile**，基于上述任意引擎挂载自定义启动命令与环境变量。

---

## 本地架构

Mochi 采用 **Swift 原生客户端 + TypeScript 本地守护网关** 的双进程架构，通过回环地址 `127.0.0.1:4096`（HTTP / SSE / WebSocket）通信：

<div align="center">
  <img src="docs/assets/mochi-architecture.svg" width="840" alt="Mochi 双进程本地架构图" />
</div>

<details>
<summary><strong>目录结构与职责说明</strong></summary>

- [`Sources/Mochi/`](Sources/Mochi) — Swift / AppKit / SwiftUI 原生客户端，负责刘海悬浮窗交互、全局热键、Markdown 与 Diff 渲染、内置终端、设置面板及自动更新检查（[`version.json`](version.json)）。
- [`gateway/`](gateway) — TypeScript / Node.js 本地守护网关，负责 CLI Agent 自动发现、ACP 与流式协议适配、`node-pty` 终端多路复用、Git Worktree 隔离、Checkpoint 回滚、扩展安装与本地遥测。
- [`shared/protocol.ts`](shared/protocol.ts) — 客户端与网关共享的数据模型与事件协议。
- [`Tests/MochiTests/`](Tests/MochiTests) & [`gateway/tests/`](gateway/tests) — Swift 与 Gateway 测试套件。

</details>

---

## 安装与快速开始

### 方式一：下载预编译 DMG（推荐）

前往 [GitHub Releases](https://github.com/Wholiver/Mochi/releases/latest) 下载 `Mochi-0.0.1-arm64.dmg`（适用于 Apple Silicon / macOS 14.0+），打开后将 `Mochi.app` 拖入 `Applications` 文件夹。

> [!NOTE]
> **首次打开未公证应用提示**：当前版本采用 Ad-hoc 本地签名。如遇系统提示“已损坏，无法打开”或“无法验证开发者”，请在拖入 `/Applications` 后在终端执行以下命令清除隔离属性（DMG 内也附带了完整的中英文排查指南）：
> ```bash
> xattr -cr /Applications/Mochi.app
> ```

### 方式二：从源码构建与运行

**环境要求**：macOS 14.0+、Swift 5.9+（Xcode 15+ 或 Command Line Tools）、Node.js 20+、至少安装一款受支持的 CLI Agent。

```bash
# 1. 安装网关依赖
npm install --prefix gateway

# 2a. 打包独立 macOS 应用（内嵌精简 Node.js 与 Gateway）
npm run package
open ./build/Mochi.app

# 2b. 或以开发模式直接运行
npm run build:all
swift run Mochi
```

---

## 开发者参考

<details>
<summary><strong>配置文件位置</strong></summary>

- `~/.config/mochi/config.json`：客户端配置（`activeProviderId`、`workspacePath`、`globalHotkey`、`appLanguage`、`autoExpandOnHover`、`autoCollapseOnFullScreen`、`autoCheckForUpdates` 等）。
- `~/.cache/mochi/settings.json`：Gateway 运行时配置（例如自定义 `agentProfiles`）。
- `~/.config/mochi/sessions.json`：本地会话历史记录。

</details>

<details>
<summary><strong>测试与验证命令</strong></summary>

```bash
# 运行全部测试（Gateway 类型检查与单测 + Swift 单测）
npm test

# 仅验证 Gateway
npm run typecheck --prefix gateway && npm test --prefix gateway

# 仅验证 Swift 客户端
swift test
```

</details>

---

## 参与贡献

欢迎通过 [Issue](https://github.com/Wholiver/Mochi/issues/new/choose) 反馈 Bug、提出功能建议或申请新 Agent 适配；也欢迎阅读 [贡献指南](CONTRIBUTING.md) 后提交 [Pull Request](https://github.com/Wholiver/Mochi/pulls)。

<div align="center">
  <br />
  <a href="https://github.com/Wholiver/Mochi/releases">Releases</a> &nbsp;&middot;&nbsp;
  <a href="docs/README.md">架构文档</a> &nbsp;&middot;&nbsp;
  <a href="CONTRIBUTING.md">贡献指南</a> &nbsp;&middot;&nbsp;
  <a href="SECURITY.md">安全策略</a> &nbsp;&middot;&nbsp;
  <a href="CODE_OF_CONDUCT.md">行为准则</a> &nbsp;&middot;&nbsp;
  <a href="LICENSE">MIT License</a>
</div>
