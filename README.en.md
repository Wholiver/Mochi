<div align="center">

<img src="docs/assets/mochi-icon.svg" width="96" height="96" alt="Mochi Icon" />

# Mochi

**A Local Multi-Agent Cockpit Living in Your macOS Notch**

<p>
  <a href="README.md">简体中文</a> &nbsp;|&nbsp; <strong>English</strong>
</p>

<p>
  <a href="https://github.com/Wholiver/Mochi/releases/tag/v0.0.1"><img src="https://img.shields.io/badge/release-v0.0.1-111318?style=flat-square&logo=github" alt="Release v0.0.1" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-0F172A?style=flat-square&logo=apple" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift%205.9%20%2B%20TypeScript-1E293B?style=flat-square&logo=swift" alt="Swift + TypeScript" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-10B981?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  Press <code>⌥ + Space</code> to summon a unified control plane from your MacBook's top notch and orchestrate locally installed CLI coding agents in one native window.<br />
  No reinvented inference loops, no cloud credential proxying — everything runs locally on your machine.
</p>

<p>
  <a href="#installation--quick-start">Installation</a>
  &nbsp;&middot;&nbsp;
  <a href="#why-mochi">Why Mochi</a>
  &nbsp;&middot;&nbsp;
  <a href="#core-capabilities">Capabilities</a>
  &nbsp;&middot;&nbsp;
  <a href="#supported-agents">Supported Agents</a>
  &nbsp;&middot;&nbsp;
  <a href="#local-architecture">Architecture</a>
</p>

<br />

<img src="docs/assets/mochi-cockpit-showcase.svg" width="840" alt="Mochi macOS Notch Cockpit Showcase" />

</div>

<br />

## Why Mochi

If your daily workflow spans Claude Code, Codex, OpenCode, or Cursor, your work is often fragmented across terminal tabs, scattered session directories, and incompatible config files.

**Mochi is a restrained, native, zero-cloud desktop entry point:**

- **100% Local Execution** — Reuses the CLI agents already installed and authenticated on your Mac. Inference, credentials, and file edits stay on your machine.
- **Zero Wasted Screen Space** — Rests quietly in your MacBook's top notch (or pill cutout), expands on `⌥ + Space` or hover, and auto-hides during full-screen apps.
- **Unified Control Plane** — Model & reasoning effort switching, interactive confirmations for risky commands, Git Worktree isolation, Checkpoint rollbacks, and an embedded terminal all live in one place.

---

## Core Capabilities

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>Native Notch Cockpit</h4>
      <p>
        Built with Swift and AppKit, adapting to both physical notches and pill cutouts. Supports <code>⌥ + Space</code> global hotkey, hover-to-expand, resizable height, full-screen auto-collapse, and EN/ZH localization.
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>Multi-Agent Orchestration</h4>
      <p>
        Automatically discovers installed CLIs and auth status. Switch engines, models, reasoning effort, and approval policies from one composer, with <code>/</code> slash commands and custom Agent Profiles.
      </p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>Auditable &amp; Reversible Runs</h4>
      <p>
        Collapsible reasoning traces, Markdown syntax highlighting, tool call tracking, and Diff previews. Prompts for confirmation before file writes or shell execution, backed by Git Worktree isolation and Checkpoints.
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>Embedded Terminal &amp; Extensions</h4>
      <p>
        Includes a bidirectional terminal powered by <code>xterm.js</code> and <code>node-pty</code> whenever you need direct CLI control, plus unified management for Skills, Plugins, MCP servers, and a local activity heatmap.
      </p>
    </td>
  </tr>
</table>

---

## Supported Agents

Mochi's local Gateway automatically probes your CLI environment and auth status on startup (defined in [`gateway/src/discovery/agents.ts`](gateway/src/discovery/agents.ts)):

| Agent | Provider ID | CLI Command | Protocols |
| :--- | :--- | :--- | :--- |
| <img src="Sources/Mochi/Resources/agent-icons/claude-code.png" width="18" height="18" align="absmiddle" /> &nbsp;**Claude Code** | `claude-code` | `claude` | Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/codex.png" width="18" height="18" align="absmiddle" /> &nbsp;**Codex CLI** | `codex` | `codex` | ACP · Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/opencode.png" width="18" height="18" align="absmiddle" /> &nbsp;**OpenCode** | `opencode` | `opencode` | ACP · Stream JSON · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/gemini-cli.png" width="18" height="18" align="absmiddle" /> &nbsp;**Antigravity** | `antigravity` | `agy`, `antigravity` | ACP · PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/cursor.png" width="18" height="18" align="absmiddle" /> &nbsp;**Cursor Agent** | `cursor` | `cursor-agent`, `agent` | PTY · MCP |
| <img src="Sources/Mochi/Resources/agent-icons/pi.png" width="18" height="18" align="absmiddle" /> &nbsp;**Pi** | `pi` | `pi` | ACP · Stream JSON · PTY · MCP |

> You can also add custom **Agent Profiles** in Settings to mount custom launch commands and environment variables on top of any supported engine.

---

## Local Architecture

Mochi uses a **Native Swift Client + Local TypeScript Daemon Gateway** dual-process architecture communicating over loopback `127.0.0.1:4096` (HTTP / SSE / WebSocket):

<div align="center">
  <img src="docs/assets/mochi-architecture.svg" width="840" alt="Mochi Dual-Process Local Architecture" />
</div>

<details>
<summary><strong>Directory Structure</strong></summary>

- [`Sources/Mochi/`](Sources/Mochi) — Swift / AppKit / SwiftUI native client handling notch interactions, global hotkeys, Markdown & Diff rendering, embedded terminal, settings, and update checks ([`version.json`](version.json)).
- [`gateway/`](gateway) — TypeScript / Node.js local daemon gateway handling CLI discovery, ACP & stream adapters, `node-pty` multiplexing, Git Worktree isolation, Checkpoint rollbacks, extension installation, and local telemetry.
- [`shared/protocol.ts`](shared/protocol.ts) — Shared data models and event protocol definitions.
- [`Tests/MochiTests/`](Tests/MochiTests) & [`gateway/tests/`](gateway/tests) — Swift and Gateway test suites.

</details>

---

## Installation & Quick Start

### Option 1: Download Prebuilt DMG (Recommended)

Download `Mochi-0.0.1-arm64.dmg` (Apple Silicon / macOS 14.0+) from [GitHub Releases](https://github.com/Wholiver/Mochi/releases/latest), open it, and drag `Mochi.app` into `Applications`.

> [!NOTE]
> **First-Launch Gatekeeper Notice**: This release uses ad-hoc signing (not notarized by Apple). If macOS reports `"Mochi.app is damaged"` or `"developer cannot be verified"`, drag `Mochi.app` to `/Applications` and run the command below in Terminal (a full bilingual troubleshooting guide is also included inside the DMG):
> ```bash
> xattr -cr /Applications/Mochi.app
> ```

### Option 2: Build & Run from Source

**Requirements**: macOS 14.0+, Swift 5.9+ (Xcode 15+ or Command Line Tools), Node.js 20+, and at least one supported CLI Agent installed locally.

```bash
# 1. Install Gateway dependencies
npm install --prefix gateway

# 2a. Package standalone macOS app (bundles slim Node.js + Gateway)
npm run package
open ./build/Mochi.app

# 2b. Or build & run in dev mode
npm run build:all
swift run Mochi
```

---

## Developer Reference

<details>
<summary><strong>Configuration Paths</strong></summary>

- `~/.config/mochi/config.json`: Client settings (`activeProviderId`, `workspacePath`, `globalHotkey`, `appLanguage`, `autoExpandOnHover`, `autoCollapseOnFullScreen`, `autoCheckForUpdates`, etc.).
- `~/.cache/mochi/settings.json`: Gateway runtime settings (e.g. custom `agentProfiles`).
- `~/.config/mochi/sessions.json`: Local session history.

</details>

<details>
<summary><strong>Test &amp; Verification Commands</strong></summary>

```bash
# Run all tests (Gateway typecheck/unit tests + Swift unit tests)
npm test

# Verify Gateway only
npm run typecheck --prefix gateway && npm test --prefix gateway

# Verify Swift client only
swift test
```

</details>

---

## Contributing

Contributions are welcome! [Open an Issue](https://github.com/Wholiver/Mochi/issues/new/choose) for bug reports, feature requests, or new Agent adapters, or read our [Contributing Guide](CONTRIBUTING.en.md) and submit a [Pull Request](https://github.com/Wholiver/Mochi/pulls).

<div align="center">
  <br />
  <a href="https://github.com/Wholiver/Mochi/releases">Releases</a> &nbsp;&middot;&nbsp;
  <a href="docs/README.md">Architecture Docs</a> &nbsp;&middot;&nbsp;
  <a href="CONTRIBUTING.en.md">Contributing</a> &nbsp;&middot;&nbsp;
  <a href="SECURITY.md">Security Policy</a> &nbsp;&middot;&nbsp;
  <a href="CODE_OF_CONDUCT.md">Code of Conduct</a> &nbsp;&middot;&nbsp;
  <a href="LICENSE">MIT License</a>
</div>
