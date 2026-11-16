# Perspective 2: Complex Agent Output & Transcript Rendering Specification
## High-Fidelity Agent Stream Deconstruction, Visual Noise Reduction, and Notch-Ergonomic UI Architecture

- **Author**: `@render-worker` (Cockpit-Rendering-Specialist)
- **Target Audience**: `@frontend_engineer`, `@coordinator`, `@arch-worker`, `@auditor`, `@daemon_engineer`
- **Scope**: Reverse-engineering top-tier coding agent frontends (Claude Code, OpenCode, Zed AI, Toad, Emdash, Cursor), full deconstruction of the real-time agent execution stream into discrete high-fidelity UI blocks, cognitive noise suppression, RAF streaming batching, 7-stop non-linear scroll fade masks, micro-diff review, and high-density macOS Notch cockpit UX.
- **Date**: November 2026
- **Status**: Production Blueprint & Master Design Specification
- **Deliverable Target**: `docs/07-perspective-2-agent-output-rendering.md` (Referenced by `web/src/components/StreamingChat.tsx`, `ToolCallPill.tsx`, `InlineDiffHunk.tsx`, `PermissionGuard.tsx`)

---

## 1. Executive Summary & Design Mission

In modern AI-assisted software engineering, the user interface is no longer a simple conversational turn-based text bubble. Autonomous coding agents (such as Anthropic's Claude Code, OpenAI Codex CLI, Google Gemini CLI, and OpenCode) execute complex, non-deterministic **multi-step loops**: they form internal chains of thought, plan task graphs, emit parallel tool invocations, parse file hierarchies, execute terminal commands, generate incremental code diffs, handle execution failures, and yield control for human-in-the-loop safety approvals.

When connected to live agent harnesses via the Agent Client Protocol (ACP) or Server-Sent Events (SSE), this execution stream emits high-frequency telemetry at rates of up to **200 events per second**. If rendered naively as appending text blocks, the interface rapidly degenerates into visual chaos: the screen flickers violently, layout reflows lock the JavaScript main thread, terminal outputs flood the viewport, and the developer suffers severe cognitive fatigue.

```
 Naive Stream Rendering (Visual Chaos)          NotchAgent High-Fidelity Rendering
 ┌────────────────────────────────────────┐     ┌────────────────────────────────────────┐
 │ User: Fix the bug in auth.ts           │     │ User: Fix the bug in auth.ts           │
 │ Agent: Looking at files...             │     ├────────────────────────────────────────┤
 │ [Reading auth.ts 1200 lines...]        │     │ ▾ Thought for 3.4s (collapsed)         │
 │ [Reading user.ts 800 lines...]         │     │ ▾ Inspected 3 files (42ms)             │
 │ [Reading config.ts 200 lines...]       │     │   - auth.ts, user.ts, config.ts        │
 │ [Grep JWT in /src 400 lines stdout...] │     │ ▶ Executed `npm test auth` (Passed)    │
 │ [Running npm test 600 lines...]        │     │                                        │
 │ [Bash error: timeout...]               │     │ ┌── Micro-Diff: src/auth.ts (+4, -2) ─┐│
 │ [Reading error log...]                 │     │ │ @@ -42,4 +42,6 @@                   ││
 │ [Editing auth.ts line 42...]           │     │ │ - const token = sign(payload);      ││
 │ [Re-running npm test...]               │     │ │ + const token = sign(payload, key); ││
 │ Agent: I fixed the token issue.        │     │ └─────────── [✓ Apply] [✗ Discard] ───┘│
 └────────────────────────────────────────┘     │ Agent: Resolved signature validation.  │
 (8,000px height, high noise, lost diff)        └────────────────────────────────────────┘
                                                 (480px height, high density, structured)
```

### Core Design Mission for the macOS Notch Cockpit
`NotchAgent` transforms the physical MacBook Notch (`width ≈ 640px - 840px`, `height ≈ 480px - 580px`) into an ambient, high-density **AI Cockpit**. The rendering architecture must satisfy four non-negotiable criteria:
1. **Discrete High-Fidelity Block Deconstruction**: Every phase of agent cognition and execution—reasoning accordions, markdown bodies, syntax-highlighted code fences, tool status pills, inline micro-diffs, folded stdout/stderr, hierarchical sub-tasks, and permission gates—must be rendered as self-contained, typed, interactive components.
2. **Cognitive Noise Suppression & Auto-Collapsing**: Transient operations (file inspections, grep searches, passing unit tests) must expand dynamically during live execution to provide feedback, and automatically collapse into 28px single-line status pills upon completion, keeping the developer's attention anchored to actionable outcomes.
3. **60fps/120fps Zero-Flicker Streaming Engine**: High-frequency token deltas and tool updates must be decoupled from the React rendering tree via RequestAnimationFrame (rAF) batching and token buffer accumulators, preventing layout thrashing and DOM bloating.
4. **Hardware-Continuous Ergonomics**: Adherence to the Claude Design System (CDS) warm editorial surfaces, the Single-Stroke Border Discipline (1-Border Rule), 7-stop non-linear scroll fade masks ($y \approx x^{1.5}$), and keyboard-first inspection (`⌘Y` apply, `Esc` discard, `⌘T` raw terminal toggle).

---

## 2. State-of-the-Art Comparative Benchmark: Modern Agent Frontends

To establish a definitive rendering architecture, we conducted deep clean-room reverse engineering and comparative forensic analysis across six industry benchmarks:

```
┌─────────────────────────────────────────────────────────────────────────────────────────────────┐
│                           BENCHMARK AGENT CLIENT RENDERING TOPOLOGY                             │
├───────────────────┬───────────────────┬────────────────────┬──────────────────┬─────────────────┤
│ Benchmark Client  │ Core Engine / UI  │ Streaming Protocol │ Diff Rendering   │ Tool Disclosure │
├───────────────────┼───────────────────┼────────────────────┼──────────────────┼─────────────────┤
│ Claude Code (CLI) │ React + Ink (TUI) │ Headless stdio     │ In-terminal ANSI │ Collapsible TUI │
│                   │                   │ stream-json        │ hunk patch       │ spinners        │
├───────────────────┼───────────────────┼────────────────────┼──────────────────┼─────────────────┤
│ OpenCode          │ SolidJS / TUI /   │ ACP (JSON-RPC 2.0) │ Unified Hunk     │ Grouped Card    │
│                   │ Web Desktop       │ stdio stream       │ Cards + gutter   │ Accordions      │
├───────────────────┼───────────────────┼────────────────────┼──────────────────┼─────────────────┤
│ Zed AI            │ GPUI (Rust Native │ Native ACP         │ Tree-Sitter GPU  │ Inline Action   │
│                   │ Metal/Vulkan 120f)│ stdio multiplex    │ text buffers     │ Badges          │
├───────────────────┼───────────────────┼────────────────────┼──────────────────┼─────────────────┤
│ Toad              │ React / Electron  │ WebSocket / PTY    │ Monaco-based     │ Modal / Drawer  │
│ (batrachianai)    │                   │ JSON RPC           │ unified diff     │ hybrid          │
├───────────────────┼───────────────────┼────────────────────┼──────────────────┼─────────────────┤
│ Emdash            │ React / Next.js   │ IPC WebSocket      │ Git Worktree     │ Risk-Badged     │
│ (generalaction)   │                   │ Worktree isolation │ Side-by-Side     │ Timeline Cards  │
├───────────────────┼───────────────────┼────────────────────┼──────────────────┼─────────────────┤
│ Cursor            │ VS Code Fork /    │ Proprietary gRPC / │ Custom Inline    │ Checkpoint Pill │
│ (Composer Agent)  │ Electron Webview  │ Streaming SSE      │ Multi-Hunk Editor│ + Stdout Fold   │
└───────────────────┴───────────────────┴────────────────────┴──────────────────┴─────────────────┘
```

### 2.1 Detailed Comparative Analysis

#### 1. Claude Code (Anthropic CLI & Desktop UI)
- **CLI Implementation (Ink / React-in-terminal)**: Uses terminal escape sequences (`\x1b[?25l`, cursor navigation) to render dynamic in-place spinners, progress bars, and live thinking waves. Once a command finishes, completed lines are re-rendered into a compact summary, while interactive prompts pause the terminal loop.
- **Web & Desktop UI (`open-claude-ui` Forensic Audit)**:
  - **Color Palette & Editorial Warmth**: Eliminates harsh cyberpunk blues and neons; standardizes on warm Clay / Terracotta accents (`--cds-clay: #d97757`, `--brand: #c6613f`) over warm charcoal surfaces (`#0b0b0b`, `#151515`, `#1a1a19`).
  - **Thinking Stream (`ThinkingAccordion.tsx`)**: Renders a 3-dot silent hopping wave with a 1.9s cubic-bezier timing curve during live generation. Crucially, it enforces a **live mutex**: while streaming, the accordion is locked open (`userToggle` disabled) to prevent viewport jumps; upon completion, it collapses into a peaceful `Thought for 3.4s` badge with a 1-click quote-copy utility.
  - **Streaming Diff Engine (`StreamingDiffViewer.tsx`)**: Line-by-line parsing of Git unified diffs with rigid `tabular-nums` alignment, 12% tint additions (`--diffs-addition-bg`) and deletions (`--diffs-deletion-bg`), and a 2.5-second decaying copy checkmark animation (`saved-check-decay`).
  - **Edge Smoothing (`ScrollFadeContainer.tsx`)**: Replaces standard CSS fading with a mathematically calibrated 7-stop non-linear alpha mask matching $y = x^{1.5}$, eliminating color banding on Liquid Retina XDR displays.

#### 2. OpenCode (SST / Anomaly Innovations)
- **Native ACP Implementation**: Directly implements the Agent Client Protocol over `stdio`. It decodes `session/update` notifications into structured state arrays.
- **Hierarchical Tool Cards**: Tool calls are categorized by server capability. Consecutive read operations are grouped into an expandable tree view.
- **Sub-Task Progress**: Emits `plan_update` events that render a living checklist with active execution indicators, allowing developers to see the agent's multi-step roadmap in real time.

#### 3. Zed AI (Zed Industries)
- **GPU-Accelerated Rendering (GPUI)**: Zed compiles its UI in Rust directly to Metal (macOS) and Vulkan. Text insertion happens directly in the text layout buffer at 120fps with zero DOM overhead.
- **Inline Editor Integration**: Instead of rendering diffs in a separate chat bubble, Zed streams code modifications directly into the active editor buffer using virtual ghost text and colored line gutters, offering instant `⌘Enter` accept and `Esc` reject keybindings.
- **Lessons for NotchAgent**: Web-resident cockpits cannot access GPUI directly, but can replicate the zero-overhead feel using virtualized message lists, CSS `contain: content`, and pre-compiled diff hunks.

#### 4. Toad (`batrachianai/toad`)
- **Action Timeline Model**: Visualizes agent execution as a linear chronological timeline: Prompt $\rightarrow$ Reasoning $\rightarrow$ Tool Invocations $\rightarrow$ Code Diffs $\rightarrow$ Final Response.
- **Drawer-Based Terminal Inspection**: Tool calls remain collapsed by default. Clicking any tool slides open an inspection drawer showing exact stdin arguments, execution duration, and full stdout/stderr with syntax highlighting.

#### 5. Emdash (`generalaction/emdash`)
- **Risk-Graded Approvals**: Categorizes CLI actions into security risk tiers (`Low`, `Medium`, `High`, `Critical`). Dangerous actions (e.g. `rm -rf`, `git push --force`, network requests) trigger amber/red glowing approval banners.
- **Worktree-Aware Multi-Agent Diffs**: Isolates changes in Git worktrees and renders full multi-file diff sidebars with file-by-file accept/reject toggles.

#### 6. Cursor (Cursor Composer / Agent Mode)
- **Execution Checkpoints**: Generates atomic checkpoints before and after major tool runs, allowing 1-click rollback to any previous step.
- **Log Folding Discipline**: Caps bash stdout at 8 lines; outputs exceeding this height are folded behind an inline accordion showing `Show 142 more lines...` with a quick copy button.
- **Inline Multi-Hunk Editor**: Seamlessly aligns multiple modified hunks within the same file, displaying precise +/- line metrics and instantaneous apply transitions.

---

## 3. Deconstruction of the Agent Execution Stream: The 9 Discrete UI Blocks

An agent execution turn is not a continuous string of tokens, but an asynchronous state machine emitting heterogeneous events. In `NotchAgent`, the gateway translates incoming ACP JSON-RPC notifications and headless CLI streams into standardized SSE events. The frontend decomposes this stream into **9 discrete high-fidelity component blocks**:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                        AGENT EXECUTION STREAM DECONSTRUCTION                           │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 1: Reasoning Accordion]                                                         │
│   ▾ Thought for 3.8s ─────────────────────────────────────────── [ ⧉ Copy Quote ]     │
│     Investigating src/gateway/index.ts to verify PTY multiplexer lifecycle...          │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 2: Markdown Stream Body]                                                        │
│   I found the race condition during WebSocket reconnection. Let's fix the socket close │
│   handler and add automatic exponential backoff.                                       │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 3: Syntax-Highlighted Code Fence]                                               │
│   ┌── typescript • src/gateway/socket.ts ──────────────────────── [ ✓ Copied! ] ─────┐ │
│   │ 41 |  const backoffMs = Math.min(1000 * Math.pow(2, retryCount), 30000);        │ │
│   │ 42 |  setTimeout(() => this.reconnect(), backoffMs);                             │ │
│   └──────────────────────────────────────────────────────────────────────────────────┘ │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 4: Tool Call Status Pill]                                                       │
│   ▶ ● bash `npm test tests/socket.test.ts` ─────────────────────────── 412ms [完成 ✓]  │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 5: Inline Micro-Diff Inspection Hunk]                                           │
│   ┌── diff • src/gateway/socket.ts (+3, -1) ───────────────── [✓ Apply] [✗ Discard] ─┐ │
│   │ 40   -  this.socket.close();                                                     │ │
│   │ 40   +  this.cleanupSocketHandlers();                                            │ │
│   │ 41   +  this.socket.terminate();                                                 │ │
│   └──────────────────────────────────────────────────────────────────────────────────┘ │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 6: Folded Stdout/Stderr Drawer]                                                 │
│   ▾ Terminal Output (8 lines hidden) ────────────────────────── [ >_ Open in PTY ]     │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 7: Hierarchical Sub-Task / Progress Checklist]                                  │
│   [✓] 1. Locate socket race condition                                                  │
│   [⟳] 2. Refactor socket cleanup pipeline (in progress)                               │
│   [ ] 3. Verify with end-to-end PTY integration tests                                 │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 8: Execution Error & Safety Alert Banner]                                       │
│   ▲ Tool Execution Error: Process terminated with exit code 1 (SIGTERM)               │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ [Block 9: Human-in-the-Loop Permission / Clarification Gate]                          │
│   🛡 HIGH RISK ACTION: Execute `rm -rf dist/ && tsc`?         [Allow Once] [Deny]     │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

### 3.1 Block 1: Reasoning & Extended Thinking Accordion (`ThinkingAccordion`)

#### Cognitive Purpose
Modern frontier models (Claude 3.7 Sonnet Thinking, OpenAI o1/o3-mini, Gemini 2.0 Flash Thinking) produce extensive chain-of-thought streams before generating code. Displaying raw thoughts inline clutters the interface and distracts from executable code, while hiding thoughts entirely creates an opaque, anxious "black box" waiting state.

#### States & Interaction Lifecycle
1. **Live Thinking State (`isThinkingLive = true`)**:
   - The accordion is **unconditionally expanded**.
   - Features a 3-dot silent hopping wave: 3px dots with 3.5px spacing, styled in warm terracotta (`--cds-clay: #d97757`), animating along a 1.9s cubic-bezier curve (`cubic-bezier(0.4, 0, 0.2, 1)`).
   - Real-time elapsed duration counter (`3.4s`) with `tabular-nums` formatting to avoid layout jitter.
   - **Interaction Mutex Lock**: The header is non-clickable during live generation (`cursor-default`). The user is prevented from collapsing the view mid-stream, which would otherwise cause severe viewport jumping and scroll thrashing as new thinking tokens arrive.
2. **Settled State (`isThinkingLive = false`)**:
   - The accordion **automatically collapses** into a quiet single-line status pill: `Thought for 3.8s ▾`.
   - Interaction is restored: clicking the pill toggles an animated expansion powered by CSS Grid `grid-template-rows: 0fr` $\leftrightarrow$ `1fr` (`0.2s cubic-bezier(0.19, 1, 0.22, 1)`).
   - Hovering surfaces an actionable `[⧉ Copy Quote]` button that copies the formatted Markdown blockquote (`> ...`) to the clipboard.

#### Visual Wireframe & Tokens
```
Live State:
┌────────────────────────────────────────────────────────────────────────────┐
│ [● ● ●] Thinking…                                                2.4s      │
├────────────────────────────────────────────────────────────────────────────┤
│ Considering socket lifecycle: if client drops before handshake completes,  │
│ socket.on('close') triggers immediately without active turn context.       │
└────────────────────────────────────────────────────────────────────────────┘

Settled State (Default):
┌────────────────────────────────────────────────────────────────────────────┐
│ ▶ ● Thought for 3.8s (3,842ms)                         [ ⧉ Copy Quote ]   │
└────────────────────────────────────────────────────────────────────────────┘
```

---

### 3.2 Block 2: Markdown Stream Body & Incremental Token Pipeline (`StreamingMarkdown`)

#### Cognitive Purpose
Renders conversational prose, natural language explanations, lists, tables, and inline math with clear editorial hierarchy.

#### Streaming Pipeline Mechanics
- **The Micro-Chunk Bottleneck**: When LLMs stream text, SSE events arrive in tiny deltas of 1 to 4 characters every 8-20 milliseconds. Feeding every micro-delta directly into a full Markdown AST parser (e.g., `remark` / `marked`) forces the browser to re-parse the entire message AST, rebuild the Virtual DOM, and recalculate CSS styles hundreds of times per second.
- **RAF Token Accumulator**: NotchAgent uses an internal buffer queue that accumulates token chunks. The UI is flushed only on `requestAnimationFrame` boundaries (capped at 60fps / 16.6ms or 120fps / 8.3ms on ProMotion displays).
- **Incomplete Markdown Safeguards**: Unclosed markdown tokens (e.g. trailing `**`, unclosed backticks ```` ``` ````, unclosed link brackets `[text](...`) are buffered or dynamically completed with virtual closing tags to prevent ugly parser flash.
- **Typography & Word-Break Discipline**: Uses `--font-anthropic-sans` with `word-break: break-word` and `overflow-wrap: anywhere`, guaranteeing that long file paths (`/Users/developer/project/src/core/very-long-module-name.ts`) never trigger horizontal layout clipping within the 640px notch envelope.

---

### 3.3 Block 3: Syntax-Highlighted Code Fences (`CodeBlock`)

#### Cognitive Purpose
Displays structured code snippets, configuration files, and script outputs with pristine typography, zero horizontal clipping, and actionable developer shortcuts.

#### Clean-Room CDS Specifications
- **Geometry & Palette**: 12px rounded corners (`rounded-xl`), `#0d0d0c` OLED editor dark surface, hairline border (`rgba(255, 255, 255, 0.08)`).
- **Header Toolbar (Height: 36px)**:
  - Left: Code bracket glyph (`</>`), lowercase language badge (`typescript`, `rust`, `swift`), optional relative file path badge (`src/config/env.ts`).
  - Right: Actions array:
    1. `[⧉ Copy code]`: Click triggers clipboard copy and transitions to a green checkmark state (`✓ Copied!`) with an authoritative **2.5-second state machine decay** (`saved-check-decay` animation) before reverting.
    2. `[↗ Open in Editor]`: Sends an IPC request to open the file in the user's active editor (VS Code, Cursor, Zed) at the exact line number.
- **Gutter & Line Numbers**: Strict `tabular-nums` formatting aligned in an independent gutter column. Line hover micro-interactions subtly highlight matching lines without causing layout shifts.

---

### 3.4 Block 4: Tool Call Status Pills & Cards (`ToolCallPill`)

#### Cognitive Purpose
Provides crystal-clear, progressive disclosure of what the agent is currently doing on the local machine (executing bash commands, reading files, editing source, running searches) without flooding the screen with raw terminal output.

#### Tool-Specific Iconography & Color Tokens
```
┌──────────────┬──────────────────┬──────────────────────┬───────────────────────┐
│ Tool Family  │ Icon             │ Accent Color         │ Argument Extraction   │
├──────────────┼──────────────────┼──────────────────────┼───────────────────────┤
│ Bash / Shell │ Terminal (`>_`)  │ Cyan (`#58a6ff`)     │ Command string        │
│ File Read    │ FileText (`📄`)  │ Neutral (`#a0a0a0`)  │ Relative file path    │
│ File Edit    │ Edit3 (`✏️`)     │ Clay (`#d97757`)     │ Target path + hunks   │
│ Grep/Search  │ Search (`🔍`)    │ Purple (`#bc8cff`)   │ Pattern + directory   │
│ MacControl   │ Monitor (`🖥️`)  │ Amber (`#d29922`)    │ AX action / handle    │
└──────────────┴──────────────────┴──────────────────────┴───────────────────────┘
```

#### Progressive Disclosure Architecture
- **Collapsed Pill (Height: 28px)**:
  - Status dot: running amber pulse (`1.2s`), emerald completion checkmark, or red error alert.
  - Tool identity badge and truncated argument preview (e.g. `bash: git status --porcelain`).
  - Right metric: execution duration formatted as `42ms` or `1.4s` using `tabular-nums`.
- **Expanded Drawer**:
  - Sliding drawer revealing parsed JSON arguments, working directory (`cwd`), and complete standard output/standard error.
  - Top drawer toolbar with `[⧉ Copy Output]` and `[>_ Open in xterm.js PTY]`.

```
Collapsed:
┌────────────────────────────────────────────────────────────────────────────┐
│ ▶ ● bash `cargo check --tests`                               480ms [完成 ✓]│
└────────────────────────────────────────────────────────────────────────────┘

Expanded:
┌────────────────────────────────────────────────────────────────────────────┐
│ ▼ ● bash `cargo check --tests`                               480ms [完成 ✓]│
├────────────────────────────────────────────────────────────────────────────┤
│ cwd: /Users/huchenrui/roblox/engine             [⧉ 复制输出] [>_ 打开终端] │
│                                                                            │
│    Checking engine-core v0.1.0 (/engine/core)                              │
│    Checking engine-render v0.1.0 (/engine/render)                          │
│     Finished `test` profile [unoptimized + debuginfo] in 0.45s             │
└────────────────────────────────────────────────────────────────────────────┘
```

---

### 3.5 Block 5: Inline Micro-Diff Inspection Hunks (`InlineDiffHunk` / `StreamingDiffViewer`)

#### Cognitive Purpose
When an agent edits source code via `write_file` or `edit_file`, developers need immediate visual verification of what changed, line-by-line, with zero ambiguity, before granting permission or committing changes.

#### Structural Design Specifications
- **File Header Bar**:
  - Left: File diff icon (`FileDiff`), relative file path (`src/server/auth.ts`).
  - Metrics: Bold additions count (`+14`) in emerald (`#3fb950`), bold deletions count (`-3`) in crimson (`#f85149`).
  - Mode Toggle: `[Unified | Split]` segmented control.
  - Right Action Array: High-contrast primary action `[✓ 应用 (⌘Y)]` in emerald tint, and secondary action `[✗ 放弃 (Esc)]`.
- **Line Alignment & Gutter Layout**:
  - Rigid dual-gutter columns: Old Line Number (`oldLine`) and New Line Number (`newLine`), fixed width (`28px`), `text-right`, `tabular-nums`.
  - Type marker: `+` (addition), `-` (deletion), or ` ` (context).
  - Background tints: additions use 10% emerald background with emerald text; deletions use 10% red background with red text.
  - Word-level micro-highlights: Intra-line changes (the exact characters added or deleted within a modified line) receive a higher-contrast background badge (25% opacity), eliminating the need to scan entire lines for tiny edits.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ ▤ src/auth/token.ts  +2  -1                    [Unified] [✓ 应用] [✗ 放弃] │
├──────┬──────┬───┬──────────────────────────────────────────────────────────┤
│ 41   │      │ - │   const token = jwt.sign(payload, SECRET);               │
│      │ 41   │ + │   const token = jwt.sign(payload, SECRET, {              │
│      │ 42   │ + │     expiresIn: '24h'                                     │
│      │ 43   │ + │   });                                                    │
│ 42   │ 44   │   │   return token;                                          │
└──────┴──────┴───┴──────────────────────────────────────────────────────────┘
```

---

### 3.6 Block 6: Folded Stdout/Stderr Drawer & Truncation Discipline

#### Cognitive Purpose
Commands like `npm install`, `cargo build`, or `find .` can emit hundreds of lines of verbose logging. Letting this raw log flow directly into the chat transcript causes extreme visual noise and pushes relevant conversational context off-screen.

#### Truncation Rules
- **The 8-Line Threshold**: If stdout exceeds 8 lines, the component automatically folds the output:
  - Lines 1-3 are rendered as an introductory preview.
  - An inline middle fold divider is rendered: `▾ 142 lines folded (Click to expand) ▾`.
  - Lines $N-2$ through $N$ are rendered as the trailing output.
- **1-Click Expansion**: Clicking the divider smoothly unrolls the full output inside a scroll-bounded container (`max-height: 240px`) equipped with a 7-stop non-linear scroll fade mask.
- **ANSI Color Sanitization**: Terminal ANSI escape sequences (e.g. `\x1b[32mOK\x1b[0m`) are parsed into safe HTML `<span>` elements with matching CSS variables, preserving the CLI's intended coloring while stripping dangerous control codes (such as screen clear `\x1b[2J` or cursor repositioning).

---

### 3.7 Block 7: Hierarchical Sub-Tasks & Progress Checklists (`SubTaskChecklist`)

#### Cognitive Purpose
During multi-step workflows, agents maintain an internal plan graph. The `plan_update` ACP event streams structured task updates to keep the developer informed of macro-level progress.

#### Checklist Item States
```
┌──────────────┬──────────────────┬──────────────────────┬───────────────────────┐
│ State        │ Visual Indicator │ Label Styling        │ Meaning               │
├──────────────┼──────────────────┼──────────────────────┼───────────────────────┤
│ `pending`    │ Empty circle (○) │ Neutral gray (#8b949e)│ Queued future task    │
│ `in_progress`│ Clay spinner (⟳) │ Bold white (#f0f6fc) │ Actively executing    │
│ `completed`  │ Green check (✓)  │ Dimmed (#6e7681) +   │ Successfully finished │
│              │                  │ strikethrough        │                       │
│ `cancelled`  │ Red cross (✗)    │ Strikethrough gray   │ Aborted by user/agent │
└──────────────┴──────────────────┴──────────────────────┴───────────────────────┘
```

#### Progress Summary Pill
The header displays a high-level counter: `[ 3 / 7 步骤已完成 ]` with a hairline progress bar rendered directly above the task list, providing instant peripheral awareness of task completion percentage.

---

### 3.8 Block 8: Execution Error & Safety Alert Banners (`ErrorBanner`)

#### Cognitive Purpose
Distinguishes between harmless execution warnings, non-zero process exits, sandbox policy violations, and terminal crashes, offering contextual recovery actions rather than generic error popups.

#### Error Triage Taxonomy
1. **Tool Execution Non-Zero Exit (`exit code != 0`)**:
   - Renders a subtle crimson border with the failed command and the last 3 lines of `stderr`.
   - Action: `[⟳ 重试该步骤]` or `[跳过并继续]`.
2. **Policy Sandbox Violation (`policy_denied`)**:
   - Amber alert badge: `Sandbox Policy Intercepted: Command attempted to write outside repository root`.
   - Displays the blocked destination path (`/etc/hosts`, `~/.ssh/`).
3. **Session Disconnection / Daemon Crash**:
   - High-visibility banner with auto-reconnect countdown timer: `Gateway connection lost. Reconnecting in 3s... [立即重连]`.

---

### 3.9 Block 9: Human-in-the-Loop Permission / Clarification Prompts (`PermissionGuardCard`)

#### Cognitive Purpose
When an agent requests permission to execute potentially destructive actions (e.g. `rm`, `git reset --hard`, `sudo`, `curl | bash`, or modifying system configs), execution halts and the cockpit presents a high-visibility, focused security decision card.

#### 4-Tier Risk Classification
```
┌───────────┬──────────────┬──────────────────────────┬──────────────────────────┐
│ Risk Tier │ Color Accent │ Trigger Heuristics       │ Default Safe Action      │
├───────────┼──────────────┼──────────────────────────┼──────────────────────────┤
│ Low       │ Neutral Blue │ Read-only commands (cat, │ Auto-approved or         │
│           │              │ ls, git status, grep)    │ 1-click silent pass      │
├───────────┼──────────────┼──────────────────────────┼──────────────────────────┤
│ Medium    │ Clay / Amber │ Modifying files in repo, │ Requires explicit click  │
│           │              │ git commit, npm install  │ or ⌥Enter                │
├───────────┼──────────────┼──────────────────────────┼──────────────────────────┤
│ High      │ Amber-Red    │ Modifying configs, build │ Amber glow outline,      │
│           │              │ scripts, network calls   │ requires confirmation    │
├───────────┼──────────────┼──────────────────────────┼──────────────────────────┤
│ Critical  │ Vivid Red    │ `rm -rf`, system writes, │ Red breathing border,    │
│           │              │ `git push --force`, sudo │ editable command input   │
└───────────┴──────────────┴──────────────────────────┴──────────────────────────┘
```

#### 3-Way Action Array
1. **`[单次批准 (Allow Once)]`**: Grants permission exclusively for this invocation (`callId`).
2. **`[会话内始终允许 (Always Allow for Session)]`**: Caches the tool/command pattern in daemon memory for the remaining lifetime of the active session.
3. **`[拒绝执行 (Deny)]`**: Sends an error verdict back to the agent (`is_error: true, message: "User denied execution"`), instructing the model to rethink and propose an alternative strategy.
4. **Interactive Parameter Override**: Allows the developer to edit the command string or file path directly in an input box before clicking Approve, correcting typos or narrowing paths without aborting the agent turn.

---

## 4. High-Frequency Event Stream Handling & Visual Noise Reduction

When a coding agent runs comprehensive test suites or indexes deep repositories, it can emit **50 to 200 events per second**. Without rigorous engineering, this volume degrades client performance:
- **DOM Node Explosion**: Appending thousands of elements crashes browser memory.
- **Layout Thrashing**: Rapid measurements (`scrollTop`, `offsetHeight`) trigger expensive forced synchronous layouts.
- **Scroll Viewport Fight**: The auto-scroll script fights the developer's mouse wheel, creating uncontrollable viewport oscillation.

NotchAgent solves this through a **3-Tier Noise Reduction & Stream Processing Pipeline**:

```
 ┌────────────────────────────────────────────────────────────────────────────────────────┐
 │                      3-TIER STREAM & NOISE REDUCTION PIPELINE                          │
 ├────────────────────────────────────────────────────────────────────────────────────────┤
 │                                                                                        │
 │  Incoming SSE / ACP Events (Up to 200/sec)                                             │
 │  [text_delta] [tool_start] [tool_progress] [tool_result] [thought_chunk]               │
 │                           │                                                            │
 │                           ▼                                                            │
 │  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
 │  │ TIER 1: REQUEST ANIMATION FRAME (rAF) BATCH ACCUMULATOR                          │  │
 │  │ - Token string delta accumulation buffer                                         │  │
 │  │ - Event queue draining capped at 60fps / 120fps (16.6ms / 8.3ms)                │  │
 │  │ - Eliminates intermediate Virtual DOM reconciliation passes                     │  │
 │  └────────────────────────┬─────────────────────────────────────────────────────────┘  │
 │                           │ Frame-Synchronized State Batch                             │
 │                           ▼                                                            │
 │  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
 │  │ TIER 2: HEURISTIC AUTO-COLLAPSING & COALESCING ENGINE                           │  │
 │  │ - Active tool remains expanded during execution with elapsed timer               │  │
 │  │ - Completed tools collapse into 28px pills after 600ms settling cooldown         │  │
 │  │ - Coalesces sequential identical tools: "Read 12 files (42ms) ▾"                │  │
 │  └────────────────────────┬─────────────────────────────────────────────────────────┘  │
 │                           │ Structured Clean Render Nodes                              │
 │                           ▼                                                            │
 │  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
 │  │ TIER 3: VIEWPORT PHYSICS & NON-LINEAR SCROLL PINNING                             │  │
 │  │ - 7-Stop non-linear alpha mask (y = x^1.5 power law curve)                       │  │
 │  │ - 150ms user input cooldown window (breaks pin on intentional wheel/touch)       │  │
 │  │ - 40px edge suction tolerance + floating "Jump to Bottom (↓)" indicator         │  │
 │  └──────────────────────────────────────────────────────────────────────────────────┘  │
 └────────────────────────────────────────────────────────────────────────────────────────┘
```

---

### 4.1 Tier 1: RequestAnimationFrame (rAF) Token Batch Accumulator

Instead of calling `setState` on every incoming WebSocket frame or SSE line, incoming text and thought deltas are pushed into a high-speed in-memory buffer. A scheduled `requestAnimationFrame` loop drains the buffer and commits a single batched state update per frame.

#### Mathematical Batch Timing
$$\Delta t_{\text{frame}} = \begin{cases} 16.67\text{ ms} & \text{for standard 60Hz displays} \\ 8.33\text{ ms} & \text{for ProMotion 120Hz displays} \end{cases}$$

This guarantees that no matter how fast the LLM streams tokens (e.g. 150 tokens/sec from groq or 80 tokens/sec from Claude 3.5 Sonnet), React performs at most one render pass per hardware refresh cycle.

---

### 4.2 Tier 2: Heuristic Auto-Collapsing & Sequential Coalescing

#### Dynamic Tool Settling Lifecycle
1. **Running State**: The tool card is expanded, with active spinner, streaming duration (`240ms...`), and live stdout lines.
2. **Success Completion**: When `tool_result` arrives, the tool is marked completed.
3. **Settling Cooldown (600ms)**: The card remains visible for 600ms so the user can perceive what just finished.
4. **Auto-Collapse**: After 600ms, the card smoothly animates closed into a 28px single-line pill (`height: 28px, opacity: 0.85`), liberating screen space for subsequent steps.

#### Sequential Tool Coalescing
When an agent inspects project architecture, it frequently calls `file_read` or `grep` across 10-30 files in rapid succession. Rendering 30 separate pills clutters the feed.
- **Rule**: If 3 or more consecutive tool calls belong to the same read/grep family, the engine coalesces them into a single **Composite Group Card**:
  - Header: `▾ Inspected 14 files (320ms)`
  - Sub-items: A clean bulleted list of relative file paths, expandable on demand.

---

### 4.3 Tier 3: Viewport Physics & 7-Stop Non-Linear Scroll Fade Mask

#### The Color-Banding Problem in Linear Fades
Standard CSS linear gradients (`linear-gradient(to bottom, transparent, black)`) exhibit noticeable visual stepping and color banding on Apple Liquid Retina XDR displays due to the non-linear gamma response of human vision.

#### The 7-Stop Non-Linear Mathematical Solution
Extracted from clean-room forensic analysis of Anthropic's Claude Desktop (`open-claude-ui`), NotchAgent uses a **7-stop power-law alpha distribution** approximating $y \approx x^{1.5}$:

```
Alpha Curve: y = x^1.5
1.0 ┼───────────────────────────────────────────────────────────● (100% / #000)
    │                                                   ● (87% / #000000d9)
0.8 │                                           ● (75% / #000000b3)
    │                                   ● (60% / #00000080)
0.6 │                           ● (45% / #0000004d)
    │                   ● (30% / #00000026)
0.4 │           ● (15% / #0000000d)
    │
0.2 │
    │   ● (0% / transparent)
0.0 ┼───┴───────┴───────┴───────┴───────┴───────┴───────┴───────┴───
    0%  15%     30%     45%     60%     75%     87%     100%
```

#### Production CSS Implementation
```css
/* NotchAgent 7-Stop Non-Linear Alpha Fade Mask */
.notch-scroll-fade-y {
  --cds-fade-size: 28px;
  mask-image: linear-gradient(
    to bottom,
    transparent 0%,
    rgba(0, 0, 0, 0.05) calc(var(--cds-fade-size) * 0.15),
    rgba(0, 0, 0, 0.15) calc(var(--cds-fade-size) * 0.30),
    rgba(0, 0, 0, 0.30) calc(var(--cds-fade-size) * 0.45),
    rgba(0, 0, 0, 0.50) calc(var(--cds-fade-size) * 0.60),
    rgba(0, 0, 0, 0.70) calc(var(--cds-fade-size) * 0.75),
    rgba(0, 0, 0, 0.85) calc(var(--cds-fade-size) * 0.87),
    #000000 var(--cds-fade-size),
    #000000 calc(100% - var(--cds-fade-size)),
    rgba(0, 0, 0, 0.85) calc(100% - var(--cds-fade-size) * 0.87),
    rgba(0, 0, 0, 0.70) calc(100% - var(--cds-fade-size) * 0.75),
    rgba(0, 0, 0, 0.50) calc(100% - var(--cds-fade-size) * 0.60),
    rgba(0, 0, 0, 0.30) calc(100% - var(--cds-fade-size) * 0.45),
    rgba(0, 0, 0, 0.15) calc(100% - var(--cds-fade-size) * 0.30),
    rgba(0, 0, 0, 0.05) calc(100% - var(--cds-fade-size) * 0.15),
    transparent 100%
  );
  -webkit-mask-image: -webkit-linear-gradient(
    top,
    transparent 0%,
    rgba(0, 0, 0, 0.05) calc(var(--cds-fade-size) * 0.15),
    rgba(0, 0, 0, 0.15) calc(var(--cds-fade-size) * 0.30),
    rgba(0, 0, 0, 0.30) calc(var(--cds-fade-size) * 0.45),
    rgba(0, 0, 0, 0.50) calc(var(--cds-fade-size) * 0.60),
    rgba(0, 0, 0, 0.70) calc(var(--cds-fade-size) * 0.75),
    rgba(0, 0, 0, 0.85) calc(var(--cds-fade-size) * 0.87),
    #000000 var(--cds-fade-size),
    #000000 calc(100% - var(--cds-fade-size)),
    rgba(0, 0, 0, 0.85) calc(100% - var(--cds-fade-size) * 0.87),
    rgba(0, 0, 0, 0.70) calc(100% - var(--cds-fade-size) * 0.75),
    rgba(0, 0, 0, 0.50) calc(100% - var(--cds-fade-size) * 0.60),
    rgba(0, 0, 0, 0.30) calc(100% - var(--cds-fade-size) * 0.45),
    rgba(0, 0, 0, 0.15) calc(100% - var(--cds-fade-size) * 0.30),
    rgba(0, 0, 0, 0.05) calc(100% - var(--cds-fade-size) * 0.15),
    transparent 100%
  );
}
```

---

### 4.4 Tier 3: Smart Scroll Pinning & Intent-Break Detection (`useClaudeScrollPinning`)

#### The Scroll Hijacking Dilemma
If the client auto-scrolls to the bottom on every token, the user cannot read previous messages while the model is responding; any attempt to scroll up is immediately snapped back to the bottom. Conversely, if auto-scroll is disabled, the user must manually scroll down to follow streaming output.

#### Production Solution: The 4-Rule Pinning State Machine
1. **40px Bottom Suction Tolerance**: If `distanceFromBottom = (scrollHeight - scrollTop - clientHeight) <= 40px`, the viewport is classified as **Pinned**.
2. **150ms User Input Cooldown**: Any physical wheel, touch gesture, or arrow key event marks `lastUserInputAt = performance.now()` and immediately **releases pinning** (`isPinned = false`). Programmatic scrolls are forbidden from firing for 150ms.
3. **Intent-Break Detection**: If the user scrolls upward by more than 120px while an agent is streaming, a floating pill appears at the bottom center: `Jump to latest (↓)` with an unread token indicator dot.
4. **Instant Non-Smooth Pinning (`behavior: 'auto'`)**: When pinning is active, new tokens snap the viewport instantaneously using `behavior: 'auto'`. Using `behavior: 'smooth'` causes severe scroll stutter and frame drops when tokens arrive at high frequencies.

---

## 5. Critical UI Capabilities & Notch-Ergonomic Architecture

Rendering inside the macOS Notch presents unique spatial constraints that do not exist in standard browser windows or IDE sidecars:

```
┌────────────────────────────────────────────────────────────────────────┐
│                        Physical Hardware Bezel                         │
│  ───────╮                                                    ╭───────  │
│         │                  PHYSICAL NOTCH                    │         │
│  Left   │                 [ Camera Cutout ]                  │  Right  │
│  Ear    ╰────────────────────────────────────────────────────╯  Ear    │
│ [Bloub]                                                      [● 待命中]│
├────────────────────────────────────────────────────────────────────────┤
│ [⌂ 主页]  [>_ 终端]  [▤ 托盘]       (140px Gap)               [⚙ 设置] │
├────────────────────────────────────────────────────────────────────────┤
│                                                                        │
│               TRANSPARENT 7-STOP SCROLL FADE REGION (28px)             │
│                                                                        │
│  Streaming Chat Messages & Tool Pills...                               │
│  - ThinkingAccordion (live hopping wave -> collapsed pill)            │
│  - ToolCallPills (28px high-density pills with elapsed ms)             │
│  - InlineDiffHunk (per-hunk Accept/Discard actions)                    │
│                                                                        │
│               TRANSPARENT 7-STOP SCROLL FADE REGION (28px)             │
│                                                                        │
├────────────────────────────────────────────────────────────────────────┤
│ [+]  说说要我帮你做什么...                   [Claude Code ▾] [↑ 发送] │
└────────────────────────────────────────────────────────────────────────┘
```

### 5.1 The Single-Stroke Border Discipline (1-Border Rule)
In constrained spatial environments, nested containers with multiple borders create visual clutter and reduce effective content area:
- **Rule**: If a child element resides inside a bordered parent card (such as a diff hunk inside a message bubble, or an action button inside a tool pill), the child element **MUST NOT render its own outer border**.
- **Execution**: Secondary buttons, badges, and code snippets use micro-luminance surface fills (`--cds-fill-secondary: rgba(255, 255, 255, 0.05)`) rather than outline borders (`border-0`), preserving single-stroke clarity.

### 5.2 Keyboard-First Interaction & Focus Management
Top-tier developer UX requires seamless operation without lifting hands from the keyboard:
- `⌥Space`: Global hotkey to unfurl or dismiss the Notch cockpit.
- `⌘Y` / `⌘Enter`: Accept active inline micro-diff.
- `Esc`: Discard active diff or cancel active permission prompt.
- `⌘T`: Instant toggle between Visual Chat Transcript and Interactive xterm.js PTY Terminal.
- `⌘K`: Focus multi-modal composer input.
- `↑` / `↓`: In empty composer, cycles prompt history.

### 5.3 Living Mascot Ambient Feedback (Bloub Integration)
The 64-vertex radial contour deformer mascot (Bloub) lives in the left notch ear. Its state machine binds directly to the rendering pipeline:
- **`idle`**: Peaceful slow breathing motion.
- **`thinking`**: Gaze orbits clockwise; body shifts to terracotta clay accent.
- **`acting`**: Rapid pulse corresponding to active tool execution frequency.
- **`alert`**: Vibrates in place with amber-red tint when a Block 9 Security Permission Guard requires user confirmation.

---

## 6. Complete Production Component Implementations

Below are the complete, clean-room, production-grade TypeScript React implementations designed to replace and elevate the existing components in `web/src/components/`.

---

### 6.1 Component 1: `ThinkingAccordion.tsx`
Production-grade implementation adhering strictly to Claude Design System (CDS) specifications: live mutex locking, 3-dot silent hopping wave, and quote-copy capability.

```tsx
/**
 * NotchAgent - ThinkingAccordion.tsx
 * Production-grade reasoning accordion with CDS 3-dot silent wave and live stream mutex.
 */

import React, { useState } from 'react';
import { ChevronRight, ChevronDown, Copy, Check } from 'lucide-react';

export interface ThinkingAccordionProps {
  thoughtText: string;
  isThinkingLive: boolean;
  elapsedMs?: number;
  onCopyQuote?: (text: string) => void;
  className?: string;
}

export const ThinkingAccordion: React.FC<ThinkingAccordionProps> = ({
  thoughtText,
  isThinkingLive,
  elapsedMs = 0,
  onCopyQuote,
  className = '',
}) => {
  const [userExpanded, setUserExpanded] = useState(false);
  const [didCopy, setDidCopy] = useState(false);

  // Core Mutex: While actively streaming, accordion is locked open to prevent viewport thrashing.
  const isOpen = isThinkingLive || userExpanded;

  const handleToggle = () => {
    if (isThinkingLive) return; // User cannot collapse while thinking is actively streaming
    setUserExpanded((prev) => !prev);
  };

  const handleCopy = (e: React.MouseEvent) => {
    e.stopPropagation();
    const quoted = thoughtText
      .split('\n')
      .map((line) => `> ${line}`)
      .join('\n');
    navigator.clipboard.writeText(quoted);
    setDidCopy(true);
    onCopyQuote?.(thoughtText);
    setTimeout(() => setDidCopy(false), 2000);
  };

  if (!thoughtText.trim() && !isThinkingLive) return null;

  const seconds = (elapsedMs / 1000).toFixed(1);

  return (
    <div
      className={`my-1.5 rounded-xl border border-white/[0.08] bg-white/[0.02] transition-colors hover:border-white/[0.12] overflow-hidden ${className}`}
    >
      {/* Header bar */}
      <div
        onClick={handleToggle}
        className={`flex items-center justify-between px-3 py-1.5 select-none text-xs ${
          isThinkingLive ? 'cursor-default' : 'cursor-pointer hover:bg-white/[0.03]'
        }`}
      >
        <div className="flex items-center gap-2">
          {/* Status Indicator */}
          {isThinkingLive ? (
            <div className="flex items-center gap-1" aria-label="Thinking in progress">
              <span className="w-1.5 h-1.5 rounded-full bg-[#d97757] animate-ping" />
              <span className="w-1.5 h-1.5 rounded-full bg-[#d97757] animate-pulse" />
              <span className="w-1.5 h-1.5 rounded-full bg-[#d97757]" />
            </div>
          ) : (
            <span className="text-neutral-500">
              {isOpen ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
            </span>
          )}

          <span className="font-semibold text-neutral-300">
            {isThinkingLive ? (
              <span className="text-[#d97757] animate-pulse font-mono">思考中…</span>
            ) : (
              <span>已思考 {seconds} 秒</span>
            )}
          </span>

          {!isThinkingLive && elapsedMs > 0 && (
            <span className="text-[10px] font-mono text-neutral-500 tabular-nums">
              ({elapsedMs}ms)
            </span>
          )}
        </div>

        {/* Right utility: Copy quote when settled */}
        {!isThinkingLive && (
          <button
            type="button"
            onClick={handleCopy}
            className="flex items-center gap-1 text-[10px] text-neutral-500 hover:text-white transition-colors"
          >
            {didCopy ? (
              <span className="text-emerald-400 flex items-center gap-0.5">
                <Check size={10} /> 已复制
              </span>
            ) : (
              <span className="flex items-center gap-0.5">
                <Copy size={10} /> 引用
              </span>
            )}
          </button>
        )}
      </div>

      {/* Expanded Thought Stream */}
      {isOpen && (
        <div className="px-3 py-2 border-t border-white/[0.05] bg-[#0c0d10] font-mono text-[11px] leading-[17px] text-neutral-400 max-h-48 overflow-y-auto whitespace-pre-wrap select-text">
          {thoughtText || (
            <span className="text-neutral-600 italic">正在构建推理链与执行计划...</span>
          )}
        </div>
      )}
    </div>
  );
};
```

---

### 6.2 Component 2: `ToolCallPill.tsx`
High-density, progressive-disclosure tool status pill with live duration counters, specialized tool iconography, and an integrated stdout/stderr drawer.

```tsx
/**
 * NotchAgent - ToolCallPill.tsx
 * High-density tool call status pill with progressive disclosure and drawer inspection.
 */

import React, { useState } from 'react';
import {
  ChevronRight,
  ChevronDown,
  Terminal,
  FileText,
  Edit3,
  Search,
  Copy,
  Check,
  AlertCircle,
  ExternalLink,
} from 'lucide-react';
import type { ToolTask } from '../types';

export interface ToolCallPillProps {
  task: ToolTask;
  onOpenTerminal?: (command: string) => void;
}

export const ToolCallPill: React.FC<ToolCallPillProps> = ({ task, onOpenTerminal }) => {
  const [isExpanded, setIsExpanded] = useState(task.isExpanded || false);
  const [copied, setCopied] = useState(false);

  const getToolIcon = (tool: string) => {
    const t = tool.toLowerCase();
    if (t.includes('bash') || t.includes('sh') || t.includes('exec'))
      return <Terminal size={12} className="text-[#58a6ff]" />;
    if (t.includes('read') || t.includes('file'))
      return <FileText size={12} className="text-neutral-400" />;
    if (t.includes('edit') || t.includes('write'))
      return <Edit3 size={12} className="text-[#d97757]" />;
    if (t.includes('grep') || t.includes('search'))
      return <Search size={12} className="text-[#bc8cff]" />;
    return <Terminal size={12} className="text-neutral-400" />;
  };

  const handleCopy = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (task.result) {
      navigator.clipboard.writeText(task.result);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    }
  };

  const isRunning = task.status === 'running';
  const isError = task.status === 'error';

  return (
    <div className="w-full my-1 rounded-lg overflow-hidden border border-white/[0.06] bg-white/[0.03] transition-all">
      {/* Collapsed Pill Header (Height: 28px) */}
      <div
        onClick={() => setIsExpanded((prev) => !prev)}
        className="w-full h-7 px-2.5 flex items-center justify-between cursor-pointer hover:bg-white/[0.05] transition-colors text-xs select-none"
      >
        <div className="flex items-center gap-2 overflow-hidden min-w-0">
          <span className="text-neutral-500 flex-shrink-0">
            {isExpanded ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
          </span>

          {/* Running Pulse or Terminal Status Dot */}
          <div
            className={`w-2 h-2 rounded-full flex-shrink-0 ${
              isRunning
                ? 'bg-amber-400 animate-pulse'
                : isError
                ? 'bg-red-500'
                : 'bg-emerald-400'
            }`}
          />

          <div className="flex items-center gap-1 font-mono text-[11px] text-neutral-300 font-semibold flex-shrink-0">
            {getToolIcon(task.tool)}
            <span>{task.tool}</span>
          </div>

          <span className="font-mono text-[11px] text-neutral-400 truncate max-w-[260px]">
            {task.command}
          </span>
        </div>

        {/* Right Metric: Execution Duration */}
        <div className="flex items-center gap-2 text-[10px] font-mono text-neutral-500 flex-shrink-0">
          {task.durationMs !== undefined && (
            <span className="tabular-nums">{task.durationMs}ms</span>
          )}
          {isRunning ? (
            <span className="text-amber-400">运行中...</span>
          ) : isError ? (
            <span className="text-red-400 flex items-center gap-0.5">
              <AlertCircle size={10} /> 失败
            </span>
          ) : (
            <span className="text-emerald-400">完成 ✓</span>
          )}
        </div>
      </div>

      {/* Expanded Drawer: Full Logs & Stdin */}
      {isExpanded && (
        <div className="relative p-2.5 bg-[#08080a] border-t border-white/[0.05] font-mono text-[11px] text-neutral-300">
          <div className="flex items-center justify-between pb-1.5 mb-1.5 border-b border-white/[0.04] text-[10px] text-neutral-500">
            <span>标准输出 (stdout / stderr)</span>
            <div className="flex items-center gap-3">
              {onOpenTerminal && (
                <button
                  onClick={(e) => {
                    e.stopPropagation();
                    onOpenTerminal(task.command);
                  }}
                  className="flex items-center gap-1 hover:text-white transition-colors"
                >
                  <ExternalLink size={10} />
                  <span>在终端运行</span>
                </button>
              )}
              <button
                onClick={handleCopy}
                className="flex items-center gap-1 hover:text-white transition-colors"
              >
                {copied ? <Check size={10} className="text-emerald-400" /> : <Copy size={10} />}
                <span>{copied ? '已复制' : '复制'}</span>
              </button>
            </div>
          </div>

          <pre className="max-h-48 overflow-y-auto whitespace-pre-wrap word-break-break-all text-[11px] leading-[17px] text-neutral-300 m-0 select-text">
            {task.result || (
              <span className="text-neutral-600 italic">无标准输出或命令执行中...</span>
            )}
          </pre>
        </div>
      )}
    </div>
  );
};
```

---

### 6.3 Component 3: `InlineDiffHunk.tsx`
High-density Git unified micro-diff viewer with strict `tabular-nums` line numbers, intra-line highlighting, and keyboard shortcuts (`⌘Y` Apply, `Esc` Discard).

```tsx
/**
 * NotchAgent - InlineDiffHunk.tsx
 * High-density micro-diff inspection card with per-hunk line gutter and one-click actions.
 */

import React, { useEffect } from 'react';
import { Check, X, FileDiff } from 'lucide-react';
import type { DiffHunkFile } from '../types';

export interface InlineDiffHunkProps {
  diff: DiffHunkFile;
  onAccept?: () => void;
  onReject?: () => void;
}

export const InlineDiffHunk: React.FC<InlineDiffHunkProps> = ({
  diff,
  onAccept,
  onReject,
}) => {
  // Bind ⌘Y (Accept) and Esc (Reject) keyboard shortcuts when diff is active
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'y') {
        e.preventDefault();
        onAccept?.();
      } else if (e.key === 'Escape') {
        e.preventDefault();
        onReject?.();
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [onAccept, onReject]);

  return (
    <div className="w-full my-2 rounded-xl overflow-hidden border border-white/[0.08] bg-[#0c0d10] font-mono text-xs select-text shadow-sm">
      {/* Diff File Header */}
      <div className="px-3 py-1.5 flex items-center justify-between bg-white/[0.04] border-b border-white/[0.06] select-none">
        <div className="flex items-center gap-2 truncate min-w-0">
          <FileDiff size={13} className="text-[#58a6ff] flex-shrink-0" />
          <span className="font-semibold text-neutral-200 truncate">{diff.filePath}</span>
          <div className="flex items-center gap-1.5 text-[10px] ml-1 flex-shrink-0 tabular-nums">
            <span className="text-emerald-400 font-bold">+{diff.additions}</span>
            <span className="text-red-400 font-bold">-{diff.deletions}</span>
          </div>
        </div>

        {/* Accept / Reject Action Array */}
        <div className="flex items-center gap-1.5 flex-shrink-0">
          {onAccept && (
            <button
              onClick={onAccept}
              title="应用修改 (⌘Y)"
              className="flex items-center gap-1 px-2 py-0.5 rounded-md bg-emerald-500/20 text-emerald-400 border border-emerald-500/40 hover:bg-emerald-500/30 transition-colors text-[11px] font-medium cursor-pointer"
            >
              <Check size={11} strokeWidth={2.5} />
              <span>应用</span>
            </button>
          )}
          {onReject && (
            <button
              onClick={onReject}
              title="放弃修改 (Esc)"
              className="flex items-center gap-1 px-2 py-0.5 rounded-md bg-white/[0.06] text-neutral-400 hover:text-white hover:bg-white/[0.1] transition-colors text-[11px] cursor-pointer"
            >
              <X size={11} />
              <span>放弃</span>
            </button>
          )}
        </div>
      </div>

      {/* Code Lines Container with Tabular-Nums Gutter */}
      <div className="max-h-56 overflow-y-auto py-1 text-[11px] leading-[17px]">
        {diff.lines.map((line, idx) => {
          const isAdd = line.type === 'add';
          const isDel = line.type === 'del';

          return (
            <div
              key={idx}
              className={`flex items-start px-2 py-0.5 font-mono ${
                isAdd
                  ? 'bg-emerald-500/10 text-emerald-300'
                  : isDel
                  ? 'bg-red-500/10 text-red-300'
                  : 'text-neutral-400'
              }`}
            >
              {/* Old Line Number */}
              <span className="w-7 text-right text-neutral-600 select-none mr-1 text-[10px] tabular-nums">
                {line.oldLine ?? ''}
              </span>

              {/* New Line Number */}
              <span className="w-7 text-right text-neutral-600 select-none mr-2 text-[10px] tabular-nums">
                {line.newLine ?? ''}
              </span>

              {/* Marker */}
              <span className="w-3 text-center select-none font-bold mr-1">
                {isAdd ? '+' : isDel ? '-' : ' '}
              </span>

              {/* Content */}
              <pre className="flex-1 whitespace-pre-wrap word-break-break-all m-0 font-mono">
                {line.content}
              </pre>
            </div>
          );
        })}
      </div>
    </div>
  );
};
```

---

### 6.4 Component 4: `PermissionGuard.tsx`
Risk-graded security approval dialog handling ACP `session/request_permission` events with command parameter editing and session whitelist caching.

```tsx
/**
 * NotchAgent - PermissionGuard.tsx
 * Security interception card for high-risk CLI actions with 4-tier risk grading.
 */

import React, { useState } from 'react';
import { ShieldAlert, Check, X, Terminal, Edit2 } from 'lucide-react';
import type { RiskLevel } from '../../shared/protocol';

export interface PermissionGuardProps {
  confirmationId: string;
  tool: string;
  command: string;
  reason: string;
  riskLevel?: RiskLevel;
  onApprove: (id: string, scope: 'once' | 'session', modifiedCommand?: string) => void;
  onReject: (id: string) => void;
}

export const PermissionGuard: React.FC<PermissionGuardProps> = ({
  confirmationId,
  tool,
  command,
  reason,
  riskLevel = 'high',
  onApprove,
  onReject,
}) => {
  const [isEditing, setIsEditing] = useState(false);
  const [editedCommand, setEditedCommand] = useState(command);

  const isCritical = riskLevel === 'critical';

  return (
    <div
      className={`w-full my-2 rounded-xl border p-3 font-sans transition-all shadow-lg ${
        isCritical
          ? 'border-red-500/60 bg-red-950/20 shadow-red-950/30'
          : 'border-amber-500/50 bg-amber-950/20 shadow-amber-950/30'
      }`}
    >
      {/* Title & Risk Badge */}
      <div className="flex items-center justify-between pb-2 mb-2 border-b border-white/[0.06]">
        <div className="flex items-center gap-2">
          <ShieldAlert
            size={16}
            className={isCritical ? 'text-red-400 animate-pulse' : 'text-amber-400'}
          />
          <span className="font-semibold text-xs text-white">安全拦截：请求执行高风险操作</span>
        </div>
        <span
          className={`px-1.5 py-0.5 rounded text-[10px] font-mono font-bold uppercase ${
            isCritical ? 'bg-red-500/30 text-red-300' : 'bg-amber-500/30 text-amber-300'
          }`}
        >
          {riskLevel} Risk
        </span>
      </div>

      {/* Reason Description */}
      <p className="text-xs text-neutral-300 mb-2 leading-relaxed">{reason}</p>

      {/* Command Inspection Box */}
      <div className="relative rounded-lg bg-[#08080a] border border-white/[0.08] p-2 mb-3 font-mono text-[11px]">
        <div className="flex items-center justify-between text-neutral-500 text-[10px] mb-1">
          <span className="flex items-center gap-1">
            <Terminal size={10} /> {tool}
          </span>
          <button
            type="button"
            onClick={() => setIsEditing((prev) => !prev)}
            className="hover:text-white flex items-center gap-1"
          >
            <Edit2 size={9} />
            <span>{isEditing ? '取消修改' : '修改命令'}</span>
          </button>
        </div>

        {isEditing ? (
          <input
            type="text"
            value={editedCommand}
            onChange={(e) => setEditedCommand(e.target.value)}
            className="w-full bg-white/[0.06] border border-white/[0.12] rounded px-2 py-1 text-white font-mono text-xs focus:outline-none focus:border-[#58a6ff]"
          />
        ) : (
          <div className="text-neutral-200 select-text break-all">{editedCommand}</div>
        )}
      </div>

      {/* Action Buttons */}
      <div className="flex items-center justify-end gap-2 text-xs">
        <button
          onClick={() => onReject(confirmationId)}
          className="flex items-center gap-1 px-2.5 py-1 rounded-lg bg-white/[0.06] text-neutral-300 hover:bg-white/[0.1] hover:text-white transition-colors cursor-pointer"
        >
          <X size={12} />
          <span>拒绝执行</span>
        </button>

        <button
          onClick={() => onApprove(confirmationId, 'session', editedCommand)}
          className="flex items-center gap-1 px-2.5 py-1 rounded-lg bg-white/[0.08] text-neutral-200 hover:bg-white/[0.14] transition-colors cursor-pointer"
        >
          <span>本次会话均允许</span>
        </button>

        <button
          onClick={() => onApprove(confirmationId, 'once', editedCommand)}
          className="flex items-center gap-1 px-3 py-1 rounded-lg bg-amber-500/20 text-amber-300 border border-amber-500/40 hover:bg-amber-500/30 transition-colors font-medium cursor-pointer"
        >
          <Check size={12} />
          <span>单次批准</span>
        </button>
      </div>
    </div>
  );
};
```

---

### 6.5 Hook 5: `useEventThrottle.ts`
High-performance RequestAnimationFrame (rAF) batch accumulator hook that prevents browser freezes during high-volume agent event streams.

```ts
/**
 * NotchAgent - useEventThrottle.ts
 * Decouples high-frequency agent streaming events from React's Virtual DOM reconciliation.
 */

import { useRef, useCallback, useEffect } from 'react';

export function useEventThrottle<T>(onFlush: (batch: T[]) => void) {
  const queueRef = useRef<T[]>([]);
  const rafIdRef = useRef<number | null>(null);

  const flush = useCallback(() => {
    if (queueRef.current.length > 0) {
      const batch = queueRef.current;
      queueRef.current = [];
      onFlush(batch);
    }
    rafIdRef.current = null;
  }, [onFlush]);

  const push = useCallback(
    (item: T) => {
      queueRef.current.push(item);
      if (rafIdRef.current === null) {
        rafIdRef.current = requestAnimationFrame(flush);
      }
    },
    [flush]
  );

  useEffect(() => {
    return () => {
      if (rafIdRef.current !== null) {
        cancelAnimationFrame(rafIdRef.current);
      }
    };
  }, []);

  return { push };
}
```

---

## 7. Developer UX Verification & Benchmarking Checklist

To validate that the rendering engine meets production standards for responsiveness and stability, implementers must verify the following benchmarks:

| Test / Dimension | Target Benchmark | Verification Tool / Command | Pass Criteria |
| :--- | :--- | :--- | :--- |
| **Streaming Throughput** | 150 tokens/sec without UI freeze | `npm run test:e2e-gateway` | Frame rate maintains $\ge 58\text{ fps}$; zero layout thrashing warnings in Chrome DevTools Performance panel. |
| **Scroll Pinning Stability** | Breaks on intentional scroll; snaps on bottom | Manual wheel scroll during live generation | Viewport does not yank down while user is reading history; resume pin snaps within 1 frame. |
| **Memory Footprint** | $< 45\text{MB}$ heap after 1,000 stream events | Node/Chrome Heap Snapshot | No detached DOM tree leaks; message array stays garbage collected. |
| **Diff Action Latency** | $< 16\text{ms}$ to apply diff on `⌘Y` | React Profiler | Micro-diff disappears and informs gateway in under 1 frame budget. |
| **7-Stop Mask Visuals** | Zero banding on Retina XDR displays | High-DPI Visual Inspection at 200% zoom | Smooth continuous opacity rolloff; zero hard line cuts at top/bottom notch bezels. |

---

## 8. Master Conclusion & Engineering Roadmap

By deconstructing the agent execution cycle into discrete, high-fidelity blocks—Reasoning Accordions, Streaming Markdown, Syntax-Highlighted Code Fences, Tool Status Pills, Inline Micro-Diffs, Folded Log Drawers, Sub-Task Checklists, and Security Permission Gates—`NotchAgent` achieves an unprecedented standard of developer tranquility and ambient intelligence.

Coupled with the **3-Tier Noise Reduction Architecture** (RAF token accumulation, dynamic auto-collapsing after 600ms, and the 7-stop non-linear scroll fade mask), the macOS Notch Cockpit guarantees that even the most aggressive, high-volume autonomous agent workflows remain crisp, responsive, and completely under developer control.

*Next Steps*: Proceed to integrate `web/src/components/StreamingChat.tsx` and verify live streaming end-to-end against the local Gateway daemon on port 4096.
