import AppKit
import SwiftUI
import WebKit

/// WKWebView bridge for `Resources/opencode-ui/prompt-input.html`.
/// Swift owns file URLs and focus; the HTML editor owns text editing, pills, and keyboard.
public struct NotchMultilineEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var attachedFiles: [URL]
    var fontSize: CGFloat = 13
    var isFocused: FocusState<Bool>.Binding
    var placeholder: String = ""
    var onSubmit: () -> Void
    var onLineCountChanged: ((Int) -> Void)? = nil
    var onAttachFile: (() -> Void)? = nil

    private static var cachedHTML: String?

    public init(
        text: Binding<String>,
        attachedFiles: Binding<[URL]>,
        fontSize: CGFloat = 13,
        isFocused: FocusState<Bool>.Binding,
        placeholder: String = "",
        onSubmit: @escaping () -> Void,
        onLineCountChanged: ((Int) -> Void)? = nil,
        onAttachFile: (() -> Void)? = nil
    ) {
        self._text = text
        self._attachedFiles = attachedFiles
        self.fontSize = fontSize
        self.isFocused = isFocused
        self.placeholder = placeholder
        self.onSubmit = onSubmit
        self.onLineCountChanged = onLineCountChanged
        self.onAttachFile = onAttachFile
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "notchPrompt")
        config.userContentController = controller

        let webView = PromptWKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.registerForDraggedTypes([.fileURL])
        webView.onFilesDropped = { [weak coordinator = context.coordinator] urls in
            coordinator?.appendFiles(urls)
        }

        context.coordinator.webView = webView
        webView.loadHTMLString(Self.loadHTML(), baseURL: nil)
        return webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if let promptView = webView as? PromptWKWebView {
            promptView.onFilesDropped = { [weak coordinator = context.coordinator] urls in
                coordinator?.appendFiles(urls)
            }
        }

        guard context.coordinator.isLoaded else { return }
        if context.coordinator.isInternalUpdate { return }

        context.coordinator.syncFromSwift(
            text: text,
            files: attachedFiles,
            placeholder: placeholder,
            focused: isFocused.wrappedValue
        )
    }

    public static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "notchPrompt")
        (webView as? PromptWKWebView)?.onFilesDropped = nil
        coordinator.webView = nil
        Task { @MainActor in
            AgentState.shared.isEditorFocused = false
        }
    }

    // MARK: - HTML

    static func loadHTML() -> String {
        if let cached = cachedHTML { return cached }

        let candidates: [URL?] = [
            Bundle.module.url(forResource: "prompt-input", withExtension: "html", subdirectory: "opencode-ui"),
            Bundle.main.url(forResource: "prompt-input", withExtension: "html", subdirectory: "opencode-ui"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Sources/Mochi/Resources/opencode-ui/prompt-input.html")
        ]

        for candidate in candidates {
            guard let url = candidate,
                  let content = try? String(contentsOf: url, encoding: .utf8),
                  !content.isEmpty else { continue }
            cachedHTML = content
            return content
        }

        assertionFailure("prompt-input.html missing from bundle Resources/opencode-ui")
        let stub = """
        <!DOCTYPE html><html><body style="background:transparent;color:#fff;font:13px -apple-system">
        prompt-input.html 未找到
        </body></html>
        """
        cachedHTML = stub
        return stub
    }

    static func escapeForJS(_ string: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [string]),
              let json = String(data: data, encoding: .utf8),
              json.hasPrefix("["), json.hasSuffix("]") else {
            return "\"\""
        }
        return String(json.dropFirst().dropLast())
    }

    // MARK: - Coordinator

    public final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: NotchMultilineEditor
        weak var webView: PromptWKWebView?
        var isLoaded = false
        var isInternalUpdate = false
        var lastSyncedText = ""
        var lastSyncedFiles: [String] = []
        var lastSyncedPlaceholder = ""
        private var pillObserver: NSObjectProtocol?

        init(_ parent: NotchMultilineEditor) {
            self.parent = parent
            self.lastSyncedText = parent.text
            self.lastSyncedFiles = parent.attachedFiles.map(\.path)
            self.lastSyncedPlaceholder = parent.placeholder
            super.init()

            pillObserver = NotificationCenter.default.addObserver(
                forName: NSNotification.Name("NotchInsertPill"),
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let payload = note.object as? [String: Any] else { return }
                self?.insertPill(
                    type: (payload["type"] as? String) ?? "file",
                    name: payload["name"] as? String,
                    path: payload["path"] as? String,
                    src: payload["src"] as? String
                )
            }
        }

        deinit {
            if let pillObserver {
                NotificationCenter.default.removeObserver(pillObserver)
            }
        }

        func appendFiles(_ urls: [URL]) {
            guard !urls.isEmpty else { return }
            var next = parent.attachedFiles
            for url in urls {
                let standardized = url.standardizedFileURL
                if !next.contains(where: { $0.standardizedFileURL == standardized }) {
                    next.append(standardized)
                }
            }
            guard next != parent.attachedFiles else { return }
            isInternalUpdate = true
            parent.attachedFiles = next
            lastSyncedFiles = next.map(\.path)
            pushFilesToEditor(lastSyncedFiles)
            DispatchQueue.main.async { [weak self] in
                self?.isInternalUpdate = false
            }
        }

        func syncFromSwift(text: String, files: [URL], placeholder: String, focused: Bool) {
            guard let webView else { return }

            if placeholder != lastSyncedPlaceholder {
                lastSyncedPlaceholder = placeholder
                let escaped = NotchMultilineEditor.escapeForJS(placeholder)
                webView.evaluateJavaScript("window.notchSetPlaceholder && window.notchSetPlaceholder(\(escaped))")
            }

            let filePaths = files.map(\.path)
            let shouldClear = text.isEmpty && files.isEmpty
            if shouldClear {
                if lastSyncedText != "" || !lastSyncedFiles.isEmpty {
                    lastSyncedText = ""
                    lastSyncedFiles = []
                    webView.evaluateJavaScript("window.notchClear && window.notchClear()")
                }
            } else {
                if text != lastSyncedText {
                    lastSyncedText = text
                    let escaped = NotchMultilineEditor.escapeForJS(text)
                    webView.evaluateJavaScript("window.notchSetText && window.notchSetText(\(escaped))")
                }
                if filePaths != lastSyncedFiles {
                    lastSyncedFiles = filePaths
                    pushFilesToEditor(filePaths)
                }
            }

            if focused, !isWebViewFirstResponder(webView) {
                webView.evaluateJavaScript("window.notchFocus && window.notchFocus()")
            }
        }

        private func isWebViewFirstResponder(_ webView: WKWebView) -> Bool {
            guard let responder = webView.window?.firstResponder else { return false }
            if responder === webView { return true }
            if let view = responder as? NSView {
                return view.isDescendant(of: webView)
            }
            return false
        }

        private func pushFilesToEditor(_ filePaths: [String]) {
            guard let webView,
                  let data = try? JSONSerialization.data(withJSONObject: filePaths),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.notchSetFiles && window.notchSetFiles(\(json))")
        }

        public func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "notchPrompt",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            switch type {
            case "input":
                applyEditorState(body, submit: false)
            case "submit":
                applyEditorState(body, submit: true)
            case "lineCount":
                if let count = body["count"] as? Int {
                    parent.onLineCountChanged?(count)
                }
            case "focus":
                if let focused = body["focused"] as? Bool {
                    if AgentState.shared.isEditorFocused != focused {
                        AgentState.shared.isEditorFocused = focused
                    }
                    if focused {
                        AgentState.shared.isInputActive = true
                    }
                    if parent.isFocused.wrappedValue != focused {
                        parent.isFocused.wrappedValue = focused
                    }
                }
            case "action":
                if (body["action"] as? String) == "attachFile" {
                    parent.onAttachFile?()
                }
            case "imagePaste":
                handleImagePaste(body)
            default:
                break
            }
        }

        private func applyEditorState(_ body: [String: Any], submit: Bool) {
            let text = (body["text"] as? String) ?? ""
            let rawFiles = (body["files"] as? [String]) ?? []
            let files = Self.urls(from: rawFiles)

            isInternalUpdate = true
            lastSyncedText = text
            lastSyncedFiles = rawFiles

            if parent.text != text {
                parent.text = text
            }
            if parent.attachedFiles != files {
                parent.attachedFiles = files
            }
            if let count = body["lineCount"] as? Int {
                parent.onLineCountChanged?(count)
            }

            if submit {
                parent.onSubmit()
            }

            DispatchQueue.main.async { [weak self] in
                self?.isInternalUpdate = false
            }
        }

        private func handleImagePaste(_ body: [String: Any]) {
            guard let dataUrl = body["dataUrl"] as? String,
                  let base64Part = dataUrl.components(separatedBy: ",").last,
                  let imageData = Data(base64Encoded: base64Part) else { return }

            let rawName = body["name"] as? String
            let name = (rawName?.isEmpty == false)
                ? rawName!
                : "screenshot_\(Int(Date().timeIntervalSince1970)).png"
            let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
            try? imageData.write(to: tempURL)
            DispatchQueue.main.async { [weak self] in
                self?.appendFiles([tempURL])
            }
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            // Reset lastSynced* so initial Swift binding values (text, files, placeholder)
            // are pushed into the freshly loaded WKWebView.
            lastSyncedText = ""
            lastSyncedFiles = []
            lastSyncedPlaceholder = ""
            syncFromSwift(
                text: parent.text,
                files: parent.attachedFiles,
                placeholder: parent.placeholder,
                focused: parent.isFocused.wrappedValue
            )
        }

        func insertPill(type: String, name: String? = nil, path: String? = nil, src: String? = nil) {
            guard let webView else { return }
            var payload: [String: Any] = ["type": type]
            if let name { payload["name"] = name }
            if let path { payload["path"] = path }
            if let src { payload["src"] = src }
            guard let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.notchInsertPill && window.notchInsertPill(\(json))")
        }

        static func urls(from rawFiles: [String]) -> [URL] {
            rawFiles.compactMap { path in
                if path.hasPrefix("file://"), let url = URL(string: path) {
                    return url.standardizedFileURL
                }
                guard !path.isEmpty else { return nil }
                return URL(fileURLWithPath: path).standardizedFileURL
            }
        }
    }
}

// MARK: - Native file drop (WKWebView does not expose file.path to JS)

final class PromptWKWebView: WKWebView {
    var onFilesDropped: (([URL]) -> Void)?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        setValue(false, forKey: "drawsBackground")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(from: sender).isEmpty else { return [] }
        evaluateJavaScript("window.notchDragEnter && window.notchDragEnter()")
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        evaluateJavaScript("window.notchDragLeave && window.notchDragLeave()")
        return true
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        evaluateJavaScript("window.notchDragLeave && window.notchDragLeave()")
        super.draggingExited(sender)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        evaluateJavaScript("window.notchDragLeave && window.notchDragLeave()")
        super.concludeDragOperation(sender)
    }

    private func fileURLs(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: options
        ) as? [URL] ?? []
        return urls.map(\.standardizedFileURL)
    }
}
