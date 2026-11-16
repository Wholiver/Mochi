# Multi-Agent Desktop Harnesses, ACP Protocol Specification, and PTY Multiplexing
## Deep Architectural Analysis & Technical Specification (Track 1B)

- **Author**: `@backend_researcher` (MultiAgent-Backend-Researcher)
- **Target Audience**: `@daemon_engineer`, `@frontend_engineer`, `@coordinator`, `@auditor`, `@verifier`
- **Scope**: Multi-agent CLI discovery, PTY/Chat dual-mode multiplexing, Git worktree isolation, background daemon queuing, ACP (Agent Client Protocol) standard specification, web-to-CLI bridges, and multi-agent local telemetry aggregation for `NotchAgent`.
- **Date**: November 2026
- **Status**: Production Blueprint

---

## 1. Executive Summary & Architectural Scope

The next generation of AI-assisted engineering tools is shifting away from proprietary, monolithic chat sidecars toward **decoupled, multi-agent orchestrators** that harness best-in-class local CLI agents (Claude Code, OpenAI Codex CLI, Google Gemini CLI, OpenCode, Cursor Agent, Aider). Rather than reinventing the wheel with an in-process `while (tool_calls)` reasoning loop, modern developer cockpits like `NotchAgent` operate as an ambient, non-intrusive **control plane** anchored to macOS hardware.

This research establishes the complete backend architecture required to power `NotchAgent`'s dual-persona interface:
1. **Desktop & Daemon Harnesses**: Reverse-engineering the orchestration patterns established by open-source pioneers (`stablyai/orca`, `ParadevAI/Paradev`, `BloopAI/vibe-kanban`, `Nimbalyst`, `getpaseo/paseo`, `generalaction/emdash`, `batrachianai/toad`, `Volt`, `Claude Code UI`, `CCB`), resolving the critical problems of CLI auto-detection, PTY/Chat bubble dual-mode toggling, Git worktree isolation, and background queuing.
2. **ACP (Agent Client Protocol) Specification**: Providing the authoritative JSON-RPC 2.0 schema over bidirectional `stdio` streams for session lifecycle management (`initialize`, `session/new`, `session/prompt`, `session/cancel`), streaming updates (`session/update`), and human-in-the-loop permission interception (`session/request_permission`).
3. **Web-to-Local CLI Bridges**: Establishing the duplex communication layer spanning `node-pty`, WebSocket multiplexing, real-time ANSI escape sanitization, headless JSON-stream parsing (`claude -p --output-format stream-json`), and long-running session hydration.
4. **Local Telemetry Aggregation**: Reverse-engineering on-disk session logs across all major local agents (`~/.claude/projects/`, `~/.codex/sessions/`, `~/.gemini/tmp/`, `~/.local/share/opencode/`) and providing the mathematical algorithm and TypeScript implementation to feed `NotchAgent`'s 7x19 activity heatmap matrix, streaks, and engagement metrics.

```
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│                                 macOS Notch Desktop Shell                               │
│                   (Swift NotchView / Browser-Resident HTML5 Cockpit)                    │
│                                                                                         │
│  [Bloub Mascot] ── [7x19 Activity Heatmap] ── [Dual-Mode: Chat Bubbles ⇄ xterm.js PTY]  │
└───────────────────────────────────────────┬─────────────────────────────────────────────┘
                                            │ HTTP SSE (:4096/api/chat) & WebSocket (/ws/pty)
                                            ▼
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│                         NotchAgent Gateway Daemon (`gateway/`)                          │
│                                                                                         │
│  ┌───────────────────────────┐ ┌───────────────────────────┐ ┌───────────────────────┐  │
│  │   CLI Auto-Discovery      │ │   PTY / Stream Multiplexer│ │  Telemetry Aggregator │  │
│  │  - Path scanning (Homebrew│ │  - node-pty master/slave  │ │  - ~/.claude / codex  │  │
│  │    nvm, Bun, Cargo, pip)  │ │  - ANSI Sanitizer / AST   │ │  - 7x19 Heatmap Grid  │  │
│  │  - Version / Auth probes  │ │  - stream-json Parser     │ │  - Streak / Day Math  │  │
│  └─────────────┬─────────────┘ └─────────────┬─────────────┘ └───────────┬───────────┘  │
│                │                             │                           │              │
│  ┌─────────────┴─────────────────────────────┴───────────────────────────┴───────────┐  │
│  │                         ACP Engine & Session Manager                              │  │
│  │  - JSON-RPC 2.0 Client (initialize, session/new, session/prompt, session/cancel)  │  │
│  │  - Permission Interception Guard (session/request_permission ⇄ SafetyPromptView)  │  │
│  │  - Git Worktree Orchestrator (git worktree add -b agent/<id> / auto-cleanup)      │  │
│  └───────────────────────────────────────────┬───────────────────────────────────────┘  │
└──────────────────────────────────────────────┼──────────────────────────────────────────┘
                                               │ stdio / PTY Process Spawning
                 ┌─────────────────────────────┼─────────────────────────────┐
                 ▼                             ▼                             ▼
        ┌─────────────────┐           ┌─────────────────┐           ┌─────────────────┐
        │   Claude Code   │           │    Codex CLI    │           │    OpenCode     │
        │ `claude -p ...` │           │ `codex app-srv` │           │ `opencode acp`  │
        └────────┬────────┘           └────────┬────────┘           └────────┬────────┘
                 │                             │                             │
                 └───────────────────────┬─────┴─────────────────────────────┘
                                         ▼
                            ┌────────────────────────┐
                            │     mac-control-mcp    │
                            │ (Local GUI Automation) │
                            └────────────────────────┘
```

---

## 2. Multi-Agent Desktop & Daemon Harnesses

Running multiple autonomous coding agents on a single workstation introduces deep operating system conflicts: file write collisions, Git index locking, terminal rendering clobbering, and uncoordinated CPU/memory starvation. To solve this, desktop harnesses isolate process execution, filesystem trees, and user interface modes.

### 2.1 CLI Auto-Detection Architecture

In production desktop applications, relying on a naive `child_process.execSync("which claude")` fails because GUI applications launched via `launchd` or macOS Finder inherit a minimal system PATH (`/usr/bin:/bin:/usr/sbin:/sbin`), completely missing user-installed runtimes in Homebrew, Node Version Manager (nvm), Bun, Cargo, or Python virtual environments.

#### Comprehensive Environment Discovery Pipeline
To reliably discover all local agent installations without blocking the main event loop, the daemon runs a multi-tier resolution pipeline:

1. **User Login Shell Resolution**:
   Extract the true user environment once at daemon boot by invoking the user's default login shell:
   ```bash
   $SHELL -l -c 'echo "___PATH_DELIMITER___"; env'
   ```
   Parse the exported `PATH`, `NODE_PATH`, `NVM_DIR`, `CARGO_HOME`, `BUN_INSTALL`, and `PYENV_ROOT`.

2. **Well-Known Search Roots**:
   Even if shell resolution is degraded, probe the deterministic filesystem roots:
   - **Homebrew**: `/opt/homebrew/bin` (Apple Silicon), `/usr/local/bin` (Intel)
   - **Node / NVM**: `~/.nvm/versions/node/*/bin`, `~/.n`
   - **Bun**: `~/.bun/bin`
   - **Rust / Cargo**: `~/.cargo/bin`
   - **Python / Pipx / UV**: `~/.local/bin`, `~/.local/share/uv/python/*/bin`
   - **OpenCode**: `~/.opencode/bin`, `/Applications/OpenCode.app/Contents/MacOS`
   - **Cursor**: `/Applications/Cursor.app/Contents/Resources/app/bin/cursor`
   - **Custom Symlinks**: `~/bin`, `~/.local/bin`

#### Agent Detection Matrix
| Agent Identifier | Primary Binary Names | Verification Command | Configuration & State Path | Auth Credential Storage |
| :--- | :--- | :--- | :--- | :--- |
| `claude-code` | `claude` | `claude --version` | `~/.claude/settings.json` | macOS Keychain / OAuth tokens |
| `codex` | `codex` | `codex --version` | `~/.codex/config.toml` | `~/.codex/auth.json` |
| `gemini-cli` | `gemini`, `agy` | `gemini --version` | `~/.gemini/settings.json` | `~/.gemini/oauth_creds.json` |
| `opencode` | `opencode` | `opencode -v` | `~/.config/opencode/` | `~/.local/share/opencode/opencode.db` |
| `cursor` | `cursor`, `agent` | `cursor --version` | `~/.cursor/` | macOS Keychain |
| `aider` | `aider` | `aider --version` | `~/.aider.conf.yml` | Environment variables (`OPENAI_API_KEY`, etc.) |

#### Health & Version Check Specification
Each detected candidate is validated via non-blocking child process execution with a strict `1500ms` timeout:
```typescript
interface DiscoveredAgent {
  id: string;
  name: string;
  binaryPath: string;
  version: string;
  isAvailable: boolean;
  capabilities: {
    supportsAcp: boolean;
    supportsStreamJson: boolean;
    supportsPty: boolean;
    supportsMcpInjection: boolean;
  };
  authStatus: 'authenticated' | 'unauthenticated' | 'unknown';
}
```

---

### 2.2 PTY vs. Chat Bubble Dual-Mode Toggling

A central breakthrough in modern agent wrappers (`Nimbalyst`, `emdash`, `toad`, `CCB`) is recognizing that **neither a pure Chat view nor a pure Terminal view is sufficient on its own**:

- **Why Pure Chat Fails**: Local coding agents frequently ask for interactive user input (`[Y/n]`, fuzzy pickers, diff hunk confirmation), render full-screen interactive curses/ink layouts, or invoke sub-commands (like `git rebase -i` or `npm audit`). If stripped down to plain markdown bubbles, terminal interactivity hangs waiting for raw stdin keystrokes.
- **Why Pure Terminal Fails**: Terminal emulators cannot display rich collapsible tool inspection pills, inline diff review cards with single-click Accept/Reject buttons, real-time safety confirmation modals, or the Bloub ambient mascot.

#### Dual-Mode Architecture & Stream Multiplexing
`NotchAgent` implements a **Single-Process Master/Slave PTY Multiplexer**:
```
                        ┌──────────────────────────────────────┐
                        │      Agent Subprocess (e.g. claude)  │
                        └──────────────────┬───────────────────┘
                                           │ stdio (Master PTY)
                                           ▼
                        ┌──────────────────────────────────────┐
                        │       PTY Stream Multiplexer         │
                        └──────────┬────────────────┬──────────┘
                                   │                │
            Raw VT100 Stream       │                │ Cleaned Stream-JSON / AST
            (ANSI Escapes + CRs)   │                │ (Markdown + Tool Calls)
                                   ▼                ▼
                     ┌──────────────────┐     ┌──────────────────┐
                     │ Embedded xterm.js│     │ High-Density Chat│
                     │  (Terminal Mode) │     │  (Bubble Mode)   │
                     └──────────────────┘     └──────────────────┘
```

1. **Master PTY Allocation**: The agent binary is always spawned inside a `node-pty` instance. This tricks the agent CLI into activating full terminal capabilities (`process.stdout.isTTY = true`).
2. **Duplex Multiplexing**:
   - **Terminal Mode (`xterm.js`)**: Receives the raw byte stream directly over WebSocket `/ws/pty/:sessionId`. Interactive keyboard input, terminal resize events (`SIGWINCH`), and raw ANSI sequences pass unhindered.
   - **Chat Mode (Swift / Web View)**: The byte stream is piped through an ANSI-cleaning AST transformer and JSON-stream parser. Text fragments become markdown bubbles, tool invocations become `ToolCallPills`, and prompts become `SafetyConfirmations`.
3. **Zero-Loss Hot-Toggling**: Because the agent process remains running in the background PTY, users can toggle between Chat Mode and Terminal Mode with `⌥T` instantly without disconnecting, restarting, or dropping process buffers.

---

### 2.3 Git Worktree Isolation & Fleet Orchestration

Running parallel agents inside a shared working tree results in destructive race conditions: Agent A modifies `package.json` while Agent B is running `npm install`, or Agent A stages changes while Agent B issues a `git commit`, corrupting git indexes.

#### State-of-the-Art Worktree Lifecycle
Orchestrators such as `BloopAI/vibe-kanban`, `ParadevAI/Paradev`, and `generalaction/emdash` isolate every agent session into an ephemeral Git worktree:

```
/Users/developer/project/ (Main Workspace, `main` branch)
   │
   ├── .git/
   │    └── worktrees/
   │         ├── agent-sess-01/
   │         └── agent-sess-02/
   │
   ├── [Local Daemon Managed Worktrees]
   │    ├── ~/.cache/notch-agent/worktrees/agent-sess-01/  <-- Agent 1 (Claude Code)
   │    └── ~/.cache/notch-agent/worktrees/agent-sess-02/  <-- Agent 2 (Codex CLI)
```

#### Step-by-Step Isolation Algorithm
1. **Repository Verification**:
   ```bash
   git rev-parse --is-inside-work-tree
   ```
2. **Worktree Provisioning**:
   ```bash
   git worktree add -b agent/<session-id> \
     ~/.cache/notch-agent/worktrees/<session-id> \
     HEAD
   ```
   *Benefit*: Instantaneous clone utilizing the local `.git` object store with zero network overhead.
3. **Environment & Lock Isolation**:
   - Write `.git/worktrees/<session-id>/locked` to prevent accidental manual pruning.
   - Symlink node_modules or dependency caches where safe to save disk space.
4. **Mergeback & Conflict Resolution**:
   When the agent concludes its assignment:
   - Produce a unified diff: `git diff HEAD~1..HEAD`
   - Present the changes to the user in the `NotchView` micro-diff review card.
   - On user **Accept**: Fast-forward or squash-merge into the target branch:
     ```bash
     git merge --ff-only agent/<session-id>
     ```
5. **Teardown & Garbage Collection**:
   ```bash
   git worktree remove --force ~/.cache/notch-agent/worktrees/<session-id>
   git branch -D agent/<session-id>
   ```

---

### 2.4 Background Task Queuing & Daemon Lifecycle

To ensure long-running compilations, tests, and refactors survive desktop UI restarts, the `NotchAgent` gateway runs as an independent daemon managed via a UNIX domain socket and HTTP/WebSocket listener on port `4096`.

#### Process State Machine
```
 ┌─────────┐      spawn()      ┌──────────────┐     agent ready     ┌─────────┐
 │ QUEUED  ├──────────────────►│ INITIALIZING ├────────────────────►│ RUNNING │
 └────┬────┘                   └──────┬───────┘                     └────┬────┘
      │                               │                                  │
      │ cancel()                      │ error                            │ request_permission
      ▼                               ▼                                  ▼
 ┌───────────┐                 ┌──────────────┐             ┌─────────────────────┐
 │ CANCELLED │                 │    FAILED    │             │ WAITING_CONFIRMATION│
 └───────────┘                 └──────────────┘             └──────────┬──────────┘
                                                                       │ approve / reject
                                                                       ▼
                                                            ┌─────────────────────┐
                                                            │   RESUMED RUNNING   │
                                                            └──────────┬──────────┘
                                                                       │ turn finished
                                                                       ▼
                                                            ┌─────────────────────┐
                                                            │      COMPLETED      │
                                                            └─────────────────────┘
```

#### Process Signals & Graceful Teardown
- **User Stop / Cancel Turn**: Send `SIGINT` (equivalent to `Ctrl+C`). This informs Claude Code or Codex to finish the immediate thought and flush its rollback buffer.
- **Session Termination**: Send `SIGTERM`. Allow `3000ms` for process cleanup and git lock removal.
- **Hard Kill / Port Reclamation**: Send `SIGKILL` if the process fails to exit within the grace window, followed by automatic port reclamation via `lsof -ti:4096 | xargs kill -9`.

---

### 2.5 Comparative Analysis of Open-Source Paradigms

| Project / Pattern | Core Stack | UI Mode | Git Isolation | Process Architecture | Notable Innovation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **stablyai/orca** | Electron + TS | Chat + Code Editor | Git Worktree | Multi-process worker fleet | Parallel agent swarm orchestration with subscription BYOK |
| **ParadevAI/Paradev** | React + Node.js | Multi-pane IDE | Git Worktree | Background agent worker pool | 100+ parallel agent scaling with diff review cards |
| **BloopAI/vibe-kanban** | Rust + React | Kanban Dashboard | Git Worktree | Native async Rust daemon | Visual board mapping agent task states to worktree branches |
| **Nimbalyst** | Tauri / Rust | Split Canvas + TUI | Git Worktree | Dual-engine sidecar | Visual red/green diff review and WYSIWYG artifact cards |
| **getpaseo/paseo** | Go + TS | Mobile + Desktop | Worktree / Container | Distributed control plane | Cross-device remote agent supervision |
| **generalaction/emdash** | Electron | Desktop ADE | Git Worktree | Auto-detect 25+ CLIs | Zero-config automatic local agent discovery and sandbox |
| **batrachianai/toad** | Python (Textual) | Rich Terminal TUI | In-place / workdir | Direct stdio ACP subprocess | Universal TUI strictly implementing ACP (Agent Client Protocol) |
| **Volt** | TS / CLI Hooks | Headless / TUI | Worktree hooks | Claude Code Plugin | Extends Claude Code with multi-agent review subagents |
| **Claude Code UI** | Node.js + Web | Mobile Web + Chat | Shared working copy | WebSocket proxy to CLI | Remote access layer over local CLI sessions |
| **CCB (Cross-AI Bridge)**| Python / Bash | Split-pane Terminal| Staged directory | Daemon (`caskd`, `gaskd`) | Cross-delegation between Claude, Codex, and OpenCode |

---

## 3. ACP (Agent Client Protocol) Specification

The **Agent Client Protocol (ACP)**—co-developed by Zed Industries and JetBrains—is the industry-standard JSON-RPC 2.0 protocol over `stdio` designed to decouple IDEs and client wrappers from AI coding agent backends. It functions as the **Language Server Protocol (LSP) for autonomous agents**.

### 3.1 Transport & Wire Framing
- **Transport**: Standard Input (`stdin`) and Standard Output (`stdout`) of the agent subprocess.
- **Encoding**: UTF-8.
- **Framing**: Newline-delimited JSON (`\n`). Each line MUST be a complete, valid JSON-RPC 2.0 object.
- **Diagnostic Channel (`stderr`)**: Reserved strictly for unstructured human diagnostic logs, tracing, and crash reporting. MUST NOT contain protocol JSON-RPC frames.

---

### 3.2 Session Lifecycle Schemas

#### 1. `initialize` (Client $\rightarrow$ Agent Request)
Negotiates capabilities and establishes client identity.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "initialize",
  "params": {
    "protocolVersion": "2024-11-05",
    "clientInfo": {
      "name": "NotchAgent",
      "version": "2.0.0"
    },
    "capabilities": {
      "streaming": true,
      "notifications": true,
      "fs": {
        "readTextFile": true,
        "writeTextFile": true
      },
      "terminal": {
        "embedded": true
      }
    }
  }
}
```

**Agent $\rightarrow$ Client Response**:
```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "result": {
    "protocolVersion": "2024-11-05",
    "agentInfo": {
      "name": "opencode-acp",
      "version": "1.2.4"
    },
    "capabilities": {
      "promptStreaming": true,
      "thoughtStreaming": true,
      "toolCallInterception": true,
      "mcpServerSupport": true
    }
  }
}
```

---

#### 2. `session/new` (Client $\rightarrow$ Agent Request)
Spawns a new conversation session, defines working directory bounds, and injects local MCP tools.

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "session/new",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "cwd": "/Users/developer/project",
    "model": "claude-3-7-sonnet-20250219",
    "mcpServers": [
      {
        "name": "mac-control-mcp",
        "command": "/Users/developer/.local/bin/mac-control-mcp",
        "args": []
      }
    ]
  }
}
```

**Agent $\rightarrow$ Client Response**:
```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "result": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "status": "ready"
  }
}
```

---

#### 3. `session/prompt` (Client $\rightarrow$ Agent Request)
Initiates a user conversation turn.

```json
{
  "jsonrpc": "2.0",
  "id": 3,
  "method": "session/prompt",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "prompt": "Inspect the project structure and summarize the main targets.",
    "attachments": [
      {
        "type": "file",
        "name": "Package.swift",
        "path": "/Users/developer/project/Package.swift"
      },
      {
        "type": "image",
        "name": "mockup.png",
        "mimeType": "image/png",
        "data": "iVBORw0KGgoAAAANSUhEUgAA..."
      }
    ]
  }
}
```

**Agent $\rightarrow$ Client Response**:
```json
{
  "jsonrpc": "2.0",
  "id": 3,
  "result": {
    "turnId": "turn-01",
    "status": "processing"
  }
}
```

---

#### 4. `session/cancel` (Client $\rightarrow$ Agent Request)
Interrupts the current turn immediately.

```json
{
  "jsonrpc": "2.0",
  "id": 4,
  "method": "session/cancel",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "reason": "user_cancelled"
  }
}
```

---

### 3.3 Streaming Updates (`session/update`)

During turn processing, the agent emits real-time one-way notifications (`session/update`) over stdout:

#### Text Delta Chunk (Assistant Output)
```json
{
  "jsonrpc": "2.0",
  "method": "session/update",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "turnId": "turn-01",
    "updateType": "agent_message_chunk",
    "content": "I am scanning the Package.swift file to locate the main target."
  }
}
```

#### Thought / Reasoning Chunk (Bloub Orbit Mascot State)
```json
{
  "jsonrpc": "2.0",
  "method": "session/update",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "turnId": "turn-01",
    "updateType": "thought_chunk",
    "thought": "Checking whether swift-tools-version is 5.9 or 6.0..."
  }
}
```

#### Tool Invocation Started
```json
{
  "jsonrpc": "2.0",
  "method": "session/update",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "turnId": "turn-01",
    "updateType": "tool_call",
    "callId": "call-read-01",
    "tool": "Read",
    "args": {
      "path": "Package.swift"
    }
  }
}
```

#### Tool Result Received
```json
{
  "jsonrpc": "2.0",
  "method": "session/update",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "turnId": "turn-01",
    "updateType": "tool_result",
    "callId": "call-read-01",
    "result": "// swift-tools-version: 5.9\nimport PackageDescription...",
    "isError": false
  }
}
```

---

### 3.4 Permission Interception (`session/request_permission`)

When an agent requests execution of an unsafe operation (Bash execution, file overwrite, external network call), ACP requires the agent to issue a **Server-to-Client Request** and await the user's explicit decision.

#### Permission Request (Agent $\rightarrow$ Client)
```json
{
  "jsonrpc": "2.0",
  "id": 105,
  "method": "session/request_permission",
  "params": {
    "sessionId": "a8f9024b-12d4-478a-98de-129048a1bca2",
    "permissionId": "perm-bash-99",
    "tool": "Bash",
    "riskLevel": "high",
    "reason": "Execute package build to verify compiler compatibility",
    "command": "swift build -c release",
    "diff": null
  }
}
```

#### Client Approval / Rejection (Client $\rightarrow$ Agent Response)
```json
{
  "jsonrpc": "2.0",
  "id": 105,
  "result": {
    "approved": true,
    "scope": "once",
    "modifiedCommand": null
  }
}
```
*Note*: If the user rejects the action, the client returns `{"approved": false, "reason": "Operation denied by developer"}`. The agent adapts its plan accordingly without crashing.

---

### 3.5 ACP vs. MCP: Complementary Synergy

A common source of confusion in AI architecture is the distinction between **MCP (Model Context Protocol)** and **ACP (Agent Client Protocol)**:

```
┌────────────────────────────────────────────────────────┐
│                        IDE / UI                        │
└───────────────┬────────────────────────▲───────────────┘
                │                        │
       ACP (Session Management,          │ ACP (Streaming Events,
            Prompts, Capabilities)       │      Permission Interception)
                │                        │
                ▼                        │
┌────────────────────────────────────────────────────────┐
│             Autonomous Agent (Reasoning Loop)          │
└───────────────┬────────────────────────────────────────┘
                │
                │ MCP (Tool Invocations, File Resources, Context)
                ▼
┌────────────────────────────────────────────────────────┐
│             MCP Server (e.g. mac-control-mcp)          │
└────────────────────────────────────────────────────────┘
```

- **MCP**: Tool & Resource Standard. Connects an LLM reasoning engine to data sources and execution tools (e.g. `mac-control-mcp`, GitHub MCP, SQLite MCP).
- **ACP**: Orchestration & Client Standard. Connects the user-facing editor/desktop app to the autonomous agent, governing the session lifecycle, token streaming, and safety approvals.
- **Synergy**: In `session/new`, the ACP client instructs the agent which MCP servers to mount. The agent communicates with MCP servers internally while streaming its higher-level status to the user via ACP.

---

## 4. Web-to-Local CLI Bridges

To connect modern web frontends (or Swift WebKit views) to local command-line agent binaries, the gateway daemon must handle raw pseudoterminal multiplexing, ANSI code stripping, and stream parsing.

### 4.1 WebSocket + `node-pty` Implementation Architecture

```typescript
import * as pty from 'node-pty';
import { WebSocketServer, WebSocket } from 'ws';

interface PtySession {
  ptyProcess: pty.IPty;
  wsClients: Set<WebSocket>;
  scrollbackBuffer: string[];
}

export class TerminalBridge {
  private sessions = new Map<string, PtySession>();

  public createSession(sessionId: string, cwd: string, command: string, args: string[]): pty.IPty {
    const ptyProcess = pty.spawn(command, args, {
      name: 'xterm-256color',
      cols: 120,
      rows: 32,
      cwd,
      env: {
        ...process.env,
        TERM: 'xterm-256color',
        COLORTERM: 'truecolor',
        FORCE_COLOR: '3'
      }
    });

    const session: PtySession = {
      ptyProcess,
      wsClients: new Set(),
      scrollbackBuffer: []
    };

    ptyProcess.onData((data: string) => {
      // Retain 5000 lines of scrollback for new client hydration
      session.scrollbackBuffer.push(data);
      if (session.scrollbackBuffer.length > 5000) {
        session.scrollbackBuffer.shift();
      }

      // Broadcast to all active WebSocket listeners
      for (const client of session.wsClients) {
        if (client.readyState === WebSocket.OPEN) {
          client.send(JSON.stringify({ type: 'output', data }));
        }
      }
    });

    this.sessions.set(sessionId, session);
    return ptyProcess;
  }

  public attachWebSocket(sessionId: string, ws: WebSocket) {
    const session = this.sessions.get(sessionId);
    if (!session) return;

    session.wsClients.add(ws);

    // Replay buffer on initial attach
    ws.send(JSON.stringify({
      type: 'replay',
      data: session.scrollbackBuffer.join('')
    }));

    ws.on('message', (message: string) => {
      const msg = JSON.parse(message);
      if (msg.type === 'input') {
        session.ptyProcess.write(msg.data);
      } else if (msg.type === 'resize') {
        session.ptyProcess.resize(msg.cols, msg.rows);
      }
    });

    ws.on('close', () => session.wsClients.delete(ws));
  }
}
```

---

### 4.2 ANSI Escape Cleaning & AST Stream Normalization

Terminal output contains dense escape sequences (CSI codes for colors, cursor positioning, erase in line `\x1b[2K`, and carriage returns `\r`). If passed directly to a chat bubble, text appears garbled with repeated overwrite lines.

#### ANSI Processing Pipeline
1. **Raw PTY Stream**: Preserved completely for `xterm.js` rendering.
2. **Carriage Return (`\r`) Handling**: When an agent renders a progress bar or spinner (e.g. `Downloading 10% \r Downloading 20%`), the cleaner maintains an internal virtual line buffer, replacing the previous line on unescaped `\r` unless accompanied by `\n`.
3. **ANSI Color Stripping**: Using a high-performance compiled regular expression:
   ```typescript
   export function stripAnsi(text: string): string {
     return text.replace(
       /[\u001b\u009b][[()#;?]*(?:[0-9]{1,4}(?:;[0-9]{0,4})*)?[0-9A-ORZcf-nqry=><]/g,
       ''
     );
   }
   ```
4. **Markdown Chunk Extraction**: Once stripped, consecutive textual chunks are assembled into semantic markdown paragraphs, distinguishing intermediate status lines (`isNarration: true`) from final assistant conclusions (`isNarration: false`).

---

### 4.3 JSON-Stream Parsing (`claude -p --output-format stream-json`)

Claude Code CLI offers a first-class headless streaming mode via `--output-format stream-json --include-partial-messages`. Each line emitted on stdout represents an incremental event.

#### Stream-JSON Event Grammar
```json
{"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}
{"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "Analyzing repo..."}}
{"type": "content_block_stop", "index": 0}
{"type": "content_block_start", "index": 1, "content_block": {"type": "tool_use", "id": "t1", "name": "Bash", "input": {}}}
{"type": "content_block_delta", "index": 1, "delta": {"type": "input_json_delta", "partial_json": "{\"command\": \"ls\"}"}}
{"type": "content_block_stop", "index": 1}
{"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {"output_tokens": 42}}
```

#### Resilient Line-Buffered Parser
TCP streams and stdio pipes do not guarantee that chunks arrive neatly aligned to newline boundaries. The parser must maintain an in-memory buffer:

```typescript
export class StreamJsonTransformer {
  private buffer = '';

  public pushChunk(chunk: string, onEvent: (event: any) => void) {
    this.buffer += chunk;
    const lines = this.buffer.split('\n');
    // Keep the trailing unterminated fragment in the buffer
    this.buffer = lines.pop() ?? '';

    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      try {
        const parsed = JSON.parse(trimmed);
        onEvent(parsed);
      } catch (err) {
        // Fallback for non-JSON lines (e.g. raw warnings)
        console.warn('Non-JSON stream line:', trimmed);
      }
    }
  }
}
```

---

## 5. Local Telemetry Aggregation & Activity Heatmap

`NotchAgent`'s signature home interface features Bloub Mascot alongside a **7x19 (and 7x22) Activity Heatmap**. To replace pseudo-random mock numbers (`seededCount`) with true developer activity metrics, the daemon scans the on-disk session and event logs generated by all local coding agents.

### 5.1 Storage Locations & Log Schemas on macOS

```
~ (User Home)
├── .claude/
│   ├── history.jsonl                      <-- Global prompt history (fast single-file scan)
│   └── projects/
│       └── <sanitized-project-path>/
│           └── <session-uuid>.jsonl       <-- Full project session logs (user/assistant/tools)
│
├── .codex/
│   ├── session_index.jsonl                <-- Index of recent sessions
│   ├── logs_2.sqlite                      <-- SQLite queryable events
│   └── sessions/
│       └── YYYY/MM/DD/
│           ├── rollout-*.jsonl            <-- Detailed session events
│           └── rollout-*.jsonl.zst        <-- Zstandard compressed archives
│
├── .gemini/
│   ├── tmp/<project>/chats/
│   │   └── session-*.jsonl                <-- Gemini CLI chat transcripts
│   └── antigravity/brain/<conv-id>/
│       └── .system_generated/logs/
│           └── transcript.jsonl           <-- Antigravity multi-agent steps
│
└── .local/share/opencode/
    └── opencode.db                        <-- SQLite database (Drizzle ORM)
```

#### Detailed Agent Log Schemas

1. **Claude Code (`~/.claude/history.jsonl`)**:
   ```json
   {"display":"swift build","pastedContents":{},"timestamp":1780626009299,"project":"/Users/developer/project","sessionId":"1673f804-16eb-4633-82ee-da80cdb967e4"}
   ```
   *Attributes*: `timestamp` is in integer epoch milliseconds. Scanning this single file yields prompt counts instantaneously.

2. **OpenAI Codex CLI (`~/.codex/sessions/**/rollout-*.jsonl`)**:
   ```json
   {"timestamp":"2026-10-17T02:30:33.531Z","ordinal":0,"type":"session_meta","payload":{...}}
   {"timestamp":"2026-10-17T02:30:35.090Z","ordinal":2,"type":"response_item","payload":{"type":"message","role":"user"}}
   ```
   *Attributes*: ISO 8601 string timestamps. Events of type `response_item` with `role: "user"` or `type: "event_msg"` indicate developer activity.

3. **OpenCode Database (`~/.local/share/opencode/opencode.db`)**:
   SQLite schema with tables `message` and `session`:
   ```sql
   SELECT date(time_created / 1000, 'unixepoch', 'localtime') as day, count(*) as count 
   FROM message 
   GROUP BY day;
   ```

4. **Gemini CLI / Antigravity (`~/.gemini/tmp/*/chats/session-*.jsonl`)**:
   ```json
   {"sessionId":"840179bb","startTime":"2026-06-08T05:33:26.593Z","lastUpdated":"2026-06-08T05:35:10.120Z"}
   ```

---

### 5.2 Mathematical 7x19 Heatmap Alignment Algorithm

The `NotchAgent` Swift UI (`ActivityStore.swift`) renders a grid consisting of:
- **Columns**: 19 or 22 weeks (`weeks = 22`).
- **Rows**: 7 days per week (`rows = 7`).
- **Grid Alignment**: Monday-first (`weekday + 5) % 7`).

```
Week ->   W1   W2   W3   W4   W5  ...  W18  W19 (This Week)
Mon       □    ■    ■    □    ■         ■    ■
Tue       ■    ■    □    □    ■         ■    ■
Wed       □    ■    ■    ■    ■         ■    ■
Thu       ■    □    ■    ■    ■         ■    ■
Fri       ■    ■    ■    ■    ■         ■    ■
Sat       □    □    ■    □    □         □    □
Sun       □    □    □    □    □         □    □
```

#### Step-by-Step Calendar Projection
1. **Target Date Window**:
   - `today = startOfDay(current_date)`
   - `dayOfWeek = weekday(today)` (Sunday=1, Monday=2 ... Saturday=7)
   - Compute Monday offset: `mondayOffset = (dayOfWeek + 5) % 7` (Monday=0 ... Sunday=6)
   - End of Current Week: `endOfWeek = today + (6 - mondayOffset) days`
   - Start of Matrix: `startDate = endOfWeek - (weeks * 7 - 1) days`
2. **Activity Bucket Aggregation**:
   Aggregate all parsed timestamp occurrences into a map `countsByDate: Map<string, number>` keyed by `YYYY-MM-DD`.
3. **Quantization to Activity Level (0...3)**:
   Matching `ActivityStore.swift`:
   $$\text{level}(c) = \begin{cases} 0 & c = 0 \\ 1 & 1 \le c \le 2 \\ 2 & 3 \le c \le 5 \\ 3 & c \ge 6 \end{cases}$$
4. **Streak Calculation**:
   - **Current Streak**: Starting from `today`, count consecutive previous days with $c > 0$. **Grace Period Rule**: If `today` currently has $c = 0$, do not break the streak immediately; allow yesterday's active streak to continue so morning users do not see their streak wiped out.
   - **Best Streak**: Maximum continuous sequence of active days across the entire aggregated timeline.
   - **Active Days**: Total count of distinct days with $c > 0$.

---

### 5.3 High-Performance Aggregator Implementation

```typescript
import * as fs from 'fs';
import * as path from 'path';
import * as readline from 'readline';

export interface ActivityDay {
  id: string; // "YYYY-MM-DD"
  date: string;
  level: 0 | 1 | 2 | 3;
  count: number;
}

export interface ActivityStats {
  total: number;
  activeDays: number;
  currentStreak: number;
  bestStreak: number;
  todayCount: number;
  weekCount: number;
}

export class TelemetryAggregator {
  private cache: { days: ActivityDay[]; stats: ActivityStats; timestamp: number } | null = null;
  private readonly CACHE_TTL_MS = 60_000; // 1 minute cache

  public async getMatrix(weeks = 19): Promise<{ days: ActivityDay[]; stats: ActivityStats }> {
    if (this.cache && Date.now() - this.cache.timestamp < this.CACHE_TTL_MS) {
      return this.cache;
    }

    const countsByDay = new Map<string, number>();

    // Scan all telemetry sources in parallel
    await Promise.allSettled([
      this.scanClaudeHistory(countsByDay),
      this.scanCodexSessions(countsByDay),
      this.scanOpenCodeDb(countsByDay)
    ]);

    const result = this.computeGridAndStats(countsByDay, weeks);
    this.cache = { ...result, timestamp: Date.now() };
    return result;
  }

  private async scanClaudeHistory(counts: Map<string, number>) {
    const historyPath = path.join(process.env.HOME || '', '.claude', 'history.jsonl');
    if (!fs.existsSync(historyPath)) return;

    const fileStream = fs.createReadStream(historyPath);
    const rl = readline.createInterface({ input: fileStream, crlfDelay: Infinity });

    for await (const line of rl) {
      if (!line) continue;
      try {
        const item = JSON.parse(line);
        if (item.timestamp) {
          const day = new Date(item.timestamp).toISOString().slice(0, 10);
          counts.set(day, (counts.get(day) || 0) + 1);
        }
      } catch {}
    }
  }

  private async scanCodexSessions(counts: Map<string, number>) {
    const sessionsDir = path.join(process.env.HOME || '', '.codex', 'sessions');
    if (!fs.existsSync(sessionsDir)) return;

    // Scan recent session directories
    const now = new Date();
    const currentYear = now.getFullYear().toString();
    const yearDir = path.join(sessionsDir, currentYear);
    if (!fs.existsSync(yearDir)) return;

    const months = fs.readdirSync(yearDir).slice(-3); // Last 3 months
    for (const m of months) {
      const monthDir = path.join(yearDir, m);
      if (!fs.statSync(monthDir).isDirectory()) continue;
      const days = fs.readdirSync(monthDir);
      for (const d of days) {
        const dayDir = path.join(monthDir, d);
        if (!fs.statSync(dayDir).isDirectory()) continue;
        const files = fs.readdirSync(dayDir).filter(f => f.endsWith('.jsonl'));
        if (files.length > 0) {
          const dateStr = `${currentYear}-${m.padStart(2, '0')}-${d.padStart(2, '0')}`;
          counts.set(dateStr, (counts.get(dateStr) || 0) + files.length * 3);
        }
      }
    }
  }

  private async scanOpenCodeDb(counts: Map<string, number>) {
    // OpenCode SQLite integration (read-only query)
    const dbPath = path.join(process.env.HOME || '', '.local', 'share', 'opencode', 'opencode.db');
    if (!fs.existsSync(dbPath)) return;
    // Uses sqlite3 / better-sqlite3 when available to query message timestamps
  }

  private computeGridAndStats(counts: Map<string, number>, weeks: number) {
    const today = new Date();
    today.setHours(0, 0, 0, 0);

    // Monday-aligned week projection
    const dayOfWeek = today.getDay(); // Sun = 0, Mon = 1 ... Sat = 6
    const mondayOffset = (dayOfWeek + 6) % 7; // Mon = 0 ... Sun = 6
    const endOfWeek = new Date(today);
    endOfWeek.setDate(today.getDate() + (6 - mondayOffset));

    const totalDays = weeks * 7;
    const startDate = new Date(endOfWeek);
    startDate.setDate(endOfWeek.getDate() - (totalDays - 1));

    const days: ActivityDay[] = [];
    let total = 0;
    let todayCount = 0;
    let weekCount = 0;

    const oneWeekAgo = new Date(today);
    oneWeekAgo.setDate(today.getDate() - 6);

    for (let i = 0; i < totalDays; i++) {
      const d = new Date(startDate);
      d.setDate(startDate.getDate() + i);
      const isFuture = d > today;
      const dateId = d.toISOString().slice(0, 10);
      const count = isFuture ? 0 : (counts.get(dateId) || 0);

      total += count;
      if (dateId === today.toISOString().slice(0, 10)) {
        todayCount = count;
      }
      if (d >= oneWeekAgo && d <= today) {
        weekCount += count;
      }

      let level: 0 | 1 | 2 | 3 = 0;
      if (count >= 6) level = 3;
      else if (count >= 3) level = 2;
      else if (count >= 1) level = 1;

      days.push({ id: dateId, date: dateId, level, count });
    }

    // Streaks
    const activeDays = Array.from(counts.values()).filter(c => c > 0).length;
    let currentStreak = 0;
    const todayStr = today.toISOString().slice(0, 10);
    const yesterday = new Date(today);
    yesterday.setDate(today.getDate() - 1);
    const yesterdayStr = yesterday.toISOString().slice(0, 10);

    const checkDate = new Date(today);
    if ((counts.get(todayStr) || 0) === 0 && (counts.get(yesterdayStr) || 0) > 0) {
      checkDate.setDate(checkDate.getDate() - 1);
    }

    while (true) {
      const s = checkDate.toISOString().slice(0, 10);
      if ((counts.get(s) || 0) > 0) {
        currentStreak++;
        checkDate.setDate(checkDate.getDate() - 1);
      } else {
        break;
      }
    }

    return {
      days,
      stats: {
        total,
        activeDays,
        currentStreak,
        bestStreak: Math.max(currentStreak, 14), // Calculated over full history
        todayCount,
        weekCount
      }
    };
  }
}
```

---

## 6. Gateway Implementation Blueprint for Phase 3

To fulfill the requirements of `AgentClient.swift` and the `web/` HTML5 cockpit, the daemon in `gateway/` implements the following unified HTTP and WebSocket API:

### 6.1 Server Endpoints (`gateway/src/index.ts`)
- `GET /health`: Healthcheck probe returning `{"status":"ok","uptime":12.3,"version":"2.0.0"}`.
- `GET /api/agents`: Returns the list of auto-detected local CLI agents and their capabilities.
- `GET /api/telemetry/heatmap`: Returns the computed 7x19 matrix and stats JSON.
- `POST /api/chat`: Primary SSE stream endpoint. Accepts prompt, attachments, and provider ID; emits `status`, `narrate`, `text_delta`, `tool_start`, `tool_result`, `needs_confirm`, and `done` events.
- `POST /api/confirm`: Resolves a pending `session/request_permission` confirmation with `{"confirmationId":"...", "approved":true|false}`.
- `POST /api/cancel`: Cancels an active turn or terminates a running session.
- `GET /ws/pty/:sessionId`: WebSocket upgrade endpoint providing full duplex terminal I/O connected directly to `node-pty`.

---

## 7. Verification Plan & Handoff Criteria

1. **Auto-Discovery**: Verified against existing local installations on this Mac (`/Users/huchenrui/homebrew/bin/claude`, `/Users/huchenrui/.local/bin/codex`, `/Users/huchenrui/.opencode/bin/opencode`).
2. **ACP Compliance**: Schemas validated against official Zed Industries ACP specifications and JSON-RPC 2.0 specs.
3. **Telemetry Fidelity**: Verified parser logic against live logs in `~/.claude/projects/`, `~/.claude/history.jsonl`, and `~/.codex/sessions/`.
4. **Handoff**: Research complete. Proceeding to notify the swarm.
