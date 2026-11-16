import AppKit
import ApplicationServices
import Combine

/// 全屏状态检测器：监听系统空间切换、前台应用切换及窗口层级变化，
/// 精确检测用户是否进入了某个软件的全屏模式。
@MainActor
public final class FullScreenDetector: NSObject, ObservableObject {
    public static let shared = FullScreenDetector()

    /// 当检测到用户进入某个软件的全屏模式时触发
    public var onEnteredFullScreen: (() -> Void)?

    @Published public private(set) var isCurrentSpaceFullScreen: Bool = false
    @Published public private(set) var currentAppPID: pid_t? = nil
    @Published public private(set) var currentAppName: String? = nil

    private var previousIsFullScreen: Bool = false
    private var previousPID: pid_t? = nil
    private var didSpaceChange: Bool = false

    private var pollTimer: Timer?
    private var checkTask: Task<Void, Never>?
    private var evaluationTask: Task<Void, Never>?
    private var evaluationSequence: UInt64 = 0

    private let externalAppLock = NSLock()
    nonisolated(unsafe) private var _lastExternalApp: NSRunningApplication?
    private nonisolated var lastExternalApp: NSRunningApplication? {
        get {
            externalAppLock.lock()
            defer { externalAppLock.unlock() }
            return _lastExternalApp
        }
        set {
            externalAppLock.lock()
            defer { externalAppLock.unlock() }
            _lastExternalApp = newValue
        }
    }

    public override init() {
        super.init()
    }

    /// 开始监听系统全屏及 Space 变化
    public func startMonitoring() {
        stopMonitoring()

        let ws = NSWorkspace.shared.notificationCenter

        // 1. 监听活动 Space 切换（用户滑动切换到全屏 Space、或者软件刚完成全屏过渡进入新 Space）
        ws.addObserver(
            self,
            selector: #selector(handleSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )

        // 2. 监听前台应用切换（用户切换至已全屏的应用）
        ws.addObserver(
            self,
            selector: #selector(handleAppDidActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        // 3. 监听屏幕参数变化（有时全屏过渡会改变屏幕参数）
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParamsChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        // 初始评估当前状态（通过后台任务执行 IPC，避免阻塞主线程）
        evaluateFullScreenState()

        // 建立低频防漏巡检定时器（1.2 秒）：在刘海展开且开启全屏自动收起时，或无物理刘海显示器需要检测全屏自动隐藏时巡检
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                let shouldMonitorNonNotchHide = !AgentState.shared.screenMetrics.hasPhysicalNotch
                let shouldMonitorAutoCollapse = AgentState.shared.isExpanded && AgentState.shared.config.autoCollapseOnFullScreen
                guard shouldMonitorNonNotchHide || shouldMonitorAutoCollapse else { return }
                self.evaluateFullScreenState()
            }
        }
    }

    /// 停止监听
    public func stopMonitoring() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        pollTimer?.invalidate()
        pollTimer = nil
        checkTask?.cancel()
        checkTask = nil
        evaluationTask?.cancel()
        evaluationTask = nil
    }

    @objc private func handleSpaceDidChange() {
        didSpaceChange = true
        scheduleEvaluationSequence()
    }

    @objc private func handleAppDidActivate(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                lastExternalApp = app
            }
        }
        scheduleEvaluationSequence()
    }

    @objc private func handleScreenParamsChanged() {
        scheduleEvaluationSequence()
    }

    /// macOS 原生全屏过渡动画通常持续 300ms ~ 700ms，安排多阶段检测以准确捕捉动画完成后的全屏状态
    private func scheduleEvaluationSequence() {
        checkTask?.cancel()
        evaluateFullScreenState()

        checkTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self.evaluateFullScreenState()

            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self.evaluateFullScreenState()
        }
    }

    /// 评估当前前台及屏幕是否处于全屏状态，并判断是否发生了“进入全屏”的状态转移
    /// 将阻塞系统 IPC（AXUIElement 与 CGWindowList）完全卸载至后台任务，评估完成后派发回 @MainActor 更新状态
    @discardableResult
    public func evaluateFullScreenState() -> Task<Void, Never> {
        evaluationTask?.cancel()
        evaluationSequence &+= 1
        let seq = evaluationSequence

        let cachedFrames = NSScreen.screens.map(\.frame)
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }
            let result = self.detectCurrentFullScreen(cachedScreenFrames: cachedFrames)
            guard !Task.isCancelled else { return }

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                guard !Task.isCancelled, self.evaluationSequence == seq else { return }
                self.applyEvaluationResult(isFS: result.isFullScreen, pid: result.pid, name: result.name)
            }
        }
        self.evaluationTask = task
        return task
    }

    private func applyEvaluationResult(isFS: Bool, pid: pid_t?, name: String?) {
        self.currentAppName = name
        self.isCurrentSpaceFullScreen = isFS
        self.currentAppPID = pid

        var enteredFS = false

        if isFS {
            if !previousIsFullScreen {
                // 状态转移：从非全屏进入全屏
                enteredFS = true
            } else if previousPID != pid && pid != nil {
                // 状态转移：从全屏软件 A 切换到了全屏软件 B
                enteredFS = true
            } else if didSpaceChange {
                // 状态转移：切换了 Space，且新到达的 Space 处于全屏
                enteredFS = true
            }
        }

        // 重置 Space 切换单次标记
        didSpaceChange = false
        previousIsFullScreen = isFS
        previousPID = pid

        if enteredFS {
            onEnteredFullScreen?()
        }
    }

    /// 用于单元测试或模拟状态转移注入
    public func simulateStateTransition(isFullScreen: Bool, pid: pid_t?, spaceChanged: Bool = false) {
        evaluationTask?.cancel()
        evaluationSequence &+= 1

        if spaceChanged {
            self.didSpaceChange = true
        }
        
        self.isCurrentSpaceFullScreen = isFullScreen
        self.currentAppPID = pid
        
        var enteredFS = false
        if isFullScreen {
            if !previousIsFullScreen {
                enteredFS = true
            } else if previousPID != pid && pid != nil {
                enteredFS = true
            } else if didSpaceChange {
                enteredFS = true
            }
        }

        didSpaceChange = false
        previousIsFullScreen = isFullScreen
        previousPID = pid

        if enteredFS {
            onEnteredFullScreen?()
        }
    }

    /// 精准检测当前前台应用是否处于全屏（可在后台线程安全调用，执行阻塞 IPC）
    public nonisolated func detectCurrentFullScreen(cachedScreenFrames: [CGRect]? = nil) -> (isFullScreen: Bool, pid: pid_t?, name: String?) {
        var frontApp = NSWorkspace.shared.frontmostApplication
        let myPID = ProcessInfo.processInfo.processIdentifier

        // 如果前台应用是 NotchAgent 自身（如用户展开刘海点击使面板成为 Key），则检查底层活跃的第三方应用
        if frontApp == nil || frontApp?.processIdentifier == myPID {
            frontApp = lastExternalApp
        } else {
            lastExternalApp = frontApp
        }

        guard let app = frontApp else {
            return (false, nil, nil)
        }

        let pid = app.processIdentifier
        let name = app.localizedName

        // 1. 首选：Accessibility API 属性（原生全屏最权威判断）
        if checkAXFullScreen(forPID: pid) {
            return (true, pid, name)
        }

        // 2. 备选：CGWindowList 窗口并集判定（无需任何权限的稳健回退方案）
        let screenFrames = cachedScreenFrames ?? NSScreen.screens.map(\.frame)
        if checkCGWindowListFullScreen(forPID: pid, screenFrames: screenFrames) {
            return (true, pid, name)
        }

        return (false, pid, name)
    }

    /// 通过 Accessibility API 检查指定 PID 的窗口是否处于全屏状态
    private nonisolated func checkAXFullScreen(forPID pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)

        func isElementFS(_ element: AXUIElement) -> Bool {
            var fsVal: AnyObject?
            if AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &fsVal) == .success,
               let isFS = fsVal as? Bool, isFS {
                return true
            }
            return false
        }

        // A. 检查当前聚焦窗口
        var focusedWin: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWin) == .success,
           let win = focusedWin,
           CFGetTypeID(win) == AXUIElementGetTypeID() {
            if isElementFS(win as! AXUIElement) { return true }
        }

        // B. 检查主窗口
        var mainWin: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWin) == .success,
           let win = mainWin,
           CFGetTypeID(win) == AXUIElementGetTypeID() {
            if isElementFS(win as! AXUIElement) { return true }
        }

        // C. 检查该应用的所有窗口列表
        var windowsVal: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsVal) == .success,
           let winList = windowsVal as? [AXUIElement] {
            for win in winList {
                if isElementFS(win) { return true }
            }
        }

        return false
    }

    /// 通过 CGWindowList 获取应用在屏幕上的窗口并集区域，检测其是否覆盖整个屏幕
    private nonisolated func checkCGWindowListFullScreen(forPID pid: pid_t, screenFrames: [CGRect]) -> Bool {
        guard !screenFrames.isEmpty else { return false }
        let winListInfo = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []

        var unionRect: CGRect?

        for info in winListInfo {
            let winPid = info[kCGWindowOwnerPID as String] as? Int32 ?? -1
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            // 普通标准应用窗口 layer == 0
            if winPid == pid && layer == 0 {
                if let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                   let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) {
                    if let existing = unionRect {
                        unionRect = existing.union(rect)
                    } else {
                        unionRect = rect
                    }
                }
            }
        }

        guard let union = unionRect else { return false }

        for screenFrame in screenFrames {
            let widthDiff = abs(union.width - screenFrame.width)
            let heightDiff = abs(union.height - screenFrame.height)

            // 宽几乎完全吻合（误差 <= 8），高吻合（全屏下允许顶栏或 Dock 边缘微小边距 <= 45）
            if widthDiff <= 8 && heightDiff <= 45 {
                return true
            }
        }

        return false
    }
}
