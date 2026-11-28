<div align="center">

<img src="docs/assets/mochi-icon.svg" width="96" height="96" alt="Mochi Icon" />

# Mochi

**All Your AI Coding Agents &amp; Terminals, Living in Your MacBook Notch**

<p>
  <a href="README.md">简体中文</a> &nbsp;|&nbsp; <strong>English</strong>
</p>

<p>
  <a href="https://github.com/Wholiver/Mochi/releases/tag/v0.0.1"><img src="https://img.shields.io/badge/release-v0.0.1-111318?style=flat-square&logo=github" alt="Release v0.0.1" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-0F172A?style=flat-square&logo=apple" alt="macOS 14.0+" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-10B981?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  <a href="#download--install">Download</a>
  &nbsp;&middot;&nbsp;
  <a href="#why-mochi">Highlights</a>
  &nbsp;&middot;&nbsp;
  <a href="#supported-agents">Supported Agents</a>
  &nbsp;&middot;&nbsp;
  <a href="#faq">FAQ</a>
</p>

</div>

<br />

## Why Mochi

If you use Claude Code, Codex, OpenCode, or Cursor side by side, your desktop quickly fills up with scattered terminal windows, fragmented chat histories, and different config files just to install one MCP server or Skill.

**Mochi brings everything together inside your MacBook's top notch so your workspace stays clean:**

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>1. Lives in the Notch, Zero Wasted Space</h4>
      <p>
        Mochi sits flush in your MacBook notch (or as a sleek top pill on non-notch displays). It stays tucked away while you work, expands instantly on <code>⌥ + Space</code> or hover, and auto-hides whenever you enter full-screen apps.
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>2. Multiple AI Agents in One Window</h4>
      <p>
        No more juggling five separate terminal tabs for different assistants. Mochi automatically detects your installed and authenticated CLI agents so you can switch agents, models, and reasoning effort in one unified window.
      </p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>3. Built-in Tabbed Terminal, Organized</h4>
      <p>
        A full terminal lives right inside the notch with multi-tab support and category grouping (e.g. frontend dev server, build watcher, test runner). Keep your commands organized without leaving the notch or cluttering your desktop.
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>4. Extension Center for Skills, MCP &amp; Plugins</h4>
      <p>
        Skip hunting through different JSON and TOML config files. Browse, install, and manage <strong>Skills</strong>, <strong>MCP servers</strong>, and <strong>Plugins</strong> from one visual Extension Center and put them to work immediately.
      </p>
    </td>
  </tr>
</table>

### Thoughtful Details

- **Safe & Reversible**: Prompts for confirmation before risky shell commands or file writes; supports Git Worktree isolation and Checkpoints so you can roll back anytime.
- **100% Local**: Reuses the CLI tools already installed and authenticated on your Mac — your keys and code never leave your machine.
- **Crafted for Speed**: Drag and drop files or screenshots directly into the notch, use `/` slash commands, resize the panel height freely, and switch between English and Chinese UI.

---

## Supported Agents

Mochi automatically discovers and connects to any of the following CLI agents already installed and signed in on your Mac:

| Agent | CLI Command | Capabilities |
| :--- | :--- | :--- |
| <img src="Sources/Mochi/Resources/agent-icons/claude-code.png" width="18" height="18" align="absmiddle" /> &nbsp;**Claude Code** | `claude` | Streaming chat, tool traces, permission approvals &amp; MCP |
| <img src="Sources/Mochi/Resources/agent-icons/codex.png" width="18" height="18" align="absmiddle" /> &nbsp;**Codex CLI** | `codex` | Model &amp; reasoning effort switching, edit/command approvals |
| <img src="docs/assets/agent-opencode.svg" width="18" height="18" align="absmiddle" /> &nbsp;**OpenCode** | `opencode` | Native ACP protocol, multi-model switching &amp; tool execution |
| <img src="Sources/Mochi/Resources/agent-icons/gemini-cli.png" width="18" height="18" align="absmiddle" /> &nbsp;**Antigravity** | `agy`, `antigravity` | ACP integration &amp; automatic local auth discovery |
| <img src="docs/assets/agent-cursor.svg" width="18" height="18" align="absmiddle" /> &nbsp;**Cursor Agent** | `cursor-agent`, `agent` | Unified chat orchestration &amp; embedded terminal |
| <img src="Sources/Mochi/Resources/agent-icons/pi.png" width="18" height="18" align="absmiddle" /> &nbsp;**Pi** | `pi` | Streaming output, tool calls &amp; embedded terminal |

---

## Download & Install

1. Download the latest `Mochi-0.0.1-arm64.dmg` (Apple Silicon / macOS 14.0+) from **[GitHub Releases](https://github.com/Wholiver/Mochi/releases/latest)**.
2. Open the DMG and drag `Mochi.app` into **Applications**.
3. Launch Mochi from Applications and press `⌥ + Space` to open the notch cockpit.

> [!TIP]
> **First-Launch Gatekeeper Notice**: Because early releases use local ad-hoc signing (not notarized by Apple), if macOS warns that `"Mochi.app is damaged"` or `"developer cannot be verified"`, drag it to `/Applications` and run this single command in Terminal (a full bilingual guide is also included inside the DMG):
> ```bash
> xattr -cr /Applications/Mochi.app
> ```

---

## FAQ

<details>
<summary><strong>1. Does Mochi upload my API keys or code to any server?</strong></summary>

No. Mochi runs entirely locally on your Mac and communicates with your installed CLI agents over loopback (`127.0.0.1:4096`). Your credentials, chats, and files stay on your machine.

</details>

<details>
<summary><strong>2. Does it work on Macs without a physical notch or on external monitors?</strong></summary>

Yes. On non-notch screens or external displays, Mochi adapts into a compact top pill bar with the same hotkey, hover-to-expand, and full-screen auto-hide behavior.

</details>

<details>
<summary><strong>3. Why isn't my CLI agent showing up?</strong></summary>

Make sure the CLI binary is available in your system `PATH` and already authenticated in Terminal (for example, run `claude`, `codex`, or `opencode` once in Terminal), then restart Mochi or refresh detection in Settings.

</details>

---

## For Developers

<details>
<summary><strong>Local architecture, prerequisites &amp; build commands</strong></summary>

### 1. Local Dual-Process Architecture

<div align="center">
  <img src="docs/assets/mochi-architecture.svg" width="800" alt="Mochi Local Architecture" />
</div>

| Path | Stack | Role |
| :--- | :--- | :--- |
| [`Sources/Mochi/`](Sources/Mochi) | Swift / AppKit / SwiftUI | Native macOS client (notch window, global hotkey, Markdown/Diff UI, embedded terminal) |
| [`gateway/`](gateway) | TypeScript / Node.js | Local daemon gateway (`127.0.0.1:4096`, CLI discovery, ACP/Stream JSON/PTY adapters, state store) |
| [`shared/protocol.ts`](shared/protocol.ts) | TypeScript | Shared client–gateway communication protocol |
| [`Tests/MochiTests/`](Tests/MochiTests) · [`gateway/tests/`](gateway/tests) | Swift / Node.js | Client and gateway unit tests |

### 2. Prerequisites

- **OS**: macOS 14.0+
- **Swift**: Swift 5.9+ (Xcode 15+ or Command Line Tools)
- **Node.js**: Node.js 20+

### 3. Common Commands

**Install gateway dependencies**

```bash
npm install --prefix gateway
```

**Package standalone `.app` and launch**

```bash
npm run package
open ./build/Mochi.app
```

**Run in development mode**

```bash
npm run build:all
swift run Mochi
```

**Run tests and typecheck**

```bash
npm test                           # Run all unit tests (Gateway + Swift)
npm run typecheck --prefix gateway # Run Gateway TypeScript typecheck only
```

</details>

---

## Acknowledgments

Mochi is built with the help of these open-source projects:

| Project | Purpose | License |
| :--- | :--- | :--- |
| [xterm.js](https://github.com/xtermjs/xterm.js) &amp; [@xterm/addon-fit](https://github.com/xtermjs/xterm.js) | Embedded terminal emulator and auto-fit addon | MIT |
| [autosize](https://github.com/jackmoore/autosize) | Auto-resizing multiline textarea in the notch prompt composer | MIT |
| [Beautiful UI / BoringUI](https://www.beautifului.dev/) | PromptBar width-measurement and adaptive layout algorithm | MIT |
| [OpenCode (`oc-2`)](https://github.com/sst/opencode) | Dark theme color tokens (`oc-2.json`) and agent ecosystem | MIT |
| [Express](https://github.com/expressjs/express) | HTTP / SSE server framework for the local gateway | MIT |
| [ws](https://github.com/websockets/ws) | WebSocket server for PTY streams and live events | MIT |
| [node-pty](https://github.com/microsoft/node-pty) | Pseudo-terminal (PTY) spawning and management | MIT |
| [cors](https://github.com/expressjs/cors) | Express CORS middleware | MIT |
| [esbuild](https://github.com/evanw/esbuild) | Fast TypeScript bundler for the gateway | MIT |
| [TypeScript](https://github.com/microsoft/TypeScript) | Static type checking for gateway and shared protocol | Apache-2.0 |
| [concurrently](https://github.com/open-cli-tools/concurrently) | Workspace concurrent dev process runner | MIT |

---

## Community

This project recognizes and appreciates the [LINUX DO](https://linux.do/) community.

---

<div align="center">
  <br />
  <a href="https://github.com/Wholiver/Mochi/releases">Releases</a> &nbsp;&middot;&nbsp;
  <a href="https://github.com/Wholiver/Mochi/issues/new/choose">Report Issue</a> &nbsp;&middot;&nbsp;
  <a href="CONTRIBUTING.en.md">Contributing</a> &nbsp;&middot;&nbsp;
  <a href="LICENSE">MIT License</a>
</div>
