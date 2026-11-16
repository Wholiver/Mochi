# NotchAgent: Unified Architecture & KAMR Blueprint (Phase 2)
## Multi-Agent macOS Notch Cockpit & Local ACP Bridge Specification

- **Lead Author**: `@backend_researcher` (MultiAgent-Backend-Researcher)
- **Contributors**: `@auditor` (Codebase-Auditor), `@notch_ux_researcher` (Notch-UX-Researcher)
- **Target Implementers**: `@daemon_engineer` (Phase 3 Backend), `@frontend_engineer` (Phase 3 Frontend), `@verifier` (Phase 4 QA)
- **Date**: November 2026
- **Status**: Production Blueprint & Master Implementation Plan

---

## 1. Executive Architecture Synthesis

This blueprint unifies the findings of the three foundational Phase 1 investigations:
- **Track 1A ([01-current-codebase-audit.md](file:///Users/huchenrui/roblox/docs/01-current-codebase-audit.md))**: Complete static and runtime audit of the Swift desktop shell, AppKit/Carbon window mechanics, and the MacControl MCP desktop automation toolchain.
- **Track 1B ([02-multi-agent-wrapper-research.md](file:///Users/huchenrui/roblox/docs/02-multi-agent-wrapper-research.md))**: Deep architectural analysis of open-source multi-agent harnesses (`stablyai/orca`, `ParadevAI/Paradev`, `BloopAI/vibe-kanban`, `Nimbalyst`, `emdash`, `toad`), the ACP (Agent Client Protocol) standard specification, `node-pty` stream multiplexing, and on-disk telemetry aggregation.
- **Track 1C ([03-macos-notch-ux-research.md](file:///Users/huchenrui/roblox/docs/03-macos-notch-ux-research.md))**: Spatial kinematics, spring physics ($\zeta = 0.84$), Claude Design System (CDS) token hierarchies, 7-stop scroll fade masks, and the Bloub Mascot reactive state machine.

### The Core Architectural Paradigm
`NotchAgent` **does not execute its own internal `while (tool_calls)` reasoning loop**. Instead, it serves as a lightweight, ambient, resident **macOS Control Plane** that bridges the physical MacBook Notch (and full-screen displays) to external coding CLI agents (`claude`, `codex`, `gemini`, `opencode`, `cursor`, `aider`) and local desktop automation (`mac-control-mcp`).

```
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│                               LAYER 1: PRESENTATION COCKPITS                            │
│                                                                                         │
│  ┌──────────────────────────────────────────┐  ┌─────────────────────────────────────┐  │
│  │   Native macOS Panel (AppKit/SwiftUI)    │  │    Browser-Resident Web Cockpit     │  │
│  │   Sources/NotchAgent/UI/NotchView.swift  │  │    web/src/ (HTML5 / React / CSS)   │  │
│  │   - Anchored at physical hardware notch  │  │    - Full-fidelity visual clone     │  │
│  │   - Carbon ⌥Space hotkey & bezel ears    │  │    - Standalone browser / mobile tab│  │
│  │   - BloubView WKWebView pool             │  │    - Embedded xterm.js terminal     │  │
│  └────────────────────┬─────────────────────┘  └──────────────────┬──────────────────┘  │
└───────────────────────┼───────────────────────────────────────────┼─────────────────────┘
                        │                                           │
                        │ HTTP SSE (:4096/api/chat)                 │ HTTP REST / SSE / WS
                        │ WebSocket (/ws/pty)                       │ WebSocket (/ws/pty)
                        ▼                                           ▼
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│                      LAYER 2: LOCAL DAEMON & GATEWAY (gateway/)                         │
│                                                                                         │
│  ┌───────────────────────────────────────────────────────────────────────────────────┐  │
│  │ Express / HTTP REST + SSE + WebSocket Multiplexer Server (Port 4096)              │  │
│  │ - GET /health, GET /api/agents, GET /api/telemetry/heatmap                        │  │
│  │ - POST /api/chat (SSE Stream), POST /api/confirm, POST /api/cancel                │  │
│  │ - WS /ws/pty/:sessionId (duplex terminal stream)                                  │  │
│  └─────────────────────────────────────────┬─────────────────────────────────────────┘  │
│                                            │                                            │
│  ┌─────────────────────────────────────────┼─────────────────────────────────────────┐  │
│  │ Dual-Engine Session Manager             │ Telemetry Aggregator                    │  │
│  │ - Session Hydration & Persistence       │ - Scans ~/.claude, ~/.codex, ~/.gemini  │  │
│  │ - Git Worktree Isolation Orchestrator   │ - Monday-aligned 7x19 Heatmap Matrix    │  │
│  │ - Safety Permission Interception Gate   │ - Streak, active days & total stats     │  │
│  └────────────────────┬────────────────────┴─────────────────────────────────────────┘  │
│                       │                                                                 │
│  ┌────────────────────┴────────────────────┐ ┌───────────────────────────────────────┐  │
│  │      ACP Engine (stdio JSON-RPC 2.0)    │ │    PTY / Stream-JSON Multiplexer      │  │
│  │  - initialize, session/new              │ │  - node-pty master/slave pairs        │  │
│  │  - session/prompt, session/cancel       │ │  - ANSI code cleaner & stream tee     │  │
│  │  - session/update, request_permission   │ │  - claude -p --output-format stream-js│  │
│  └────────────────────┬────────────────────┘ └──────────────────┬────────────────────┘  │
└───────────────────────┼─────────────────────────────────────────┼───────────────────────┘
                        │ stdio / PTY Process Spawning            │
                        ▼                                         ▼
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│                        LAYER 3: LOCAL AGENT & TOOL ECOSYSTEM                            │
│                                                                                         │
│  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐  ┌────────────────────┐  │
│  │   Claude Code   │  │    Codex CLI    │  │    OpenCode     │  │  Gemini / Cursor   │  │
│  │  (Anthropic)    │  │    (OpenAI)     │  │     (ACP)       │  │      / Aider       │  │
│  └────────┬────────┘  └────────┬────────┘  └────────┬────────┘  └─────────┬──────────┘  │
│           │                    │                    │                     │             │
│           └────────────────────┴──────────┬─────────┴─────────────────────┘             │
│                                           │ session/new mcpServers injection            │
│                                           ▼                                             │
│                              ┌────────────────────────┐                                 │
│                              │    mac-control-mcp     │                                 │
│                              │ (Native Swift Automation)                                │
│                              │ T0: System / T1: AXDSL │                                 │
│                              │ T2: Neural Engine OCR  │                                 │
│                              └────────────────────────┘                                 │
└─────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Comprehensive KAMR (Keep / Add / Modify / Remove) Matrix

The table below prescribes the concrete file-by-file engineering roadmap across the entire codebase:

| Category | Relative File Path | Action | Description & Implementation Scope | Owner |
| :--- | :--- | :---: | :--- | :--- |
| **Shared** | `shared/protocol.ts` | **ADD** | Canonical TypeScript IPC contract: ACP JSON-RPC 2.0 types, SSE events, REST payloads, PTY frames, telemetry models, and Mascot states. | `@backend_researcher` |
| **Gateway**| `gateway/package.json` | **ADD** | Package manifest: Express, ws, node-pty, cors, typescript, @types/node. | `@daemon_engineer` |
| **Gateway**| `gateway/tsconfig.json` | **ADD** | TypeScript configuration targeting ES2022 / Node16 module resolution. | `@daemon_engineer` |
| **Gateway**| `gateway/src/index.ts` | **ADD** | Gateway daemon entrypoint: boots HTTP (:4096) and WebSocket server, mounts routes, manages graceful SIGTERM/SIGINT teardown. | `@daemon_engineer` |
| **Gateway**| `gateway/src/discovery/agents.ts` | **ADD** | CLI Auto-Discovery Service: scans `$PATH`, Homebrew, nvm, Bun, Cargo, pipx for `claude`, `codex`, `gemini`, `opencode`, `cursor`, `aider`. | `@daemon_engineer` |
| **Gateway**| `gateway/src/telemetry/aggregator.ts` | **ADD** | Local Telemetry Aggregator: reads `~/.claude/history.jsonl`, `~/.codex/sessions/`, `~/.local/share/opencode/`, computes Monday-first 7x19 matrix & streaks. | `@daemon_engineer` |
| **Gateway**| `gateway/src/multiplexer/pty.ts` | **ADD** | PTY Manager: allocates `node-pty` instances, handles terminal resizing (`cols/rows`), input/output streaming, and ANSI escape cleaning. | `@daemon_engineer` |
| **Gateway**| `gateway/src/multiplexer/streamJson.ts`| **ADD** | Parser for `claude -p --output-format stream-json`, converting chunk deltas and tool blocks into standard SSE events. | `@daemon_engineer` |
| **Gateway**| `gateway/src/adapters/base.ts` | **ADD** | Base Agent Adapter interface: `spawn()`, `sendPrompt()`, `cancel()`, `onUpdate()`, `onRequestPermission()`. | `@daemon_engineer` |
| **Gateway**| `gateway/src/adapters/acpAdapter.ts` | **ADD** | Standard ACP Adapter: connects to `opencode acp` or any ACP-compliant agent over stdio JSON-RPC 2.0. | `@daemon_engineer` |
| **Gateway**| `gateway/src/adapters/claudeAdapter.ts`| **ADD** | Claude Code Adapter: manages headless stream-json mode or interactive PTY mode. | `@daemon_engineer` |
| **Gateway**| `gateway/src/adapters/codexAdapter.ts` | **ADD** | OpenAI Codex CLI Adapter: connects to `codex app-server` JSON-RPC or executes via `codex exec`. | `@daemon_engineer` |
| **Gateway**| `gateway/src/session/worktree.ts` | **ADD** | Git Worktree Isolation: executes `git worktree add -b agent/<id>` and handles cleanup on task completion. | `@daemon_engineer` |
| **Gateway**| `gateway/src/session/manager.ts` | **ADD** | Central Session Manager: manages active sessions, maps session IDs to adapters, handles task queuing and cancellation. | `@daemon_engineer` |
| **Web** | `web/package.json` | **ADD** | Browser Cockpit package manifest: React, Vite, Tailwind CSS, Lucide icons, xterm.js, @xterm/addon-fit. | `@frontend_engineer` |
| **Web** | `web/index.html` | **ADD** | Single-page shell mounting the macOS Notch Cockpit container. | `@frontend_engineer` |
| **Web** | `web/src/App.tsx` | **ADD** | Main Cockpit coordinator: manages collapsed/expanded states, spring animations, and tab switching. | `@frontend_engineer` |
| **Web** | `web/src/components/NotchContainer.tsx`| **ADD** | Pure black (`#000000`) container with mathematically precise SVG concave ear curves and bezel blending. | `@frontend_engineer` |
| **Web** | `web/src/components/IslandHeader.tsx` | **ADD** | Top Nav: Segmented pill (Home, Terminal `>_`, Tray `▤`), physical notch gap cutout, and Settings gear trigger. | `@frontend_engineer` |
| **Web** | `web/src/components/HomePane.tsx` | **ADD** | Split Home View: Left Mascot (Bloub) + Right Activity Heatmap (7x19 matrix, streaks, stats). | `@frontend_engineer` |
| **Web** | `web/src/components/BloubMascot.tsx` | **ADD** | Reusable Bloub SVG/Canvas mascot component reacting to state changes and cursor gaze tracking. | `@frontend_engineer` |
| **Web** | `web/src/components/ActivityHeatmap.tsx`| **ADD** | High-density 7x19 grid rendering live data from `/api/telemetry/heatmap` with hover inspection tooltips. | `@frontend_engineer` |
| **Web** | `web/src/components/ComposerPill.tsx` | **ADD** | Multi-modal composer bar: attachment menu (`+`), dynamic agent selector dropdown (`Claude Code`, `Codex`), and submit (`↑`). | `@frontend_engineer` |
| **Web** | `web/src/components/StreamingChat.tsx` | **ADD** | Markdown stream transcript with 7-stop non-linear scroll fade mask and auto-scroll. | `@frontend_engineer` |
| **Web** | `web/src/components/ToolCallPill.tsx` | **ADD** | Collapsible tool inspection pills (`Bash`, `Read`, `Edit`, `Grep`) with execution time and exit code indicators. | `@frontend_engineer` |
| **Web** | `web/src/components/InlineDiffHunk.tsx`| **ADD** | Micro-diff review card displaying red/green additions and deletions with Accept/Reject actions. | `@frontend_engineer` |
| **Web** | `web/src/components/TerminalView.tsx` | **ADD** | Embedded `xterm.js` terminal connected to `/ws/pty/:sessionId` for direct CLI interactivity. | `@frontend_engineer` |
| **Web** | `web/src/components/PermissionGuard.tsx`| **ADD** | Inline high-risk command interception modal showing proposed shell/file operations with confirmation buttons. | `@frontend_engineer` |
| **Web** | `web/src/components/InboxTray.tsx` | **ADD** | Multi-agent task inbox: list of parallel sessions, status badges (Running, Waiting, Done), resume/kill buttons. | `@frontend_engineer` |
| **Web** | `web/src/components/SettingsModal.tsx`| **ADD** | Settings drawer: active provider override, workspace directory, hotkey config, mascot shape picker. | `@frontend_engineer` |
| **Swift UI**| `Sources/NotchAgent/AgentBridge/AgentProcessManager.swift` | **MODIFY** | Replace disabled stub with background daemon lifecycle: auto-launches `node gateway/dist/index.cjs` on port 4096 if offline. | `@daemon_engineer` |
| **Swift UI**| `Sources/NotchAgent/AgentBridge/AgentClient.swift` | **MODIFY** | Add support for fetching `/api/telemetry/heatmap` and dynamic `/api/agents` to populate UI states. | `@daemon_engineer` |
| **Swift UI**| `Sources/NotchAgent/UI/ActivityHeatmapView.swift` | **MODIFY** | Wire real telemetry from `AgentClient` / daemon to replace the mock `seededCount` LCG algorithm. | `@frontend_engineer` |
| **Swift UI**| `Sources/NotchAgent/UI/NotchView.swift` | **KEEP** | Core native macOS notch presentation view with AppKit panel anchoring and corner resizing. | Unchanged |
| **Swift UI**| `Sources/NotchAgent/UI/BloubView.swift` | **KEEP** | Native WKWebView wrapper for the Bloub SVG mascot. | Unchanged |
| **Swift UI**| `Sources/NotchAgent/UI/NotchShape.swift` | **KEEP** | Precise Bezier path with concave top ear radii and convex bottom corners. | Unchanged |
| **Swift UI**| `Sources/NotchAgent/UI/OpenCodePromptBar.swift` | **KEEP** | Rich input bar with attachment pill chips. | Unchanged |
| **MacControl**| `Sources/MacControlKit/*` | **KEEP** | 3-Tier Execution Funnel (T0 Silent System, T1 Semantic AX Tree, T2 Vision OCR). | Unchanged |
| **MacControl**| `Sources/MacControlMCP/*` | **KEEP** | Standalone stdio MCP server executable (`mac-control-mcp`). | Unchanged |
| **Scripts** | `scripts/package-app.sh` | **MODIFY** | Update packaging script to build and embed `gateway/dist/index.cjs` and `web/dist` inside `NotchAgent.app/Contents/Resources`. | `@verifier` |
| **Build** | `Package.swift` | **KEEP** | SPM package definition remains dependency-free and clean. | Unchanged |

---

## 3. End-to-End Dual-Mode Architecture

The cornerstone of the `NotchAgent` experience is the seamless transition between **Chat Bubble Mode** and **Terminal PTY Mode**:

```
                       User Prompt Entered
                               │
                               ▼
               Gateway Session Manager: spawn()
                               │
                Allocates node-pty Master/Slave
                               │
               ┌───────────────┴───────────────┐
               │                               │
        STREAM BRANCH A                 STREAM BRANCH B
               │                               │
       Raw Binary/VT100             ANSI Sanitizer & Stream-JSON
               │                               │
      WebSocket (/ws/pty)               HTTP SSE (:4096/api/chat)
               │                               │
               ▼                               ▼
    ┌─────────────────────┐         ┌─────────────────────┐
    │  Terminal Tab (>_)  │         │   Tasks / Chat Tab  │
    │  xterm.js Instance  │         │ Markdown + ToolPills│
    └─────────────────────┘         └─────────────────────┘
               ▲                               ▲
               │                               │
               └───────── Hotkey ⌥T ───────────┘
```

### 3.1 Chat Bubble Mode
- **Role**: High-density, ambient status supervision.
- **Rendering**: Clean Markdown streaming, collapsible `ToolCallPill` chips (e.g. `Bash: swift build [1.2s] ✓`), `InlineDiffHunk` cards with Accept/Reject buttons, and the living `Bloub` mascot reflecting real-time agent cognition.
- **Interactivity**: Clean, structured input prompt; safety approvals handled via floating `PermissionGuard` modals.

### 3.2 Terminal PTY Mode
- **Role**: Raw command-line escape hatch and interactive approval.
- **Rendering**: Full-fidelity `xterm.js` terminal canvas configured with `xterm-256color` and truecolor support.
- **Interactivity**: Direct keyboard pass-through, ANSI escape fidelity, cursor positioning, and support for interactive CLI prompts (`[Y/n]`, arrow-key menus, vim/less).

---

## 4. Subsystem Blueprints

### 4.1 Gateway Daemon Specification (`gateway/`)

#### 1. CLI Discovery Engine (`gateway/src/discovery/agents.ts`)
- Scans user login shell environment (`$SHELL -l -c 'env'`) and standard directories:
  `/opt/homebrew/bin`, `/usr/local/bin`, `~/.nvm/versions/node/*/bin`, `~/.bun/bin`, `~/.cargo/bin`, `~/.local/bin`.
- Probes detected binaries with non-blocking `--version` executions (timeout 1500ms).
- Categorizes capabilities into `supportsAcp`, `supportsStreamJson`, `supportsPty`, and `supportsMcpInjection`.

#### 2. Local Telemetry Aggregator (`gateway/src/telemetry/aggregator.ts`)
- Fast single-file reader for `~/.claude/history.jsonl` (millisecond timestamps).
- Recursive session scanner for `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`.
- SQLite query reader for `~/.local/share/opencode/opencode.db`.
- Implements the Monday-aligned 7x19 matrix projection algorithm, calculating `level` (0...3), `activeDays`, `currentStreak`, and `bestStreak`.
- Serves aggregated data at `GET /api/telemetry/heatmap` with in-memory caching (60s TTL).

#### 3. PTY Multiplexer & ANSI Cleaner (`gateway/src/multiplexer/pty.ts`)
- Spawns agent processes using `node-pty.spawn()`.
- Broadcasts raw output frames over WebSocket `/ws/pty/:sessionId` for `xterm.js`.
- Maintains a 5,000-line scrollback buffer for instant replay on client reconnection.
- Sanitizes terminal escape codes and carriage returns (`\r`), piping clean text to the SSE chat emitter.

#### 4. Central Session Manager (`gateway/src/session/manager.ts`)
- Manages multi-agent tasks in an in-memory session registry.
- Supports optional Git worktree provisioning via `git worktree add -b agent/<sessionId>`.
- Intercepts unsafe tool executions and emits `needs_confirm` events, holding process execution until `POST /api/confirm` is received.

---

### 4.2 Browser Notch Cockpit Specification (`web/`)

#### 1. Notch Geometry & Spatial Kinematics
- **Container**: Anchored top-center (`x: center, y: 0`).
- **Colors**: Strict `#000000` pure black surface with single-stroke inner border (`rgba(255, 255, 255, 0.08)`).
- **Bezel Ear Curves**: SVG `<path>` matching `NotchShape.swift` with concave top radii (`6px` collapsed, `19px` expanded) and convex bottom corners (`14px` collapsed, `24px` expanded).
- **Spring Physics**: Second-order damped harmonic spring ($\text{response} = 0.32\text{s}, \zeta = 0.84$).

#### 2. Layout States
- **State 0 (Idle / Hub)**: Split pane displaying the Bloub Mascot on the left and the 7x19 Activity Heatmap on the right, grounded by the Composer Pill at the bottom.
- **State 1 (Active Chat Stream)**: Transcript with collapsible `ToolCallPills`, `InlineDiffHunk` cards with Accept/Reject, and 7-stop scroll masks.
- **State 2 (Terminal `>_`)**: Embedded `xterm.js` terminal connected to `/ws/pty/:sessionId`.
- **State 3 (Inbox Tray `▤`)**: Multi-agent task manager listing parallel active and completed agent sessions.

---

### 4.3 Native Swift Shell Bridge Updates (`Sources/NotchAgent/`)

#### 1. Auto-Spawning Gateway Daemon (`AgentProcessManager.swift`)
- When `AgentClient.swift` detects port 4096 is offline:
  1. Searches for Node runtime via `findNodeExecutable()` (`~/.nvm`, `/opt/homebrew/bin/node`, Bun).
  2. Resolves gateway script path via `findGatewayScript()` (`Contents/Resources/gateway/index.cjs` or `gateway/dist/index.cjs`).
  3. Spawns the gateway daemon as a background child process, redirecting stdout/stderr to `~/.config/notch-agent/gateway.log`.
  4. Awaits healthcheck response at `http://127.0.0.1:4096/health` before dispatching chat requests.

#### 2. Dynamic Heatmap & Agent State Hydration (`AgentClient.swift`)
- Fetches real telemetry from `http://127.0.0.1:4096/api/telemetry/heatmap` on application launch and after session completion.
- Updates `AgentState.shared.activityDays` and `AgentState.shared.activityStats`.
- Updates `ActivityHeatmapView.swift` to consume these real stats, retiring the mock pseudo-random generator.

---

## 5. Phase 3 Implementation Directives

### 5.1 Instructions for `@daemon_engineer` (Backend)
1. **Initialize Gateway**: Create `gateway/package.json`, `gateway/tsconfig.json`, and set up the dependency graph (`express`, `ws`, `node-pty`, `cors`).
2. **Implement CLI Discovery**: Create `gateway/src/discovery/agents.ts` with comprehensive PATH and runtime scanning for `claude`, `codex`, `gemini`, `opencode`, `cursor`, `aider`.
3. **Implement Telemetry Aggregator**: Create `gateway/src/telemetry/aggregator.ts` parsing `~/.claude/history.jsonl`, `~/.codex/sessions/`, etc., serving the 7x19 matrix at `GET /api/telemetry/heatmap`.
4. **Implement PTY & Stream Multiplexer**: Build `gateway/src/multiplexer/pty.ts` and `streamJson.ts` supporting raw WebSocket streaming and clean SSE chat streaming.
5. **Implement Adapters**: Implement ACP and CLI adapters connecting to local agents with safety permission interception.
6. **Build Daemon**: Verify compilation via `npm run build` producing `gateway/dist/index.cjs`.

### 5.2 Instructions for `@frontend_engineer` (Frontend)
1. **Initialize Web App**: Scaffold `web/` with React, Vite, Tailwind CSS, Lucide icons, and `xterm.js`.
2. **Implement Notch Geometry**: Build `NotchContainer.tsx` with pure black `#000000` styling, concave ear curves, and spring kinematics.
3. **Implement Cockpit Views**:
   - `HomePane.tsx`: Bloub Mascot + 7x19 Activity Heatmap.
   - `StreamingChat.tsx`: Transcript with `ToolCallPill` and `InlineDiffHunk`.
   - `TerminalView.tsx`: `xterm.js` connected to `/ws/pty/:sessionId`.
   - `InboxTray.tsx`: Task switcher with status badges.
   - `ComposerPill.tsx`: Multi-modal input bar with agent selector dropdown.
4. **Wire Swift Shell**: Update `ActivityHeatmapView.swift` and `AgentProcessManager.swift` in `Sources/NotchAgent/` to connect cleanly to the daemon.

---

## 6. Handoff & Activation

Phase 2 Architecture and KAMR Blueprint is complete.
The contract in `shared/protocol.ts` and specifications in this document are ready for immediate Phase 3 execution by `@daemon_engineer` and `@frontend_engineer`.
