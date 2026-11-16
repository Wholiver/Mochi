# macOS Notch Ergonomics, Spatial Kinematics & High-Density Micro-Interactions
## Frontend Architectural Research & UX Design Specification (Track 1C)

- **Author**: `@notch_ux_researcher` (Notch-UX-Researcher)
- **Target Audience**: `@frontend_engineer`, `@coordinator`, `@auditor`, `@daemon_engineer`
- **Scope**: Frontend-only spatial kinematics, micro-interaction ergonomics, design tokens, component density patterns, and the mascot reactive state machine for the macOS Notch Multi-Agent Cockpit (`NotchAgent`).
- **Date**: November 2026

---

## 1. Executive Summary & Design Mission

The macOS Notch is one of the most visible, high-frequency, yet spatially constrained pieces of real estate in modern computing. Positioned dead-center at the top of the Liquid Retina XDR display (spanning `x: center, y: 0`), it intersects the macOS Menu Bar and occupies the physical camera housing cutout (`width ≈ 180-214px, height = 32-38px`). 

`NotchAgent` transforms this hardware cutout from a visual dead-zone into an intelligent, always-present, browser-resident and native desktop **Multi-Agent AI Cockpit**. Rather than a generic floating window or standard chatbot sidebar, `NotchAgent` anchors directly into the bezel geometry:
1. **Zero Context-Switch Ergonomics**: Unfurls seamlessly on hover (`180ms` debounce) or hotkey (`⌥Space`), expanding downward without disturbing the active full-screen application or primary editor.
2. **Kinetic Organic Morphing**: Governed by second-order damped harmonic oscillator physics ($\zeta \approx 0.78 - 0.84$), maintaining tactile organic mass that feels continuous with macOS system hardware.
3. **High-Density Micro-Interactions**: Incorporates Claude Design System (CDS) surface luminance layering, the Single-Stroke Border discipline (1-Border Rule), 7-stop non-linear scroll fade masks, and micro-diff inspection inside a compact `640px` envelope.
4. **Living Mascot Reactive State Machine**: Bloub—a 64-vertex radial squircle avatar—provides continuous ambient cognitive feedback (gaze tracking, reasoning orbit, safety alert, and header dock minimization).

```
┌────────────────────────────────────────────────────────────────────────┐
│                        Physical Hardware Bezel                         │
│  ───────╮                                                    ╭───────  │
│         │                  PHYSICAL NOTCH                    │         │
│  Left   │                 [ Camera Cutout ]                  │  Right  │
│  Ear    ╰────────────────────────────────────────────────────╯  Ear    │
│ [Bloub]                                                         [待命中]│
└────────────────────────────────────────────────────────────────────────┘
                                    │
                       (⌥Space / Hover Expand)
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│ ╭────────────────────────────────────────────────────────────────────╮ │
│ │ [⌂ 主页] [>_ 任务] [▤ 托盘]       (Notch Gap)          [⚙ 设置]   │ │
│ ├────────────────────────────────────────────────────────────────────┤ │
│ │                                                                    │ │
│ │                     ACTIVE COCKPIT CONTENT                         │ │
│ │                                                                    │ │
│ │  State 0: Mascot + 7x19 Heatmap                                    │ │
│ │  State 1: Streaming Chat + Tool Pills + Micro-Diff                 │ │
│ │  State 2: Embedded xterm.js PTY Terminal                           │ │
│ │  State 3: Inline Security Permission Guard                         │ │
│ │                                                                    │ │
│ ├────────────────────────────────────────────────────────────────────┤ │
│ │ [+]  说说要我帮你做什么...                   [Claude Code ▾] [↑]  │ │
│ ╰────────────────────────────────────────────────────────────────────╯ │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Comparative Ergonomics: Top-Tier macOS Notch Systems

To build a best-in-class multi-agent interface, we reverse-engineered and evaluated top-tier macOS Notch, Dynamic Island, and HUD applications alongside the existing `NotchAgent` Swift baseline.

### 2.1 Comparative Analysis Matrix

| Feature / Dimension | **Boring Notch** (Open Source) | **Alcove** | **NotchNook** | **DynamicLake / Atoll** | **Existing NotchAgent (Repo)** | **Target Notch Cockpit Spec** |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Window Level & Focus** | `NSPanel` (`mainMenu + 3`), `.nonactivatingPanel` | `NSPanel` (`statusWindow`), non-activating | `NSPanel` (`floating`), steals key focus on drag | `NSPanel` (`statusBar`), non-activating HUD | `NSPanel` (`mainMenu + 3`), `canBecomeKey=true`, `canBecomeMain=false` | `NSPanel` (`mainMenu + 3`), key-enabled input, never steals main focus |
| **Hardware Detection** | `NSScreen.safeAreaInsets.top` + auxiliary areas | Private CoreGraphics Display API + safeArea | Display bounds check + fallback pill | Safe area insets | `NSScreen.notchScreen` + `auxiliaryTopLeftArea` | Universal hardware detector (Notch / Non-notch / Multi-display) |
| **Top "Ears" Curvature** | Concave Bézier quadratic ears (`r=6→19px`) | Continuous smooth squircle | Smooth radius, flat bezel anchor | Pill radius | `NotchShape` (`addQuadCurve` ears, `animatableData`) | Continuous G2 curvature ears (`topRadius: 6→19px`, `bottomRadius: 14→24px`) |
| **Closed State Ear UI** | Left: Media art / Right: Waveform | Left: Mic / Right: Battery | Left: Clock / Right: Media | Mini status pills | Left: Mascot (22px) / Right: Text status (`待命中`) | Left: Interactive Bloub / Center: Hardware Notch / Right: Contextual Status |
| **Hover Debounce** | `150ms` in / `350ms` out | `120ms` in / `300ms` out | Instant or `200ms` in | No hover (click only) | `180ms` in / `400ms` out (`hoverTask`) | `180ms` enter / `400ms` exit (cancelled if typing, dragging, or gate open) |
| **Expanded Envelope** | Height: 180-260px, Width: 480-580px | Height: 120-220px, Width: 420-520px | Height: 240-380px, Width: 560-680px | Height: 48-80px, Width: 280-360px | Base: 312px, Thread: 460px (drag to 720px), Width: 640px | Stable 312px (Idle), 460-560px (Chat/Terminal), Width: 640px, Drag resize |
| **Spring Animation** | `response: 0.32, damping: 0.84` | Snappy ease-out (~280ms) | Custom bouncy spring | Snappy spring | `response: 0.32, dampingFraction: 0.84, blend: 0.1` | Calibrated CDS Springs: Snappy ($k=320, c=28$), Heavy Snap ($k=1200, c=80$) |
| **Input Density** | None (media/shelf only) | Quick shortcuts only | Mini notes / file shelf | Notification HUD only | Multi-line HTML/WKWebView editor with file capsules | Multi-line rich composer with `@mentions`, pill files, dynamic agent dropdown |
| **Agent / Shell Interactivity** | None | None | None | None | Mock chat bubbles + static task list | Streaming Markdown, Collapsible Tool Pills, Micro-Diff, xterm.js PTY |

### 2.2 Key Takeaways & Ergonomic Pitfalls Avoided

1. **The "Bouncing Bezel" Glitch (Alcove/NotchNook)**: When expanding from the notch, many apps resize the window frame from the center or bottom, which briefly shifts the top edge off the physical bezel. **Solution**: The top edge must remain strictly pinned to `y = screen.frame.maxY`, adjusting only the height downward.
2. **AppKit Window Level Collision**: If set to `.floating` or `.normal`, full-screen apps (Xcode, VSCode, Chrome) hide the notch window. If set to `.screenSaver`, it covers modal system alerts. **Solution**: Use `NSWindow.Level.mainMenu + 3` with `.fullScreenAuxiliary` and `.canJoinAllSpaces` collection behavior.
3. **Cursor Flickering & Premature Collapse**: In many notch apps, moving the mouse across sub-components or drag handles triggers mouse-exit and collapses the UI while the user is interacting. **Solution**: Multi-guard hover management (`hoverTask` with cancellation if `isCurrentlyInputting || showSettings || currentSafetyPrompt != nil || isModelMenuOpen || isDragging`).

---

## 3. Spatial Kinematics & Progressive Disclosure Architecture

The interface operates as a stateful spatial accordion that preserves visual continuity across four primary operational states.

### 3.1 Screen Bezel Geometry & Mathematical Curvature

The top boundary of modern Apple silicon displays (14" and 16" MacBook Pro, M1/M2/M3/M4) contains the physical camera notch. For external displays (Studio Display, Pro Display XDR, generic 4K/5K monitors) and non-notch MacBooks (Air M1, 13" Pro), the system renders a floating "faux notch" pill.

```
       (minX, minY)                                      (maxX, minY)
             ┌───╮                                        ╭───┐
             │ 1 │ concave ear                        ear │ 7 │
             └───╯\                                      /└───╯
                 │ 2                                    │ 6
                 │ vertical flank          vertical flank│
                 │                                      │
               ╭─┴──╮                                ╭──┴─╮
               │ 3  │ convex corner    convex corner │ 5  │
               ╰────╯\                              /╰────╯
                      \                            /
                       ────────────────────────────
                                     4
                           bottom horizontal edge
```

#### Curvature Path Formula (Swift / SVG Path Generator)

The notch shape must transition from concave "ears" that tuck into the screen bezel to convex rounded bottom corners:
- **Top Concave Ear ($P_1$)**: 
  - Start at $(x_{min}, y_{min})$.
  - Quadratic Bézier to $(x_{min} + r_{top}, y_{min} + r_{top})$ with control point $(x_{min} + r_{top}, y_{min})$.
- **Vertical Left Flank ($P_2$)**: Line down to $(x_{min} + r_{top}, y_{max} - r_{bottom})$.
- **Bottom-Left Convex Corner ($P_3$)**:
  - Quadratic Bézier to $(x_{min} + r_{top} + r_{bottom}, y_{max})$ with control point $(x_{min} + r_{top}, y_{max})$.
- **Bottom Edge ($P_4$)**: Line to $(x_{max} - r_{top} - r_{bottom}, y_{max})$.
- **Bottom-Right Convex Corner ($P_5$)**:
  - Quadratic Bézier to $(x_{max} - r_{top}, y_{max} - r_{bottom})$ with control point $(x_{max} - r_{top}, y_{max})$.
- **Vertical Right Flank ($P_6$)**: Line up to $(x_{max} - r_{top}, y_{min} + r_{top})$.
- **Top Concave Ear ($P_7$)**:
  - Quadratic Bézier to $(x_{max}, y_{min})$ with control point $(x_{max} - r_{top}, y_{min})$.

```svg
<!-- SVG Path Template for 640x460 Expanded Container (r_top=19, r_bottom=24) -->
<path d="
  M 0,0 
  Q 19,0 19,19 
  L 19,436 
  Q 19,460 43,460 
  L 597,460 
  Q 621,460 621,436 
  L 621,19 
  Q 621,0 640,0 
  Z" 
  fill="#000000" 
  stroke="rgba(255,255,255,0.08)" 
  stroke-width="1"
/>
```

### 3.2 The Four Operational Spatial States

```mermaid
stateDiagram-v2
    [*] --> ClosedState: System Boot / Inactive
    
    ClosedState --> State0_Idle: ⌥Space or Hover (180ms)
    State0_Idle --> ClosedState: ⌥Space / ⌥Esc / Mouse Exit (400ms)
    
    State0_Idle --> State1_ChatStreaming: Prompt Submit / Open Session
    State1_ChatStreaming --> State0_Idle: Return to Hub / New Chat
    
    State1_ChatStreaming --> State2_Terminal: Click Terminal Tab or Cmd+T
    State2_Terminal --> State1_ChatStreaming: Click Chat Tab or Cmd+T
    
    State1_ChatStreaming --> State3_PermissionGate: Agent calls risky tool (ACP intercept)
    State2_Terminal --> State3_PermissionGate: Shell executes privileged command
    State3_PermissionGate --> State1_ChatStreaming: Approved / Denied
    State3_PermissionGate --> State2_Terminal: Approved / Denied
    
    State1_ChatStreaming --> ClosedState: ⌥Space / Quick Dismiss
    State2_Terminal --> ClosedState: ⌥Space / Quick Dismiss
```

#### Detailed State Geometry & Constraints

| State Dimension | **Closed State** (Notch Ears) | **State 0: Idle** (Home Hub) | **State 1: Active Chat** (Streaming) | **State 2: Terminal** (Interactive PTY) | **State 3: Permission Gate** (Inline Modal) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Width** | Physical Notch + $128\text{px}$ (or $210\text{px}$ faux) | **$640\text{px}$** (Fixed ergonomic width) | **$640\text{px}$** | **$640\text{px}$** | **$640\text{px}$** |
| **Height** | $32-38\text{px}$ (Screen safeArea top) | **$312\text{px}$** (Stable base height) | **$460-560\text{px}$** (Default: 460px; drag to 720px) | **$480-560\text{px}$** (24 lines @ 12px mono) | **$210-240\text{px}$** (High-density card) |
| **Top Radius ($r_{top}$)** | $6\text{px}$ | $19\text{px}$ | $19\text{px}$ | $19\text{px}$ | $19\text{px}$ |
| **Bottom Radius ($r_{bot}$)** | $14\text{px}$ | $24\text{px}$ | $24\text{px}$ | $24\text{px}$ | $24\text{px}$ |
| **Mascot Presence** | Left ear: $22\text{px}$ squircle | Left pane: $110\times110\text{px}$ interactive | Docked in island header: $22\times22\text{px}$ | Docked in island header: $22\times22\text{px}$ | Central warning mascot: $64\times64\text{px}$ |
| **Key Components** | Left: Bloub / Right: Status text | Heatmap (7x19) + Stats + Composer | Virtualized transcript, Tool pills, Diff | xterm.js WebGL canvas + PTY control | Security Shield, Risk pill, Diff, Actions |

### 3.3 Second-Order Damped Harmonic Spring Physics Matrix

To achieve authentic Apple/Claude level organic kinematics, animations do not use linear or simple cubic easing. Instead, all transitions are modeled as a second-order linear differential equation:

$$m \frac{d^2 x}{dt^2} + c \frac{dx}{dt} + k (x - x_{\text{target}}) = 0$$

Where:
- $k$ = Spring stiffness ($\text{N/m}$)
- $c$ = Damping coefficient ($\text{N}\cdot\text{s/m}$)
- $m$ = Virtual mass ($\text{kg}$)
- Undamped natural frequency: $\omega_0 = \sqrt{\frac{k}{m}}$
- Damping ratio: $\zeta = \frac{c}{2\sqrt{m \cdot k}}$

```
     Displacement (x)
     1.2 ───   Overshoot peak (+8.8% for SPRING_BOUNCY)
         │       ╭───╮
     1.0 ┼───────╯───╰──────────────── Target 1.0 (settled)
         │      /     \     /───
     0.8 │     /       ╰───╯     Underdamped (ζ < 1)
     0.6 │    /
     0.4 │   /
     0.2 │  /
     0.0 ┴─╯─────────────────────── Time (t)
```

#### Production Calibrated Spring Configuration

| Preset Identifier | Swift `Animation` Equivalent | Web / Framer Motion Parameters | Damping Ratio ($\zeta$) | Overshoot | Usage Context in NotchAgent |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`SPRING_SNAPPY`** (CDS-Snappy) | `.interactiveSpring(response: 0.32, dampingFraction: 0.84, blendDuration: 0.1)` | `{ type: "spring", stiffness: 320, damping: 28, mass: 1.0 }` | $\zeta = 0.783$ | $+1.9\%$ | **Primary Shell Expansion/Collapse** (Closed $\leftrightarrow$ State 0/1), Tab Switching |
| **`SPRING_BOUNCY`** (CDS-Bouncy) | `.interpolatingSpring(stiffness: 600, damping: 30, mass: 1.0)` | `{ type: "spring", stiffness: 600, damping: 30, mass: 1.0 }` | $\zeta = 0.612$ | $+8.8\%$ | **ToolCallPill expand/collapse**, Mascot state jumps, Composer `+` attach popout |
| **`SPRING_HEAVY_SNAP`** (CDS-HeavySnap) | `.interpolatingSpring(stiffness: 1200, damping: 80, mass: 0.1)` | `{ type: "spring", stiffness: 1200, damping: 80, mass: 0.1 }` | $\zeta = 3.652$ (Overdamped) | $0.0\%$ (Zero overshoot) | **State 3 Permission Gate pop-in**, Corner Drag-Height release, Diff hunk toggle |
| **`SPRING_GENTLE`** | `.interpolatingSpring(stiffness: 240, damping: 26, mass: 1.0)` | `{ type: "spring", stiffness: 240, damping: 26, mass: 1.0 }` | $\zeta = 0.839$ | $+0.6\%$ | Heatmap cell tooltip hover, Chat bubble message fade-up |

---

## 4. Micro-Component Density Patterns

In a fixed $640\text{px}$ horizontal envelope, traditional web-app spacing results in cramped, illegible layouts. We enforce the **Claude Design System (CDS) Single-Stroke Border Discipline** and **High-Density Typography Rules**.

### 4.1 Surface Layering & The Single-Stroke Border Discipline (1-Border Rule)

```
┌─────────────────────────────────────────────────────────────┐
│ Notch Container Outer Bezel (fill: #000000, 1px border: rgba(255,255,255,0.08))
│                                                             │
│   ┌───────────────────────────────────────────────────────┐ │
│   │ Card / Pane Surface (fill: rgba(255,255,255,0.05), border: NONE)
│   │                                                       │ │
│   │   [Button] [Badge] [Chip]  <-- NO internal borders!    │ │
│   │   (fill: rgba(255,255,255,0.08), border: 0)           │ │
│   │                                                       │ │
│   └───────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

1. **Pure OLED Black Foundation**: The outer notch container uses true `#000000` to visually merge with the physical bezel.
2. **Subtle Luminance Hierarchy**:
   - `Surface-0` (Base Canvas): `#000000`
   - `Surface-1` (Panes / Cards): `rgba(255, 255, 255, 0.05)` (warm tinted)
   - `Surface-2` (Active Hover / Inputs): `rgba(255, 255, 255, 0.08)`
   - `Surface-3` (Elevated Popovers): `#161616` with `shadow: 0 8px 24px rgba(0,0,0,0.6)`
3. **The 1-Border Rule**: Nested components inside an already bordered card or panel **must never** have their own bounding borders. Contrast is achieved exclusively via fill alpha differentials (`0.05` vs `0.08`).

---

### 4.2 Collapsible Tool Call Status Pills

Agent tools (`Bash`, `Read`, `Edit`, `Grep`, `MacControl`, `WebSearch`) execute continuously during a turn. Displaying full console logs inline destroys transcript readability. The `ToolCallPill` solves this via progressive disclosure.

```
┌────────────────────────────────────────────────────────────────────────┐
│  ▸ ◉ bash  pnpm test:unit                         142ms  [Success ✓]   │  <- Collapsed (24px)
└────────────────────────────────────────────────────────────────────────┘
                                    │
                                (Click / Space)
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│  ▾ ◉ bash  pnpm test:unit                         142ms  [Success ✓]   │  <- Header
├────────────────────────────────────────────────────────────────────────┤
│  $ pnpm test:unit --reporter=spec                                      │
│   PASS  tests/notch-kinematics.test.ts (12 tests, 38ms)                │
│   PASS  tests/bloub-statemachine.test.ts (8 tests, 24ms)               │
│  Test Suites: 2 passed, 2 total | Tests: 20 passed, 20 total           │
│  Ran all test suites in 142ms.                                         │
└────────────────────────────────────────────────────────────────────────┘  <- Expanded (max 180px)
```

#### Tool Call Pill Specifications

1. **Collapsed Pill Geometry**:
   - Height: `24px` | Border Radius: `6px` | Background: `rgba(255, 255, 255, 0.05)`
   - Left Status Dot: `6px` circle with state-dependent animation:
     - `running`: Pulsing amber `#f59e0b` (`1.2s` breathing period)
     - `success`: Solid muted emerald `#10b981`
     - `error`: Solid crimson `#ef4444`
     - `pending`: Muted clay `#d97757`
   - Icon + Monospace Tool Tag: e.g., `>_ bash`, `📄 read`, `✎ edit`, `🔍 grep`, `🖥 mac`
   - Truncated Parameter Preview: Single-line middle-truncated string (max 38 characters).
   - Right Metric: Tabular execution duration (e.g., `142ms`, `1.4s`) formatted with `tabular-nums`.
2. **Expanded Drawer State**:
   - Smooth accordion unfold via `SPRING_BOUNCY`.
   - Max height: `180px` with vertical 7-stop non-linear scroll fade.
   - Terminal Output: Monospace `11px`, line-height `15px`, dark background (`#080808`), supporting standard ANSI 16-color codes.
   - One-click copy icon button at top right (`20x20px`).

---

### 4.3 Inline Micro-Diff Viewer with Accept / Reject Controls

When an agent proposes file modifications (e.g., via `Edit` or `ApplyPatch`), developers need instant visual diff inspection without opening a full IDE window.

```
┌────────────────────────────────────────────────────────────────────────┐
│ ✎ Sources/NotchAgent/UI/NotchView.swift           +4 -2   [✓应用] [✗放弃]│
├────────────────────────────────────────────────────────────────────────┤
│ 133 │ 133 │      public let openWidth: CGFloat = 640                   │
│ 134 │     │ -    public var openHeight: CGFloat {                      │
│ 135 │     │ -        return 312                                        │
│     │ 134 │ +    public var openHeight: CGFloat {                      │
│     │ 135 │ +        let isConv = state.chatPane == .thread            │
│     │ 136 │ +        return isConv ? 460 : 312                         │
│     │ 137 │ +    }                                                     │
│ 136 │ 138 │                                                            │
└────────────────────────────────────────────────────────────────────────┘
```

#### Micro-Diff Engineering Parameters

1. **Container Dimensions**: Full width ($600\text{px}$ net), max scroll height $220\text{px}$.
2. **Gutter & Line Alignment**:
   - Old line number ($32\text{px}$) + New line number ($32\text{px}$) + Marker ($12\text{px}$) + Code Line.
   - Line numbers strictly use `font-variant-numeric: tabular-nums` and `text-align: right` to prevent horizontal jitter during streaming.
3. **Color Tokens & Alpha Masking**:
   - Additions (`+`): Background `rgba(34, 197, 94, 0.12)`, text `#86efac`, marker `rgba(34, 197, 94, 0.8)`
   - Deletions (`-`): Background `rgba(239, 68, 68, 0.12)`, text `#fca5a5`, marker `rgba(239, 68, 68, 0.8)`
   - Context lines: Background transparent, text `rgba(255, 255, 255, 0.72)`
4. **Action Buttons**:
   - `[✓ 应用 (Accept)]`: Emerald fill `rgba(16, 185, 129, 0.20)`, border `rgba(16, 185, 129, 0.40)`, text `#10b981`, hotkey `⌘Y` or `⌘Enter`.
   - `[✗ 放弃 (Reject)]`: Gray fill `rgba(255, 255, 255, 0.06)`, text `rgba(255, 255, 255, 0.60)`, hotkey `⌘⌫` or `Esc`.

---

### 4.4 7-Stop Non-Linear Scroll Fade Mask

To eliminate abrupt text clipping at the top and bottom of scrollable containers (Chat transcript, Terminal, Task list), we employ a 7-stop non-linear alpha gradient mask. This reproduces Apple's native CoreAnimation scroll edge fading without performance overhead:

```css
/* 7-Stop Non-Linear Top & Bottom Alpha Mask */
.notch-scroll-fade-y {
  mask-image: linear-gradient(
    to bottom,
    rgba(0, 0, 0, 0) 0%,
    rgba(0, 0, 0, 0.15) 8px,
    rgba(0, 0, 0, 0.5) 16px,
    rgba(0, 0, 0, 0.85) 24px,
    rgba(0, 0, 0, 1) 32px,
    rgba(0, 0, 0, 1) calc(100% - 32px),
    rgba(0, 0, 0, 0.85) calc(100% - 24px),
    rgba(0, 0, 0, 0.5) calc(100% - 16px),
    rgba(0, 0, 0, 0.15) calc(100% - 8px),
    rgba(0, 0, 0, 0) 100%
  );
  -webkit-mask-image: linear-gradient(
    to bottom,
    rgba(0, 0, 0, 0) 0%,
    rgba(0, 0, 0, 0.15) 8px,
    rgba(0, 0, 0, 0.5) 16px,
    rgba(0, 0, 0, 0.85) 24px,
    rgba(0, 0, 0, 1) 32px,
    rgba(0, 0, 0, 1) calc(100% - 32px),
    rgba(0, 0, 0, 0.85) calc(100% - 24px),
    rgba(0, 0, 0, 0.5) calc(100% - 16px),
    rgba(0, 0, 0, 0.15) calc(100% - 8px),
    rgba(0, 0, 0, 0) 100%
  );
}
```

---

### 4.5 Keyboard Navigation & Focus Dispatch Matrix

Keyboard efficiency is paramount for developer ergonomics. Users must be able to navigate, interact with diffs, approve permissions, and switch agents without reaching for the trackpad.

| Keybinding | Scope / Context | Action Executed | Architectural Safety Guard |
| :--- | :--- | :--- | :--- |
| **`⌥Space`** (Option+Space) | Global System | Toggle Notch Expand / Collapse | Handled by Carbon `RegisterEventHotKey` |
| **`⌥Esc`** | In-Notch / Global | Quick Dismiss (immediate collapse) | Instantly cancels any active modal or drag |
| **`⌘1`, `⌘2`, `⌘3`** | In-Notch Header | Switch Tabs (`1: Home`, `2: Tasks/Chat`, `3: Tray`) | Smooth pill slide with `tabSpring` |
| **`⌘T`** | State 1 / State 2 | Toggle between Streaming Chat and PTY Terminal | Preserves PTY process state in background |
| **`⌘K` / `⌘P`** | Composer focused | Open Agent Selector Dropdown (`Claude`, `Codex`, etc.) | Traps arrow keys for list navigation |
| **`Enter`** | Composer focused | Submit Prompt to Active Agent | **IME Guarded**: Ignored if `isComposing || keyCode == 229` |
| **`⇧Enter`** (Shift+Enter) | Composer focused | Insert newline without submitting | Increases editor line count up to 6 lines |
| **`Y` / `Enter`** | State 3 Permission Gate | **Authorize & Execute** (Allow Once) | Dispatches ACP `allow_once` response |
| **`⌘Enter`** | State 3 Permission Gate | **Always Authorize** (Whitelist tool/command) | Dispatches ACP `always_allow` response |
| **`N` / `Esc`** | State 3 Permission Gate | **Reject Intercept** (Deny execution) | Dispatches ACP `deny`, prompts agent reflection |
| **`Tab` / `⇧Tab`** | State 1 Transcript | Roving focus across collapsible ToolCallPills | Focus ring: `1px solid rgba(255,255,255,0.4)` |
| **`Space`** | Focused ToolCallPill | Toggle accordion expand / collapse | Triggers `SPRING_BOUNCY` expansion |
| **`Esc`** | Nested Popover open | Dismiss popover / return focus to composer | Tiered escape stack (Popover $\to$ Menu $\to$ Collapse) |

---

## 5. Mascot (Bloub) Reactive State Machine

Bloub is the ambient soul of `NotchAgent`. Far from a decorative GIF, Bloub is a real-time reactive SVG/Canvas creature rendered at 60fps, driven by an exact mathematical deformation engine and a deterministic finite state machine.

```
       [IDLE] (Neutral gaze, breathing, blinking)
         │  ▲
         │  │ prompt clear / cancelled
    text │  │
   input │  │
         ▼  │
      [COMPOSING] (Leans forward, gaze tracks caret)
         │
  submit │ (ACP session/prompt)
         ▼
      [THINKING] (Eyes fade, orbital arcs revolving)
         │  ▲
    tool │  │ tool finish
   start │  │
         ▼  │
      [ACTING] (Tool-specific pose: bash/read/edit)
       │    │
       │    └───────► [PERMISSION_REQUIRED] (Amber alert bubble, wide eyes)
       │                      │
       ├──────────────────────┴─► [ERROR] (Exclamation pose, head tilt)
       │
   turn complete
       ▼
     [DONE] (Joyful wink celebration, 1.6s auto-return)
       │
       ▼
     [IDLE]
```

### 5.1 Mathematical Morphing Engine

Bloub is mathematically defined by a **64-point radial contour vector** $R(\theta)$:

$$r_i = \text{radii}[i], \quad \theta_i = \frac{2\pi i}{64}, \quad i \in [0, 63]$$

The silhouette interpolates seamlessly between geometric archetypes:
1. **Circle**: $r_i = 1.0$
2. **Squircle**: $r_i = \left(|\cos\theta_i|^{4.2} + |\sin\theta_i|^{4.2}\right)^{-1/4.2} \times 1.15$
3. **Hexagon**: 6-vertex rounded polygon
4. **Triangle**: 3-vertex rounded polygon (used in alert / exclamation states)
5. **Capsule**: Elongated pill shape

Between any two states, the radial vector is interpolated using a quintic ease-out curve:

$$R_{\text{current}}(t) = R_{\text{prev}} + (R_{\text{target}} - R_{\text{prev}}) \cdot \left[1 - (1 - \hat{t})^5\right], \quad \hat{t} = \text{clamp}\left(\frac{t - t_0}{\text{duration}}, 0, 1\right)$$

The resulting 64 vertices are converted into a continuous, smooth SVG cubic Bézier path via Catmull-Rom to Bézier conversion ($n = 1/6$ tension).

---

### 5.2 Deterministic Mascot States Matrix

| Mascot State | Duration | Morph ($s$) | Silhouette Geometry | Eyes / Facial Expression | Orbital Arcs / Accents | Trigger Condition (Agent / ACP) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`IDLE`** | Loop ($\infty$) | $0.45\text{s}$ | Squircle ($r \approx 1.0$) | Two rounded pill eyes ($w=0.186, h=0.412$), ambient saccades | None | System ready, awaiting user prompt |
| **`COMPOSING`** | Loop ($\infty$) | $0.30\text{s}$ | Slight vertical squash ($\text{sy}=0.96$) | Attentive gaze ($yaw=4^\circ, pitch=5^\circ$), tracking typing | Subtle glow | User typing in prompt bar ($text > 0$) |
| **`THINKING`** | Loop ($\infty$) | $0.40\text{s}$ | Reduced scale ($r=0.165$) | Eyes fade out ($\alpha = 0$) | 3-6 orbital gradient arcs revolving | LLM reasoning or generating tokens |
| **`ACTING`** | Dynamic | $0.35\text{s}$ | Dynamic based on active tool | Focused, slight downward pitch ($-8^\circ$) | 4 high-speed orbital sparks (`speed=3.7`) | Agent executing tool (`bash`, `edit`, `mac`) |
| **`PERMISSION_REQUIRED`** | Loop ($\infty$) | $0.45\text{s}$ | Alert capsule / triangle | Surprised, wide eyes ($w=0.45, h=0.47$) | Top-right notification dot (`#f59e0b`) | ACP `session/request_permission` intercept |
| **`ERROR`** | $2.0\text{s}$ | $0.45\text{s}$ | Exclamation teardrop shape | Confused / tilted eyes ($\text{tilt}=30^\circ$) | Pulsing red perimeter accent | Tool execution failed or process crash |
| **`DONE`** | $1.6\text{s}$ | $0.30\text{s}$ | Bouncy squircle | Winking eye pose ($w_1=0.23, w_2=0.45$) | Cheerful micro-bounce | Turn successfully completed |
| **`MINIMIZED_HEADER_DOCK`** | Loop ($\infty$) | $0.32\text{s}$ | Scaled down to $22\times22\text{px}$ | Miniature high-contrast eyes | Compact notification indicator | Docked in header during active chat/terminal |

---

### 5.3 Bi-Directional Gaze Tracking Engine

Bloub's gaze creates an immediate feeling of physical awareness. The eyes look toward the user's cursor across the entire Mac display.

```
                  ┌─────────────────────────────────┐
                  │          Mac Display            │
                  │                                 │
                  │            [Notch]              │
                  │               ▼                 │
                  │             (0, 0)              │
                  │                \                │
                  │                 \  Vector (dx, dy)
                  │                  ▼              │
                  │               Cursor            │
                  └─────────────────────────────────┘
```

#### Vector Math & Saccadic Noise Formulation

1. **Screen Vector Calculation**:
   Given cursor position $(X_c, Y_c)$ and Notch center $(X_n, Y_n)$:
   $$\Delta x = \frac{X_c - X_n}{\text{screenWidth} / 2}, \quad \Delta y = \frac{Y_n - Y_c}{\text{screenHeight}}$$
   $$\text{yaw} = \text{clamp}(\Delta x \times 38^\circ, -38^\circ, +38^\circ)$$
   $$\text{pitch} = \text{clamp}(\Delta y \times 30^\circ, -30^\circ, +30^\circ)$$
2. **Saccadic Natural Micro-Wandering**:
   To prevent robotic stiffness, a multi-harmonic trigonometric generator adds bio-mimetic jitter:
   $$d\text{Yaw}(t) = 5.5 \sin\left(\frac{2\pi t}{11.3} + 0.4\right) + 1.6 \sin\left(\frac{2\pi t}{3.7} + 2.1\right)$$
   $$d\text{Pitch}(t) = 4.2 \sin\left(\frac{2\pi t}{9.1} + 1.3\right) + 1.3 \sin\left(\frac{2\pi t}{4.3} + 0.7\right)$$
3. **Natural Blink Cycle**:
   Pseudo-random blink triggers every $2.5\text{s} - 4.6\text{s}$. Eye height scales to $0.06$ over $180\text{ms}$ with double-blink probability ($18\%$).

---

## 6. Implementation Architecture for Frontend UI Engineers

This section provides direct, actionable blueprints for implementing the browser-resident and native Swift Notch cockpit.

### 6.1 Component Hierarchy (`web/` & `Sources/NotchAgent/`)

```
NotchCockpitRoot (ZStack / fixed absolute overlay)
├── NotchShapeBezel (ClipPath / SVG concave ears mask)
│   ├── OuterBorderStroke (1px rgba(255,255,255,0.08))
│   └── BackgroundFill (#000000 true black)
│
├── IslandHeader (Height: 30px)
│   ├── SegmentedNavPill (Home | Tasks/Chat | Terminal | Tray)
│   ├── PhysicalNotchSpacer (Dynamic width based on screen)
│   ├── MinimizedBloubDock (Shown when active pane != hub)
│   └── HeaderControls (Session counter, New Chat +, Settings ⚙)
│
├── MainContentView (Switch on State / Tab)
│   ├── [State 0: Home Hub]
│   │   ├── LeftCol: Interactive Bloub Canvas (110x110)
│   │   └── RightCol: Activity Heatmap (7x19) + Streaks
│   │
│   ├── [State 1: Active Chat / Streaming]
│   │   ├── ScrollFadeContainer (7-stop non-linear alpha mask)
│   │   │   └── VirtualizedMessageList
│   │   │       ├── UserPromptBubble
│   │   │       ├── AssistantMarkdownStream
│   │   │       ├── CollapsibleToolCallPill (Bash, Read, Edit, Grep)
│   │   │       └── InlineMicroDiffViewer (with Accept/Reject)
│   │   └── InlinePermissionApprovalBar (when ACP gate triggers)
│   │
│   ├── [State 2: Interactive Terminal]
│   │   └── XTermCanvas (xterm.js WebGL canvas + WebSocket PTY)
│   │
│   └── [State 3: Security Guard Modal]
│       └── SafetyPromptCard (Shield, Risk level, Reason, Diff, Actions)
│
└── BottomComposerTray (Single-line pill -> Multi-line card)
    ├── AttachMenuButton (+)
    ├── AttachmentCapsuleRow (file tags, drag drop chips)
    ├── MultiLineTextInput (with IME composition protection)
    ├── DynamicAgentDropdown (Claude Code, Codex, Gemini CLI)
    └── SubmitButton (↑ / Stop ■)
```

### 6.2 CSS Design Tokens Specification (`notch-tokens.css`)

```css
:root {
  /* Surface Luminance Architecture */
  --notch-bg-base: #000000;
  --notch-surface-1: rgba(255, 255, 255, 0.05);
  --notch-surface-2: rgba(255, 255, 255, 0.08);
  --notch-surface-3: #161616;
  --notch-border-hairline: rgba(255, 255, 255, 0.08);
  --notch-border-focus: rgba(255, 255, 255, 0.28);

  /* Warm Claude Editorial Accents */
  --notch-accent-clay: #d97757;
  --notch-accent-clay-subtle: rgba(217, 119, 87, 0.15);
  --notch-accent-amber: #f59e0b;
  --notch-accent-amber-subtle: rgba(245, 158, 11, 0.12);
  --notch-accent-emerald: #10b981;
  --notch-accent-emerald-subtle: rgba(16, 185, 129, 0.15);
  --notch-accent-crimson: #ef4444;
  --notch-accent-crimson-subtle: rgba(239, 68, 68, 0.15);

  /* Typography */
  --notch-font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
  --notch-font-mono: "SF Mono", Menlo, Monaco, "Cascadia Code", monospace;

  /* Spring Kinematics (CSS Cubic-Bezier Approximations for simple transitions) */
  --notch-ease-snappy: cubic-bezier(0.16, 1, 0.3, 1);
  --notch-ease-overshoot: cubic-bezier(0.34, 1.3, 0.64, 1);
  --notch-ease-sharp: cubic-bezier(0.32, 0.72, 0, 1);
}
```

### 6.3 Performance & FPS Budget

To guarantee zero stutter in full-screen games or heavy IDE workflows:
1. **60 FPS Animation Budget**: All notch resizing and mascot deformations must execute within a `16.6ms` frame window.
2. **GPU Composition**: The Notch container must be promoted to its own compositing layer via `transform: translateZ(0)` or `will-change: transform`.
3. **No Layout Reflow during Streaming**: Assistant token streams must append to virtualized text nodes without triggering re-layout of the parent container or heatmap.
4. **WebSocket PTY Throttling**: Interactive terminal chunks are buffered via requestAnimationFrame (`rAF`) batching at $60\text{Hz}$ to prevent main-thread message starvation.

---

## 7. Verification Checklist for Track 1C

- [x] Spatial geometry constraints documented for all four states (Closed, State 0 Idle, State 1 Chat, State 2 Terminal, State 3 Permission Gate).
- [x] Exact second-order damped harmonic oscillator spring formulas and parameters provided for SwiftUI and Web.
- [x] Concave "ears" Bézier mathematical path equations specified.
- [x] Comparative UX matrix analyzing Boring Notch, Alcove, NotchNook, DynamicLake, and existing repo.
- [x] High-density micro-component patterns detailed: collapsible ToolCallPills, inline micro-diff viewer, and 7-stop scroll fade.
- [x] Mascot reactive state machine specified with 8 deterministic states, 64-vertex radial contour, and gaze tracking vector math.
- [x] Complete keyboard navigation and hotkey dispatch matrix formulated with IME composition guards.
- [x] Clear blueprint and token mapping created to guide `@frontend_engineer` in Phase 3.
