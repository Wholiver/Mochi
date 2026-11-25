import AppKit
import Foundation
@preconcurrency import UserNotifications

/// Sends macOS system notifications when an agent finishes a conversation turn.
/// Uses `UNUserNotificationCenter` when running inside a `.app` bundle with authorization,
/// and falls back to `osascript` so notifications also work in bare SwiftPM launches or
/// before notification permissions are granted.
@MainActor
public final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    public static let shared = NotificationManager()

    private var didConfigureCenter = false

    private override init() {
        super.init()
    }

    private var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Configures `UNUserNotificationCenter` delegate and requests notification permission
    /// when running inside a `.app` bundle.
    public func setup() {
        guard !isRunningTests, isRunningInAppBundle, !didConfigureCenter else { return }
        didConfigureCenter = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Dispatches a macOS notification for a finished agent turn.
    public func notifyTaskCompleted(
        sessionId: UUID,
        sessionTitle: String,
        summary: String,
        isError: Bool = false
    ) {
        let payload = Self.buildNotificationContent(
            sessionTitle: sessionTitle,
            summary: summary,
            isError: isError
        )
        dispatchNotification(
            identifier: "mochi-turn-\(sessionId.uuidString)-\(UUID().uuidString)",
            payload: payload,
            userInfo: ["sessionId": sessionId.uuidString]
        )
    }

    /// Dispatches a macOS notification when a terminal foreground task finishes while the notch is collapsed.
    public func notifyTerminalTaskCompleted(
        tabId: String,
        tabTitle: String,
        processName: String,
        sessionId: String
    ) {
        let payload = Self.buildTerminalNotificationContent(
            tabTitle: tabTitle,
            processName: processName
        )
        dispatchNotification(
            identifier: "mochi-terminal-\(sessionId)-\(UUID().uuidString)",
            payload: payload,
            userInfo: [
                "kind": "terminal",
                "terminalTabId": tabId,
                "terminalSessionId": sessionId
            ]
        )
    }

    /// Dispatches a macOS notification when a newer or different app version is detected.
    public func notifyAppUpdateAvailable(
        currentVersion: String,
        latestVersion: String,
        downloadURL: URL
    ) {
        let payload = Self.buildAppUpdateNotificationContent(
            currentVersion: currentVersion,
            latestVersion: latestVersion
        )
        dispatchNotification(
            identifier: "mochi-update-\(latestVersion)",
            payload: payload,
            userInfo: [
                "kind": "appUpdate",
                "downloadUrl": downloadURL.absoluteString
            ]
        )
    }

    private func dispatchNotification(
        identifier: String,
        payload: NotificationPayload,
        userInfo: [String: String]
    ) {
        guard !isRunningTests else { return }

        if isRunningInAppBundle {
            setup()
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { [weak self] settings in
                let status = settings.authorizationStatus
                let deliverNative: @Sendable () -> Void = {
                    let content = UNMutableNotificationContent()
                    content.title = payload.title
                    if !payload.subtitle.isEmpty {
                        content.subtitle = payload.subtitle
                    }
                    content.body = payload.body
                    content.sound = .default
                    content.userInfo = userInfo

                    let request = UNNotificationRequest(
                        identifier: identifier,
                        content: content,
                        trigger: nil
                    )
                    center.add(request) { error in
                        if let error {
                            print("[NotificationManager] UNUserNotificationCenter add failed: \(error.localizedDescription)")
                            Task { @MainActor in
                                self?.presentAppleScriptNotification(payload: payload)
                            }
                        }
                    }
                }

                if status == .authorized || status == .provisional {
                    deliverNative()
                } else if status == .notDetermined {
                    Task { @MainActor in
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                        if let error {
                            print("[NotificationManager] requestAuthorization error: \(error.localizedDescription)")
                        }
                        if granted {
                            deliverNative()
                        } else {
                            Task { @MainActor in
                                self?.presentAppleScriptNotification(payload: payload)
                            }
                        }
                    }
                } else {
                    print("[NotificationManager] Authorization status: \(status.rawValue), using AppleScript fallback")
                    Task { @MainActor in
                        self?.presentAppleScriptNotification(payload: payload)
                    }
                }
            }
        } else {
            presentAppleScriptNotification(payload: payload)
        }
    }

    // MARK: - Content Formatting & AppleScript Fallback

    public struct NotificationPayload: Equatable, Sendable {
        public let title: String
        public let subtitle: String
        public let body: String
    }

    public static func buildNotificationContent(
        sessionTitle: String,
        summary: String,
        isError: Bool = false
    ) -> NotificationPayload {
        let cleanTitle = sessionTitle
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSessionTitle = cleanTitle.isEmpty ? L10n.t("新对话", "New Chat") : cleanTitle

        let collapsedSummary = summary
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "`", with: "")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")

        let truncatedBody: String
        if collapsedSummary.isEmpty {
            truncatedBody = isError
                ? L10n.t("Agent 执行过程中遇到错误", "Agent encountered an error")
                : L10n.t("Agent 已完成当前任务", "Agent finished the current task")
        } else if collapsedSummary.count > 120 {
            truncatedBody = String(collapsedSummary.prefix(120)) + "…"
        } else {
            truncatedBody = collapsedSummary
        }

        return NotificationPayload(
            title: isError ? L10n.t("任务执行失败", "Task Failed") : L10n.t("任务已完成", "Task Completed"),
            subtitle: effectiveSessionTitle,
            body: truncatedBody
        )
    }

    public static func buildTerminalNotificationContent(
        tabTitle: String,
        processName: String
    ) -> NotificationPayload {
        let cleanTabTitle = tabTitle
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let cleanProcess = processName
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let title = cleanTabTitle.isEmpty
            ? L10n.t("终端任务已完成", "Terminal Task Completed")
            : L10n.t("\(cleanTabTitle) · 已完成", "\(cleanTabTitle) · Done")
        let body = cleanProcess.isEmpty
            ? L10n.t("命令已执行完成，点击返回终端", "Command finished. Click to return to terminal")
            : L10n.t("\(cleanProcess) 已执行完成，点击查看输出", "\(cleanProcess) finished. Click to view output")
        return NotificationPayload(
            title: title,
            subtitle: "",
            body: body
        )
    }

    public static func buildAppUpdateNotificationContent(
        currentVersion: String,
        latestVersion: String
    ) -> NotificationPayload {
        NotificationPayload(
            title: L10n.t("Mochi 有可用更新", "Mochi Update Available"),
            subtitle: "",
            body: L10n.t(
                "发现新版本 v\(latestVersion)（当前 v\(currentVersion)），点击前往更新",
                "Version v\(latestVersion) is available (current v\(currentVersion)). Click to update"
            )
        )
    }

    public nonisolated static func escapeAppleScriptString(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    /// Delivers a notification through macOS Notification Center via AppleScript.
    /// Used when `UNUserNotificationCenter` is unavailable or unauthorized.
    private func presentAppleScriptNotification(payload: NotificationPayload) {
        let title = Self.escapeAppleScriptString(payload.title)
        let body = Self.escapeAppleScriptString(payload.body)
        let script: String
        if payload.subtitle.isEmpty {
            script = "display notification \"\(body)\" with title \"\(title)\""
        } else {
            let subtitle = Self.escapeAppleScriptString(payload.subtitle)
            script = "display notification \"\(body)\" with title \"\(title)\" subtitle \"\(subtitle)\""
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        do {
            try process.run()
        } catch {
            print("[NotificationManager] osascript fallback failed: \(error.localizedDescription)")
        }
    }

    private func handleNotificationActivation(userInfo: [AnyHashable: Any]) {
        if (userInfo["kind"] as? String) == "appUpdate" {
            if let raw = userInfo["downloadUrl"] as? String, let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
            } else {
                AppUpdateManager.shared.openDownloadPage()
            }
        } else if (userInfo["kind"] as? String) == "terminal" {
            let tabId = userInfo["terminalTabId"] as? String
            let state = AgentState.shared
            state.showSettings = false
            state.showUserCenter = false
            state.showExtensionCenter = false
            state.showGeneralSettings = false
            state.isExpanded = true
            NotificationCenter.default.post(name: .notchOpenTerminalTab, object: tabId)
        } else if let sessionIdString = userInfo["sessionId"] as? String,
                  let sessionUUID = UUID(uuidString: sessionIdString) {
            let state = AgentState.shared
            state.isExpanded = true
            if state.chatSessions.contains(where: { $0.id == sessionUUID }) {
                state.openSession(sessionUUID)
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        Task { @MainActor in
            NotificationManager.shared.handleNotificationActivation(userInfo: userInfo)
        }
        completionHandler()
    }
}
