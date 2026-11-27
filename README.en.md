<div align="center">

<img src="docs/assets/icon.png" width="88" height="88" alt="Mochi Icon" />

# Mochi

<h3>A Multi-Agent Cockpit Living in Your macOS Notch</h3>

<p>
  <a href="README.md">简体中文</a> &nbsp;|&nbsp; <strong>English</strong>
</p>

<p>
  Press <code>⌥ + Space</code> to summon a unified control plane from your MacBook's top notch and orchestrate locally installed CLI coding agents in one native window.<br />
  No reinvented inference loops, no cloud credential proxying — everything runs locally on your machine.
</p>

<p>
  <a href="#quick-start">Quick Start</a>
  &nbsp;&middot;&nbsp;
  <a href="#why-mochi">Why Mochi</a>
  &nbsp;&middot;&nbsp;
  <a href="#core-experience">Core Experience</a>
  &nbsp;&middot;&nbsp;
  <a href="#supported-agents">Supported Agents</a>
  &nbsp;&middot;&nbsp;
  <a href="#developer-reference">Developer Reference</a>
</p>

<p>
  <sub>macOS 14.0+ &nbsp;|&nbsp; Version 0.0.1 &nbsp;|&nbsp; MIT License</sub>
</p>

<br />

<img src="docs/assets/mochi-preview.png" width="760" alt="Mochi macOS Notch Cockpit Preview" />

</div>

<br />

## Why Mochi

If your daily workflow spans Claude Code, Codex, OpenCode, or Cursor, you probably juggle multiple terminal tabs, scattered session directories, different config formats for models or MCPs, and manual `git checkout` rollbacks when an agent breaks a file.

**Mochi is designed as a restrained native desktop entry point:**

- **Not another cloud wrapper** — Reuses the CLI agents already installed and authenticated on your Mac; all inference and file operations happen directly on your machine.
- **Zero wasted screen space** — Tucks quietly into your MacBook's top notch when idle, slides out on hotkey or hover, and auto-hides when using full-screen apps.
- **Full control in one place** — Model switching, reasoning effort, approval policies for risky commands, Git Worktree isolation, and Checkpoint rollbacks all live in one unified UI.

---

## Core Experience

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>Native Notch Cockpit</h4>
      <p>
        Built with Swift and AppKit as a floating notch panel supporting <code>⌥ + Space</code> global hotkey, hover-to-expand, full-screen auto-collapse, bilingual (EN/ZH) UI, and appearance customization.
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>Seamless Multi-Agent Switching</h4>
      <p>
        Automatically discovers installed CLIs and auth states. Switch engines, models, reasoning effort, run modes, and approval policies right from the composer, with <code>/</code> slash command completion and custom Agent Profiles.
      </p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>Auditable &amp; Reversible Execution</h4>
      <p>
        Supports collapsible reasoning traces, Markdown syntax highlighting, and tool call tracking. Prompts for interactive confirmation on file writes or shell commands, backed by Git Worktree isolation and Checkpoints.
      </p>
    </td>
    <td width="50%" valign="top">
      <h4>Embedded Terminal &amp; Extensions</h4>
      <p>
        Includes a bidirectional terminal powered by <code>xterm.js</code> and <code>node-pty</code> whenever you want direct CLI control, plus a unified manager for Skills, Plugins, MCP servers, and a local activity heatmap.
      </p>
    </td>
  </tr>
</table>

---

## Supported Agents

Mochi's local Gateway automatically probes your local CLI environment and auth status on startup (defined in [`gateway/src/discovery/agents.ts`](gateway/src/discovery/agents.ts)):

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

## Quick Start

### Requirements

- **OS**: macOS 14.0 (Sonoma) or later
- **Build Tools**: Swift 5.9+ (Xcode 15+ or Command Line Tools), Node.js 20+ & npm
- **Prerequisite**: At least one supported CLI Agent installed and authenticated locally (e.g. `claude`, `codex`, `opencode`, etc.)

### Build & Run Standalone App

The packaging script [`scripts/package-app.sh`](scripts/package-app.sh) builds both the local Gateway and the Swift Release binary, bundling a slim Node.js runtime into `Mochi.app`:

```bash
npm install --prefix gateway
npm run package
open ./build/Mochi.app
```

### Build & Run from Source

```bash
# Install Gateway dependencies and build all targets
npm install --prefix gateway
npm run build:all

# Launch the macOS client (automatically starts the local Gateway)
swift run Mochi
```

---

## Developer Reference

<details>
<summary><strong>Directory Structure &amp; Local Architecture</strong></summary>

Mochi uses a **native client + local daemon gateway** dual-process architecture communicating over loopback `127.0.0.1:4096` (HTTP / SSE / WebSocket):

- [`Sources/Mochi/`](Sources/Mochi) — Swift / AppKit / SwiftUI native client handling notch interactions, global hotkeys, Markdown & Diff rendering, embedded terminal, settings, and update checks ([`version.json`](version.json)).
- [`gateway/`](gateway) — TypeScript / Node.js local daemon gateway handling CLI discovery, ACP & stream adapters, `node-pty` multiplexing, Git Worktree isolation, Checkpoint rollbacks, extension installation, and local telemetry.
- [`shared/protocol.ts`](shared/protocol.ts) — Shared data models and event protocol definitions.
- [`Tests/MochiTests/`](Tests/MochiTests) & [`gateway/tests/`](gateway/tests) — Swift and Gateway test suites.

</details>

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

## Contributing & Feedback

Mochi welcomes contributions of all kinds! Whether you found a bug, want support for a new CLI Agent, or want to polish the notch UI:

- **Found an issue or have an idea?** Please [open an Issue](https://github.com/Wholiver/Mochi/issues/new/choose) using our structured forms (Bug Report, Feature Request, or Agent Adapter).
- **Want to contribute code or docs?** We warmly encourage you to submit a [Pull Request](https://github.com/Wholiver/Mochi/pulls)! Please read our [Contributing Guide](CONTRIBUTING.en.md) and follow the PR template.

---

<div align="center">

[Open Issue](https://github.com/Wholiver/Mochi/issues/new/choose) &nbsp;&middot;&nbsp;
[Submit PR](https://github.com/Wholiver/Mochi/pulls) &nbsp;&middot;&nbsp;
[Architecture Docs](docs/README.md) &nbsp;&middot;&nbsp;
[Contributing](CONTRIBUTING.en.md) &nbsp;&middot;&nbsp;
[Security Policy](SECURITY.md) &nbsp;&middot;&nbsp;
[Code of Conduct](CODE_OF_CONDUCT.md) &nbsp;&middot;&nbsp;
[MIT License](LICENSE)

</div>
