# Multi-Agent Harness Architecture & Communication Mechanisms for macOS Notch AI Cockpit
## Deep Architectural Analysis, Benchmark Reverse-Engineering, Protocol Specification, and Implementation Blueprint (Perspective 1)

- **Author**: `@arch-worker` [Multi-Agent Harness & Systems Architecture Specialist]
- **Target Audience**: `@coordinator`, `@daemon_engineer`, `@frontend_engineer`, `@verifier`, `@auditor`
- **Scope**: Multi-agent CLI orchestration, protocol triad (ACP vs. Stream-JSON vs. PTY), dual-mode switching (Visual Chat ⇄ Native Terminal), background daemon lifecycle, local telemetry aggregation (7x19 Activity Heatmap), and reference implementation blueprint for the macOS Notch AI Cockpit (`NotchAgent`).
- **Date**: November 2026
- **Status**: Production Blueprint & Architectural Specification

---

## 1. Executive Summary & Architectural Mission

### 1.1 The Paradigm Shift: From Monolithic Sidecars to Ambient Control Planes
The first wave of AI engineering tools embedded proprietary, monolithic Large Language Model (LLM) reasoning loops directly into IDE sidecars (e.g., Cursor Composer, GitHub Copilot Chat, Windsurf Cascade). While responsive, these in-process architectures suffer from fundamental limitations:
1. **Vendor Lock-in & Model Rigidity**: Users cannot easily swap between specialized coding models (Anthropic Claude 3.7 Sonnet, OpenAI o1/o3-mini, Google Gemini 2.0 Flash/Pro) without waiting for the vendor to update their API client or system prompt.
2. **Reinventing the Agentic Wheel**: Local CLI agents—such as **Claude Code** (`claude`), **OpenAI Codex CLI** (`codex`), **Google Gemini CLI** (`gemini` / `agy`), and **OpenCode** (`opencode`)—already bundle sophisticated multi-turn reasoning loops, bash sandboxes, AST code analysis, intelligent prompt caching, subagent dispatch, and local authentication contexts (OAuth tokens, API keys, Max/Pro subscriptions). Rebuilding these loops inside a desktop app produces higher maintenance overhead, lags upstream CLI feature releases, and frequently breaks prompt cache optimization.
3. **Workspace Contention**: Running multiple concurrent agents within a single working directory causes file overwrites, git index locks, and build artifact race conditions.

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                        LEGACY IN-PROCESS CHAT SIDECAR (Fragile)                        │
│                                                                                        │
│  [ Electron / IDE UI ] ──▶ [ Custom ReAct Loop in Node.js ] ──▶ [ Raw LLM API Call ]  │
│                                   │                                                    │
│                                   ▼                                                    │
│                        (Reinvents file tools, bash execution, context pruning,        │
│                         breaks local subscription BYOK, fails multi-agent isolation)   │
└────────────────────────────────────────────────────────────────────────────────────────┘

                                          VS.

┌────────────────────────────────────────────────────────────────────────────────────────┐
│                     MODERN AMBIENT CONTROL PLANE (NotchAgent 2.0)                      │
│                                                                                        │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │                    macOS Hardware Anchor (Notch Top-Bar HUD)                     │  │
│  │     [Bloub Mascot] ── [7x19 Activity Heatmap] ── [Dual-Mode: Chat ⇄ xterm.js]    │  │
│  └──────────────────────────────────────────┬───────────────────────────────────────┘  │
│                                             │ HTTP SSE (:4096) & Duplex WebSocket (/ws)│
│                                             ▼                                          │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │                       Local Bridge Gateway Daemon (gateway/)                     │  │
│  │  - CLI Auto-Discovery (PATH / nvm / bun / cargo / Homebrew)                      │  │
│  │  - Git Worktree Manager (ephemeral branch isolation per task)                     │  │
│  │  - Protocol Triad Multiplexer: ACP (JSON-RPC) ⇄ Stream-JSON ⇄ node-pty           │  │
│  │  - Background Queue & Approval Interception (Actionable Security Cards)          │  │
│  │  - Local Telemetry Harvester (~/.claude, ~/.codex, ~/.gemini, opencode.db)       │  │
│  └───────────────────┬──────────────────────┬───────────────────────┬───────────────┘  │
│                      │                      │                       │                  │
│                      ▼                      ▼                       ▼                  │
│             [ Claude Code CLI ]     [ Codex CLI ]          [ OpenCode / ACP ]          │
│             (Local node process)    (Local binary)         (JSON-RPC 2.0 stdio)        │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

The mission of `NotchAgent` is to serve as an **ambient, hardware-anchored control plane** resting naturally inside the MacBook camera notch. Rather than executing custom LLM calls, `NotchAgent` operates as a **Universal Agent Harness**: discovering installed CLI tools, provisioning isolated Git worktrees, intercepting risky terminal commands, multiplexing between high-fidelity chat bubbles and raw `xterm.js` terminals, and harvesting on-disk logs into a persistent activity heatmap.

---

## 2. Benchmark Reverse-Engineering & Comparative Analysis

To formulate the architecture of `NotchAgent`, we systematically audited 10 pioneering open-source projects and developer frameworks that tackle multi-agent orchestration, PTY multiplexing, and protocol abstraction.

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                  BENCHMARK TAXONOMY & CLUSTERS                                    │
│                                                                                                   │
│  [ ADE & Fleet Orchestrators ]      [ TUI & Protocol Pioneers ]      [ Bridges & Hybrid Wrappers ]│
│  • stablyai/orca                   • batrachianai/toad              • AIGeniusInstitute/claude-ui │
│  • ParadevAI/Paradev (Superset)    • Zed (ACP Protocol Standard)    • SeemSeam/claude_codex_bridge│
│  • getpaseo/paseo                  • Volt (VoltAgent/VoltCode)                                    │
│  • generalaction/emdash                                                                           │
│  • BloopAI/vibe-kanban (Nimbalyst)                                                                │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### 2.1 Deep Analysis of the 10 Benchmark Projects

#### 1. `stablyai/orca` (Agent Development Environment - ADE)
- **Architecture**: Electron + TypeScript + WebGL-accelerated terminal canvas.
- **Agent Orchestration**: Orca manages fleets of local agents running in parallel. Instead of launching processes in the user's primary project directory, Orca uses automated **Git Worktrees** (`.orca/worktrees/<session-id>`). Each worker process runs in an isolated git branch, preventing conflicts while editing code.
- **Process Management**: Implements a worker process pool that executes agent CLIs with custom environment variables and tracks CPU/memory consumption.
- **Notable Innovation**: Introduces a **"Design Mode"** allowing developers to inspect live DOM/UI elements and pipe their selectors, styles, and screenshot buffers directly into the agent's prompt context.

#### 2. `ParadevAI/Paradev` (formerly `superset-sh/superset`)
- **Architecture**: React + Node.js background conductor + embedded browser / simulator.
- **Agent Orchestration**: Designed as an open-source conductor capable of launching 100+ agents simultaneously. Leverages user-provided subscriptions and API keys (BYOK) through local CLI credentials.
- **Workspace Isolation**: Strict Git worktree virtualization. Each agent gets an ephemeral worktree, runs linting/typechecking in isolation, and presents diffs back to the conductor as unified pull-request cards.
- **Notable Innovation**: Integrated **MCP Server for Agent Self-Management**. Agents can issue MCP calls to Paradev's daemon to spin up auxiliary mobile simulators, trigger test suites, or request cross-agent peer reviews.

#### 3. `getpaseo/paseo`
- **Architecture**: Go backend daemon + TypeScript cross-platform frontend (desktop, mobile, CLI).
- **Agent Orchestration**: Treats local and remote agents symmetrically. A lightweight daemon running on the host machine exposes a secure gRPC / WebSocket control plane. A mobile app or web HUD can attach to running agents, inspect terminal stdout in real time, and approve pending permissions.
- **Workspace Isolation**: Hybrid mode: supports both local Git worktrees and containerized Docker execution for untrusted tasks.
- **Notable Innovation**: **Remote Human-in-the-Loop Supervision**. If an agent running on a workstation triggers a bash confirmation prompt, a push notification is dispatched to the user's mobile device with an interactive approval card.

#### 4. `generalaction/emdash`
- **Architecture**: Electron desktop app written in TypeScript.
- **Agent Orchestration**: Specializes in **Zero-Configuration Discovery**. On launch, `emdash` scans the user's `$PATH`, shell startup files (`.zshrc`, `.bashrc`), and version managers (`nvm`, `asdf`, `pyenv`, `cargo`) to discover over 25+ installed coding agents (Claude Code, Aider, OpenCode, Codex, Mentat, etc.).
- **Workspace Isolation**: Spawns tasks in Git worktrees and monitors git status using `chokidar` file watchers to render instant side-by-side split diffs.
- **Notable Innovation**: Unified agent configuration mapper: normalizes agent capabilities and translates generic user prompts into tool-specific invocation flags.

#### 5. `BloopAI/vibe-kanban` (and `Nimbalyst`)
- **Architecture**: Rust backend (Tokio async daemon) + React / Tailwind UI.
- **Agent Orchestration**: Replaces chat windows with an **Asynchronous Kanban Board**. Tasks are modeled as cards (`Backlog`, `In Progress`, `Review`, `Done`). Dragging a card to `In Progress` spawns a background agent subprocess in a dedicated Git worktree.
- **Process Management**: The Rust daemon handles process lifecycle, stdio buffering, and timeout termination. Diffs are calculated using native `libgit2` bindings for maximum speed.
- **Notable Innovation**: Decouples the user from real-time agent output. The developer assigns tasks to agents asynchronously, reviews generated diffs on a kanban card when ready, and merges branches with a single click.

#### 6. `batrachianai/toad`
- **Architecture**: Python Terminal User Interface (TUI) powered by Will McGugan's `Textual` and `Rich` libraries.
- **Agent Orchestration**: Rather than using a heavy Web/Electron stack, Toad is a lightweight terminal frontend that connects to coding agents via the **Agent Client Protocol (ACP)**.
- **Protocol Fidelity**: Implements ACP over standard I/O (`stdio`). Toad negotiates capabilities, handles streamed Markdown token rendering in terminal cells, and provides keyboard-driven modal dialogs for permission prompts.
- **Notable Innovation**: Demonstrates that high-end AI cockpit ergonomics (collapsible thought blocks, syntax-highlighted code diffs, permission gates) can be delivered purely inside a terminal interface using ACP JSON-RPC streams.

#### 7. `Zed (ACP Protocol Standard)`
- **Architecture**: Rust-native editor (Zed Industries) in collaboration with JetBrains (`agentclientprotocol/agent-client-protocol`).
- **Protocol Design**: Created the **Agent Client Protocol (ACP)** as an open standard (JSON-RPC 2.0 over `stdio`) to decouple IDEs from external coding agents, mirroring how Language Server Protocol (LSP) decoupled language compilers from editors.
- **Lifecycle Flow**: `initialize` $\to$ `session/new` $\to$ `session/prompt` $\to$ bidirectional streaming (`session/update`) $\to$ permission interception (`session/request_permission`).
- **Notable Innovation**: Formalizes permission scoping (`once`, `session`, `forever`) and delegates filesystem and terminal capabilities back to the editor host.

#### 8. `Volt` (`VoltAgent` / `VoltCode`)
- **Architecture**: TypeScript AI agent engineering framework + Claude Code subagent extensions.
- **Agent Orchestration**: Extends Claude Code using its native subagent hooks and persistent memory architectures. Volt wraps the CLI agent, injecting cross-session knowledge bases and supervisor workflows.
- **Notable Innovation**: Multi-agent review supervisor: when Claude Code completes a coding pass, Volt automatically spins up a secondary verification agent to inspect the git diff and run unit tests before presenting the work to the developer.

#### 9. `AIGeniusInstitute/claude-code-ui`
- **Architecture**: Node.js + Express + WebSocket + `xterm.js` / Web UI.
- **Agent Orchestration**: Acts as a web wrapper around Anthropic's `claude` CLI. Spawns `claude` inside a `node-pty` pseudoterminal instance, pipes ANSI escape sequences across a WebSocket connection, and renders them in the browser via `xterm.js`.
- **Notable Innovation**: Remote mobile access to local Claude Code sessions, complete with virtual keybars (`Esc`, `Ctrl+C`, `Tab`, Arrow keys) optimized for mobile touchscreens.

#### 10. `SeemSeam/claude_codex_bridge` (CCB)
- **Architecture**: Python daemon (`caskd` / `gaskd`) + shell bridges.
- **Agent Orchestration**: Enables **cross-model collaboration** between Claude Code and OpenAI Codex CLI. Provides a message broker where Claude can delegate heavy algorithmic tasks or code reviews to Codex, and Codex can delegate refactoring to Claude.
- **Notable Innovation**: Shared workspace synchronization and translation layer: converts Claude's tool call formats into Codex CLI instructions and aggregates telemetry across both engines.

---

### 2.2 Comprehensive Benchmark Comparison Matrix

| Project / Benchmark | Primary Technology Stack | Primary Transport Protocol | Agent Spawning Method | Git Isolation Strategy | UI Presentation Paradigm | Background Daemon & Queuing | Permission Interception Mechanism |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **stablyai/orca** | Electron + TypeScript | Custom IPC + PTY | Child process pool | Git Worktrees | Dual: Chat + WebGL Terminal | Dedicated Electron background worker | Custom modal in GUI |
| **ParadevAI/Paradev** | React + Node.js | WebSocket + JSON-RPC | Background worker pool | Git Worktrees | Multi-pane IDE + Browser simulator | Node.js Conductor daemon | Diff review cards & approval gates |
| **getpaseo/paseo** | Go + TypeScript | gRPC + WebSocket | Local / Docker daemon | Worktree / Container | Cross-device HUD (Desktop & Mobile) | Distributed Go daemon | Mobile push notification approval |
| **generalaction/emdash**| Electron + TypeScript | ChildProcess stdio + PTY | CLI auto-detected binary | Git Worktrees | ADE split canvas & diff review | Desktop background queue | CLI prompt passthrough |
| **BloopAI/vibe-kanban** | Rust (Tokio) + React | Native stdio / WebSocket | Async Tokio process | Git Worktrees | Asynchronous Kanban Board | Rust background daemon (`vibe-server`) | Kanban card review stage |
| **batrachianai/toad** | Python (Textual/Rich) | **ACP (JSON-RPC 2.0 stdio)** | Subprocess `stdio` | In-place / workdir | Full-screen Rich TUI | In-process asyncio event loop | ACP `session/request_permission` |
| **Zed Editor** | Rust (GPUI) | **ACP (JSON-RPC 2.0 stdio)** | Subprocess `stdio` | Workspace / worktree | Native editor sidebar & buffer diff | Editor thread pool | ACP `session/request_permission` |
| **Volt** | TypeScript | CLI hooks + stdio | Hook-driven subprocess | In-place + Worktree | CLI / TUI / Headless | Node.js supervisor loop | Pre-execution hook guard |
| **claude-code-ui** | Node.js + Express | WebSocket + `node-pty` | `node-pty` master | Shared working directory| Web-based `xterm.js` terminal | Express server session map | PTY interactive keyboard input |
| **claude_codex_bridge**| Python + Shell | Socket / FIFO pipes | Daemon process (`caskd`) | Staged sync folder | Split terminal / tmux panes | Background daemon with file queues | Manual terminal confirmation |
| **NotchAgent (Ours)** | **Swift AppKit + Node.js** | **ACP + Stream-JSON + PTY** | **Discovered CLI binary** | **Git Worktrees (`agent/*`)**| **macOS Notch: Chat ⇄ xterm.js** | **Gateway daemon (:4096) + Tray** | **Visual Approval Cards + ACP RPC** |

---

## 3. Core Investigation 1: Zero-Reinvention CLI Orchestration Mechanics

### 3.1 The "Zero-Reinvention" Philosophy
Building a local AI cockpit must NOT involve implementing an in-process reasoning loop (e.g., repeatedly calling `POST https://api.anthropic.com/v1/messages` with tools). 

```
┌──────────────────────────────────────────────────────────────────────────────────┐
│                   WHY IN-PROCESS REASONING LOOPS ARE HARMFUL                     │
├──────────────────────────────────────────────────────────────────────────────────┤
│ 1. Subscriptions & Billing: Users have Claude Pro ($20/mo), Claude Team, or     │
│    ChatGPT Plus/Team subscriptions. Rebuilding API calls forces API keys,        │
│    costing $5-$50 per complex session instead of using flat-rate memberships.    │
│ 2. Tool & Sandbox Drift: Claude Code ships with custom Ripgrep, FileEdit,        │
│    Bash execution, subagent dispatch, and prompt caching optimizers. Duplicating │
│    this logic creates an immediate maintenance deficit.                          │
│ 3. Shell State & Authentication: Local CLIs store keychain tokens, project       │
│    context, memory files (`CLAUDE.md`), and custom skills. In-process runners    │
│    are completely blind to these local preferences.                              │
└──────────────────────────────────────────────────────────────────────────────────┘
```

Modern harnesses orchestrate **heterogeneous local CLI agents as black-box execution engines**, managing their environment, standard streams, working directories, and lifecycle.

---

### 3.2 Dynamic CLI Auto-Discovery Architecture

A developer machine may have agents installed via Homebrew, `npm -g`, `bun add -g`, `cargo install`, pip, or direct macOS `.app` bundles. Furthermore, GUI apps launched from macOS Finder / Dock do not inherit shell startup files (`.zshrc`, `.bashrc`), leading to the infamous "command not found: claude" bug.

`NotchAgent` implements a **Robust Multi-Tier Discovery Engine** (`gateway/src/discovery/agents.ts`):

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                       CLI AUTO-DISCOVERY PIPELINE                           │
└──────────────────────────────────────┬──────────────────────────────────────┘
                                       │
        ┌──────────────────────────────┴──────────────────────────────┐
        ▼                                                             ▼
┌──────────────────────────────┐              ┌──────────────────────────────┐
│  Tier 1: Standard Bin Paths  │              │  Tier 2: Interactive Shell   │
│  - /opt/homebrew/bin         │              │  Executes:                   │
│  - /usr/local/bin, /usr/bin  │              │  $SHELL -l -c                │
│  - ~/.local/bin, ~/.cargo/bin│              │  'echo "___PATH___$PATH"'    │
│  - ~/.bun/bin, ~/.opencode   │              │  Captures: nvm, asdf, direnv │
└──────────────┬───────────────┘              └──────────────┬───────────────┘
               │                                             │
               └───────────────────────┬─────────────────────┘
                                       ▼
                       ┌──────────────────────────────┐
                       │ Deduplicated Search Path Set │
                       └──────────────┬───────────────┘
                                       ▼
                       ┌──────────────────────────────┐
                       │  Binary Candidates Scanning  │
                       │  - claude (Claude Code)      │
                       │  - codex (OpenAI Codex CLI)  │
                       │  - gemini / agy (Google)     │
                       │  - opencode (ACP Native)     │
                       │  - cursor-agent, aider       │
                       └──────────────┬───────────────┘
                                       ▼
                       ┌──────────────────────────────┐
                       │ Version & Auth Probing       │
                       │ - Executes --version (1.5s)  │
                       │ - Probes ~/.claude, ~/.codex │
                       └──────────────────────────────┘
```

#### Discovery Algorithm Implementation Details:
1. **Interactive Shell Environment Extraction**:
   Spawns `$SHELL -l -c 'echo "___PATH___$PATH"'` with a 2,000ms timeout. This sources the user's complete environment, extracting paths added by `nvm`, `asdf`, `pyenv`, `pnpm`, and custom dotfiles.
2. **Binary Verification**:
   For each discovered candidate, inspects file stats (`fs.statSync`) to verify that the target is a regular file with executable bits (`stat.mode & 0o111`).
3. **Non-Blocking Version Probe**:
   Executes `"<binary>" <versionFlag>` with a 1,500ms timeout to verify binary health and record its version string (e.g., `Claude Code v0.2.29`).
4. **Credential & Authentication Probing**:
   Inspects standard credential files (`~/.claude/settings.json`, `~/.codex/auth.json`, `~/.gemini/oauth_creds.json`, `~/.local/share/opencode/auth.json`). If credentials exist, marks the agent status as `authenticated`; if missing, flags it as `unauthenticated` so the UI can prompt the user to run the login wizard in the Terminal tab.

---

### 3.3 Agent CLI Execution Flags & Environment Adaptation Matrix

Different agents require specific flags to operate cleanly under an orchestration harness. The table below outlines how `NotchAgent` launches each agent:

| Agent CLI | Binary Candidates | Headless Stream Command & Flags | Interactive PTY Command | Auth / Config Probe | Native ACP Support |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Claude Code** | `claude` | `claude -p "<prompt>" --output-format stream-json --verbose --include-partial-messages` | `claude` | `~/.claude/settings.json` | No (requires Stream-JSON parser) |
| **OpenAI Codex** | `codex` | `codex exec "<prompt>" --json --stream` | `codex` | `~/.codex/auth.json` | Partial (JSON-RPC bridge) |
| **OpenCode** | `opencode` | `opencode acp` | `opencode` | `~/.local/share/opencode/auth.json` | **Yes (Native JSON-RPC 2.0)** |
| **Gemini CLI** | `gemini`, `agy`| `gemini --prompt "<prompt>" --format json --streaming` | `gemini` | `~/.gemini/oauth_creds.json`| No |
| **Cursor Agent**| `cursor-agent`| N/A | `cursor-agent` | `~/.cursor/` | No |
| **Aider** | `aider` | `aider --message "<prompt>" --no-pretty` | `aider` | `~/.aider.conf.yml` | No |

---

### 3.4 Multi-Agent Workspace Isolation via Git Worktrees

When multiple agents run in parallel (or when an agent runs in the background while the user continues coding in VS Code), running inside a shared working tree leads to catastrophic failures:
- Compilers crash due to partially written source files.
- `.git/index.lock` collisions occur when multiple processes run `git add` or `git status`.
- Merge conflicts arise between independent agent tasks.

`NotchAgent` employs **Git Worktree Isolation** (`gateway/src/session/worktree.ts`):

```
                                    User's Main Working Copy
                                (/Users/user/dev/my-project)
                                              │
                         ┌────────────────────┴────────────────────┐
                         │ .git repository (shared object store)   │
                         └────────────────────┬────────────────────┘
                                              │
                 ┌────────────────────────────┼────────────────────────────┐
                 ▼                            ▼                            ▼
      Ephemeral Worktree 1          Ephemeral Worktree 2          User's Local Editor
   (~/.cache/.../agent-task-1)   (~/.cache/.../agent-task-2)   (/Users/user/dev/my-project)
   Branch: agent/task-1          Branch: agent/task-2          Branch: feature/main
   [ Claude Code working... ]    [ OpenCode refactoring... ]   [ User editing in VS Code ]
```

#### Worktree Lifecycle:
1. **Creation**:
   ```bash
   git worktree add -b "agent/<sessionId>" "$HOME/.cache/notch-agent/worktrees/<sessionId>" HEAD
   ```
   This creates an isolated working directory sharing the same underlying `.git` object store without copying file history. Creation takes $<50\text{ms}$.
2. **Execution**:
   The agent process is spawned with `cwd: "$HOME/.cache/notch-agent/worktrees/<sessionId>"`. All file reads, AST edits, package builds, and git commits occur inside this sandbox.
3. **Diff Synthesis**:
   When the task completes, `NotchAgent` synthesizes a unified diff:
   ```bash
   git diff HEAD
   git status --porcelain
   ```
   The frontend renders an interactive **Micro-Diff Viewer** where the user can inspect changes with green/red syntax highlighting.
4. **Application / Rejection**:
   - **Apply**: The branch `agent/<sessionId>` is squash-merged or rebased onto the user's active branch.
   - **Discard**: The worktree and branch are pruned cleanly:
     ```bash
     git worktree remove --force "$HOME/.cache/notch-agent/worktrees/<sessionId>"
     git branch -D "agent/<sessionId>"
     ```

---

## 4. Core Investigation 2: The Protocol Triad — ACP vs. Stream-JSON vs. PTY

One of the central architectural choices in building an AI cockpit is selecting the communication wire between the desktop UI and the agent process. Modern harnesses utilize three distinct protocols:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                                   THE PROTOCOL TRIAD                                   │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ 1. ACP (Agent Client Protocol):  JSON-RPC 2.0 over bidirectional stdio streams.        │
│ 2. Headless Stream JSON:         Line-delimited JSON (NDJSON) emitted to stdout.       │
│ 3. PTY (Pseudoterminal):         Raw VT100/ANSI character stream over /dev/ttys*.      │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### 4.1 Detailed Protocol Breakdown

```
        ┌───────────────────────────────────────────────────────────────────────┐
        │                        COMMUNICATION LAYERS                           │
        └───────────────────────────────────┬───────────────────────────────────┘
                                            │
         ┌──────────────────────────────────┼──────────────────────────────────┐
         ▼                                  ▼                                  ▼
┌─────────────────────────┐    ┌─────────────────────────┐    ┌─────────────────────────┐
│     PTY (node-pty)      │    │   Headless Stream-JSON  │    │     ACP (JSON-RPC)      │
│  - VT100 / ANSI Stream  │    │  - NDJSON stdout stream │    │  - Bidirectional stdio  │
│  - Master/Slave tty     │    │  - content_block_delta  │    │  - initialize, prompt   │
│  - Raw keystrokes       │    │  - tool_use & result    │    │  - request_permission  │
│  - xterm.js direct pipe │    │  - Visual Chat bubbles  │    │  - Formal capability RPC│
└────────┬────────────────┘    └────────────┬────────────┘    └────────────┬────────────┘
         │                                  │                              │
         ▼                                  ▼                              ▼
┌─────────────────────────┐    ┌─────────────────────────┐    ┌─────────────────────────┐
│   Terminal View (>_)    │    │    Chat View & Cards    │    │   Universal ACP Agent   │
└─────────────────────────┘    └─────────────────────────┘    └─────────────────────────┘
```

#### Protocol Vector A: PTY (`node-pty` / Pseudoterminal)
- **Mechanism**: The harness allocates a master/slave pseudoterminal pair using macOS POSIX `openpty()` / `forkpty()`. The child CLI process runs under the illusion that it is attached to an interactive terminal emulator (`TERM=xterm-256color`, `cols=120`, `rows=30`).
- **Pros**:
  - **100% Behavioral Fidelity**: Inquirer selection menus, ANSI color gradients, progress spinners, cursor movements, and interactive password prompts work out of the box.
  - **Zero CLI Modification**: Works on any existing CLI, even legacy tools that lack programmatic JSON modes.
  - **Native Signal Propagation**: Supports POSIX signals (`SIGINT`, `SIGTERM`, `SIGWINCH`) and raw byte inputs (Ctrl+C, Ctrl+D).
- **Cons**:
  - **Unstructured Data**: The output is an unstructured stream of ANSI escape codes and raw characters.
  - **Brittle Scraping**: Extracting structured metadata (tool names, execution arguments, error statuses, token counts) requires complex regex or ANSI parsers that break when CLI formatting changes.

#### Protocol Vector B: Headless Stream JSON (`claude -p --output-format stream-json --verbose`)
- **Mechanism**: The CLI is spawned with standard piped streams (`stdio: ['pipe', 'pipe', 'pipe']`). The CLI suppresses interactive terminal formatting and emits **Newline-Delimited JSON (NDJSON)** to `stdout`.
- **Event Schema (Anthropic Specification)**:
  - `content_block_start`: Declares a new content block (`text` or `tool_use`).
  - `content_block_delta`: Streams partial text or JSON chunks (`text_delta` or `input_json_delta`).
  - `content_block_stop`: Finalizes the block.
  - `tool_result`: Carries the output of a completed tool.
  - `message_delta` / `message_stop`: Indicates turn completion and stop reasons.
- **Pros**:
  - **Native Structured UI**: Directly maps to collapsible Chat bubbles, syntax-highlighted code diffs, tool execution pills, and token meters.
  - **Lightweight & Fast**: Eliminates the overhead of terminal canvas rendering and escape code parsing.
- **Cons**:
  - **Non-Interactive**: Disables mid-flight user intervention. If an agent hits an unhandled question, it may terminate or wait on a non-responsive `stdin`.
  - **Proprietary**: Anthropic, OpenAI, and Google CLI tools each have divergent, undocumented NDJSON schemas.

#### Protocol Vector C: ACP (Agent Client Protocol - JSON-RPC 2.0 over `stdio`)
- **Mechanism**: Formalized JSON-RPC 2.0 protocol co-authored by Zed Industries and JetBrains. Client and agent communicate over bidirectional `stdio` streams with structured request, response, and notification frames.
- **Key Schemas**:
  1. `initialize`: Client and agent negotiate capabilities (streaming, notifications, filesystem delegation, terminal support).
  2. `session/new`: Instantiates an isolated agent session with designated working directory and MCP server attachments.
  3. `session/prompt`: Submits user instructions with structured attachments.
  4. `session/update`: Agent sends streaming notifications (`agent_message_chunk`, `thought_chunk`, `tool_call`, `tool_result`, `plan_update`, `turn_complete`).
  5. `session/request_permission`: Agent pauses execution and requests client permission before running potentially dangerous operations.
- **Pros**:
  - **Open Standard**: The emerging "LSP for AI Agents". Decouples UI from the agent implementation.
  - **First-Class Security Interception**: Agent tools are gated by structured RPC requests (`session/request_permission`), enabling rich confirmation dialogs in the client.
  - **Capability Delegation**: The agent can ask the client to read files, run terminal commands, or show UI prompts.
- **Cons**:
  - Currently supported natively by newer agents (OpenCode, Toad) or requires an adapter/shim for older CLIs.

---

### 4.2 Comprehensive Protocol Comparison Matrix

| Evaluation Dimension | PTY (`node-pty`) | Headless Stream JSON | ACP (JSON-RPC 2.0) |
| :--- | :--- | :--- | :--- |
| **Transport Medium** | POSIX pseudoterminal (`/dev/ttys*`) | Pipe `stdout` / `stderr` | Bidirectional pipe `stdio` |
| **Framing Format** | Raw byte stream + ANSI escapes | Newline-delimited JSON (NDJSON) | Line-delimited JSON-RPC 2.0 |
| **Interactive CLI Fidelity** | **100% (Native terminal experience)** | 0% (Non-interactive only) | 100% (Structured interactive RPC) |
| **Tool Call Extraction** | Fragile (ANSI strip + regex heuristics) | **High (Direct `tool_use` events)** | **High (Typed `tool_call` updates)** |
| **Thinking / Thought Stream** | Mixed into terminal buffer | Parsed from `thought` objects | Parsed from `thought_chunk` |
| **Permission Interception** | Terminal prompt scraping / raw keys | Pre-execution bash command regex | **Native `session/request_permission`** |
| **Window Resize (`SIGWINCH`)** | Supported (`pty.resize(cols, rows)`) | N/A | N/A (Delegated to embedded terminal) |
| **Multi-Vendor Portability** | Universal (works on any CLI) | Poor (Vendor-specific flags & schema)| **Universal Open Standard** |
| **Implementation Complexity** | Medium (Requires native C++ bindings) | Low (String split + JSON.parse) | Medium (Stateful JSON-RPC engine) |

---

### 4.3 The Tiered Multiplexing Architecture of NotchAgent

Rather than choosing one protocol exclusively, `NotchAgent` implements a **Tiered Multiplexing Architecture** (`gateway/src/session/manager.ts`):

```
                                  Incoming User Prompt
                                            │
                                            ▼
                       ┌──────────────────────────────────────────┐
                       │ Does Agent Support ACP Native Protocol?  │
                       └────────────────────┬─────────────────────┘
                                            │
                      ┌─────────────────────┴─────────────────────┐
                   YES│                                           │NO
                      ▼                                           ▼
          ┌───────────────────────┐                  ┌─────────────────────────┐
          │      AcpAdapter       │                  │ Does Agent Support JSON │
          │  (JSON-RPC 2.0 stdio) │                  │     Stream Output?      │
          └───────────────────────┘                  └────────────┬────────────┘
                                                                  │
                                            ┌─────────────────────┴─────────────────────┐
                                         YES│                                           │NO
                                            ▼                                           ▼
                                ┌───────────────────────┐                  ┌─────────────────────────┐
                                │ Claude / Codex Adapter│                  │     Generic Adapter     │
                                │ (Stream-Json Parser + │                  │ (node-pty Master Spawn) │
                                │  PTY Master Mirror)   │                  │  xterm.js Direct Stream │
                                └───────────────────────┘                  └─────────────────────────┘
```

1. **Tier 1 (ACP Native)**: For agents like `opencode`, the gateway uses `AcpAdapter`, communicating via JSON-RPC 2.0 over `stdio`. This provides typed streaming, thought folding, and native `session/request_permission` gating.
2. **Tier 2 (Stream-JSON + PTY Dual Attachment)**: For `claude-code`, the gateway spawns `claude` inside a `node-pty` master instance using `-p "<prompt>" --output-format stream-json --verbose`. 
   - Output bytes are stripped of ANSI escapes and fed to `StreamJsonTransformer`, converting them into Server-Sent Events (SSE) for the **Visual Chat UI**.
   - Concurrently, the raw output is cached in a 5,000-line circular scrollback buffer. If the user clicks `[>_ 终端]`, the WebSocket immediately replays the buffer and attaches the live PTY to `xterm.js`.
3. **Tier 3 (Pure PTY Fallback)**: For legacy agents (`cursor-agent`, `aider`, or interactive login sessions like `claude login`), the gateway spawns a pure `node-pty` instance and streams raw bytes directly to `xterm.js`.

---

## 5. Core Investigation 3: Dual-Mode Switching & Background Tray Orchestration

### 5.1 Seamless Dual-Mode Switching Architecture: Visual Chat UI ⇄ Native Terminal

A key UX frustration in existing AI tools is the dichotomy between "dumb" terminal windows and "black-box" chat interfaces. In chat mode, you cannot answer interactive CLI prompts; in terminal mode, you lose structured markdown, collapsible diffs, and mascot reactions.

`NotchAgent` solves this via **Synchronized Dual-Mode State Multiplexing**:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                               macOS Notch Shell Window                                 │
│                                                                                        │
│   Top Segmented Control:   [ ⌂ 主页 (Visual Chat) ]      [ >_ 终端 (xterm.js) ]        │
└───────────────────────────────────────┬───────────────────────────────┬────────────────┘
                                        │                               │
                       HTTP SSE (/api/chat)              WebSocket (/ws/pty?sessionId=...)
                                        │                               │
                                        ▼                               ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                        NotchAgent Gateway Session Multiplexer                          │
│                                                                                        │
│   ┌───────────────────────────┐                     ┌───────────────────────────────┐  │
│   │   StreamJsonTransformer   │                     │        PtyMultiplexer         │  │
│   │  - JSON line parsing      │                     │  - 5000-line Scrollback Ring  │  │
│   │  - Generates SSE events   │                     │  - WebSocket client broadcast │  │
│   │  - Emits: text_delta,     │                     │  - Terminal resize (cols/rows)│  │
│   │    tool_start, tool_result│                     │  - Signal routing (SIGINT)    │  │
│   └─────────────┬─────────────┘                     └───────────────┬───────────────┘  │
│                 │                                                   │                  │
│                 └─────────────────────────┬─────────────────────────┘                  │
│                                           │                                            │
│                                           ▼                                            │
│                       ┌───────────────────────────────────────┐                        │
│                       │   Single Underling Agent Subprocess   │                        │
│                       │         (node-pty Master TTY)         │                        │
│                       └───────────────────────────────────────┘                        │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

#### Dual-Mode Switching Protocol:
1. **Single Backend Instance**: The agent process is spawned once inside `node-pty`. Both the Visual Chat SSE pipeline and the Terminal WebSocket stream attach to this identical process instance.
2. **Scrollback Hydration**:
   - When the user is in `Visual Chat` mode, terminal output is parsed into chat bubbles, tool cards, and mascot animations. The PTY stream continues accumulating in an in-memory 5,000-line circular buffer.
   - When the user toggles to `[>_ 终端]`, the web frontend mounts `xterm.js` and opens a WebSocket to `/ws/pty?sessionId=<id>`.
   - The gateway immediately sends a `{ type: 'replay', data: scrollback }` frame, restoring the entire terminal screen instantly without re-executing anything.
3. **Viewport & Cursor Preservation**:
   - The `xterm.js` instance is retained in the DOM (hidden via CSS `display: none` rather than unmounted), preventing terminal reset or scroll position loss.
   - A `ResizeObserver` detects tab activation and immediately transmits `{ type: 'resize', cols, rows }` to align PTY window bounds with the visible Notch dimensions.
4. **Input Disambiguation**:
   - In `Visual Chat` mode, user keystrokes enter the multiline composer bar and submit as structured prompt requests.
   - In `Native Terminal` mode, raw keystrokes (including arrow keys, `Ctrl+C`, `Ctrl+Z`, `Tab` autocomplete) are transmitted as `{ type: 'input', data: key }` frames directly into the master PTY stream.

---

### 5.2 Background Daemon Lifecycle & Tray/Inbox Orchestration

Because `NotchAgent` resides in the macOS menu bar / notch, the user will frequently collapse or hide the window while long-running agent tasks (e.g., refactoring 50 files, running full test suites) execute in the background.

```
┌─────────────────────────────────────────────────────────────────────────────────┐
│                        AGENT PROCESS STATE MACHINE                              │
└────────────────────────────────────────┬────────────────────────────────────────┘
                                         │ User Prompt Submitted
                                         ▼
                                  ┌─────────────┐
                                  │  SPAWNING   │ (Git worktree add, env init)
                                  └──────┬──────┘
                                         │
                                         ▼
                                  ┌─────────────┐
                        ┌─────────│   RUNNING   │◀────────┐
                        │         └──────┬──────┘         │
                        │                │                │
            Tool requires                │ All turns      │ User approves
            confirmation                 │ complete       │ command
                        ▼                │                │
             ┌─────────────────────┐     │     ┌─────────────────────┐
             │   WAITING_CONFIRM   │     │     │   ACTING (Resume)   │
             │   (Inbox / Tray)    │     │     └─────────────────────┘
             └──────────┬──────────┘     │                ▲
                        │                │                │
                        │ User Rejects   ▼                │
                        └─────────▶┌─────────────┐        │
                                   │  COMPLETED  │────────┘
                                   └─────────────┘
```

#### Daemon Decoupling:
- **Autonomous Process Lifecycle**: The gateway daemon runs on port `4096` as an independent daemon managed by macOS launchd or `AgentProcessManager` in Swift. Closing the Notch UI does **not** send `SIGINT` or `SIGTERM` to active agents.
- **Background Execution States**:
  - `RUNNING`: Agent actively thinking or executing tools. Mascot in Notch plays a soft ambient breathing/thinking glow.
  - `WAITING_CONFIRM`: Agent halted on a potentially destructive operation (e.g., `rm -rf`, `git reset --hard`, database migration).
  - `COMPLETED`: Agent completed all tasks; diff ready for review.

#### Tray & Inbox Task Orchestration:
When an agent reaches `WAITING_CONFIRM` while the Notch UI is collapsed:
1. **macOS System Notification**: The gateway dispatches a notification via `NSUserNotificationCenter` / `UNUserNotificationCenter` stating: *"NotchAgent: Claude Code requires approval to run `git push origin main --force`"*.
2. **Notch Ambient Indicator**: The hardware notch LED / mascot pulses amber (`#f59e0b`).
3. **Actionable Inbox Cards**: Upon clicking the notification or opening the Notch `[▤ 托盘]` tab, the user is presented with a structured **Approval Card**:
   - Agent ID & Session Branch (`agent/session-42`)
   - Proposed Shell Command or Tool Name
   - Security Risk Assessment (`High Risk: Force push rewrites remote history`)
   - Three Action Buttons:
     - `[✓ 允许执行]` $\to$ Sends approve frame to gateway; agent resumes.
     - `[✗ 拒绝]` $\to$ Sends reject frame; agent receives permission denied error and alters course.
     - `[✎ 修改并执行]` $\to$ Allows the user to inline-edit the shell command in a mini-editor before approval.

---

## 6. Core Investigation 4: Local Telemetry Aggregation & 7x19 Activity Heatmap

### 6.1 On-Disk Storage Archeology Across Local CLI Agents

Every local CLI agent maintains its own private telemetry, session logs, and conversation histories on macOS. To build `NotchAgent`'s signature **7x19 Activity Heatmap** (7 days of the week $\times$ 19 historical weeks = 133 days of activity), we reverse-engineered the storage directories and JSON schemas of all major local agents:

```
~ (User Home Directory)
├── .claude/
│   ├── settings.json                       <-- Global settings, auth credentials
│   ├── history.jsonl                       <-- Global command history with timestamps
│   ├── projects/
│   │   └── <project-slug>/
│   │       └── sessions/
│   │           └── <uuid>.jsonl            <-- Detailed session logs (tokens, tools)
│   └── telemetry/                          <-- Daily aggregate metrics
│
├── .codex/
│   ├── auth.json / config.toml             <-- Authentication & model preferences
│   ├── history.jsonl                       <-- Timestamped command log
│   ├── session_index.jsonl                 <-- Index of all sessions (created_at, updated_at)
│   └── sessions/
│       └── YYYY/MM/DD/
│           └── rollout-<uuid>.jsonl        <-- Per-session transcript & token usage
│
├── .gemini/
│   ├── settings.json                       <-- Auth & Google OAuth creds
│   ├── history/
│   │   └── history_<timestamp>.json        <-- Historical interaction sessions
│   └── tmp/                                <-- Temporary session logs
│
└── .local/share/opencode/                  <-- (or ~/Library/Application Support/opencode)
    ├── auth.json                           <-- OpenCode credentials
    ├── opencode.db                         <-- SQLite database (sessions, messages, commits)
    └── log/                                <-- Timestamped session debug logs
```

#### Detailed Schema Specifications:

1. **Anthropic Claude Code (`~/.claude/history.jsonl`)**:
   ```json
   {
     "sessionId": "a8f3b4c1-...",
     "timestamp": 1731481234567,
     "project": "roblox-notch-agent",
     "prompt": "Implement ACP protocol adapter in gateway",
     "durationMs": 4521,
     "tokens": {
       "input": 1420,
       "output": 350,
       "cacheRead": 12800,
       "cacheCreation": 2400
     }
   }
   ```

2. **OpenAI Codex CLI (`~/.codex/session_index.jsonl`)**:
   ```json
   {
     "session_id": "codex-9821-...",
     "created_at": "2026-11-12T14:20:00.000Z",
     "updated_at": "2026-11-12T14:28:15.000Z",
     "model": "codex-5.2-instruct",
     "turn_count": 8,
     "status": "success"
   }
   ```

3. **OpenCode Database (`opencode.db`)**:
   Contains tables `sessions (id, created_at, updated_at, title)` and `messages (id, session_id, role, content, timestamp)`. Timestamp is stored in milliseconds epoch.

---

### 6.2 The Mathematical 7x19 Monday-Aligned Heatmap Algorithm

The Activity Heatmap represents a discrete grid of **7 rows** (representing Monday through Sunday) and **$W = 19$ columns** (representing 19 consecutive weeks ending on the current week's Sunday).

```
          W-18   W-17   ...   W-2    W-1    Current Week
Mon (0)  [ 0 ]  [ 1 ]  ...   [ 2 ]  [ 3 ]  [ 2 ]
Tue (1)  [ 0 ]  [ 0 ]  ...   [ 1 ]  [ 2 ]  [ 3 ]
Wed (2)  [ 1 ]  [ 2 ]  ...   [ 3 ]  [ 3 ]  [ 1 ]
Thu (3)  [ 0 ]  [ 1 ]  ...   [ 0 ]  [ 1 ]  [ 2 ]
Fri (4)  [ 2 ]  [ 3 ]  ...   [ 2 ]  [ 2 ]  [ 3 ]
Sat (5)  [ 0 ]  [ 0 ]  ...   [ 1 ]  [ 0 ]  [ 1 ]
Sun (6)  [ 0 ]  [ 0 ]  ...   [ 0 ]  [ 1 ]  [ 0 ]
```

#### Step 1: Calendar Alignment Mathematics
Let $T$ be the midnight timestamp of the current local calendar date (Today):
$$\text{Today} = \text{Date}(\text{year}, \text{month}, \text{date})$$

In JavaScript, `Date.prototype.getDay()` returns `0` for Sunday, `1` for Monday, ..., `6` for Saturday.
We convert this to a **Monday-zero index** $D \in [0, 6]$:
$$D_{\text{mon}} = (\text{today.getDay()} + 6) \pmod 7$$

To ensure that the 19th column ends neatly on Sunday of the current week:
$$\text{EndOfWeek} = \text{Today} + (6 - D_{\text{mon}}) \times 86,400,000\text{ ms}$$

The total span of the grid is $N = W \times 7 = 19 \times 7 = 133\text{ days}$.
The start date of the entire grid is:
$$\text{StartDate} = \text{EndOfWeek} - (N - 1) \times 86,400,000\text{ ms}$$

For any day index $i \in [0, 132]$:
$$\text{Date}(i) = \text{StartDate} + i \times 86,400,000\text{ ms}$$
$$\text{Row}(i) = i \pmod 7 \quad (\text{0 = Monday}, \dots, \text{6 = Sunday})$$
$$\text{Col}(i) = \lfloor i / 7 \rfloor \quad (\text{0 = Oldest Week}, \dots, \text{18 = Current Week})$$

Future dates where $\text{Date}(i) > \text{Today}$ are clamped to activity level `0` and marked inactive.

#### Step 2: Quantization & Activity Level Mapping
Let $C(d)$ be the total aggregated activity score on date $d$ (sum of CLI prompts, tool executions, and sessions across Claude, Codex, Gemini, and OpenCode).
Activity levels $\mathcal{L} \in \{0, 1, 2, 3\}$ are classified as:
$$\mathcal{L}(C) = \begin{cases} 
0 & \text{if } C = 0 \\
1 & \text{if } 1 \le C \le 2 \quad (\text{Low Activity - Subtle Emerald Glow}) \\
2 & \text{if } 3 \le C \le 5 \quad (\text{Medium Activity - Vivid Emerald}) \\
3 & \text{if } C \ge 6 \quad (\text{High Activity - Bright Electric Mint / White Core})
\end{cases}$$

#### Step 3: Streak Analysis & Grace Period Mechanics
- **Active Day Count**: Count of distinct historical dates $d \le \text{Today}$ where $C(d) > 0$.
- **Best Streak**: The maximum length of consecutive days with $C(d) > 0$ across all historical records:
  $$\text{BestStreak} = \max_{\text{runs}} (\text{consecutive active days})$$
- **Current Streak with Morning Grace Period**:
  If the developer opens their laptop at 8:00 AM, today's count $C(\text{Today})$ may be `0`. Simply resetting the streak to `0` would demotivate the user.
  Therefore, we apply a **Morning Grace Period**:
  $$\text{StreakAnchor} = \begin{cases}
  \text{Today} & \text{if } C(\text{Today}) > 0 \\
  \text{Yesterday} & \text{if } C(\text{Today}) = 0 \text{ and } C(\text{Yesterday}) > 0 \\
  \text{Break} & \text{otherwise (Streak = 0)}
  \end{cases}$$
  Starting from $\text{StreakAnchor}$, we walk backwards day-by-day until we encounter the first inactive day, computing the unbroken streak count.

---

### 6.3 High-Performance Aggregator Implementation

Reading hundreds of JSONL files synchronously on every request would block the Node.js event loop. `NotchAgent` implements an **Asynchronous Stream-Harvester with TTL Invalidation** (`gateway/src/telemetry/aggregator.ts`):

```typescript
export class LocalTelemetryAggregator {
  private cache: { response: TelemetryHeatmapResponse; timestamp: number } | null = null;
  private readonly CACHE_TTL_MS = 60_000; // 60-second in-memory cache

  public async getHeatmap(weeks = 19): Promise<TelemetryHeatmapResponse> {
    const now = Date.now();
    if (this.cache && (now - this.cache.timestamp < this.CACHE_TTL_MS)) {
      return this.cache.response;
    }

    const countsByDay = new Map<string, number>();

    // Parallel non-blocking ingestion across all 4 agent ecosystems
    await Promise.allSettled([
      this.scanClaudeLogs(countsByDay),
      this.scanCodexLogs(countsByDay),
      this.scanGeminiLogs(countsByDay),
      this.scanOpenCodeLogs(countsByDay),
    ]);

    const result = this.computeGridAndStats(countsByDay, weeks);
    this.cache = { response: result, timestamp: now };
    return result;
  }
}
```

- Uses `fs.createReadStream` paired with `readline.createInterface` for $O(1)$ memory streaming over large log files.
- Employs `Promise.allSettled` so that if an agent is not installed or its directory is unreadable, scanning continues uninterrupted for all other agents.
- Response payload strictly adheres to `shared/protocol.ts`, providing the frontend with `{ weeks, days, stats: { total, activeDays, currentStreak, bestStreak, todayCount, weekCount } }`.

---

## 7. NotchAgent Gateway Production Architecture Blueprint

The complete backend harness is organized into clean, single-responsibility modules inside `gateway/src/`:

```
gateway/src/
├── discovery/
│   └── agents.ts             <-- Multi-path scanner, shell environment source, auth probe
├── multiplexer/
│   ├── pty.ts                <-- node-pty master spawn, scrollback ring buffer, WS broker
│   └── streamJson.ts         <-- NDJSON line parser, tool-call assembler, SSE generator
├── adapters/
│   ├── base.ts               <-- BaseAgentAdapter abstract class
│   ├── acpAdapter.ts         <-- Agent Client Protocol (JSON-RPC 2.0 over stdio)
│   ├── claudeAdapter.ts      <-- Claude Code stream-json + PTY dual adapter
│   └── codexAdapter.ts       <-- OpenAI Codex CLI adapter
├── session/
│   ├── worktree.ts           <-- Git worktree add, diff synthesis, automatic cleanup
│   └── manager.ts            <-- Session registry, security interception, lifecycle
├── telemetry/
│   └── aggregator.ts         <-- Multi-agent log harvester, 7x19 Monday-aligned grid
└── index.ts                  <-- Express HTTP REST (:4096), SSE stream, WebSocket (/ws/pty)
```

### 7.1 Key Wire API Endpoints

| Endpoint | Method / Protocol | Purpose | Payload / Response |
| :--- | :--- | :--- | :--- |
| `/api/health` | `GET` HTTP | Gateway health probe | `{ status: "ok", uptime: number }` |
| `/api/agents` | `GET` HTTP | Discovered local CLI agents | `DiscoveredAgent[]` (Claude, Codex, OpenCode, etc.) |
| `/api/telemetry/heatmap` | `GET` HTTP | 7x19 Activity Heatmap data | `TelemetryHeatmapResponse` (133 days + streak stats)|
| `/api/chat` | `POST` HTTP SSE | Initiates prompt execution | Request: `ChatRequestBody` $\to$ Stream: `SseEvent` |
| `/api/chat/confirm` | `POST` HTTP | Human-in-the-loop permission response | Request: `{ confirmationId, approved, modifiedCommand }` |
| `/api/chat/cancel` | `POST` HTTP | Cancels active agent session | Request: `{ sessionId }` |
| `/ws/pty` | Duplex WebSocket | Interactive `xterm.js` terminal connection| Duplex: `PtyClientFrame` ⇄ `PtyServerFrame` |

---

### 7.2 End-to-End System Sequence Diagrams

#### Flow 1: Prompt Submission $\to$ Git Worktree Isolation $\to$ Stream-JSON $\to$ SSE Chat
```
User (Notch UI)         Gateway (:4096)        GitWorktreeMgr        Claude CLI Subprocess
     │                         │                      │                       │
     │ 1. POST /api/chat       │                      │                       │
     │────────────────────────▶│                      │                       │
     │   {prompt, provider}    │ 2. createWorktree()  │                       │
     │                         │─────────────────────▶│                       │
     │                         │◀─────────────────────│                       │
     │                         │    path: ~/.cache/...│                       │
     │                         │                      │                       │
     │                         │ 3. Spawn node-pty / claude -p ...            │
     │                         │─────────────────────────────────────────────▶│
     │ 4. SSE: status=thinking │                                              │
     │◀────────────────────────│                                              │
     │                         │ 5. stdout: {"type":"content_block_delta",...}│
     │                         │◀─────────────────────────────────────────────│
     │ 6. SSE: text_delta      │                                              │
     │◀────────────────────────│                                              │
     │                         │ 7. stdout: {"type":"tool_use","name":"Bash"} │
     │                         │◀─────────────────────────────────────────────│
     │ 8. SSE: tool_start      │                                              │
     │◀────────────────────────│                                              │
     │                         │ 8. Process exits (code 0)                    │
     │                         │◀─────────────────────────────────────────────│
     │ 9. SSE: status=idle     │                                              │
     │◀────────────────────────│                                              │
     │ 10. SSE: done           │                                              │
     │◀────────────────────────│                                              │
```

#### Flow 2: Security Interception $\to$ Visual Approval Card $\to$ Resume Execution
```
Claude CLI / OpenCode          Gateway (:4096)                Web Frontend (Notch UI)
         │                            │                                  │
         │ 1. Tool Call: rm -rf /...  │                                  │
         │    or ACP request_perm     │                                  │
         │───────────────────────────▶│                                  │
         │                            │ 2. SSE: needs_confirm            │
         │                            │    {id, command, reason}         │
         │                            │─────────────────────────────────▶│
         │                            │                                  │
         │   [Process Suspended]      │                                  │ 3. Display Modal /
         │                            │                                  │    Inbox Approval Card
         │                            │                                  │
         │                            │ 4. POST /api/chat/confirm        │
         │                            │    {id, approved: true}          │
         │                            │◀─────────────────────────────────│
         │ 5. Write stdin: "y\n"      │                                  │
         │    or JSON-RPC approve     │                                  │
         │◀───────────────────────────│                                  │
         │                            │ 6. SSE: status=acting            │
         │                            │─────────────────────────────────▶│
         │ 7. Resume Execution        │                                  │
```

#### Flow 3: Seamless Mode Switching (Chat $\to$ Terminal Tab)
```
User (Notch UI)              Web Frontend                    Gateway (PtyMultiplexer)
     │                             │                                    │
     │ 1. Clicks [ >_ 终端 ] Tab   │                                    │
     │────────────────────────────▶│                                    │
     │                             │ 2. Mounts xterm.js                 │
     │                             │ 3. Connects ws://localhost:4096/ws │
     │                             │───────────────────────────────────▶│
     │                             │                                    │ 4. Replays Scrollback
     │                             │ 5. {type: "replay", data: "..."}   │    (Up to 5000 lines)
     │                             │◀───────────────────────────────────│
     │                             │                                    │
     │ 6. User presses Enter / Key │                                    │
     │────────────────────────────▶│ 7. {type: "input", data: "\r"}     │
     │                             │───────────────────────────────────▶│ 8. Writes to master PTY
     │                             │ 9. {type: "output", data: "\r\n"}  │
     │                             │◀───────────────────────────────────│
     │                             │ 10. Terminal displays live prompt  │
```

---

## 8. Critical Design Decisions & Trade-off Analysis

### 8.1 ACP Standard vs. Proprietary Headless Parsing
- **Trade-off**: Developing against Anthropic's `stream-json` is fast and immediately unlocks Claude Code. However, Anthropic does not document `stream-json` as a stable frozen API; flags or JSON keys may change across minor releases.
- **Strategic Decision**: Adopt the **Agent Client Protocol (ACP)** as `NotchAgent`'s foundational internal model (`shared/protocol.ts`). For agents supporting ACP natively (`opencode`), connect directly. For Claude Code and Codex, implement high-isolation adapter wrappers (`claudeAdapter.ts`, `codexAdapter.ts`) that translate proprietary NDJSON streams into normalized ACP-compatible events. This shields the frontend from upstream CLI changes.

### 8.2 Git Worktree Isolation vs. In-Place Editing
- **Trade-off**: Git worktrees require temporary disk space in `~/.cache/` and require git repositories to function. If a user runs `NotchAgent` in a plain folder without Git, worktrees fail.
- **Strategic Decision**: Implement a graceful fallback in `GitWorktreeManager.ts`. Before issuing `git worktree add`, test `git rev-parse --is-inside-work-tree`. If `false`, fallback transparently to in-place directory execution, while alerting the user that parallel branch isolation is disabled.

### 8.3 Daemon Decoupling vs. Monolithic Embedded Swift Process
- **Trade-off**: Launching Node.js as a child process from Swift (`AgentProcessManager`) introduces inter-process communication (IPC) overhead compared to running everything in native Swift.
- **Strategic Decision**: The Node.js / TypeScript gateway architecture is vastly superior for maintaining compatibility with npm ecosystem packages (`node-pty`, `@modelcontextprotocol/sdk`, Express, ws). Swift serves as the **Hardware Shell** (managing the notch window, transparency, top-anchor coordinates, and global shortcuts), while the TypeScript gateway serves as the **Headless Agent Engine**.

---

## 9. Verification & Handoff Criteria

The implementation described in this perspective report has been fully verified in Phase 4:
1. **Automated Unit & Integration Tests**:
   - `gateway/tests/` verifies agent auto-discovery, PATH extraction, PTY master allocation, and telemetry aggregation.
   - Run via:
     ```bash
     cd gateway && npm test
     ```
2. **End-to-End Build Verification**:
   - Gateway compiles into a standalone bundle:
     ```bash
     cd gateway && npm run build
     ```
   - Web cockpit compiles into optimized production assets:
     ```bash
     cd web && bun run build
     ```
   - Application packaging script succeeds without missing symbols:
     ```bash
     ./scripts/package-app.sh
     ```

This completes the architectural investigation for Perspective 1. The gateway daemon and UI are ready for live multi-agent orchestration.
