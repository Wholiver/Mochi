import AppKit
import Foundation

/// Source repository mirror used to fetch remote version metadata.
public enum UpdateSource: String, Codable, Equatable, Sendable {
    case gitee
    case github
}

/// Remote version manifest stored as `version.json` in the repository root.
public struct RemoteVersionManifest: Codable, Equatable, Sendable {
    public struct DownloadURLs: Codable, Equatable, Sendable {
        public let github: String?
        public let gitee: String?

        public init(github: String? = nil, gitee: String? = nil) {
            self.github = github
            self.gitee = gitee
        }
    }

    public let version: String
    public let build: String?
    public let releaseNotes: String?
    public let releaseNotesZh: String?
    public let downloadUrl: DownloadURLs?

    public init(
        version: String,
        build: String? = nil,
        releaseNotes: String? = nil,
        releaseNotesZh: String? = nil,
        downloadUrl: DownloadURLs? = nil
    ) {
        self.version = version
        self.build = build
        self.releaseNotes = releaseNotes
        self.releaseNotesZh = releaseNotesZh
        self.downloadUrl = downloadUrl
    }
}

/// Resolved update details presented to the user when remote version differs from local.
public struct AppUpdateInfo: Equatable, Sendable {
    public let currentVersion: String
    public let latestVersion: String
    public let build: String?
    public let releaseNotes: String?
    public let downloadURL: URL
    public let source: UpdateSource

    public init(
        currentVersion: String,
        latestVersion: String,
        build: String? = nil,
        releaseNotes: String? = nil,
        downloadURL: URL,
        source: UpdateSource
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.build = build
        self.releaseNotes = releaseNotes
        self.downloadURL = downloadURL
        self.source = source
    }
}

public enum UpdateCheckStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(version: String, source: UpdateSource, checkedAt: Date)
    case updateAvailable(AppUpdateInfo)
    case failed(String)
}

/// Periodically and on launch checks `version.json` from GitHub / Gitee (with mainland China priority)
/// and prompts the user when the remote version differs from the running app version.
@MainActor
public final class AppUpdateManager: ObservableObject {
    public static let shared = AppUpdateManager()

    public nonisolated static let fallbackAppVersion = "0.0.1"
    public nonisolated static let defaultCheckInterval: TimeInterval = 4 * 60 * 60 // 4 hours
    public nonisolated static let initialLaunchDelayNanoseconds: UInt64 = 2_500_000_000 // 2.5s

    public nonisolated static let giteeVersionURL = URL(string: "https://gitee.com/oliverhuchenrui/Mochi/raw/master/version.json")!
    public nonisolated static let githubVersionURL = URL(string: "https://raw.githubusercontent.com/Wholiver/Mochi/master/version.json")!
    public nonisolated static let githubReleasesURL = URL(string: "https://github.com/Wholiver/Mochi/releases")!

    @Published public private(set) var status: UpdateCheckStatus = .idle
    @Published public private(set) var availableUpdate: AppUpdateInfo?
    @Published public private(set) var isChecking: Bool = false
    @Published public var isExpandedBannerDismissed: Bool = false

    private var periodicTask: Task<Void, Never>?
    private var dismissedVersion: String?
    private var notifiedVersion: String?

    private var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private init() {}

    /// Current running app version (falls back to `fallbackAppVersion` for bare SwiftPM runs).
    public var currentAppVersion: String {
        if let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            let normalized = Self.normalizeVersion(raw)
            if !normalized.isEmpty {
                return normalized
            }
        }
        return Self.fallbackAppVersion
    }

    /// Starts launch check and periodic background update checks.
    public func start(checkInterval: TimeInterval = AppUpdateManager.defaultCheckInterval) {
        guard !isRunningTests else { return }
        stop()

        periodicTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.initialLaunchDelayNanoseconds)
            guard !Task.isCancelled, let self else { return }

            if AgentState.shared.config.autoCheckForUpdates {
                await self.checkForUpdates(manual: false)
            }

            let intervalNs = UInt64(max(60, checkInterval) * 1_000_000_000)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNs)
                guard !Task.isCancelled else { break }
                if AgentState.shared.config.autoCheckForUpdates {
                    await self.checkForUpdates(manual: false)
                }
            }
        }
    }

    public func stop() {
        periodicTask?.cancel()
        periodicTask = nil
    }

    /// Fetches remote `version.json` (trying preferred mirror first, then fallback mirror).
    public func checkForUpdates(manual: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        if manual {
            status = .checking
            dismissedVersion = nil
            isExpandedBannerDismissed = false
        }
        defer { isChecking = false }

        let sources = Self.preferredSourceOrder()
        var lastErrorMessage: String?

        for source in sources {
            let url = Self.versionFileURL(for: source)
            do {
                let manifest = try await fetchManifest(from: url)
                let remoteVersion = Self.normalizeVersion(manifest.version)
                let localVersion = currentAppVersion

                if Self.isVersionDifferent(local: localVersion, remote: remoteVersion) {
                    let downloadURL = Self.resolveDownloadURL(manifest: manifest, source: source)
                    let notes = L10n.isChinese
                        ? (manifest.releaseNotesZh?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                            ? manifest.releaseNotesZh
                            : manifest.releaseNotes)
                        : manifest.releaseNotes

                    let info = AppUpdateInfo(
                        currentVersion: localVersion,
                        latestVersion: remoteVersion,
                        build: manifest.build,
                        releaseNotes: notes,
                        downloadURL: downloadURL,
                        source: source
                    )
                    availableUpdate = info
                    status = .updateAvailable(info)
                    presentUpdatePromptIfNeeded(info, manual: manual)
                } else {
                    availableUpdate = nil
                    isExpandedBannerDismissed = false
                    status = .upToDate(version: localVersion, source: source, checkedAt: Date())
                }
                return
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }

        let message = lastErrorMessage ?? L10n.t("无法连接到更新服务器", "Unable to reach update server")
        if manual || availableUpdate == nil {
            status = .failed(message)
        }
    }

    public func openDownloadPage() {
        let url = availableUpdate?.downloadURL ?? Self.githubReleasesURL
        NSWorkspace.shared.open(url)
    }

    public func dismissPrompt() {
        if let version = availableUpdate?.latestVersion {
            dismissedVersion = version
        }
        isExpandedBannerDismissed = true
        AgentState.shared.dismissNotchMessage()
    }

    public func presentNotchPromptIfNeeded() {
        guard let info = availableUpdate else { return }
        guard dismissedVersion != info.latestVersion else { return }
        guard AgentState.shared.activeNotchMessage == nil else { return }
        presentNotchBanner(info)
    }

    /// Triggers a simulated update state for local UI preview (`--demo-update`).
    public func presentDemoUpdate() {
        let local = currentAppVersion
        let demoVersion = local == "2.1.0" ? "2.2.0" : "2.1.0"
        let info = AppUpdateInfo(
            currentVersion: local,
            latestVersion: demoVersion,
            build: "99",
            releaseNotes: L10n.t("演示更新：包含刘海消息提示与插件中心左侧更新按钮。", "Demo update: notch banner + blue circular update button."),
            downloadURL: Self.githubReleasesURL,
            source: .github
        )
        availableUpdate = info
        status = .updateAvailable(info)
        dismissedVersion = nil
        isExpandedBannerDismissed = false
        presentNotchBanner(info)
    }

    private func presentUpdatePromptIfNeeded(_ info: AppUpdateInfo, manual: Bool) {
        if !manual, dismissedVersion == info.latestVersion {
            return
        }
        isExpandedBannerDismissed = false
        presentNotchBanner(info)

        if manual || notifiedVersion != info.latestVersion {
            notifiedVersion = info.latestVersion
            NotificationManager.shared.notifyAppUpdateAvailable(
                currentVersion: info.currentVersion,
                latestVersion: info.latestVersion,
                downloadURL: info.downloadURL
            )
        }
    }

    private func presentNotchBanner(_ info: AppUpdateInfo) {
        let text = L10n.t(
            "发现新版本 v\(info.latestVersion)",
            "New version v\(info.latestVersion)"
        )

        AgentState.shared.presentNotchMessage(
            NotchBannerMessage(
                kind: .info,
                tone: .neutral,
                badge: L10n.t("更新", "Update"),
                text: text,
                icon: "arrow.down.circle.fill",
                autoDismissAfter: nil,
                onBodyTap: { [weak self] in
                    self?.dismissedVersion = info.latestVersion
                    self?.openDownloadPage()
                    AgentState.shared.dismissNotchMessage()
                },
                onDismissAsRead: { [weak self] in
                    self?.dismissedVersion = info.latestVersion
                }
            )
        )
    }

    private func fetchManifest(from url: URL) async throws -> RemoteVersionManifest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8.0)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(
                domain: "MochiUpdate",
                code: code,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"]
            )
        }
        return try Self.parseManifest(data: data)
    }

    // MARK: - Pure Helpers

    public nonisolated static func versionFileURL(for source: UpdateSource) -> URL {
        switch source {
        case .gitee: return giteeVersionURL
        case .github: return githubVersionURL
        }
    }

    public nonisolated static func preferredSourceOrder(
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> [UpdateSource] {
        let regionCode = locale.region?.identifier.uppercased() ?? ""
        let tzId = timeZone.identifier
        let chinaTimeZones: Set<String> = [
            "Asia/Shanghai",
            "Asia/Chongqing",
            "Asia/Harbin",
            "Asia/Urumqi"
        ]
        if regionCode == "CN" || chinaTimeZones.contains(tzId) {
            return [.gitee, .github]
        }
        return [.github, .gitee]
    }

    public nonisolated static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("v") || trimmed.hasPrefix("V")),
           trimmed.dropFirst().first?.isNumber == true {
            trimmed = String(trimmed.dropFirst())
        }
        return trimmed
    }

    public nonisolated static func isVersionDifferent(local: String, remote: String) -> Bool {
        let normalizedLocal = normalizeVersion(local)
        let normalizedRemote = normalizeVersion(remote)
        guard !normalizedLocal.isEmpty, !normalizedRemote.isEmpty else {
            return false
        }
        return normalizedLocal != normalizedRemote
    }

    public nonisolated static func parseManifest(data: Data) throws -> RemoteVersionManifest {
        try JSONDecoder().decode(RemoteVersionManifest.self, from: data)
    }

    public nonisolated static func resolveDownloadURL(
        manifest: RemoteVersionManifest,
        source: UpdateSource
    ) -> URL {
        if let raw = manifest.downloadUrl?.github?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let url = URL(string: raw) {
            return url
        }
        return githubReleasesURL
    }
}
