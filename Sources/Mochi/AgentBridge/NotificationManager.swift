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
        guard !isRunningTests else { return }

        let payload = Self.buildNotificationContent(
            sessionTitle: sessionTitle,
            summary: summary,
            isError: isError
        )

        if isRunningInAppBundle {
            setup()
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { [weak self] settings in
                let status = settings.authorizationStatus
                if status == .authorized || status == .provisional {
                    let content = UNMutableNotificationContent()
                    content.title = payload.title
                    content.subtitle = payload.subtitle
                    content.body = payload.body
                    content.sound = .default
                    content.userInfo = ["sessionId": sessionId.uuidString]

                    let request = UNNotificationRequest(
                        identifier: "mochi-turn-\(sessionId.uuidString)-\(UUID().uuidString)",
                        content: content,
                        trigger: nil
                    )
                    center.add(request) { error in
                        if error != nil {
                            self?.sendViaAppleScript(
                                title: payload.title,
                                subtitle: payload.subtitle,
                                body: payload.body
                            )
                        }
                    }
                } else {
                    self?.sendViaAppleScript(
                        title: payload.title,
                        subtitle: payload.subtitle,
                        body: payload.body
                    )
                }
            }
        } else {
            sendViaAppleScript(
                title: payload.title,
                subtitle: payload.subtitle,
                body: payload.body
            )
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
        let effectiveSessionTitle = cleanTitle.isEmpty ? "新对话" : cleanTitle

        let collapsedSummary = summary
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "`", with: "")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")

        let truncatedBody: String
        if collapsedSummary.isEmpty {
            truncatedBody = isError ? "Agent 执行过程中遇到错误" : "Agent 已完成当前任务"
        } else if collapsedSummary.count > 120 {
            truncatedBody = String(collapsedSummary.prefix(120)) + "…"
        } else {
            truncatedBody = collapsedSummary
        }

        return NotificationPayload(
            title: isError ? "Mochi · 任务失败" : "Mochi · 任务已完成",
            subtitle: effectiveSessionTitle,
            body: truncatedBody
        )
    }

    public nonisolated static func escapeAppleScriptString(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private nonisolated func sendViaAppleScript(title: String, subtitle: String, body: String) {
        let escapedTitle = Self.escapeAppleScriptString(title)
        let escapedSubtitle = Self.escapeAppleScriptString(subtitle)
        let escapedBody = Self.escapeAppleScriptString(body)
        let script = "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\" subtitle \"\(escapedSubtitle)\" sound name \"Glass\""

        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
            } catch {}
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
        let sessionIdString = response.notification.request.content.userInfo["sessionId"] as? String
        if let sessionIdString, let sessionUUID = UUID(uuidString: sessionIdString) {
            Task { @MainActor in
                let state = AgentState.shared
                state.isExpanded = true
                if state.chatSessions.contains(where: { $0.id == sessionUUID }) {
                    state.openSession(sessionUUID)
                }
            }
        }
        completionHandler()
    }
}
