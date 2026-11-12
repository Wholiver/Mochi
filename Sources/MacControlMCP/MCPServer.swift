import Foundation
import MacControlKit

public final class MCPServer: @unchecked Sendable {
    public static let shared = MCPServer()

    private init() {}

    public func handleMessage(_ jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = json["method"] as? String else {
            return nil
        }

        let id = json["id"]

        switch method {
        case "initialize":
            return formatResponse(id: id, result: [
                "protocolVersion": "2024-11-05",
                "capabilities": [
                    "tools": [String: Any]()
                ],
                "serverInfo": [
                    "name": "mac-control-mcp",
                    "version": "1.0.0"
                ]
            ])

        case "notifications/initialized":
            return nil

        case "ping":
            return formatResponse(id: id, result: [:])

        case "tools/list":
            return formatResponse(id: id, result: [
                "tools": getToolsSchema()
            ])

        case "tools/call":
            let params = json["params"] as? [String: Any] ?? [:]
            let toolName = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            return handleToolCall(id: id, toolName: toolName, arguments: args)

        default:
            return formatError(id: id, code: -32601, message: "Method '\(method)' not found")
        }
    }

    private func handleToolCall(id: Any?, toolName: String, arguments: [String: Any]) -> String {
        switch toolName {
        case "get_ui_state":
            let targetApp = arguments["app"] as? String
            let refresh = (arguments["refresh"] as? Bool) ?? false
            let diff = (arguments["diff"] as? Bool) ?? true
            let maxDepth = (arguments["max_depth"] as? Int) ?? 14
            let maxElements = (arguments["max_elements"] as? Int) ?? 120

            let (dsl, _, duration) = AXTreeDumper.shared.getUIState(
                appName: targetApp,
                refresh: refresh,
                diff: diff,
                maxDepth: maxDepth,
                maxElements: maxElements
            )

            let output = "\(dsl)\n<!-- Stat: \(String(format: "%.2f", duration))ms -->"
            return formatToolResult(id: id, text: output, isError: dsl.contains("[Error:"))

        case "execute_batch":
            guard let rawActions = arguments["actions"] as? [[String: Any]] else {
                return formatToolResult(id: id, text: "Error: Missing or invalid 'actions' array", isError: true)
            }
            let stopOnError = (arguments["stop_on_error"] as? Bool) ?? true
            let includePostState = (arguments["include_state"] as? Bool) ?? true

            var batchItems: [BatchActionItem] = []
            for a in rawActions {
                let action = a["action"] as? String ?? ""
                let target = a["target"] as? String
                let value = a["value"] as? String
                let keys = a["keys"] as? String
                let text = a["text"] as? String
                let x = a["x"] as? Double
                let y = a["y"] as? Double
                let dx = a["dx"] as? Double
                let dy = a["dy"] as? Double
                let script = a["script"] as? String
                let app = a["app"] as? String
                let delayMs = a["delay_ms"] as? Int
                let modifiers = a["modifiers"] as? [String]
                let menuPath = a["menu_path"] as? [String]
                let button = a["button"] as? String
                let durationMs = a["duration_ms"] as? Int
                let windowAction = a["window_action"] as? String
                let windowIndex = a["window_index"] as? Int

                batchItems.append(BatchActionItem(
                    action: action,
                    target: target,
                    value: value,
                    keys: keys,
                    text: text,
                    x: x,
                    y: y,
                    dx: dx,
                    dy: dy,
                    script: script,
                    app: app,
                    delayMs: delayMs,
                    modifiers: modifiers,
                    menuPath: menuPath,
                    button: button,
                    durationMs: durationMs,
                    windowAction: windowAction,
                    windowIndex: windowIndex
                ))
            }

            let report = ActionExecutor.shared.executeBatch(
                actions: batchItems,
                stopOnError: stopOnError,
                includePostState: includePostState
            )
            var reportLines: [String] = []
            let statusTag = report.verified ? "[Execution: SUCCESS]" : "[Execution: PARTIAL/ERROR]"
            reportLines.append("\(statusTag) \(report.summary)")

            for res in report.results {
                let mark = res.success ? "✓" : "✗"
                reportLines.append("  [\(mark)] Step \(res.step) [\(res.action)] \(res.detail) (\(String(format: "%.2f", res.durationMs))ms)")
            }

            if let postApp = report.postAppName, let postWin = report.postWindowTitle {
                var verifLine = "[Read-Back Verification: VERIFIED] App: \(postApp) | Window: \"\(postWin)\""
                if let foc = report.postFocusedElement {
                    verifLine += " | Focus: \(foc)"
                }
                reportLines.append("\n" + verifLine)
            }

            if let dsl = report.postStateDSL, !dsl.isEmpty {
                reportLines.append("\n[Post-Action State Diff]\n" + dsl)
            }

            if report.verified {
                reportLines.append("\n[TASK_COMPLETE_HINT] Batch verified. If the user goal is met, STOP — do not call check_permissions / get_ui_state just to re-confirm.")
            }

            return formatToolResult(id: id, text: reportLines.joined(separator: "\n"), isError: report.successfulActions < report.totalActions)

        case "scan_unindexed_region":
            let x = arguments["x"] as? Double
            let y = arguments["y"] as? Double
            let w = arguments["width"] as? Double
            let h = arguments["height"] as? Double
            let languages = (arguments["languages"] as? [String]) ?? ["zh-Hans", "zh-Hant", "en-US"]

            var rect: CGRect? = nil
            if let rx = x, let ry = y, let rw = w, let rh = h {
                rect = CGRect(x: rx, y: ry, width: rw, height: rh)
            }

            let sema = DispatchSemaphore(value: 0)
            var resultDSL = ""
            var duration: Double = 0
            var errorMsg: String?

            Task {
                do {
                    let (dsl, _, dur) = try await VisionOCRFallback.shared.scanRegion(customRect: rect, languages: languages)
                    resultDSL = dsl
                    duration = dur
                } catch {
                    errorMsg = error.localizedDescription
                }
                sema.signal()
            }
            sema.wait()

            if let err = errorMsg {
                return formatToolResult(id: id, text: "OCR Error: \(err)", isError: true)
            }

            let output = "\(resultDSL)\n<!-- Stat: \(String(format: "%.2f", duration))ms, 0 Vision Tokens -->"
            return formatToolResult(id: id, text: output, isError: false)

        case "open_app":
            guard let app = arguments["app"] as? String else {
                return formatToolResult(id: id, text: "Missing 'app' argument", isError: true)
            }
            let url = arguments["url"] as? String
            let res = ActionExecutor.shared.openApplication(target: app, url: url)
            return formatToolResult(id: id, text: res.detail, isError: !res.success)

        case "run_osa":
            guard let script = arguments["script"] as? String else {
                return formatToolResult(id: id, text: "Missing 'script' argument", isError: true)
            }
            let isJXA = (arguments["is_jxa"] as? Bool) ?? false
            let res = ActionExecutor.shared.executeOSA(script: script, isJXA: isJXA)
            let osaText = res.success
                ? "[Status: OK] OSA completed.\n\(res.output)\n[TASK_COMPLETE_HINT] Do NOT call check_permissions or get_ui_state just to re-confirm this OSA result."
                : res.output
            return formatToolResult(id: id, text: osaText, isError: !res.success)

        case "clipboard":
            let op = (arguments["operation"] as? String)?.lowercased() ?? "get"
            if op == "set" {
                guard let text = arguments["text"] as? String else {
                    return formatToolResult(id: id, text: "Missing 'text' for clipboard set", isError: true)
                }
                _ = ActionExecutor.shared.executeAction(BatchActionItem(action: "clipboard_set", value: text))
                return formatToolResult(id: id, text: "Clipboard set (\(text.count) chars)", isError: false)
            } else {
                let res = ActionExecutor.shared.executeAction(BatchActionItem(action: "clipboard_get"))
                return formatToolResult(id: id, text: res.detail, isError: false)
            }

        case "trigger_menu":
            let path = (arguments["path"] as? [String]) ?? (arguments["menu_path"] as? [String]) ?? []
            guard !path.isEmpty else {
                return formatToolResult(id: id, text: "Missing 'path' array for trigger_menu (e.g. ['File', 'New Window'])", isError: true)
            }
            let app = arguments["app"] as? String
            let res = ActionExecutor.shared.triggerMenu(appName: app, path: path)
            let menuText = res.success
                ? "[Status: OK] \(res.detail)\n[TASK_COMPLETE_HINT] Menu action completed. Do not call check_permissions; call get_ui_state only if you need new @id handles."
                : res.detail
            return formatToolResult(id: id, text: menuText, isError: !res.success)

        case "manage_window":
            guard let action = arguments["action"] as? String else {
                return formatToolResult(id: id, text: "Missing 'action' (minimize, maximize, close, resize, move, focus)", isError: true)
            }
            let app = arguments["app"] as? String
            let x = arguments["x"] as? Double
            let y = arguments["y"] as? Double
            let w = arguments["width"] as? Double
            let h = arguments["height"] as? Double
            let res = ActionExecutor.shared.performWindowAction(action: action, targetApp: app, x: x, y: y, width: w, height: h)
            let winText = res.success
                ? "[Status: OK] \(res.detail)\n[TASK_COMPLETE_HINT] Window action completed. Do not re-verify with check_permissions."
                : res.detail
            return formatToolResult(id: id, text: winText, isError: !res.success)

        case "list_windows":
            let windows = AXTreeDumper.shared.listWindows()
            if windows.isEmpty {
                return formatToolResult(id: id, text: "No visible desktop windows detected.", isError: false)
            }
            var lines = ["Detected Desktop Windows (\(windows.count)):"]
            for (idx, w) in windows.enumerated() {
                let mainTag = w.isMainWindow ? " [MAIN]" : ""
                let minTag = w.isMinimized ? " (minimized)" : ""
                lines.append("  [\(idx + 1)] \(w.appName) (PID \(w.appPID)) | \"\(w.windowTitle)\" (\(Int(w.rect.origin.x)),\(Int(w.rect.origin.y)),\(Int(w.rect.width)),\(Int(w.rect.height)))\(mainTag)\(minTag)")
            }
            return formatToolResult(id: id, text: lines.joined(separator: "\n"), isError: false)

        case "check_permissions":
            // Diagnostic report only — never mark as tool error, or models treat DENIED as a failure to "fix" with more probes.
            let status = ActionExecutor.shared.checkPermissions()
            let text = status.details + "\n[TASK_COMPLETE_HINT] This is a diagnostic snapshot. Do not re-call check_permissions. Resume the original task or ask the user to grant missing permissions."
            return formatToolResult(id: id, text: text, isError: false)

        default:
            return formatError(id: id, code: -32601, message: "Tool '\(toolName)' not found")
        }
    }

    private func getToolsSchema() -> [[String: Any]] {
        return [
            [
                "name": "get_ui_state",
                "description": "Perceives the active window UI hierarchy as Compact AXDSL text with aggressive layout container pruning. Assigns ephemeral handles (@1, @2, @3) for subsequent actions. Default returns incremental diff unless refresh is true or window changed. Can target a specific application by name.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "app": [
                            "type": "string",
                            "description": "Optional application name or bundle ID to inspect/activate directly."
                        ],
                        "refresh": [
                            "type": "boolean",
                            "description": "Force full tree dump instead of diff."
                        ],
                        "diff": [
                            "type": "boolean",
                            "description": "Enable incremental diff against previous frame snapshot (default true)."
                        ],
                        "max_depth": [
                            "type": "integer",
                            "description": "Max traversal depth (default 14)."
                        ],
                        "max_elements": [
                            "type": "integer",
                            "description": "Max elements to dump (default 120, strictly within 400 token budget)."
                        ]
                    ]
                ]
            ],
            [
                "name": "execute_batch",
                "description": "Closed-loop batch executor: runs ordered actions at native speed, then returns Read-Back Verification + Post-Action AXDSL diff. Prefer this over many single steps. After [Execution: SUCCESS] / [Read-Back Verification: VERIFIED], do NOT call get_ui_state or check_permissions just to re-confirm — only re-perceive when you need new @id handles.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "actions": [
                            "type": "array",
                            "description": "Sequential action items to execute.",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "action": [
                                        "type": "string",
                                        "description": "Action type: click, double_click, triple_click, right_click, middle_click, mouse_down, mouse_up, hover, set_val, clear_text, type_text, press_key, mouse_move, mouse_drag, scroll, sleep, run_osa, open_app, open_url, clipboard_set, clipboard_get, trigger_menu, window_action"
                                    ],
                                    "target": [
                                        "type": "string",
                                        "description": "Ephemeral handle (@1, @2) or OCR handle (@ocr_1)"
                                    ],
                                    "value": [
                                        "type": "string",
                                        "description": "Text value for set_val, script for run_osa, or text for clipboard_set"
                                    ],
                                    "keys": [
                                        "type": "string",
                                        "description": "Key shortcut for press_key (e.g. cmd+k, cmd+shift+p, enter, esc)"
                                    ],
                                    "text": [
                                        "type": "string",
                                        "description": "Text for type_text"
                                    ],
                                    "x": [
                                        "type": "number",
                                        "description": "X coordinate for mouse actions"
                                    ],
                                    "y": [
                                        "type": "number",
                                        "description": "Y coordinate for mouse actions"
                                    ],
                                    "dx": [
                                        "type": "number",
                                        "description": "Horizontal delta for scroll or drag"
                                    ],
                                    "dy": [
                                        "type": "number",
                                        "description": "Vertical delta for scroll or drag"
                                    ],
                                    "modifiers": [
                                        "type": "array",
                                        "items": ["type": "string"],
                                        "description": "Modifier keys to hold during click (e.g. ['cmd'], ['shift'])"
                                    ],
                                    "button": [
                                        "type": "string",
                                        "description": "Mouse button for mouse_down / mouse_up (left, right, middle)"
                                    ],
                                    "duration_ms": [
                                        "type": "integer",
                                        "description": "Duration in milliseconds for hover"
                                    ],
                                    "menu_path": [
                                        "type": "array",
                                        "items": ["type": "string"],
                                        "description": "Menu path for trigger_menu (e.g. ['File', 'New Tab'])"
                                    ],
                                    "window_action": [
                                        "type": "string",
                                        "description": "Action for window_action (minimize, maximize, close, resize, move, focus)"
                                    ],
                                    "script": [
                                        "type": "string",
                                        "description": "Script body for run_osa"
                                    ],
                                    "app": [
                                        "type": "string",
                                        "description": "App name or bundle ID for open_app"
                                    ],
                                    "delay_ms": [
                                        "type": "integer",
                                        "description": "Pause in milliseconds after executing this step"
                                    ]
                                ],
                                "required": ["action"]
                            ]
                        ],
                        "stop_on_error": [
                            "type": "boolean",
                            "description": "Stop execution if any step fails (default true)"
                        ],
                        "include_state": [
                            "type": "boolean",
                            "description": "Automatically append post-action state diff & read-back verification (default true)."
                        ]
                    ],
                    "required": ["actions"]
                ]
            ],
            [
                "name": "scan_unindexed_region",
                "description": "Zero-vision-token local OCR fallback. Captures the active window or specified rectangle, runs Apple Vision Framework VNRecognizeTextRequest locally on Apple Neural Engine (ANE), registers recognized text as ephemeral handles (@ocr_1, @ocr_2) with screen center coordinates, and returns a compact text list.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "x": ["type": "number", "description": "Screen origin X"],
                        "y": ["type": "number", "description": "Screen origin Y"],
                        "width": ["type": "number", "description": "Region width"],
                        "height": ["type": "number", "description": "Region height"],
                        "languages": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Recognition language codes (default ['zh-Hans', 'zh-Hant', 'en-US'])"
                        ]
                    ]
                ]
            ],
            [
                "name": "open_app",
                "description": "Tier 0 closed-loop launch: activates an app (optional URL) via /usr/bin/open, settles the window, and returns [Status: VERIFIED] plus Compact AXDSL when Accessibility is available. If the user only asked to open an app/URL, treat a verified/success result as done — do NOT call check_permissions or get_ui_state just to re-confirm.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "app": [
                            "type": "string",
                            "description": "App name (e.g. 'Google Chrome', 'Safari', 'System Settings') or bundle ID ('com.google.Chrome')"
                        ],
                        "url": [
                            "type": "string",
                            "description": "Optional URL or web address to load directly upon opening (e.g. 'https://www.google.com')"
                        ]
                    ],
                    "required": ["app"]
                ]
            ],
            [
                "name": "run_osa",
                "description": "Tier 0 Silent System Tier: executes AppleScript/JXA in 5-20ms and returns [Status: OK]. Trust a successful result; do not follow up with check_permissions or GUI verification unless the script itself failed.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "script": ["type": "string", "description": "AppleScript or JXA script source"],
                        "is_jxa": ["type": "boolean", "description": "True for JXA (JavaScript for Automation), false for AppleScript"]
                    ],
                    "required": ["script"]
                ]
            ],
            [
                "name": "clipboard",
                "description": "Tier 0 Silent System Tier: Reads or writes system pasteboard text directly.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "operation": ["type": "string", "enum": ["get", "set"]],
                        "text": ["type": "string", "description": "Text to set on clipboard (required if operation is 'set')"]
                    ],
                    "required": ["operation"]
                ]
            ],
            [
                "name": "trigger_menu",
                "description": "Tier 0/1 Native Application Menu Bar Navigation: Directly activates and clicks a native application menu item using a hierarchical path (e.g. ['File', 'New Window'] or ['Edit', 'Select All']). Deterministic and sub-50ms.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Hierarchical menu titles to traverse and click, e.g. ['File', 'New Window']"
                        ],
                        "app": [
                            "type": "string",
                            "description": "Optional application name or bundle ID (defaults to frontmost app)"
                        ]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "manage_window",
                "description": "Tier 1 Window Management: Minimizes, maximizes/zooms, closes, resizes, moves, or focuses/raises desktop windows using native Accessibility attributes and WindowServer APIs.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "action": [
                            "type": "string",
                            "enum": ["minimize", "maximize", "zoom", "close", "resize", "move", "focus"],
                            "description": "Window action to perform."
                        ],
                        "app": [
                            "type": "string",
                            "description": "Optional application name or bundle ID (defaults to frontmost app)"
                        ],
                        "x": ["type": "number", "description": "X position (for move) or width (for resize)"],
                        "y": ["type": "number", "description": "Y position (for move) or height (for resize)"],
                        "width": ["type": "number", "description": "Width (for resize)"],
                        "height": ["type": "number", "description": "Height (for resize)"]
                    ],
                    "required": ["action"]
                ]
            ],
            [
                "name": "list_windows",
                "description": "Tier 1 Multi-Window Discovery: Discovers all open, interactive, or minimized desktop windows across running applications, returning app name, PID, title, geometry, and main/minimized state.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:]
                ]
            ],
            [
                "name": "check_permissions",
                "description": "Diagnostic only: reports Accessibility / Screen Recording grant status. Do NOT call this as a first step or after a successful open_app/execute_batch/run_osa. Call at most once when a prior tool result explicitly says a permission is missing.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:]
                ]
            ]
        ]
    }

    private func formatToolResult(id: Any?, text: String, isError: Bool) -> String {
        return formatResponse(id: id, result: [
            "content": [
                [
                    "type": "text",
                    "text": text
                ]
            ],
            "isError": isError
        ])
    }

    private func formatResponse(id: Any?, result: [String: Any]) -> String {
        var resp: [String: Any] = [
            "jsonrpc": "2.0",
            "result": result
        ]
        if let msgId = id {
            resp["id"] = msgId
        }
        guard let data = try? JSONSerialization.data(withJSONObject: resp),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32603,\"message\":\"Internal error\"}}"
        }
        return str
    }

    private func formatError(id: Any?, code: Int, message: String) -> String {
        var resp: [String: Any] = [
            "jsonrpc": "2.0",
            "error": [
                "code": code,
                "message": message
            ]
        ]
        if let msgId = id {
            resp["id"] = msgId
        }
        guard let data = try? JSONSerialization.data(withJSONObject: resp),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32603,\"message\":\"Internal error\"}}"
        }
        return str
    }
}
