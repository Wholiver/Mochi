import SwiftUI
import WebKit
import AppKit
import QuartzCore

public struct BloubView: NSViewRepresentable {
    @ObservedObject var state = AgentState.shared
    public var size: CGFloat = 32

    private static var cachedHTML: String?

    public init(size: CGFloat = 32) {
        self.size = size
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public func makeNSView(context: Context) -> WKWebView {
        let webView = BloubWebViewPool.shared.acquire(size: size)
        context.coordinator.parent = self
        context.coordinator.attach(webView: webView)
        return webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.webView !== webView {
            context.coordinator.attach(webView: webView)
        }

        if webView.frame.size.width != size || webView.frame.size.height != size {
            webView.frame = CGRect(x: 0, y: 0, width: size, height: size)
        }

        context.coordinator.syncStateAndShape(force: false)
        context.coordinator.updateTrackingState()
        context.coordinator.pushGazeIfNeeded(force: false)
    }

    public static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.stopMouseTracking()
        coordinator.webView = nil
        if let bloubWebView = webView as? BloubWebView {
            bloubWebView.coordinator = nil
        }
        BloubWebViewPool.shared.recycle(webView)
    }

    static func getHTMLContent() -> String? {
        if let cached = cachedHTML {
            return cached
        }
        if let htmlURL = Bundle.module.url(forResource: "bloub", withExtension: "html", subdirectory: "bloub"),
           let content = try? String(contentsOf: htmlURL, encoding: .utf8) {
            cachedHTML = content
            return content
        }

        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/NotchAgent/Resources/bloub/bloub.html")
        if let content = try? String(contentsOf: devURL, encoding: .utf8) {
            cachedHTML = content
            return content
        }

        if let appURL = Bundle.main.url(forResource: "bloub", withExtension: "html", subdirectory: "bloub"),
           let content = try? String(contentsOf: appURL, encoding: .utf8) {
            cachedHTML = content
            return content
        }
        return nil
    }

    private func loadContent(into webView: WKWebView) {
        if let content = Self.getHTMLContent() {
            webView.loadHTMLString(content, baseURL: nil)
        }
    }

    public final class Coordinator: NSObject {
        var parent: BloubView
        weak var webView: WKWebView?
        var lastState: String = ""
        var lastShape: String = ""
        private var lastYaw: Double = 0
        private var lastPitch: Double = 0
        private var lastPushAt: CFTimeInterval = 0
        private var localMonitor: Any?
        private var globalMonitor: Any?

        // Gaze degrees relative to face center (matches Bloub setLook mix)
        private let maxYaw: CGFloat = 38
        private let maxPitch: CGFloat = 30

        init(_ parent: BloubView) {
            self.parent = parent
        }

        deinit {
            stopMouseTracking()
        }

        @MainActor
        func attach(webView: WKWebView) {
            if let old = self.webView as? BloubWebView, old !== webView {
                old.coordinator = nil
            }
            self.webView = webView
            if let bloubWebView = webView as? BloubWebView {
                bloubWebView.coordinator = self
            }
            updateTrackingState()
        }

        @MainActor
        var isWebViewVisible: Bool {
            guard let webView else { return false }
            guard let window = webView.window else { return false }
            guard window.isVisible, window.alphaValue > 0.01 else { return false }
            guard !webView.isHiddenOrHasHiddenAncestor else { return false }
            guard webView.alphaValue > 0.01 else { return false }
            guard webView.bounds.width > 1, webView.bounds.height > 1 else { return false }
            guard webView.superview != nil else { return false }
            return true
        }

        @MainActor
        func updateTrackingState() {
            if isWebViewVisible {
                startMouseTracking()
            } else {
                stopMouseTracking()
            }
        }

        @MainActor
        func startMouseTracking() {
            guard isWebViewVisible else { return }
            guard localMonitor == nil && globalMonitor == nil else { return }

            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
                self?.handleMouseMoved()
                return event
            }

            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
                self?.handleMouseMoved()
            }
        }

        func stopMouseTracking() {
            if let local = localMonitor {
                NSEvent.removeMonitor(local)
                localMonitor = nil
            }
            if let global = globalMonitor {
                NSEvent.removeMonitor(global)
                globalMonitor = nil
            }
        }

        @MainActor
        private func handleMouseMoved() {
            guard isWebViewVisible else {
                stopMouseTracking()
                return
            }
            pushGazeIfNeeded(force: false)
        }

        @MainActor
        func syncStateAndShape(force: Bool = false) {
            guard let webView else { return }
            let currentState = parent.state.bloubState
            let currentShape = parent.state.bloubShape

            if force || lastState != currentState {
                lastState = currentState
                let script = "if (window.setBloubState) { window.setBloubState('\(currentState)'); }"
                webView.evaluateJavaScript(script, completionHandler: nil)
            }

            if force || lastShape != currentShape {
                lastShape = currentShape
                let script = "if (window.setBloubShape) { window.setBloubShape('\(currentShape)'); }"
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
        }

        @MainActor
        func pushGazeIfNeeded(force: Bool = false) {
            guard isWebViewVisible, let webView, let window = webView.window else { return }

            let now = CACurrentMediaTime()
            if !force, now - lastPushAt < 1.0 / 30.0 { return }
            if !force {
                lastPushAt = now
            }

            let viewBounds = webView.bounds
            guard viewBounds.width > 1, viewBounds.height > 1 else { return }

            let mouse = NSEvent.mouseLocation
            let viewRectInWindow = webView.convert(viewBounds, to: nil)
            let viewRectOnScreen = window.convertToScreen(viewRectInWindow)
            let center = CGPoint(x: viewRectOnScreen.midX, y: viewRectOnScreen.midY)

            let halfW = max(viewRectOnScreen.width * 0.5, 1)
            let halfH = max(viewRectOnScreen.height * 0.5, 1)

            // Bloub: yaw+ → eyes right; pitch+ → eyes up.
            // AppKit: X right, Y up. Match cursor on both axes.
            let dx = CGFloat((mouse.x - center.x) / halfW)
            let dy = CGFloat((mouse.y - center.y) / halfH)

            let yaw = Double(max(-1, min(1, dx)) * maxYaw)
            let pitch = Double(max(-1, min(1, dy)) * maxPitch)

            if !force,
               abs(yaw - lastYaw) < 0.35,
               abs(pitch - lastPitch) < 0.35 {
                return
            }

            lastYaw = yaw
            lastPitch = pitch
            lastPushAt = now

            let script = String(
                format: "if (window.setBloubGaze) { window.setBloubGaze(%.2f, %.2f); }",
                yaw,
                pitch
            )
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }
}

// MARK: - Bloub WebView & Pool

@MainActor
final class BloubWebView: WKWebView, WKNavigationDelegate {
    weak var coordinator: BloubView.Coordinator?
    var isLoaded = false

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        self.navigationDelegate = self
        self.setValue(false, forKey: "drawsBackground")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        coordinator?.syncStateAndShape(force: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        coordinator?.updateTrackingState()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        coordinator?.updateTrackingState()
    }

    override func viewDidHide() {
        super.viewDidHide()
        coordinator?.updateTrackingState()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        coordinator?.updateTrackingState()
    }
}

@MainActor
final class BloubWebViewPool {
    static let shared = BloubWebViewPool()

    private var pool: [BloubWebView] = []
    private let maxPoolSize = 3

    private init() {}

    func acquire(size: CGFloat) -> BloubWebView {
        let view: BloubWebView
        if let recycled = pool.popLast() {
            view = recycled
        } else {
            view = createNewWebView(size: size)
        }
        view.removeFromSuperview()
        view.frame = CGRect(x: 0, y: 0, width: size, height: size)
        return view
    }

    func recycle(_ webView: WKWebView) {
        guard let bloubView = webView as? BloubWebView else { return }
        bloubView.removeFromSuperview()
        bloubView.coordinator = nil

        if pool.count < maxPoolSize && !pool.contains(where: { $0 === bloubView }) {
            pool.append(bloubView)
        }
    }

    private func createNewWebView(size: CGFloat) -> BloubWebView {
        let config = WKWebViewConfiguration()
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = prefs

        let view = BloubWebView(frame: CGRect(x: 0, y: 0, width: size, height: size), configuration: config)
        if let html = BloubView.getHTMLContent() {
            view.loadHTMLString(html, baseURL: nil)
        }
        return view
    }
}
