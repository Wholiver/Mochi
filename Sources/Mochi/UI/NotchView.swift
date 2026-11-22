import SwiftUI
import UniformTypeIdentifiers

// MARK: - Category Filter Navigation Tabs (Maintained for Tests & Tab State)
public enum NotchTab: String, CaseIterable, Identifiable {
    case chat = "chat"
    case tasks = "tasks"
    case system = "system"
    case files = "files"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .chat: return "主页"
        case .tasks: return "任务"
        case .system: return "控制"
        case .files: return "终端"
        }
    }

    public var title: String { label }

    public var subtitle: String {
        switch self {
        case .chat: return "发起对话"
        case .tasks: return "工作记录"
        case .system: return "系统"
        case .files: return "终端命令行"
        }
    }

    public var icon: String {
        switch self {
        case .chat: return "house.fill"
        case .tasks: return "tray.fill"
        case .system: return "slider.horizontal.3"
        case .files: return "terminal.fill"
        }
    }

    /// Tabs shown in the expanded notch header (BoringNotch Home / Shelf pattern)
    public static var notchTabs: [NotchTab] { [.chat, .tasks, .files] }
}

// MARK: - Audio Waveform View for Compact Mode
public struct AudioWaveformView: View {
    @State private var phase: CGFloat = 0

    public init() {}

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<4) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.8))
                    .frame(width: 2, height: barHeight(index: i))
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }

    private func barHeight(index: Int) -> CGFloat {
        let base: [CGFloat] = [5, 9, 13, 7]
        let variation: [CGFloat] = [10, 5, 7, 12]
        return base[index] + (variation[index] - base[index]) * phase
    }
}

// MARK: - NotchView
public struct NotchView: View {
    public static let notchSpring = Animation.interactiveSpring(response: 0.32, dampingFraction: 0.84, blendDuration: 0.1)
    private static let tabSpring = Animation.interactiveSpring(response: 0.28, dampingFraction: 0.84)

    @ObservedObject var state = AgentState.shared
    @State private var inputText: String = ""
    @State private var isDropTargeted: Bool = false
    @FocusState private var isInputFocused: Bool
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false

    @State private var isHoveringCorner: Bool = false
    @State private var isDraggingCorner: Bool = false
    @State private var isCursorPushed: Bool = false
    @State private var dragStartHeight: CGFloat? = nil
    @State private var dockedTrayHeight: CGFloat = 0

    @State private var selectedTab: NotchTab = .chat
    @Namespace private var tabNamespace
    @State private var selectedModel: PromptModelOption = PromptModelOption(id: "default", name: "通用助手", tag: "Agent")
    @State private var isModelMenuOpen: Bool = false
    @State private var activityStats: ActivityStats = .zero
    /// Picked once when entering a compact status; stays until the kind changes.
    @State private var compactStatusPhrase: String = "待命中"
    @State private var lastCompactStatusKind: CompactStatusKind? = nil
    @State private var lastCompactStatusPhrases: [CompactStatusKind: String] = [:]

    private var availableModels: [PromptModelOption] {
        state.availableModelOptions
    }

    public init() {}

    public var hasPhysicalNotch: Bool {
        state.screenMetrics.hasPhysicalNotch
    }

    public var physicalNotchWidth: CGFloat {
        state.screenMetrics.physicalNotchWidth
    }

    public var closedWidth: CGFloat {
        state.screenMetrics.closedWidth
    }

    public var closedHeight: CGFloat {
        state.screenMetrics.closedHeight
    }

    /// On displays without a physical notch (non-notch Macs / external monitors), hide the closed notch
    /// during fullscreen apps/videos (matching boring.notch `effectiveClosedNotchHeight`), unless dragging or confirming.
    public var shouldHideClosedNotch: Bool {
        !hasPhysicalNotch
            && state.isFullScreen
            && !state.isExpanded
            && !state.isDraggingFileOverNotch
            && state.currentSafetyPrompt == nil
    }

    public var effectiveClosedHeight: CGFloat {
        shouldHideClosedNotch ? 0 : closedHeight
    }

    public let openWidth: CGFloat = 640

    private var isConversationView: Bool {
        !state.showSettings && selectedTab == .tasks && state.chatPane == .thread
    }

    private var isResizableTab: Bool {
        isConversationView || (!state.showSettings && selectedTab == .files)
    }

    /// Conversation thread & terminal: floor = conversation default height (can only drag taller).
    private var conversationResizeFloor: CGFloat {
        if isConversationView || selectedTab == .files {
            return ComposerMetrics.conversationDefaultHeight
        }
        return ComposerMetrics.stableOpenHeight
    }

    /// Stable across tabs; in thread or terminal view user can drag resize; restores to default when leaving
    public var openHeight: CGFloat {
        if state.showUserCenter {
            return max(ComposerMetrics.conversationDefaultHeight, 420)
        }
        if selectedTab == .files {
            return max(ComposerMetrics.conversationDefaultHeight, state.conversationCustomHeight ?? ComposerMetrics.conversationDefaultHeight)
        }
        let isConversation = isConversationView
        let base = ComposerMetrics.openHeight(text: inputText, hasAttachments: !state.attachedFiles.isEmpty, isConversation: isConversation)
        let targetBase = (isConversation ? (state.conversationCustomHeight ?? base) : base)

        // Tray only docks above the composer in conversation thread — keep home height clean.
        if isConversation && !state.showSettings && !state.isDraggingFileOverNotch && hasDockedTrayContent {
            let netTray = max(0, dockedTrayHeight - 18)
            if netTray > 0 {
                let screenMax = max(480, (NSScreen.notchScreen?.visibleFrame.height ?? 760) - 40)
                return min(targetBase + netTray, screenMax)
            }
        }
        return targetBase
    }

    private var composerLineCount: Int {
        ComposerMetrics.visibleLineCount(for: inputText)
    }

    private var currentTopRadius: CGFloat {
        state.isExpanded ? 19 : 6
    }

    private var currentBottomRadius: CGFloat {
        state.isExpanded ? 24 : 14
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !state.attachedFiles.isEmpty
    }

    public var body: some View {
        let notchShape = NotchShape(
            topCornerRadius: currentTopRadius,
            bottomCornerRadius: currentBottomRadius
        )

        return ZStack(alignment: .top) {
            // Main Notch Container
            ZStack(alignment: .top) {
                // Keep expanded content mounted across collapse/expand so scroll position,
                // active subviews, and editor state are preserved.
                expandedContentView
                    .padding(.horizontal, 19 + 12)
                    .padding(.bottom, 12)
                    .frame(width: openWidth, height: openHeight, alignment: .top)
                    .opacity(state.isExpanded ? 1 : 0)
                    .allowsHitTesting(state.isExpanded)
                    .accessibilityHidden(!state.isExpanded)

                if !state.isExpanded {
                    compactContentView
                        .frame(width: closedWidth, height: effectiveClosedHeight, alignment: .top)
                        .transition(.opacity)
                }
            }
            .frame(
                width: state.isExpanded ? openWidth : closedWidth,
                height: state.isExpanded ? openHeight : effectiveClosedHeight,
                alignment: .top
            )
            .clipShape(notchShape)
            .overlay(alignment: .top) {
                // Prevent 1px anti-aliasing seam along the top physical bezel (from boring.notch)
                if !shouldHideClosedNotch {
                    Rectangle()
                        .fill(Color.black)
                        .frame(height: 1)
                        .padding(.horizontal, currentTopRadius)
                }
            }
            .background {
                if !shouldHideClosedNotch {
                    notchShape
                        .fill(Color.black)
                        .shadow(
                            color: Color.black.opacity(state.isExpanded ? 0.6 : 0.25),
                            radius: state.isExpanded ? 6 : 4,
                            y: 2
                        )
                }
            }
            .opacity(shouldHideClosedNotch ? 0 : 1)
            .allowsHitTesting(!shouldHideClosedNotch)
            .overlay(alignment: .bottomTrailing) {
                if state.isExpanded && isResizableTab {
                    cornerResizeHandle
                        .offset(x: 20, y: 20)
                }
            }
            .animation(Self.notchSpring, value: state.isExpanded)
            .animation(Self.notchSpring, value: shouldHideClosedNotch)
            .animation(
                state.isDraggingNotchHeight ? nil : Self.notchSpring,
                value: openHeight
            )
            .contentShape(Rectangle())
            .onHover { hovering in
                handleHover(hovering)
            }
        }
        .frame(width: 1520, alignment: .top)
        .overlay(alignment: .topLeading) {
            if state.isExpanded && state.isOptionsMenuOpen && state.isAnyRightSubmenuOpen {
                HStack(alignment: .bottom, spacing: 8) {
                    if state.activeRightSubmenu == .mode {
                        AgentModeSubmenuView()
                    } else if state.activeRightSubmenu == .approval {
                        AgentApprovalSubmenuView()
                    } else if state.isModelSubmenuOpen {
                        AgentModelSubmenuView()
                        if state.inspectedEffortOption != nil {
                            AgentEffortSubmenuView()
                        }
                    }
                }
                .background(Color.white.opacity(0.001))
                .onHover { hovering in
                    state.setRightSubmenuHovered(hovering)
                }
                .padding(.leading, 760 + 199)
                .padding(.bottom, 56)
                .frame(width: 1520, height: openHeight, alignment: .bottomLeading)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .onAppear {
            syncOpenHeight()
            syncInputActive()
            syncSelectedModel()
            Task { await runStartupBootstrap() }
        }
        .onChange(of: state.discoveredAgents) { _ in
            syncSelectedModel()
        }
        .onChange(of: openHeight) { _ in syncOpenHeight() }
        .onChange(of: isInputFocused) { _ in syncInputActive() }
        .onChange(of: inputText) { _ in syncInputActive() }
        .onChange(of: state.attachedFiles) { newFiles in
            if !newFiles.isEmpty {
                if state.showSettings {
                    state.showSettings = false
                }
                if selectedTab == .files || (selectedTab == .tasks && state.chatPane != .thread) {
                    selectedTab = .chat
                }
                isInputFocused = true
            }
            syncInputActive()
        }
        .onChange(of: state.shouldFocusInput) { focus in
            if focus {
                if state.showSettings {
                    state.showSettings = false
                }
                if selectedTab == .files || (selectedTab == .tasks && state.chatPane != .thread) {
                    selectedTab = .chat
                }
                isInputFocused = true
                state.shouldFocusInput = false
            }
        }
        .onChange(of: state.config.activeProviderId) { newModel in
            syncSelectedModel(with: newModel)
        }
        .onChange(of: selectedTab) { newTab in
            state.isTerminalActive = (newTab == .files && !state.showSettings && !state.showUserCenter)
            if newTab == .tasks {
                if state.chatPane == .thread,
                   let activeId = state.activeSessionId,
                   let session = state.chatSessions.first(where: { $0.id == activeId }),
                   let pid = session.providerId,
                   !pid.isEmpty {
                    let normalized = AppConfig.normalizeProviderId(pid)
                    if normalized != AppConfig.normalizeProviderId(state.config.activeProviderId) {
                        state.setActiveProvider(normalized)
                    }
                    syncSelectedModel(with: normalized)
                }
                Task {
                    _ = await AgentClient.shared.fetchAndSyncExternalAgentSessions()
                }
            }
            if (newTab != .tasks || state.chatPane != .thread) && newTab != .files && state.conversationCustomHeight != nil {
                var transaction = Transaction()
                transaction.disablesAnimations = false
                transaction.animation = Self.notchSpring
                withTransaction(transaction) {
                    state.conversationCustomHeight = nil
                }
            }
        }
        .onChange(of: state.showSettings) { show in
            state.isTerminalActive = (selectedTab == .files && !show && !state.showUserCenter)
        }
        .onChange(of: state.showUserCenter) { show in
            state.isTerminalActive = (selectedTab == .files && !state.showSettings && !show)
        }
        .onChange(of: state.config.workspacePath) { _ in
            Task {
                _ = await AgentClient.shared.fetchAndSyncExternalAgentSessions()
            }
        }
        .onChange(of: state.activeSessionId) { newId in
            if let newId,
               let session = state.chatSessions.first(where: { $0.id == newId }),
               let pid = session.providerId,
               !pid.isEmpty {
                if AppConfig.normalizeProviderId(pid) != AppConfig.normalizeProviderId(state.config.activeProviderId) {
                    state.setActiveProvider(pid)
                }
                syncSelectedModel(with: pid)
            }
        }
        .onChange(of: state.showSettings) { show in
            if show {
                state.showUserCenter = false
                if state.conversationCustomHeight != nil {
                    state.conversationCustomHeight = nil
                }
            }
        }
        .onChange(of: state.isOptionsMenuOpen) { open in
            if open { state.showUserCenter = false }
        }
        .onChange(of: state.isExpanded) { isExpanded in
            if !isExpanded, isInputFocused {
                isInputFocused = false
            }
        }
        .onChange(of: state.chatPane) { newPane in
            if newPane == .thread && selectedTab != .tasks {
                selectedTab = .tasks
            }
            if newPane != .thread && state.conversationCustomHeight != nil {
                state.conversationCustomHeight = nil
            }
        }
        .onPreferenceChange(DockedTrayHeightKey.self) { height in
            if abs(dockedTrayHeight - height) > 0.5 {
                withAnimation(Self.notchSpring) {
                    dockedTrayHeight = height
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            state.screenMetrics = NotchScreenMetrics(screen: NSScreen.notchScreen)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)) { _ in
            state.screenMetrics = NotchScreenMetrics(screen: NSScreen.notchScreen)
        }
    }

    private var isCurrentlyInputting: Bool {
        isInputFocused || state.isEditorFocused || !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !state.attachedFiles.isEmpty
    }

    private func syncInputActive() {
        let active = isCurrentlyInputting
        if state.isInputActive != active {
            state.isInputActive = active
        }
    }

    private func syncOpenHeight() {
        guard !state.isDraggingNotchHeight, !isDraggingCorner else { return }
        guard abs(state.notchOpenHeight - openHeight) > 0.5 else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            state.notchOpenHeight = openHeight
        }
    }

    private func syncSelectedModel(with modelId: String? = nil) {
        let targetId = AppConfig.normalizeProviderId(modelId ?? state.config.activeProviderId)
        if let match = availableModels.first(where: { $0.id == targetId }) {
            selectedModel = match
        } else if !targetId.isEmpty {
            selectedModel = AgentState.makeModelOption(id: targetId, isCurrent: true)
        } else if let first = availableModels.first {
            selectedModel = first
        }
    }

    private func handleHover(_ hovering: Bool) {
        if shouldHideClosedNotch {
            isHovering = false
            hoverTask?.cancel()
            hoverTask = nil
            return
        }

        if hovering {
            isHovering = true

            // If already expanded, cancel any pending collapse debounce
            if state.isExpanded {
                hoverTask?.cancel()
                hoverTask = nil
                return
            }

            guard state.config.autoExpandOnHover else { return }

            // If a hover expand task is already in-flight, do not cancel it!
            // Allows natural mouse movements across the notch without resetting the 180ms delay.
            if hoverTask != nil {
                return
            }

            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self.hoverTask = nil
                    let cursorOnNotch = NotchWindowManager.shared.hostingView?.isPointInsideNotch(screenPoint: NSEvent.mouseLocation) ?? true
                    if self.isHovering && !self.state.isExpanded && cursorOnNotch {
                        withAnimation(Self.notchSpring) {
                            self.state.isExpanded = true
                        }
                    }
                }
            }
        } else {
            isHovering = false
            hoverTask?.cancel()
            hoverTask = nil

            guard state.isExpanded,
                  state.config.autoExpandOnHover,
                  !state.isDraggingNotchHeight,
                  !isHoveringCorner,
                  !isDraggingCorner,
                  !state.isThinking,
                  !state.isAnyRightSubmenuOpen,
                  !state.isInputActive,
                  !state.isEditorFocused,
                  !isCurrentlyInputting else { return }
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self.hoverTask = nil
                    let cursorOnNotch = NotchWindowManager.shared.hostingView?.isPointInsideNotch(screenPoint: NSEvent.mouseLocation) ?? false
                    if !cursorOnNotch && !self.isHovering && !self.isHoveringCorner && !self.isDraggingCorner && !self.state.isDraggingNotchHeight && self.state.isExpanded && !self.state.showSettings && !self.state.showUserCenter && self.state.currentSafetyPrompt == nil && !self.state.isThinking && !self.isModelMenuOpen && !self.state.isOptionsMenuOpen && !self.state.isModelSubmenuOpen && !self.state.isAnyRightSubmenuOpen && !self.state.isInputActive && !self.state.isEditorFocused && !self.isCurrentlyInputting && self.selectedTab != .files {
                        withAnimation(Self.notchSpring) {
                            self.state.isExpanded = false
                        }
                    }
                }
            }
        }
    }

    // MARK: - Compact Mode
    private var compactContentView: some View {
        HStack(spacing: 0) {
            // Left ear: Bloub Squircle Mascot
            HStack(spacing: 4) {
                BloubView(size: 22)
                    .frame(width: 22, height: 22)
                    .allowsHitTesting(false)
            }
            .padding(.leading, 16)
            .padding(.trailing, hasPhysicalNotch ? 6 : 0)
            .frame(width: hasPhysicalNotch ? NotchScreenMetrics.physicalNotchEarWidth : nil, alignment: .leading)
            .allowsHitTesting(false)

            if hasPhysicalNotch {
                Rectangle()
                    .fill(Color.black)
                    .frame(width: physicalNotchWidth, height: closedHeight)
            } else {
                Spacer(minLength: 0)
            }

            // Right ear: status copy only — mirrors left Bloub ear (no terminal / waveform chrome).
            Text(compactStatusPhrase)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(compactStatusOpacity))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .tracking(0.2)
                .padding(.leading, hasPhysicalNotch ? 6 : 0)
                .padding(.trailing, 16)
                .frame(width: hasPhysicalNotch ? NotchScreenMetrics.physicalNotchEarWidth : nil, alignment: .trailing)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.22), value: compactStatusPhrase)
                .allowsHitTesting(false)
        }
        .frame(width: closedWidth, height: closedHeight)
        .contentShape(Rectangle())
        .onAppear { refreshCompactStatusPhraseIfNeeded() }
        .onChange(of: compactStatusKind) { _ in refreshCompactStatusPhraseIfNeeded() }
        .onChange(of: compactActingToolKey) { _ in
            // New tool within acting: pick another phrase once, not on a timer.
            guard compactStatusKind == .acting else { return }
            lastCompactStatusKind = nil
            refreshCompactStatusPhraseIfNeeded()
        }
        .onTapGesture {
            withAnimation(Self.notchSpring) {
                state.isExpanded = true
                isInputFocused = true
            }
        }
    }

    private enum CompactStatusKind: String, Hashable {
        case idle, thinking, acting, confirm, done
    }

    /// Live turn only — stale persisted/todo "Running" rows must not look like acting while idle.
    private var isCompactSessionLive: Bool {
        state.isThinking || !state.runningSessionIds.isEmpty
    }

    private var compactStatusOpacity: Double {
        switch compactStatusKind {
        case .idle: return 0.78
        case .thinking, .acting: return 0.92
        case .confirm: return 0.95
        case .done: return 0.88
        }
    }

    /// Closed-notch right-ear label: ~3–4 chars; pick a fresh phrase each time the kind is entered.
    private var compactStatusKind: CompactStatusKind {
        if state.currentSafetyPrompt != nil {
            return .confirm
        }
        if state.bloubState == "wink" {
            return .done
        }

        guard isCompactSessionLive else { return .idle }

        if state.activeTasks.contains(where: { $0.status == "Running" }) {
            return .acting
        }
        if state.isThinking || !state.currentNarration.isEmpty {
            return .thinking
        }
        return .idle
    }

    private var compactActingToolKey: String {
        state.activeTasks.first(where: { $0.status == "Running" })?.name ?? ""
    }

    private func refreshCompactStatusPhraseIfNeeded() {
        let kind = compactStatusKind
        guard lastCompactStatusKind != kind else { return }
        lastCompactStatusKind = kind

        let pool = compactStatusPhrases(for: kind)
        guard !pool.isEmpty else {
            compactStatusPhrase = "待命中"
            return
        }

        let previous = lastCompactStatusPhrases[kind]
        let candidates = pool.filter { $0 != previous }
        let pickFrom = candidates.isEmpty ? pool : candidates
        let chosen = pickFrom.randomElement() ?? pool[0]
        lastCompactStatusPhrases[kind] = chosen
        compactStatusPhrase = chosen
    }

    private func compactStatusPhrases(for kind: CompactStatusKind) -> [String] {
        switch kind {
        case .idle:
            return [
                "待命中", "空闲着", "守着你", "在岗呢",
                "听候差", "候着令", "醒着呢", "没跑路",
            ]
        case .thinking:
            return [
                "在想招", "推演中", "理思路", "盘清楚",
                "琢磨着", "脑子转", "捋头绪", "想明白",
            ]
        case .acting:
            var phrases = actingToolPhrases()
            phrases.append(contentsOf: [
                "动手干", "推进中", "跑起来", "落地中",
                "拧螺丝", "干活了", "忙活着", "往前赶",
            ])
            return uniqueKeepingOrder(phrases)
        case .confirm:
            return [
                "等授权", "求放行", "等你批", "卡权限",
                "等点头", "待确认", "等一声", "等绿灯",
            ]
        case .done:
            return [
                "搞定了", "交卷了", "收工了", "弄妥了",
                "成了哦", "完成啦", "交差了", "办妥了",
            ]
        }
    }

    /// Prefer tool-flavored copy when a running task name is known.
    private func actingToolPhrases() -> [String] {
        guard let name = state.activeTasks.first(where: { $0.status == "Running" })?.name.lowercased()
        else { return [] }

        if name.contains("bash") || name.contains("shell") || name.contains("terminal") {
            return ["敲命令", "跑脚本", "开终端"]
        }
        if name.contains("search") || name.contains("grep") || name.contains("find") {
            return ["翻资料", "搜线索", "定位中"]
        }
        if name.contains("web") || name.contains("fetch") || name.contains("http") || name.contains("browse") {
            return ["上网查", "翻网页", "抓资讯"]
        }
        if name.contains("write") || name.contains("edit") || name.contains("apply") || name.contains("patch") {
            return ["改文件", "落笔中", "改代码"]
        }
        if name.contains("read") || name.contains("file") || name.contains("cat") {
            return ["读文件", "翻代码", "看内容"]
        }
        if name.contains("mac") || name.contains("click") || name.contains("app") || name.contains("window") || name.contains("osa") {
            return ["控桌面", "点界面", "操系统"]
        }
        if name.contains("memory") || name.contains("memo") || name.contains("note") {
            return ["记一笔", "存记忆", "记下了"]
        }
        if name.contains("todo") || name.contains("task") {
            return ["理待办", "排任务", "勾清单"]
        }
        if name.contains("git") || name.contains("commit") {
            return ["动仓库", "对版本", "理提交"]
        }
        return []
    }

    private func uniqueKeepingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    // MARK: - Expanded View (control island — not a chat landing page)
    private var expandedContentView: some View {
        VStack(spacing: 0) {
            if state.isBootstrappingAgent {
                startupLoadingView
                    .transition(.opacity)
            } else {
                islandHeader

                ZStack(alignment: .top) {
                    if state.isDraggingFileOverNotch {
                        dragDropZone
                            .transition(.opacity)
                    } else if state.showUserCenter {
                        UserCenterView()
                            .transition(.opacity)
                            .zIndex(5)
                    } else {
                        ZStack(alignment: .top) {
                            if selectedTab != .files {
                                tabContent(for: selectedTab)
                                    .id(selectedTab)
                                    .transition(.opacity)
                            }
                            terminalPane
                                .opacity(selectedTab == .files ? 1 : 0)
                                .allowsHitTesting(selectedTab == .files)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .animation(Self.tabSpring, value: selectedTab)
                .animation(.easeOut(duration: 0.18), value: state.showSettings)
                .animation(.easeOut(duration: 0.18), value: state.showUserCenter)
                .animation(.easeOut(duration: 0.18), value: state.isDraggingFileOverNotch)
            }
        }
        .animation(.easeOut(duration: 0.22), value: state.isBootstrappingAgent)
    }

    private var startupLoadingView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)

            BloubView(size: 46)
                .frame(width: 46, height: 46)
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if !state.bootstrapFailed {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white.opacity(0.85))
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.orange.opacity(0.9))
                    }

                    Text(state.bootstrapStatusText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                }

                if !state.bootstrapFailed {
                    Text("等待 Agent 与模型配置就绪后自动进入")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.42))
                } else {
                    HStack(spacing: 10) {
                        Button {
                            Task { await runStartupBootstrap() }
                        } label: {
                            Label("重试连接", systemImage: "arrow.clockwise")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.easeOut(duration: 0.22)) {
                                state.isBootstrappingAgent = false
                            }
                        } label: {
                            Text("先进入主页")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, hasPhysicalNotch ? 28 : 12)
    }

    @MainActor
    private func runStartupBootstrap() async {
        state.isBootstrappingAgent = true
        state.bootstrapFailed = false
        state.bootstrapStatusText = "正在启动后台 Agent…"

        let ready = await AgentProcessManager.shared.ensureReady(timeoutSeconds: 12.0)
        guard ready else {
            state.bootstrapFailed = true
            state.bootstrapStatusText = "后台 Agent 启动超时，请重试"
            return
        }

        state.bootstrapStatusText = "正在加载 Agent 与模型列表…"
        var agents: [DiscoveredAgentInfo]? = nil
        for attempt in 0..<3 {
            agents = await AgentClient.shared.refreshDiscoveredAgents(force: true)
            if agents != nil { break }
            if attempt < 2 {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }

        guard agents != nil else {
            state.bootstrapFailed = true
            state.bootstrapStatusText = "Agent 列表加载超时，请重试"
            return
        }

        syncSelectedModel()
        withAnimation(.easeOut(duration: 0.22)) {
            state.isBootstrappingAgent = false
        }

        // Sync historical threads and account bindings in the background after entering home.
        _ = await AgentClient.shared.fetchAndSyncExternalAgentSessions()
        _ = await AgentClient.shared.refreshAccountCenter()
    }

    @ViewBuilder
    private func tabContent(for tab: NotchTab) -> some View {
        switch tab {
        case .chat, .system: homePane
        case .tasks: tasksPane
        case .files: terminalPane
        }
    }

    /// BoringNotch header: tabs · notch gap · gear (outer padding already applied)
    private var islandHeader: some View {
        HStack(spacing: 0) {
            tabCapsule
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

            // Reserve physical notch/pill width, but never wider than 260pt
            Color.clear
                .frame(
                    width: min(hasPhysicalNotch ? physicalNotchWidth : 96, 260),
                    height: hasPhysicalNotch ? max(26, closedHeight) : 26
                )

            HStack(spacing: 2) {
                if selectedTab == .tasks {
                    if state.chatPane == .thread {
                        hoverIconButton(icon: "chevron.left", help: "返回记录") {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                state.showSessionList()
                            }
                        }
                        hoverIconButton(icon: "trash", help: "删除此对话") {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                state.clearChat()
                                state.clearAttachedFiles()
                            }
                        }
                    } else {
                        hoverIconButton(icon: "square.and.pencil", help: "去主页发起") {
                            withAnimation(Self.tabSpring) {
                                state.startNewChat()
                                selectedTab = .chat
                                isInputFocused = true
                            }
                        }
                    }
                } else if selectedTab == .files {
                    hoverIconButton(icon: "plus", help: "新建终端标签 (⌘T)") {
                        NotificationCenter.default.post(name: .notchTerminalNewTab, object: nil)
                    }
                    hoverIconButton(icon: "trash", help: "清屏 (⌘K)") {
                        NotificationCenter.default.post(name: .notchTerminalClear, object: nil)
                    }
                }

                UserCenterHeaderButton()
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .layoutPriority(1)
        }
        .frame(height: 30)
    }

    private var tabCapsule: some View {
        HStack(spacing: 0) {
            ForEach(NotchTab.notchTabs) { tab in
                Button {
                    // Opacity / pill only — do not animate shell height on tab change.
                    withAnimation(Self.tabSpring) {
                        selectedTab = tab
                        if state.showSettings {
                            state.showSettings = false
                        }
                        if state.showUserCenter {
                            state.showUserCenter = false
                        }
                    }
                } label: {
                    Image(systemName: tab.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selectedTab == tab ? .white : .gray)
                        .frame(width: 34, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background {
                    if selectedTab == tab {
                        Capsule()
                            .fill(Color.white.opacity(0.14))
                            .matchedGeometryEffect(id: "tabPill", in: tabNamespace)
                    }
                }
                .help(tab.label)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.06), in: Capsule())
    }

    /// Home tab: heatmap + composer only — entry to start a conversation.
    /// Safety / plan / queue tray stays in the conversation thread, not on the home composer.
    private var homePane: some View {
        VStack(spacing: 0) {
            mascotHeatmapContent
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .clipped()

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
                .padding(.horizontal, 10)

            promptBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.top, 2)
    }

    private var hasDockedTrayContent: Bool {
        state.currentSafetyPrompt != nil
            || (state.currentSessionPlan.map { !$0.isEmpty } ?? false)
            || !state.queuedPrompts(for: state.activeSessionId).isEmpty
    }

    private var composerWithDockedTray: some View {
        VStack(spacing: 0) {
            if hasDockedTrayContent {
                promptDockedTray
                    .padding(.bottom, -18)
                    .zIndex(0)
            } else {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 1)
                    .padding(.horizontal, 10)
            }

            promptBar
                .zIndex(1)
        }
    }

    private var promptDockedTray: some View {
        PromptDockedTrayView(
            onJumpToSubagent: { subId in
                withAnimation(Self.tabSpring) {
                    selectedTab = .tasks
                    state.chatPane = .thread
                    state.selectedSubagentId = subId
                }
            },
            onSendQueuedNow: { item in
                state.removeQueuedPrompt(id: item.id)
                let activeProvider = state.chatSessions.first(where: { $0.id == item.sessionId })?.providerId
                AgentClient.shared.cancelTask(sessionId: item.sessionId)
                AgentClient.shared.sendPrompt(
                    prompt: item.text,
                    attachments: item.attachments,
                    sessionId: item.sessionId,
                    model: activeProvider
                )
            }
        )
    }

    private var promptBar: some View {
        OpenCodePromptBar(
            text: $inputText,
            attachedFiles: $state.attachedFiles,
            selectedModel: $selectedModel,
            isModelMenuOpen: $isModelMenuOpen,
            availableModels: availableModels,
            isFocused: $isInputFocused,
            isDropTargeted: $isDropTargeted,
            canSend: canSend,
            lineCount: composerLineCount,
            isInActiveThread: selectedTab == .tasks && state.chatPane == .thread,
            onAttach: openFilePicker,
            onSend: submitInput,
            onRemoveFile: removeFile,
            onSelectModel: { model in
                if selectedTab == .tasks && state.chatPane == .thread,
                   let id = state.activeSessionId,
                   let session = state.chatSessions.first(where: { $0.id == id }),
                   (!session.messages.isEmpty || !(session.providerSessionId?.isEmpty ?? true) || !(session.providerId?.isEmpty ?? true)) {
                    syncSelectedModel(with: session.providerId)
                    return
                }
                state.setActiveProvider(model.id)
                syncSelectedModel(with: model.id)
            }
        )
    }

    private var mascotHeatmapContent: some View {
        HStack(alignment: .center, spacing: 14) {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                BloubView(size: side)
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("活动")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.75))
                    Spacer(minLength: 0)
                    Text(activityHeaderMeta)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.34))
                        .monospacedDigit()
                }

                ActivityHeatmapView(
                    liveBoost: state.chatMessages.filter { Calendar.current.isDateInToday($0.timestamp) }.count,
                    onStatsChange: { newStats in
                        if activityStats != newStats {
                            activityStats = newStats
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                HStack(spacing: 8) {
                    Text(streakCaption)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.38))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: 3) {
                        Text("少")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.white.opacity(0.28))
                        ForEach(0..<4, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(ActivityStore.color(for: level))
                                .frame(width: 7, height: 7)
                        }
                        Text("多")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.white.opacity(0.28))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// One quiet meta line — avoids a chip strip eating the heatmap.
    private var activityHeaderMeta: String {
        if activityStats.currentStreak > 0 {
            return "连续 \(activityStats.currentStreak) 天 · \(compactNumber(activityStats.total))"
        }
        if activityStats.total > 0 {
            return "近 \(ActivityStore.weeks) 周 · \(compactNumber(activityStats.total))"
        }
        return "近 \(ActivityStore.weeks) 周"
    }

    private var streakCaption: String {
        if activityStats.todayCount > 0 || activityStats.weekCount > 0 {
            return "今日 \(activityStats.todayCount) · 本周 \(activityStats.weekCount)"
        }
        if activityStats.currentStreak >= 3 {
            return "保持节奏"
        }
        if activityStats.activeDays > 0 {
            return "\(activityStats.activeDays) 天有活动"
        }
        return "保持节奏"
    }

    private func compactNumber(_ n: Int) -> String {
        if n >= 1000 { return String(format: "%.1fk", Double(n) / 1000) }
        return "\(n)"
    }

    private var activityTitle: String {
        if state.isThinking { return "执行中" }
        if let running = state.activeTasks.first(where: { $0.status == "Running" }) {
            return running.name
        }
        if let last = state.chatMessages.last(where: { $0.role == "assistant" || $0.role == "tool" }) {
            return last.content
        }
        if let last = state.chatMessages.last {
            return last.content
        }
        return "准备好了"
    }

    private var activitySubtitle: String {
        if let running = state.activeTasks.first(where: { $0.status == "Running" }) {
            return running.currentCommand.isEmpty ? "Running" : running.currentCommand
        }
        if let user = state.chatMessages.last(where: { $0.role == "user" }) {
            return user.content
        }
        return selectedModel.name
    }

    /// Tasks tab: conversation records + local agent tasks (unified).
    private var tasksPane: some View {
        Group {
            if state.chatPane == .thread {
                tasksThreadPane
            } else {
                tasksRecordsPane
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32), value: state.chatPane)
    }

    private var tasksThreadPane: some View {
        let activeSession = state.chatSessions.first(where: { $0.id == state.activeSessionId })
        let activeSubagent = state.currentSubagentTranscript

        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    if state.selectedSubagentId != nil {
                        withAnimation(Self.tabSpring) {
                            state.selectedSubagentId = nil
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(activeSession?.title ?? "对话")
                            .font(OpenCodeTheme.Typography.bodyMedium)
                            .foregroundStyle(Color.white.opacity(state.selectedSubagentId == nil ? 0.84 : 0.52))
                            .lineLimit(1)

                        AgentBrandIconView(providerId: activeSession?.providerId, size: 14)
                    }
                }
                .buttonStyle(.plain)

                if let sub = activeSubagent {
                    Text("/")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.32))

                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.white.opacity(sub.status == "running" ? 0.85 : 0.42))
                            .frame(width: 5.5, height: 5.5)

                        Text(sub.name)
                            .font(OpenCodeTheme.Typography.bodyMedium)
                            .foregroundStyle(Color.white.opacity(0.9))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.07), in: Capsule())
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if let sub = activeSubagent {
                ChatTranscriptView(
                    messages: sub.messages,
                    isThinking: sub.status == "running"
                )
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ChatTranscriptView(
                    messages: state.chatMessages,
                    isThinking: state.isActiveSessionThinking
                )
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            composerWithDockedTray
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.top, 2)
    }

    private var cornerResizeHandle: some View {
        ZStack {
            // Visual floating handle at the outer corner
            Circle()
                .fill(Color(red: 0.16, green: 0.16, blue: 0.18).opacity(0.95))
                .frame(width: 24, height: 24)
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                )
                .overlay(
                    Image(systemName: "arrow.up.and.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.9))
                )
                .shadow(color: Color.black.opacity(0.55), radius: 6, x: 0, y: 3)
                .scaleEffect(isDraggingCorner ? 1.12 : (isHoveringCorner ? 1.0 : 0.82))
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .opacity(isHoveringCorner || isDraggingCorner ? 1.0 : 0.0)
        .animation(.easeOut(duration: 0.16), value: isHoveringCorner || isDraggingCorner)
        .onHover { hovering in
            isHoveringCorner = hovering
            if hovering {
                hoverTask?.cancel()
                if !isCursorPushed {
                    NSCursor.resizeUpDown.push()
                    isCursorPushed = true
                }
            } else if !isDraggingCorner {
                if isCursorPushed {
                    NSCursor.pop()
                    isCursorPushed = false
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    hoverTask?.cancel()
                    isDraggingCorner = true
                    state.isDraggingNotchHeight = true
                    let base = openHeight
                    if dragStartHeight == nil {
                        // Store the custom base (sans tray extras) so tray height is not double-counted.
                        let floor = conversationResizeFloor
                        dragStartHeight = max(state.conversationCustomHeight ?? floor, floor)
                    }
                    let start = dragStartHeight ?? conversationResizeFloor
                    let minH = conversationResizeFloor
                    let maxH = min(720, (NSScreen.notchScreen?.visibleFrame.height ?? 800) - 80)
                    let newH = max(minH, min(maxH, start + value.translation.height))
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        state.conversationCustomHeight = newH
                    }
                }
                .onEnded { _ in
                    dragStartHeight = nil
                    isDraggingCorner = false
                    state.isDraggingNotchHeight = false
                    // Snap any undershoot back to the conversation/terminal floor.
                    if (isConversationView || selectedTab == .files),
                       let custom = state.conversationCustomHeight,
                       custom < ComposerMetrics.conversationDefaultHeight {
                        state.conversationCustomHeight = ComposerMetrics.conversationDefaultHeight
                    }
                    syncOpenHeight()
                    if !isHoveringCorner && isCursorPushed {
                        NSCursor.pop()
                        isCursorPushed = false
                    }
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(Self.notchSpring) {
                state.conversationCustomHeight = nil
            }
        }
        .help(isConversationView ? "拖拽加长刘海，双击恢复默认（不可缩短）" : "拖拽调整刘海高度，双击恢复默认")
    }

    private var tasksRecordsPane: some View {
        let sessions = state.sortedSessions
        let running = state.runningTasks

        return VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if sessions.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "tray")
                                .font(.system(size: 18, weight: .light))
                                .foregroundStyle(Color.white.opacity(0.24))
                            Text("还没有对话记录")
                                .font(OpenCodeTheme.Typography.uiMedium)
                                .foregroundStyle(Color.white.opacity(0.55))
                            Text("去主页发一条指令，会自动保存为独立会话")
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.32))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        ForEach(sessions) { session in
                            let isLive = state.isSessionRunning(session.id)
                            let isCurrent = session.id == state.activeSessionId
                            SessionRecordRow(
                                session: session,
                                preview: cleanSessionPreview(
                                    workRecordPreview(session: session, isLive: isLive, runningTasks: running)
                                ),
                                relativeTime: sessionRelativeTime(session.updatedAt),
                                isLive: isLive,
                                isCurrent: isCurrent,
                                onOpen: {
                                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                        state.openSession(session.id)
                                    }
                                },
                                onStop: {
                                    AgentClient.shared.cancelTask(sessionId: session.id)
                                },
                                onDelete: {
                                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                                        state.deleteSession(session.id)
                                    }
                                }
                            )
                        }
                    }
                }
                .padding(5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.top, 2)
        .onAppear {
            Task {
                _ = await AgentClient.shared.fetchAndSyncExternalAgentSessions()
            }
        }
        .animation(.easeOut(duration: 0.2), value: state.activeTasks.map(\.id))
        .animation(.easeOut(duration: 0.2), value: state.activeTasks.map(\.status))
        .animation(.easeOut(duration: 0.2), value: state.chatSessions.map(\.id))
        .animation(.easeOut(duration: 0.2), value: state.runningSessionIds)
    }

    private func cleanSessionPreview(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let jsonStart = s.firstIndex(of: "{"),
           let data = String(s[jsonStart...]).data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let errObj = (obj["error"] as? [String: Any]) ?? obj
            if let msg = errObj["message"] as? String, !msg.isEmpty {
                let prefix = String(s[..<jsonStart]).trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
                return prefix.isEmpty ? msg : "\(prefix) · \(msg)"
            }
        }
        // Fallback for truncated error JSON previews ending in "..."
        if let range = s.range(of: #""message"\s*:\s*"([^"]+)"#, options: .regularExpression) {
            let matched = String(s[range])
            if let colonQuote = matched.range(of: #"":"|":\s*""#, options: .regularExpression) {
                let msg = String(matched[colonQuote.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !msg.isEmpty {
                    let prefix = s.firstIndex(of: "{").map {
                        String(s[..<$0]).trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
                    } ?? ""
                    return prefix.isEmpty ? msg : "\(prefix) · \(msg)"
                }
            }
        }
        s = s.replacingOccurrences(of: "`", with: "")
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s
    }

    private func workRecordPreview(session: ChatSession, isLive: Bool, runningTasks: [SubAgentTaskInfo]) -> String {
        if isLive {
            if let lastRunningTool = session.messages
                .last(where: { !$0.toolCalls.isEmpty })?
                .toolCalls.last(where: { $0.status == "running" }) {
                let summary = lastRunningTool.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                return summary.isEmpty ? "正在执行 \(lastRunningTool.tool)..." : "\(lastRunningTool.tool): \(summary)"
            }
            if let task = runningTasks.first {
                if !task.currentCommand.isEmpty { return task.currentCommand }
                if let last = task.logs.last?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
                    return last
                }
            }
            return "Agent 正在处理中..."
        }
        return session.preview
    }

    private func sessionRelativeTime(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前" }
        if seconds < 86_400 { return "\(seconds / 3600) 小时前" }
        return "\(seconds / 86_400) 天前"
    }

    private var terminalPane: some View {
        NotchTerminalView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.top, 2)
    }

    private func hoverIconButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "选择文件"
        panel.prompt = "选取"
        if panel.runModal() == .OK {
            state.addAttachedFiles(panel.urls)
        }
    }

    private func removeFile(_ url: URL) {
        state.removeAttachedFile(url)
    }

    private func prepareDemoPreview() {
        inputText = ""
        isModelMenuOpen = false
        hoverTask?.cancel()
        hoverTask = nil
        NotchWindowManager.shared.cancelPendingAutoCollapse()
    }

    private func submitInput() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = state.attachedFiles
        guard !text.isEmpty || !files.isEmpty else { return }

        // Local zero-token UI preview triggers
        if files.isEmpty {
            switch text.lowercased() {
            case "/demo":
                prepareDemoPreview()
                withAnimation(Self.tabSpring) {
                    MockPreviewSeeder.seedFullShowcase()
                    selectedTab = .tasks
                    state.isExpanded = true
                }
                return
            case "/demo-ask":
                prepareDemoPreview()
                withAnimation(Self.tabSpring) {
                    MockPreviewSeeder.triggerAskMock(fromSubagent: true)
                    selectedTab = .tasks
                    state.isExpanded = true
                }
                return
            case "/demo-perm":
                prepareDemoPreview()
                withAnimation(Self.tabSpring) {
                    MockPreviewSeeder.triggerPermissionMock(fromSubagent: true)
                    selectedTab = .tasks
                    state.isExpanded = true
                }
                return
            case "/demo-plan":
                prepareDemoPreview()
                withAnimation(Self.tabSpring) {
                    MockPreviewSeeder.triggerPlanApprovalMock()
                    selectedTab = .tasks
                    state.isExpanded = true
                }
                return
            case "/demo-clear":
                inputText = ""
                isModelMenuOpen = false
                MockPreviewSeeder.clearDemoState()
                return
            default:
                break
            }
        }

        let modelId = selectedModel.id.isEmpty || selectedModel.id == "default" ? state.config.activeProviderId : selectedModel.id
        // Home / hub always starts a brand-new conversation; thread continues the current one.
        let fromHub = selectedTab == .chat || selectedTab == .system || state.chatPane == .hub

        inputText = ""
        state.clearAttachedFiles()
        isModelMenuOpen = false

        // Message Queue: if continuing an active running thread, queue the prompt instead of cancelling
        if !fromHub,
           state.isActiveSessionThinking,
           let activeId = state.activeSessionId {
            state.enqueuePrompt(sessionId: activeId, text: text, attachments: files)
            return
        }

        if fromHub {
            withAnimation(Self.tabSpring) {
                state.selectedSubagentId = nil
                state.beginFreshThread(titleHint: text)
                selectedTab = .tasks
            }
        } else if state.selectedSubagentId != nil || selectedTab != .tasks || state.chatPane != .thread {
            withAnimation(Self.tabSpring) {
                state.selectedSubagentId = nil
                state.beginOrContinueThread()
                selectedTab = .tasks
            }
        } else {
            state.beginOrContinueThread()
        }
        let activeProvider = state.chatSessions.first(where: { $0.id == state.activeSessionId })?.providerId
        let effectiveModel: String? = (fromHub || (activeProvider?.isEmpty ?? true)) ? modelId : nil
        AgentClient.shared.sendPrompt(prompt: text, attachments: files, model: effectiveModel)
    }

    // MARK: - Drag & Drop Zone (Matching Shelf / Tray Design)
    private var dragDropZone: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(
                Color.white.opacity(0.45),
                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
            )
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                VStack(spacing: 8) {
                    Text(dragDropTitleText)
                        .font(OpenCodeTheme.Typography.bodyMedium)
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                        .padding(.horizontal, 16)

                    Text("松开鼠标即可添加文件并进入对话")
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 4)
    }

    private var dragDropTitleText: String {
        if state.draggingFileNames.isEmpty {
            return "拖入文件到输入框"
        } else if state.draggingFileNames.count == 1 {
            return "释放以添加 \(state.draggingFileNames[0])"
        } else {
            return "释放以添加 \(state.draggingFileNames[0]) 等 \(state.draggingFileNames.count) 个文件"
        }
    }
}

private struct LiveWorkingBadge: View {
    let backgroundColor: Color
    let foregroundColor: Color
    @State private var isSpinning = false

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(
                    foregroundColor,
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )
                .frame(width: 8.5, height: 8.5)
                .rotationEffect(.degrees(isSpinning ? 360 : 0))

            Text("工作中")
                .font(OpenCodeTheme.Typography.microSemibold)
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2)
        .background(backgroundColor, in: Capsule())
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                isSpinning = true
            }
        }
    }
}

private struct LiveRowShimmer: View {
    let shimmerColor: Color
    @State private var phase: CGFloat = -0.6

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let bandWidth = max(72, w * 0.38)
            LinearGradient(
                colors: [
                    .clear,
                    shimmerColor.opacity(0.14),
                    .clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: bandWidth, height: geo.size.height)
            .offset(x: phase * (w + bandWidth) - bandWidth * 0.5)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: false)) {
                phase = 1.2
            }
        }
    }
}

private struct SessionRecordRow: View {
    // Tab 3 (Notch Terminal) solid "森绿" preset tokens
    private static let liveSurface = Color(red: 0.114, green: 0.196, blue: 0.161)       // #1D3229
    private static let liveSurfaceHover = Color(red: 0.141, green: 0.243, blue: 0.200)  // #243E33
    private static let liveForeground = Color(red: 0.588, green: 0.878, blue: 0.741)    // #96E0BD
    private static let liveMuted = Color(red: 0.400, green: 0.710, blue: 0.565)         // #66B590

    let session: ChatSession
    let preview: String
    let relativeTime: String
    let isLive: Bool
    let isCurrent: Bool
    let onOpen: () -> Void
    let onStop: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var isErrorPreview: Bool {
        preview.hasPrefix("执行失败") || preview.contains("invalid_request")
    }

    private var rowBackgroundColor: Color {
        if isLive {
            return isHovered ? Self.liveSurfaceHover : Self.liveSurface
        }
        if isHovered || isCurrent {
            return Color.white.opacity(isHovered ? 0.08 : 0.045)
        }
        return Color.clear
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(session.title)
                            .font(OpenCodeTheme.Typography.bodyMedium)
                            .foregroundStyle(Color.white.opacity(isHovered || isCurrent || isLive ? 0.95 : 0.84))
                            .lineLimit(1)

                        AgentBrandIconView(providerId: session.providerId, size: 14)

                        if isLive {
                            LiveWorkingBadge(
                                backgroundColor: Self.liveSurfaceHover,
                                foregroundColor: Self.liveForeground
                            )
                        } else if isCurrent {
                            Text("当前")
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.40))
                        }
                    }

                    Text(preview)
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(isLive ? Self.liveMuted : Color.white.opacity(0.38))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Text(relativeTime)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(isHovered ? 0.52 : 0.30))
                        .monospacedDigit()

                    if isLive {
                        Button(action: onStop) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Self.liveForeground)
                                .frame(width: 20, height: 20)
                                .background(Self.liveSurfaceHover, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("停止")
                    } else if isHovered {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.42))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(rowBackgroundColor)
                    if isLive {
                        LiveRowShimmer(shimmerColor: Self.liveForeground)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}
