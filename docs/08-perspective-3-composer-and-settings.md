# Perspective 3: Modern Agent Composer & Settings System for macOS Notch AI Cockpit
## Deep Architectural Analysis, Benchmark Synthesis, and Production Specification

- **Author**: `@composer-worker` (Modern Agent Composer & Settings Specialist)
- **Contributors**: `@arch-worker` (Perspective 1), `@render-worker` (Perspective 2), `@notch-worker` (Perspective 4), `@coordinator`
- **Scope**: Modern coding agent input bars, execution modes, thinking budget controls, git worktree isolation, multi-modal context (@ and /), real-time token/cost meters, queueing/steering mechanics, ephemeral vs global settings taxonomy, multi-agent engine manager, ACP/MCP registry, safety policies, and macOS notch spatial layout.
- **Date**: November 2026
- **Status**: Production Blueprint & Master Technical Specification
- **Target File**: `docs/08-perspective-3-composer-and-settings.md`

---

## Table of Contents
1. [Executive Architecture Synthesis: The Evolution from Chatbot Textbox to Agent Cockpit](#1-executive-architecture-synthesis)
2. [State-of-the-Art Benchmark Analysis across 7 Premier Coding Agent Interfaces](#2-state-of-the-art-benchmark-analysis)
   - 2.1 [Claude Code (Anthropic)](#21-claude-code-anthropic)
   - 2.2 [OpenCode (SST / ACP Standard)](#22-opencode-sst--acp-standard)
   - 2.3 [Zed (Zed AI, Assistant Panel & Slash Workflows)](#23-zed-zed-ai-assistant-panel--slash-workflows)
   - 2.4 [Cursor (Cursor Composer, Cmd+I, Agent Mode & Context Mentions)](#24-cursor-anysphere)
   - 2.5 [Windsurf (Codeium Cascade & Rules Engine)](#25-windsurf-codeium)
   - 2.6 [Paradev / Superset (Multi-Agent Orchestrator & Worktree Isolation)](#26-paradev--superset)
   - 2.7 [Toad (batrachianai/toad - Fast PTY/Agent Piping & Queueing)](#27-toad-batrachianaitoad)
   - 2.8 [Cross-Benchmark Architectural Comparison Matrix (12 Dimensions)](#28-cross-benchmark-architectural-comparison-matrix)
3. [Core Architectural Deconstruction: Why Basic Text + Dropdown Fails](#3-core-architectural-deconstruction)
   - 3.1 [The Cognitive and Operational Failure Modes of Naive Chat Inputs](#31-the-cognitive-and-operational-failure-modes-of-naive-chat-inputs)
   - 3.2 [Dimension 1: Dual Execution Modes (Plan vs Act / Architect vs Code)](#32-dimension-1-dual-execution-modes-plan-vs-act)
   - 3.3 [Dimension 2: Reasoning Intensity & Dynamic Thinking Budget Control](#33-dimension-2-reasoning-intensity--dynamic-thinking-budget-control)
   - 3.4 [Dimension 3: Workspace & Git Worktree Isolation Mechanics](#34-dimension-3-workspace--git-worktree-isolation-mechanics)
   - 3.5 [Dimension 4: High-Density Context Referencing (@-Mentions & /-Commands)](#35-dimension-4-high-density-context-referencing)
   - 3.6 [Dimension 5: Real-Time Token/Cost Gauges & Prompt Queueing / In-Flight Steering](#36-dimension-5-real-time-tokencost-gauges--prompt-queueing--steering)
4. [Taxonomy Specification: Session-Level / Ephemeral Switches vs Global / Engine Settings](#4-taxonomy-specification)
   - 4.1 [The Fundamental Separation of Concerns (Turn vs Session vs Engine vs Machine)](#41-the-fundamental-separation-of-concerns)
   - 4.2 [Comprehensive Taxonomy & Persistence Matrix](#42-comprehensive-taxonomy--persistence-matrix)
   - 4.3 [State Transition & Hydration Lifecycle (No Config Contamination)](#43-state-transition--hydration-lifecycle)
5. [Comprehensive Settings System Architecture](#5-comprehensive-settings-system-architecture)
   - 5.1 [Multi-Agent Engine Manager (Discovery, Overrides, Auth Probes, Flags)](#51-multi-agent-engine-manager)
   - 5.2 [ACP & MCP Server Registry (Dual-Protocol Hub, Tool Injection, Lifecycle)](#52-acp--mcp-server-registry)
   - 5.3 [Safety & Permission Rules Matrix (3-Tier Sandbox, Blocklists, Jail Boundaries)](#53-safety--permission-rules-matrix)
   - 5.4 [Environment Variable Hierarchy & macOS Keychain Secret Management](#54-environment-variable-hierarchy--macos-keychain-secret-management)
6. [macOS Notch Cockpit Spatial Ergonomics & High-Density UI Specifications](#6-macos-notch-cockpit-spatial-ergonomics)
   - 6.1 [Physical Hardware Constraints (640px Canvas, Concave Ears, Top Anchor)](#61-physical-hardware-constraints)
   - 6.2 [Expanded Composer Pill Layout & Micro-Strip Anatomy (Visual Wireframes)](#62-expanded-composer-pill-layout--micro-strip-anatomy)
   - 6.3 [Caret-Anchored Context & Slash Autocomplete Popover](#63-caret-anchored-context--slash-autocomplete-popover)
   - 6.4 [Compact Multi-Tab Settings Drawer (CDS Warm Surfaces & Single-Stroke Borders)](#64-compact-multi-tab-settings-drawer)
7. [TypeScript Data Contracts, React Architecture & Protocol Specifications](#7-typescript-data-contracts-react-architecture--protocol-specifications)
   - 7.1 [Protocol Schema Additions (`shared/protocol.ts`)](#71-protocol-schema-additions)
   - 7.2 [Frontend State Management: `useComposer` and `useSettings` Hooks](#72-frontend-state-management)
   - 7.3 [Complete Production React Implementation Templates](#73-complete-production-react-implementation-templates)
8. [Engineering Implementation Roadmap & Verification Plan](#8-engineering-implementation-roadmap--verification-plan)

---

## 1. Executive Architecture Synthesis

In the first generation of generative AI tools (ChatGPT, GitHub Copilot Chat, basic web wrappers), interaction followed a simplistic text-chat archetype: a standard multiline `<textarea>` accompanied by a static model dropdown (e.g., `gpt-4o` vs `claude-3-5-sonnet`).

For modern **autonomous coding agents** (`Claude Code`, `Codex CLI`, `OpenCode`, `Cursor Agent`, `Windsurf Cascade`, `Paradev`, `Toad`), this paradigm breaks down completely. A coding agent is **not a conversational chatbot**; it is an asynchronous, stateful, multi-tool compiler and operating system process executor. When a developer triggers a prompt, the agent initiates an iterative tool loop:
- It inspects the local file tree and queries LSP symbol indices.
- It parses git diffs and branch histories.
- It drafts speculative changes across dozens of files.
- It executes terminal commands (`npm test`, `cargo check`, `git commit`).
- It invokes Model Context Protocol (MCP) servers (e.g. `mac-control-mcp` for desktop automation, database query engines, browser drivers).
- It consumes high volumes of context tokens with variable reasoning budgets.

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│                          LEGACY CHAT PATTERN (CHATBOT TEXTBOX) - INADEQUATE                       │
│                                                                                                   │
│   ┌────────────────────────────────────────────────────────────────────────┐ ┌─────────────────┐ │
│   │ Ask a question...                                                      │ │ Model: Sonnet ▾ │ │
│   └────────────────────────────────────────────────────────────────────────┘ └─────────────────┘ │
│   Fatal Deficiencies:                                                                             │
│   • Mutates current git working copy blindly (no worktree isolation)                              │
│   • No planning guardrail: jumps immediately to file writes (hallucinatory destruction)           │
│   • Zero context curation: forces manual copy-paste of files and terminal errors                  │
│   • Fixed reasoning budget: either slow/expensive or dumb/shallow                                 │
│   • No steering or queueing: user locked out while agent is running                               │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘

                                                ▼
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│                     MODERN AGENT COMPOSER & COCKPIT CONTROL PLANE (NOTCHAGENT)                    │
│                                                                                                   │
│   ┌───────────────────────────────────────────────────────────────────────────────────────────┐   │
│   │ [Plan ⇄ Act]  [🧠 Budget: 16k ▾]  [🌲 Branch: main ⇄ 🌿 Worktree]  [Agent: Claude Code ▾]   │   │
│   ├───────────────────────────────────────────────────────────────────────────────────────────┤   │
│   │ Refactor payment gateway to use Stripe Elements @src/billing.ts:40-90 @terminal /plan     │   │
│   ├───────────────────────────────────────────────────────────────────────────────────────────┤   │
│   │ [+] [@file] [@git] [@term]  [42.5k / 200k tokens · ~$0.04]  [Queue: 0]   [⏹ Cancel / ↑ Send] │   │
│   └───────────────────────────────────────────────────────────────────────────────────────────┘   │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

The mission of `NotchAgent`'s **Perspective 3** is to design the definitive **Agent Composer & Settings System** specifically adapted to the spatial and physical ergonomics of the MacBook Notch. Anchored ambiently at the top of macOS displays, this control plane bridges two critical UX layers:
1. **The Ephemeral Composer Pill**: A high-density, multi-modal command center containing single-keystroke execution mode toggles, dynamic reasoning budget sliders, branch/worktree isolation switches, rich `@` context and `/` slash autocomplete, real-time token/cost meters, and in-flight prompt queueing/steering.
2. **The Comprehensive Settings Subsystem**: A robust, persistent configuration architecture covering multi-agent CLI auto-discovery and path overrides, asynchronous authentication probes, an ACP/MCP server registry with dynamic tool injection, a 3-tier safety permission matrix with regex command blocklists, and macOS Keychain-backed secret isolation.

---

## 2. State-of-the-Art Benchmark Analysis

To build a world-class system, we conduct a clean-room architectural audit of seven premier coding agent interfaces across the industry.

```
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                 BENCHMARK SYSTEMS LANDSCAPE AUDIT                                │
│                                                                                                  │
│   Terminal / CLI Pioneers        Desktop IDE Native            Multi-Agent Orchestrators         │
│   ┌──────────────────────┐     ┌──────────────────────┐      ┌─────────────────────────┐        │
│   │ Claude Code (Anthropic)│   │ Cursor (Anysphere)   │      │ Paradev (Superset)      │        │
│   │ OpenCode (SST / ACP) │     │ Windsurf (Codeium)   │      │ Toad (Batrachian AI)    │        │
│   └──────────────────────┘     │ Zed (Zed Industries) │      └─────────────────────────┘        │
│                                └──────────────────────┘                                          │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### 2.1 Claude Code (Anthropic)
Anthropic's `Claude Code` is a specialized terminal REPL designed for autonomous software engineering.
- **Input Mechanics**: Command-line prompt powered by Ink/React in Node.js. Supports multi-line input (`Shift+Enter` or backslash continuations), history navigation (`↑`/`↓`), and terminal paste.
- **Slash Commands**: Rich built-in command dispatch system:
  - `/compact`: Force LLM summarization and context window compaction to prevent token overflow.
  - `/cost`: Prints exact cumulative token count and USD spend for the session.
  - `/doctor` & `/init`: Environment health diagnostics and project rule onboarding (`CLAUDE.md`).
  - `/review`: Initiates automated code review of git working tree diffs.
  - `/terminal-setup` & `/bug`: PTY configuration and diagnostic reporting.
- **Thinking / Reasoning Controls**: Exposes variable reasoning for Claude 3.7 Sonnet. Thinking is streamed in collapsible terminal accordions; users toggle verbose thought output via `-v` / `--verbose`.
- **Permission & Safety Model**: Real-time interactive prompt before running bash commands or editing files (`[y/n/a]`). The `a` (always) switch creates ephemeral session approvals.
- **Key Takeaway for NotchAgent**: First-class `/slash` commands are essential for operational triggers; human-in-the-loop permission prompts must preserve full command context.

### 2.2 OpenCode (SST / ACP Standard)
OpenCode is an open-source, terminal and client-agnostic coding agent built around the **Agent Client Protocol (ACP)** over stdio JSON-RPC 2.0.
- **Input Mechanics**: Clean, minimalist input bar that decouples the UI client from the backend agent engine.
- **Model & Agent Selection**: Provides dynamic model switching (`claude-3-7-sonnet`, `claude-3-5-sonnet`, `o3-mini`, `gpt-4o`) via ACP `session/new` configuration.
- **Diff & Staging Workflow**: Rather than directly modifying the disk without user visibility, OpenCode reports structured diffs via ACP notifications, allowing the client to stage, review, or reject file edits.
- **Tool Approval Mechanics**: Intercepts tool calls via ACP `session/request_permission`.
- **Key Takeaway for NotchAgent**: Standardizing on ACP protocol primitives guarantees vendor independence, allowing NotchAgent to seamlessly control any ACP-compliant engine without rewriting client UI logic.

### 2.3 Zed (Zed AI, Assistant Panel & Slash Workflows)
Zed represents the bleeding edge of high-performance native editor design (written in Rust with GPUI).
- **Slash Command Context Injection**: In Zed's Assistant Panel, typing `/` invokes context providers directly into the prompt:
  - `/file path/to/file`: Injects file contents with syntax highlighting and line numbers.
  - `/tab`: Injects current active editor tab.
  - `/symbols`: Injects LSP outline symbols.
  - `/terminal`: Injects the scrollback buffer of the integrated terminal.
- **Inline Parameter Tuning**: Model picker dropdown allows per-thread overrides of temperature and max tokens.
- **Split Prompt Generation vs Edit**: Zed separates "Conversational Assistant" from "Workflow Edits", ensuring prompt generation does not clobber user code buffers.
- **Key Takeaway for NotchAgent**: Context referencing via `/` or `@` must auto-resolve local ASTs and terminal buffers instantly using fuzzy matching.

### 2.4 Cursor (Anysphere)
Cursor is the benchmark for AI-native code editing ergonomics.
- **Three-Tier Input Topology**:
  - `Cmd+K` (Inline Edit): Contextual, in-place code diffing.
  - `Cmd+L` (Chat): Conversational querying with manual context attachment.
  - `Cmd+I` (Composer / Agent): Autonomous multi-file project refactoring.
- **Context Mention System (`@`)**:
  - `@Files` & `@Folders`: Fuzzy path search with token weight preview.
  - `@Code`: Specific function, class, or symbol references.
  - `@Docs`: Crawled library documentation.
  - `@Git`: Uncommitted diffs, recent commits, or branch diffs.
  - `@Terminal`: Active terminal console output.
  - `@Web`: Real-time web search and URL scraping.
- **Execution Modes**: Toggle between **Normal** (produces reviewable diff cards) and **Agent Mode** (autonomously runs terminal commands, installs packages, and loops until tests pass).
- **YOLO Mode**: A global toggle that bypasses command confirmation prompts for trusted environments.
- **Checkpointing / Shadow Git**: Before running agent steps, Cursor creates shadow git checkpoints, allowing instant one-click rollback of all modified files.
- **Key Takeaway for NotchAgent**: The `@` context mention system is the undisputed industry standard for prompt enrichment; checkpointing or git worktree isolation is mandatory to prevent repository corruption.

### 2.5 Windsurf (Codeium)
Windsurf introduces the "Cascade" composer and agentic flows.
- **Cascade Input Bar**: Unified input combining chat, inline editing, and multi-file workflows.
- **Flows vs Supercomplete**: Separates lightweight next-token tab completion from deep, multi-step agentic flows.
- **Dynamic Rules Ingestion (`.windsurfrules`)**: Automatically compiles project-specific architectural constraints and coding conventions into every prompt.
- **Granular Sandboxing**: Terminal commands are categorized into read-only (`git status`, `ls`, `cat`) and mutating (`rm`, `git commit`, `npm install`), auto-approving the former while gating the latter.
- **Key Takeaway for NotchAgent**: Rules must be automatically loaded hierarchically, and shell commands must be classified by risk tier to eliminate confirmation fatigue.

### 2.6 Paradev / Superset
Paradev is a high-density, multi-agent developer platform designed for parallel task execution.
- **Execution Modes (Architect vs Code)**:
  - *Architect Mode*: Explores codebase, creates requirement specifications, and generates a structured DAG of tasks without touching code.
  - *Code Mode*: Consumes the task DAG, spawns subagents, and applies concrete code diffs.
- **Worktree Isolation per Task**: Every agent task automatically spins up an isolated `git worktree` (`agent/<task-id>`), preventing file write collisions with the developer's working directory.
- **Live Token & Cost Ticker**: Displays real-time context token usage and estimated API cost per session.
- **Subagent Sharded Queueing**: Allows queueing follow-up prompts into dedicated worker queues while the main agent executes.
- **Key Takeaway for NotchAgent**: The *Plan vs Act* mode split and *Git Worktree Isolation* are essential architectural features for preventing destructive agent hallucination.

### 2.7 Toad (batrachianai/toad)
Toad is an open-source terminal/agent bridge optimized for speed and UNIX philosophy.
- **Dual Stream Piping**: Directly pipes terminal stdout/stderr into the agent's input stream with zero manual copy-pasting.
- **Fast Prompt Queueing**: Allows the developer to queue prompts while the agent is running; if the user presses `Ctrl+C`, it cleanly interrupts the current tool call and immediately pops the queued prompt with steer instructions.
- **Ephemeral Env Injection**: Supports passing ephemeral environment variables for a single session execution without polluting system env.
- **Key Takeaway for NotchAgent**: Prompt queueing and in-flight steering allow developers to guide running agents without killing the session.

---

### 2.8 Cross-Benchmark Architectural Comparison Matrix

The table below synthesizes the 7 benchmarks across 12 architectural dimensions:

| Dimension | Claude Code | OpenCode | Zed | Cursor | Windsurf | Paradev | Toad | **NotchAgent (Target)** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Primary Form Factor** | Terminal CLI | Terminal / ACP | Native IDE Panel | Editor Composer | Cascade Bar | Multi-Agent Web | Terminal Stream | **macOS Hardware Notch** |
| **Execution Mode Split** | Single / Verbose | Single ACP Loop | Chat vs Edit | Normal vs Agent | Flow vs Chat | Architect vs Code | Shell vs Agent | **Plan vs Act / Architect** |
| **Reasoning Budget Control**| Verbose Toggle | ACP Model Config | Max Token Slider | Model Dropdown | Automated | Dynamic Budget | Static | **4-Tier Pill (0k/4k/16k/64k)**|
| **Context Mentions (@)** | Limited (/review) | No | `/file`, `/symbols`| `@file`, `@git`, `@web`| `@code`, `@docs` | `@repo`, `@task` | Terminal Pipes | **`@file`, `@git`, `@term`, `@web`**|
| **Slash Commands (/)** | Comprehensive | Basic | Comprehensive | Limited | Rules-driven | Task Commands | CLI Aliases | **`/plan`, `/compact`, `/review`, `/cost`** |
| **Workspace Isolation** | In-place | In-place | In-place | Git Checkpoints | In-place | **Git Worktrees** | Temp Dirs | **1-Click Ephemeral Worktree** |
| **Token / Cost Gauge** | `/cost` command | No | Token Counter | Context Bar | No | Live USD Ticker | Raw Tokens | **Live Gauge ($ & Context %)**|
| **Queueing & Steering** | Blocked | Blocked | Blocked | Next Turn Queue | Blocked | Subagent Queue | **In-flight Steer**| **Queue Next vs Steer Now** |
| **Permission Safety** | `[y/n/a]` Prompts| ACP Permission | Manual Confirm | YOLO Toggle | Risk Categorized| Sandbox Auto | Shell Sandbox | **3-Tier Policy + Blocklist** |
| **MCP Tool Support** | `.claude/mcp.json`| Native ACP | Zed Extensions | Custom Servers | MCP Plugin | Pre-configured | stdio pipes | **Native ACP + MCP Registry** |
| **Settings Scope** | `settings.json` | `config.json` | `settings.json` | Settings UI | Workspace Rules | Cloud Workspace | Env Vars | **Session Ephemeral vs Global** |
| **Keyboard Ergonomics** | REPL bindings | Shell bindings | Vim / Native | `Cmd+I`, `Cmd+L` | `Cmd+K` | Web shortcuts | Terminal keys | **`⌥Space`, `Tab`, `⌘Enter`, `Esc`**|

---

## 3. Core Architectural Deconstruction: Why Basic Text + Dropdown Fails

### 3.1 The Cognitive and Operational Failure Modes of Naive Chat Inputs

When a developer uses an agent like Claude Code or Codex inside an IDE or terminal, a simple `<input type="text">` and an agent picker fail for five profound reasons:

```mermaid
flowchart TD
    subgraph Failures ["The 5 Catastrophic Failure Modes of Naive Inputs"]
        F1["1. Blind In-Place Mutation\nDestroys unstaged work on git HEAD"]
        F2["2. Immediate Execution Hallucination\nAgent deletes/rewrites files before planning"]
        F3["3. Token Explosion & Slow Latency\nMax reasoning on simple queries; min reasoning on deep refactors"]
        F4["4. Context Starvation\nDeveloper forced to manually copy-paste errors and diffs"]
        F5["5. Execution Lockout\nZero ability to steer or queue prompts during long runs"]
    end

    subgraph Solution ["Perspective 3 Architectural Solution"]
        S1["Git Worktree Isolation Toggle\nClean branch agent/session-id"]
        S2["Plan vs Act Dual Mode\nStrict read-only planning DAG first"]
        S3["Reasoning Intensity Budget Pill\n0k (fast) to 64k (deep reasoning)"]
        S4["Rich Multi-Modal Context (@ & /)\nFuzzy AST files, git diffs, terminal scrollback"]
        S5["Prompt Queueing & Steer Dispatch\nEnter = Queue Next; ⌘Enter = Steer Now"]
    end

    F1 --> S1
    F2 --> S2
    F3 --> S3
    F4 --> S4
    F5 --> S5
```

### 3.2 Dimension 1: Dual Execution Modes (Plan vs Act / Architect vs Code)

#### The Problem
When prompted with a complex task (e.g. *"Refactor our auth middleware to support Passkeys"*), an agent operating in pure "Act" mode immediately starts rewriting files. If the agent makes a flawed architectural assumption at step 2, steps 3 through 10 compound the error, modifying 15 files with broken syntax and leaving the developer with a corrupted git working directory.

#### The Architecture: Plan vs Act
`NotchAgent` introduces a hardware-accessible execution mode switch directly on the Composer:
- **Plan Mode (Architect / Read-Only)**:
  - **Tool Sandbox**: Restricted to read-only tools: `file_read`, `grep_search`, `list_directory`, `code_symbols`, `git_status`, `git_diff`. All file write tools (`file_edit`, `file_write`) and mutating shell commands (`bash`, `git commit`) are **strictly blocked by the gateway**.
  - **Output Contract**: The agent produces a structured **Execution Plan**:
    1. Problem diagnosis & architectural blueprint.
    2. Exact files to create, modify, or delete.
    3. Step-by-step verification criteria (`npm test`, `curl` endpoints).
    4. Estimated token count and risk level.
  - **Cognitive Benefit**: Developer reviews and modifies the plan with zero risk to the repository.
- **Act Mode (Code / Execute)**:
  - **Tool Sandbox**: Full access to file editing, refactoring, and shell execution tools within the configured safety boundary.
  - **Execution Loop**: Consumes the approved plan, applies micro-diffs, executes compiler checks, and fixes errors iteratively.

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ COMPOSER MODE TOGGLE UI:                                                               │
│                                                                                        │
│   [ 📋 Plan (Read-Only) ]  ⇄  [ ⚡ Act (Execute & Modify) ]   Hotkey: Tab or ⌘M         │
│                                                                                        │
│   In Plan Mode:                                                                        │
│   • Gateway sets `executionMode: 'plan'` in ACP/stream-json payload.                   │
│   • Gateway filters out mutating tools from agent tool manifest.                       │
│   • System prompt injection: "You are in PLAN mode. Do not modify files or run         │
│     mutating bash commands. Produce a numbered task list and architectural diff."      │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### 3.3 Dimension 2: Reasoning Intensity & Dynamic Thinking Budget Control

Modern frontier models (Anthropic Claude 3.7 Sonnet, OpenAI o1/o3-mini, Gemini 2.0 Flash Thinking) feature variable chain-of-thought (CoT) reasoning. Reasoning tokens are extremely powerful for discovering edge cases and multi-file dependencies, but they come at a steep cost in latency and token pricing.

#### The Budget Spectrum
NotchAgent establishes four discrete reasoning tiers:
1. **Off / Fast (`0k tokens`)**:
   - **Characteristics**: Instant response (< 1.5s), standard token pricing.
   - **Use Cases**: Syntax checks, formatting, writing boilerplate, single-line bug fixes, answering documentation questions.
2. **Low (`4k tokens`)**:
   - **Characteristics**: Lightweight internal CoT, ~3-5s first-token latency.
   - **Use Cases**: Unit test creation, localized component refactoring, single-file logic changes.
3. **Medium (`16k tokens`)**:
   - **Characteristics**: Deep step-by-step exploration, ~8-15s latency.
   - **Use Cases**: Multi-module refactors, API contract changes, debugging complex race conditions.
4. **Deep / Ultra (`64k tokens`)**:
   - **Characteristics**: Exhaustive combinatorial exploration, multi-branch hypothesis verification.
   - **Use Cases**: Major architectural migrations, cryptographic protocols, complex state machines.

```mermaid
graph LR
    subgraph Reasoning Tiers
        T0["⚡ Off (0k tokens)\nLatency: <1.5s\nCost: 1x"]
        T1["🌱 Low (4k tokens)\nLatency: ~4s\nCost: 2x"]
        T2["🧠 Medium (16k tokens)\nLatency: ~10s\nCost: 5x"]
        T3["🔬 Deep (64k tokens)\nLatency: ~25s\nCost: 15x"]
    end
```

#### Gateway Parameter Mapping
When the developer shifts the reasoning pill in the Composer, the gateway maps this directly into model-specific CLI flags or API parameters:
- **Claude Code**: `--thinking-budget <tokens>` or `ANTHROPIC_THINKING_BUDGET=<tokens>`.
- **OpenCode (ACP)**: `session/new` -> `modelParameters: { reasoningBudget: tokens }`.
- **Codex CLI**: `codex exec --model o3-mini --reasoning-effort <low|medium|high>`.

### 3.4 Dimension 3: Workspace & Git Worktree Isolation Mechanics

#### The Catastrophe of Direct In-Place Mutation
Most CLI agents run directly inside `process.cwd()`. If the user has uncommitted changes on their active git branch, a running agent that invokes `git checkout`, `git reset`, or writes partial code will permanently destroy the user's uncommitted work.

#### The Solution: 1-Click Ephemeral Git Worktree
NotchAgent's Composer provides a prominent branch/worktree toggle:
- `🌲 Direct (main)`: Runs directly in current working copy (recommended only for quick queries or clean checkouts).
- `🌿 Worktree (agent/<session-id>)`: Automatically isolates the agent in an ephemeral worktree branch.

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ EPHEMERAL GIT WORKTREE LIFECYCLE:                                                      │
│                                                                                        │
│ 1. Developer prompts in Composer with [🌿 Worktree] active:                            │
│    Gateway executes:                                                                   │
│    $ git worktree add -b "agent/s_9f3a" "/Users/dev/.cache/notch/worktrees/s_9f3a" HEAD │
│                                                                                        │
│ 2. Background Symlinking:                                                              │
│    Gateway symlinks heavy directories from main repo to avoid re-installing:          │
│    • `node_modules` -> `main/node_modules`                                             │
│    • `.venv`        -> `main/.venv`                                                    │
│    • `.env` / `.env.local` (securely mirrored)                                         │
│                                                                                        │
│ 3. Agent executes all edits, builds, and tests inside the isolated worktree directory. │
│                                                                                        │
│ 4. Upon task completion:                                                               │
│    UI displays unified micro-diff between `main` and `agent/s_9f3a`.                   │
│    [ ✓ Merge to main ]  or  [ ✗ Discard Worktree ]                                     │
│    Discard cleanly executes: `git worktree remove --force` + `git branch -D`.         │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### 3.5 Dimension 4: High-Density Context Referencing (@-Mentions & /-Commands)

Developers should never have to manually copy-paste terminal errors, file snippets, or git diffs into an agent prompt. NotchAgent integrates a native context mention engine triggered by typing `@` or `/`.

#### Context References (`@`)
- `@file:<path>[:<range>]`: Fuzzy searches workspace files. When selected, the gateway extracts the content and line range (e.g. `@src/auth.ts:25-60`).
- `@git`: Injects current `git status`, uncommitted diffs, or recent commit logs.
- `@terminal`: Grabs the last $N$ lines (default 50) of stdout/stderr from the active PTY session, including the exit code of the last command.
- `@problems`: Grabs all current LSP errors and TypeScript diagnostics from the workspace.
- `@web:<url>`: Fetches, extracts, and summarizes external web documentation.

#### Slash Commands (`/`)
Slash commands provide immediate operational triggers without natural language ambiguity:
- `/plan`: Explicitly switches the current turn to Plan mode.
- `/review`: Diffs the current branch against `origin/main` and generates an automated code review.
- `/compact`: Calls the agent's context compaction routine (or truncates history) to free up context window tokens.
- `/cost`: Emits an immediate SSE event detailing session tokens, lifetime spend, and cache hit ratios.
- `/test`: Runs the workspace test runner in the background PTY and pipes any failures into the agent.
- `/commit`: Generates a conventional git commit message from staged changes and stages the diff.
- `/rollback`: Discards the current ephemeral worktree or rolls back to the last git checkpoint.

### 3.6 Dimension 5: Real-Time Token/Cost Gauges & Prompt Queueing / In-Flight Steering

#### Pre-Flight Token & Cost Estimation
Before the user hits `Enter`, the Composer computes the estimated token payload:
$$\text{Total Tokens} = \text{History Tokens} + \text{System Prompt} + \text{Active Prompt} + \sum \text{Attached Context Tokens}$$
The Composer displays this as a dynamic density gauge:
`[ 42.5k / 200k (21%) · Est: ~$0.04 ]`

#### Prompt Queueing & In-Flight Steering
While an agent is executing a multi-tool loop (which can take 30 to 120 seconds), traditional interfaces completely disable the input bar. In NotchAgent, developers can type follow-up instructions at any time, using two distinct dispatch semantics:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ DUAL DISPATCH SEMANTICS WHILE AGENT IS BUSY:                                           │
│                                                                                        │
│ 1. [ Queue Next ] (Keystroke: Enter)                                                   │
│    Pushes the prompt into the session's prompt FIFO queue.                             │
│    When the current agent loop completes, the next queued prompt automatically begins. │
│                                                                                        │
│ 2. [ ⚡ Steer Now ] (Keystroke: ⌘Enter or ⌥Enter)                                      │
│    Sends an out-of-band high-priority steering interrupt.                              │
│    • If agent supports ACP / stream-json steering: gateway sends dynamic `steer` event. │
│    • If agent is stuck in an infinite tool loop: gateway issues SIGINT to cancel the   │
│      current tool call and immediately begins processing the steer prompt with         │
│      preserved conversation history.                                                   │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 4. Taxonomy Specification: Session-Level / Ephemeral Switches vs Global / Engine Settings

A critical architectural flaw in naive implementations is conflating **ephemeral session intent** with **global system configuration**. Storing a temporary model change or worktree switch in global preferences causes subsequent sessions to run in unintended states.

### 4.1 The Fundamental Separation of Concerns

```
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                  FOUR-LAYER CONFIGURATION HIERARCHY                              │
│                                                                                                  │
│   Layer 1: Turn / Prompt Overrides (Ephemeral in Composer input memory)                          │
│   Layer 2: Session-Level Switches (Persisted only in `ActiveSession` state; dies on close)        │
│   Layer 3: Project / Workspace Overrides (Stored in `.notch/config.json` in repo root)           │
│   Layer 4: Global Engine & System Settings (Stored in `~/.config/notch-agent/config.json`)        │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### 4.2 Comprehensive Taxonomy & Persistence Matrix

| Configuration Attribute | Architectural Scope | Storage Location | Lifetime | UI Location | Rationale |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Execution Mode** (Plan vs Act) | Ephemeral Session | Session RAM / Redux | Current task/session | Composer Pill (Top strip) | Developers frequently flip between planning and coding on the same repo. |
| **Reasoning Intensity** (0k–64k) | Ephemeral Session | Session RAM / Redux | Current task/session | Composer Pill (Top strip) | Simple tasks need fast response; complex tasks need deep CoT. Never force global CoT. |
| **Worktree Isolation** (On/Off) | Ephemeral Session | Session RAM | Current task/session | Composer Pill (Top strip) | Quick single-file fix vs major refactoring branch. |
| **Context Attachments** (@file) | Single Turn | Transient memory | Single prompt turn | Composer Pill (Chips) | Attached files are specific to the prompt. |
| **Steer / Queue Priority** | Single Turn | Session FIFO Queue | Until executed | Composer Pill (Submit button)| Immediate interrupt vs next-in-line execution. |
| **Active CLI Agent / Model** | Session Default | Session + Global default | Current session | Composer Dropdown | Default persists, but user can change engine per session. |
| **CLI Binary Path Overrides** | Global Engine | `config.json` | Permanent | Settings -> Engines Tab | Points to custom wrapper scripts or non-standard paths. |
| **CLI Custom Startup Flags** | Global Engine | `config.json` | Permanent | Settings -> Engines Tab | E.g. `--dangerously-skip-permissions`, `--model`. |
| **ACP / MCP Server Registry** | Global System | `mcpServers.json` | Permanent | Settings -> MCP Tools Tab | Registered tools available to all sessions. |
| **Safety Permission Policy** | Global System | `config.json` | Permanent | Settings -> Security Tab | Defines the default posture (Read-Only, Ask, Full Auto). |
| **Command Blocklist Patterns** | Global System | `config.json` | Permanent | Settings -> Security Tab | Regex patterns that must never run (e.g. `rm -rf /`). |
| **Filesystem Jail Boundaries** | Global System | `config.json` | Permanent | Settings -> Security Tab | Restricts writes to workspace root and worktrees. |
| **API Keys & Secrets** | Global System | **macOS Keychain** | Permanent | Settings -> Secrets Tab | Passwords & tokens must never sit in plaintext JSON. |
| **Bloub Mascot Aesthetics** | Global UI | `config.json` | Permanent | Settings -> Mascot Tab | Shape, color, animation physics, sound toggles. |

### 4.3 State Transition & Hydration Lifecycle

```mermaid
sequenceDiagram
    participant UI as Notch Composer (Frontend)
    participant SM as Session Manager (Gateway)
    participant Global as Global Config (~/.config/notch-agent)
    participant Git as Git Worktree Engine
    participant Engine as CLI Agent Subprocess

    UI->>SM: POST /api/chat (prompt, executionMode: 'plan', worktree: true, reasoning: 16000)
    Note over SM: Hydrate Session Context
    SM->>Global: Read Default Engine Config & Safety Rules
    Global-->>SM: Return { binaryPath, mcpServers, blocklists }
    
    opt If worktree == true
        SM->>Git: git worktree add -b agent/s_123 /tmp/...
        Git-->>SM: Worktree path ready
    end
    
    SM->>Engine: Spawn with combined flags: [binaryPath, --thinking 16k, sandbox: plan]
    Engine-->>SM: Stream-JSON / ACP Events
    SM-->>UI: SSE Events (status, text_delta, tool_start)
    
    Note over UI,SM: Session Ends: Overrides Discarded; Global Config Untouched
```

---

## 5. Comprehensive Settings System Architecture

The settings architecture powers NotchAgent's multi-agent runtime. It is organized into four modular subsystems:

```
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                 SETTINGS ARCHITECTURE SUBSYSTEMS                                 │
│                                                                                                  │
│   ┌───────────────────────────┐  ┌───────────────────────────┐  ┌─────────────────────────────┐   │
│   │ 5.1 Multi-Agent Engine    │  │ 5.2 ACP & MCP Server      │  │ 5.3 Safety & Permission     │   │
│   │     Manager               │  │     Registry              │  │     Rules Matrix            │   │
│   │ • CLI Auto-Discovery      │  │ • Dual Protocol Routing   │  │ • 3-Tier Execution Policy  │   │
│   │ • Custom Path Overrides   │  │ • mac-control-mcp Native  │  │ • Regex Blocklists          │   │
│   │ • Live Auth Probes        │  │ • Dynamic Tool Injection  │  │ • Filesystem Jail Sandbox   │   │
│   └───────────────────────────┘  └───────────────────────────┘  └─────────────────────────────┘   │
│                                                │                                                 │
│                                                ▼                                                 │
│                                  ┌───────────────────────────┐                                   │
│                                  │ 5.4 Environment Hierarchy │                                   │
│                                  │     & Keychain Secrets    │                                   │
│                                  │ • 5-Layer Resolution      │                                   │
│                                  │ • macOS Keychain Security │                                   │
│                                  │ • Zero-Leak Redaction     │                                   │
│                                  └───────────────────────────┘                                   │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### 5.1 Multi-Agent Engine Manager

The Multi-Agent Engine Manager is responsible for auto-detecting, validating, configuring, and executing local CLI agents.

#### 1. CLI Discovery & Search Heuristics
Because macOS GUI applications do not inherit user shell profiles, the manager executes a multi-stage environment probe:
```typescript
export interface EngineCandidate {
  id: string;
  name: string;
  tag: string;
  binaryNames: string[];
  versionFlag: string;
  defaultArgs: string[];
  authProbe: () => Promise<AuthStatusResult>;
}
```
The search probes:
1. User Login Shell: `$SHELL -l -c 'echo $PATH'`
2. Homebrew Apple Silicon (`/opt/homebrew/bin`) & Intel (`/usr/local/bin`)
3. Version Managers: NVM (`~/.nvm/versions/node/*/bin`), Bun (`~/.bun/bin`), Cargo (`~/.cargo/bin`), UV/Pipx (`~/.local/bin`)
4. Applications: `/Applications/Cursor.app/Contents/Resources/app/bin/cursor`, `OpenCode.app`

#### 2. Live Asynchronous Authentication Checks
Instead of blocking the UI or waiting for a prompt failure during a chat, the Engine Manager runs non-blocking authentication probes:
- **Claude Code**: Checks presence and validity of OAuth credentials in macOS Keychain under service `Claude Code` or file `~/.claude/settings.json`.
- **Codex CLI**: Validates token expiry in `~/.codex/auth.json` or executes non-blocking `codex login --check`.
- **OpenCode**: Reads `~/.local/share/opencode/auth.json` or queries `opencode whoami`.
- **Gemini CLI**: Checks OAuth refresh token validity in `~/.gemini/oauth_creds.json`.
- **Cursor Agent**: Verifies access token in macOS Keychain.

#### 3. Custom Path & Argument Overrides
Users can specify custom paths and extra arguments in settings:
```json
{
  "engines": {
    "claude-code": {
      "binaryPath": "/opt/homebrew/bin/claude",
      "customArgs": ["--model", "claude-3-7-sonnet-thought", "--verbose"],
      "envOverrides": {
        "ANTHROPIC_THINKING_BUDGET": "16000"
      }
    },
    "codex": {
      "binaryPath": "/Users/dev/bin/custom-codex-wrapper.sh",
      "customArgs": ["--approval-mode", "supervised"]
    }
  }
}
```

### 5.2 ACP & MCP Server Registry

Modern agents interact with external capabilities via two complementary protocols:
1. **Agent Client Protocol (ACP)**: Connects NotchAgent (the Client) to the reasoning agent engine (the Agent) via stdio JSON-RPC 2.0.
2. **Model Context Protocol (MCP)**: Connects the agent engine to tools, databases, and environments.

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ DUAL-PROTOCOL REGISTRY TOPOLOGY:                                                       │
│                                                                                        │
│   NotchAgent Gateway                                                                   │
│       │                                                                                │
│       ├─► [ACP Hub (stdio)] ──► External Coding Agent (OpenCode / Codex)              │
│       │                              │                                                 │
│       │                              ▼ (session/new mcpServers injection)              │
│       └─► [MCP Registry] ──────► [mac-control-mcp] (Native Swift macOS Control)       │
│                                  [sqlite-mcp]      (Local database inspections)        │
│                                  [github-mcp]      (PR and Issue management)           │
│                                  [brave-search]    (Real-time web retrieval)           │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

#### Registry Configuration (`mcpServers.json`)
```json
{
  "mcpServers": {
    "mac-control": {
      "command": "./.build/debug/mac-control-mcp",
      "args": [],
      "env": { "LOG_LEVEL": "info" },
      "enabled": true,
      "description": "Native macOS GUI automation (T0 System, T1 AXDSL, T2 OCR)"
    },
    "postgres-dev": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-postgres", "postgresql://localhost/mydb"],
      "enabled": false,
      "description": "Direct read access to local development database"
    }
  }
}
```

#### Dynamic Tool Injection Mechanics
When initializing an agent session:
- **For ACP-Native Engines (`OpenCode`)**: Injected directly into the `session/new` JSON-RPC request payload under `mcpServers`.
- **For CLI Engines (`Claude Code`)**: The gateway generates an ephemeral `.claude/mcp.json` file inside the session working directory, granting immediate tool execution rights without manual configuration.

### 5.3 Safety & Permission Rules Matrix

To prevent disastrous accidental deletions, data leaks, or rogue agent commands, NotchAgent enforces a **3-Tier Permission Hierarchy**:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ THE 3-TIER SAFETY POLICY:                                                              │
│                                                                                        │
│  [ Tier 1: Read-Only (Auditor Sandbox) ]                                               │
│  • Reads workspace files, runs `git status`, queries LSP.                              │
│  • File writes and shell commands are HARD BLOCKED.                                    │
│                                                                                        │
│  [ Tier 2: Supervised (Standard Human-in-the-Loop) - DEFAULT ]                          │
│  • Auto-approves safe reads.                                                           │
│  • Prompts user confirmation modal with micro-diff for any file write.                │
│  • Prompts user confirmation modal with command preview for any shell execution.       │
│                                                                                        │
│  [ Tier 3: Autonomous (Full Auto / YOLO with Worktree Jail) ]                          │
│  • Auto-approves file writes and shell commands within the isolated git worktree.      │
│  • System Command Blocklist remains ACTIVE at all times.                               │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

#### Fine-Grained Command Blocklists & Greylists
The gateway evaluates every terminal command against a deterministic regex blocklist engine before dispatch:

```typescript
export const DEFAULT_COMMAND_BLOCKLIST: RegExp[] = [
  // Destructive filesystem commands
  /^\s*rm\s+-[rf]{1,2}\s+(\/|\*|~|\$HOME)/i,
  /^\s*mkfs/i,
  /^\s*dd\s+if=/i,
  /^\s*chmod\s+-[rR]\s+777\s+\//i,
  
  // Git destruction on protected branches
  /^\s*git\s+push\s+.*(--force|-f).*(main|master|release)/i,
  /^\s*git\s+reset\s+--hard\s+origin\/(main|master)/i,
  /^\s*git\s+clean\s+-[xfd]{2,3}/i,
  
  // Exfiltration & remote shell attempts
  /curl.*\|\s*(ba)?sh/i,
  /wget.*\|\s*(ba)?sh/i,
  /nc\s+-e/i,
  
  // Sensitive credential file tampering
  /(cat|cp|mv|grep).*\.(env|pem|key|id_rsa|id_ed25519)/i,
];
```

#### Filesystem Jail Boundaries
All file writes are strictly confined to:
$$\text{Allowed Paths} = \{\text{Workspace Root}\} \cup \{\text{Worktrees Base Dir} \: (\sim/\text{.cache/notch-agent/worktrees/*})\}$$
Any file path containing directory traversal attempts (`../../etc/passwd`) or referencing system roots (`/System`, `/usr`, `/Library`, `~/.ssh`) is rejected with a `PERMISSION_DENIED` error.

### 5.4 Environment Variable Hierarchy & macOS Keychain Secret Management

#### 5-Layer Resolution Order
When launching an agent subprocess, the gateway calculates the merged environment dictionary using strict priority:

```mermaid
flowchart TD
    L1["Layer 1: Host System Base (process.env)"] --> L2["Layer 2: User Shell Profile (~/.zshrc, ~/.bashrc)"]
    L2 --> L3["Layer 3: Project Root (.env, .env.local)"]
    L3 --> L4["Layer 4: Global Settings UI Overrides (~/.config/notch-agent/env.json)"]
    L4 --> L5["Layer 5: Ephemeral Composer Turn Overrides"]
```

#### macOS Keychain Secret Storage
Plaintext storage of API keys (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY`) in JSON files is a severe security vulnerability. NotchAgent utilizes the native macOS Keychain via Apple's `Security.framework` (and the `security` CLI):

```bash
# Writing a secret to Keychain:
security add-generic-password -a "NotchAgent" -s "ANTHROPIC_API_KEY" -w "sk-ant-..." -U

# Reading a secret at runtime:
security find-generic-password -a "NotchAgent" -s "ANTHROPIC_API_KEY" -w
```
In the Settings UI, secret values are always masked (`sk-ant-••••••••••••3a9f`) with zero-leak protection in logging and SSE event streams.

---

## 6. macOS Notch Cockpit Spatial Ergonomics & High-Density UI Specifications

The MacBook hardware notch introduces extreme spatial constraints that require a tailored design approach.

### 6.1 Physical Hardware Constraints
- **Hardware Bezel Notch**: 180px–214px wide, 32px–34px tall, anchored flush at screen top center (`y = 0`).
- **Expanded Floating Cockpit Canvas**: 640px wide, 400px–560px tall, featuring mathematically precise concave ear curves matching the MacBook display housing.

### 6.2 Expanded Composer Pill Layout & Micro-Strip Anatomy

The expanded Composer Pill occupies the bottom 110px–180px of the Cockpit, designed with three stacked, high-density layers:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ EXPANDED COMPOSER PILL DETAILED WIREFRAME (640px Canvas)                              │
│                                                                                        │
│ ┌────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ MICRO-STRIP (Top Controls - 24px)                                                  │ │
│ │ [ 📋 Plan ▾ ]  [ 🧠 16k ▾ ]  [ 🌿 worktree:agent/s_9f ▾ ]   [ ⚡ Claude Code ▾ ]   │ │
│ └────────────────────────────────────────────────────────────────────────────────────┘ │
│ ┌────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ AUTO-EXPANDING INPUT AREA (Height: 44px - 110px max with non-linear scroll mask)   │ │
│ │ Refactor the payment checkout flow to use Stripe Elements @src/checkout.tsx:45-90   │ │
│ │ and run tests with /test                                                           │ │
│ └────────────────────────────────────────────────────────────────────────────────────┘ │
│ ┌────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ ATTACHMENT & ACTION BAR (Bottom Controls - 28px)                                   │ │
│ │ [+] [📎 checkout.tsx:45-90 ⓧ]  [📊 38.2k/200k · $0.03]  [Queue: 0]   [ ⏹ / ↑ Send ]│ │
│ └────────────────────────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

#### Detailed Element Specifications:
1. **Row 1: Micro-Strip (Height: 24px)**:
   - **Mode Pill**: Segmented button `[ 📋 Plan | ⚡ Act ]`. Active state highlighted in accent blue (`#58a6ff`). Hotkey: `Tab`.
   - **Thinking Budget Pill**: Dropdown displaying `[ 🧠 16k ]`. Clicking opens micro-slider: `0k (Off)`, `4k (Low)`, `16k (Med)`, `64k (Deep)`.
   - **Worktree Pill**: Segmented pill `[ 🌲 Direct | 🌿 Worktree ]`. In worktree mode, displays the active branch name (`agent/s_9f3a`) with a link to inspect the diff.
   - **Agent Selector**: Compact dropdown showing engine icon + name (`Claude Code`, `Codex`, `OpenCode`).
2. **Row 2: Auto-Expanding Textarea**:
   - Monospace font (`SF Mono`, `JetBrains Mono`, `12px/16px`).
   - Auto-expands from 1 line (24px) up to 5 lines (110px) smoothly before activating a 7-stop non-linear scroll fade mask.
   - Full IME composition guard to prevent accidental submission while typing CJK characters.
3. **Row 3: Attachment & Action Bar (Height: 28px)**:
   - **Add Context (`+`)**: Opens attachment drawer (`@file`, `@git diff`, `@terminal output`, `@screenshot`).
   - **Active Context Chips**: Horizontal scrollable row of attached context pills with single-click remove (`X`).
   - **Density & Cost Meter**: Real-time counter: `42.5k / 200k (21%) · ~$0.04`.
   - **Submit / Cancel Button**:
     - When Idle: `[ ↑ Send ]` (Blue pill). Hotkey: `Enter`.
     - When Streaming: `[ ⏹ Cancel ]` (Red pill) or `[ + Queue ]` (Holding `Enter`). Hotkey: `Escape` or `⌘Enter` to Steer.

### 6.3 Caret-Anchored Context & Slash Autocomplete Popover

When the user types `@` or `/` in the textarea, a floating autocomplete popover appears directly above or below the caret:

```
┌────────────────────────────────────────────────────────────────────────┐
│ AUTOCOMPLETE POPOVER (@ Context Reference)                             │
│ ┌────────────────────────────────────────────────────────────────────┐ │
│ │ 🔍 Filter files, symbols, git...                                   │ │
│ ├────────────────────────────────────────────────────────────────────┤ │
│ │ 📄 src/components/ComposerPill.tsx               4.2k tokens       │ │
│ │ 📄 src/components/SettingsModal.tsx              3.8k tokens       │ │
│ │ 🌿 @git: uncommitted changes (3 files, +45/-12) 1.2k tokens       │ │
│ │ 💻 @terminal: recent stdout (last 50 lines)      0.8k tokens       │ │
│ │ 🌐 @web: fetch documentation URL...              External          │ │
│ └────────────────────────────────────────────────────────────────────┘ │
│ Navigation: ↑ / ↓ to select · Tab / Enter to insert · Esc to dismiss   │
└────────────────────────────────────────────────────────────────────────┘
```

### 6.4 Compact Multi-Tab Settings Drawer

Accessing Settings (`⌘,` or top-right gear icon) expands a Claude Design System (CDS) styled panel with five tabs:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ NOTCHAGENT SETTINGS DRAWER (Expanded 640px)                                            │
│                                                                                        │
│ [ ⚡ Engines ]  [ 🛠️ Tools & MCP ]  [ 🛡️ Security ]  [ 🔑 Secrets ]  [ 🎨 Mascot & UI ] │
│ ────────────────────────────────────────────────────────────────────────────────────── │
│                                                                                        │
│  Active Engine Manager:                                                                │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ ⚡ Claude Code (Anthropic)                     Status: ● Online (v0.2.29)        │  │
│  │    Binary Path: /opt/homebrew/bin/claude                                [Browse] │  │
│  │    Auth Status: ✓ Authenticated (Keychain token valid)                  [Reauth] │  │
│  │    Startup Flags: --dangerously-skip-permissions --verbose                       │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────────────────────────┐  │
│  │ 🟢 OpenAI Codex CLI                           Status: ● Online (v1.4.0)         │  │
│  │    Binary Path: /usr/local/bin/codex                                    [Browse] │  │
│  │    Auth Status: ✓ Authenticated (~/.codex/auth.json)                    [Reauth] │  │
│  └──────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                        │
│  [ Rescan Installed CLI Agents ]                                  [ Save & Apply ]     │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 7. TypeScript Data Contracts, React Architecture & Protocol Specifications

### 7.1 Protocol Schema Additions (`shared/protocol.ts`)

To support the modern composer and settings architecture, the shared protocol schema is extended with the following production definitions:

```typescript
// ============================================================================
// Perspective 3: Modern Composer & Settings Protocol Extensions
// ============================================================================

export type ExecutionMode = 'plan' | 'act';
export type ThinkingBudgetTier = 0 | 4000 | 16000 | 64000;
export type SafetyPosture = 'read_only' | 'supervised' | 'autonomous';

export interface ContextReference {
  type: 'file' | 'folder' | 'git' | 'terminal' | 'web' | 'problems';
  label: string;
  target: string;
  lineRange?: { start: number; end: number };
  estimatedTokens: number;
  contentSnapshot?: string;
}

export interface ComposerSessionState {
  sessionId: string;
  executionMode: ExecutionMode;
  thinkingBudget: ThinkingBudgetTier;
  useWorktree: boolean;
  activeProviderId: string;
  contextReferences: ContextReference[];
  queuedPrompts: Array<{
    id: string;
    text: string;
    context: ContextReference[];
    timestamp: number;
  }>;
}

export interface EngineConfiguration {
  id: string;
  name: string;
  tag: string;
  binaryPath: string;
  customArgs: string[];
  envOverrides: Record<string, string>;
  authStatus: 'authenticated' | 'unauthenticated' | 'expired' | 'unknown';
  isAvailable: boolean;
  version?: string;
  lastPingMs?: number;
}

export interface McpServerDefinition {
  id: string;
  command: string;
  args: string[];
  env: Record<string, string>;
  enabled: boolean;
  description: string;
  capabilities?: {
    toolsCount: number;
    resourcesCount: number;
    promptsCount: number;
  };
}

export interface SafetySettings {
  posture: SafetyPosture;
  commandBlocklist: string[]; // Regex patterns
  allowedDirectories: string[];
  allowNetworkAccess: boolean;
  autoApproveSafeReads: boolean;
}

export interface AppSettingsComplete {
  version: string;
  activeProviderId: string;
  workspacePath: string;
  globalHotkey: string;
  safety: SafetySettings;
  engines: Record<string, EngineConfiguration>;
  mcpServers: Record<string, McpServerDefinition>;
  mascot: {
    shape: 'squircle' | 'hexagon' | 'egg' | 'cercle' | 'capsule';
    color: string;
    soundEnabled: boolean;
    physicsIntensity: number;
  };
}

export interface SteerPromptRequest {
  sessionId: string;
  steerInstruction: string;
  action: 'interrupt_current_tool' | 'inject_next_step';
}
```

### 7.2 Frontend State Management: `useComposer` Hook

```typescript
import { useState, useCallback, useMemo } from 'react';
import type { 
  ExecutionMode, 
  ThinkingBudgetTier, 
  ContextReference 
} from '../../../shared/protocol';

export function useComposer(initialProviderId: string) {
  const [text, setText] = useState('');
  const [executionMode, setExecutionMode] = useState<ExecutionMode>('act');
  const [thinkingBudget, setThinkingBudget] = useState<ThinkingBudgetTier>(16000);
  const [useWorktree, setUseWorktree] = useState(true);
  const [activeProviderId, setActiveProviderId] = useState(initialProviderId);
  const [contextRefs, setContextRefs] = useState<ContextReference[]>([]);
  const [queue, setQueue] = useState<string[]>([]);

  // Token and cost calculation
  const metrics = useMemo(() => {
    const promptTokens = Math.ceil(text.length / 3.8);
    const contextTokens = contextRefs.reduce((acc, c) => acc + c.estimatedTokens, 0);
    const totalInputTokens = promptTokens + contextTokens;
    // Price estimation benchmark ($3 / 1M input tokens + reasoning factor)
    const estimatedCostUsd = (totalInputTokens / 1_000_000) * 3.0;
    
    return {
      totalTokens: totalInputTokens,
      maxTokens: 200_000,
      percentage: Math.min(100, Math.round((totalInputTokens / 200_000) * 100)),
      estimatedCostUsd: Number(estimatedCostUsd.toFixed(4)),
    };
  }, [text, contextRefs]);

  const addContext = useCallback((ref: ContextReference) => {
    setContextRefs(prev => [...prev.filter(r => r.target !== ref.target), ref]);
  }, []);

  const removeContext = useCallback((target: string) => {
    setContextRefs(prev => prev.filter(r => r.target !== target));
  }, []);

  const queuePrompt = useCallback((promptText: string) => {
    setQueue(prev => [...prev, promptText]);
  }, []);

  const popQueue = useCallback(() => {
    if (queue.length === 0) return null;
    const next = queue[0];
    setQueue(prev => prev.slice(1));
    return next;
  }, [queue]);

  return {
    text,
    setText,
    executionMode,
    setExecutionMode,
    thinkingBudget,
    setThinkingBudget,
    useWorktree,
    setUseWorktree,
    activeProviderId,
    setActiveProviderId,
    contextRefs,
    addContext,
    removeContext,
    metrics,
    queue,
    queuePrompt,
    popQueue,
  };
}
```

### 7.3 Complete Production React Implementation Templates

Below is the concrete implementation template for the high-density **ComposerPill.tsx** component, integrating all five high-frequency dimensions:

```tsx
import React, { useState, useRef, useEffect } from 'react';
import { 
  Play, 
  Square, 
  Plus, 
  GitBranch, 
  Brain, 
  FileCode, 
  Terminal, 
  X, 
  ChevronDown,
  Layers,
  Sparkles
} from 'lucide-react';
import { useComposer } from '../hooks/useComposer';
import type { DiscoveredAgent } from '../types';

interface ModernComposerPillProps {
  agents: DiscoveredAgent[];
  isStreaming: boolean;
  onSend: (payload: {
    text: string;
    agentId: string;
    executionMode: 'plan' | 'act';
    thinkingBudget: number;
    useWorktree: boolean;
    context: string[];
  }) => void;
  onSteer: (instruction: string) => void;
  onCancel: () => void;
}

export const ModernComposerPill: React.FC<ModernComposerPillProps> = ({
  agents,
  isStreaming,
  onSend,
  onSteer,
  onCancel,
}) => {
  const {
    text,
    setText,
    executionMode,
    setExecutionMode,
    thinkingBudget,
    setThinkingBudget,
    useWorktree,
    setUseWorktree,
    activeProviderId,
    setActiveProviderId,
    contextRefs,
    addContext,
    removeContext,
    metrics,
    queue,
    queuePrompt,
  } = useComposer(agents[0]?.id || 'claude-code');

  const [isComposing, setIsComposing] = useState(false);
  const textareaRef = useRef<HTMLTextAreaElement>(null);

  // Auto-resize textarea
  useEffect(() => {
    if (textareaRef.current) {
      textareaRef.current.style.height = 'auto';
      textareaRef.current.style.height = `${Math.min(textareaRef.current.scrollHeight, 120)}px`;
    }
  }, [text]);

  const handleSubmit = (isSteer = false) => {
    if (!text.trim() && contextRefs.length === 0) return;

    if (isStreaming) {
      if (isSteer) {
        onSteer(text.trim());
        setText('');
      } else {
        queuePrompt(text.trim());
        setText('');
      }
      return;
    }

    onSend({
      text: text.trim(),
      agentId: activeProviderId,
      executionMode,
      thinkingBudget,
      useWorktree,
      context: contextRefs.map(c => c.target),
    });

    setText('');
    if (textareaRef.current) textareaRef.current.style.height = 'auto';
  };

  const handleKeyDown = (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    if (isComposing) return;

    if (e.key === 'Enter') {
      if (e.metaKey || e.altKey) {
        e.preventDefault();
        handleSubmit(true); // Steer command
      } else if (!e.shiftKey) {
        e.preventDefault();
        handleSubmit(false);
      }
    } else if (e.key === 'Tab' && text.length === 0) {
      // Single-keystroke mode shift when prompt is empty
      e.preventDefault();
      setExecutionMode(prev => (prev === 'plan' ? 'act' : 'plan'));
    }
  };

  return (
    <div className="relative w-full px-3 pb-3 pt-1 select-none flex flex-col gap-1.5 font-sans">
      {/* 1. Micro-Strip: High Frequency Controls */}
      <div className="flex items-center justify-between px-1 text-[11px] text-neutral-400">
        <div className="flex items-center gap-1.5">
          {/* Plan vs Act Switcher */}
          <button
            onClick={() => setExecutionMode(prev => (prev === 'plan' ? 'act' : 'plan'))}
            className={`px-2 py-0.5 rounded-full flex items-center gap-1 font-medium transition-colors border ${
              executionMode === 'plan'
                ? 'bg-amber-500/10 border-amber-500/30 text-amber-300'
                : 'bg-emerald-500/10 border-emerald-500/30 text-emerald-300'
            }`}
          >
            <Layers size={11} />
            <span>{executionMode === 'plan' ? '📋 Plan (Read-Only)' : '⚡ Act (Code)'}</span>
          </button>

          {/* Thinking Budget Pill */}
          <button
            onClick={() => {
              const next: Record<number, any> = { 0: 4000, 4000: 16000, 16000: 64000, 64000: 0 };
              setThinkingBudget(next[thinkingBudget] || 0);
            }}
            className="px-2 py-0.5 rounded-full bg-white/[0.05] border border-white/[0.08] hover:border-white/[0.2] flex items-center gap-1 text-neutral-300 transition-colors"
          >
            <Brain size={11} className={thinkingBudget > 0 ? 'text-purple-400' : 'text-neutral-500'} />
            <span>{thinkingBudget === 0 ? 'Fast (0k)' : `${thinkingBudget / 1000}k Think`}</span>
          </button>

          {/* Git Worktree Isolation Toggle */}
          <button
            onClick={() => setUseWorktree(prev => !prev)}
            className={`px-2 py-0.5 rounded-full border flex items-center gap-1 transition-colors ${
              useWorktree
                ? 'bg-blue-500/10 border-blue-500/30 text-blue-300'
                : 'bg-white/[0.05] border-white/[0.08] text-neutral-400'
            }`}
          >
            <GitBranch size={11} />
            <span>{useWorktree ? '🌿 Worktree' : '🌲 Direct HEAD'}</span>
          </button>
        </div>

        {/* Engine Dropdown */}
        <select
          value={activeProviderId}
          onChange={e => setActiveProviderId(e.target.value)}
          className="bg-transparent border border-white/[0.08] rounded-md px-1.5 py-0.5 text-neutral-300 outline-none text-[10px]"
        >
          {agents.map(a => (
            <option key={a.id} value={a.id} className="bg-neutral-900 text-white">
              {a.name}
            </option>
          ))}
        </select>
      </div>

      {/* 2. Main Auto-Expanding Input Box */}
      <div className="relative w-full rounded-xl bg-neutral-900/90 border border-white/[0.12] focus-within:border-[#58a6ff]/60 transition-colors shadow-lg overflow-hidden">
        {/* Attached Context Chips */}
        {contextRefs.length > 0 && (
          <div className="flex flex-wrap items-center gap-1 p-1.5 border-b border-white/[0.06] bg-black/20">
            {contextRefs.map(c => (
              <div
                key={c.target}
                className="flex items-center gap-1 px-2 py-0.5 rounded bg-white/[0.08] text-[10px] text-neutral-200"
              >
                <FileCode size={10} className="text-[#58a6ff]" />
                <span className="truncate max-w-[130px]">{c.label}</span>
                <button onClick={() => removeContext(c.target)} className="hover:text-red-400">
                  <X size={10} />
                </button>
              </div>
            ))}
          </div>
        )}

        <textarea
          ref={textareaRef}
          value={text}
          onChange={e => setText(e.target.value)}
          onKeyDown={handleKeyDown}
          onCompositionStart={() => setIsComposing(true)}
          onCompositionEnd={() => setIsComposing(false)}
          rows={1}
          placeholder={
            executionMode === 'plan'
              ? 'Describe goal for architecture plan (Read-only)...'
              : 'Instruct agent to modify code, run bash, or test...'
          }
          className="w-full bg-transparent px-3 py-2 text-xs text-white placeholder-neutral-500 outline-none resize-none font-mono"
        />

        {/* 3. Bottom Action Bar */}
        <div className="flex items-center justify-between px-2 py-1.5 bg-black/30 border-t border-white/[0.04] text-[10px] text-neutral-400">
          <div className="flex items-center gap-2">
            <button
              onClick={() => addContext({ type: 'git', label: '@git uncommitted', target: 'git:diff', estimatedTokens: 800 })}
              className="p-1 rounded hover:bg-white/[0.08] text-neutral-400 hover:text-white"
              title="Attach Git Diff"
            >
              <GitBranch size={12} />
            </button>
            <button
              onClick={() => addContext({ type: 'terminal', label: '@term buffer', target: 'term:last50', estimatedTokens: 600 })}
              className="p-1 rounded hover:bg-white/[0.08] text-neutral-400 hover:text-white"
              title="Attach Terminal Output"
            >
              <Terminal size={12} />
            </button>

            {/* Token & Cost Gauge */}
            <span className="font-mono text-neutral-400 ml-1">
              {metrics.totalTokens.toLocaleString()} tokens ({metrics.percentage}%) · ~${metrics.estimatedCostUsd}
            </span>
          </div>

          <div className="flex items-center gap-1.5">
            {isStreaming ? (
              <>
                <button
                  onClick={() => handleSubmit(true)}
                  className="px-2 py-1 rounded-md bg-purple-600/80 hover:bg-purple-600 text-white font-medium flex items-center gap-1 text-[10px]"
                >
                  <Sparkles size={10} />
                  <span>Steer (⌘↵)</span>
                </button>
                <button
                  onClick={onCancel}
                  className="px-2 py-1 rounded-md bg-red-600/80 hover:bg-red-600 text-white font-medium flex items-center gap-1 text-[10px]"
                >
                  <Square size={10} />
                  <span>Stop</span>
                </button>
              </>
            ) : (
              <button
                onClick={() => handleSubmit(false)}
                disabled={!text.trim() && contextRefs.length === 0}
                className={`px-3 py-1 rounded-md font-medium flex items-center gap-1 text-[11px] transition-all ${
                  text.trim() || contextRefs.length > 0
                    ? 'bg-[#58a6ff] hover:bg-[#4791eb] text-black shadow-md'
                    : 'bg-white/[0.05] text-neutral-500 cursor-not-allowed'
                }`}
              >
                <Play size={10} className="fill-current" />
                <span>Run</span>
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
```

---

## 8. Engineering Implementation Roadmap & Verification Plan

To smoothly integrate Perspective 3 into NotchAgent without destabilizing existing features, we define a 4-phase rollout plan:

```mermaid
gantt
    title Modern Composer & Settings System Rollout
    dateFormat  YYYY-MM-DD
    section Phase 1: Protocol & Contracts
    Define protocol extensions in shared/protocol.ts :2026-11-14, 2d
    section Phase 2: Gateway Engine Manager
    Implement Engine Manager & Auth Probes in gateway :2026-11-16, 3d
    Implement Git Worktree Symlink Manager :2026-11-18, 2d
    Implement Safety Blocklist Engine :2026-11-19, 2d
    section Phase 3: Frontend Cockpit UI
    Build useComposer and Autocomplete Hooks :2026-11-21, 2d
    Build ModernComposerPill Component :2026-11-23, 3d
    Build 5-Tab SettingsModal Drawer :2026-11-25, 3d
    section Phase 4: Verification & QA
    Unit testing token estimation & blocklists :2026-11-28, 2d
    End-to-End PTY / Worktree / Steer QA :2026-11-30, 2d
```

### Verification Criteria:
1. **Plan vs Act Enforcement**: In Plan mode, any call to mutating tools (`file_write`, `bash`) by the agent must be intercepted by the gateway and rejected with `403 Plan Mode Mutation Disallowed`.
2. **Git Worktree Cleanliness**: Executing a 10-step agent loop in `useWorktree: true` must leave the main repo's `git status` completely unchanged until the user explicitly clicks `[Merge]`.
3. **Keychain Secret Storage**: Stored API keys must never appear in `~/.config/notch-agent/config.json`, SSE text streams, or terminal logs.
4. **Steering In-Flight**: Submitting a steer prompt (`⌘Enter`) while an agent is executing must cleanly redirect the next tool call without terminating session history.
5. **Spatial Fluidity**: The expanded Composer Pill must not exceed 180px in height, maintaining smooth 60fps animations within the 640px Notch container.

---

*End of Specification — Perspective 3: Modern Agent Composer & Settings System for macOS Notch AI Cockpit.*
