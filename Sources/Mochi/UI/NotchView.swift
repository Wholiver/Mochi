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
        case .chat: return L10n.t("主页", "Home")
        case .tasks: return L10n.t("任务", "Tasks")
        case .system: return L10n.t("控制", "System")
        case .files: return L10n.t("终端", "Terminal")
        }
    }

    public var title: String { label }

    public var subtitle: String {
        switch self {
        case .chat: return L10n.t("发起对话", "New Chat")
        case .tasks: return L10n.t("工作记录", "History")
        case .system: return L10n.t("系统", "System")
        case .files: return L10n.t("终端命令行", "Shell Terminal")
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

/// Computes collapsed-notch dimensions for "widen first, then drop down at most 1 row".
public struct CompactNotchLayout: Equatable {
    public static let extraRowHeight: CGFloat = 38

    public let width: CGFloat
    public let height: CGFloat
    public let usesExtraRow: Bool

    public static func compute(
        baseWidth: CGFloat,
        baseHeight: CGFloat,
        openWidth: CGFloat,
        hasPhysicalNotch: Bool,
        physicalNotchWidth: CGFloat,
        message: NotchBannerMessage?
    ) -> CompactNotchLayout {
        guard baseHeight > 0, let message else {
            return CompactNotchLayout(width: baseWidth, height: baseHeight, usesExtraRow: false)
        }

        let maxWidenedWidth = hasPhysicalNotch
            ? min(openWidth, max(baseWidth + 180, 520))
            : min(openWidth, 460)
        let textWidth = estimatedTextWidth(message.text)

        let maxSingleRowTextCapacity: CGFloat
        if hasPhysicalNotch {
            let maxEarWidth = max(0, (maxWidenedWidth - physicalNotchWidth) / 2)
            maxSingleRowTextCapacity = max(0, maxEarWidth - 46)
        } else {
            maxSingleRowTextCapacity = max(0, maxWidenedWidth - 92)
        }

        if !message.requiresAction && textWidth <= maxSingleRowTextCapacity {
            let widenedWidth: CGFloat
            if hasPhysicalNotch {
                let minSafeEarForBadge: CGFloat = 96
                let neededRightEar = textWidth + 46
                let neededEar = max(NotchScreenMetrics.physicalNotchEarWidth, minSafeEarForBadge, neededRightEar)
                widenedWidth = min(maxWidenedWidth, max(baseWidth, physicalNotchWidth + neededEar * 2))
            } else {
                // Hug content tightly on non-notched displays to avoid empty dead space
                widenedWidth = min(maxWidenedWidth, max(180, textWidth + 92))
            }
            return CompactNotchLayout(width: widenedWidth, height: baseHeight, usesExtraRow: false)
        }

        let twoRowWidth: CGFloat
        if hasPhysicalNotch {
            twoRowWidth = maxWidenedWidth
        } else {
            let primaryReserve = message.primaryActionTitle.map { max(68, estimatedTextWidth($0) + 26) } ?? 0
            let secondaryReserve = message.secondaryActionTitle.map { max(64, estimatedTextWidth($0) + 26) } ?? 0
            let buttonReserve = primaryReserve + secondaryReserve
            twoRowWidth = min(maxWidenedWidth, max(320, textWidth + buttonReserve + 84))
        }

        return CompactNotchLayout(
            width: twoRowWidth,
            height: baseHeight + extraRowHeight,
            usesExtraRow: true
        )
    }

    private static func estimatedTextWidth(_ text: String) -> CGFloat {
        var total: CGFloat = 0
        for scalar in text.unicodeScalars {
            total += scalar.isASCII ? 7.2 : 12.0
        }
        return total
    }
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
    public static let notchSpring = Animation.spring(response: 0.36, dampingFraction: 0.86, blendDuration: 0.1)
    private static let messageSpring = Animation.spring(response: 0.38, dampingFraction: 0.82, blendDuration: 0.08)
    private static let tabSpring = Animation.spring(response: 0.30, dampingFraction: 0.86)

    @ObservedObject var state = AgentState.shared
    @ObservedObject private var updateManager = AppUpdateManager.shared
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
    @State private var selectedModel: PromptModelOption = PromptModelOption(id: "default", name: L10n.t("通用助手", "Assistant"), tag: "Agent")
    @State private var isModelMenuOpen: Bool = false
    @State private var activityStats: ActivityStats = .zero
    /// Picked once when entering a compact status; stays until the kind changes.
    @State private var compactStatusPhrase: String = L10n.t("待命中", "Ready")
    @State private var lastCompactStatusKind: CompactStatusKind? = nil
    @State private var lastCompactStatusPhrases: [CompactStatusKind: String] = [:]
    @State private var homeRevealHeader: Bool = true
    @State private var homeRevealHeatmap: Bool = true
    @State private var homeRevealComposer: Bool = true
    @State private var particleBurstStart: Date? = nil
    @State private var onboardingPageIndex: Int = 0
    @State private var isConfiguringAgentInOnboarding: Bool = false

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

    private var compactLayout: CompactNotchLayout {
        CompactNotchLayout.compute(
            baseWidth: closedWidth,
            baseHeight: effectiveClosedHeight,
            openWidth: openWidth,
            hasPhysicalNotch: hasPhysicalNotch,
            physicalNotchWidth: physicalNotchWidth,
            message: state.activeNotchMessage
        )
    }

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
        if state.showUserCenter || state.showExtensionCenter || state.showGeneralSettings || (state.showOnboarding && isConfiguringAgentInOnboarding) {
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
        state.isExpanded ? 24 : (compactLayout.usesExtraRow ? 18 : 14)
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !state.attachedFiles.isEmpty
            || !state.attachedSlashTokens.isEmpty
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

                // Keep compact content mounted across expand/collapse so BloubView and layout
                // morph smoothly without tearing down and rebuilding the view tree.
                compactContentView
                    .frame(width: compactLayout.width, height: compactLayout.height, alignment: .top)
                    .opacity(state.isExpanded ? 0 : 1)
                    .allowsHitTesting(!state.isExpanded)
                    .accessibilityHidden(state.isExpanded)
            }
            .frame(
                width: state.isExpanded ? openWidth : compactLayout.width,
                height: state.isExpanded ? openHeight : compactLayout.height,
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
                            color: Color.black.opacity(state.isExpanded ? 0.6 : 0.28),
                            radius: state.isExpanded ? 6 : 5,
                            y: 2
                        )
                }
            }
            .overlay {
                if !shouldHideClosedNotch && !state.isExpanded, let msg = state.activeNotchMessage {
                    let rimColor: Color = (msg.tone == .warning || msg.tone == .danger)
                        ? toneColor(for: msg.tone).opacity(0.28)
                        : OpenCodeTheme.borderWeak
                    notchShape
                        .stroke(rimColor, lineWidth: 0.8)
                        .allowsHitTesting(false)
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
            .animation(state.isExpanded ? Self.notchSpring : Self.messageSpring, value: compactLayout)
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
            state.isTerminalActive = (newTab == .files && !state.showSettings && !state.showUserCenter && !state.showExtensionCenter && !state.showGeneralSettings)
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
            state.isTerminalActive = (selectedTab == .files && !show && !state.showUserCenter && !state.showExtensionCenter && !state.showGeneralSettings)
        }
        .onChange(of: state.showUserCenter) { show in
            state.isTerminalActive = (selectedTab == .files && !state.showSettings && !show && !state.showExtensionCenter && !state.showGeneralSettings)
        }
        .onChange(of: state.showExtensionCenter) { show in
            state.isTerminalActive = (selectedTab == .files && !state.showSettings && !state.showUserCenter && !show && !state.showGeneralSettings)
        }
        .onChange(of: state.showGeneralSettings) { show in
            state.isTerminalActive = (selectedTab == .files && !state.showSettings && !state.showUserCenter && !state.showExtensionCenter && !show)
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
                state.showExtensionCenter = false
                state.showGeneralSettings = false
                if state.conversationCustomHeight != nil {
                    state.conversationCustomHeight = nil
                }
            }
        }
        .onChange(of: state.isOptionsMenuOpen) { open in
            if open {
                state.showUserCenter = false
                state.showExtensionCenter = false
                state.showGeneralSettings = false
            }
        }
        .onChange(of: state.isExpanded) { isExpanded in
            if isExpanded {
                state.dismissNotchMessage(markAsRead: true)
            } else {
                if isInputFocused {
                    isInputFocused = false
                }
                updateManager.presentNotchPromptIfNeeded()
            }
        }
        .onAppear {
            state.compactNotchSize = CGSize(width: compactLayout.width, height: compactLayout.height)
            state.compactNotchUsesExtraRow = compactLayout.usesExtraRow
        }
        .onChange(of: compactLayout) { newLayout in
            state.compactNotchSize = CGSize(width: newLayout.width, height: newLayout.height)
            state.compactNotchUsesExtraRow = newLayout.usesExtraRow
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
        .onReceive(NotificationCenter.default.publisher(for: .notchOpenTerminalTab)) { _ in
            state.showSettings = false
            state.showUserCenter = false
            state.showExtensionCenter = false
            state.showGeneralSettings = false
            state.isExpanded = true
            selectedTab = .files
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

            guard state.config.autoExpandOnHover,
                  !compactLayout.usesExtraRow else { return }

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
                    if self.isHovering && !self.state.isExpanded && cursorOnNotch && !self.compactLayout.usesExtraRow {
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
                    if !cursorOnNotch && !self.isHovering && !self.isHoveringCorner && !self.isDraggingCorner && !self.state.isDraggingNotchHeight && self.state.isExpanded && !self.state.showSettings && !self.state.showUserCenter && !self.state.showExtensionCenter && !self.state.showGeneralSettings && self.state.currentSafetyPrompt == nil && !self.state.isThinking && !self.isModelMenuOpen && !self.state.isOptionsMenuOpen && !self.state.isModelSubmenuOpen && !self.state.isAnyRightSubmenuOpen && !self.state.isInputActive && !self.state.isEditorFocused && !self.isCurrentlyInputting && self.selectedTab != .files {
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
        let message = state.activeNotchMessage
        let layout = compactLayout
        let earWidth: CGFloat? = hasPhysicalNotch
            ? max(NotchScreenMetrics.physicalNotchEarWidth, (layout.width - physicalNotchWidth) / 2)
            : nil
        let showLeftBadge = message != nil && (hasPhysicalNotch || layout.usesExtraRow)

        return VStack(spacing: 0) {
            // Unified top row (keeps BloubView & structure mounted across Level 0 / 1 / 2)
            HStack(spacing: 0) {
                // Left ear: Bloub + optional muted category label
                HStack(alignment: .center, spacing: 6) {
                    BloubView(size: 20)
                        .frame(width: 20, height: 20)
                        .scaleEffect(message != nil ? 0.92 : 1.0)
                        .allowsHitTesting(false)

                    if let message, showLeftBadge {
                        Text(message.badge)
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(OpenCodeTheme.textBase)
                            .lineLimit(1)
                            .transition(.opacity.combined(with: .offset(x: -4)))
                            .allowsHitTesting(false)
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, hasPhysicalNotch ? 8 : 0)
                .frame(width: earWidth, alignment: .leading)
                .clipped()
                .allowsHitTesting(false)

                if hasPhysicalNotch {
                    Rectangle()
                        .fill(Color.black)
                        .frame(width: physicalNotchWidth, height: effectiveClosedHeight)
                        .zIndex(1)
                } else {
                    Spacer(minLength: 4)
                }

                // Right ear: single-row message OR Level 2 close button OR default idle status
                Group {
                    if let message {
                        if layout.usesExtraRow {
                            Button {
                                withAnimation(Self.messageSpring) {
                                    state.dismissNotchMessage(id: message.id)
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(OpenCodeTheme.textBase)
                                    .frame(width: 18, height: 18)
                                    .background(
                                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                                            .fill(OpenCodeTheme.surfaceRaised)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: symbolName(for: message))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(toneColor(for: message.tone))
                                Text(message.text)
                                    .font(OpenCodeTheme.Typography.micro)
                                    .foregroundStyle(OpenCodeTheme.textStrong)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .id("lvl1-\(message.id)")
                            .transition(
                                .asymmetric(
                                    insertion: .opacity.combined(with: .offset(x: 8)).combined(with: .scale(scale: 0.96, anchor: .trailing)),
                                    removal: .opacity
                                )
                            )
                            .allowsHitTesting(false)
                        }
                    } else {
                        Text(compactStatusPhrase)
                            .font(OpenCodeTheme.Typography.microSemibold)
                            .foregroundStyle(Color.white.opacity(compactStatusOpacity))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .allowsTightening(true)
                            .minimumScaleFactor(0.75)
                            .tracking(0.15)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.22), value: compactStatusPhrase)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.leading, hasPhysicalNotch ? 8 : 0)
                .padding(.trailing, 14)
                .frame(width: earWidth, alignment: .trailing)
                .clipped()
            }
            .frame(width: layout.width, height: effectiveClosedHeight)

            // Level 2: at most 1 extra row unfolding smoothly below the notch
            if layout.usesExtraRow, let message {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                            .fill(toneColor(for: message.tone).opacity(0.14))
                            .frame(width: 22, height: 22)
                        Image(systemName: symbolName(for: message))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(toneColor(for: message.tone))
                    }

                    Text(message.text)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    if let secondaryTitle = message.secondaryActionTitle {
                        compactBannerActionButton(
                            title: secondaryTitle,
                            isPrimary: false,
                            tone: message.tone
                        ) {
                            message.onSecondaryAction?()
                        }
                    }

                    if let primaryTitle = message.primaryActionTitle {
                        compactBannerActionButton(
                            title: primaryTitle,
                            isPrimary: true,
                            tone: message.tone
                        ) {
                            message.onPrimaryAction?()
                        }
                    }
                }
                .id("lvl2-\(message.id)")
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
                .frame(width: layout.width, height: CompactNotchLayout.extraRowHeight)
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .offset(y: -6)).combined(with: .scale(scale: 0.97, anchor: .top)),
                        removal: .opacity.combined(with: .offset(y: -4))
                    )
                )
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .top)
        .animation(Self.messageSpring, value: compactLayout)
        .animation(Self.messageSpring, value: state.activeNotchMessage?.id)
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
            if let message, let bodyTap = message.onBodyTap {
                bodyTap()
                return
            }
            withAnimation(Self.notchSpring) {
                state.isExpanded = true
                isInputFocused = true
            }
        }
    }

    private func symbolName(for message: NotchBannerMessage) -> String {
        if let customIcon = message.icon, !customIcon.isEmpty {
            return customIcon
        }
        switch message.kind {
        case .confirm:
            return message.tone == .danger ? "exclamationmark.triangle.fill" : "exclamationmark.shield.fill"
        case .error:
            return "xmark.circle.fill"
        case .terminalDone:
            return "terminal.fill"
        case .agentDone:
            return "checkmark.circle.fill"
        case .running:
            return "bolt.fill"
        case .info:
            return message.tone == .success ? "checkmark.circle.fill" : "sparkles"
        }
    }

    private func toneColor(for tone: NotchBannerMessage.Tone) -> Color {
        switch tone {
        case .neutral: return Color(red: 0.52, green: 0.72, blue: 1.0)
        case .success: return Color(red: 0.42, green: 0.85, blue: 0.58)
        case .warning: return Color(red: 1.0, green: 0.76, blue: 0.2)
        case .danger: return Color(red: 0.96, green: 0.45, blue: 0.47)
        }
    }

    private func compactBannerActionButton(
        title: String,
        isPrimary: Bool,
        tone: NotchBannerMessage.Tone,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(isPrimary ? OpenCodeTheme.Typography.microSemibold : OpenCodeTheme.Typography.micro)
                .foregroundStyle(isPrimary ? Color.black : OpenCodeTheme.textStrong.opacity(0.85))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                        .fill(isPrimary ? toneColor(for: tone) : Color.white.opacity(0.08))
                )
                .contentShape(RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous))
        }
        .buttonStyle(.plain)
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
            compactStatusPhrase = L10n.t("待命中", "Ready")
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
            return L10n.isChinese ? [
                "待命中", "空闲着", "守着你", "在岗呢",
                "听候差", "候着令", "醒着呢", "没跑路",
            ] : [
                "Ready", "Standby", "On duty", "Idle",
                "Here", "Awake", "Online", "Active",
            ]
        case .thinking:
            return L10n.isChinese ? [
                "在想招", "推演中", "理思路", "盘清楚",
                "琢磨着", "脑子转", "捋头绪", "想明白",
            ] : [
                "Thinking", "Planning", "Mulling", "Analyze",
                "Sorting", "Pondering", "Mapping", "Focus",
            ]
        case .acting:
            var phrases = actingToolPhrases()
            phrases.append(contentsOf: L10n.isChinese ? [
                "动手干", "推进中", "跑起来", "落地中",
                "拧螺丝", "干活了", "忙活着", "往前赶",
            ] : [
                "Working", "Building", "Running", "Busy",
                "Shipping", "Moving", "Coding", "Acting",
            ])
            return uniqueKeepingOrder(phrases)
        case .confirm:
            return L10n.isChinese ? [
                "等授权", "求放行", "等你批", "卡权限",
                "等点头", "待确认", "等一声", "等绿灯",
            ] : [
                "Confirm?", "Waiting", "Approve?", "Review",
                "Your call", "Check?", "Hold on", "Action",
            ]
        case .done:
            return L10n.isChinese ? [
                "搞定了", "交卷了", "收工了", "弄妥了",
                "成了哦", "完成啦", "交差了", "办妥了",
            ] : [
                "All done", "Finished", "Complete", "Done!",
                "Ready", "Shipped", "Sorted", "Wrapped",
            ]
        }
    }

    /// Prefer tool-flavored copy when a running task name is known.
    private func actingToolPhrases() -> [String] {
        guard let name = state.activeTasks.first(where: { $0.status == "Running" })?.name.lowercased()
        else { return [] }

        if name.contains("bash") || name.contains("shell") || name.contains("terminal") {
            return L10n.isChinese ? ["敲命令", "跑脚本", "开终端"] : ["Shell", "Terminal", "Command"]
        }
        if name.contains("search") || name.contains("grep") || name.contains("find") {
            return L10n.isChinese ? ["翻资料", "搜线索", "定位中"] : ["Search", "Scanning", "Finding"]
        }
        if name.contains("web") || name.contains("fetch") || name.contains("http") || name.contains("browse") {
            return L10n.isChinese ? ["上网查", "翻网页", "抓资讯"] : ["Browsing", "Fetching", "Web"]
        }
        if name.contains("write") || name.contains("edit") || name.contains("apply") || name.contains("patch") {
            return L10n.isChinese ? ["改文件", "落笔中", "改代码"] : ["Editing", "Patching", "Writing"]
        }
        if name.contains("read") || name.contains("file") || name.contains("cat") {
            return L10n.isChinese ? ["读文件", "翻代码", "看内容"] : ["Reading", "Checking", "Inspect"]
        }
        if name.contains("mac") || name.contains("click") || name.contains("app") || name.contains("window") || name.contains("osa") {
            return L10n.isChinese ? ["控桌面", "点界面", "操系统"] : ["Desktop", "macOS", "Automate"]
        }
        if name.contains("memory") || name.contains("memo") || name.contains("note") {
            return L10n.isChinese ? ["记一笔", "存记忆", "记下了"] : ["Noting", "Saving", "Memory"]
        }
        if name.contains("todo") || name.contains("task") {
            return L10n.isChinese ? ["理待办", "排任务", "勾清单"] : ["Planning", "Tracking", "Tasks"]
        }
        if name.contains("git") || name.contains("commit") {
            return L10n.isChinese ? ["动仓库", "对版本", "理提交"] : ["Git", "Commit", "Version"]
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
                let hideHeaderForOnboarding = state.showOnboarding
                    && !state.showUserCenter
                    && !state.showExtensionCenter
                    && !state.showGeneralSettings
                islandHeader
                    .opacity((hideHeaderForOnboarding || !homeRevealHeader) ? 0 : 1)
                    .scaleEffect((hideHeaderForOnboarding || !homeRevealHeader) ? 0.94 : 1.0)
                    .blur(radius: (hideHeaderForOnboarding || !homeRevealHeader) ? 6 : 0)
                    .allowsHitTesting(!hideHeaderForOnboarding)
                    .accessibilityHidden(hideHeaderForOnboarding)

                ZStack(alignment: .top) {
                    if state.isDraggingFileOverNotch {
                        dragDropZone
                            .transition(.opacity)
                    } else if state.showOnboarding && isConfiguringAgentInOnboarding {
                        UserCenterView(onBackToOnboarding: {
                            withAnimation(.easeOut(duration: 0.18)) {
                                isConfiguringAgentInOnboarding = false
                            }
                        })
                        .transition(.opacity)
                    } else if state.showUserCenter {
                        UserCenterView()
                            .transition(.opacity)
                    } else if state.showExtensionCenter {
                        ExtensionCenterView()
                            .transition(.opacity)
                    } else if state.showGeneralSettings {
                        GeneralSettingsView()
                            .transition(.opacity)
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
                .animation(.easeOut(duration: 0.18), value: state.showExtensionCenter)
                .animation(.easeOut(duration: 0.18), value: state.showGeneralSettings)
                .animation(.easeOut(duration: 0.18), value: state.isDraggingFileOverNotch)
                .animation(.easeOut(duration: 0.18), value: isConfiguringAgentInOnboarding)
            }
        }
        .overlay {
            if let burstStart = particleBurstStart {
                HomeParticleMaterializeOverlay(startDate: burstStart)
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
                    Text(L10n.t("等待 Agent 与模型配置就绪后自动进入", "Entering automatically once Agent & models are ready"))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.42))
                } else {
                    HStack(spacing: 10) {
                        Button {
                            Task { await runStartupBootstrap() }
                        } label: {
                            Label(L10n.t("重试连接", "Retry"), systemImage: "arrow.clockwise")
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
                                if state.showOnboarding {
                                    state.isExpanded = true
                                }
                            }
                        } label: {
                            Text(L10n.t("先进入主页", "Enter Home"))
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
        state.bootstrapStatusText = L10n.t("正在启动后台 Agent…", "Starting background Agent…")

        let ready = await AgentProcessManager.shared.ensureReady(timeoutSeconds: 12.0)
        guard ready else {
            state.bootstrapFailed = true
            state.bootstrapStatusText = L10n.t("后台 Agent 启动超时，请重试", "Background Agent startup timed out. Please retry")
            return
        }

        state.bootstrapStatusText = L10n.t("正在加载 Agent 与模型列表…", "Loading Agents & model list…")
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
            state.bootstrapStatusText = L10n.t("Agent 列表加载超时，请重试", "Agent list timed out. Please retry")
            return
        }

        syncSelectedModel()
        withAnimation(.easeOut(duration: 0.22)) {
            state.isBootstrappingAgent = false
            if state.showOnboarding {
                state.isExpanded = true
            }
        }

        // Sync historical threads, account bindings, and extension catalog in the background after entering home.
        _ = await AgentClient.shared.fetchAndSyncExternalAgentSessions()
        _ = await AgentClient.shared.refreshAccountCenter()
        let activeAgent = AppConfig.normalizeProviderId(state.config.activeProviderId)
        let workspaceCwd = state.config.workspacePath.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await ExtensionCatalogMemoryCache.shared.preload(
                agentId: activeAgent,
                cwd: workspaceCwd.isEmpty ? nil : workspaceCwd
            )
        }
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
                if !state.showUserCenter && !state.showExtensionCenter && !state.showGeneralSettings {
                    if selectedTab == .tasks {
                    if state.chatPane == .thread {
                        hoverIconButton(icon: "chevron.left", help: L10n.t("返回记录", "Back to History")) {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                state.showSessionList()
                            }
                        }
                        hoverIconButton(icon: "trash", help: L10n.t("删除此对话", "Delete Chat")) {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                state.clearChat()
                                state.clearAttachedFiles()
                            }
                        }
                    } else {
                        hoverIconButton(icon: "square.and.pencil", help: L10n.t("去主页发起", "New Chat")) {
                            withAnimation(Self.tabSpring) {
                                state.startNewChat()
                                selectedTab = .chat
                                isInputFocused = true
                            }
                        }
                    }
                } else if selectedTab == .files {
                    hoverIconButton(icon: "plus", help: L10n.t("新建终端标签 (⌘T)", "New Terminal Tab (⌘T)")) {
                        NotificationCenter.default.post(name: .notchTerminalNewTab, object: nil)
                    }
                    hoverIconButton(icon: "trash", help: L10n.t("清屏 (⌘K)", "Clear (⌘K)")) {
                        NotificationCenter.default.post(name: .notchTerminalClear, object: nil)
                    }
                }
                }

                if let updateInfo = updateManager.availableUpdate {
                    UpdateAvailableHeaderButton(info: updateInfo) {
                        updateManager.openDownloadPage()
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }

                ExtensionCenterHeaderButton()
                UserCenterHeaderButton()
                GeneralSettingsHeaderButton()
            }
            .animation(.easeOut(duration: 0.2), value: updateManager.availableUpdate?.latestVersion)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .layoutPriority(1)
        }
        .frame(height: 30)
    }

    private var tabCapsule: some View {
        HStack(spacing: 0) {
            ForEach(NotchTab.notchTabs) { tab in
                let isTabActive = !state.showUserCenter && !state.showExtensionCenter && !state.showGeneralSettings && selectedTab == tab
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
                        if state.showExtensionCenter {
                            state.showExtensionCenter = false
                        }
                        if state.showGeneralSettings {
                            state.showGeneralSettings = false
                        }
                    }
                } label: {
                    Image(systemName: tab.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isTabActive ? .white : .gray)
                        .frame(width: 34, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background {
                    if isTabActive {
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
                .opacity((state.showOnboarding || !homeRevealComposer) ? 0 : 1)

            ZStack(alignment: .bottom) {
                promptBar
                    .opacity((state.showOnboarding || !homeRevealComposer) ? 0 : 1)
                    .scaleEffect((state.showOnboarding || !homeRevealComposer) ? 0.96 : 1.0)
                    .blur(radius: (state.showOnboarding || !homeRevealComposer) ? 7 : 0)
                    .allowsHitTesting(!state.showOnboarding)
                    .accessibilityHidden(state.showOnboarding)

                if state.showOnboarding {
                    OnboardingFooterControls(
                        currentIndex: $onboardingPageIndex,
                        onFinish: finishOnboardingWithParticles
                    )
                    .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.top, 2)
    }

    private var hasDockedTrayContent: Bool {
        guard !state.isSlashMenuOpen else { return false }
        return state.currentSafetyPrompt != nil
            || (state.currentSessionPlan.map { !$0.isEmpty } ?? false)
            || !state.queuedPrompts(for: state.activeSessionId).isEmpty
    }

    private var composerWithDockedTray: some View {
        VStack(spacing: 0) {
            if hasDockedTrayContent {
                promptDockedTray
                    .padding(.bottom, -18)
                    .zIndex(0)
            } else if !state.isSlashMenuOpen {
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

            if state.showOnboarding {
                OnboardingGuideView(
                    hotkey: state.config.globalHotkey,
                    currentIndex: $onboardingPageIndex,
                    onConfigureAgent: { agentId in
                        if !agentId.isEmpty {
                            state.userCenterSelectedAgentId = agentId
                        }
                        withAnimation(.easeOut(duration: 0.18)) {
                            isConfiguringAgentInOnboarding = true
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(L10n.t("活动", "Activity"))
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
                            Text(L10n.t("少", "Less"))
                                .font(.system(size: 9))
                                .foregroundStyle(Color.white.opacity(0.28))
                            ForEach(0..<4, id: \.self) { level in
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(ActivityStore.color(for: level))
                                    .frame(width: 7, height: 7)
                            }
                            Text(L10n.t("多", "More"))
                                .font(.system(size: 9))
                                .foregroundStyle(Color.white.opacity(0.28))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .opacity(homeRevealHeatmap ? 1 : 0)
                .scaleEffect(homeRevealHeatmap ? 1.0 : 0.94)
                .blur(radius: homeRevealHeatmap ? 0 : 7)
                .transition(.opacity)
            }
        }
        .animation(Self.tabSpring, value: state.showOnboarding)
    }

    @MainActor
    private func finishOnboardingWithParticles() {
        homeRevealHeader = false
        homeRevealHeatmap = false
        homeRevealComposer = false
        particleBurstStart = Date()

        withAnimation(.easeOut(duration: 0.18)) {
            isConfiguringAgentInOnboarding = false
            state.completeOnboarding()
            selectedTab = .chat
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.interactiveSpring(response: 0.65, dampingFraction: 0.86)) {
                homeRevealHeader = true
            }
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.interactiveSpring(response: 0.72, dampingFraction: 0.86)) {
                homeRevealHeatmap = true
            }
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.interactiveSpring(response: 0.75, dampingFraction: 0.86)) {
                homeRevealComposer = true
            }
            try? await Task.sleep(for: .milliseconds(240))
            isInputFocused = true
            try? await Task.sleep(for: .milliseconds(1000))
            particleBurstStart = nil
        }
    }

    /// One quiet meta line — avoids a chip strip eating the heatmap.
    private var activityHeaderMeta: String {
        if activityStats.currentStreak > 0 {
            return L10n.t("连续 \(activityStats.currentStreak) 天 · \(compactNumber(activityStats.total))", "\(activityStats.currentStreak)d streak · \(compactNumber(activityStats.total))")
        }
        if activityStats.total > 0 {
            return L10n.t("近 \(ActivityStore.weeks) 周 · \(compactNumber(activityStats.total))", "Last \(ActivityStore.weeks)w · \(compactNumber(activityStats.total))")
        }
        return L10n.t("近 \(ActivityStore.weeks) 周", "Last \(ActivityStore.weeks)w")
    }

    private var streakCaption: String {
        if activityStats.todayCount > 0 || activityStats.weekCount > 0 {
            return L10n.t("今日 \(activityStats.todayCount) · 本周 \(activityStats.weekCount)", "Today \(activityStats.todayCount) · Week \(activityStats.weekCount)")
        }
        if activityStats.currentStreak >= 3 {
            return L10n.t("保持节奏", "Keep going")
        }
        if activityStats.activeDays > 0 {
            return L10n.t("\(activityStats.activeDays) 天有活动", "\(activityStats.activeDays) active days")
        }
        return L10n.t("保持节奏", "Keep going")
    }

    private func compactNumber(_ n: Int) -> String {
        if n >= 1000 { return String(format: "%.1fk", Double(n) / 1000) }
        return "\(n)"
    }

    private var activityTitle: String {
        if state.isThinking { return L10n.t("执行中", "Running") }
        if let running = state.activeTasks.first(where: { $0.status == "Running" }) {
            return running.name
        }
        if let last = state.chatMessages.last(where: { $0.role == "assistant" || $0.role == "tool" }) {
            return last.content
        }
        if let last = state.chatMessages.last {
            return last.content
        }
        return L10n.t("准备好了", "Ready")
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
                        Text(activeSession?.title ?? L10n.t("对话", "Chat"))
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
        .help(isConversationView
            ? L10n.t("拖拽加长刘海，双击恢复默认（不可缩短）", "Drag to expand notch height; double-click to reset")
            : L10n.t("拖拽调整刘海高度，双击恢复默认", "Drag to resize notch height; double-click to reset"))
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
                            Text(L10n.t("还没有对话记录", "No conversations yet"))
                                .font(OpenCodeTheme.Typography.uiMedium)
                                .foregroundStyle(Color.white.opacity(0.55))
                            Text(L10n.t("去主页发一条指令，会自动保存为独立会话", "Send a prompt on Home to start a saved session"))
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
                return summary.isEmpty ? L10n.t("正在执行 \(lastRunningTool.tool)...", "Running \(lastRunningTool.tool)...") : "\(lastRunningTool.tool): \(summary)"
            }
            if let task = runningTasks.first {
                if !task.currentCommand.isEmpty { return task.currentCommand }
                if let last = task.logs.last?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
                    return last
                }
            }
            return L10n.t("Agent 正在处理中...", "Agent is working...")
        }
        return session.preview
    }

    private func sessionRelativeTime(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return L10n.t("刚刚", "Just now") }
        if seconds < 3600 { return L10n.t("\(seconds / 60) 分钟前", "\(seconds / 60)m ago") }
        if seconds < 86_400 { return L10n.t("\(seconds / 3600) 小时前", "\(seconds / 3600)h ago") }
        return L10n.t("\(seconds / 86_400) 天前", "\(seconds / 86_400)d ago")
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
        panel.title = L10n.t("选择文件", "Select Files")
        panel.prompt = L10n.t("选取", "Choose")
        if panel.runModal() == .OK {
            state.addAttachedFiles(panel.urls)
        }
    }

    private func removeFile(_ url: URL) {
        state.removeAttachedFile(url)
    }

    private func submitInput() {
        let rawBody = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let missingSlashTokens = state.attachedSlashTokens
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !rawBody.contains($0) }
            .joined(separator: " ")
        let text = [missingSlashTokens, rawBody].filter { !$0.isEmpty }.joined(separator: " ")
        let files = state.attachedFiles
        guard !text.isEmpty || !files.isEmpty else { return }

        let modelId = selectedModel.id.isEmpty || selectedModel.id == "default" ? state.config.activeProviderId : selectedModel.id
        // Home / hub always starts a brand-new conversation; thread continues the current one.
        let fromHub = selectedTab == .chat || selectedTab == .system || state.chatPane == .hub

        inputText = ""
        state.clearAttachedFiles()
        state.attachedSlashTokens = []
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

                    Text(L10n.t("松开鼠标即可添加文件并进入对话", "Release to attach files and start chatting"))
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 4)
    }

    private var dragDropTitleText: String {
        if state.draggingFileNames.isEmpty {
            return L10n.t("拖入文件到输入框", "Drop files to attach")
        } else if state.draggingFileNames.count == 1 {
            return L10n.t("释放以添加 \(state.draggingFileNames[0])", "Release to attach \(state.draggingFileNames[0])")
        } else {
            return L10n.t("释放以添加 \(state.draggingFileNames[0]) 等 \(state.draggingFileNames.count) 个文件", "Release to attach \(state.draggingFileNames[0]) and \(state.draggingFileNames.count - 1) more")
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

            Text(L10n.t("工作中", "Working"))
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

/// Blue circular header button shown to the left of ExtensionCenterHeaderButton when an update is available.
private struct UpdateAvailableHeaderButton: View {
    let info: AppUpdateInfo
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.52, green: 0.72, blue: 1.0))
                    .frame(width: 15, height: 15)
                Image(systemName: "arrow.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.black)
            }
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.t(
            "发现新版本 v\(info.latestVersion)（当前 v\(info.currentVersion)），点击更新",
            "New version v\(info.latestVersion) available (current v\(info.currentVersion)) — click to update"
        ))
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
        preview.hasPrefix("执行失败") || preview.hasPrefix("Execution failed") || preview.contains("invalid_request")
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
                            Text(L10n.t("当前", "Current"))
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
                        .help(L10n.t("停止", "Stop"))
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
            Button(L10n.t("删除", "Delete"), role: .destructive, action: onDelete)
        }
    }
}
