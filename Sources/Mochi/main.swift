import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Resident background accessory application
        NSApp.setActivationPolicy(.accessory)

        // Initialize Notch Window and start resident display
        NotchWindowManager.shared.setup()

        // Configure macOS user notifications when running inside .app bundle
        NotificationManager.shared.setup()

        // Start ACP gateway subprocess (external agents)
        AgentProcessManager.shared.start()

        // Prewarm terminal WebView so saved tabs hydrate immediately on launch
        NotchTerminalView.prewarm()

        print("🚀 Mochi launched successfully! Multi-agent gateway in the notch.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Save all data before terminating
        AgentState.shared.saveAll()

        // Gracefully terminate backend server subprocess
        AgentProcessManager.shared.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}

// Main execution entry point
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
