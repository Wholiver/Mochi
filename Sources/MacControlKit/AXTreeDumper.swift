import Foundation
import Cocoa
import ApplicationServices

public final class AXTreeDumper: @unchecked Sendable {
    public static let shared = AXTreeDumper()

    private let standardAttrs: CFArray = [
        kAXRoleAttribute as CFString,         // 0
        kAXTitleAttribute as CFString,        // 1
        kAXValueAttribute as CFString,        // 2
        kAXDescriptionAttribute as CFString,  // 3
        kAXPositionAttribute as CFString,     // 4
        kAXSizeAttribute as CFString,         // 5
        kAXEnabledAttribute as CFString,      // 6
        kAXFocusedAttribute as CFString,      // 7
        kAXChildrenAttribute as CFString      // 8
    ] as CFArray

    private init() {}

    /// Checks whether macOS Accessibility permissions are granted
    public func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    /// Main entry point to get UI state as Compact AXDSL
    /// - Parameters:
    ///   - targetAppName: Optional target application name or bundle ID (activates/inspects directly)
    ///   - refresh: If true, ignore previous snapshot and return full tree
    ///   - diff: If true, returns incremental diff if available
    ///   - maxDepth: Max traversal depth (default 12)
    ///   - maxElements: Max elements to include (default 80, ensuring strictly < 400 tokens)
    public func getUIState(
        appName targetAppName: String? = nil,
        refresh: Bool = false,
        diff: Bool = true,
        maxDepth: Int = 12,
        maxElements: Int = 80
    ) -> (dsl: String, snapshot: StatePerceptionSnapshot?, durationMs: Double) {
        let t0 = CFAbsoluteTimeGetCurrent()

        if !isAccessibilityTrusted() {
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            let msg = "[Error: macOS Accessibility permission not granted. Please enable NotchAgent / Terminal in System Settings > Privacy & Security > Accessibility]"
            return (msg, nil, elapsed)
        }

        let frontApp: NSRunningApplication? = {
            // Never perceive NotchAgent's own notch UI as the target desktop app.
            let resolved = SelfAppFilter.resolveTargetApplication(targetAppName)
            if let matched = resolved,
               let target = targetAppName, !target.isEmpty,
               !SelfAppFilter.isSelf(app: matched) {
                _ = matched.activate(options: [.activateIgnoringOtherApps])
            }
            return resolved
        }()

        guard let app = frontApp else {
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return ("[App: None | Error: No frontmost or target application found]", nil, elapsed)
        }

        if SelfAppFilter.isSelf(app: app) {
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return ("[App: skipped | Notice: NotchAgent self UI is filtered from perception]", nil, elapsed)
        }

        let pid = app.processIdentifier
        let appName = app.localizedName ?? "UnknownApp"
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

        // 1. Locate the active/focused window
        var winElement: AXUIElement?
        var winVal: AnyObject?

        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winVal) == .success,
           let w = winVal {
            winElement = (w as! AXUIElement)
        } else if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &winVal) == .success,
                  let w = winVal {
            winElement = (w as! AXUIElement)
        } else if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &winVal) == .success,
                  let wins = winVal as? [AXUIElement], let first = wins.first {
            winElement = first
        }

        // If no window found, check for minimized windows or send reopen AppleEvent
        if winElement == nil {
            if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &winVal) == .success,
               let wins = winVal as? [AXUIElement], !wins.isEmpty {
                for win in wins {
                    var minVal: AnyObject?
                    if AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minVal) == .success,
                       let isMin = minVal as? Bool, isMin {
                        AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                    }
                }
                winElement = wins.first
            } else {
                // Try quick reopen AppleEvent
                if let bundleId = app.bundleIdentifier {
                    _ = ActionExecutor.shared.executeOSA(script: "tell application id \"\(bundleId)\" to reopen")
                } else {
                    _ = ActionExecutor.shared.executeOSA(script: "tell application \"\(appName)\" to reopen")
                }
                usleep(100_000)
                if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winVal) == .success,
                   let w = winVal {
                    winElement = (w as! AXUIElement)
                } else if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &winVal) == .success,
                          let wins = winVal as? [AXUIElement], let first = wins.first {
                    winElement = first
                }
            }
        }

        guard let activeWin = winElement else {
            let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            let msg = """
            [App: \(appName) | Status: Running with 0 active windows]
            [Notice: Application '\(appName)' is active in the foreground but currently has no open document/web windows. If your goal was to launch the app or open a URL, it is already running. If you need a new window, use 'open_app' with a URL or press 'cmd+n'.]
            """
            return (msg, nil, elapsed)
        }

        // 2. Window title and rect
        var titleVal: AnyObject?
        AXUIElementCopyAttributeValue(activeWin, kAXTitleAttribute as CFString, &titleVal)
        let winTitle = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? appName

        let winRect = getElementRect(activeWin)

        // 3. Traversal with aggressive pruning and single-call IPC
        var collectedNodes: [UIElementNode] = []
        var idCounter = 1

        // Check for attached modal sheets / dialogs and traverse first
        var sheetsVal: AnyObject?
        if AXUIElementCopyAttributeValue(activeWin, "AXSheets" as CFString, &sheetsVal) == .success,
           let sheets = sheetsVal as? [AXUIElement] {
            for sheet in sheets {
                traverseFast(
                    element: sheet,
                    winRect: winRect,
                    depth: 0,
                    maxDepth: maxDepth,
                    maxElements: maxElements,
                    idCounter: &idCounter,
                    collected: &collectedNodes
                )
            }
        }

        traverseFast(
            element: activeWin,
            winRect: winRect,
            depth: 0,
            maxDepth: maxDepth,
            maxElements: maxElements,
            idCounter: &idCounter,
            collected: &collectedNodes
        )

        let snapshot = StatePerceptionSnapshot(
            appName: appName,
            appPID: pid,
            windowTitle: winTitle,
            windowRect: winRect,
            nodes: collectedNodes,
            timestamp: CFAbsoluteTimeGetCurrent()
        )

        let prevSnapshot = EphemeralRegistry.shared.getLastSnapshot()
        EphemeralRegistry.shared.reset(with: snapshot)

        let resultDSL: String
        if !refresh && diff && prevSnapshot != nil {
            resultDSL = snapshot.diff(against: prevSnapshot)
        } else {
            resultDSL = snapshot.toDSL()
        }

        let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        return (resultDSL, snapshot, elapsed)
    }

    // MARK: - Fast Traversal & Aggressive Pruning

    private func traverseFast(
        element: AXUIElement,
        winRect: CGRect,
        depth: Int,
        maxDepth: Int,
        maxElements: Int,
        idCounter: inout Int,
        collected: inout [UIElementNode]
    ) {
        if depth > maxDepth || collected.count >= maxElements {
            return
        }

        // Single IPC batch call for all attributes and children
        var valuesRef: CFArray?
        let err = AXUIElementCopyMultipleAttributeValues(element, standardAttrs, [], &valuesRef)
        guard err == .success, let vals = valuesRef as? [AnyObject], vals.count > 8 else {
            return
        }

        let rawRole = (vals[0] as? String) ?? "unknown"

        // 1. Rect check & Offscreen Pruning
        var rect = CGRect.zero
        if CFGetTypeID(vals[4]) == AXValueGetTypeID() && CFGetTypeID(vals[5]) == AXValueGetTypeID() {
            var pt = CGPoint.zero
            var sz = CGSize.zero
            AXValueGetValue(vals[4] as! AXValue, .cgPoint, &pt)
            AXValueGetValue(vals[5] as! AXValue, .cgSize, &sz)
            rect = CGRect(origin: pt, size: sz)
        } else {
            rect = getElementRect(element)
        }

        if rect.width <= 0 || rect.height <= 0 {
            return
        }

        // Prune if completely outside visible window
        if winRect.width > 0 && winRect.height > 0 {
            if rect.maxX < winRect.minX || rect.minX > winRect.maxX ||
               rect.maxY < winRect.minY || rect.minY > winRect.maxY {
                return
            }
        }

        // Extract title, val, desc
        let title = (vals[1] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let valStr: String? = {
            if let s = vals[2] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let n = vals[2] as? NSNumber { return n.stringValue }
            return nil
        }()
        let desc = (vals[3] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        let isContainer = [
            "AXGroup", "AXScrollArea", "AXSplitGroup", "AXPane",
            "AXWindow", "AXUnknown", "AXGenericElement", "AXLayoutArea", "AXLayoutItem"
        ].contains(rawRole)

        let hasText = (title != nil && !title!.isEmpty) ||
                      (valStr != nil && !valStr!.isEmpty) ||
                      (desc != nil && !desc!.isEmpty)

        let isInteractive = isInteractiveRole(rawRole)

        // Aggressive container flattening:
        // If it's a pure container without text or explicit interactive role, we FLATTEN it
        // and do not emit a handle, but traverse its children directly.
        let shouldEmit = (!isContainer && (hasText || isInteractive)) || (isContainer && isInteractive)

        if shouldEmit {
            var label = title ?? desc ?? ""
            if label.isEmpty && valStr != nil && !valStr!.isEmpty {
                label = valStr!
            }

            // Truncate over 80 characters
            if label.count > 80 {
                label = String(label.prefix(77)) + "..."
            }

            let roleTag = mapRoleToTag(rawRole)

            // Extract states
            var states: [String] = []

            if let isFocused = vals[7] as? Bool, isFocused {
                states.append("focused")
            }

            if let isEnabled = vals[6] as? Bool, !isEnabled {
                states.append("disabled")
            }

            if rawRole == "AXCheckBox" || rawRole == "AXRadioButton" {
                if valStr == "1" || valStr == "true" {
                    states.append("checked")
                }
            }

            var nodeVal: String? = nil
            if let v = valStr, !v.isEmpty, v != label {
                nodeVal = v.count > 80 ? String(v.prefix(77)) + "..." : v
            }

            let node = UIElementNode(
                id: "@\(idCounter)",
                role: roleTag,
                title: label,
                value: nodeVal,
                states: states,
                rect: rect,
                rawAXElement: element
            )
            collected.append(node)
            idCounter += 1
        }

        // 4. Continue traversing children directly
        if let children = vals[8] as? [AXUIElement] {
            for child in children {
                if collected.count >= maxElements { break }
                traverseFast(
                    element: child,
                    winRect: winRect,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    maxElements: maxElements,
                    idCounter: &idCounter,
                    collected: &collected
                )
            }
        }
    }

    // MARK: - Helpers

    public func getElementRect(_ element: AXUIElement) -> CGRect {
        var posVal: AnyObject?
        var sizeVal: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal)

        var point = CGPoint.zero
        var size = CGSize.zero

        if let p = posVal, CFGetTypeID(p) == AXValueGetTypeID() {
            AXValueGetValue(p as! AXValue, .cgPoint, &point)
        }
        if let s = sizeVal, CFGetTypeID(s) == AXValueGetTypeID() {
            AXValueGetValue(s as! AXValue, .cgSize, &size)
        }

        return CGRect(origin: point, size: size)
    }

    private func isInteractiveRole(_ role: String) -> Bool {
        return [
            "AXButton", "AXTextField", "AXTextArea", "AXSearchField",
            "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXComboBox",
            "AXMenuButton", "AXMenuItem", "AXLink", "AXSlider", "AXTab"
        ].contains(role)
    }

    private func mapRoleToTag(_ role: String) -> String {
        switch role {
        case "AXButton": return "btn"
        case "AXTextField", "AXTextArea", "AXSearchField": return "txt"
        case "AXCheckBox": return "chk"
        case "AXRadioButton": return "radio"
        case "AXPopUpButton", "AXComboBox": return "combo"
        case "AXMenuButton", "AXMenuItem", "AXMenuBarItem": return "menu"
        case "AXLink": return "link"
        case "AXSlider": return "slider"
        case "AXTabGroup", "AXTab": return "tab"
        case "AXStaticText": return "label"
        case "AXTable", "AXOutline": return "table"
        case "AXRow": return "row"
        case "AXCell": return "cell"
        case "AXImage": return "img"
        case "AXList": return "list"
        default:
            return role.replacingOccurrences(of: "AX", with: "").lowercased()
        }
    }

    /// Discovers all open desktop windows across running regular applications
    public func listWindows() -> [WindowInfo] {
        var result: [WindowInfo] = []
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !SelfAppFilter.isSelf(app: $0)
        }

        for app in runningApps {
            let pid = app.processIdentifier
            let appName = app.localizedName ?? "Unknown"
            let appEl = AXUIElementCreateApplication(pid)

            var mainWinVal: AnyObject?
            var mainWinEl: AXUIElement?
            if AXUIElementCopyAttributeValue(appEl, kAXMainWindowAttribute as CFString, &mainWinVal) == .success,
               let mw = mainWinVal {
                mainWinEl = (mw as! AXUIElement)
            }

            var winsVal: AnyObject?
            if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &winsVal) == .success,
               let wins = winsVal as? [AXUIElement] {
                for win in wins {
                    var titleVal: AnyObject?
                    AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleVal)
                    let title = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                    var minVal: AnyObject?
                    let isMin = (AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minVal) == .success) && ((minVal as? Bool) ?? false)

                    let isMain = (mainWinEl != nil && CFEqual(win, mainWinEl!))
                    let rect = getElementRect(win)

                    // Skip zero-size invisible helper windows
                    if rect.width > 0 && rect.height > 0 {
                        result.append(WindowInfo(
                            appName: appName,
                            appPID: pid,
                            windowTitle: title.isEmpty ? "Untitled Window" : title,
                            rect: rect,
                            isMainWindow: isMain,
                            isMinimized: isMin
                        ))
                    }
                }
            }
        }
        return result
    }

    /// Instant hit-test for UI element directly under given coordinates
    public func hitTest(point: CGPoint, appPID: pid_t? = nil) -> UIElementNode? {
        let targetPID = appPID
            ?? SelfAppFilter.effectiveFrontmostApplication()?.processIdentifier
            ?? 0
        guard targetPID != 0, !SelfAppFilter.isSelf(pid: targetPID) else { return nil }

        let appEl = AXUIElementCreateApplication(targetPID)
        var hitEl: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(appEl, Float(point.x), Float(point.y), &hitEl)
        guard err == .success, let el = hitEl else { return nil }

        var roleVal: AnyObject?
        var titleVal: AnyObject?
        var valVal: AnyObject?
        AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleVal)
        AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &titleVal)
        AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &valVal)

        let role = (roleVal as? String) ?? "unknown"
        let title = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let valStr = valVal as? String
        let rect = getElementRect(el)

        return UIElementNode(
            id: "@hit",
            role: mapRoleToTag(role),
            title: title,
            value: valStr,
            rect: rect,
            rawAXElement: el
        )
    }
}
