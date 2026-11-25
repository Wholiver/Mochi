import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var languageObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Resident background accessory application
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()
        languageObserver = NotificationCenter.default.addObserver(
            forName: .mochiLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.setupMainMenu()
        }

        // Initialize Notch Window and start resident display
        NotchWindowManager.shared.setup()

        // Configure macOS user notifications when running inside .app bundle
        NotificationManager.shared.setup()

        // Start ACP gateway subprocess (external agents)
        AgentProcessManager.shared.start()

        // Prewarm terminal WebView so saved tabs hydrate immediately on launch
        NotchTerminalView.prewarm()

        // Start launch + periodic version check
        AppUpdateManager.shared.start()

        print("🚀 Mochi launched successfully! Multi-agent gateway in the notch.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppUpdateManager.shared.stop()

        // Save all data before terminating
        AgentState.shared.saveAll()
        AgentState.shared.config.save()

        // Gracefully terminate backend server subprocess, agents, and PTY terminals
        AgentProcessManager.shared.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.t("退出 Mochi", "Quit Mochi"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
        editMenu.addItem(withTitle: L10n.t("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: L10n.t("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.t("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.t("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.t("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}

// Main execution entry point
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
