<div align="center">

<img src="docs/assets/icon.png" width="88" height="88" alt="Mochi Icon" />

# Mochi

<h3>住在 macOS 刘海里的多 Agent 协同工作台</h3>

<p>
  <strong>简体中文</strong> &nbsp;|&nbsp; <a href="README.en.md">English</a>
</p>

<p>
  按下 <code>⌥ + Space</code> 从 MacBook 顶部刘海唤出统一控制面，在一个原生窗口里调度本机已安装的 CLI 编码 Agent。<br />
  不重造推理循环，不托管你的凭证，一切都在本地完成。
</p>

<p>
  <a href="#快速开始">快速开始</a>
  &nbsp;&middot;&nbsp;
  <a href="#为什么是-mochi">为什么是 Mochi</a>
  &nbsp;&middot;&nbsp;
  <a href="#核心体验">核心体验</a>
  &nbsp;&middot;&nbsp;
  <a href="#支持的-agent">支持的 Agent</a>
  &nbsp;&middot;&nbsp;
  <a href="#开发者参考">开发者参考</a>
</p>

<p>
  <sub>macOS 14.0+ &nbsp;|&nbsp; Version 0.0.1 &nbsp;|&nbsp; MIT License</sub>
</p>

<br />

<img src="docs/assets/mochi-preview.png" width="760" alt="Mochi macOS 刘海工作台实机界面" />

</div>

<br />

## 为什么是 Mochi

如果你的工作流里同时用着 Claude Code、Codex、OpenCode 或 Cursor，日常体验往往是这样的：多个终端标签页来回切换、会话状态分散在各自的目录里、想换个模型或配个 MCP 要翻不同格式的配置文件、Agent 改坏文件时还得手动 `git checkout`。

**Mochi 想做的是一个足够克制的桌面入口：**

- **它不是另一个云端套壳客户端** —— 底层完全复用你本机已经登录授权的 CLI Agent，所有推理与文件操作都直接发生在你的机器上。
- **它不占用额外的屏幕空间** —— 平时静默收起在 MacBook 顶部刘海中，需要时通过快捷键或悬停滑出，全屏工作时自动避让。
- **它把控制权还给你** —— 模型切换、推理强度调整、高危命令二次确认、Git Worktree 隔离与 Checkpoint 回滚，全部收拢在同一个交互界面里。

---

## 核心体验

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>原生刘海工作台</h4>
      <p>
        基于 Swift 与 AppKit 打造的刘海悬浮面板，支持 <code>⌥ + Space</code> 全局热键唤出、鼠标悬停自动展开、全屏应用自动收起，以及中/英文界面与外观自定义。
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>多 Agent 无缝切换</h4>
      <p>
        自动扫描本机已安装的 CLI 与登录状态。在同一个输入框里即可切换引擎、模型、推理强度（Effort）、运行模式与审批策略，并支持 <code>/</code> 斜杠命令补全与自定义 Agent Profile。
      </p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>可审查、可回滚的执行过程</h4>
      <p>
        支持思维链折叠、Markdown 代码高亮与工具调用追踪。涉及文件写入或命令执行时弹出交互式确认；配合 Git Worktree 分支隔离与 Checkpoint 检查点，随时回滚实验性改动。
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>内置终端与扩展中心</h4>
      <p>
        内嵌基于 <code>xterm.js</code> 与 <code>node-pty</code> 的双向终端，需要时可随时接管底层命令行；同时提供 Skills、Plugins 与 MCP 服务的统一管理面板及本地活跃度热力图。
      </p>
    </td>
  </tr>
</table>

---

## 支持的 Agent

Mochi 本地 Gateway 启动时会自动探测本机 CLI 环境与认证状态（定义于 [`gateway/src/discovery/agents.ts`](gateway/src/discovery/agents.ts)）：

| Agent | Provider ID | CLI 命令 | 接入协议 |
| :--- | :--- | :--- | :--- |
| <img src="Sources/Mochi/Resources/agent-icons/claude-code.png" width="18" height="18" align="absmiddle" /> &nbsp;**Claude Code** | `claude-code` | `claude` | Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/codex.png" width="18" height="18" align="absmiddle" /> &nbsp;**Codex CLI** | `codex` | `codex` | ACP · Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/opencode.png" width="18" height="18" align="absmiddle" /> &nbsp;**OpenCode** | `opencode` | `opencode` | ACP · Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/gemini-cli.png" width="18" height="18" align="absmiddle" /> &nbsp;**Antigravity** | `antigravity` | `agy`, `antigravity` | ACP · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/cursor.png" width="18" height="18" align="absmiddle" /> &nbsp;**Cursor Agent** | `cursor` | `cursor-agent`, `agent` | PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/pi.png" width="18" height="18" align="absmiddle" /> &nbsp;**Pi** | `pi` | `pi` | ACP · Stream JSON · PTY · MCP |

> 也可以在设置中添加自定义 **Agent Profile**，基于上述任意引擎挂载自定义的启动命令与环境变量。

---

## 快速开始

### 运行环境

- **系统**：macOS 14.0 (Sonoma) 或更高版本
- **构建工具**：Swift 5.9+（Xcode 15+ 或 Command Line Tools）、Node.js 20+ 与 npm
- **前置准备**：本机至少安装并登录任意一款受支持的 CLI Agent（如 `claude`、`codex`、`opencode` 等）

### 构建并运行独立应用

打包脚本 [`scripts/package-app.sh`](scripts/package-app.sh) 会编译本地 Gateway 与 Swift Release 版本，并将精简版 Node.js 运行时内嵌进应用包，生成的 `Mochi.app` 可直接运行：

```bash
npm install --prefix gateway
npm run package
open ./build/Mochi.app
```

### 源码开发与运行

```bash
# 安装网关依赖并构建全部目标
npm install --prefix gateway
npm run build:all

# 启动 macOS 客户端（会自动拉起本地 Gateway）
swift run Mochi
```

---

## 开发者参考

<details>
<summary><strong>目录结构与本地架构</strong></summary>

Mochi 采用 **原生客户端 + 本地守护网关** 的双进程结构，两者通过本地回环地址 `127.0.0.1:4096`（HTTP / SSE / WebSocket）通信：

- [`Sources/Mochi/`](Sources/Mochi) — Swift / AppKit / SwiftUI 原生客户端，负责刘海悬浮窗交互、全局热键、Markdown 与 Diff 渲染、内置终端、设置面板及自动更新检查（[`version.json`](version.json)）。
- [`gateway/`](gateway) — TypeScript / Node.js 本地守护网关，负责 CLI Agent 自动发现、ACP 与流式协议适配、`node-pty` 终端多路复用、Git Worktree 隔离、Checkpoint 回滚、扩展安装以及本地统计。
- [`shared/protocol.ts`](shared/protocol.ts) — 客户端与网关共享的类型与事件协议定义。
- [`Tests/MochiTests/`](Tests/MochiTests) & [`gateway/tests/`](gateway/tests) — Swift 与 Gateway 测试套件。

</details>

<details>
<summary><strong>配置文件位置</strong></summary>

- `~/.config/mochi/config.json`：客户端配置（`activeProviderId`、`workspacePath`、`globalHotkey`、`appLanguage`、`autoExpandOnHover`、`autoCollapseOnFullScreen`、`autoCheckForUpdates` 等）。
- `~/.cache/mochi/settings.json`：Gateway 运行时配置（例如自定义 `agentProfiles`）。
- `~/.config/mochi/sessions.json`：本地会话历史记录。

</details>

<details>
<summary><strong>测试与验证命令</strong></summary>

```bash
# 运行全部测试（Gateway 类型检查/单测 + Swift 单测）
npm test

# 仅验证 Gateway
npm run typecheck --prefix gateway && npm test --prefix gateway

# 仅验证 Swift 客户端
swift test
```

</details>

---

## 参与贡献与反馈

Mochi 欢迎各种形式的参与和共建！无论你是发现了一个影响体验的 Bug、希望接入新的 CLI Agent，还是想亲自提交代码优化刘海交互：

- **遇到问题或有新想法？** 欢迎按照仓库表单指引 [提交 Issue](https://github.com/Wholiver/Mochi/issues/new/choose)（支持 Bug 反馈、功能建议与 Agent 适配申请）。
- **想直接动手改进？** 非常鼓励你提交 [Pull Request](https://github.com/Wholiver/Mochi/pulls)！无论是文档润色、测试补充还是新特性实现，请先阅读 [贡献指南](CONTRIBUTING.md) 并按 PR 模板填写说明。

---

<div align="center">

[提交 Issue](https://github.com/Wholiver/Mochi/issues/new/choose) &nbsp;&middot;&nbsp;
[提交 PR](https://github.com/Wholiver/Mochi/pulls) &nbsp;&middot;&nbsp;
[架构与演进文档](docs/README.md) &nbsp;&middot;&nbsp;
[贡献指南](CONTRIBUTING.md) &nbsp;&middot;&nbsp;
[安全策略](SECURITY.md) &nbsp;&middot;&nbsp;
[行为准则](CODE_OF_CONDUCT.md) &nbsp;&middot;&nbsp;
[MIT License](LICENSE)

</div>
