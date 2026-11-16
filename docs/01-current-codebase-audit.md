# Phase 1 Track 1A: Current Codebase Audit Report

> **Auditor**: `@auditor` (Codebase-Auditor)  
> **Date**: 2026-11-13  
> **Scope**: Repository `/Users/huchenrui/roblox` (Commit `a1818c1` + Working Tree)  
> **Deliverable**: `docs/01-current-codebase-audit.md`  
> **Target Audience**: `@coordinator`, `@backend_researcher`, `@notch_ux_researcher`, `@daemon_engineer`, `@frontend_engineer`, `@verifier`

---

## 1. Executive Summary & Repository Anatomy

This audit provides a comprehensive static and runtime analysis of the repository. The project originated as a desktop resident macOS notch personal assistant named **NotchAgent**, featuring an embedded SVG/Canvas mascot (**Bloub**), a resident notch UI built with SwiftUI and AppKit, a local Mac automation toolchain (**MacControlKit** and **MacControlMCP**), and a custom TypeScript-based agent loop (`agent/`).

Recently, the codebase initiated an architectural pivot:
1. **Retirement of Legacy Agent Loop**: The self-implemented `while(tool_calls)` LLM engine in `agent/` (49,000+ lines including bundles) has been deleted from the working tree. The project architecture is moving towards an **ACP (Agent Client Protocol) Gateway** pattern, delegating reasoning and tool orchestration to external coding CLIs (`codex`, `claude`, `cursor`, `gemini`, `opencode`, `copilot`, `pi`).
2. **Current State of Desktop Shell**: The Swift frontend (`Sources/NotchAgent`) compiles cleanly with Swift 5.9 on macOS Sonoma (14.0) with zero external SPM package dependencies. All 44 unit tests (`NotchAgentTests` and `MacControlTests`) pass.
3. **Critical Runtime Blocker**: The backend process manager (`AgentProcessManager.swift`) was stubbed out during the transition. `AgentClient.swift` attempts to stream SSE events from `http://127.0.0.1:4096/api/chat`, but no daemon process is spawned or listening. The directory `gateway/` is currently empty. Furthermore, there is no WebSocket client or interactive PTY layer implemented in Swift.

```
┌────────────────────────────────────────────────────────────────────────┐
│                        NotchAgent Architecture                         │
└────────────────────────────────────────────────────────────────────────┘
                    ┌────────────────────────────┐
                    │      macOS Screen Top      │
                    └─────────────┬──────────────┘
                                  │ (Anchored at MenuBar level)
         ┌────────────────────────▼────────────────────────┐
         │     NotchWindow (NSPanel level: mainMenu + 3)    │
         │  NotchShape (Concave Bezel Ears + Convex Bottom)│
         └────────────────────────┬────────────────────────┘
                                  │
         ┌────────────────────────▼────────────────────────┐
         │              NotchView (SwiftUI Root)           │
         ├────────────────────────┬────────────────────────┤
         │ Top Island Header Nav  │ Home / Tasks / Tray    │
         │ Mascot (BloubView)     │ WKWebView + ANE Gaze   │
         │ Activity Heatmap       │ 7x22 Grid (MOCK LCG)   │
         │ OpenCodePromptBar      │ WKWebView Prompt-Input │
         │ Chat Transcript View   │ SSE Stream Consumer    │
         │ Safety Guard Modal     │ Confirmation Dialog    │
         │ Settings Drawer        │ Provider / CWD / Shape │
         └────────────────────────┬────────────────────────┘
                                  │ (Target: HTTP SSE :4096 - OFFLINE)
         ┌────────────────────────▼────────────────────────┐
         │               AgentClient (Swift)               │
         │      [CRITICAL GAP: Port 4096 Unreachable]      │
         └────────────────────────┬────────────────────────┘
                                  ┆ (Intended Future Bridge)
         ┌ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─▼─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ┐
           gateway/ ACP Daemon (MISSING - Currently Empty)
         └ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─┬─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ┘
                                  │ stdio MCP (JSON-RPC)
         ┌────────────────────────▼────────────────────────┐
         │         mac-control-mcp (Native Swift)          │
         │  Tier 0: Silent System (AppleScript / JXA)      │
         │  Tier 1: Semantic AX Tree (AXUIElement DSL)     │
         │  Tier 2: Local Vision OCR Fallback (Apple ANE)  │
         └─────────────────────────────────────────────────┘
```

---

## 2. Runtime & Build Stack Audit

### 2.1 SPM & Toolchain Configuration
- **Package Manifest**: [Package.swift](file:///Users/huchenrui/roblox/Package.swift)
- **Tools Version**: Swift 5.9
- **Platform Deployment Target**: macOS Sonoma (`.macOS(.v14)`)
- **Third-Party SPM Dependencies**: `dependencies: []` — **Zero external dependencies**. The entire Swift codebase relies exclusively on native macOS system frameworks.
- **Targets & Products**:
  | Target Name | Type | Dependencies | Output Product | Role |
  | :--- | :--- | :--- | :--- | :--- |
  | `MacControlKit` | Library | System Frameworks | `MacControlKit.a` / `.dylib` | Core OS automation, AX dumper, OCR, action executor |
  | `MacControlMCP` | ExecutableTarget | `MacControlKit` | `mac-control-mcp` | Standalone stdio MCP server exposing 10 tools |
  | `NotchAgent` | ExecutableTarget | `MacControlKit` | `NotchAgent` (App binary) | Resident macOS notch desktop application |
  | `NotchAgentTests`| TestTarget | `NotchAgent`, `MacControlKit` | `NotchAgentPackageTests` | 44 automated XCTest unit and regression tests |

### 2.2 Framework & System API Inventory
1. **SwiftUI**: Declarative view graph, state management (`@ObservedObject`, `@Published`, `@State`, `@Binding`, `@FocusState`), matched geometry effects (`tabNamespace`), spring animations, and drag/drop handling.
2. **AppKit**:
   - `NSPanel` / `NSWindow`: Borderless non-activating utility panel (`NotchWindow.swift`).
   - `NSHostingView`: Hosting SwiftUI views inside AppKit with custom hit-testing (`NotchHostingView.swift`).
   - `NSEvent`: Global and local mouse/key event monitors (`addGlobalMonitorForEvents`, `addLocalMonitorForEvents`).
   - `NSPasteboard`: Pasteboard extraction for native drag-and-drop file imports.
   - `NSWorkspace`: Screen sleep/wake, display configuration changes, application activation tracking.
3. **WebKit (`WKWebView`)**:
   - `BloubWebViewPool`: Manages a pool of up to 3 recycled `WKWebView` instances for the SVG/Canvas mascot.
   - `PromptWKWebView`: Embedded contenteditable rich input bar bridging JS and Swift.
4. **Carbon (`HIToolbox`)**:
   - `CarbonHotKey.swift`: Uses `RegisterEventHotKey` and `InstallEventHandler` to register global `⌥ + Space` (Option+Space, KeyCode 49) without requiring macOS Accessibility or Input Monitoring permissions.
5. **ApplicationServices / Accessibility (`HIServices` / `AXUIElement`)**:
   - `AXTreeDumper.swift`: Traverses active window accessibility hierarchies, generating compact AXDSL strings.
   - `ActionExecutor.swift`: Synthesizes native actions (`AXUIElementPerformAction`, `kAXPressAction`, attribute modifications).
   - `FullScreenDetector.swift`: Queries `kAXFocusedWindowAttribute`, `kAXMainWindowAttribute`, and `AXFullScreen` attribute.
6. **Quartz / CoreGraphics (`CGEvent`, `CGWindowList`)**:
   - Low-level mouse and keyboard event synthesis (`CGEvent(mouseEventSource:...)`).
   - `CGWindowListCopyWindowInfo`: Window geometry bounding box union calculation for permissionless full-screen detection.
7. **Vision Framework (`VNRecognizeTextRequest`)**:
   - `VisionOCRFallback.swift`: Local optical character recognition executed on the Apple Neural Engine (ANE) for non-AX UI regions.
8. **UniformTypeIdentifiers (`UTType`)**:
   - `UTType.fileURL` validation during drag-and-drop.

### 2.3 Desktop Shell Architecture
- **Window Positioning & Anchoring**:
  - `NotchWindow` initializes with `.borderless, .nonactivatingPanel, .utilityWindow`, `isFloatingPanel = true`, `level = .mainMenu + 3`, `.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle`.
  - Overrides `constrainFrameRect(_:to:)` to return the unconstrained frame, preventing AppKit from displacing the panel below the menu bar.
  - Multi-monitor / Hardware Notch Detection ([NotchWindow.swift#L80-L94](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchWindow.swift#L80-L94)):
    - Searches `NSScreen.screens` for hardware notch via `safeAreaInsets.top > 0`.
    - Computes physical notch cutout width: `screen.frame.width - screen.auxiliaryTopLeftArea.width - screen.auxiliaryTopRightArea.width + 4`.
  - Self-Healing Repositioning:
    - Listens to `NSApplication.didChangeScreenParametersNotification`, `NSWorkspace.screensDidWakeNotification`, `didWakeNotification`, `sessionDidBecomeActiveNotification`, and `activeSpaceDidChangeNotification`.
    - Double-checks alignment after 300ms and 700ms delays to accommodate display hardware handshake latencies.
- **Hit-Testing & Pass-Through Funnel** ([NotchHostingView.swift#L300-L338](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchHostingView.swift#L300-L338)):
  - Outer hosting view frame is `700 x (860~1200)` anchored at screen top.
  - Transparent areas outside the visual notch shape return `nil` in `hitTest(_:)`, allowing underlying application windows and menu bar items to receive clicks with zero latency.
  - Drag Catch Zone: Expands hit-test sensitivity during drag-and-drop to 520pt width and 90pt depth when collapsed, or open width + 20pt when expanded.

### 2.4 Styling & Design System
- **Color Tokens**:
  - Mirrored from OpenCode Desktop theme `oc-2` dark ([OpenCodeTheme.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/OpenCodeTheme.swift)):
    - Primary surface: `#000000` (Pure Black notch shell)
    - Raised containers: `#121213` (Composer background), `Color.white.opacity(0.05)` (Home & Tasks pane card)
    - Borders: `Color.white.opacity(0.08)` to `Color.white.opacity(0.12)`
    - Typography: `#EDEDED` (`textStrong`), `#A0A0A0` (`textBase`), `#707070` (`textWeak`)
  - Attachment Capsules ([AttachmentCapsuleStyle.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/AttachmentCapsuleStyle.swift)):
    - Photos/Images: Soft Indigo (`#8C9EFA`)
    - Code Files: Emerald (`#59D19E`)
    - Docs: Coral (`#F57A7A`)
    - Notes: Lilac (`#C794F5`)
    - Media: Magenta (`#EB7AB8`)
    - Archives: Amber (`#FABD52`)

### 2.5 Kinematics & Animation Matrix
| Kinetic Element | Spring / Curve Definition | Parameters | File Reference |
| :--- | :--- | :--- | :--- |
| **Notch Shell Expand/Collapse** | `.interactiveSpring` | `response: 0.32, damping: 0.84, blend: 0.1` | `NotchView.swift#L76` |
| **Tab Capsule Indicator Pill** | `.interactiveSpring` | `response: 0.28, damping: 0.84` | `NotchView.swift#L77` |
| **Drag Catch Zone Expand** | `.interactiveSpring` | `response: 0.30, damping: 0.85` | `NotchHostingView.swift#L485` |
| **Corner Resize Handle** | `.easeOut` | `duration: 0.16` | `NotchView.swift#L920` |
| **Native Hover Expand Delay** | `Task.sleep` | `180ms` gate | `NotchHostingView.swift#L369` |
| **Mouse Exit Collapse Delay**| `Task.sleep` | `350ms` (AppKit) / `400ms` (SwiftUI) | `NotchWindowManager.swift#L444` |
| **Mouse Move Throttle** | Time-based work item | `45ms` gate (~22 Hz) | `NotchWindowManager.swift#L20` |

---

## 3. Component & State Architecture Map

```
Sources/NotchAgent/UI/
├── NotchShape.swift              # Concave ear + convex bottom bezier path
├── NotchWindow.swift             # Floating NSPanel (level .mainMenu + 3)
├── NotchWindowManager.swift      # Multi-monitor positioning & hover/click lifecycle
├── NotchHostingView.swift        # AppKit NSHostingView with custom hit-testing & drag-drop
├── NotchView.swift               # Root SwiftUI container & tab coordinator
├── BloubView.swift               # WKWebView Mascot wrapper with mouse gaze tracking
├── ActivityHeatmapView.swift     # 7x22 contribution matrix & stats (MOCK LCG)
├── OpenCodePromptBar.swift       # Adaptive single-line/multi-line composer bar
├── NotchMultilineEditor.swift    # WKWebView bridge for prompt-input.html
├── OpenCodeTheme.swift           # Design tokens (oc-2 dark theme)
├── AttachmentCapsuleStyle.swift  # Type-colored attachment pills
├── ChatTranscriptView.swift      # Streaming message list & bubble layout
├── ConversationListView.swift    # Chat session picker
├── SafetyPromptView.swift        # High-risk command approval dialog
├── SubAgentDrawer.swift          # Local agent task list
├── CarbonHotKey.swift            # Option+Space C Carbon event registration
└── FullScreenDetector.swift      # Space & window layer full-screen detector
```

### 3.1 Notch Window Container & Geometry
- **Geometry Path**: [NotchShape.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchShape.swift)
  - `topCornerRadius`: `6.0` (collapsed) $\rightarrow$ `19.0` (expanded).
  - `bottomCornerRadius`: `14.0` (collapsed) $\rightarrow$ `24.0` (expanded).
  - Bezier Curve Flow:
    1. Top-left ear: Concave curve from bezel $(x, y) \rightarrow (x + r_{top}, y + r_{top})$ with control point $(x + r_{top}, y)$.
    2. Left flank: Vertical line down to $y_{max} - r_{bottom}$.
    3. Bottom-left corner: Convex curve to $(x + r_{top} + r_{bottom}, y_{max})$.
    4. Bottom edge: Horizontal line across to $x_{max} - r_{top} - r_{bottom}$.
    5. Bottom-right corner: Convex curve up to $(x_{max} - r_{top}, y_{max} - r_{bottom})$.
    6. Right flank: Vertical line up to $y + r_{top}$.
    7. Top-right ear: Concave curve out to $(x_{max}, y)$ with control point $(x_{max} - r_{top}, y)$.
- **Container Sizing**:
  - Closed width: `hasPhysicalNotch ? physicalNotchWidth + 128 : 210`.
  - Closed height: `screen.safeAreaInsets.top` (or `32.0`).
  - Open width: `640.0` (fixed).
  - Open height:
    - Base / Hub / Settings: `312.0` (`ComposerMetrics.stableOpenHeight`).
    - Thread / Chat: `460.0` (`ComposerMetrics.conversationDefaultHeight`).
    - Custom resize: Dynamic from `state.conversationCustomHeight` (clamped between `312.0` and `720.0`).
  - Corner Resize Handle ([NotchView.swift#L899-L974](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchView.swift#L899-L974)): Active only in `.thread` view; floats at bottom-right corner; double-click resets to default.

### 3.2 Top Island Navigation Pill
- **File Reference**: [NotchView.swift#L5-L44](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchView.swift#L5-L44), [NotchView.swift#L615-L690](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchView.swift#L615-L690)
- **Model**: `NotchTab` enum (`.chat`, `.tasks`, `.system`, `.files`).
- **Visible Tabs**: `NotchTab.notchTabs = [.chat, .tasks, .files]`.
  - `.chat`: Label "主页", Icon `house.fill`.
  - `.tasks`: Label "任务", Icon `terminal.fill`.
  - `.files`: Label "托盘", Icon `tray.fill`.
- **Component Layout (`islandHeader`)**:
  - Left: Segmented pill (`tabCapsule`) with matched geometry indicator (`tabPill`).
  - Center: Blank cutout spacing reserving hardware notch width (`min(physicalNotchWidth, 180)`).
  - Right: Contextual buttons:
    - Back button (`chevron.left`): In thread mode, returns to session list (`state.showSessionList()`).
    - Trash button (`trash`): Clears active session (`state.clearChat()`).
    - New Chat button (`square.and.pencil`): In list mode, resets state and navigates to `.chat`.
    - Gear button (`gearshape`): Toggles `state.showSettings`.

### 3.3 Mascot (Bloub) View & Runtime
- **Swift Wrapper**: [BloubView.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/BloubView.swift)
- **Web Asset**: [Sources/NotchAgent/Resources/bloub/bloub.html](file:///Users/huchenrui/roblox/Sources/NotchAgent/Resources/bloub/bloub.html)
- **Lifecycle & Pooling**: `BloubWebViewPool` manages up to 3 `WKWebView` instances.
- **State Machine**:
  - Swift state hook: `AgentState.shared.bloubState` and `AgentState.shared.bloubShape`.
  - JavaScript bridge methods:
    - `window.setBloubState(state)`
    - `window.setBloubShape(shape)`
    - `window.setBloubGaze(yaw, pitch)`
  - Available Mascot States: `idle`, `thinking`, `orbit`, `alert`, `wink`, `exclaim`, `sleep`, `wide`, `notify`, `play`, `swirl`, `burst`, `comet`.
  - Available Mascot Shapes: `squircle`, `hexagon`, `triangle`, `egg`, `cercle`, `galet`, `capsule`, `nuage`, `goutte`.
- **Gaze Tracking Mechanics**:
  - `Coordinator` tracks global and local mouse moves (`NSEvent.addGlobalMonitorForEvents`).
  - Computes normalized vector from mascot screen center to cursor screen position.
  - Clamps and converts to spherical degrees: yaw $\in [-38^{\circ}, +38^{\circ}]$, pitch $\in [-30^{\circ}, +30^{\circ}]$.
  - Throttled to 30 FPS (`CACurrentMediaTime() - lastPushAt < 1.0 / 30.0`) and delta threshold (`0.35°`).

### 3.4 Activity Heatmap View
- **File Reference**: [ActivityHeatmapView.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/ActivityHeatmapView.swift)
- **Grid Geometry**: 7 rows (Monday to Sunday) $\times$ 22 columns (weeks) = 154 cells.
- **Data Hook**: `liveBoost` receives `state.chatMessages.count`; `onStatsChange` callback emits `ActivityStats`.
- **Metrics Computed**:
  - `total`: Cumulative activities across 22 weeks.
  - `activeDays`: Number of non-zero activity days.
  - `currentStreak`: Consecutive active days backward from today.
  - `bestStreak`: Maximum streak achieved in the period.
  - `todayCount`, `weekCount`: Activity counts for today and past 7 days.
- **CRITICAL GAP**: [ActivityHeatmapView.swift#L150-L180](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/ActivityHeatmapView.swift#L150-L180):
  The heatmap uses a deterministic pseudo-random Linear Congruential Generator (`seededCount`) based on calendar dates:
  ```swift
  var x = UInt64(y) &* 73856093 &+ UInt64(m) &* 19349663 &+ UInt64(d) &* 83492791
  x ^= x >> 13; x &*= 0xC2B2AE3D; x ^= x >> 16
  ```
  **It does not read or parse real telemetry from CLI logs** (`~/.claude`, `~/.codex`, etc.).

### 3.5 Composer Bar (OpenCodePromptBar)
- **File Reference**: [OpenCodePromptBar.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/OpenCodePromptBar.swift)
- **Web Editor**: [NotchMultilineEditor.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/NotchMultilineEditor.swift) wrapping [prompt-input.html](file:///Users/huchenrui/roblox/Sources/NotchAgent/Resources/opencode-ui/prompt-input.html).
- **Adaptive Layout Transition**:
  - Single-line mode: Pill height 26pt, cornerRadius 20, inline trailing controls.
  - Multi-line mode: Height expands up to 6 lines (approx. 118pt), cornerRadius 16, controls drop into bottom toolbar.
  - Trigger condition: `dynamicLineCount > 1 || attachedFiles.count >= 2`.
- **JS-Swift IPC Messages (`WKScriptMessageHandler`)**:
  | Message Type | Direction | Payload | Function |
  | :--- | :--- | :--- | :--- |
  | `input` | JS $\rightarrow$ Swift | `text`, `files`, `mode`, `lineCount` | Syncs editor text and attachments to Swift state |
  | `submit` | JS $\rightarrow$ Swift | `text`, `files`, `mode` | Triggers submit action on Enter (without Shift) |
  | `lineCount` | JS $\rightarrow$ Swift | `count: Int` | Updates composer height |
  | `focus` | JS $\rightarrow$ Swift | `focused: Bool` | Updates `isInputFocused` and prevents hover collapse |
  | `popover` | JS $\rightarrow$ Swift | `kind: "at" \| "slash" \| null`, `query` | Controls popover overlays |
  | `action` | JS $\rightarrow$ Swift | `action: "attachFile"` | Triggers native `NSOpenPanel` on `Cmd+U` |
  | `imagePaste`| JS $\rightarrow$ Swift | `dataUrl`, `name` | Saves pasted image to temporary directory |
  | `notchSetText` | Swift $\rightarrow$ JS | `text: String` | Injects text from Swift |
  | `notchSetFiles`| Swift $\rightarrow$ JS | `filePaths: [String]` | Renders `.oc-pill` attachment chips in DOM |
  | `notchClear` | Swift $\rightarrow$ JS | None | Clears contenteditable DOM and resets mode |
  | `notchInsertPill`| Swift $\rightarrow$ JS | `type`, `name`, `path` | Inserts rich pill node at caret position |

### 3.6 Agent Selector Dropdown & Provider Registry
- **File Reference**: [OpenCodePromptBar.swift#L210-L284](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/OpenCodePromptBar.swift#L210-L284), [AppConfig.swift#L81-L89](file:///Users/huchenrui/roblox/Sources/NotchAgent/Config/AppConfig.swift#L81-L89)
- **Provider Inventory**:
  ```swift
  AppConfig.builtinProviders = [
      PromptModelOption(id: "codex", name: "OpenAI Codex", tag: "OpenAI"),
      PromptModelOption(id: "claude", name: "Claude Code", tag: "Anthropic"),
      PromptModelOption(id: "cursor", name: "Cursor Agent", tag: "Cursor"),
      PromptModelOption(id: "gemini", name: "Gemini CLI", tag: "Google"),
      PromptModelOption(id: "opencode", name: "OpenCode", tag: "OpenCode"),
      PromptModelOption(id: "copilot", name: "GitHub Copilot", tag: "GitHub"),
      PromptModelOption(id: "pi", name: "Pi", tag: "Pi"),
  ]
  ```
- **Binding**: `selectedModel` binds to `AgentState.shared.config.activeProviderId`. Selection persists immediately to `~/.config/notch-agent/config.json`.

### 3.7 Chat Transcript & Safety Confirmation
- **Transcript**: [ChatTranscriptView.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/ChatTranscriptView.swift)
  - Auto-scrolls to bottom on message count or height changes.
  - Parses inline attachment capsule references (`[附件 1]`, `@1`).
  - Supports three roles: `user`, `assistant`, and `tool`.
  - Supports intermediate human status updates (`isNarration == true`).
- **Safety Interception Gate**: [SafetyPromptView.swift](file:///Users/huchenrui/roblox/Sources/NotchAgent/UI/SafetyPromptView.swift)
  - Displayed whenever `state.currentSafetyPrompt != nil` (triggered by SSE event `needs_confirm`).
  - Shows warning badge, command to execute in monospace, and reason.
  - Buttons: "取消拦截" (reject) vs "授权并执行" (confirm $\rightarrow$ `POST /api/confirm`).

---

## 4. MacControl MCP & Automation Subsystem

The desktop automation engine located in `Sources/MacControlKit` and `Sources/MacControlMCP` is fully implemented, verified, and benchmarked.

```
MacControl 3-Tier Execution Funnel
┌────────────────────────────────────────────────────────────────────────┐
│ Tier 0: Silent System Tier (5-20ms | ~50 tokens)                       │
│ URL Schemes, NSWorkspace, AppleScript / JXA via NSAppleScript          │
├────────────────────────────────────────────────────────────────────────┤
│ Tier 1: Semantic AX Tree Tier (15-50ms | 150-400 tokens)               │
│ Compact AXDSL: Pruned UI tree with ephemeral @1, @2, @3 handles        │
├────────────────────────────────────────────────────────────────────────┤
│ Tier 2: Zero-Vision-Token Local OCR (100-300ms | 200 tokens)           │
│ Apple Vision Framework (VNRecognizeTextRequest) running on Apple ANE   │
└────────────────────────────────────────────────────────────────────────┘
```

### 4.1 Tools Exposed via MCP Stdio Protocol
1. `get_ui_state`: Captures active or target window UI hierarchy as Compact AXDSL; assigns ephemeral handles `@1`, `@2`. Default returns incremental diff.
2. `execute_batch`: Native speed batch action executor (click, type, set_val, press_key, scroll, run_osa, open_app, trigger_menu, window_action) with read-back verification.
3. `scan_unindexed_region`: Apple Neural Engine local OCR fallback for Canvas/Web views; assigns `@ocr_1`, `@ocr_2`.
4. `open_app`: Tier 0 application activation and URL navigation.
5. `run_osa`: Tier 0 AppleScript / JXA execution.
6. `clipboard`: System pasteboard read/write.
7. `trigger_menu`: Direct application menu bar traversal (e.g. `['File', 'New Window']`).
8. `manage_window`: Window minimize, maximize, close, resize, move, focus.
9. `list_windows`: Multi-window desktop enumeration.
10. `check_permissions`: Accessibility and Screen Recording diagnostics.

### 4.2 Benchmark Results
Verified via [scripts/verify_mac_control.sh](file:///Users/huchenrui/roblox/scripts/verify_mac_control.sh):
- Perception latency: `< 35ms` for typical desktop windows (Safari, System Settings).
- Token density: `< 350 tokens` for full window hierarchies.
- MCP stdio communication: JSON-RPC 2.0 handshake and tool dispatch all pass.

---

## 5. Comprehensive Gap Analysis & Legacy Transition Audit

### 5.1 Forensic Audit of Deleted Legacy Code
The git working tree reflects the deletion of the legacy TypeScript agent in `agent/`:

```
Changes not staged for commit:
  deleted:    agent/dist/index.cjs (22,143 lines)
  deleted:    agent/dist/index.js  (21,875 lines)
  deleted:    agent/package.json
  deleted:    agent/src/bot/persona.ts
  deleted:    agent/src/events/types.ts
  deleted:    agent/src/gate/confirm.ts
  deleted:    agent/src/gateway/http.ts
  deleted:    agent/src/heartbeat/timer.ts
  deleted:    agent/src/index.ts
  deleted:    agent/src/llm/openaiStream.ts
  deleted:    agent/src/loop/observationReminder.ts
  deleted:    agent/src/loop/runTurn.ts
  deleted:    agent/src/memory/files.ts
  deleted:    agent/src/routines/store.ts
  deleted:    agent/src/session/store.ts
  deleted:    agent/src/tools/builtin/* (bash, datetime, files, memory, routines, search, todo, web)
  deleted:    agent/src/tools/mcp/macControl.ts
  deleted:    agent/src/tools/registry.ts
```

#### Why it was deleted:
1. **Redundancy with Coding Agents**: Building a custom `while(tool_calls)` loop in TypeScript duplicated the capabilities of established tools like Claude Code, Codex, Cursor, and OpenCode.
2. **Missing Ecosystem Integrations**: The custom loop lacked language server integration, AST-aware diffing, worktree isolation, and project indexing.
3. **Packaging Overhead**: Bundling a complete Node.js/TypeScript runtime inside the app bundle inflated binary size and caused node version conflicts.

#### Consequences of the deletion:
1. **Broken Communication**: `AgentProcessManager.swift` lines 25-31 was reduced to a stub:
   ```swift
   public func start() {
     guard !isRunning, !isStarting else { return }
     isStarting = true
     print("🚀 NotchAgent running in pure frontend mode (legacy backend removed)")
     self.isRunning = false
     self.isStarting = false
   }
   ```
2. **Offline Gateway**: When a user enters text and clicks Send, `AgentClient.swift` attempts an HTTP POST to `http://127.0.0.1:4096/api/chat`. Since no server is listening, it immediately throws `通讯连接异常: Could not connect to the server` and blinks the mascot into the `exclaim` error state.

### 5.2 Missing IPC, WebSocket, and PTY Infrastructure
1. **No WebSocket Client in Swift**:
   - `AgentClient.swift` only implements HTTP URLSession streaming (`URLSession.shared.bytes(for: request)`).
   - There is no `URLSessionWebSocketTask` or socket connection for bidirectional real-time communication.
2. **No Interactive Terminal / PTY**:
   - The UI contains a "任务" tab with icon `terminal.fill`, but it actually renders past chat sessions (`tasksRecordsPane`) or current thread messages (`tasksThreadPane`).
   - There is no embedded terminal emulator (such as `xterm.js`), no PTY multiplexer, and no ANSI escape sequence parser.
3. **Empty Gateway & Web Directories**:
   - Root directories `gateway/`, `web/`, and `shared/` are currently empty.

### 5.3 Hardcoded Mock Values & Static Data
| Component | File & Lines | Hardcoded Mock Implementation | Required Real Implementation |
| :--- | :--- | :--- | :--- |
| **Activity Heatmap** | `ActivityHeatmapView.swift#L150-L180` | Seeded LCG pseudo-random hash based on calendar date + `liveBoost` | Read and aggregate real JSONL sessions from `~/.claude/projects/`, `~/.codex/sessions/`, `~/.gemini/` |
| **At-Mention Agents** | `OpenCodePromptBar.swift#L295-L300` | Static list: `build`, `plan`, `general`, `mac` | Dynamic agent list fetched from ACP daemon / CLI discovery |
| **Slash Commands** | `OpenCodePromptBar.swift#L389-L396` | Static list: `/clear`, `/compact`, `/help`, `/status`, `/skills`, `/models` | Dynamic command registry exposed by daemon |
| **Compact Status Phrases** | `NotchView.swift#L500-L570` | Hardcoded arrays of Chinese status strings ("待命中", "在想招", "敲命令", "等授权") | Derived from real ACP session state machine and active tool calls |
| **Provider Health** | `SettingsView.swift#L240-L245` | Returns `true` if `providerRows` is empty | Real CLI binary presence check (`which claude`, `which codex`) via daemon |

### 5.4 Missing UI Components for Target Multi-Agent Cockpit
1. **Collapsible Tool Call Pills**:
   - `ChatTranscriptView.swift` currently renders tool output as plain text bubbles or raw monospaced text.
   - Missing collapsible status pills (`Bash`, `Read`, `Edit`, `Grep`) with execution time and exit code indicators.
2. **Inline Diff Viewer**:
   - No diff parser or side-by-side / unified diff view for file modifications.
   - Missing inline "Accept" / "Reject" hunk buttons.
3. **Embedded Terminal View**:
   - Missing an `xterm.js` terminal view to interact with running CLI agents when they prompt for interactive console input.

---

## 6. Blueprint Recommendations & Migration Roadmap

To transition NotchAgent into a premier **macOS Notch Multi-Agent Cockpit**, the work should be organized across the swarm tracks:

### 1. Gateway Implementation (`gateway/` - Owned by `@daemon_engineer`)
- Implement a lightweight, fast local daemon in TypeScript running on port `4096`.
- Provide both HTTP REST endpoints (backwards-compatible with `AgentClient.swift`):
  - `GET /health`
  - `GET /api/providers` (returns installed status for `codex`, `claude`, `cursor`, `gemini`, `opencode`, `copilot`, `pi`)
  - `POST /api/chat` (SSE stream translating ACP updates to legacy SSE events: `status`, `narrate`, `text_delta`, `tool_start`, `tool_result`, `needs_confirm`, `done`)
  - `POST /api/confirm` & `POST /api/cancel`
- Provide a WebSocket server (`ws://127.0.0.1:4096/ws`):
  - Multiplexes interactive PTY streams (`node-pty`) for terminal tabs.
  - Broadcasts live telemetry and session updates.
- Real Telemetry Scanner:
  - Scans `~/.claude/projects/**/*.jsonl`, `~/.codex/sessions/`, `~/.gemini/` to calculate true 7x22 contribution matrices, streaks, and active day counts.
- Inject `mac-control-mcp` into ACP agent sessions as an MCP server.

### 2. Browser & Native UI Cockpit (`web/` & `Sources/NotchAgent` - Owned by `@frontend_engineer`)
- Build the web cockpit in `web/` using modern tooling, styled with the dark notch design language.
- Implement the 3 primary states:
  - **State 0 (Idle Hub)**: Mascot (Bloub) + Real Activity Heatmap + OpenCode Composer Pill.
  - **State 1 (Streaming Chat)**: Chat transcript, collapsible Tool Call Pills, inline diff hunk viewer, safety approval bar.
  - **State 2 (Terminal)**: Embedded `xterm.js` connected to active CLI agent PTY session via WebSocket.
- Update `AgentProcessManager.swift` to automatically launch `gateway/dist/index.cjs` on startup and cleanly terminate it on shutdown.

---

## 7. Audit Sign-Off

- **Status**: Audit Complete & Verified.
- **Repository Health**: Swift codebase builds cleanly; all 44 unit tests pass; MacControl MCP tools are fully functional.
- **Identified Blockers**: Gateway process is absent; port 4096 is unserved; heatmap data is mocked.
- **Actionable Next Steps**: Provide this audit to `@coordinator`, `@backend_researcher`, and `@notch_ux_researcher` to feed into Phase 2 Architecture and Phase 3 Implementation.
