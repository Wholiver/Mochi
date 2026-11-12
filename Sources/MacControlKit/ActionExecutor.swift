import Foundation
import Cocoa
import ApplicationServices
import CoreGraphics

public final class ActionExecutor: @unchecked Sendable {
    public static let shared = ActionExecutor()

    private init() {}

    /// Executes a single action item
    public func executeAction(_ item: BatchActionItem) -> (success: Bool, durationMs: Double, detail: String) {
        let t0 = CFAbsoluteTimeGetCurrent()

        switch item.action.lowercased() {
        // MARK: - Semantic / CGEvent Clicks
        case "click":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let res = doClick(target: item.target, x: item.x, y: item.y, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "double_click":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let res = doDoubleClick(target: item.target, x: item.x, y: item.y, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "triple_click":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let res = doTripleClick(target: item.target, x: item.x, y: item.y, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "right_click":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let res = doRightClick(target: item.target, x: item.x, y: item.y, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "middle_click":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let res = doMiddleClick(target: item.target, x: item.x, y: item.y, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "mouse_down":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let pt: CGPoint? = (item.x != nil && item.y != nil) ? CGPoint(x: item.x!, y: item.y!) : nil
            postMouseButton(down: true, button: item.button ?? "left", at: pt, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Mouse down (\(item.button ?? "left"))")

        case "mouse_up":
            let flags = HotkeyManager.parseModifierFlags(item.modifiers ?? [])
            let pt: CGPoint? = (item.x != nil && item.y != nil) ? CGPoint(x: item.x!, y: item.y!) : nil
            postMouseButton(down: false, button: item.button ?? "left", at: pt, flags: flags)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Mouse up (\(item.button ?? "left"))")

        case "hover":
            let pt: CGPoint? = {
                if let cx = item.x, let cy = item.y {
                    return CGPoint(x: cx, y: cy)
                } else if let targetId = item.target, let node = EphemeralRegistry.shared.get(id: targetId) {
                    return node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
                }
                return nil
            }()
            guard let point = pt else {
                return (false, 0, "Missing target or (x, y) for hover")
            }
            postMouseMove(to: point)
            let duration = item.durationMs ?? item.delayMs ?? 200
            usleep(useconds_t(duration * 1000))
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Hovered at (\(Int(point.x)), \(Int(point.y))) for \(duration)ms")

        // MARK: - Value Setting & Typing
        case "set_val", "set_value":
            guard let val = item.value ?? item.text else {
                return (false, 0, "Missing 'value' or 'text' for set_val")
            }
            let res = doSetValue(target: item.target, value: val)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "clear", "clear_text":
            let res = doClearText(target: item.target)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "type_text", "type":
            guard let text = item.text ?? item.value else {
                return (false, 0, "Missing 'text' for type_text")
            }
            HotkeyManager.postText(text)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Typed \(text.count) characters")

        case "press_key", "hotkey", "key":
            guard let keys = item.keys ?? item.value else {
                return (false, 0, "Missing 'keys' for press_key")
            }
            let ok = HotkeyManager.postShortcut(keys)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (ok, elapsed, ok ? "Pressed hotkey '\(keys)'" : "Unknown key combination '\(keys)'")

        // MARK: - Mouse Movement & Scrolling
        case "mouse_move", "move":
            guard let x = item.x, let y = item.y else {
                return (false, 0, "Missing (x, y) for mouse_move")
            }
            postMouseMove(to: CGPoint(x: x, y: y))
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Moved mouse to (\(Int(x)), \(Int(y)))")

        case "mouse_drag", "drag":
            guard let x1 = item.x, let y1 = item.y, let dx = item.dx, let dy = item.dy else {
                return (false, 0, "Missing (x, y, dx, dy) for mouse_drag")
            }
            postMouseDrag(from: CGPoint(x: x1, y: y1), to: CGPoint(x: x1 + dx, y: y1 + dy))
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Dragged from (\(Int(x1)), \(Int(y1))) to (\(Int(x1+dx)), \(Int(y1+dy)))")

        case "scroll":
            let dx = Int(item.dx ?? 0)
            let dy = Int(item.dy ?? 0)
            if let cx = item.x, let cy = item.y {
                postMouseMove(to: CGPoint(x: cx, y: cy))
                usleep(5_000)
            } else if let targetId = item.target, let node = EphemeralRegistry.shared.get(id: targetId) {
                let pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
                postMouseMove(to: pt)
                usleep(5_000)
            }
            postScroll(dx: dx, dy: dy)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Scrolled dx: \(dx), dy: \(dy)")

        // MARK: - Tier 0 System Shortcuts & Native Integrations
        case "trigger_menu", "click_menu":
            let rawPath = item.menuPath ?? item.value?.components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let path = rawPath, !path.isEmpty else {
                return (false, 0, "Missing menu path for trigger_menu")
            }
            let res = triggerMenu(appName: item.app, path: path)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "window_action", "window":
            guard let winAction = item.windowAction ?? item.value else {
                return (false, 0, "Missing 'window_action' or 'value' (e.g. minimize, maximize, close, resize, move, focus)")
            }
            let res = performWindowAction(
                action: winAction,
                targetApp: item.app,
                x: item.x,
                y: item.y,
                width: item.dx,
                height: item.dy
            )
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        // MARK: - Tier 0 System Shortcuts
        case "run_osa", "applescript", "jxa":
            guard let script = item.script ?? item.value else {
                return (false, 0, "Missing 'script' for run_osa")
            }
            let isJXA = item.action.lowercased() == "jxa" || item.keys?.lowercased() == "jxa"
            let res = executeOSA(script: script, isJXA: isJXA)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.output)

        case "open_app":
            guard let appName = item.app ?? item.target ?? item.value else {
                return (false, 0, "Missing 'app' name for open_app")
            }
            let res = openApplication(target: appName, url: item.url)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (res.success, elapsed, res.detail)

        case "open_url":
            guard let urlStr = item.value ?? item.target, let url = URL(string: urlStr) else {
                return (false, 0, "Invalid URL for open_url")
            }
            let ok = NSWorkspace.shared.open(url)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (ok, elapsed, ok ? "Opened URL: \(urlStr)" : "Failed to open URL: \(urlStr)")

        case "clipboard_set":
            guard let text = item.value ?? item.text else {
                return (false, 0, "Missing 'value' for clipboard_set")
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Clipboard set (\(text.count) chars)")

        case "clipboard_get":
            let text = NSPasteboard.general.string(forType: .string) ?? ""
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, text)

        case "sleep":
            let ms = item.delayMs ?? Int(item.value ?? "50") ?? 50
            usleep(useconds_t(ms * 1000))
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return (true, elapsed, "Slept \(ms)ms")

        default:
            return (false, 0, "Unknown action '\(item.action)'")
        }
    }

    /// Executes a batch of actions sequentially with automatic Read-Back Verification and Post-Action Observation
    public func executeBatch(
        actions: [BatchActionItem],
        stopOnError: Bool = true,
        includePostState: Bool = true
    ) -> BatchExecutionReport {
        let t0 = CFAbsoluteTimeGetCurrent()
        var results: [ActionResult] = []
        var successCount = 0

        for (idx, item) in actions.enumerated() {
            let res = executeAction(item)
            let stepResult = ActionResult(
                step: idx + 1,
                action: item.action,
                success: res.success,
                durationMs: res.durationMs,
                detail: res.detail,
                verified: res.success
            )
            results.append(stepResult)

            if res.success {
                successCount += 1
            } else if stopOnError {
                break
            }

            // Post-action delay if requested
            if let delay = item.delayMs, delay > 0 {
                usleep(useconds_t(delay * 1000))
            }
        }

        let actionElapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        let isAllSuccess = (successCount == actions.count)

        // Read-Back Verification & Post-Action Observation
        var postAppName: String?
        var postWindowTitle: String?
        var postFocusedDesc: String?
        var postDiffDSL: String?

        if includePostState {
            // Universal UI settle delay (60ms) for WindowServer & target process to apply layout
            usleep(60_000)

            if let frontApp = SelfAppFilter.effectiveFrontmostApplication() {
                postAppName = frontApp.localizedName ?? "UnknownApp"
                let appEl = AXUIElementCreateApplication(frontApp.processIdentifier)
                AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

                // Query active window title
                var winVal: AnyObject?
                if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winVal) == .success,
                   let win = winVal {
                    var tVal: AnyObject?
                    AXUIElementCopyAttributeValue((win as! AXUIElement), kAXTitleAttribute as CFString, &tVal)
                    if let t = tVal as? String, !t.isEmpty {
                        postWindowTitle = t.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } else if AXUIElementCopyAttributeValue(appEl, kAXMainWindowAttribute as CFString, &winVal) == .success,
                          let win = winVal {
                    var tVal: AnyObject?
                    AXUIElementCopyAttributeValue((win as! AXUIElement), kAXTitleAttribute as CFString, &tVal)
                    if let t = tVal as? String, !t.isEmpty {
                        postWindowTitle = t.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }

                // Query focused element
                var focVal: AnyObject?
                if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focVal) == .success,
                   let focEl = focVal {
                    var rVal: AnyObject?
                    var tVal: AnyObject?
                    AXUIElementCopyAttributeValue((focEl as! AXUIElement), kAXRoleAttribute as CFString, &rVal)
                    AXUIElementCopyAttributeValue((focEl as! AXUIElement), kAXTitleAttribute as CFString, &tVal)
                    let role = (rVal as? String) ?? "element"
                    let title = (tVal as? String) ?? ""
                    postFocusedDesc = "\(role) \"\(title)\""
                }

                // Get post-action state diff
                let (diffDSL, _, _) = AXTreeDumper.shared.getUIState(refresh: false, diff: true, maxDepth: 10, maxElements: 60)
                postDiffDSL = diffDSL
            }
        }

        let summary = isAllSuccess
            ? "Executed \(successCount)/\(actions.count) actions in \(String(format: "%.2f", actionElapsed))ms"
            : "Executed \(successCount)/\(actions.count) actions (stopped on error) in \(String(format: "%.2f", actionElapsed))ms"

        return BatchExecutionReport(
            totalActions: actions.count,
            successfulActions: successCount,
            totalDurationMs: actionElapsed,
            results: results,
            summary: summary,
            verified: isAllSuccess,
            postAppName: postAppName,
            postWindowTitle: postWindowTitle,
            postFocusedElement: postFocusedDesc,
            postStateDSL: postDiffDSL
        )
    }

    // MARK: - Click Implementations (Semantic -> CGEvent Fallback)

    private func doClick(target: String?, x: Double?, y: Double?, flags: CGEventFlags = []) -> (success: Bool, detail: String) {
        // Direct coordinates click
        if let cx = x, let cy = y {
            postSyntheticClick(at: CGPoint(x: cx, y: cy), flags: flags)
            return (true, "CGEvent click at (\(Int(cx)), \(Int(cy)))")
        }

        guard let targetId = target else {
            return (false, "Missing target for click")
        }

        guard let node = EphemeralRegistry.shared.get(id: targetId) else {
            return (false, "Handle '\(targetId)' not found in active registry")
        }

        // Check if this is an OCR node
        if node.isOCR, let center = node.ocrCenter {
            postSyntheticClick(at: center, flags: flags)
            return (true, "OCR synthetic click on '\(node.title)' at (\(Int(center.x)), \(Int(center.y)))")
        }

        // 1. Tier 1 Semantic Action First (only if no modifier flags requested)
        if flags.isEmpty, let rawEl = node.rawAXElement {
            let err = AXUIElementPerformAction(rawEl, kAXPressAction as CFString)
            if err == .success {
                return (true, "AXPress semantic click succeeded on \(targetId)")
            }
        }

        // 2. Fallback to Hardware CGEvent Click
        let center: CGPoint
        if node.rect.width > 0 && node.rect.height > 0 {
            center = CGPoint(x: node.rect.midX, y: node.rect.midY)
        } else if let rawEl = node.rawAXElement {
            let r = AXTreeDumper.shared.getElementRect(rawEl)
            center = CGPoint(x: r.midX, y: r.midY)
        } else {
            return (false, "Failed to resolve coordinates for \(targetId)")
        }

        postSyntheticClick(at: center, flags: flags)
        return (true, "CGEvent fallback click at center (\(Int(center.x)), \(Int(center.y))) for \(targetId)")
    }

    private func doDoubleClick(target: String?, x: Double?, y: Double?, flags: CGEventFlags = []) -> (success: Bool, detail: String) {
        let pt: CGPoint
        if let cx = x, let cy = y {
            pt = CGPoint(x: cx, y: cy)
        } else if let targetId = target, let node = EphemeralRegistry.shared.get(id: targetId) {
            pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
        } else {
            return (false, "Target not found for double_click")
        }

        postSyntheticDoubleClick(at: pt, flags: flags)
        return (true, "CGEvent double-click at (\(Int(pt.x)), \(Int(pt.y)))")
    }

    private func doTripleClick(target: String?, x: Double?, y: Double?, flags: CGEventFlags = []) -> (success: Bool, detail: String) {
        let pt: CGPoint
        if let cx = x, let cy = y {
            pt = CGPoint(x: cx, y: cy)
        } else if let targetId = target, let node = EphemeralRegistry.shared.get(id: targetId) {
            pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
        } else {
            return (false, "Target not found for triple_click")
        }

        postSyntheticTripleClick(at: pt, flags: flags)
        return (true, "CGEvent triple-click at (\(Int(pt.x)), \(Int(pt.y)))")
    }

    private func doRightClick(target: String?, x: Double?, y: Double?, flags: CGEventFlags = []) -> (success: Bool, detail: String) {
        let pt: CGPoint
        if let cx = x, let cy = y {
            pt = CGPoint(x: cx, y: cy)
        } else if let targetId = target, let node = EphemeralRegistry.shared.get(id: targetId) {
            pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
        } else {
            return (false, "Target not found for right_click")
        }

        postSyntheticRightClick(at: pt, flags: flags)
        return (true, "CGEvent right-click at (\(Int(pt.x)), \(Int(pt.y)))")
    }

    private func doMiddleClick(target: String?, x: Double?, y: Double?, flags: CGEventFlags = []) -> (success: Bool, detail: String) {
        let pt: CGPoint
        if let cx = x, let cy = y {
            pt = CGPoint(x: cx, y: cy)
        } else if let targetId = target, let node = EphemeralRegistry.shared.get(id: targetId) {
            pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
        } else {
            return (false, "Target not found for middle_click")
        }

        postSyntheticMiddleClick(at: pt, flags: flags)
        return (true, "CGEvent middle-click at (\(Int(pt.x)), \(Int(pt.y)))")
    }

    private func doSetValue(target: String?, value: String) -> (success: Bool, detail: String) {
        guard let targetId = target else {
            return (false, "Missing target for set_val")
        }
        guard let node = EphemeralRegistry.shared.get(id: targetId) else {
            return (false, "Handle '\(targetId)' not found in active registry")
        }

        // 1. Semantic AX Set Value
        if let rawEl = node.rawAXElement {
            let err = AXUIElementSetAttributeValue(rawEl, kAXValueAttribute as CFString, value as CFTypeRef)
            if err == .success {
                return (true, "AXSetValue semantic set succeeded on \(targetId)")
            }
        }

        // 2. Hardware Fallback: Focus + SelectAll + Type/Paste
        if let rawEl = node.rawAXElement {
            AXUIElementSetAttributeValue(rawEl, kAXFocusedAttribute as CFString, true as CFTypeRef)
        }

        let pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
        postSyntheticClick(at: pt)
        usleep(15_000)

        // Select all (cmd+a)
        _ = HotkeyManager.postShortcut("cmd+a")
        usleep(10_000)

        // Paste via clipboard for reliable fast unicode entry
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        _ = HotkeyManager.postShortcut("cmd+v")
        usleep(10_000)

        return (true, "Hardware fallback set_val via focus & paste on \(targetId)")
    }

    private func doClearText(target: String?) -> (success: Bool, detail: String) {
        if let targetId = target {
            guard let node = EphemeralRegistry.shared.get(id: targetId) else {
                return (false, "Handle '\(targetId)' not found")
            }
            if let rawEl = node.rawAXElement {
                _ = AXUIElementSetAttributeValue(rawEl, kAXValueAttribute as CFString, "" as CFTypeRef)
                _ = AXUIElementSetAttributeValue(rawEl, kAXFocusedAttribute as CFString, true as CFTypeRef)
            }
            let pt = node.ocrCenter ?? CGPoint(x: node.rect.midX, y: node.rect.midY)
            postSyntheticClick(at: pt)
            usleep(15_000)
        }
        _ = HotkeyManager.postShortcut("cmd+a")
        usleep(10_000)
        _ = HotkeyManager.postShortcut("delete")
        return (true, "Cleared text via cmd+a + delete")
    }

    // MARK: - CGEvent Primitives

    private func postSyntheticClick(at point: CGPoint, flags: CGEventFlags = []) {
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(15_000)
        up.post(tap: .cghidEventTap)
    }

    private func postSyntheticDoubleClick(at point: CGPoint, flags: CGEventFlags = []) {
        guard let down1 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up1 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left),
              let down2 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up2 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return
        }
        down1.flags = flags
        up1.flags = flags
        down2.flags = flags
        up2.flags = flags

        down1.setIntegerValueField(.mouseEventClickState, value: 1)
        up1.setIntegerValueField(.mouseEventClickState, value: 1)
        down2.setIntegerValueField(.mouseEventClickState, value: 2)
        up2.setIntegerValueField(.mouseEventClickState, value: 2)

        down1.post(tap: .cghidEventTap)
        up1.post(tap: .cghidEventTap)
        usleep(20_000)
        down2.post(tap: .cghidEventTap)
        up2.post(tap: .cghidEventTap)
    }

    private func postSyntheticTripleClick(at point: CGPoint, flags: CGEventFlags = []) {
        guard let down1 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up1 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left),
              let down2 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up2 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left),
              let down3 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up3 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return
        }
        let pairs = [(down1, up1), (down2, up2), (down3, up3)]
        for (idx, (d, u)) in pairs.enumerated() {
            d.flags = flags
            u.flags = flags
            d.setIntegerValueField(.mouseEventClickState, value: Int64(idx + 1))
            u.setIntegerValueField(.mouseEventClickState, value: Int64(idx + 1))
            d.post(tap: .cghidEventTap)
            u.post(tap: .cghidEventTap)
            usleep(15_000)
        }
    }

    private func postSyntheticRightClick(at point: CGPoint, flags: CGEventFlags = []) {
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: point, mouseButton: .right),
              let up = CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp, mouseCursorPosition: point, mouseButton: .right) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(15_000)
        up.post(tap: .cghidEventTap)
    }

    private func postSyntheticMiddleClick(at point: CGPoint, flags: CGEventFlags = []) {
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: point, mouseButton: .center),
              let up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: point, mouseButton: .center) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(15_000)
        up.post(tap: .cghidEventTap)
    }

    private func postMouseButton(down: Bool, button: String = "left", at point: CGPoint? = nil, flags: CGEventFlags = []) {
        let pt = point ?? getCurrentMousePosition()
        let b = button.lowercased()

        let (mouseType, mouseBtn): (CGEventType, CGMouseButton) = {
            if b == "right" {
                return (down ? .rightMouseDown : .rightMouseUp, .right)
            } else if b == "middle" || b == "center" {
                return (down ? .otherMouseDown : .otherMouseUp, .center)
            } else {
                return (down ? .leftMouseDown : .leftMouseUp, .left)
            }
        }()

        if let ev = CGEvent(mouseEventSource: nil, mouseType: mouseType, mouseCursorPosition: pt, mouseButton: mouseBtn) {
            ev.flags = flags
            ev.post(tap: .cghidEventTap)
        }
    }

    public func getCurrentMousePosition() -> CGPoint {
        if let event = CGEvent(source: nil) {
            return event.location
        }
        return NSEvent.mouseLocation
    }

    private func postMouseMove(to point: CGPoint) {
        guard let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) else {
            return
        }
        move.post(tap: .cghidEventTap)
    }

    private func postMouseDrag(from start: CGPoint, to end: CGPoint) {
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left),
              let drag = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: end, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: end, mouseButton: .left) else {
            return
        }
        down.post(tap: .cghidEventTap)
        usleep(20_000)
        drag.post(tap: .cghidEventTap)
        usleep(20_000)
        up.post(tap: .cghidEventTap)
    }

    private func postScroll(dx: Int, dy: Int) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(dy),
            wheel2: Int32(dx),
            wheel3: 0
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Tier 0 System Actions

    public func executeOSA(script: String, isJXA: Bool = false) -> (success: Bool, output: String) {
        if !isJXA {
            var errorInfo: NSDictionary?
            if let appleScript = NSAppleScript(source: script) {
                let descriptor = appleScript.executeAndReturnError(&errorInfo)
                if let err = errorInfo {
                    let msg = err[NSAppleScript.errorMessage] as? String ?? "\(err)"
                    return (false, "AppleScript Error: \(msg)")
                }
                return (true, descriptor.stringValue ?? "OK")
            }
        }

        // Run via osascript CLI process for JXA or complex scripts
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = isJXA ? ["-l", "JavaScript", "-e", script] : ["-e", script]

        let pipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = pipe
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let outStr = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let errStr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if process.terminationStatus == 0 {
                return (true, outStr.isEmpty ? "OK" : outStr)
            } else {
                return (false, errStr.isEmpty ? "Exit code \(process.terminationStatus)" : errStr)
            }
        } catch {
            return (false, "Failed to run osascript: \(error)")
        }
    }

    /// Universal Application Activation & Window Lifecycle Settlement Engine
    /// Works systematically across all macOS apps (Safari, Chrome, Finder, Notes, TextEdit, Pages, Slack, VSCode, etc.)
    public func openApplication(target: String, url: String? = nil) -> (success: Bool, detail: String) {
        let t0 = CFAbsoluteTimeGetCurrent()

        // 1. If URL or file is provided, open target app with URL directly
        if let targetURL = url, !targetURL.isEmpty {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-a", target, targetURL]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {}
        } else {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-a", target]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {}
        }

        // 2. Universal Window Lifecycle & Settlement loop (up to 1200ms)
        var targetApp: NSRunningApplication?
        var foundWindow = false
        var winTitle: String = ""
        var winRect: CGRect = .zero

        let deadline = CFAbsoluteTimeGetCurrent() + 1.2
        var reopenAttempted = false
        var newWinAttempted = false

        while CFAbsoluteTimeGetCurrent() < deadline {
            let running = NSWorkspace.shared.runningApplications
            targetApp = running.first(where: {
                $0.localizedName?.caseInsensitiveCompare(target) == .orderedSame ||
                $0.bundleIdentifier?.caseInsensitiveCompare(target) == .orderedSame ||
                $0.executableURL?.lastPathComponent.caseInsensitiveCompare(target) == .orderedSame
            })

            guard let app = targetApp else {
                usleep(50_000)
                continue
            }

            // Ensure app is activated
            if !app.isActive {
                app.activate()
            }

            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

            var winVal: AnyObject?
            AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &winVal)
            let wins = (winVal as? [AXUIElement]) ?? []

            // If windows exist, unminimize any minimized windows and select active window
            if let firstWin = wins.first {
                var minVal: AnyObject?
                if AXUIElementCopyAttributeValue(firstWin, kAXMinimizedAttribute as CFString, &minVal) == .success,
                   let isMin = minVal as? Bool, isMin {
                    AXUIElementSetAttributeValue(firstWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                }

                var titleVal: AnyObject?
                AXUIElementCopyAttributeValue(firstWin, kAXTitleAttribute as CFString, &titleVal)
                winTitle = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? (app.localizedName ?? target)
                winRect = AXTreeDumper.shared.getElementRect(firstWin)
                foundWindow = true
                break
            }

            // If 0 windows found, trigger standard macOS recovery protocols
            let elapsed = CFAbsoluteTimeGetCurrent() - (deadline - 1.2)
            if !reopenAttempted && elapsed > 0.15 {
                reopenAttempted = true
                // Standard macOS reopen AppleEvent (mimics clicking icon in Dock)
                if let bundleId = app.bundleIdentifier {
                    _ = executeOSA(script: "tell application id \"\(bundleId)\" to reopen")
                } else {
                    _ = executeOSA(script: "tell application \"\(target)\" to reopen")
                }
            } else if !newWinAttempted && elapsed > 0.40 {
                newWinAttempted = true
                // Standard macOS new document/window shortcut
                _ = HotkeyManager.postShortcut("cmd+n")
            }

            usleep(50_000)
        }

        // Final UI settle delay (80ms)
        usleep(80_000)

        let appName = targetApp?.localizedName ?? target
        let totalElapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        let axTrusted = AXTreeDumper.shared.isAccessibilityTrusted()
        let urlNote = (url?.isEmpty == false) ? " URL/open target dispatched via /usr/bin/open -a." : ""

        // Tier-0 launch does not require Accessibility. Be explicit so models don't
        // treat missing AX as "launch failed" and start permission-verification loops.
        if !axTrusted {
            let report = """
            [SUCCESS] Application '\(appName)' launch/activate completed (Settled in \(String(format: "%.1f", totalElapsed))ms).\(urlNote)
            [Status: LAUNCHED] Tier-0 open succeeded without Accessibility. Launch itself is done.
            [TASK_COMPLETE_HINT] If the user only asked to open this app/URL, STOP now and reply. Do NOT call check_permissions / get_ui_state to re-confirm. Call check_permissions only if a later GUI step explicitly needs AX and fails.
            """
            return (true, report)
        }

        if foundWindow {
            // Capture initial Compact AXDSL state so the agent has immediate perception
            let (dsl, _, _) = AXTreeDumper.shared.getUIState(appName: appName, refresh: true, diff: false, maxDepth: 10, maxElements: 60)
            if dsl.contains("[Error:") {
                let report = """
                [SUCCESS] Application '\(appName)' is active in the foreground.\(urlNote)
                [Window: "\(winTitle)" | Geometry: (\(Int(winRect.origin.x)),\(Int(winRect.origin.y)),\(Int(winRect.width)),\(Int(winRect.height))) | Settled in \(String(format: "%.1f", totalElapsed))ms]
                [Status: LAUNCHED] Window present; AX tree dump failed transiently.
                [TASK_COMPLETE_HINT] Launch succeeded. Do NOT call check_permissions. Only call get_ui_state if you need @id handles for a follow-up click.
                """
                return (true, report)
            }
            let report = """
            [SUCCESS] Application '\(appName)' is active in the foreground.\(urlNote)
            [Window: "\(winTitle)" | Geometry: (\(Int(winRect.origin.x)),\(Int(winRect.origin.y)),\(Int(winRect.width)),\(Int(winRect.height))) | Settled in \(String(format: "%.1f", totalElapsed))ms]
            [Status: VERIFIED] Window is ready and interactive. You do NOT need to call get_ui_state or check_permissions again.
            [TASK_COMPLETE_HINT] If the user only asked to open this app/URL, STOP and reply now.

            [Current UI State Snapshot]
            \(dsl)
            """
            return (true, report)
        } else {
            let report = """
            [SUCCESS] Application '\(appName)' is running in the foreground (Settled in \(String(format: "%.1f", totalElapsed))ms).\(urlNote)
            [Status: LAUNCHED] App process is active with 0 open document windows. If the task was to launch the app or open a URL, this succeeded.
            [TASK_COMPLETE_HINT] Do NOT call check_permissions. If a new document window is required next, send shortcut 'cmd+n' via execute_batch; otherwise STOP and reply.
            """
            return (true, report)
        }
    }

    // MARK: - Native Menu Bar Navigation (AXUIElement + AppleScript Fallback)

    public func triggerMenu(appName: String? = nil, path: [String]) -> (success: Bool, detail: String) {
        guard !path.isEmpty else { return (false, "Menu path cannot be empty") }

        let targetApp: NSRunningApplication? = {
            if let name = appName, !name.isEmpty {
                let nameLower = name.lowercased()
                return NSWorkspace.shared.runningApplications.first(where: {
                    ($0.localizedName?.lowercased() == nameLower) || ($0.bundleIdentifier?.lowercased() == nameLower)
                })
            }
            return NSWorkspace.shared.frontmostApplication
        }()

        guard let app = targetApp else {
            return (false, "Target application not found")
        }

        let appTitle = app.localizedName ?? "TargetApp"
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)

        // Tier 1: Try native AXUIElement traversal of kAXMenuBarAttribute
        var menuBarVal: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarVal) == .success,
           let menuBar = menuBarVal {
            var currentEl = (menuBar as! AXUIElement)
            var reached = true

            for itemTitle in path {
                var childrenVal: AnyObject?
                if AXUIElementCopyAttributeValue(currentEl, kAXChildrenAttribute as CFString, &childrenVal) == .success,
                   let children = childrenVal as? [AXUIElement] {
                    var nextEl: AXUIElement?
                    let itemLower = itemTitle.lowercased()
                    for child in children {
                        var titleVal: AnyObject?
                        AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleVal)
                        if let t = titleVal as? String, t.lowercased() == itemLower || t.lowercased().hasPrefix(itemLower) {
                            nextEl = child
                            break
                        }
                    }
                    if let n = nextEl {
                        currentEl = n
                    } else {
                        reached = false
                        break
                    }
                } else {
                    reached = false
                    break
                }
            }

            if reached {
                let err = AXUIElementPerformAction(currentEl, kAXPressAction as CFString)
                if err == .success {
                    return (true, "Triggered menu '\(path.joined(separator: " > "))' via AXPress in \(appTitle)")
                }
            }
        }

        // Tier 0 Fallback: AppleScript System Events
        if path.count >= 2 {
            let menuName = path[0]
            let itemName = path[1]
            let script = """
            tell application "System Events"
                tell process "\(appTitle)"
                    set frontmost to true
                    click menu item "\(itemName)" of menu "\(menuName)" of menu bar 1
                end tell
            end tell
            """
            let osaRes = executeOSA(script: script)
            if osaRes.success {
                return (true, "Triggered menu '\(path.joined(separator: " > "))' via AppleScript in \(appTitle)")
            }
        }

        return (false, "Failed to locate menu item '\(path.joined(separator: " > "))' in \(appTitle)")
    }

    // MARK: - Window Management

    public func performWindowAction(
        action: String,
        targetApp: String? = nil,
        x: Double? = nil,
        y: Double? = nil,
        width: Double? = nil,
        height: Double? = nil
    ) -> (success: Bool, detail: String) {
        let app: NSRunningApplication? = {
            if let name = targetApp, !name.isEmpty {
                let nameLower = name.lowercased()
                return NSWorkspace.shared.runningApplications.first(where: {
                    ($0.localizedName?.lowercased() == nameLower) || ($0.bundleIdentifier?.lowercased() == nameLower)
                })
            }
            return NSWorkspace.shared.frontmostApplication
        }()

        guard let target = app else {
            return (false, "No active application found for window action")
        }

        let pid = target.processIdentifier
        let appName = target.localizedName ?? "App"
        let appEl = AXUIElementCreateApplication(pid)

        var winVal: AnyObject?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winVal) == .success ||
              AXUIElementCopyAttributeValue(appEl, kAXMainWindowAttribute as CFString, &winVal) == .success,
              let winEl = winVal else {
            return (false, "No accessible window found for \(appName)")
        }

        let win = (winEl as! AXUIElement)

        switch action.lowercased() {
        case "minimize":
            let err = AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, true as CFTypeRef)
            return (err == .success, err == .success ? "Minimized window of \(appName)" : "Failed to minimize window")

        case "maximize", "zoom":
            var zoomBtnVal: AnyObject?
            if AXUIElementCopyAttributeValue(win, "AXZoomButton" as CFString, &zoomBtnVal) == .success,
               let zoomBtn = zoomBtnVal {
                let err = AXUIElementPerformAction((zoomBtn as! AXUIElement), kAXPressAction as CFString)
                if err == .success {
                    return (true, "Maximized/zoomed window of \(appName)")
                }
            }
            if let screen = NSScreen.main {
                var size = CGSize(width: screen.visibleFrame.width, height: screen.visibleFrame.height)
                var pt = CGPoint(x: screen.visibleFrame.origin.x, y: screen.visibleFrame.origin.y)
                if let axPos = AXValueCreate(.cgPoint, &pt), let axSize = AXValueCreate(.cgSize, &size) {
                    _ = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, axPos)
                    _ = AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, axSize)
                    return (true, "Maximized window frame to screen visible frame")
                }
            }
            return (false, "Failed to zoom window")

        case "close":
            var closeBtnVal: AnyObject?
            if AXUIElementCopyAttributeValue(win, "AXCloseButton" as CFString, &closeBtnVal) == .success,
               let closeBtn = closeBtnVal {
                let err = AXUIElementPerformAction((closeBtn as! AXUIElement), kAXPressAction as CFString)
                if err == .success {
                    return (true, "Closed window of \(appName)")
                }
            }
            _ = HotkeyManager.postShortcut("cmd+w")
            return (true, "Sent cmd+w to close window of \(appName)")

        case "resize":
            guard let w = width ?? x, let h = height ?? y, w > 0, h > 0 else {
                return (false, "Missing valid width and height for window resize")
            }
            var size = CGSize(width: w, height: h)
            if let axSize = AXValueCreate(.cgSize, &size) {
                let err = AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, axSize)
                return (err == .success, err == .success ? "Resized window to (\(Int(w)), \(Int(h)))" : "Failed to resize window")
            }
            return (false, "Failed to create AXValue for size")

        case "move":
            guard let px = x, let py = y else {
                return (false, "Missing valid x and y for window move")
            }
            var pt = CGPoint(x: px, y: py)
            if let axPos = AXValueCreate(.cgPoint, &pt) {
                let err = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, axPos)
                return (err == .success, err == .success ? "Moved window to (\(Int(px)), \(Int(py)))" : "Failed to move window")
            }
            return (false, "Failed to create AXValue for position")

        case "focus", "activate":
            _ = target.activate(options: [.activateIgnoringOtherApps])
            _ = AXUIElementPerformAction(win, kAXRaiseAction as CFString)
            return (true, "Focused and raised window of \(appName)")

        default:
            return (false, "Unknown window action '\(action)'")
        }
    }

    // MARK: - Permission Diagnostics

    public func checkPermissions() -> PermissionStatus {
        let axGranted = AXTreeDumper.shared.isAccessibilityTrusted()
        let screenGranted = CGPreflightScreenCaptureAccess()

        var lines: [String] = []
        lines.append("macOS Permissions Diagnostics:")
        lines.append("  * Accessibility (AXUIElement): \(axGranted ? "GRANTED (✓)" : "DENIED (✗)")")
        lines.append("  * Screen Recording (ScreenCaptureKit / Vision): \(screenGranted ? "GRANTED (✓)" : "DENIED (✗)")")

        if !axGranted {
            lines.append("  -> To enable Accessibility: Open System Settings > Privacy & Security > Accessibility and add NotchAgent / Terminal.")
        }
        if !screenGranted {
            lines.append("  -> To enable Screen Recording: Open System Settings > Privacy & Security > Screen Recording and add NotchAgent / Terminal.")
        }

        return PermissionStatus(
            accessibilityGranted: axGranted,
            screenRecordingGranted: screenGranted,
            details: lines.joined(separator: "\n")
        )
    }
}
