import AppKit
import SwiftUI
import Combine
import WebKit

@MainActor
public final class NotchWindowManager: NSObject {
    public static let shared = NotchWindowManager()

    public internal(set) var window: NotchWindow?
    public internal(set) var hostingView: NotchHostingView<NotchView>?
    private var cancellables = Set<AnyCancellable>()
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalMouseClickMonitor: Any?
    private var localMouseClickMonitor: Any?
    private var globalMouseMoveMonitor: Any?
    private var localMouseMoveMonitor: Any?
    private var mouseExitDebounceTask: Task<Void, Never>?
    private var lastMouseMoveTime: CFAbsoluteTime = 0
    private let mouseMoveThrottleInterval: CFTimeInterval = 0.045 // ~45ms throttle gate (~22Hz max check rate)
    private var pendingMouseMoveWorkItem: DispatchWorkItem?
    private let carbonHotKey = CarbonHotKey()

    private let windowWidth: CGFloat = 1520
    /// Tall enough for dynamic user drag height; anchored to the top of screen.
    private var windowHeight: CGFloat {
        let screenH = NSScreen.notchScreen?.frame.height ?? 900
        return max(860, min(1200, screenH - 20))
    }
    private var isRepositioning = false

    public override init() {
        super.init()
    }

    public func setup() {
        guard let screen = NSScreen.notchScreen else { return }

        let rect = NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight)
        let notchWindow = NotchWindow(contentRect: rect)

        let root = NotchView()
        let hView = NotchHostingView(rootView: root)
        let metrics = NotchScreenMetrics(screen: screen)
        AgentState.shared.screenMetrics = metrics
        hView.closedWidth = metrics.closedWidth
        hView.closedHeight = metrics.closedHeight
        hView.openWidth = root.openWidth
        hView.openHeight = root.openHeight
        self.hostingView = hView
        notchWindow.contentView = hView

        positionWindow(notchWindow, on: screen)
        notchWindow.orderFrontRegardless()

        self.window = notchWindow

        setupStateObservation()
        setupKeyboardMonitors()
        setupFullScreenDetector()
        setupScreenAndWakeObservers()

        // Always auto-expand on launch so the user immediately sees the rich native UI
        AgentState.shared.isExpanded = true

        // Distributed notification for CLI / test automation
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.mochi.expand"),
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                withAnimation(NotchView.notchSpring) {
                    AgentState.shared.isExpanded = true
                }
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.mochi.toggle"),
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                withAnimation(NotchView.notchSpring) {
                    AgentState.shared.isExpanded.toggle()
                }
            }
        }
    }

    /// 将窗口严格贴合吸附在目标屏幕的顶部中央
    public func positionWindow(_ window: NSWindow, on screen: NSScreen) {
        isRepositioning = true
        defer { isRepositioning = false }

        let screenFrame = screen.frame
        let windowFrame = window.frame
        let metrics = NotchScreenMetrics(screen: screen)
        let x = screenFrame.origin.x + (screenFrame.width - windowFrame.width) / 2 + metrics.cutoutCenterOffset
        let y = screenFrame.origin.y + screenFrame.height - windowFrame.height
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// 重新对齐当前窗口到屏幕顶部
    public func repositionWindow() {
        guard let window = self.window, let screen = NSScreen.notchScreen else { return }
        let metrics = NotchScreenMetrics(screen: screen)
        if AgentState.shared.screenMetrics != metrics {
            AgentState.shared.screenMetrics = metrics
        }
        let targetHeight = windowHeight
        if abs(window.frame.height - targetHeight) > 1 || abs(window.frame.width - windowWidth) > 1 {
            isRepositioning = true
            let screenFrame = screen.frame
            let x = screenFrame.origin.x + (screenFrame.width - windowWidth) / 2 + metrics.cutoutCenterOffset
            let y = screenFrame.origin.y + screenFrame.height - targetHeight
            window.setFrame(NSRect(x: x, y: y, width: windowWidth, height: targetHeight), display: true)
            isRepositioning = false
        } else {
            positionWindow(window, on: screen)
        }
        hostingView?.closedWidth = metrics.closedWidth
        hostingView?.closedHeight = metrics.closedHeight
    }

    private func setupScreenAndWakeObservers() {
        // 1. 监听系统屏幕参数变化（连接/断开外接显示器、分辨率改变）
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenOrWakeEvent),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        let ws = NSWorkspace.shared.notificationCenter

        // 2. 监听屏幕从睡眠中唤醒（合盖再开盖、息屏唤醒）
        ws.addObserver(
            self,
            selector: #selector(handleScreenOrWakeEvent),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )

        // 3. 监听系统从睡眠中唤醒
        ws.addObserver(
            self,
            selector: #selector(handleScreenOrWakeEvent),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        // 4. 监听用户解锁登录/会话恢复
        ws.addObserver(
            self,
            selector: #selector(handleScreenOrWakeEvent),
            name: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil
        )

        // 5. 监听活动 Space / 全屏切换
        ws.addObserver(
            self,
            selector: #selector(handleScreenOrWakeEvent),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )

        // 6. 监听窗口意外位移（防止 macOS WindowServer 在开盖恢复时强制将窗口扔到屏幕中央）
        if let window = self.window {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowMoved),
                name: NSWindow.didMoveNotification,
                object: window
            )
        }
    }

    @objc private func handleScreenOrWakeEvent() {
        Task { @MainActor in
            self.repositionWindow()
            // 开盖唤醒或显示器连接时硬件握手往往需要数百毫秒，分阶段复查校准位置
            try? await Task.sleep(nanoseconds: 300_000_000)
            self.repositionWindow()
            try? await Task.sleep(nanoseconds: 700_000_000)
            self.repositionWindow()
        }
    }

    @objc private func handleWindowMoved() {
        guard !isRepositioning, let window = self.window, let screen = NSScreen.notchScreen else { return }
        let screenFrame = screen.frame
        let metrics = NotchScreenMetrics(screen: screen)
        let expectedX = screenFrame.origin.x + (screenFrame.width - window.frame.width) / 2 + metrics.cutoutCenterOffset
        let expectedY = screenFrame.origin.y + screenFrame.height - window.frame.height
        let currentOrigin = window.frame.origin
        // 若被系统意外移出屏幕顶部超过 2pt，立即拉回顶部自愈
        if abs(currentOrigin.x - expectedX) > 2 || abs(currentOrigin.y - expectedY) > 2 {
            positionWindow(window, on: screen)
        }
    }

    private func setupStateObservation() {
        AgentState.shared.$isExpanded
            .sink { [weak self] isExpanded in
                self?.hostingView?.isExpanded = isExpanded
                if isExpanded {
                    if !AgentState.shared.isDraggingFileOverNotch {
                        self?.window?.makeKey()
                    }
                    self?.startExpandedMonitoring()
                } else {
                    self?.stopExpandedMonitoring()
                }
            }
            .store(in: &cancellables)

        AgentState.shared.$shouldFocusInput
            .sink { [weak self] focus in
                if focus {
                    self?.window?.makeKey()
                }
            }
            .store(in: &cancellables)

        AgentState.shared.$notchOpenHeight
            .sink { [weak self] height in
                self?.hostingView?.openHeight = height
            }
            .store(in: &cancellables)
    }

    private func setupKeyboardMonitors() {
        // Carbon global hotkey: works system-wide with ZERO permissions needed!
        carbonHotKey.registerOptionSpace {
            Task { @MainActor in
                withAnimation(NotchView.notchSpring) {
                    AgentState.shared.isExpanded.toggle()
                }
            }
        }

        // Global monitor for Option + Space fallback
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyEvent(event)
            }
        }

        // Local monitor when our window is key
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            var handled = false
            if event.keyCode == 49 && event.modifierFlags.contains(.option) {
                handled = true
                Task { @MainActor in
                    withAnimation(NotchView.notchSpring) {
                        AgentState.shared.isExpanded.toggle()
                    }
                }
            } else if event.keyCode == 53 && AgentState.shared.isExpanded && !AgentState.shared.isTerminalActive {
                Task { @MainActor in
                    NotchWindowManager.shared.collapseNotch(unfocusInput: true)
                }
                handled = true
            }
            return handled ? nil : event
        }
    }

    private func handleKeyEvent(_ event: NSEvent) {
        // Option + Space
        if event.keyCode == 49 && event.modifierFlags.contains(.option) {
            withAnimation(NotchView.notchSpring) {
                AgentState.shared.isExpanded.toggle()
            }
        } else if event.keyCode == 53 && AgentState.shared.isExpanded && !AgentState.shared.isTerminalActive {
            collapseNotch(unfocusInput: true)
        }
    }

    private func setupFullScreenDetector() {
        FullScreenDetector.shared.onEnteredFullScreen = { [weak self] in
            Task { @MainActor in
                self?.handleEnteredFullScreen()
            }
        }
        FullScreenDetector.shared.$isCurrentSpaceFullScreen
            .receive(on: RunLoop.main)
            .sink { [weak self] isFS in
                AgentState.shared.isFullScreen = isFS
                self?.hostingView?.isHiddenInFullScreen = isFS
            }
            .store(in: &cancellables)
        FullScreenDetector.shared.startMonitoring()
    }

    /// 当检测到用户进入某个软件的全屏模式时，若非输入状态则自动收起刘海为紧凑药丸形态
    public func handleEnteredFullScreen() {
        guard AgentState.shared.config.autoCollapseOnFullScreen else { return }
        guard AgentState.shared.isExpanded else { return }

        // 除非在输入状态下：若用户正在输入，保留展开
        if isCurrentlyInInputState() {
            return
        }

        withAnimation(NotchView.notchSpring) {
            AgentState.shared.isExpanded = false
        }
    }

    /// 判定刘海当前是否处于输入状态（输入框获焦、有待发送内容/附件、或窗口第一响应者正在接收文本输入）
    public func isCurrentlyInInputState() -> Bool {
        if AgentState.shared.isInputActive || AgentState.shared.isEditorFocused || !AgentState.shared.attachedFiles.isEmpty {
            return true
        }

        if let responder = window?.firstResponder {
            if let view = responder as? NSView, isInsidePromptEditor(view) {
                return true
            }
            if (responder is NSTextView || responder is NSTextField || responder is NSTextInputClient),
               !(responder is WKWebView) {
                return true
            }
        }

        return false
    }

    private func isInsidePromptEditor(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let node = current {
            if node is PromptWKWebView {
                return true
            }
            current = node.superview
        }
        return false
    }

    // MARK: - Expanded State Tracking (Hover-out collapse & Outside-click collapse)

    public func startExpandedMonitoring() {
        stopExpandedMonitoring()

        let handleClick = { [weak self] (event: NSEvent) in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handleClickOutside(event)
                }
            } else {
                DispatchQueue.main.async {
                    self?.handleClickOutside(event)
                }
            }
        }

        let handleMove = { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.throttledHandleMouseMoved()
                }
            } else {
                DispatchQueue.main.async {
                    self?.throttledHandleMouseMoved()
                }
            }
        }

        // 1. 全局鼠标点击监听：用户点击其他软件或桌面任意区域（"点其他地方"）
        globalMouseClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            handleClick(event)
        }

        // 2. 本地鼠标点击监听：点击位于应用窗口内
        localMouseClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            handleClick(event)
            return event
        }

        // 3. 全局与本地鼠标移动监听：检测鼠标离开软件范围（节流高频 mouseMoved，避免 runloop 饥饿与微卡顿）
        globalMouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
            handleMove()
        }

        localMouseMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
            handleMove()
            return event
        }
    }

    public func stopExpandedMonitoring() {
        if let m = globalMouseClickMonitor { NSEvent.removeMonitor(m); globalMouseClickMonitor = nil }
        if let m = localMouseClickMonitor { NSEvent.removeMonitor(m); localMouseClickMonitor = nil }
        if let m = globalMouseMoveMonitor { NSEvent.removeMonitor(m); globalMouseMoveMonitor = nil }
        if let m = localMouseMoveMonitor { NSEvent.removeMonitor(m); localMouseMoveMonitor = nil }
        pendingMouseMoveWorkItem?.cancel()
        pendingMouseMoveWorkItem = nil
        mouseExitDebounceTask?.cancel()
        mouseExitDebounceTask = nil
    }

    /// 高频鼠标移动节流门控：前沿立即判定，并在节流窗口结束时安排后沿兜底复查，避免丢失最终停留位置
    private func throttledHandleMouseMoved() {
        guard AgentState.shared.isExpanded else { return }
        guard AgentState.shared.config.autoExpandOnHover else { return }
        guard !AgentState.shared.isDraggingNotchHeight else { return }
        guard !AgentState.shared.isDraggingFileOverNotch else { return }
        // Keep open while a confirmation is pending so /demo (and real asks) don't auto-collapse.
        guard AgentState.shared.currentSafetyPrompt == nil else { return }
        guard !AgentState.shared.isThinking else { return }
        guard !AgentState.shared.showSettings else { return }
        guard !AgentState.shared.showUserCenter else { return }
        guard !AgentState.shared.showExtensionCenter else { return }
        guard !AgentState.shared.showGeneralSettings else { return }

        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastMouseMoveTime

        if elapsed >= mouseMoveThrottleInterval {
            pendingMouseMoveWorkItem?.cancel()
            pendingMouseMoveWorkItem = nil
            lastMouseMoveTime = now
            handleMouseMoved()
        } else if pendingMouseMoveWorkItem == nil {
            let delay = mouseMoveThrottleInterval - elapsed
            let workItem = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.pendingMouseMoveWorkItem = nil
                self.lastMouseMoveTime = CFAbsoluteTimeGetCurrent()
                self.handleMouseMoved()
            }
            pendingMouseMoveWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }
    }

    /// 用户点击其他地方：无论输入框是否激活，均收起刘海并退出输入激活状态。
    /// Pending safety prompts stay in state and reappear when the conversation tray opens again.
    public func handleClickOutside(_ event: NSEvent? = nil, at screenPoint: NSPoint? = nil) {
        guard AgentState.shared.isExpanded else { return }
        guard !AgentState.shared.isDraggingNotchHeight else { return }
        guard !AgentState.shared.isDraggingFileOverNotch else { return }
        guard let hostingView = self.hostingView else { return }

        let mouseLoc = screenPoint ?? NSEvent.mouseLocation
        if !hostingView.isPointInsideNotch(screenPoint: mouseLoc) {
            collapseNotch(unfocusInput: true)
        }
    }

    /// 鼠标移动检测：当鼠标离开软件范围时，如果输入框激活则不收起；如果输入框未激活，则防抖后自动收起
    public func handleMouseMoved(at screenPoint: NSPoint? = nil) {
        guard AgentState.shared.isExpanded else { return }
        guard AgentState.shared.config.autoExpandOnHover else { return }
        guard !AgentState.shared.isDraggingNotchHeight else { return }
        guard !AgentState.shared.isDraggingFileOverNotch else { return }
        // Auto mouse-leave collapse only — click-outside / Esc still work with a pending prompt.
        guard AgentState.shared.currentSafetyPrompt == nil else { return }
        guard !AgentState.shared.isThinking else { return }
        guard !AgentState.shared.showSettings else { return }
        guard !AgentState.shared.showUserCenter else { return }
        guard !AgentState.shared.showExtensionCenter else { return }
        guard !AgentState.shared.showGeneralSettings else { return }
        guard let hostingView = self.hostingView else { return }

        let mouseLoc = screenPoint ?? NSEvent.mouseLocation
        if hostingView.isPointInsideSubmenus(screenPoint: mouseLoc) {
            AgentState.shared.setRightSubmenuHovered(true)
        }
        if AgentState.shared.isOptionsMenuOpen || AgentState.shared.isAnyRightSubmenuOpen {
            mouseExitDebounceTask?.cancel()
            mouseExitDebounceTask = nil
            return
        }

        let isInside = hostingView.isPointInsideNotch(screenPoint: mouseLoc)

        if isInside {
            if mouseExitDebounceTask != nil {
                mouseExitDebounceTask?.cancel()
                mouseExitDebounceTask = nil
            }
        } else {
            // "但是你要注意，如果输入框激活，则不要收起，除非用户点其他地方"
            if isCurrentlyInInputState() {
                if mouseExitDebounceTask != nil {
                    mouseExitDebounceTask?.cancel()
                    mouseExitDebounceTask = nil
                }
                return
            }

            if mouseExitDebounceTask == nil {
                mouseExitDebounceTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }

                    guard AgentState.shared.isExpanded else { return }
                    guard !AgentState.shared.isDraggingNotchHeight else { return }
                    guard !AgentState.shared.isThinking else { return }
                    guard !self.isCurrentlyInInputState() else { return }

                    let currentMouse = screenPoint ?? NSEvent.mouseLocation
                    if !hostingView.isPointInsideNotch(screenPoint: currentMouse) {
                        self.collapseNotch(unfocusInput: true)
                    }
                    self.mouseExitDebounceTask = nil
                }
            }
        }
    }

    /// Cancel a queued mouse-leave collapse (e.g. after /demo seeds a confirmation).
    public func cancelPendingAutoCollapse() {
        mouseExitDebounceTask?.cancel()
        mouseExitDebounceTask = nil
        pendingMouseMoveWorkItem?.cancel()
        pendingMouseMoveWorkItem = nil
    }

    /// 收起刘海
    public func collapseNotch(unfocusInput: Bool = true) {
        cancelPendingAutoCollapse()
        if unfocusInput {
            window?.makeFirstResponder(nil)
            AgentState.shared.isInputActive = false
            AgentState.shared.isEditorFocused = false
        }
        withAnimation(NotchView.notchSpring) {
            AgentState.shared.isExpanded = false
        }
    }

    deinit {
        if let m = globalMouseClickMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseClickMonitor { NSEvent.removeMonitor(m) }
        if let m = globalMouseMoveMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMoveMonitor { NSEvent.removeMonitor(m) }
        pendingMouseMoveWorkItem?.cancel()
        mouseExitDebounceTask?.cancel()
        if let g = globalKeyMonitor { NSEvent.removeMonitor(g) }
        if let l = localKeyMonitor { NSEvent.removeMonitor(l) }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
