import AppKit
import SwiftUI
import WebKit

public final class NotchHostingView<Content: View>: NSHostingView<Content> {
    public var isExpanded: Bool = false {
        didSet {
            if isExpanded {
                cancelNativeHoverExpand()
            }
        }
    }
    public var closedWidth: CGFloat = 210
    public var closedHeight: CGFloat = 32
    public var openWidth: CGFloat = 640
    public var openHeight: CGFloat = 210
    public var isHiddenInFullScreen: Bool = false {
        didSet {
            if shouldSuppressClosedTriggersInFullScreen {
                cancelNativeHoverExpand()
            }
        }
    }

    private var shouldSuppressClosedTriggersInFullScreen: Bool {
        !AgentState.shared.screenMetrics.hasPhysicalNotch && isHiddenInFullScreen && !isExpanded
    }

    /// 标记当前展开状态是否由外部拖拽文件悬停触发
    public internal(set) var wasExpandedByDrag: Bool = false
    private var dragExitDebounceTask: Task<Void, Never>?
    private var cachedDragSequence: Int = -1
    private var cachedHasFiles: Bool = false

    private var nativeHoverExpandTask: Task<Void, Never>?
    private var notchTrackingArea: NSTrackingArea?

    @MainActor required public init(rootView: Content) {
        super.init(rootView: rootView)
        setupLayerBacking()
        setupDragAndDrop()
    }

    @MainActor required dynamic public init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayerBacking()
        setupDragAndDrop()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setupLayerBacking()
        setupDragAndDrop()
        window?.acceptsMouseMovedEvents = true
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let oldArea = notchTrackingArea {
            removeTrackingArea(oldArea)
        }
        let options: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .mouseMoved,
            .activeAlways,
            .inVisibleRect
        ]
        let newArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(newArea)
        notchTrackingArea = newArea
    }

    public override func mouseMoved(with event: NSEvent) {
        checkNativeHover(windowPoint: event.locationInWindow)
        super.mouseMoved(with: event)
    }

    public override func mouseEntered(with event: NSEvent) {
        checkNativeHover(windowPoint: event.locationInWindow)
        super.mouseEntered(with: event)
    }

    public override func mouseExited(with event: NSEvent) {
        cancelNativeHoverExpand()
        super.mouseExited(with: event)
    }

    private func setupLayerBacking() {
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    /// Nonactivating panels often deliver scroll to the window underneath.
    /// Forward wheel events into the deepest NSScrollView under the cursor.
    public override func scrollWheel(with event: NSEvent) {
        let windowPoint = event.locationInWindow
        guard isPointInScrollableArea(windowPoint: windowPoint) else {
            super.scrollWheel(with: event)
            return
        }

        let point = convert(windowPoint, from: nil)
        guard bounds.contains(point) else {
            super.scrollWheel(with: event)
            return
        }

        if let scrollView = deepestScrollView(at: point) {
            window?.makeKey()
            scrollView.scrollWheel(with: event)
            return
        }
        // Prompt editor is a WKWebView (contenteditable scrolls inside the page).
        if let webView = deepestWebView(at: point) {
            window?.makeKey()
            webView.scrollWheel(with: event)
            return
        }
        super.scrollWheel(with: event)
    }

    private func deepestScrollView(at point: NSPoint) -> NSScrollView? {
        deepestView(at: point, as: NSScrollView.self)
    }

    private func deepestWebView(at point: NSPoint) -> WKWebView? {
        deepestView(at: point, as: WKWebView.self)
    }

    private func deepestView<T: NSView>(at point: NSPoint, as type: T.Type) -> T? {
        let windowPoint = convert(point, to: nil)
        if let hit = super.hitTest(windowPoint) {
            var curr: NSView? = hit
            while let view = curr, view !== self {
                if let match = view as? T {
                    return match
                }
                curr = view.superview
            }
        }

        var best: T?
        func visit(_ view: NSView) {
            let local = view.convert(point, from: self)
            guard view.bounds.contains(local), !view.isHidden, view.alphaValue > 0.01 else { return }
            if let match = view as? T {
                best = match
            }
            for child in view.subviews {
                visit(child)
            }
        }
        visit(self)
        return best
    }

    private func setupDragAndDrop() {
        registerForDraggedTypes([
            .fileURL,
            NSPasteboard.PasteboardType("public.file-url"),
            NSPasteboard.PasteboardType("NSFilenamesPboardType"),
            NSPasteboard.PasteboardType("com.apple.finder.node"),
            NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url"),
            NSPasteboard.PasteboardType("Apple URL pasteboard type")
        ])
    }

    public func isPointInsideNotch(windowPoint: NSPoint) -> Bool {
        if shouldSuppressClosedTriggersInFullScreen {
            return false
        }

        let metrics = NotchScreenMetrics(screen: NSScreen.notchScreen)
        let baseClosedWidth = metrics.hasPhysicalNotch ? metrics.closedWidth : closedWidth
        let baseClosedHeight = metrics.hasPhysicalNotch ? metrics.closedHeight : closedHeight
        let bannerSize = AgentState.shared.compactNotchSize
        let effectiveClosedWidth = bannerSize.width > 0 ? max(baseClosedWidth, bannerSize.width) : baseClosedWidth
        let effectiveClosedHeight = bannerSize.height > 0 ? max(baseClosedHeight, bannerSize.height) : baseClosedHeight

        let currentWidth = isExpanded ? openWidth : effectiveClosedWidth
        let currentHeight = isExpanded ? openHeight : effectiveClosedHeight

        // Centered horizontally at the top of the hosting view bounds
        let notchX = (bounds.width - currentWidth) / 2
        let notchY = bounds.height - currentHeight

        let slopX: CGFloat = isExpanded ? 16 : 4
        let slopY: CGFloat = isExpanded ? 12 : 4
        let activeNotchRect = NSRect(
            x: notchX - slopX,
            y: notchY - slopY,
            width: currentWidth + (slopX * 2),
            height: currentHeight + (slopY * 2)
        )

        if isExpanded && AgentState.shared.isOptionsMenuOpen && AgentState.shared.isAnyRightSubmenuOpen {
            if modelSubmenuRect(notchY: notchY).contains(windowPoint) {
                return true
            }
            if AgentState.shared.isEffortSubmenuVisible && effortSubmenuRect(notchY: notchY).contains(windowPoint) {
                return true
            }
        }

        return activeNotchRect.contains(windowPoint) || (isExpanded && cornerHandleRect().contains(windowPoint))
    }

    private func modelSubmenuRect(notchY: CGFloat) -> NSRect {
        // Matches AgentModelSubmenuView placement in NotchView:
        // leading = center(bounds.width / 2) + 199, width 248, bottom padding 56.
        NSRect(
            x: bounds.width / 2 + 199 - 12,
            y: notchY + 56 - 12,
            width: 272,
            height: min(openHeight, 260)
        )
    }

    private func effortSubmenuRect(notchY: CGFloat) -> NSRect {
        // Matches AgentEffortSubmenuView placement 8pt to the right of AgentModelSubmenuView:
        // leading = center(bounds.width / 2) + 199 + 248 + 8, width 240, bottom padding 56.
        NSRect(
            x: bounds.width / 2 + 199 + 248 + 8 - 12,
            y: notchY + 56 - 12,
            width: 264,
            height: min(openHeight, 210)
        )
    }

    public func cornerHandleRect() -> NSRect {
        let notchX = (bounds.width - openWidth) / 2
        let notchY = bounds.height - openHeight
        let handleCenterX = notchX + openWidth + 20
        let handleCenterY = notchY - 20
        return NSRect(
            x: handleCenterX - 36,
            y: handleCenterY - 36,
            width: 72,
            height: 72
        )
    }

    /// Determines whether the given window point is in an area that can receive scroll events.
    /// Returns false if collapsed, outside the notch, in the top island header/notch cutout,
    /// or in non-scroll control zones like the corner resize handle.
    public func isPointInScrollableArea(windowPoint: NSPoint) -> Bool {
        guard isExpanded else { return false }
        guard isPointInsideNotch(windowPoint: windowPoint) else { return false }

        // Floating right-side submenu overflows outside openWidth; allow scrolling inside it.
        if AgentState.shared.isOptionsMenuOpen && AgentState.shared.isAnyRightSubmenuOpen {
            let notchY = bounds.height - openHeight
            if modelSubmenuRect(notchY: notchY).contains(windowPoint) {
                return true
            }
        }

        // Top island header bar (tabs & notch/pill cutout) is a known non-scroll area
        let headerHeight = max(32, NotchScreenMetrics(screen: NSScreen.notchScreen).closedHeight)
        if windowPoint.y >= bounds.height - headerHeight {
            return false
        }

        // Corner resize handle is a known non-scroll area
        if cornerHandleRect().contains(windowPoint) {
            return false
        }

        // Content body bounds check
        let notchX = (bounds.width - openWidth) / 2
        let notchY = bounds.height - openHeight
        let contentRect = NSRect(x: notchX, y: notchY, width: openWidth, height: max(0, openHeight - 32))
        guard contentRect.contains(windowPoint) else { return false }

        return true
    }

    public func isPointInsideNotch(screenPoint: NSPoint) -> Bool {
        guard let window = self.window else { return false }
        let winPoint = window.convertPoint(fromScreen: screenPoint)
        return isPointInsideNotch(windowPoint: winPoint)
    }

    public func isPointInsideSubmenus(screenPoint: NSPoint) -> Bool {
        guard isExpanded,
              AgentState.shared.isOptionsMenuOpen,
              AgentState.shared.isAnyRightSubmenuOpen,
              let window = self.window else { return false }
        let winPoint = window.convertPoint(fromScreen: screenPoint)
        let notchY = bounds.height - openHeight
        if modelSubmenuRect(notchY: notchY).contains(winPoint) {
            return true
        }
        if AgentState.shared.isEffortSubmenuVisible && effortSubmenuRect(notchY: notchY).contains(winPoint) {
            return true
        }
        return false
    }

    public func isPointInsideDragCatchZone(windowPoint: NSPoint) -> Bool {
        let metrics = NotchScreenMetrics(screen: NSScreen.notchScreen)
        let effectiveClosedWidth = metrics.hasPhysicalNotch ? metrics.closedWidth : closedWidth

        let catchWidth: CGFloat
        let catchHeight: CGFloat

        if isExpanded {
            // When expanded: match visible openWidth + 20pt slop, openHeight + 20pt bottom slop
            catchWidth = min(bounds.width, openWidth + 20)
            catchHeight = openHeight + 20
        } else {
            // When collapsed: responsive top catch zone (520pt wide, 90pt deep from screen top)
            catchWidth = min(bounds.width, max(520, effectiveClosedWidth + 180))
            catchHeight = 90
        }

        let catchX = (bounds.width - catchWidth) / 2
        let catchY = bounds.height - catchHeight

        let dragRect = NSRect(
            x: catchX,
            y: catchY,
            width: catchWidth,
            height: catchHeight
        )

        return dragRect.contains(windowPoint)
    }

    public func isPointInsideDragCatchZone(screenPoint: NSPoint) -> Bool {
        guard let window = self.window else { return false }
        let winPoint = window.convertPoint(fromScreen: screenPoint)
        return isPointInsideDragCatchZone(windowPoint: winPoint)
    }

    public func isLocationInsideDragZone(_ sender: NSDraggingInfo) -> Bool {
        // Direct window coordinates check (synchronous, 0ms latency, no WindowServer IPC)
        if isPointInsideDragCatchZone(windowPoint: sender.draggingLocation) {
            return true
        }
        // Fallback only if location is (0, 0)
        if sender.draggingLocation == .zero, let window = self.window, window.isVisible {
            return isPointInsideDragCatchZone(screenPoint: NSEvent.mouseLocation)
        }
        return false
    }

    public func isLocationInsideNotch(_ sender: NSDraggingInfo) -> Bool {
        return isLocationInsideDragZone(sender)
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        // If user is actively dragging notch height, keep 100% mouse capture so tracking never drops
        if AgentState.shared.isDraggingNotchHeight {
            return self
        }

        // If an explicit mouse click is happening (left/right/other mouse down):
        // We only intercept if it's strictly inside the visible notch geometry,
        // so clicks on apps/menu bar outside the visible notch pass through cleanly.
        if let event = NSApp.currentEvent,
           event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown {
            if !isPointInsideNotch(windowPoint: point) {
                return nil
            }
            return super.hitTest(point) ?? self
        }

        // If normal mouse hovering (mouse moved without drag):
        if let event = NSApp.currentEvent, event.type == .mouseMoved {
            if !isPointInsideNotch(windowPoint: point) {
                cancelNativeHoverExpand()
                return nil
            }
            checkNativeHover(windowPoint: point)
            return super.hitTest(point) ?? self
        }

        // For active file drag-and-drop hit testing: return self directly without heavy view tree traversal
        if NSApp.currentEvent?.type == .leftMouseDragged,
           isPointInsideDragCatchZone(windowPoint: point) {
            return self
        }

        if !isPointInsideNotch(windowPoint: point) {
            cancelNativeHoverExpand()
            return nil
        }

        return super.hitTest(point) ?? self
    }

    // MARK: - Native AppKit Hover Expand Fallback

    private func checkNativeHover(windowPoint: NSPoint) {
        guard !shouldSuppressClosedTriggersInFullScreen,
              !AgentState.shared.isBlockingHoverExpandForNotchMessage else {
            cancelNativeHoverExpand()
            return
        }
        guard !isExpanded && !AgentState.shared.isExpanded else {
            cancelNativeHoverExpand()
            return
        }
        guard AgentState.shared.config.autoExpandOnHover else {
            cancelNativeHoverExpand()
            return
        }
        guard !AgentState.shared.isDraggingNotchHeight else { return }
        guard !AgentState.shared.isDraggingFileOverNotch else { return }

        if isPointInsideNotch(windowPoint: windowPoint) {
            scheduleNativeHoverExpandIfNeeded()
        } else {
            cancelNativeHoverExpand()
        }
    }

    private func scheduleNativeHoverExpandIfNeeded() {
        guard nativeHoverExpandTask == nil else { return }
        guard !isExpanded && !AgentState.shared.isExpanded else { return }
        guard AgentState.shared.config.autoExpandOnHover else { return }
        guard !AgentState.shared.isDraggingNotchHeight else { return }
        guard !AgentState.shared.isDraggingFileOverNotch else { return }

        nativeHoverExpandTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            guard let self = self else { return }
            self.nativeHoverExpandTask = nil

            guard !self.isExpanded && !AgentState.shared.isExpanded else { return }
            guard AgentState.shared.config.autoExpandOnHover else { return }
            guard !AgentState.shared.isDraggingNotchHeight else { return }
            guard !AgentState.shared.isDraggingFileOverNotch else { return }

            let isInside: Bool
            if let window = self.window {
                isInside = self.isPointInsideNotch(windowPoint: window.mouseLocationOutsideOfEventStream)
            } else {
                isInside = true
            }

            if isInside {
                self.isExpanded = true
                withAnimation(NotchView.notchSpring) {
                    AgentState.shared.isExpanded = true
                }
            }
        }
    }

    private func cancelNativeHoverExpand() {
        nativeHoverExpandTask?.cancel()
        nativeHoverExpandTask = nil
    }

    // MARK: - Drag and Drop Handling

    public static func pasteboardContainsFiles(_ pasteboard: NSPasteboard) -> Bool {
        if let types = pasteboard.types {
            let fileTypes: Set<String> = [
                NSPasteboard.PasteboardType.fileURL.rawValue,
                "public.file-url",
                "NSFilenamesPboardType",
                "com.apple.finder.node",
                "com.apple.pasteboard.promised-file-url",
                "Apple URL pasteboard type",
                "public.url"
            ]
            if types.contains(where: { fileTypes.contains($0.rawValue) }) {
                return true
            }
        }
        if pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return true
        }
        return false
    }

    public static func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        var urls: [URL] = []
        var seen = Set<URL>()

        // 1. NSURL reading
        if let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            for url in objects {
                let std = url.standardizedFileURL
                if seen.insert(std).inserted {
                    urls.append(std)
                }
            }
        }

        // 2. NSFilenamesPboardType fallback
        if urls.isEmpty, let filenames = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            for path in filenames {
                let url = URL(fileURLWithPath: path).standardizedFileURL
                if seen.insert(url).inserted {
                    urls.append(url)
                }
            }
        }

        // 3. String URL fallback
        if urls.isEmpty {
            for type in [NSPasteboard.PasteboardType.fileURL, NSPasteboard.PasteboardType("public.file-url")] {
                if let str = pasteboard.string(forType: type), let url = URL(string: str), url.isFileURL {
                    let std = url.standardizedFileURL
                    if seen.insert(std).inserted {
                        urls.append(std)
                    }
                }
            }
        }

        return urls
    }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        cancelNativeHoverExpand()
        cachedDragSequence = sender.draggingSequenceNumber
        cachedHasFiles = Self.pasteboardContainsFiles(sender.draggingPasteboard)
        guard cachedHasFiles else { return [] }

        // Extract filenames once at the start of drag session
        let urls = Self.extractFileURLs(from: sender.draggingPasteboard)
        if !urls.isEmpty {
            AgentState.shared.draggingFileNames = urls.map(\.lastPathComponent)
        }

        if isLocationInsideDragZone(sender) {
            dragExitDebounceTask?.cancel()
            dragExitDebounceTask = nil

            if !AgentState.shared.isDraggingFileOverNotch {
                AgentState.shared.isDraggingFileOverNotch = true
            }

            if !AgentState.shared.isExpanded {
                wasExpandedByDrag = true
                self.isExpanded = true
                withAnimation(.interactiveSpring(response: 0.30, dampingFraction: 0.85)) {
                    AgentState.shared.isExpanded = true
                }
            }
            return .copy
        }
        return []
    }

    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingSequenceNumber != cachedDragSequence {
            cachedDragSequence = sender.draggingSequenceNumber
            cachedHasFiles = Self.pasteboardContainsFiles(sender.draggingPasteboard)
            if cachedHasFiles && AgentState.shared.draggingFileNames.isEmpty {
                let urls = Self.extractFileURLs(from: sender.draggingPasteboard)
                AgentState.shared.draggingFileNames = urls.map(\.lastPathComponent)
            }
        }

        guard cachedHasFiles else { return [] }

        let inside = isLocationInsideDragZone(sender)
        if inside {
            dragExitDebounceTask?.cancel()
            dragExitDebounceTask = nil

            if !AgentState.shared.isDraggingFileOverNotch {
                AgentState.shared.isDraggingFileOverNotch = true
            }

            if !AgentState.shared.isExpanded {
                wasExpandedByDrag = true
                self.isExpanded = true
                withAnimation(.interactiveSpring(response: 0.30, dampingFraction: 0.85)) {
                    AgentState.shared.isExpanded = true
                }
            }
            return .copy
        } else {
            // User moved cursor outside the drag zone: immediately exit drop state to prevent stickiness
            if AgentState.shared.isDraggingFileOverNotch {
                handleDraggingExited(sender)
            }
            return []
        }
    }

    public override func draggingExited(_ sender: NSDraggingInfo?) {
        handleDraggingExited(sender)
        super.draggingExited(sender)
    }

    public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isLocationInsideDragZone(sender) && Self.pasteboardContainsFiles(sender.draggingPasteboard) {
            return true
        }
        return super.prepareForDragOperation(sender)
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if handlePerformDrop(sender) {
            return true
        }
        return super.performDragOperation(sender)
    }

    public func handleDragging(_ sender: NSDraggingInfo) -> NSDragOperation? {
        let op = draggingUpdated(sender)
        return op.isEmpty ? nil : op
    }

    public func handleDraggingExited(_ sender: NSDraggingInfo?) {
        AgentState.shared.isDraggingFileOverNotch = false
        AgentState.shared.draggingFileNames = []

        if wasExpandedByDrag {
            dragExitDebounceTask?.cancel()
            dragExitDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                if AgentState.shared.isExpanded &&
                   AgentState.shared.attachedFiles.isEmpty &&
                   !AgentState.shared.isInputActive &&
                   !AgentState.shared.isDraggingNotchHeight &&
                   !AgentState.shared.isDraggingFileOverNotch {
                    self.wasExpandedByDrag = false
                    withAnimation(.interactiveSpring(response: 0.30, dampingFraction: 0.85)) {
                        AgentState.shared.isExpanded = false
                    }
                }
            }
        }
    }

    public func handlePerformDrop(_ sender: NSDraggingInfo) -> Bool {
        cancelNativeHoverExpand()
        guard isLocationInsideDragZone(sender) else {
            handleDraggingExited(sender)
            return false
        }

        let urls = Self.extractFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else {
            handleDraggingExited(sender)
            return false
        }

        dragExitDebounceTask?.cancel()
        dragExitDebounceTask = nil
        wasExpandedByDrag = false
        cachedDragSequence = -1
        cachedHasFiles = false
        AgentState.shared.isDraggingFileOverNotch = false
        AgentState.shared.draggingFileNames = []

        if !AgentState.shared.isExpanded {
            withAnimation(.interactiveSpring(response: 0.30, dampingFraction: 0.85)) {
                AgentState.shared.isExpanded = true
            }
        }
        AgentState.shared.addAttachedFiles(urls)
        AgentState.shared.prepareForInput()

        return true
    }

    deinit {
        nativeHoverExpandTask?.cancel()
        dragExitDebounceTask?.cancel()
    }
}
