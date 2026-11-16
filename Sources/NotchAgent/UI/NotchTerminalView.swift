import SwiftUI
import WebKit

public extension Notification.Name {
    static let notchTerminalNewTab = Notification.Name("NotchTerminalNewTab")
    static let notchTerminalClear = Notification.Name("NotchTerminalClear")
}

@MainActor
private final class NotchTerminalController: NSObject, WKScriptMessageHandler {
    static let shared = NotchTerminalController()
    private static let stateDefaultsKey = "NotchTerminalStateV1"

    let webView: WKWebView
    private var observers: [NSObjectProtocol] = []

    private override init() {
        let config = WKWebViewConfiguration()
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences = preferences

        let userContent = WKUserContentController()
        if let savedJSON = UserDefaults.standard.string(forKey: Self.stateDefaultsKey),
           !savedJSON.isEmpty {
            let scriptSource = "window.__NOTCH_TERMINAL_INITIAL_STATE__ = \(savedJSON);"
            let userScript = WKUserScript(source: scriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            userContent.addUserScript(userScript)
        }
        config.userContentController = userContent

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.setValue(false, forKey: "drawsBackground")
        self.webView = wv

        super.init()
        userContent.add(self, name: "notchTerminalState")

        if let fileURL = NotchTerminalView.terminalFileURL() {
            wv.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())
        }

        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: .notchTerminalNewTab, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.webView.evaluateJavaScript("window.notchTerminal && window.notchTerminal.newTab()", completionHandler: nil)
                }
            }
        )
        observers.append(
            center.addObserver(forName: .notchTerminalClear, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.webView.evaluateJavaScript("window.notchTerminal && window.notchTerminal.clear()", completionHandler: nil)
                }
            }
        )
        observers.append(
            center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.webView.evaluateJavaScript("window.notchTerminal && window.notchTerminal.destroyAll && window.notchTerminal.destroyAll()", completionHandler: nil)
                }
            }
        )
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "notchTerminalState",
              let json = message.body as? String else { return }
        UserDefaults.standard.set(json, forKey: Self.stateDefaultsKey)
    }
}

public struct NotchTerminalView: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> WKWebView {
        NotchTerminalController.shared.webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        AgentProcessManager.shared.start()
        // Trigger fit when re-attached after notch expand or tab switch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            webView.evaluateJavaScript("window.notchTerminal && window.notchTerminal.fit && window.notchTerminal.fit()", completionHandler: nil)
        }
    }

    public static func terminalFileURL() -> URL? {
        let candidates: [URL?] = [
            Bundle.module.url(forResource: "terminal", withExtension: "html", subdirectory: "terminal"),
            Bundle.main.url(forResource: "terminal", withExtension: "html", subdirectory: "terminal"),
            Bundle.main.resourceURL?.appendingPathComponent("terminal/terminal.html"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Sources/NotchAgent/Resources/terminal/terminal.html")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
