import AppKit
import Foundation
import ServiceManagement

/// Manages app-level lifecycle: Launch at Login (SMAppService) and clean Quit / Restart.
@MainActor
public final class AppLifecycleManager: ObservableObject {
    public static let shared = AppLifecycleManager()

    @Published public private(set) var launchAtLoginEnabled: Bool = false
    @Published public private(set) var launchAtLoginRequiresApproval: Bool = false
    @Published public private(set) var isTerminating: Bool = false

    private init() {
        refreshLaunchAtLoginStatus()
    }

    public var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    public func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLoginEnabled = (status == .enabled || status == .requiresApproval)
        launchAtLoginRequiresApproval = (status == .requiresApproval)
    }

    /// Toggles macOS Login Item registration via SMAppService.mainApp.
    /// Returns a user-facing error message if registration fails.
    @discardableResult
    public func setLaunchAtLogin(_ enabled: Bool) -> String? {
        guard isRunningInAppBundle else {
            refreshLaunchAtLoginStatus()
            return L10n.t(
                "请在打包后的 Mochi.app 中开启开机自启动",
                "Please enable Launch at Login from the packaged Mochi.app"
            )
        }

        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status != .notRegistered {
                    try SMAppService.mainApp.unregister()
                }
            }
            refreshLaunchAtLoginStatus()
            return nil
        } catch {
            refreshLaunchAtLoginStatus()
            return error.localizedDescription
        }
    }

    public func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Gracefully stops all terminals, agents, and gateway processes, then quits Mochi.
    public func quitApp() {
        guard !isTerminating else { return }
        isTerminating = true
        prepareForShutdown()

        DispatchQueue.global(qos: .userInitiated).async {
            AgentProcessManager.shared.stop()
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    /// Gracefully stops all terminals, agents, and gateway processes, waits for exit,
    /// and then relaunches a fresh instance of Mochi after this process terminates.
    public func restartApp() {
        guard !isTerminating else { return }
        isTerminating = true
        prepareForShutdown()

        let currentPid = ProcessInfo.processInfo.processIdentifier
        let bundleURL = Bundle.main.bundleURL
        let executableURL = Bundle.main.executableURL

        DispatchQueue.global(qos: .userInitiated).async {
            // 1. Ensure gateway, all ACP agents, and all PTY terminal sessions have exited.
            AgentProcessManager.shared.stop()

            // 2. Spawn a detached watcher that waits for this Mochi PID to exit before relaunching.
            let relaunched = Self.spawnDetachedRelauncher(
                waitingForPid: currentPid,
                bundleURL: bundleURL,
                executableURL: executableURL
            )
            if !relaunched {
                print("⚠️ Failed to spawn detached relaunch helper")
            }

            // 3. Terminate the current Mochi app process.
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    private func prepareForShutdown() {
        AgentState.shared.saveAll()
        AgentState.shared.config.save()
        NotificationCenter.default.post(name: .notchTerminalDestroyAll, object: nil)
    }

    /// Builds the `/bin/sh` command string used to wait for `pid` to exit and then relaunch Mochi.
    public static func buildRelaunchShellScript(
        waitingForPid pid: Int32,
        bundleURL: URL,
        executableURL: URL?
    ) -> String? {
        let launchCommand: String
        if bundleURL.pathExtension.lowercased() == "app" {
            let escaped = shellSingleQuote(bundleURL.path)
            launchCommand = "/usr/bin/open -n \(escaped)"
        } else if let execPath = executableURL?.path, !execPath.isEmpty {
            let escaped = shellSingleQuote(execPath)
            launchCommand = "\(escaped) >/dev/null 2>&1 &"
        } else {
            return nil
        }

        // Wait up to ~15s (150 * 0.1s) for the old Mochi PID to exit completely before relaunching.
        return """
        i=0
        while /bin/kill -0 \(pid) 2>/dev/null && [ $i -lt 150 ]; do
          /bin/sleep 0.1
          i=$((i + 1))
        done
        \(launchCommand)
        """
    }

    private static func spawnDetachedRelauncher(
        waitingForPid pid: Int32,
        bundleURL: URL,
        executableURL: URL?
    ) -> Bool {
        guard let script = buildRelaunchShellScript(
            waitingForPid: pid,
            bundleURL: bundleURL,
            executableURL: executableURL
        ) else {
            return false
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            return true
        } catch {
            print("❌ Failed to launch relauncher: \(error.localizedDescription)")
            return false
        }
    }

    private static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
