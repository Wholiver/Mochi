<div align="center">

<img src="docs/assets/mochi-icon.svg" width="96" height="96" alt="Mochi Icon" />

# Mochi

**把所有 AI 编码助手和终端，都收进你的 MacBook 刘海里**

<p>
  <strong>简体中文</strong> &nbsp;|&nbsp; <a href="README.en.md">English</a>
</p>

<p>
  <a href="https://github.com/Wholiver/Mochi/releases/tag/v0.0.1"><img src="https://img.shields.io/badge/release-v0.0.1-111318?style=flat-square&logo=github" alt="Release v0.0.1" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-0F172A?style=flat-square&logo=apple" alt="macOS 14.0+" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-10B981?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  <a href="#立即下载">立即下载</a>
  &nbsp;&middot;&nbsp;
  <a href="#为什么用-mochi">核心亮点</a>
  &nbsp;&middot;&nbsp;
  <a href="#支持的-ai-agent">支持的 Agent</a>
  &nbsp;&middot;&nbsp;
  <a href="#常见问题">常见问题</a>
</p>

</div>

<br />

## 为什么用 Mochi

如果你平时会在电脑上同时使用 Claude Code、Codex、OpenCode、Cursor 等多个 AI 编码工具，工作桌面往往会变成这样：开了好几个终端窗口、对话记录四处分散、为了装一个 MCP 或 Skill 要改不同格式的配置文件，屏幕越来越乱。

**Mochi 把这些高频操作全部收进 MacBook 顶部的刘海里，让桌面重新保持干净：**

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>1. 住在刘海里，用完即收不占空间</h4>
      <p>
        Mochi 直接贴合在 MacBook 顶部刘海（非刘海屏显示为顶部小药丸）。平时安静收起，不遮挡代码和浏览器；需要时按下 <code>⌥ + Space</code> 或鼠标轻触顶部即可展开，全屏看视频或写代码时还会自动隐藏。
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>2. 多款 AI Agent 聚合在一个窗口</h4>
      <p>
        不用再开五六个终端分别运行不同的助手。Mochi 自动识别你电脑上已安装并登录的 CLI Agent，在一个窗口里就能随时切换 Agent、模型和思考强度，所有对话记录统一保存、一目了然。
      </p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>3. 内置多标签终端，分类管理更省心</h4>
      <p>
        刘海窗口里直接自带终端，支持创建多个标签页并对终端进行分类管理（例如前端服务、后端构建、测试日志）。写代码、跑命令和让 AI 改文件都在同一个地方完成，省下大量桌面空间。
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>4. 插件中心一键安装 Skill、MCP 与 Plugin</h4>
      <p>
        不用再手动翻找、编辑各种复杂的 JSON 或配置文件。通过内置的插件中心，可以快速浏览、安装和管理 <strong>Skills</strong>、<strong>MCP 工具</strong> 与 <strong>Plugins</strong>，装好即用。
      </p>
    </td>
  </tr>
</table>

### 更多贴心细节

- **安全可控**：AI 修改文件或执行高危命令前会弹出确认提示；支持 Git Worktree 分支隔离与 Checkpoint 检查点，改坏了也能随时回退。
- **纯本地运行**：直接复用你本机已经登录好的 CLI 工具，不上传你的密钥或凭证到第三方服务器。
- **顺手的小交互**：支持文件/图片直接拖拽进刘海提问、`/ ` 斜杠快捷命令、面板高度自由拖拽调整，以及中/英文界面切换。

---

## 支持的 AI Agent

只要你电脑上已经安装并登录了以下任意 CLI 工具，打开 Mochi 即可直接使用，无需重新配置账号：

| Agent | 本地命令 | 说明 |
| :--- | :--- | :--- |
| <img src="Sources/Mochi/Resources/agent-icons/claude-code.png" width="18" height="18" align="absmiddle" /> &nbsp;**Claude Code** | `claude` | 支持流式对话、工具调用追踪与 MCP |
| <img src="Sources/Mochi/Resources/agent-icons/codex.png" width="18" height="18" align="absmiddle" /> &nbsp;**Codex CLI** | `codex` | 支持模型与推理强度切换、文件改动确认 |
| <img src="docs/assets/agent-opencode.svg" width="18" height="18" align="absmiddle" /> &nbsp;**OpenCode** | `opencode` | 支持多模型切换与扩展工具调用 |
| <img src="Sources/Mochi/Resources/agent-icons/gemini-cli.png" width="18" height="18" align="absmiddle" /> &nbsp;**Antigravity** | `agy`, `antigravity` | 自动发现本地环境并接入 |
| <img src="docs/assets/agent-cursor.svg" width="18" height="18" align="absmiddle" /> &nbsp;**Cursor Agent** | `cursor-agent`, `agent` | 支持在统一窗口内调度对话 |
| <img src="Sources/Mochi/Resources/agent-icons/pi.png" width="18" height="18" align="absmiddle" /> &nbsp;**Pi** | `pi` | 支持流式输出与工具调用 |

> 也可以在设置中创建自定义 **Agent Profile**，把你自己的 CLI 启动命令和环境变量接入 Mochi。

---

## 立即下载

1. 前往 **[GitHub Releases](https://github.com/Wholiver/Mochi/releases/latest)** 下载最新的 `Mochi-0.0.1-arm64.dmg`（适用于 Apple Silicon M 系列芯片，macOS 14.0+）。
2. 双击打开 DMG，将 `Mochi.app` 拖入 **Applications（应用程序）** 文件夹。
3. 从应用程序中打开 Mochi，按下 `⌥ + Space` 即可开始使用。

> [!TIP]
> **首次打开如果遇到 macOS 安全提示怎么办？**
> 由于目前早期版本尚未购买 Apple 开发者公证证书，如果系统提示“**已损坏，无法打开**”或“**无法验证开发者**”，只需在拖入 `/Applications` 后打开「终端」，执行下面这一行命令即可正常打开（DMG 内的 `安装说明与常见问题` 文件夹也附带了完整图文说明）：
> ```bash
> xattr -cr /Applications/Mochi.app
> ```

---

## 常见问题

<details>
<summary><strong>1. Mochi 会收集或上传我的 API Key 和代码吗？</strong></summary>

不会。Mochi 完全运行在你的本地 Mac 上，底层通过本机回环地址 `127.0.0.1:4096` 与你已安装的 CLI Agent 通信，所有对话、凭证和文件读写都在本地完成。

</details>

<details>
<summary><strong>2. 没有物理刘海的 Mac 或外接显示器可以用吗？</strong></summary>

可以。在没有物理刘海的屏幕或外接显示器上，Mochi 会自动以紧凑的顶部小药丸形态贴合在菜单栏上方，同样支持快捷键唤出、悬停展开与全屏自动隐藏。

</details>

<details>
<summary><strong>3. 为什么终端里看不到我想要的 CLI Agent？</strong></summary>

请先确认该 CLI 工具已安装到系统 `PATH` 中，并且已经在终端里完成登录或配置（例如先在终端运行一次 `claude`、`codex` 或 `opencode` 确认可用），然后重启或在 Mochi 设置中刷新检测即可。

</details>

---

## 开发者与源码构建

<details>
<summary><strong>展开查看本地架构、环境要求与构建命令</strong></summary>

### 1. 本地双进程架构

<div align="center">
  <img src="docs/assets/mochi-architecture.svg" width="800" alt="Mochi 本地双进程架构" />
</div>

| 目录 / 文件 | 技术栈 | 说明 |
| :--- | :--- | :--- |
| [`Sources/Mochi/`](Sources/Mochi) | Swift / AppKit / SwiftUI | 原生 macOS 客户端（刘海交互窗口、全局快捷键、Markdown/Diff 渲染、内嵌终端） |
| [`gateway/`](gateway) | TypeScript / Node.js | 本地守护网关（监听 `127.0.0.1:4096`，负责 CLI 发现、ACP/Stream JSON/PTY 适配与状态存储） |
| [`shared/protocol.ts`](shared/protocol.ts) | TypeScript | 客户端与网关共享通信协议 |
| [`Tests/MochiTests/`](Tests/MochiTests) · [`gateway/tests/`](gateway/tests) | Swift / Node.js | 客户端与网关单元测试 |

### 2. 环境要求

- **操作系统**：macOS 14.0+
- **Swift 工具链**：Swift 5.9+（Xcode 15+ 或 Command Line Tools）
- **Node.js**：Node.js 20+

### 3. 常用命令

**安装网关依赖**

```bash
npm install --prefix gateway
```

**打包独立 `.app` 并启动**

```bash
npm run package
open ./build/Mochi.app
```

**以开发模式运行**

```bash
npm run build:all
swift run Mochi
```

**运行测试与类型检查**

```bash
npm test                          # 运行 Gateway + Swift 全部单元测试
npm run typecheck --prefix gateway # 仅运行 Gateway TypeScript 类型检查
```

</details>

---

## 开源鸣谢

Mochi 的构建离不开以下优秀的开源项目：

| 项目 | 用途 | 协议 |
| :--- | :--- | :--- |
| [xterm.js](https://github.com/xtermjs/xterm.js) & [@xterm/addon-fit](https://github.com/xtermjs/xterm.js) | 客户端内嵌终端模拟器与自适应尺寸插件 | MIT |
| [autosize](https://github.com/jackmoore/autosize) | 刘海输入框（WKWebView）多行文本自动高度调节 | MIT |
| [Beautiful UI / BoringUI](https://www.beautifului.dev/) | PromptBar 宽度测量与自适应布局算法参考 | MIT |
| [OpenCode (`oc-2`)](https://github.com/sst/opencode) | 暗色主题色板 Token（`oc-2.json`）与多 Agent 生态支持 | MIT |
| [Express](https://github.com/expressjs/express) | 本地守护网关 HTTP / SSE 服务框架 | MIT |
| [ws](https://github.com/websockets/ws) | 本地守护网关 WebSocket 服务（PTY 与实时事件流） | MIT |
| [node-pty](https://github.com/microsoft/node-pty) | 伪终端（PTY）进程创建与交互管理 | MIT |
| [cors](https://github.com/expressjs/cors) | Express 跨域请求中间件 | MIT |
| [esbuild](https://github.com/evanw/esbuild) | 网关 TypeScript 快速打包工具 | MIT |
| [TypeScript](https://github.com/microsoft/TypeScript) | 网关与共享协议静态类型检查 | Apache-2.0 |
| [concurrently](https://github.com/open-cli-tools/concurrently) | 开发工作区多进程并行任务管理 | MIT |

---

<div align="center">
  <br />
  <a href="https://github.com/Wholiver/Mochi/releases">下载 Release</a> &nbsp;&middot;&nbsp;
  <a href="https://github.com/Wholiver/Mochi/issues/new/choose">反馈问题</a> &nbsp;&middot;&nbsp;
  <a href="CONTRIBUTING.md">参与贡献</a> &nbsp;&middot;&nbsp;
  <a href="docs/README.md">架构文档</a> &nbsp;&middot;&nbsp;
  <a href="LICENSE">MIT License</a>
</div>
