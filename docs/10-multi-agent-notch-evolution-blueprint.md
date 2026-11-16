# NotchAgent 2.0: Multi-Agent macOS Notch Cockpit Evolution Blueprint (Phase 2)
## Autonomous Synthesis, Architectural Decisions, and KAMR Implementation Roadmap

- **Coordinator**: `@coordinator` (Swarm Coordinator)
- **Contributors**: `@arch-worker` (Perspective 1), `@render-worker` (Perspective 2), `@composer-worker` (Perspective 3), `@notch-worker` (Perspective 4)
- **Reference Reports**:
  - `docs/06-perspective-1-multi-agent-architecture.md`
  - `docs/07-perspective-2-agent-output-rendering.md`
  - `docs/08-perspective-3-composer-and-settings.md`
  - `docs/09-perspective-4-macos-notch-ergonomics.md`
- **Date**: November 2026
- **Status**: Approved Master Architectural Blueprint & Implementation Specification

---

## 1. Codebase Current Status Diagnosis & Gap Analysis

Following the deep investigations conducted across all four perspectives and static inspection of the current repository, we have audited the existing code across `web/`, `gateway/`, and `shared/`:

### 1.1 Existing Strengths (What We Have Done Right)
1. **Visual Bezel & Spatial Container (`web/src/components/NotchContainer.tsx`, `IslandHeader.tsx`)**:
   - The SVG Bézier concave ear curves (`r_top: 19px, r_bottom: 24px`) accurately replicate MacBook hardware camera housings.
   - The top navigation segmented control (`[⌂ 主页]`, `[>_ 终端]`, `[▤ 托盘]`) with physical notch cutout (`140px`) and docked mascot conforms to macOS ergonomics.
2. **Living Mascot Physics (`web/src/components/BloubMascot.tsx`, `bloub-engine.ts`)**:
   - 64-vertex radial squircle physics deformer with harmonic resonance and real-time cursor gaze tracking is already in place.
3. **Local Bridge Foundation (`gateway/`)**:
   - Express REST + SSE stream + WebSocket PTY server on port 4096.
   - CLI auto-discovery scanning system paths and package managers.
   - 7x19 Monday-aligned activity heatmap aggregator scanning `~/.claude`, `~/.codex`, and `~/.local/share/opencode`.
   - Master/slave `node-pty` terminal multiplexing for `xterm.js`.

### 1.2 Critical Gaps & Architectural Deficiencies (What Must Be Overhauled)
1. **Render Layer Was Naive Text Appending**:
   - In `StreamingChat.tsx`, messages were rendered simply as `<div className="whitespace-pre-wrap">{msg.content}</div>`.
   - **Missing**: True Markdown parsing (headings, lists, bold/italics, tables), syntax-highlighted code fences with copy buttons, collapsible thinking accordions with elapsed duration, structured tool call cards for file reads, command execution, and grep searches.
   - **Missing**: Micro-diff hunks with syntax highlighting and interactive `[Apply]` / `[Discard]` actions, stdout/stderr auto-folding, and human-in-the-loop permission gates.
2. **Composer Was Bare-Bones**:
   - In `ComposerPill.tsx`, there was only a plain textarea, a file attachment button, an agent selector dropdown, and an arrow button.
   - **Missing**: Execution mode toggle (`Plan` vs `Act`), reasoning effort / thinking budget selector (`Low` / `Medium` / `High`), workspace git branch / worktree isolation indicator, `@file` / `@git` / `@terminal` context reference popover, `/command` slash menu, real-time token/status meters, and prompt history navigation.
3. **Settings Center Was Minimalist**:
   - In `SettingsModal.tsx`, only basic provider, path, and mascot shape selections existed.
   - **Missing**: Multi-agent Engine Manager (binary path overrides, live version detection, auth state verification for `claude`, `codex`, `opencode`, and custom CLI flags like `--dangerously-skip-permissions` / `--verbose`).
   - **Missing**: ACP / MCP server catalog, 3-tier security sandbox rules (Auto-read vs Ask on bash vs YOLO mode, command pattern blocklists), and environment variable overrides (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, etc.).
4. **Backend CLI Execution Hardening**:
   - The bridge needed robust fallback for machines where certain agents are installed in user directories (`/Users/huchenrui/homebrew/bin/claude`, `/Users/huchenrui/.local/bin/codex`, `/Users/huchenrui/.opencode/bin/opencode`), handling non-zero exits gracefully, streaming token-by-token deltas, and emitting structured tool start/result events.

---

## 2. Autonomous Converged Architecture Decisions

Based on the open-source benchmarks (`stablyai/orca`, `Paradev`, `getpaseo/paseo`, `emdash`, `toad`, `Zed ACP`, `Boring Notch`, `Alcove`), we converge on the following production designs:

### 2.1 Backend Bridge Architecture (`gateway/`)
```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                              NotchAgent Gateway (:4096)                                │
│                                                                                        │
│  [REST API]                [SSE Stream Engine]                 [PTY WebSocket Hub]     │
│  GET /health               POST /api/chat                      WS /ws/pty/:sessionId   │
│  GET /api/agents           - Tokens (text_delta)               - node-pty master/slave │
│  GET /api/telemetry        - Thinking (narrate)                - xterm.js duplex pipe  │
│  POST /api/settings        - Tool Calls (tool_start/result)    - ANSI strip / resize   │
│  POST /api/confirm         - Micro-Diffs (diff_hunk)                                   │
│  POST /api/cancel          - Security Gates (needs_confirm)                            │
└────────────────────────────┬───────────────────────────────────┬───────────────────────┘
                             │                                   │
     ┌───────────────────────┴───────────────────────────────────┴───────────────────────┐
     │                             Session & Protocol Manager                            │
     │  - Ephemeral Git Worktree isolation (`git worktree add -b agent/<id>`)            │
     │  - Dual-Engine Adapter: ACP (JSON-RPC stdio) ⇄ Stream-JSON (`claude -p`) ⇄ PTY   │
     │  - Local Telemetry Harvester (~/.claude/history.jsonl, ~/.codex, opencode)        │
     └───────────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Dialogue & Model Output Rendering Architecture (`web/src/components/StreamingChat.tsx`)
```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                      High-Fidelity Agent Output Rendering Engine                       │
│                                                                                        │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ ▾ 思考过程 (Thought for 3.2s) - Collapsible Accordion                            │  │
│  │   "Analyzing package.json dependencies and current route handler..."             │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ Markdown Text Body (Rich typography, inline code, bold, list, links)             │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ Code Fence [typescript] - Line Numbers, Syntax Highlight, [Copy] [Open]          │  │
│  │   export const authHandler = async (req: Request) => { ... }                     │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ ▾ Tool Execution Card: Bash `git status --porcelain` (Passed in 28ms)            │  │
│  │   Folded output: M src/auth.ts                                                   │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ Micro-Diff Card: src/auth.ts (+4, -2)                                            │  │
│  │   @@ -12,2 +12,4 @@                                                              │  │
│  │   - return jwt.verify(token);                                                    │  │
│  │   + return jwt.verify(token, secretKey);                                         │  │
│  │   Actions: [✓ 应用改动] [✗ 放弃]                                                 │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ ⚠️ 安全授权确认卡片 (Needs Confirmation): `rm -rf /tmp/cache`                    │  │
│  │   [允许本次] [始终允许] [拒绝]                                                   │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### 2.3 Composer & Settings Architecture (`web/src/components/ComposerPill.tsx`, `SettingsModal.tsx`)
1. **Composer Micro-Control Strip**:
   - **Mode Switch**: `⚡ 执行 (Act)` vs `📋 规划 (Plan)`
   - **Reasoning Effort**: `💭 思考: 中 (Med)` (Low / Med / High / None)
   - **Worktree Indicator**: `🌿 Worktree 隔离` (Auto git worktree branch)
   - **Context Mention Trigger (`@`)**: Popover with `@file`, `@git`, `@terminal`, `@symbol`
   - **Slash Command Trigger (`/`)**: `/clear`, `/diff`, `/test`, `/plan`, `/compact`
   - **Prompt History Navigation**: Up/Down arrow recall
2. **Settings Modal Tabs**:
   - **Tab 1: 引擎与 CLI 管理 (Engines)**: Lists discovered agents (`Claude Code`, `Codex CLI`, `OpenCode`), allows binary path customization, displays version and auth state (`已授权` / `未登录`), and custom CLI arguments.
   - **Tab 2: 协议与扩展 (ACP / MCP)**: Configures ACP stdio servers and local MCP tools (like `mac-control-mcp`).
   - **Tab 3: 安全与权限 (Security)**: Three-tier sandbox preset (`标准 (询问高危)`, `宽松 (仅执行)`, `只读 (禁止修改)`), command pattern blocklist.
   - **Tab 4: 环境与密钥 (Environment)**: Manage API keys and env overrides (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`).
   - **Tab 5: 刘海与界面 (Appearance)**: Mascot shape, theme, hotkey, scroll fade.

---

## 3. Keep / Add / Modify / Remove (KAMR) Matrix

| Category | File Path | Action | Description |
| :--- | :--- | :---: | :--- |
| **Protocol** | `shared/protocol.ts` | **MODIFY** | Add extended Composer config, ExecutionMode, ThinkingEffort, AgentEngineConfig, and ToolCallBlock schemas. |
| **Gateway** | `gateway/src/discovery/agents.ts` | **MODIFY** | Scan specific local paths (`/Users/huchenrui/homebrew/bin`, `~/.local/bin`, `~/.opencode/bin`) and probe live versions and auth states. |
| **Gateway** | `gateway/src/adapters/claudeAdapter.ts` | **MODIFY** | Enrich stream-json transformer to handle partial messages, structured diff blocks, and robust exit status. |
| **Gateway** | `gateway/src/session/manager.ts` | **MODIFY** | Pass execution mode (`plan` vs `act`) and reasoning budget into adapter prompts. |
| **Web** | `web/src/components/StreamingChat.tsx` | **MODIFY** | Complete overhaul: Markdown parser, syntax-highlighted code fences with copy buttons, thinking accordion, structured tool call cards with duration and output collapse, and inline micro-diffs. |
| **Web** | `web/src/components/ComposerPill.tsx` | **MODIFY** | Complete overhaul: Plan/Act mode toggle, Thinking effort selector, `@` context mentions, `/` slash menu, token/queue gauge, and prompt history navigation. |
| **Web** | `web/src/components/SettingsModal.tsx` | **MODIFY** | Complete overhaul: 5-tab settings drawer (Engines, ACP/MCP, Security, Env, Appearance) with real CLI probing and configuration persistence. |
| **Web** | `web/src/components/ToolCallPill.tsx` | **MODIFY** | Support micro-cards with stdout toggle, line numbers, status spinners, and execution latency. |
| **Web** | `web/src/components/InlineDiffHunk.tsx`| **MODIFY** | Enhance with unified diff line-by-line syntax coloring, addition/deletion badges, and keyboard shortcuts (`⌘Y`/`Esc`). |
| **Web** | `web/src/App.tsx` | **MODIFY** | Bind execution modes, thinking budgets, context popovers, and settings synchronization to active session. |
| **Docs** | `docs/10-multi-agent-notch-evolution-blueprint.md` | **ADD** | This comprehensive blueprint document. |
| **Docs** | `docs/11-final-implementation-report.md` | **ADD** | Final build, verification, and QA report. |

---

## 4. Phase 3 Implementation Steps & Verification Plan

1. **Step 1: Upgrade Shared Protocol (`shared/protocol.ts`)**:
   - Define `ExecutionMode ('act' | 'plan')`, `ThinkingEffort ('none' | 'low' | 'med' | 'high')`, `ContextMention`, `EngineSettings`, and expanded SSE event payloads.
2. **Step 2: Upgrade Gateway Discovery & Adapters (`gateway/`)**:
   - Update `agents.ts` with explicit detection of `/Users/huchenrui/homebrew/bin/claude`, `/Users/huchenrui/.local/bin/codex`, and `/Users/huchenrui/.opencode/bin/opencode`.
   - Update `claudeAdapter.ts`, `codexAdapter.ts`, and `session/manager.ts`.
3. **Step 3: Overhaul Frontend Rendering & Components (`web/`)**:
   - Implement high-fidelity Markdown and code block rendering in `StreamingChat.tsx`.
   - Rebuild `ComposerPill.tsx` with high-frequency mode toggles, thinking effort, context menu (`@`), and slash commands (`/`).
   - Rebuild `SettingsModal.tsx` with multi-tab configuration for engines, security, ACP/MCP, and environment variables.
   - Enhance `InlineDiffHunk.tsx` and `ToolCallPill.tsx`.
4. **Step 4: Build, Typecheck & Verification**:
   - Run `npm run build` in `gateway/` and `web/`.
   - Start gateway daemon and verify endpoints (`/health`, `/api/agents`, `/api/telemetry/heatmap`, `/api/chat`).
   - Compile final verification summary in `docs/11-final-implementation-report.md`.
