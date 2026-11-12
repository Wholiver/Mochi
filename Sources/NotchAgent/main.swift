import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Resident background accessory application
        NSApp.setActivationPolicy(.accessory)

        // Initialize Notch Window and start resident display
        NotchWindowManager.shared.setup()

        // Start backend agent server subprocess
        AgentProcessManager.shared.start()

        print("🚀 NotchAgent launched successfully! Resident in top notch bar.")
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
