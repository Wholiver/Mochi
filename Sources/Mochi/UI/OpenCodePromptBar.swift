import SwiftUI
import AppKit
import UniformTypeIdentifiers

private struct TrailingWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 160
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Composer tray — multi-line input with high-frequency micro-control strip, inline capsule attachments,
/// execution mode (Act vs Plan), thinking budget, workspace picker, and context popovers.
public struct OpenCodePromptBar: View {
    @Binding var text: String
    @Binding var attachedFiles: [URL]
    @Binding var selectedModel: PromptModelOption
    @Binding var isModelMenuOpen: Bool
    var availableModels: [PromptModelOption]
    var isFocused: FocusState<Bool>.Binding
    var isDropTargeted: Binding<Bool>
    var canSend: Bool
    var lineCount: Int
    var isInActiveThread: Bool = false
    var onAttach: () -> Void
    var onSend: () -> Void
    var onRemoveFile: ((URL) -> Void)? = nil
    var onSelectModel: ((PromptModelOption) -> Void)? = nil

    @ObservedObject private var state = AgentState.shared
    @State private var dynamicLineCount: Int = 1
    /// Pixel height from Beautiful UI–style scrollHeight probe (not discrete line multiples).
    @State private var editorContentHeight: CGFloat = 26
    @State private var editorWide: Bool = false
    @State private var trailingControlsWidth: CGFloat = 170
    @State private var isRefreshingModels: Bool = false
    @State private var modelRefreshFailed: Bool = false
    @State private var slashQuery: String? = nil
    @State private var slashSelectedIndex: Int = 0
    @State private var isSlashDismissed: Bool = false
    private let editorLineHeight: CGFloat = 20
    private let controlSize: CGFloat = 26

    private var isMultiLine: Bool {
        // Beautiful UI `wide`: soft-wrap/hard-break OR attachments move controls to their own row.
        // Also expand when content height already wrapped (avoids controls overlaying the draft).
        editorWide || editorContentHeight > editorLineHeight + 8 || !attachedFiles.isEmpty
    }

    private var editorHeight: CGFloat {
        if isMultiLine {
            let maxH = editorLineHeight * CGFloat(ComposerMetrics.maxLines)
            let content = min(maxH, max(editorLineHeight, editorContentHeight))
            return content + 4
        } else {
            return controlSize
        }
    }

    private var catalog: AgentSessionOptionCatalog? {
        state.currentSessionCatalog
    }

    private var agentModes: [AgentModeOption] {
        catalog?.modes ?? []
    }

    private var approvalModes: [AgentModeOption] {
        catalog?.approvalModes ?? []
    }

    private var showsExecutionMode: Bool {
        !agentModes.isEmpty
    }

    private var showsApprovalMode: Bool {
        !approvalModes.isEmpty
    }

    private var activeMode: AgentModeOption? {
        state.activeAgentMode
    }

    private var activeApprovalMode: AgentModeOption? {
        state.activeApprovalMode
    }

    private func approvalIcon(for approvalId: String?) -> String {
        switch approvalId?.lowercased() {
        case "bypasspermissions", "danger-full-access", "autoapprove", "yolo", "force", "yes-always", "never":
            return "exclamationmark.shield"
        case "read-only", "untrusted":
            return "lock.shield"
        case "workspace-write", "manual", "default":
            return "hand.raised"
        case "acceptedits", "auto_edit", "auto", "on-request":
            return "checkmark.shield"
        case "__cli_default__":
            return "gearshape"
        default:
            return "shield"
        }
    }

    private func modeIcon(for modeId: String?) -> String {
        switch modeId?.lowercased() {
        case "plan", "architect":
            return "list.bullet.clipboard"
        case "default", "build", "agent", "code":
            return "bolt.fill"
        case "ask":
            return "bubble.left.and.bubble.right"
        default:
            return "slider.horizontal.3"
        }
    }

    private var showsEffort: Bool {
        state.currentEffortOption != nil
    }

    /// New chats (hub / home / no active session / empty draft) can pick an agent; started threads lock it.
    private var canChangeAgent: Bool {
        guard isInActiveThread else { return true }
        guard let id = state.activeSessionId,
              let session = state.chatSessions.first(where: { $0.id == id }) else {
            return true
        }
        let hasProviderSession = !(session.providerSessionId?.isEmpty ?? true)
        let hasBoundProvider = !(session.providerId?.isEmpty ?? true)
        return session.messages.isEmpty && !hasProviderSession && !hasBoundProvider
    }

    /// New chats (hub / home / no active session / empty draft) can pick a workspace; started threads lock it.
    private var canChangeWorkspace: Bool {
        guard isInActiveThread else { return true }
        guard let id = state.activeSessionId,
              let session = state.chatSessions.first(where: { $0.id == id }) else {
            return true
        }
        let hasProviderSession = !(session.providerSessionId?.isEmpty ?? true)
        return session.messages.isEmpty && !hasProviderSession
    }

    private var currentWorkspacePath: String {
        if isInActiveThread,
           let id = state.activeSessionId,
           let session = state.chatSessions.first(where: { $0.id == id }),
           let cwd = session.cwd?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cwd.isEmpty {
            return cwd
        }
        return state.config.workspacePath
    }

    private var workspaceDisplayName: String {
        let name = (currentWorkspacePath as NSString).lastPathComponent
        return name.isEmpty ? L10n.t("主工作区", "Main Workspace") : name
    }

    private var selectableCatalogModels: [SessionCatalogModel] {
        let raw = (catalog?.models ?? []).filter { $0.id != "__cli_default__" && !$0.id.isEmpty }
        // Prefer default + shorter alias ids first for easier picking.
        return raw.sorted { a, b in
            if a.isDefault != b.isDefault { return a.isDefault && !b.isDefault }
            let aScore = modelSortScore(a.id)
            let bScore = modelSortScore(b.id)
            if aScore != bScore { return aScore < bScore }
            return a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
        }
    }

    private var showsAgentModelPicker: Bool {
        let hasInventory = !(catalog?.models ?? []).isEmpty
        let canLaunchModel = !(catalog?.modelLaunchFlag ?? "").isEmpty
        return hasInventory || canLaunchModel
    }

    private var effectiveSelectedModelId: String? {
        if let id = state.selectedAgentModelId, !id.isEmpty, id != "__cli_default__" {
            return id
        }
        return selectableCatalogModels.first(where: { $0.isDefault })?.id
            ?? selectableCatalogModels.first?.id
    }

    private func modelSortScore(_ id: String) -> Int {
        let lower = id.lowercased()
        // Prefer short aliases / current-gen names over dated long ids.
        if lower.contains("thinking") { return 2 }
        if lower.contains("20") && lower.count > 24 { return 3 }
        if lower.split(separator: "-").count <= 3 { return 0 }
        return 1
    }

    private var currentFastOption: SessionCatalogOption? {
        state.currentCatalogModel?.options.first(where: { $0.id == "fastMode" })
    }

    private var showsFastMode: Bool {
        currentFastOption != nil
    }

    private var thinkingBudgetLabel: String {
        if showsEffort {
            return state.effortDisplayLabel
        }
        switch state.thinkingEffort {
        case "none": return L10n.t("无思考", "No Thinking")
        case "low": return L10n.t("思考:低", "Think: Low")
        case "med": return L10n.t("思考:中", "Think: Med")
        case "high": return L10n.t("深度思考", "Deep Think")
        default: return L10n.t("思考:中", "Think: Med")
        }
    }

    private var selectedAgentModelLabel: String {
        guard let id = effectiveSelectedModelId else {
            return L10n.t("暂无模型", "No models")
        }
        if let model = selectableCatalogModels.first(where: { $0.id == id }) {
            return shortModelLabel(friendlyModelTitle(model))
        }
        return shortModelLabel(id)
    }

    private func shortModelLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return L10n.t("暂无模型", "No models") }
        if trimmed.count <= 22 { return trimmed }
        return String(trimmed.prefix(21)) + "…"
    }

    private func friendlyModelTitle(_ model: SessionCatalogModel) -> String {
        let raw = (model.label.isEmpty ? model.id : model.label).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return model.id }
        let lower = raw.lowercased()

        // Claude Code aliases / common ids
        if lower == "claude" { return L10n.t("Claude（默认）", "Claude (Default)") }
        if lower.contains("opus") && lower.contains("thinking") { return prettyClaude("Opus", raw, thinking: true) }
        if lower.contains("opus") { return prettyClaude("Opus", raw, thinking: false) }
        if lower.contains("sonnet") && lower.contains("thinking") { return prettyClaude("Sonnet", raw, thinking: true) }
        if lower.contains("sonnet") { return prettyClaude("Sonnet", raw, thinking: false) }
        if lower.contains("haiku") { return prettyClaude("Haiku", raw, thinking: false) }

        // OpenCode provider/model → keep trailing model name
        if lower.contains("/"), let last = raw.split(separator: "/").last {
            return String(last)
        }

        // Codex / GPT style
        if lower.hasPrefix("gpt-") {
            return raw.replacingOccurrences(of: "gpt-", with: "GPT-", options: .caseInsensitive)
        }

        return raw
    }

    private func prettyClaude(_ family: String, _ raw: String, thinking: Bool) -> String {
        let version: String
        if let match = raw.range(of: #"\d+(?:\.\d+)?"#, options: .regularExpression) {
            version = String(raw[match])
        } else {
            version = ""
        }
        var title = version.isEmpty ? family : "\(family) \(version)"
        if thinking { title += " Thinking" }
        return title
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            if isSlashMenuOpen {
                SlashCommandPopoverView(
                    agentDisplayName: activeSlashAgentDisplayName,
                    items: filteredSlashItems,
                    isLoading: state.isLoadingSlashCatalog,
                    trigger: isAtMenuTrigger ? "@" : "/",
                    query: cleanSlashQuery,
                    selectedIndex: $slashSelectedIndex,
                    onSelect: selectSlashItem,
                    onDismiss: { isSlashDismissed = true }
                )
                .fixedSize(horizontal: false, vertical: true)
                .offset(y: -slashPopoverBottomOffset)
                .zIndex(0)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            VStack(alignment: .leading, spacing: 6) {
                // Main Editor & Toolbar
                // Always bottom-align so 1→N grow expands upward without recentering jump.
                ZStack(alignment: .bottom) {
                    // Text Editor Area
                    VStack(alignment: .leading, spacing: 0) {
                        NotchMultilineEditor(
                            text: $text,
                            attachedFiles: $attachedFiles,
                            isFocused: isFocused,
                            placeholder: (activeMode?.id == "plan" || activeMode?.id == "read-only")
                                ? L10n.t("提出需求，让 Agent 推演只读规划…", "Describe your goal for a read-only plan…")
                                : L10n.t("说说要我帮你构建或修改什么…", "Ask me to build or edit something…"),
                            isSlashMenuOpen: isSlashMenuOpen,
                            onSubmit: onSend,
                        onLayoutChanged: { height, wide, count in
                            // Snap — Beautiful UI does not animate height (only border-radius).
                            let nextCount = max(1, min(ComposerMetrics.maxLines, count))
                            let nextHeight = max(editorLineHeight, min(editorLineHeight * CGFloat(ComposerMetrics.maxLines), height))
                            guard dynamicLineCount != nextCount
                                    || editorWide != wide
                                    || abs(editorContentHeight - nextHeight) > 0.5 else { return }
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                dynamicLineCount = nextCount
                                editorWide = wide
                                editorContentHeight = nextHeight
                            }
                        },
                            onAttachFile: onAttach,
                            onSlashQueryChanged: handleSlashQueryChanged,
                            onSlashKey: handleSlashKey
                        )
                        .frame(height: editorHeight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // Narrow: share row with side controls. Wide: full-width above controls (Beautiful UI grid).
                        .padding(.leading, isMultiLine ? 2 : (controlSize + 8))
                        .padding(.trailing, isMultiLine ? 2 : (trailingControlsWidth + 8))
                        .padding(.top, 0)

                        if isMultiLine {
                            Spacer()
                                .frame(height: controlSize + 8)
                        }
                    }

                    // Bottom Controls Toolbar
                    HStack(alignment: .center, spacing: 6) {
                        attachButton

                        Spacer(minLength: 8)
                            .allowsHitTesting(false)

                        rightControls
                    }
                    .frame(height: controlSize)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    Color(red: 0.12, green: 0.12, blue: 0.13),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
            }
            .zIndex(1)
            .overlay(alignment: .bottomTrailing) {
                if isModelMenuOpen && canChangeAgent {
                    modelListMenu
                        .padding(.trailing, 36)
                        .offset(y: -44)
                } else if state.isOptionsMenuOpen {
                    runOptionsMenu
                        .padding(.trailing, 96)
                        .offset(y: -44)
                }
            }
        }
        .onChange(of: canChangeAgent) { allowed in
            if !allowed && isModelMenuOpen {
                isModelMenuOpen = false
            }
        }
        .onChange(of: activeSlashAgentId) { newAgent in
            Task {
                await AgentClient.shared.fetchSlashCatalog(agentId: newAgent, cwd: currentWorkspacePath)
            }
        }
        .onChange(of: currentWorkspacePath) { newCwd in
            Task {
                await AgentClient.shared.fetchSlashCatalog(agentId: activeSlashAgentId, cwd: newCwd)
            }
        }
        .task {
            await AgentClient.shared.fetchSlashCatalog(agentId: activeSlashAgentId, cwd: currentWorkspacePath)
        }
        .onChange(of: isSlashMenuOpen) { open in
            if state.isSlashMenuOpen != open {
                state.isSlashMenuOpen = open
            }
        }
        .onDisappear {
            if state.isSlashMenuOpen {
                state.isSlashMenuOpen = false
            }
        }
        // Do not animate lineCount/isMultiLine height — that fights autosize and makes Enter jump.
        .animation(.easeOut(duration: 0.14), value: attachedFiles.count)
        .animation(.easeOut(duration: 0.14), value: state.attachedSlashTokens.count)
        .onDrop(of: [.fileURL], isTargeted: isDropTargeted) { handleDrop($0) }
        .onPreferenceChange(TrailingWidthKey.self) { newWidth in
            if newWidth > 40 && abs(trailingControlsWidth - newWidth) > 1 {
                trailingControlsWidth = newWidth
            }
        }
    }

    // MARK: - Slash Command / Skill / Plugin / MCP Popover

    private var activeSlashAgentId: String {
        if isInActiveThread,
           let id = state.activeSessionId,
           let session = state.chatSessions.first(where: { $0.id == id }),
           let pid = session.providerId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !pid.isEmpty {
            return AppConfig.normalizeProviderId(pid)
        }
        return state.effectiveProviderId
    }

    private var activeSlashAgentDisplayName: String {
        let target = activeSlashAgentId
        if let agent = state.discoveredAgents.first(where: { $0.id == target }) {
            return agent.name
        }
        return selectedModel.name
    }

    private var isSlashMenuOpen: Bool {
        slashQuery != nil && !isSlashDismissed && !isModelMenuOpen && !state.isOptionsMenuOpen && !filteredSlashItems.isEmpty
    }

    private var slashPopoverBottomOffset: CGFloat {
        let contentHeight = isMultiLine ? (editorHeight + controlSize + 8) : controlSize
        return contentHeight + 14 - 18
    }

    private var isAtMenuTrigger: Bool {
        (slashQuery ?? "").hasPrefix("@")
    }

    private var cleanSlashQuery: String {
        let raw = slashQuery ?? ""
        if raw.hasPrefix("/") || raw.hasPrefix("@") {
            return String(raw.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredSlashItems: [SlashCatalogItem] {
        let q = cleanSlashQuery.lowercased()
        let items = state.slashCatalogItems.filter { item in
            if isAtMenuTrigger {
                return item.category == .plugin || item.category == .mcp
            }
            return item.category == .skill || item.category == .command
        }
        guard !q.isEmpty else { return items }
        return items.filter {
            $0.name.lowercased().contains(q)
                || $0.description.lowercased().contains(q)
                || $0.insertText.lowercased().contains(q)
        }
    }

    private func handleSlashQueryChanged(_ query: String?) {
        if slashQuery != query {
            slashQuery = query
            slashSelectedIndex = 0
            isSlashDismissed = false
        }
        if query == nil {
            isSlashDismissed = false
        }
    }

    private func handleSlashKey(_ key: String) {
        let items = filteredSlashItems
        switch key {
        case "up":
            guard !items.isEmpty else { return }
            slashSelectedIndex = (slashSelectedIndex - 1 + items.count) % items.count
        case "down":
            guard !items.isEmpty else { return }
            slashSelectedIndex = (slashSelectedIndex + 1) % items.count
        case "enter", "tab":
            guard items.indices.contains(slashSelectedIndex) else { return }
            selectSlashItem(items[slashSelectedIndex])
        case "escape":
            isSlashDismissed = true
        default:
            break
        }
    }

    private func selectSlashItem(_ item: SlashCatalogItem) {
        let payload: [String: String] = [
            "category": item.category.rawValue,
            "name": item.name,
            "insertText": item.insertText
        ]
        NotificationCenter.default.post(name: NSNotification.Name("NotchAcceptSlashItem"), object: payload)
        isSlashDismissed = true
        slashQuery = nil
    }

    private static let fullAccessAccentColor = Color(red: 0.96, green: 0.56, blue: 0.24)

    // MARK: - Consolidated Run Options Pill & Popover
    private var runOptionsButton: some View {
        Button {
            isModelMenuOpen = false
            state.isOptionsMenuOpen.toggle()
            if !state.isOptionsMenuOpen {
                state.closeModelSubmenu()
            } else {
                Task { await refreshAgentModelsIfNeeded(force: true) }
            }
        } label: {
            HStack(spacing: 4) {
                if showsExecutionMode {
                    Image(systemName: modeIcon(for: activeMode?.id))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))

                    Text(activeMode?.displayLabel ?? L10n.t("默认", "Default"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(1)
                }

                if showsExecutionMode && showsApprovalMode {
                    Text("·")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.35))
                }

                if showsApprovalMode {
                    let isFull = activeApprovalMode?.isFullAccess == true
                    Image(systemName: approvalIcon(for: activeApprovalMode?.id))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isFull ? Self.fullAccessAccentColor : Color.white.opacity(0.65))

                    Text(activeApprovalMode?.compactLabel ?? L10n.t("权限", "Permissions"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isFull ? Self.fullAccessAccentColor : Color.white.opacity(0.75))
                        .lineLimit(1)
                }

                if !showsExecutionMode && !showsApprovalMode {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))

                    Text(L10n.t("选项", "Options"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(1)
                }

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.4))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                Color.white.opacity(state.isOptionsMenuOpen ? 0.14 : 0.08),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(L10n.t("运行选项：模式、权限、工作区与模型", "Run options: mode, permissions, workspace & model"))
    }

    private var runOptionsMenu: some View {
        VStack(alignment: .leading, spacing: 1) {
            if showsExecutionMode {
                rightSubmenuTriggerRow(
                    title: L10n.t("模式", "Mode"),
                    icon: modeIcon(for: activeMode?.id),
                    badge: activeMode?.displayLabel ?? L10n.t("默认", "Default"),
                    submenu: .mode
                )
            }

            if showsApprovalMode {
                let isFull = activeApprovalMode?.isFullAccess == true
                rightSubmenuTriggerRow(
                    title: L10n.t("权限", "Permissions"),
                    icon: approvalIcon(for: activeApprovalMode?.id),
                    badge: activeApprovalMode?.compactLabel ?? L10n.t("默认", "Default"),
                    accentColor: isFull ? Self.fullAccessAccentColor : nil,
                    submenu: .approval
                )
            }

            if showsExecutionMode || showsApprovalMode {
                menuDivider
            }
            workspaceMenuRow

            if showsAgentModelPicker || showsFastMode {
                menuDivider

                if showsAgentModelPicker {
                    agentModelPickerSection
                }

                if showsFastMode {
                    let isFastOn = state.explicitSessionOptions["fastMode"] == "true"
                    menuToggleRow(
                        title: L10n.t("Fast 模式", "Fast Mode"),
                        icon: "hare.fill",
                        badge: isFastOn ? L10n.t("开启", "On") : L10n.t("关闭", "Off"),
                        isSelected: isFastOn
                    ) {
                        state.setExplicitOption(id: "fastMode", value: isFastOn ? "false" : "true")
                    }
                }
            }
        }
        .padding(5)
        .frame(minWidth: 226, maxWidth: 280)
        .background(Color(red: 0.08, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 16, y: 6)
    }

    private func rightSubmenuTriggerRow(
        title: String,
        icon: String,
        badge: String,
        accentColor: Color? = nil,
        submenu: AgentState.OptionsRightSubmenu
    ) -> some View {
        let isOpen = state.activeRightSubmenu == submenu
        return Button {
            state.setRightRowHovered(submenu, hovered: true)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(accentColor ?? Color.white.opacity(0.65))
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                menuBadge(badge, tint: accentColor)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            Color.white.opacity(isOpen ? 0.1 : 0.0),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            state.setRightRowHovered(submenu, hovered: hovering)
        }
    }

    private var agentModelPickerSection: some View {
        Button {
            state.setModelRowHovered(true)
            if selectableCatalogModels.isEmpty {
                let shouldForce = state.currentDiscoveredAgent != nil
                Task { await refreshAgentModelsIfNeeded(force: shouldForce) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .frame(width: 14)
                Text(L10n.t("模型", "Model"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                menuBadge(selectedAgentModelLabel)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            Color.white.opacity(state.isModelSubmenuOpen ? 0.1 : 0.0),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            state.setModelRowHovered(hovering)
        }
    }

    @MainActor
    private func refreshAgentModelsIfNeeded(force: Bool) async {
        if !force && !selectableCatalogModels.isEmpty { return }
        guard !isRefreshingModels else { return }
        isRefreshingModels = true
        modelRefreshFailed = false
        defer { isRefreshingModels = false }

        var agents = await AgentClient.shared.refreshDiscoveredAgents(force: force)
        if agents == nil {
            _ = await AgentProcessManager.shared.ensureReady(timeoutSeconds: 4.0)
            agents = await AgentClient.shared.refreshDiscoveredAgents(force: force)
        }
        modelRefreshFailed = (agents == nil)
    }

    @ViewBuilder
    private var agentModelListRows: some View {
        let models = selectableCatalogModels

        if models.isEmpty {
            Text(isRefreshingModels
                 ? L10n.t("正在从 Agent 拉取模型列表…", "Fetching model list from Agent…")
                 : (modelRefreshFailed
                    ? L10n.t("无法连接到 Agent 网关，请点击右上角刷新重试", "Cannot connect to Agent gateway. Click refresh to retry")
                    : L10n.t("当前 Agent 暂无可用模型列表", "No models available for current Agent")))
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.4))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
        } else {
            ForEach(models) { model in
                let selected = effectiveSelectedModelId == model.id
                modelChoiceRow(
                    title: friendlyModelTitle(model),
                    subtitle: model.id == friendlyModelTitle(model) ? nil : model.id,
                    isSelected: selected
                ) {
                    state.setExplicitAgentModel(model.id)
                    Task { await pushMidSessionModel(model.id) }
                    state.closeModelSubmenu()
                    state.isOptionsMenuOpen = false
                }
            }
        }
    }

    public var agentModelSubmenuContent: some View {
        let models = selectableCatalogModels
        let needsScroll = models.count > 4
        let listHeight: CGFloat = 148

        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(L10n.t("选择模型", "Select Model"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.leading, 10)
                    .padding(.vertical, 7)
                Spacer(minLength: 8)

                if isRefreshingModels {
                    ProgressView()
                        .controlSize(.mini)
                        .padding(.trailing, 10)
                } else {
                    Button {
                        Task { await refreshAgentModelsIfNeeded(force: true) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .semibold))
                            Text(models.isEmpty ? L10n.t("刷新", "Refresh") : L10n.t("\(models.count) 个可选", "\(models.count) available"))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 8)
                    .help(L10n.t("重新从 Agent 拉取模型列表", "Refresh model list from Agent"))
                }
            }

            menuDivider

            if needsScroll {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 1) {
                        agentModelListRows
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 236, height: listHeight, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    agentModelListRows
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(4)
        .frame(width: 244, alignment: .leading)
        .frame(maxHeight: 232)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
        .onHover { hovering in
            state.setModelSubmenuHovered(hovering)
        }
        .onAppear {
            if selectableCatalogModels.isEmpty {
                let shouldForce = state.currentDiscoveredAgent != nil
                Task { await refreshAgentModelsIfNeeded(force: shouldForce) }
            }
        }
    }

    private func modelChoiceRow(
        title: String,
        subtitle: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.35))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            isSelected ? Color.white.opacity(0.1) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private var menuDivider: some View {
        Divider()
            .background(Color.white.opacity(0.1))
            .padding(.vertical, 2)
    }

    private func menuBadge(_ text: String, tint: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint ?? Color.white.opacity(0.45))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background((tint ?? Color.white).opacity(tint == nil ? 0.06 : 0.12))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    private var workspaceMenuRow: some View {
        let locked = !canChangeWorkspace
        return Button {
            guard !locked else { return }
            chooseWorkspaceFolder()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white)
                    .frame(width: 14)
                Text(workspaceDisplayName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.35))
                } else {
                    menuBadge(L10n.t("切换", "Switch"))
                }
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!locked)
        .help(locked
            ? L10n.t("当前对话已锁定工作区：\(currentWorkspacePath)", "Workspace locked for this chat: \(currentWorkspacePath)")
            : L10n.t("选择工作区：\(currentWorkspacePath)", "Select workspace: \(currentWorkspacePath)"))
        .background(
            Color.white.opacity(0.1),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private func chooseWorkspaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.t("选择工作区", "Select Workspace")
        panel.message = L10n.t("新对话将在所选目录下运行", "New chats will run in the selected directory")
        let current = currentWorkspacePath
        if !current.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: current, isDirectory: true)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        state.setWorkspacePath(url.path)
        withAnimation(.easeOut(duration: 0.1)) {
            state.isOptionsMenuOpen = false
            state.closeModelSubmenu()
        }
    }

    private func menuToggleRow(
        title: String,
        icon: String,
        badge: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.12)) {
                action()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.6))
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let badge {
                    menuBadge(badge)
                }
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            isSelected ? Color.white.opacity(0.1) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private var rightControls: some View {
        HStack(alignment: .center, spacing: 6) {
            runOptionsButton
            modelListButton

            if state.isThinking {
                stopButton
            }

            sendButton
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: TrailingWidthKey.self, value: geo.size.width)
            }
        )
    }

    private var stopButton: some View {
        Button {
            AgentClient.shared.cancelTask(sessionId: AgentState.shared.activeSessionId)
        } label: {
            Image(systemName: "stop.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: controlSize, height: controlSize)
                .background(Color.red.opacity(0.85), in: Circle())
        }
        .buttonStyle(.plain)
        .help(L10n.t("中断当前 Agent 任务", "Stop current Agent task"))
    }

    private var attachButton: some View {
        Button(action: onAttach) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(width: controlSize, height: controlSize)
                .background(Color.white.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(L10n.t("添加附件", "Attach file"))
    }

    private var sendButton: some View {
        Button(action: onSend) {
            Image(systemName: "arrow.up")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(canSend ? .black : Color.white.opacity(0.28))
                .frame(width: controlSize, height: controlSize)
                .background(
                    canSend ? Color.white : Color.white.opacity(0.1),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .help(L10n.t("发送 · ⌘↩", "Send · ⌘↩"))
    }

    private var modelListButton: some View {
        let locked = !canChangeAgent
        return Button {
            guard !locked else { return }
            withAnimation(.easeOut(duration: 0.12)) {
                state.isOptionsMenuOpen = false
                state.closeModelSubmenu()
                isModelMenuOpen.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedModel.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(locked ? 0.55 : 0.75))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 130)
                Image(systemName: locked ? "lock.fill" : "chevron.up.chevron.down")
                    .font(.system(size: locked ? 9 : 8, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(locked ? 0.35 : 0.4))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                Color.white.opacity((!locked && isModelMenuOpen) ? 0.14 : (locked ? 0.06 : 0.08)),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(locked
            ? L10n.t("当前对话已绑定 Agent（\(selectedModel.name)），如需切换请发起新对话", "Agent bound to this chat (\(selectedModel.name)). Start a new chat to switch")
            : L10n.t("切换 Agent", "Switch Agent"))
    }

    private var modelListMenu: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(availableModels) { model in
                Button {
                    selectedModel = model
                    onSelectModel?(model)
                    withAnimation(.easeOut(duration: 0.1)) {
                        isModelMenuOpen = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(model.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(model.tag)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.45))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        if selectedModel.id == model.id {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(
                    selectedModel.id == model.id ? Color.white.opacity(0.1) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            }
        }
        .padding(4)
        .frame(minWidth: 200, maxWidth: 260)
        .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var found = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            found = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    let standardized = url.standardizedFileURL
                    if !attachedFiles.contains(where: { $0.standardizedFileURL == standardized }) {
                        attachedFiles.append(standardized)
                    }
                }
            }
        }
        return found
    }

    private func pushMidSessionModel(_ modelId: String?) async {
        let payload: [String: Any] = ["model": modelId ?? "__cli_default__"]
        _ = await AgentClient.shared.applySessionOptions(payload)
    }

    private func pushMidSessionEffort() async {
        guard let option = state.currentEffortOption,
              let value = state.explicitSessionOptions[option.id] else { return }
        _ = await AgentClient.shared.applySessionOptions([
            "options": [option.id: value]
        ])
    }
}

// MARK: - Line counting & Metrics
public enum ComposerMetrics {
    public static let maxLines = 6
    public static let lineHeight: CGFloat = 18
    /// Base expanded height for home / files / settings tab.
    public static let stableOpenHeight: CGFloat = 340
    /// Default expanded height for the conversation thread area.
    /// Drag-resize may only grow above this floor — not shrink below it.
    public static let conversationDefaultHeight: CGFloat = 580
    public static let baseOpenHeight: CGFloat = stableOpenHeight
    public static let conversationOpenHeight: CGFloat = conversationDefaultHeight
    public static let tasksOpenHeight: CGFloat = conversationDefaultHeight
    public static let bodyContentHeight: CGFloat = 220
    public static let attachmentRowExtra: CGFloat = 0

    public static func visibleLineCount(for text: String) -> Int {
        if text.isEmpty { return 1 }
        let hard = text.components(separatedBy: "\n").count
        return min(maxLines, max(1, hard))
    }

    public static func composerExtra(text: String, hasAttachments: Bool = false, lineCount: Int = 1) -> CGFloat {
        return 0
    }

    public static func openHeight(text: String = "", hasAttachments: Bool = false, isConversation: Bool = false, lineCount: Int = 1) -> CGFloat {
        return isConversation ? conversationDefaultHeight : stableOpenHeight
    }
}

/// Shared floating right-side submenu panel for agent modes and permission levels (matches Codex / Claude / OpenCode permission popovers).
struct AgentOptionSubmenuPanel: View {
    let options: [AgentModeOption]
    let selectedId: String?
    let iconForId: (String) -> String
    var notifyRightSubmenuHover: Bool = true
    var panelWidth: CGFloat = 290
    let onSelect: (AgentModeOption) -> Void

    @ObservedObject private var state = AgentState.shared

    private static let fullAccessAccent = Color(red: 0.96, green: 0.56, blue: 0.24)

    var body: some View {
        let needsScroll = options.count > 5
        let listHeight: CGFloat = 228

        VStack(alignment: .leading, spacing: 2) {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: true) {
                    optionRows
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: panelWidth - 10, height: listHeight, alignment: .topLeading)
            } else {
                optionRows
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(5)
        .frame(width: panelWidth, alignment: .leading)
        .frame(maxHeight: 288)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(red: 0.08, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 16, y: 6)
        .onHover { hovering in
            if notifyRightSubmenuHover {
                state.setRightSubmenuHovered(hovering)
            }
        }
    }

    private var optionRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(options) { option in
                let isSelected = selectedId == option.id
                let isFull = option.isFullAccess
                let tint: Color = isFull ? Self.fullAccessAccent : .white
                let displayTitle = option.isDefault && option.id != "__cli_default__"
                    ? L10n.t("\(option.displayLabel) (默认)", "\(option.displayLabel) (Default)")
                    : option.displayLabel
                Button {
                    onSelect(option)
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: iconForId(option.id))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isFull ? Self.fullAccessAccent : Color.white.opacity(isSelected ? 0.9 : 0.6))
                            .frame(width: 16, height: 16)
                            .padding(.top, 1)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayTitle)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isFull ? Self.fullAccessAccent : .white)
                                .lineLimit(1)

                            if let desc = option.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(isFull ? Self.fullAccessAccent.opacity(0.78) : Color.white.opacity(0.45))
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Spacer(minLength: 6)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(tint)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(
                    isSelected
                        ? (isFull ? Self.fullAccessAccent.opacity(0.12) : Color.white.opacity(0.1))
                        : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            }
        }
    }
}

public struct AgentModeSubmenuView: View {
    @ObservedObject private var state = AgentState.shared

    public var body: some View {
        AgentOptionSubmenuPanel(
            options: state.currentAgentModes,
            selectedId: state.activeAgentMode?.id,
            iconForId: { id in
                switch id.lowercased() {
                case "plan", "architect": return "list.bullet.clipboard"
                case "default", "build", "agent", "code": return "bolt.fill"
                case "ask": return "bubble.left.and.bubble.right"
                default: return "slider.horizontal.3"
                }
            }
        ) { mode in
            state.setExplicitAgentMode(mode.id)
            state.closeModelSubmenu()
            state.isOptionsMenuOpen = false
            Task {
                _ = await AgentClient.shared.applySessionOptions(["mode": mode.id])
            }
        }
    }
}

public struct AgentApprovalSubmenuView: View {
    @ObservedObject private var state = AgentState.shared

    public var body: some View {
        AgentOptionSubmenuPanel(
            options: state.currentApprovalModes,
            selectedId: state.activeApprovalMode?.id,
            iconForId: { id in
                switch id.lowercased() {
                case "bypasspermissions", "danger-full-access", "autoapprove", "yolo", "force", "yes-always", "never":
                    return "exclamationmark.shield"
                case "read-only", "untrusted":
                    return "lock.shield"
                case "workspace-write", "manual", "default":
                    return "hand.raised"
                case "acceptedits", "auto_edit", "auto", "on-request":
                    return "checkmark.shield"
                case "__cli_default__":
                    return "gearshape"
                default:
                    return "shield"
                }
            }
        ) { approval in
            state.setExplicitApprovalMode(approval.id)
            state.closeModelSubmenu()
            state.isOptionsMenuOpen = false
            Task {
                _ = await AgentClient.shared.applySessionOptions(["approvalMode": approval.id])
            }
        }
    }
}

/// Floating right-side model submenu rendered outside the notch clipShape so it never shifts runOptionsMenu.
public struct AgentModelSubmenuView: View {
    @ObservedObject private var state = AgentState.shared
    @State private var isRefreshingModels: Bool = false
    @State private var modelRefreshFailed: Bool = false

    private var catalog: AgentSessionOptionCatalog? {
        state.currentSessionCatalog
    }

    private var selectableCatalogModels: [SessionCatalogModel] {
        let raw = (catalog?.models ?? []).filter { $0.id != "__cli_default__" && !$0.id.isEmpty }
        return raw.sorted { a, b in
            if a.isDefault != b.isDefault { return a.isDefault && !b.isDefault }
            let aScore = modelSortScore(a.id)
            let bScore = modelSortScore(b.id)
            if aScore != bScore { return aScore < bScore }
            return a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
        }
    }

    private func modelSortScore(_ id: String) -> Int {
        let lower = id.lowercased()
        if lower.contains("thinking") { return 2 }
        if lower.contains("20") && lower.count > 24 { return 3 }
        if lower.split(separator: "-").count <= 3 { return 0 }
        return 1
    }

    private var effectiveSelectedModelId: String? {
        if let id = state.selectedAgentModelId, !id.isEmpty, id != "__cli_default__" {
            return id
        }
        return selectableCatalogModels.first(where: { $0.isDefault })?.id
            ?? selectableCatalogModels.first?.id
    }

    private func friendlyModelTitle(_ model: SessionCatalogModel) -> String {
        let base = model.label.isEmpty ? model.id : model.label
        return model.isDefault ? L10n.t("\(base) (默认)", "\(base) (Default)") : base
    }

    @MainActor
    private func refreshAgentModels(force: Bool) async {
        guard !isRefreshingModels else { return }
        isRefreshingModels = true
        modelRefreshFailed = false
        defer { isRefreshingModels = false }

        var agents = await AgentClient.shared.refreshDiscoveredAgents(force: force)
        if agents == nil {
            _ = await AgentProcessManager.shared.ensureReady(timeoutSeconds: 4.0)
            agents = await AgentClient.shared.refreshDiscoveredAgents(force: force)
        }
        modelRefreshFailed = (agents == nil)
    }

    private func pushMidSessionModel(_ modelId: String?) async {
        _ = await AgentClient.shared.applySessionOptions([
            "model": modelId ?? "__cli_default__"
        ])
    }

    public var body: some View {
        let models = selectableCatalogModels
        let needsScroll = models.count > 4
        let listHeight: CGFloat = 148

        return VStack(alignment: .leading, spacing: 1) {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 1) {
                        rows(models)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 238, height: listHeight, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    rows(models)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(5)
        .frame(width: 248, alignment: .leading)
        .frame(maxHeight: 236)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(red: 0.08, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 16, y: 6)
        .onAppear {
            Task { await refreshAgentModels(force: selectableCatalogModels.isEmpty) }
        }
    }

    private func modelHasEffortOption(_ model: SessionCatalogModel?) -> Bool {
        guard let opt = model?.options.first(where: { $0.id == "effort" || $0.id == "thinking" }) else {
            return false
        }
        return !opt.choices.isEmpty
    }

    @ViewBuilder
    private func rows(_ models: [SessionCatalogModel]) -> some View {
        if models.isEmpty {
            Text(isRefreshingModels
                 ? L10n.t("正在从 Agent 拉取模型列表…", "Fetching model list from Agent…")
                 : (modelRefreshFailed
                    ? L10n.t("无法连接到 Agent 网关，请点击右上角刷新重试", "Cannot connect to Agent gateway. Click refresh to retry")
                    : L10n.t("当前 Agent 暂无可用模型列表", "No models available for current Agent")))
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.4))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
        } else {
            ForEach(models) { model in
                let selected = effectiveSelectedModelId == model.id
                let hasEffort = modelHasEffortOption(model)
                row(
                    title: friendlyModelTitle(model),
                    subtitle: model.id == friendlyModelTitle(model) ? nil : model.id,
                    isSelected: selected,
                    isInspected: state.inspectedSubmenuModelId == model.id && hasEffort,
                    hasEffortSubmenu: hasEffort
                ) {
                    state.setExplicitAgentModel(model.id)
                    Task { await pushMidSessionModel(model.id) }
                    state.closeModelSubmenu()
                    state.isOptionsMenuOpen = false
                }
                .onHover { hovering in
                    if hovering {
                        state.inspectedSubmenuModelId = model.id
                    }
                }
            }
        }
    }

    private func row(
        title: String,
        subtitle: String?,
        isSelected: Bool,
        isInspected: Bool,
        hasEffortSubmenu: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.35))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                }
                if hasEffortSubmenu {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(isInspected ? 0.75 : 0.3))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            isSelected ? Color.white.opacity(0.1) : (isInspected ? Color.white.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }
}

/// Floating right-side thinking-level slider popup driven exclusively by the hovered/selected model's agent catalog option.
public struct AgentEffortSubmenuView: View {
    @ObservedObject private var state = AgentState.shared
    @State private var dragIndex: Int? = nil
    @State private var maxShimmerPhase: CGFloat = -0.6

    private static let maxEffortGradientColors: [Color] = [
        Color(red: 0.96, green: 0.38, blue: 0.36), // red-coral
        Color(red: 0.98, green: 0.68, blue: 0.26), // amber-gold
        Color(red: 0.36, green: 0.84, blue: 0.54), // emerald
        Color(red: 0.30, green: 0.78, blue: 0.98), // cyan
        Color(red: 0.66, green: 0.46, blue: 0.98)  // violet
    ]

    private var option: SessionCatalogOption? {
        state.inspectedEffortOption
    }

    private var targetModel: SessionCatalogModel? {
        state.inspectedEffortModel
    }

    private func currentChoiceIndex(in option: SessionCatalogOption) -> Int {
        if let dragIndex, dragIndex >= 0, dragIndex < option.choices.count {
            return dragIndex
        }
        let targetId = state.inspectedSubmenuModelId
        let isSameModel = (targetId == state.selectedAgentModelId)
        let explicitValue = isSameModel ? state.explicitSessionOptions[option.id] : nil
        let effective = explicitValue ?? option.defaultValue ?? option.choices.first?.value
        if let effective,
           let idx = option.choices.firstIndex(where: { $0.value == effective }) {
            return idx
        }
        return 0
    }

    private func isUsingExplicitOverride(for option: SessionCatalogOption) -> Bool {
        state.inspectedSubmenuModelId == state.selectedAgentModelId
            && state.explicitSessionOptions[option.id] != nil
    }

    private func commitChoice(index: Int, option: SessionCatalogOption, pushToGateway: Bool) {
        guard index >= 0, index < option.choices.count else { return }
        let choice = option.choices[index]
        let targetModelId = state.inspectedSubmenuModelId

        if targetModelId != state.selectedAgentModelId {
            state.setExplicitAgentModel(targetModelId)
        }
        state.setExplicitOption(id: option.id, value: choice.value)

        guard pushToGateway else { return }
        Task {
            var payload: [String: Any] = ["options": [option.id: choice.value]]
            if let modelId = targetModelId, !modelId.isEmpty {
                payload["model"] = modelId
            }
            _ = await AgentClient.shared.applySessionOptions(payload)
        }
    }

    private func compactTickLabel(_ label: String) -> String {
        switch label.lowercased() {
        case "extra high": return "XHigh"
        case "medium": return "Med"
        default: return label
        }
    }

    public var body: some View {
        if let option, !option.choices.isEmpty {
            let choices = option.choices
            let activeIdx = currentChoiceIndex(in: option)
            let activeChoice = choices[activeIdx]
            let isMaxLevel = choices.count >= 2 && activeIdx == choices.count - 1

            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("思考等级", "Thinking Level"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)

                if choices.count >= 2 {
                    VStack(spacing: 8) {
                        bigSegmentedSlider(choices: choices, activeIdx: activeIdx, isMaxLevel: isMaxLevel, option: option)

                        HStack(spacing: 3) {
                            ForEach(Array(choices.enumerated()), id: \.element.id) { idx, choice in
                                let isCurrent = idx == activeIdx
                                let isCurrentMax = isCurrent && isMaxLevel
                                Button {
                                    dragIndex = nil
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                        commitChoice(index: idx, option: option, pushToGateway: true)
                                    }
                                } label: {
                                    Text(compactTickLabel(choice.label))
                                        .font(.system(size: 10, weight: isCurrent ? .semibold : .medium))
                                        .foregroundStyle(
                                            isCurrentMax
                                                ? AnyShapeStyle(LinearGradient(colors: Self.maxEffortGradientColors, startPoint: .leading, endPoint: .trailing))
                                                : AnyShapeStyle(isCurrent ? Color.white : Color.white.opacity(0.42))
                                        )
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3.5)
                                        .background(
                                            isCurrent ? Color.white.opacity(0.11) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    Text(activeChoice.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(width: 240, alignment: .leading)
            .background(Color(red: 0.08, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 16, y: 6)
            .onAppear {
                updateMaxShimmer(isMaxLevel)
            }
            .onChange(of: isMaxLevel) { maxOn in
                updateMaxShimmer(maxOn)
            }
        }
    }

    private func updateMaxShimmer(_ isMax: Bool) {
        if isMax {
            maxShimmerPhase = -0.6
            withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) {
                maxShimmerPhase = 1.6
            }
        } else {
            withAnimation(.easeOut(duration: 0.15)) {
                maxShimmerPhase = -0.6
            }
        }
    }

    @ViewBuilder
    private func bigSegmentedSlider(
        choices: [SessionOptionChoice],
        activeIdx: Int,
        isMaxLevel: Bool,
        option: SessionCatalogOption
    ) -> some View {
        let count = choices.count
        GeometryReader { geo in
            let trackWidth = max(1, geo.size.width)
            let thumbSize: CGFloat = 18
            let inset: CGFloat = 4
            let usableWidth = max(1, trackWidth - thumbSize - inset * 2)
            let fraction = count > 1 ? CGFloat(activeIdx) / CGFloat(count - 1) : 0
            let thumbOffsetX = inset + usableWidth * fraction
            let fillWidth = max(thumbSize + inset * 2, thumbOffsetX + thumbSize + inset)

            ZStack(alignment: .leading) {
                // Outer matte track matching main UI pill surfaces
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    )

                // Active progress fill (subtle ultrathink rainbow shimmer inside track when at max level)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isMaxLevel
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: Self.maxEffortGradientColors.map { $0.opacity(0.42) },
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            : AnyShapeStyle(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.12), Color.white.opacity(0.22)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    )
                    .overlay {
                        if isMaxLevel {
                            LinearGradient(
                                colors: [.clear, .white.opacity(0.35), .clear],
                                startPoint: UnitPoint(x: maxShimmerPhase - 0.35, y: 0.5),
                                endPoint: UnitPoint(x: maxShimmerPhase + 0.35, y: 0.5)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                    .frame(width: fillWidth)

                // Step tick dots
                ForEach(0..<count, id: \.self) { idx in
                    let stepFraction = count > 1 ? CGFloat(idx) / CGFloat(count - 1) : 0
                    let dotX = inset + thumbSize / 2 + usableWidth * stepFraction
                    Circle()
                        .fill(idx <= activeIdx ? Color.white.opacity(0.5) : Color.white.opacity(0.2))
                        .frame(width: 3.5, height: 3.5)
                        .position(x: dotX, y: geo.size.height / 2)
                }

                // Tactile thumb
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .overlay(
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(Color.black.opacity(0.25))
                            .frame(width: 1.5, height: 8)
                    )
                    .offset(x: thumbOffsetX)
            }
            .animation(.spring(response: 0.22, dampingFraction: 0.85), value: activeIdx)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        let clampedX = max(inset + thumbSize / 2, min(trackWidth - inset - thumbSize / 2, value.location.x))
                        let ratio = (clampedX - inset - thumbSize / 2) / usableWidth
                        let snapped = max(0, min(count - 1, Int((ratio * CGFloat(count - 1)).rounded())))
                        if dragIndex != snapped {
                            dragIndex = snapped
                        }
                    }
                    .onEnded { value in
                        let clampedX = max(inset + thumbSize / 2, min(trackWidth - inset - thumbSize / 2, value.location.x))
                        let ratio = (clampedX - inset - thumbSize / 2) / usableWidth
                        let snapped = max(0, min(count - 1, Int((ratio * CGFloat(count - 1)).rounded())))
                        dragIndex = nil
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                            commitChoice(index: snapped, option: option, pushToGateway: true)
                        }
                    }
            )
        }
        .frame(height: 26)
    }
}
