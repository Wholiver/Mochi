import Foundation
import AppKit
import CoreGraphics

/// Filters NotchAgent / MacControl self UI out of perception (AX, window list, OCR).
public enum SelfAppFilter {
    public static let bundleIds: Set<String> = [
        "com.notchagent.app",
    ]

    public static let processNames: Set<String> = [
        "NotchAgent",
        "mac-control-mcp",
    ]

    public static func isSelf(app: NSRunningApplication) -> Bool {
        if let bid = app.bundleIdentifier, bundleIds.contains(bid) { return true }
        if let name = app.localizedName, processNames.contains(name) { return true }
        if let exe = app.executableURL?.lastPathComponent, processNames.contains(exe) { return true }
        // Same process as the host when MacControlKit is embedded in NotchAgent.
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return true }
        return false
    }

    public static func isSelf(pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        if pid == ProcessInfo.processInfo.processIdentifier { return true }
        if let app = NSRunningApplication(processIdentifier: pid) {
            return isSelf(app: app)
        }
        return false
    }

    public static func isSelf(bundleId: String?, appName: String?, pid: pid_t? = nil) -> Bool {
        if let pid, isSelf(pid: pid) { return true }
        if let bundleId, bundleIds.contains(bundleId) { return true }
        if let appName, processNames.contains(appName) { return true }
        return false
    }

    /// Frontmost app for perception/control, never NotchAgent itself.
    public static func effectiveFrontmostApplication() -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, !isSelf(app: front) {
            return front
        }

        // Walk on-screen windows top→bottom; pick first non-self owner.
        let info = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []

        for win in info {
            let pid = win[kCGWindowOwnerPID as String] as? pid_t ?? 0
            guard pid > 0, !isSelf(pid: pid) else { continue }
            let owner = win[kCGWindowOwnerName as String] as? String ?? ""
            if processNames.contains(owner) { continue }
            if let app = NSRunningApplication(processIdentifier: pid), !isSelf(app: app) {
                return app
            }
        }

        return NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && !$0.isTerminated && !isSelf(app: $0)
        }
    }

    /// On-screen bounds of self (NotchAgent) windows — used to drop OCR hits over the notch.
    public static func selfWindowRects() -> [CGRect] {
        let info = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        var rects: [CGRect] = []
        for win in info {
            let pid = win[kCGWindowOwnerPID as String] as? pid_t ?? 0
            let owner = win[kCGWindowOwnerName as String] as? String ?? ""
            guard isSelf(pid: pid) || processNames.contains(owner) else { continue }
            if let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
               rect.width > 1, rect.height > 1 {
                rects.append(rect)
            }
        }
        return rects
    }

    public static func pointIntersectsSelfUI(_ point: CGPoint) -> Bool {
        selfWindowRects().contains { $0.contains(point) }
    }

    /// Resolve a target app name/bundle, but never return self.
    public static func resolveTargetApplication(_ targetAppName: String?) -> NSRunningApplication? {
        if let target = targetAppName?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty {
            let targetLower = target.lowercased()
            if processNames.contains(where: { $0.lowercased() == targetLower })
                || bundleIds.contains(where: { $0.lowercased() == targetLower }) {
                return effectiveFrontmostApplication()
            }
            let running = NSWorkspace.shared.runningApplications
            if let matched = running.first(where: {
                ($0.localizedName?.lowercased() == targetLower)
                    || ($0.bundleIdentifier?.lowercased() == targetLower)
            }) ?? running.first(where: {
                ($0.localizedName?.lowercased().contains(targetLower) ?? false)
                    || ($0.bundleIdentifier?.lowercased().contains(targetLower) ?? false)
            }), !isSelf(app: matched) {
                return matched
            }
        }
        return effectiveFrontmostApplication()
    }
}
