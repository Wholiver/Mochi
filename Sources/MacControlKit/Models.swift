import Foundation
import ApplicationServices

/// Ephemeral UI element node parsed from AX tree or Vision OCR
public final class UIElementNode: @unchecked Sendable {
    public let id: String
    public let role: String
    public var title: String
    public var value: String?
    public var states: [String]
    public var rect: CGRect
    public var rawAXElement: AXUIElement?
    public var isOCR: Bool
    public var ocrCenter: CGPoint?

    public init(
        id: String,
        role: String,
        title: String,
        value: String? = nil,
        states: [String] = [],
        rect: CGRect = .zero,
        rawAXElement: AXUIElement? = nil,
        isOCR: Bool = false,
        ocrCenter: CGPoint? = nil
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.value = value
        self.states = states
        self.rect = rect
        self.rawAXElement = rawAXElement
        self.isOCR = isOCR
        self.ocrCenter = ocrCenter
    }

    /// Formats as Compact AXDSL line
    /// e.g. `@2 txt "搜索或输入网站名称" [val: "https://..."] (focused)`
    public func toDSL() -> String {
        var parts: [String] = ["\(id) \(role)"]
        
        let escapedTitle = title
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\"", with: "\\\"")
        parts.append("\"\(escapedTitle)\"")

        if let val = value, !val.isEmpty, val != title {
            let escapedVal = val
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\"", with: "\\\"")
            parts.append("[val: \"\(escapedVal)\"]")
        }

        if !states.isEmpty {
            parts.append("(\(states.joined(separator: ", ")))")
        }

        return parts.joined(separator: " ")
    }
}

/// Snapshot of the perceived UI state
public struct StatePerceptionSnapshot: Sendable {
    public let appName: String
    public let appPID: pid_t
    public let windowTitle: String
    public let windowRect: CGRect
    public let nodes: [UIElementNode]
    public let timestamp: CFAbsoluteTime

    public init(
        appName: String,
        appPID: pid_t,
        windowTitle: String,
        windowRect: CGRect,
        nodes: [UIElementNode],
        timestamp: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    ) {
        self.appName = appName
        self.appPID = appPID
        self.windowTitle = windowTitle
        self.windowRect = windowRect
        self.nodes = nodes
        self.timestamp = timestamp
    }

    /// Full Compact AXDSL formatted representation
    public func toDSL() -> String {
        let x = Int(windowRect.origin.x)
        let y = Int(windowRect.origin.y)
        let w = Int(windowRect.width)
        let h = Int(windowRect.height)
        
        var lines: [String] = [
            "[App: \(appName) | Win: \(windowTitle) (\(x),\(y),\(w),\(h))]"
        ]

        for node in nodes {
            lines.append(node.toDSL())
        }

        return lines.joined(separator: "\n")
    }

    /// Computes incremental diff against a previous snapshot
    public func diff(against previous: StatePerceptionSnapshot?) -> String {
        guard let prev = previous else {
            return toDSL()
        }

        // If app or window changed, return full dump
        if prev.appPID != self.appPID || prev.windowTitle != self.windowTitle {
            return toDSL()
        }

        let prevMap = Dictionary(uniqueKeysWithValues: prev.nodes.map { ($0.id, $0) })
        let currMap = Dictionary(uniqueKeysWithValues: self.nodes.map { ($0.id, $0) })

        var changes: [String] = []

        // Added & Changed
        for currNode in self.nodes {
            if let prevNode = prevMap[currNode.id] {
                let prevDSL = prevNode.toDSL()
                let currDSL = currNode.toDSL()
                if prevDSL != currDSL {
                    changes.append("[CHANGED] \(currDSL)")
                }
            } else {
                changes.append("[ADDED] \(currNode.toDSL())")
            }
        }

        // Removed
        for prevNode in prev.nodes where currMap[prevNode.id] == nil {
            changes.append("[REMOVED] \(prevNode.id)")
        }

        if changes.isEmpty {
            let x = Int(windowRect.origin.x)
            let y = Int(windowRect.origin.y)
            let w = Int(windowRect.width)
            let h = Int(windowRect.height)
            return "[App: \(appName) | Win: \(windowTitle) (\(x),\(y),\(w),\(h)) | DIFF: NO_CHANGES]"
        }

        let header = "[App: \(appName) | Win: \(windowTitle) | DIFF]"
        return ([header] + changes).joined(separator: "\n")
    }
}

/// Global thread-safe ephemeral ID registry
public final class EphemeralRegistry: @unchecked Sendable {
    public static let shared = EphemeralRegistry()

    private let lock = NSLock()
    private var elements: [String: UIElementNode] = [:]
    private var lastSnapshot: StatePerceptionSnapshot?

    private init() {}

    public func reset(with snapshot: StatePerceptionSnapshot) {
        lock.lock()
        defer { lock.unlock() }

        // Clear regular @id handles, preserve recent @ocr_ handles if still fresh
        var newMap: [String: UIElementNode] = [:]
        for node in snapshot.nodes {
            newMap[node.id] = node
        }

        // Retain OCR handles
        for (id, node) in elements where id.hasPrefix("@ocr_") {
            newMap[id] = node
        }

        self.elements = newMap
        self.lastSnapshot = snapshot
    }

    public func registerOCR(nodes: [UIElementNode]) {
        lock.lock()
        defer { lock.unlock() }

        // Remove old OCR nodes and register new ones
        elements = elements.filter { !$0.key.hasPrefix("@ocr_") }
        for node in nodes {
            elements[node.id] = node
        }
    }

    public func get(id: String) -> UIElementNode? {
        lock.lock()
        defer { lock.unlock() }
        return elements[id]
    }

    public func getLastSnapshot() -> StatePerceptionSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return lastSnapshot
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        elements.removeAll()
        lastSnapshot = nil
    }

    /// Search registered nodes by role or title/value query
    public func search(role: String? = nil, query: String? = nil) -> [UIElementNode] {
        lock.lock()
        defer { lock.unlock() }

        return elements.values.filter { node in
            if let r = role, !r.isEmpty, node.role.lowercased() != r.lowercased() {
                return false
            }
            if let q = query?.lowercased(), !q.isEmpty {
                let matchTitle = node.title.lowercased().contains(q)
                let matchVal = node.value?.lowercased().contains(q) ?? false
                if !matchTitle && !matchVal {
                    return false
                }
            }
            return true
        }.sorted { $0.id < $1.id }
    }
}

/// Information about a detected desktop window
public struct WindowInfo: Codable, Sendable {
    public let appName: String
    public let appPID: pid_t
    public let windowTitle: String
    public let rect: CGRect
    public let isMainWindow: Bool
    public let isMinimized: Bool

    public init(appName: String, appPID: pid_t, windowTitle: String, rect: CGRect, isMainWindow: Bool, isMinimized: Bool) {
        self.appName = appName
        self.appPID = appPID
        self.windowTitle = windowTitle
        self.rect = rect
        self.isMainWindow = isMainWindow
        self.isMinimized = isMinimized
    }
}

/// System permission diagnostic status
public struct PermissionStatus: Codable, Sendable {
    public let accessibilityGranted: Bool
    public let screenRecordingGranted: Bool
    public let details: String

    public init(accessibilityGranted: Bool, screenRecordingGranted: Bool, details: String) {
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
        self.details = details
    }
}

/// Batch action definitions
public struct BatchActionItem: Codable, Sendable {
    public let action: String
    public let target: String?
    public let value: String?
    public let keys: String?
    public let text: String?
    public let x: Double?
    public let y: Double?
    public let dx: Double?
    public let dy: Double?
    public let script: String?
    public let app: String?
    public let url: String?
    public let delayMs: Int?
    public let modifiers: [String]?
    public let menuPath: [String]?
    public let button: String?
    public let durationMs: Int?
    public let windowAction: String?
    public let windowIndex: Int?

    public init(
        action: String,
        target: String? = nil,
        value: String? = nil,
        keys: String? = nil,
        text: String? = nil,
        x: Double? = nil,
        y: Double? = nil,
        dx: Double? = nil,
        dy: Double? = nil,
        script: String? = nil,
        app: String? = nil,
        url: String? = nil,
        delayMs: Int? = nil,
        modifiers: [String]? = nil,
        menuPath: [String]? = nil,
        button: String? = nil,
        durationMs: Int? = nil,
        windowAction: String? = nil,
        windowIndex: Int? = nil
    ) {
        self.action = action
        self.target = target
        self.value = value
        self.keys = keys
        self.text = text
        self.x = x
        self.y = y
        self.dx = dx
        self.dy = dy
        self.script = script
        self.app = app
        self.url = url
        self.delayMs = delayMs
        self.modifiers = modifiers
        self.menuPath = menuPath
        self.button = button
        self.durationMs = durationMs
        self.windowAction = windowAction
        self.windowIndex = windowIndex
    }

    enum CodingKeys: String, CodingKey {
        case action
        case target
        case value
        case keys
        case text
        case x
        case y
        case dx
        case dy
        case script
        case app
        case url
        case delayMs = "delay_ms"
        case modifiers
        case menuPath = "menu_path"
        case button
        case durationMs = "duration_ms"
        case windowAction = "window_action"
        case windowIndex = "window_index"
    }
}

public struct ActionResult: Codable, Sendable {
    public let step: Int
    public let action: String
    public let success: Bool
    public let durationMs: Double
    public let detail: String
    public let verified: Bool

    public init(step: Int, action: String, success: Bool, durationMs: Double, detail: String, verified: Bool = true) {
        self.step = step
        self.action = action
        self.success = success
        self.durationMs = durationMs
        self.detail = detail
        self.verified = verified
    }
}

public struct BatchExecutionReport: Codable, Sendable {
    public let totalActions: Int
    public let successfulActions: Int
    public let totalDurationMs: Double
    public let results: [ActionResult]
    public let summary: String
    public let verified: Bool
    public let postAppName: String?
    public let postWindowTitle: String?
    public let postFocusedElement: String?
    public let postStateDSL: String?

    public init(
        totalActions: Int,
        successfulActions: Int,
        totalDurationMs: Double,
        results: [ActionResult],
        summary: String,
        verified: Bool = true,
        postAppName: String? = nil,
        postWindowTitle: String? = nil,
        postFocusedElement: String? = nil,
        postStateDSL: String? = nil
    ) {
        self.totalActions = totalActions
        self.successfulActions = successfulActions
        self.totalDurationMs = totalDurationMs
        self.results = results
        self.summary = summary
        self.verified = verified
        self.postAppName = postAppName
        self.postWindowTitle = postWindowTitle
        self.postFocusedElement = postFocusedElement
        self.postStateDSL = postStateDSL
    }
}
