import SwiftUI
import WebKit

public extension Notification.Name {
    static let notchTerminalNewTab = Notification.Name("NotchTerminalNewTab")
    static let notchTerminalClear = Notification.Name("NotchTerminalClear")
    static let notchOpenTerminalTab = Notification.Name("NotchOpenTerminalTab")
    static let notchTerminalDestroyAll = Notification.Name("NotchTerminalDestroyAll")
}

@MainActor
private final class NotchTerminalController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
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
        UserDefaults.standard.removeObject(forKey: Self.stateDefaultsKey)
        config.userContentController = userContent

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.setValue(false, forKey: "drawsBackground")
        self.webView = wv

        super.init()
        wv.navigationDelegate = self
        userContent.add(self, name: "notchTerminalState")
        userContent.add(self, name: "notchTerminalEvent")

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
            center.addObserver(forName: .notchOpenTerminalTab, object: nil, queue: .main) { [weak self] notification in
                guard let tabId = notification.object as? String,
                      !tabId.isEmpty,
                      let encoded = try? JSONEncoder().encode(tabId),
                      let jsLiteral = String(data: encoded, encoding: .utf8) else { return }
                Task { @MainActor in
                    self?.webView.evaluateJavaScript(
                        "window.notchTerminal && window.notchTerminal.activateTab && window.notchTerminal.activateTab(\(jsLiteral))",
                        completionHandler: nil
                    )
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
        observers.append(
            center.addObserver(forName: .notchTerminalDestroyAll, object: nil, queue: .main) { [weak self] _ in
                self?.webView.evaluateJavaScript("window.notchTerminal && window.notchTerminal.destroyAll && window.notchTerminal.destroyAll()", completionHandler: nil)
            }
        )
        observers.append(
            center.addObserver(forName: .mochiLanguageDidChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    let lang = L10n.shortCode
                    self?.webView.evaluateJavaScript(
                        "window.notchTerminal && window.notchTerminal.setLanguage && window.notchTerminal.setLanguage('\(lang)')",
                        completionHandler: nil
                    )
                }
            }
        )
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let lang = L10n.shortCode
        webView.evaluateJavaScript(
            "window.notchTerminal && window.notchTerminal.setLanguage && window.notchTerminal.setLanguage('\(lang)')",
            completionHandler: nil
        )
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "notchTerminalState",
           let json = message.body as? String {
            UserDefaults.standard.set(json, forKey: Self.stateDefaultsKey)
            return
        }

        if message.name == "notchTerminalEvent",
           let json = message.body as? String,
           let data = json.data(using: .utf8),
           let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let type = payload["type"] as? String,
           type == "taskCompleted" {
            // Only notify via macOS notification when the notch is collapsed.
            guard !AgentState.shared.isExpanded else { return }
            let tabId = (payload["tabId"] as? String) ?? ""
            let tabTitle = (payload["tabTitle"] as? String) ?? L10n.t("终端", "Terminal")
            let processName = (payload["processName"] as? String) ?? ""
            let sessionId = (payload["sessionId"] as? String) ?? ""
            NotificationManager.shared.notifyTerminalTaskCompleted(
                tabId: tabId,
                tabTitle: tabTitle,
                processName: processName,
                sessionId: sessionId
            )

            let cleanTitle = tabTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveTitle = cleanTitle.isEmpty ? L10n.t("终端", "Terminal") : cleanTitle
            let bannerText = processName.isEmpty
                ? L10n.t("\(effectiveTitle) 命令已完成", "\(effectiveTitle) command finished")
                : L10n.t("\(effectiveTitle) · \(processName) 已完成", "\(effectiveTitle) · \(processName) finished")
            AgentState.shared.presentNotchMessage(
                NotchBannerMessage(
                    kind: .terminalDone,
                    tone: .success,
                    badge: L10n.t("终端", "Terminal"),
                    text: bannerText,
                    autoDismissAfter: 4.5,
                    onBodyTap: {
                        let state = AgentState.shared
                        state.dismissNotchMessage()
                        state.isExpanded = true
                        NotificationCenter.default.post(name: .notchOpenTerminalTab, object: tabId)
                    }
                )
            )
        }
    }
}

public struct NotchTerminalView: NSViewRepresentable {
    public init() {}

    @MainActor
    public static func prewarm() {
        _ = NotchTerminalController.shared
    }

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
                .appendingPathComponent("Sources/Mochi/Resources/terminal/terminal.html")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
