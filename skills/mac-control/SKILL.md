---
name: mac-control
description: High-performance macOS computer control protocol featuring 3-Tier Execution Funnel (Tier 0 Silent System, Tier 1 Semantic AX Tree, Tier 2 Zero-Vision-Token Local OCR Fallback), Compact AXDSL perception (<50ms, <400 tokens), ephemeral handle mapping (@1, @2, @ocr_1), and millisecond batch action execution. Use whenever controlling the Mac GUI, automating applications, interacting with native windows, clicking buttons, typing text, or inspecting UI state.
---

# MacControl: 3-Tier Computer Control Protocol for macOS

The **MacControl** engine gives AI agents near-instantaneous (sub-50ms) computer control over macOS without requiring expensive, slow, high-token full-screen screenshots.

## 0. Closed-Loop Trust Rules (先读：禁止多余验证)

`open_app` / `execute_batch` are **closed-loop**: they already settle the window and return verified UI state / AXDSL.

- If the result contains `[Status: VERIFIED]`, `[Read-Back Verification: VERIFIED]`, or `[Execution: SUCCESS]` and the user goal is met → **STOP**. Reply to the user. Do not call more tools.
- **Never** call `check_permissions` preemptively or “just in case”. Call it **once** only when a tool result explicitly says Accessibility / Screen Recording is missing.
- **Never** call `get_ui_state` / `list_windows` solely to re-confirm a verified action. Use them only when you need fresh `@id` handles for the next interaction.
- A successful Tier-0 launch (`open_app`, `run_osa`, `open_url`) does **not** require a GUI click or permission diagnostic afterward.
- Perception (`get_ui_state`, `list_windows`, OCR) **always ignores NotchAgent’s own notch UI**. Never treat the agent panel as the user’s desktop target.

---

## 1. The 3-Tier Execution Funnel (三级执行漏斗)

Always prioritize the lowest tier that can cleanly accomplish the user's goal:

```
┌─────────────────────────────────────────────────────────────┐
│ Tier 0: Silent System Tier (5-20ms | ~50 tokens)           │
│ URL Schemes, AppleEvents / JXA, CLI, NSWorkspace, Clipboard  │
├─────────────────────────────────────────────────────────────┤
│ Tier 1: Semantic AX Tree Tier (15-50ms | 150-400 tokens)   │
│ macOS Accessibility API (AXUIElement) + Compact AXDSL       │
├─────────────────────────────────────────────────────────────┤
│ Tier 2: Zero-Vision-Token Local OCR (100-300ms | 200 tokens)│
│ ScreenCaptureKit + Apple Neural Engine (ANE) Vision OCR     │
└─────────────────────────────────────────────────────────────┘
```

### Tier 0: Silent System Tier (静默系统层)
- **Rule of Thumb**: If an action can be performed via 1 line of AppleScript/JXA, CLI, or URL scheme, **never click buttons on the GUI**.
- **When to use**:
  - Launching / activating applications: `open_app(app: "Safari")`
  - Triggering native menus: `trigger_menu(app: "Safari", path: ["File", "New Window"])`
  - Opening URLs: `execute_batch` with `open_url`
  - System or media controls: volume, music playback (`run_osa`)
  - Direct clipboard sync: `clipboard(operation: "set", text: "...")`
  - Querying native app states (e.g., active Safari URL, Finder selection) via `run_osa`.
  - Permission diagnostics: `check_permissions()` — **only after** a tool result reports missing Accessibility / Screen Recording. Never as a first step.

### Tier 1: Semantic AX Tree Tier (语义 AX 树层)
- **Covers 95% of GUI interactions**.
- Uses native `AXUIElement` to inspect and interact with the frontmost or specified window.
- **Never sends screenshots to cloud LLMs**. Returns **Compact AXDSL** text with auto-pruned layout containers, modal sheet priority, and auto-increment ephemeral handles (`@1`, `@2`, `@3`).
- **Target Application Direct Perception**: `get_ui_state(app: "Safari")` activates and inspects the target application directly.
- **Multi-Window & Window Management**:
  - Discovering all desktop windows: `list_windows()`
  - Controlling windows: `manage_window(action: "minimize"|"maximize"|"close"|"resize"|"move"|"focus")`
- **Semantic Action Priority**:
  - Calling `click("@2")` directly triggers native `AXUIElementPerformAction(kAXPressAction)` in ~0.1ms without moving the physical mouse.
  - Automatically falls back to hardware-level synthetic `CGEvent` mouse clicks at the element's center if the element does not support `kAXPressAction`.
  - Supports modifier keys: `click("@2", modifiers: ["cmd"])` for Command-click / multi-select.
  - Calling `set_val("@3", "text")` triggers native `AXUIElementSetAttributeValue(kAXValueAttribute)` or synthesized focus + clipboard paste.
  - Calling `clear_text("@3")` clears the text element reliably.

### Tier 2: Zero-Vision-Token Local OCR Fallback (局部视觉兜底)
- **When to use**:
  - Non-native canvas apps, games, remote desktops, or Electron views where the AX tree has no indexed sub-elements.
- Tool: `scan_unindexed_region(rect)`
- Uses Apple Silicon Neural Engine (ANE) via native `VNRecognizeTextRequest` locally in ~30ms.
- **Consumes 0 Cloud Vision Tokens**.
- Returns compact text labels with handles `@ocr_1`, `@ocr_2`...
- Subsequent `click("@ocr_1")` or `execute_batch` seamlessly clicks the exact recognized center coordinates via `CGEvent`.

---

## 2. Compact AXDSL Specification (紧凑型辅助功能语言)

When you call `get_ui_state`, the output adheres to this format:

```text
[App: Safari浏览器 | Win: 个人 — 起始页 (442,39,1170,1004)]
@1 list "隐私报告" (disabled)
@2 btn "隐私报告" (disabled)
@3 label "Safari浏览器会阻止跟踪器剖析你的信息。"
@4 txt "搜索或输入网站名称" [val: "https://apple.com"] (focused)
@5 btn "前往"
```

### Syntax Breakdown
- **Window Header**: `[App: <AppName> | Win: <WindowTitle> (<x>,<y>,<w>,<h>)]`
- **Node Line**: `@<id> <role> "<title/label>" [val: "<value>"] (<states>)`
- **Short Role Tags**:
  - `btn` : Button
  - `txt` : Text field / text area / search field
  - `chk` : Checkbox
  - `radio` : Radio button
  - `combo` : ComboBox or popup button
  - `menu` : Menu button or menu item
  - `link` : Hyperlink
  - `slider`: Slider bar
  - `tab`  : Tab item
  - `label`: Static text / label
  - `table`: Table or outline
  - `row`  : Table row
  - `cell` : Table cell
- **State Flags**:
  - `(focused)` : Currently has keyboard focus
  - `(disabled)` : Element is disabled / not interactive
  - `(checked)`  : Checkbox or radio is checked
  - `(selected)` : Item is selected

### Incremental Diff Format
Subsequent calls to `get_ui_state` automatically return an incremental diff against the previous frame:
```text
[App: Safari浏览器 | Win: 个人 — 起始页 | DIFF]
[CHANGED] @4 txt "搜索或输入网站名称" [val: "https://github.com"]
[ADDED] @6 btn "刷新"
[REMOVED] @5
```
Or if no change occurred:
`[App: ... | Win: ... | DIFF: NO_CHANGES]`
To force a complete re-dump, pass `refresh: true`.

---

## 3. Fast Batch Action Execution (`execute_batch`)

Instead of making multiple slow roundtrips across network tool calls, **always combine sequential steps into a single `execute_batch` call**:

```json
{
  "actions": [
    { "action": "click", "target": "@4" },
    { "action": "set_val", "target": "@4", "value": "https://github.com" },
    { "action": "press_key", "keys": "enter", "delay_ms": 200 }
  ]
}
```

### Supported Actions Table

| Action | Parameters | Description |
|---|---|---|
| `click` | `target: "@1"` (or `x, y`), `modifiers: ["cmd"]` | Semantic AXPress first, auto CGEvent click fallback (supports modifier keys) |
| `double_click` | `target: "@1"` (or `x, y`), `modifiers: [...]` | CGEvent double click at center |
| `triple_click` | `target: "@1"` (or `x, y`), `modifiers: [...]` | CGEvent triple click (select line/paragraph) |
| `middle_click` | `target: "@1"` (or `x, y`) | CGEvent middle/auxiliary click (background tab, tab close) |
| `right_click` | `target: "@1"` (or `x, y`) | CGEvent right click (context menu) |
| `mouse_down` | `x, y`, `button: "left"` | Discrete mouse button down (supports left, right, middle) |
| `mouse_up` | `x, y`, `button: "left"` | Discrete mouse button up (supports left, right, middle) |
| `hover` | `target: "@1"` (or `x, y`), `duration_ms: 200` | Moves mouse pointer and pauses for hover menu / tooltip trigger |
| `set_val` | `target: "@1"`, `value: "str"` | Semantic AXSetValue first, auto focus+paste fallback |
| `clear_text` | `target: "@1"` | Clears text field via focus, cmd+a, delete |
| `type_text` | `text: "str"` | Keystroke simulation for plain unicode text |
| `press_key` | `keys: "cmd+k"` | Keystroke shortcut (`cmd+shift+p`, `cmd+n`, `enter`, `esc`, shifted symbols `?`, `+`, `!`) |
| `scroll` | `dx: 0`, `dy: -20`, `target: "@1"` | Synthetic mouse wheel scroll with auto cursor positioning |
| `mouse_move`| `x: 500`, `y: 300` | Moves mouse pointer |
| `mouse_drag`| `x: 100`, `y: 100`, `dx: 200`, `dy: 0` | Drags from start to destination |
| `trigger_menu`| `menu_path: ["File", "New Window"]`, `app: "..."` | Direct application menu bar item activation |
| `window_action`| `window_action: "minimize"`, `app: "..."` | Window management (minimize, maximize, close, resize, move, focus) |
| `run_osa` | `script: "..."`, `is_jxa: false` | Executes AppleScript or JXA directly in 5-20ms |
| `open_app` | `app: "Google Chrome"`, `url: "https://..."` | Activates app (optionally loads URL directly) |
| `open_url` | `value: "https://..."` | Opens URL in default browser |
| `clipboard_set` | `value: "str"` | Writes string to macOS pasteboard |
| `clipboard_get` | (none) | Reads string from macOS pasteboard |
| `sleep` | `delay_ms: 100` | Millisecond pause between actions |

---

## 4. Closed-Loop Action-Observation & Read-Back Verification (闭环行动感知与回读校验)

Following the standards of modern open-source macOS computer control systems (`macos-computer-use-kit`, `agent-desktop`), every action tool (`open_app`, `execute_batch`) is a **closed-loop operation**:
1. **Action Dispatch**: Performs native semantic actions or CGEvent fallback.
2. **Window Settle**: Waits a calibrated 60-80ms settle delay for WindowServer & target process redraw.
3. **Read-Back Verification**: Samples active window, focus, and computes Compact AXDSL state diff.
4. **Post-Action State Ingestion**: Returns the updated UI state diff directly in the tool result.

> **Key Rule**: Because `execute_batch` and `open_app` already return the updated UI state, you **do NOT need to call `get_ui_state` separately** after executing an action!

---

## 5. Workflows & Canonical Patterns

### Pattern A: Launch App or Open Website (Universal across all macOS apps)
Works universally for Safari, Chrome, Notes, Finder, System Settings, Music, TextEdit, Pages, Slack, VSCode, etc.
```json
// Example: Open Safari and browse a site
open_app({ "app": "Safari", "url": "https://github.com" })
// Output already contains:
// [SUCCESS] Application 'Safari' is active in the foreground.
// [Window: "GitHub" | Geometry: (0,0,1440,900)]
// [Status: VERIFIED] Window is ready.
// [Current UI State Snapshot]
// @1 btn "..."
// @2 txt "Search or jump to..."
```
**Completion**: The application is open, the site is loaded, and interactive elements are ready. If the user's intent was to open the app or site, **your task is 100% complete**. Respond to the user immediately.

### Pattern B: Interact with Elements on Screen
```
1. (Action) open_app({ "app": "System Settings" })
   -> Tool returns success + initial UI state (e.g. "@15 table 'Wi-Fi'").
2. (Action) execute_batch({
     "actions": [{ "action": "click", "target": "@15" }]
   })
   -> Tool executes click, performs Read-Back Verification, and returns post-action diff showing the Wi-Fi panel!
3. (Completion) Review the post-action diff in the tool result. If the goal is reached, reply to user now. Do NOT loop.
```

### Pattern C: Handle Canvas / Games / Non-AX Views
```
1. (Tier 1) get_ui_state() returns only a single container without sub-elements.
2. (Tier 2) scan_unindexed_region() -> Local Apple Vision OCR runs in ~30ms (0 cloud tokens).
   Returns:
     @ocr_1 text "Start Game" at (340, 520)
     @ocr_2 text "Settings" at (340, 580)
3. (Action) execute_batch:
   - click("@ocr_1")  <-- Directly clicks the OCR center coordinates!
```

---

## 6. Rules & Guardrails

1. **Stop Once Objective is Satisfied (任务完成即停止)**:
   As soon as the tool result indicates success and the user's desired outcome is visible or completed, immediately stop calling tools and formulate your final reply.
2. **No redundant verification loops**:
   Do not chain `check_permissions` → fallback → `get_ui_state` after a verified success. That wastes the Tier-0 speed advantage.
3. **Never guess coordinates when an `@id` exists**:
   Always prefer `@id` from `get_ui_state` or `@ocr_id` from `scan_unindexed_region`.
4. **Never request full-screen base64 screenshots**:
   Use `get_ui_state` (Compact AXDSL) for accessibility or `scan_unindexed_region` for zero-token local OCR.
5. **Batch your sequential actions**:
   If an interaction involves clicking an input field, entering text, and pressing Enter, pass all three actions in one `execute_batch` call.
6. **Prefer Tier 0 for system operations**:
   If the user asks "Set system volume to 50%", run `run_osa("set volume output volume 50")` instead of navigating System Settings.
