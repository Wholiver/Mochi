import SwiftUI

/// Compact, pitch-black native User Center proportioned to the 26pt/11pt capsule scale.
struct UserCenterView: View {
    /// Fixed config-row height (matches AnchoredSelectCapsule 28 + vertical rhythm).
    private static let configRowHeight: CGFloat = 42
    /// Soft edge fade height (ChatTranscript-style). Clear spacers match this so extremes stay readable.
    private static let edgeFadeHeight: CGFloat = 14
    private static let apiOnlySettingKeys: Set<String> = [
        "env.authVar",
        "env.ANTHROPIC_DEFAULT_HAIKU_MODEL",
        "env.ANTHROPIC_DEFAULT_SONNET_MODEL",
        "env.ANTHROPIC_DEFAULT_OPUS_MODEL",
        "env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC",
        "preferred_auth_method",
        "wire_api",
        "provider_id",
        "api_type",
        "custom_models",
        "model_context_window",
        "apiKeyVar",
    ]

    @ObservedObject private var state = AgentState.shared
    private var selectedAgentId: String {
        get { state.userCenterSelectedAgentId }
        nonmutating set { state.userCenterSelectedAgentId = newValue }
    }
    @State private var draftModel: String = ""
    @State private var draftEffort: String = ""
    @State private var draftBaseUrl: String = ""
    @State private var draftApiKey: String = ""
    @State private var draftSettings: [String: String] = [:]
    @State private var useCustomApiMode: Bool = false
    @State private var activePicker: UserCenterPickerState? = nil
    @State private var activeHelpTip: UserCenterHelpTipState? = nil
    @State private var isSaving: Bool = false
    private var saveMessage: String? {
        get { state.userCenterSaveMessage }
        nonmutating set { state.userCenterSaveMessage = newValue }
    }
    private var installProgressByAgent: [String: Double] {
        get { state.userCenterInstallProgressByAgent }
        nonmutating set { state.userCenterInstallProgressByAgent = newValue }
    }
    private var installStageByAgent: [String: String] {
        get { state.userCenterInstallStageByAgent }
        nonmutating set { state.userCenterInstallStageByAgent = newValue }
    }
    @State private var installTasksByAgent: [String: Task<Void, Never>] = [:]
    @State private var selectedProviderId: String? = nil
    @State private var draftProviderId: String = ""
    @State private var draftApiType: String = ""
    @State private var draftCustomModels: String = ""
    /// When using `/connect` catalog, expand the Other / custom endpoint editor.
    private var showConnectCustomEditor: Bool {
        get { state.userCenterShowConnectCustomEditor }
        nonmutating set { state.userCenterShowConnectCustomEditor = newValue }
    }
    private var showAllConnectProviders: Bool {
        get { state.userCenterShowAllConnectProviders }
        nonmutating set { state.userCenterShowAllConnectProviders = newValue }
    }
    private var connectSearchText: String {
        get { state.userCenterConnectSearchText }
        nonmutating set { state.userCenterConnectSearchText = newValue }
    }
    private var connectSearchTextBinding: Binding<String> {
        Binding(
            get: { state.userCenterConnectSearchText },
            set: { state.userCenterConnectSearchText = $0 }
        )
    }
    @State private var editingApiKeyProviderId: String? = nil
    @State private var providerApiKeyDraft: String = ""
    @State private var isTestingProvider: Bool = false
    @State private var providerTestResult: (ok: Bool, message: String)? = nil

    fileprivate struct UserCenterHelpTipState: Equatable {
        let text: String
        let anchorRect: CGRect
    }

    private struct UserCenterPickerState {
        let id: String
        let anchorRect: CGRect
        let options: [AgentModeOption]
        let selectedId: String?
        let iconForId: (String) -> String
        let onSelect: (AgentModeOption) -> Void
    }

    private var bindings: [AgentAccountBindingInfo] {
        state.accountCenter.bindings
    }

    private var selectedBinding: AgentAccountBindingInfo? {
        let target = AppConfig.normalizeProviderId(selectedAgentId)
        return bindings.first { AppConfig.normalizeProviderId($0.agentId) == target }
            ?? bindings.first
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if state.isAccountCenterLoading && bindings.isEmpty {
                    loadingState
                } else if bindings.isEmpty {
                    emptyState
                } else if let binding = selectedBinding {
                    mainContent(binding)
                }
            }
            .padding(.top, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if let binding = selectedBinding, binding.editable != nil {
                bottomActionBar(binding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(name: "userCenterSpace")
        .overlay {
            if let picker = activePicker {
                GeometryReader { geo in
                    let panelWidth: CGFloat = 260
                    let estimatedHeight: CGFloat = min(CGFloat(picker.options.count) * 32 + 14, 228)
                    let openAbove = (picker.anchorRect.maxY + 6 + estimatedHeight > geo.size.height - 8)
                        && (picker.anchorRect.minY - 6 - estimatedHeight >= 8)
                    let centerX = min(
                        max(12 + panelWidth / 2, picker.anchorRect.maxX - panelWidth / 2),
                        geo.size.width - 12 - panelWidth / 2
                    )
                    let centerY = openAbove
                        ? max(8 + estimatedHeight / 2, picker.anchorRect.minY - 6 - estimatedHeight / 2)
                        : min(geo.size.height - 8 - estimatedHeight / 2, picker.anchorRect.maxY + 6 + estimatedHeight / 2)

                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(0.001)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    activePicker = nil
                                }
                            }

                        AgentOptionSubmenuPanel(
                            options: picker.options,
                            selectedId: picker.selectedId,
                            iconForId: picker.iconForId,
                            notifyRightSubmenuHover: false,
                            panelWidth: panelWidth
                        ) { option in
                            picker.onSelect(option)
                            withAnimation(.easeOut(duration: 0.14)) {
                                activePicker = nil
                            }
                        }
                        .position(x: centerX, y: centerY)
                    }
                }
                .transition(.opacity)
            } else if let tip = activeHelpTip {
                GeometryReader { geo in
                    let tipWidth: CGFloat = min(236, max(160, geo.size.width - 28))
                    let showBelow = tip.anchorRect.minY < 62
                    let centerX = min(
                        max(14 + tipWidth / 2, tip.anchorRect.midX),
                        geo.size.width - 14 - tipWidth / 2
                    )
                    let tipY = showBelow
                        ? min(geo.size.height - 24, tip.anchorRect.maxY + 20)
                        : max(24, tip.anchorRect.minY - 20)

                    Text(tip.text)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.90))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(width: tipWidth, alignment: .leading)
                        .background(
                            Color(red: 0.08, green: 0.08, blue: 0.09),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 12, y: 4)
                        .position(x: centerX, y: tipY)
                        .allowsHitTesting(false)
                }
                .transition(.opacity)
            }
        }
        .padding(.top, 2)
        .onAppear {
            syncSelectionIfNeeded(preferActive: true)
            loadDraft(from: selectedBinding)
        }
        .task(id: "\(state.showUserCenter)-\(state.isExpanded)") {
            guard state.showUserCenter && state.isExpanded else { return }
            _ = await AgentClient.shared.refreshAccountCenter(force: false, silent: true)
            while !Task.isCancelled && state.showUserCenter && state.isExpanded {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if Task.isCancelled || !state.showUserCenter || !state.isExpanded { break }
                _ = await AgentClient.shared.refreshAccountCenter(force: false, silent: true)
            }
        }
        .onChange(of: state.accountCenter.bindings.map(\.agentId)) { _ in
            let wasEmpty = selectedAgentId.isEmpty
            syncSelectionIfNeeded(preferActive: wasEmpty)
            if wasEmpty {
                loadDraft(from: selectedBinding)
            }
        }
        .onChange(of: selectedAgentId) { _ in
            selectedProviderId = nil
            showConnectCustomEditor = false
            showAllConnectProviders = false
            connectSearchText = ""
            editingApiKeyProviderId = nil
            providerApiKeyDraft = ""
            loadDraft(from: selectedBinding)
            activePicker = nil
            activeHelpTip = nil
            saveMessage = nil
        }
        .onChange(of: state.accountCenter.refreshedAt) { _ in
            if selectedProviderId == nil && draftModel.isEmpty && draftBaseUrl.isEmpty && draftApiKey.isEmpty && draftSettings.isEmpty {
                loadDraft(from: selectedBinding)
            }
        }
        .onChange(of: state.showUserCenter) { open in
            if open {
                syncSelectionIfNeeded(preferActive: true)
                loadDraft(from: selectedBinding)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if state.showUserCenter {
                Task { _ = await AgentClient.shared.refreshAccountCenter(force: true, silent: true) }
            }
        }
    }

    private func loadDraft(from binding: AgentAccountBindingInfo?) {
        guard let editable = binding?.editable else {
            draftModel = ""
            draftEffort = ""
            draftBaseUrl = ""
            draftApiKey = ""
            draftSettings = [:]
            useCustomApiMode = false
            return
        }
        draftModel = editable.model ?? ""
        draftEffort = editable.effort ?? ""
        draftBaseUrl = editable.baseUrl ?? binding?.localApi?.baseUrl ?? ""
        draftApiKey = ""
        var nextSettings: [String: String] = [:]
        for item in editable.settings {
            nextSettings[item.key] = item.value
        }
        draftSettings = nextSettings
        if usesConnectCatalog(editable) {
            let hasConnectedApiOrCustom = !editable.customProviders.isEmpty
                || editable.connectProviders.contains {
                    !$0.methods.contains("oauth") && ($0.status == "connected" || $0.status == "env")
                }
            useCustomApiMode = hasConnectedApiOrCustom
            if !editable.customProviders.isEmpty {
                showConnectCustomEditor = true
            }
        } else if !editable.canLogin && (editable.canEditBaseUrl || editable.canEditApiKey) {
            useCustomApiMode = true
        } else {
            useCustomApiMode = !draftBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || editable.hasApiKey
        }
    }

    private func usesConnectCatalog(_ editable: AgentEditableConfigInfo?) -> Bool {
        guard let editable else { return false }
        return !editable.connectProviders.isEmpty
    }

    private func usesConnectCatalog(for binding: AgentAccountBindingInfo) -> Bool {
        usesConnectCatalog(binding.editable)
    }

    private func syncSelectionIfNeeded(preferActive: Bool) {
        guard !bindings.isEmpty else {
            selectedAgentId = ""
            return
        }
        let current = AppConfig.normalizeProviderId(selectedAgentId)
        let stillValid = bindings.contains {
            AppConfig.normalizeProviderId($0.agentId) == current
        }
        if stillValid && !preferActive { return }

        if preferActive {
            let configuredActive = AppConfig.normalizeProviderId(state.config.activeProviderId)
            let fallbackActive = AppConfig.normalizeProviderId(state.accountCenter.activeProviderId)
            let target = !configuredActive.isEmpty ? configuredActive : fallbackActive
            if let match = bindings.first(where: { AppConfig.normalizeProviderId($0.agentId) == target })
                ?? bindings.first(where: { AppConfig.normalizeProviderId($0.agentId) == fallbackActive }) {
                selectedAgentId = match.agentId
                return
            }
        }
        if !stillValid {
            selectedAgentId = bindings[0].agentId
        }
    }

    // MARK: - Pinned Bottom Action Bar

    private func bottomActionBar(_ binding: AgentAccountBindingInfo) -> some View {
        let isActive = AppConfig.normalizeProviderId(binding.agentId)
            == AppConfig.normalizeProviderId(state.config.activeProviderId)

        return VStack(spacing: 6) {
            Text(saveMessage ?? " ")
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(Color.white.opacity(0.55))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: 16)
                .opacity((saveMessage?.isEmpty == false) ? 1 : 0)

            HStack(spacing: 10) {
                if !isActive && binding.isAvailable {
                    Button {
                        Task { await saveConfig(for: binding, setActive: true) }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                    .help(L10n.t("保存并切换", "Save & Switch"))
                }

                Button {
                    Task { await saveConfig(for: binding, setActive: false) }
                } label: {
                    HStack(spacing: 5) {
                        if isSaving {
                            ProgressView().controlSize(.mini)
                        }
                        Text(isSaving ? L10n.t("保存中…", "Saving…") : L10n.t("保存配置", "Save Config"))
                            .font(OpenCodeTheme.Typography.uiSemibold)
                    }
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(
                        Color.white.opacity(isSaving ? 0.65 : 0.92),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
        }
        // Match detailScroll / banner content inset; keep clear of panel bottom radius
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var loadingState: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(L10n.t("正在读取账号信息…", "Loading account info…"))
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        Text(L10n.t("未发现可用 Agent 绑定", "No Agent bindings found"))
            .font(OpenCodeTheme.Typography.ui)
            .foregroundStyle(Color.white.opacity(0.36))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12)
            .padding(.top, 8)
    }

    // MARK: - Main Content (Switcher Banner + Carousel + Detail Scroll)

    private func mainContent(_ binding: AgentAccountBindingInfo) -> some View {
        let isActive = AppConfig.normalizeProviderId(binding.agentId)
            == AppConfig.normalizeProviderId(state.config.activeProviderId)

        return VStack(alignment: .leading, spacing: 4) {
            profileBanner(binding, isActive: isActive)
                .padding(.horizontal, 6)
                .gesture(carouselDragGesture)

            if bindings.count > 1 {
                carouselControls
                    .frame(maxWidth: .infinity)
            }

            detailScroll(binding)
                .id(binding.agentId)
                .transition(.opacity)
                // Soft edge fade (same technique as ChatTranscriptView), top + bottom.
                // Clear spacers inside the scroll match these bands so extremes stay readable.
                .mask(
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [.clear, .black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: Self.edgeFadeHeight)

                        Color.black

                        LinearGradient(
                            colors: [.black, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: Self.edgeFadeHeight)
                    }
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.16), value: selectedAgentId)
    }

    private var carouselDragGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard bindings.count > 1 else { return }
                if value.translation.width < -36 {
                    selectAdjacent(offset: 1)
                } else if value.translation.width > 36 {
                    selectAdjacent(offset: -1)
                }
            }
    }

    private func selectAdjacent(offset: Int) {
        guard !bindings.isEmpty, let idx = bindings.firstIndex(where: {
            AppConfig.normalizeProviderId($0.agentId) == AppConfig.normalizeProviderId(selectedAgentId)
        }) else { return }
        let count = bindings.count
        let next = ((idx + offset) % count + count) % count
        withAnimation(.easeOut(duration: 0.16)) {
            selectedAgentId = bindings[next].agentId
        }
    }

    private func profileBanner(_ binding: AgentAccountBindingInfo, isActive: Bool) -> some View {
        HStack(spacing: 11) {
            AgentBrandIconView(providerId: binding.agentId, size: 34)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2.5) {
                Text(cardTitle(for: binding))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor(for: binding))
                        .frame(width: 5.5, height: 5.5)
                    let methodText = connectionMethodLabel(for: binding)
                    Text(methodText)
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.58))
                        .lineLimit(1)
                    let detailText = connectionSummaryDetail(for: binding, excluding: methodText)
                    if !detailText.isEmpty {
                        Text("·")
                            .font(OpenCodeTheme.Typography.ui)
                            .foregroundStyle(Color.white.opacity(0.24))
                        Text(detailText)
                            .font(OpenCodeTheme.Typography.ui)
                            .foregroundStyle(Color.white.opacity(0.44))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            Spacer(minLength: 8)

            if isActive {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text(L10n.t("使用中", "Active"))
                        .font(OpenCodeTheme.Typography.uiMedium)
                }
                .foregroundStyle(Color(red: 0.45, green: 0.84, blue: 0.56))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Color(red: 0.45, green: 0.84, blue: 0.56).opacity(0.12), in: Capsule())
            } else if binding.isAvailable {
                Button {
                    Task { await saveConfig(for: binding, setActive: true) }
                } label: {
                    userCenterActionCapsule(title: L10n.t("设为当前", "Set Active"))
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            } else if let progress = installProgressByAgent[AppConfig.normalizeProviderId(binding.agentId)] {
                HStack(spacing: 6) {
                    CircularInstallProgressRing(progress: progress)
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(OpenCodeTheme.Typography.microMono)
                        .foregroundStyle(Color.white.opacity(0.86))
                        .monospacedDigit()
                    Button {
                        cancelInstall(for: binding)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("中断下载", "Cancel Download"))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Color.white.opacity(0.08), in: Capsule())
            } else {
                Button {
                    triggerInstall(for: binding)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11))
                        Text(L10n.t("一键下载", "Install"))
                            .font(OpenCodeTheme.Typography.uiMedium)
                    }
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
                .help(L10n.t("在后台下载并安装 \(binding.agentName) CLI", "Download and install \(binding.agentName) CLI in background"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var carouselControls: some View {
        HStack(spacing: 12) {
            Button {
                selectAdjacent(offset: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(width: 24, height: 18)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.t("上一个", "Previous"))

            HStack(spacing: 5) {
                ForEach(Array(bindings.enumerated()), id: \.element.id) { index, binding in
                    let selected = AppConfig.normalizeProviderId(binding.agentId)
                        == AppConfig.normalizeProviderId(selectedAgentId)
                    Capsule()
                        .fill(Color.white.opacity(selected ? 0.72 : 0.18))
                        .frame(width: selected ? 13 : 4.5, height: 4.5)
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedAgentId = binding.agentId
                            }
                        }
                        .help(binding.agentName)
                        .accessibilityLabel("\(index + 1) / \(bindings.count)")
                }
            }

            Button {
                selectAdjacent(offset: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(width: 24, height: 18)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.t("下一个", "Next"))
        }
    }

    // MARK: - Detail Scroll

    private func officialTabTitle(for binding: AgentAccountBindingInfo) -> String {
        if usesConnectCatalog(for: binding) {
            return "/connect"
        }
        return L10n.t("官方登录", "Official Login")
    }

    private func loginButtonTitle(for binding: AgentAccountBindingInfo) -> String {
        if usesConnectCatalog(for: binding) {
            return L10n.t("打开 /connect 选择器", "Open /connect Picker")
        }
        return L10n.t("登录官方账户", "Official Account")
    }

    private func connectMethodLabel(_ methods: [String]) -> String {
        let labels = methods.map { method -> String in
            switch method {
            case "oauth": return "OAuth"
            case "api_key": return "API key"
            case "command": return "Command"
            case "other": return "Custom"
            default: return method
            }
        }
        return labels.joined(separator: " · ")
    }

    private func connectionModeSwitcher(for binding: AgentAccountBindingInfo) -> some View {
        let isConnect = usesConnectCatalog(for: binding)
        let leftTitle = isConnect ? "OAuth" : officialTabTitle(for: binding)
        let rightTitle = isConnect ? "Provider" : L10n.t("自定义 API", "Custom API")
        return HStack(spacing: 4) {
            modeSwitchPill(title: leftTitle, selected: !useCustomApiMode) {
                withAnimation(.easeOut(duration: 0.16)) {
                    useCustomApiMode = false
                    selectedProviderId = nil
                    connectSearchText = ""
                    showAllConnectProviders = false
                }
            }
            modeSwitchPill(title: rightTitle, selected: useCustomApiMode) {
                withAnimation(.easeOut(duration: 0.16)) {
                    useCustomApiMode = true
                    selectedProviderId = nil
                    connectSearchText = ""
                    showAllConnectProviders = false
                }
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func modeSwitchPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(selected ? OpenCodeTheme.Typography.uiSemibold : OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(selected ? 0.92 : 0.48))
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(
                    Color.white.opacity(selected ? 0.11 : 0.0),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func detailScroll(_ binding: AgentAccountBindingInfo) -> some View {
        let editable = binding.editable
        let canLogin = editable?.canLogin ?? true
        let connectMode = usesConnectCatalog(for: binding)
        let supportsApiSwitch = !connectMode
            && canLogin
            && (editable?.canEditBaseUrl == true || editable?.canEditApiKey == true)
        let visibleSettings = (editable?.settings ?? []).filter {
            connectMode || useCustomApiMode || !Self.apiOnlySettingKeys.contains($0.key)
        }
        let showApiKeyRow = !connectMode && useCustomApiMode && editable?.canEditApiKey == true
        let hasSavedEndpointOrKey = !(editable?.baseUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || editable?.hasApiKey == true

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                // Clears the top fade band at scroll=0 (ChatTranscript-style spacer).
                Color.clear.frame(height: Self.edgeFadeHeight)

                if connectMode, let editable {
                    connectionModeSwitcher(for: binding)
                    if !useCustomApiMode {
                        connectProviderSection(for: binding, editable: editable, oauthOnly: true)
                    } else {
                        connectProviderSection(for: binding, editable: editable, oauthOnly: false)
                        if showConnectCustomEditor || selectedProviderId != nil {
                            multiProviderSection(
                                for: binding,
                                editable: editable,
                                title: L10n.t("Other · 自定义端点", "Other · Custom Endpoint")
                            )
                        }
                    }
                } else {
                    if supportsApiSwitch {
                        connectionModeSwitcher(for: binding)
                    }

                    if useCustomApiMode && editable?.supportsMultiProvider == true, let editable {
                        multiProviderSection(for: binding, editable: editable)
                    } else if useCustomApiMode && (editable?.canEditBaseUrl == true || editable?.canEditApiKey == true || binding.localApi != nil) {
                        sectionCard(title: L10n.t("接入", "Connection")) {
                            VStack(alignment: .leading, spacing: 7) {
                                if let local = binding.localApi {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(localApiStatusColor(local))
                                            .frame(width: 5, height: 5)
                                        Text(local.statusLabel)
                                            .font(OpenCodeTheme.Typography.micro)
                                            .foregroundStyle(Color.white.opacity(0.62))
                                        if let provider = local.providerLabel, !provider.isEmpty {
                                            Text("· \(provider)")
                                                .font(OpenCodeTheme.Typography.micro)
                                                .foregroundStyle(Color.white.opacity(0.36))
                                        }
                                        Spacer()
                                        if let code = local.statusCode {
                                            Text("HTTP \(code)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(Color.white.opacity(0.32))
                                        }
                                    }
                                }

                                if editable?.canEditBaseUrl == true {
                                    editField(
                                        label: "Base URL",
                                        text: $draftBaseUrl,
                                        mono: true,
                                        help: L10n.t("仅使用本地代理或第三方兼容端点时填写；官方订阅登录可留空", "For local proxies or third-party endpoints only; leave blank for official subscription")
                                    )
                                    if draftBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        && hasOfficialLogin(for: binding) {
                                        Text(L10n.t("当前使用官方登录，无需填写自定义端点", "Using official login; custom endpoint not needed"))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Color.white.opacity(0.36))
                                    }
                                } else if let url = binding.localApi?.baseUrl {
                                    Text(url)
                                        .font(OpenCodeTheme.Typography.microMono)
                                        .foregroundStyle(Color.white.opacity(0.8))
                                        .textSelection(.enabled)
                                }

                                if showApiKeyRow, let editable {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 6) {
                                            Text("API Key")
                                                .font(OpenCodeTheme.Typography.ui)
                                                .foregroundStyle(Color.white.opacity(0.45))
                                            InfoHelpBadge(
                                                text: L10n.t("仅使用 API Key 或第三方端点时填写；官方订阅登录可留空", "For API key or third-party endpoints only; leave blank for official subscription"),
                                                activeHelpTip: $activeHelpTip
                                            )
                                            Spacer(minLength: 8)
                                            if editable.hasApiKey {
                                                Button {
                                                    Task { await clearApiKeyOnly(for: binding) }
                                                } label: {
                                                    Text(L10n.t("清除", "Clear"))
                                                        .font(OpenCodeTheme.Typography.micro)
                                                        .foregroundStyle(Color(red: 0.95, green: 0.50, blue: 0.48))
                                                        .padding(.horizontal, 7)
                                                        .frame(height: 18)
                                                        .background(Color.white.opacity(0.06), in: Capsule())
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(isSaving)
                                            }
                                            Text(editable.hasApiKey ? L10n.t("已配置", "Configured") : L10n.t("未配置", "Not Set"))
                                                .font(OpenCodeTheme.Typography.micro)
                                                .foregroundStyle(Color.white.opacity(0.42))
                                        }

                                        SecureField(editable.hasApiKey ? L10n.t("已保存（留空则保持不变）", "Saved (leave blank to keep)") : L10n.t("输入 API Key", "Enter API Key"), text: $draftApiKey)
                                            .textFieldStyle(.plain)
                                            .font(OpenCodeTheme.Typography.mono)
                                            .foregroundStyle(OpenCodeTheme.textStrong)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                }

                                let hasEndpointTarget = !draftBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    || binding.localApi != nil
                                let canResetOfficial = canLogin && (!draftBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    || editable?.hasApiKey == true)
                                if hasEndpointTarget || canResetOfficial {
                                    HStack(spacing: 8) {
                                        if hasEndpointTarget {
                                            Button {
                                                Task { _ = await AgentClient.shared.refreshAccountCenter(force: true) }
                                            } label: {
                                                Text(state.isAccountCenterLoading ? L10n.t("检测中…", "Checking…") : L10n.t("检测连接", "Test Connection"))
                                                    .font(OpenCodeTheme.Typography.micro)
                                                    .foregroundStyle(Color.white.opacity(0.76))
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: 26)
                                                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(state.isAccountCenterLoading || isSaving)
                                        }

                                        if canResetOfficial {
                                            Button {
                                                Task { await resetToOfficial(for: binding) }
                                            } label: {
                                                Text(L10n.t("切回官方", "Use Official"))
                                                    .font(OpenCodeTheme.Typography.micro)
                                                    .foregroundStyle(Color.white.opacity(0.68))
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: 26)
                                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isSaving)
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }

                let info = infoRows(for: binding)
                let hasLogin = hasOfficialLogin(for: binding)
                // Connect-catalog agents manage auth in the /connect section; keep a light account summary only.
                if !connectMode, !useCustomApiMode, (!info.isEmpty || (binding.isAvailable && canLogin)) {
                    sectionCard(title: L10n.t("账户", "Account")) {
                        VStack(alignment: .leading, spacing: 0) {
                            if !info.isEmpty {
                                rowsList(info)
                                if canLogin || (!useCustomApiMode && hasSavedEndpointOrKey) {
                                    divider()
                                }
                            } else if canLogin {
                                HStack {
                                    Text(L10n.t("官方账号", "Official Account"))
                                        .font(OpenCodeTheme.Typography.body)
                                        .foregroundStyle(Color.white.opacity(0.5))
                                    Spacer()
                                    Text(L10n.t("未登录", "Not Signed In"))
                                        .font(OpenCodeTheme.Typography.micro)
                                        .foregroundStyle(Color.white.opacity(0.38))
                                }
                                .frame(height: Self.configRowHeight)
                                divider()
                            }

                            let canLogoutLocal = canLogin && (binding.isAvailable || binding.agentId == "antigravity")
                            let showAccountActions = (canLogin && binding.isAvailable)
                                || (hasLogin && canLogoutLocal)
                                || (!useCustomApiMode && hasSavedEndpointOrKey && canLogin)

                            if showAccountActions {
                                HStack(spacing: 8) {
                                    if canLogin && binding.isAvailable {
                                        if hasLogin {
                                            Button {
                                                Task { await runAuthAction(for: binding, action: "switch_account") }
                                            } label: {
                                                Text(L10n.t("切换账户", "Switch Account"))
                                                    .font(OpenCodeTheme.Typography.uiMedium)
                                                    .foregroundStyle(Color.white.opacity(0.84))
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: 28)
                                                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isSaving)
                                        } else {
                                            Button {
                                                Task { await runAuthAction(for: binding, action: "login") }
                                            } label: {
                                                Text(loginButtonTitle(for: binding))
                                                    .font(OpenCodeTheme.Typography.uiMedium)
                                                    .foregroundStyle(Color.white.opacity(0.88))
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: 28)
                                                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isSaving)
                                        }
                                    }

                                    if hasLogin && canLogoutLocal {
                                        Button {
                                            Task { await runAuthAction(for: binding, action: "logout") }
                                        } label: {
                                            Text(L10n.t("退出账户", "Sign Out"))
                                                .font(OpenCodeTheme.Typography.uiMedium)
                                                .foregroundStyle(Color(red: 0.95, green: 0.50, blue: 0.48))
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 28)
                                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isSaving)
                                    }

                                    if canLogin && !useCustomApiMode && hasSavedEndpointOrKey {
                                        Button {
                                            Task { await resetToOfficial(for: binding) }
                                        } label: {
                                            Text(L10n.t("清除本地 API 并切回官方", "Clear Local API & Use Official"))
                                                .font(OpenCodeTheme.Typography.uiMedium)
                                                .foregroundStyle(Color.white.opacity(0.84))
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 28)
                                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isSaving)
                                    }
                                }
                                .padding(.vertical, 7)
                            } else if canLogin && !binding.isAvailable && !info.isEmpty {
                                Text(L10n.t("CLI 未就绪，安装或修复 CLI 后可在此登录与切换账户", "CLI not ready. Install or repair CLI to sign in"))
                                    .font(OpenCodeTheme.Typography.micro)
                                    .foregroundStyle(Color.white.opacity(0.38))
                                    .padding(.vertical, 6)
                            }
                        }
                    }
                } else if connectMode {
                    let statusRows = info.filter {
                        $0.label == "默认模型" || $0.label == "Default Model"
                            || $0.label == "轻量模型" || $0.label == "Lightweight Model"
                            || $0.label == "思考强度" || $0.label == "Thinking Effort"
                            || $0.label == "CLI 版本" || $0.label == "CLI Version"
                            || $0.label == "已装扩展包" || $0.label == "Installed Packages"
                            || $0.label.contains("套餐") || $0.label.lowercased().contains("plan")
                    }
                    if !statusRows.isEmpty {
                        sectionCard(title: L10n.t("状态", "Status")) {
                            rowsList(statusRows)
                        }
                    }
                }

                if let editable, editable.canEditModel || editable.canEditEffort || !visibleSettings.isEmpty {
                    sectionCard(title: L10n.t("配置", "Configuration")) {
                        VStack(spacing: 0) {
                            if editable.canEditModel {
                                choiceSelectRow(
                                    label: L10n.t("默认模型", "Default Model"),
                                    selection: $draftModel,
                                    choices: editable.modelChoices,
                                    icon: "sparkles",
                                    allowCustomInput: connectMode || useCustomApiMode
                                )
                                if editable.canEditEffort || !visibleSettings.isEmpty || !readonlyConfigRows(for: binding).isEmpty {
                                    divider()
                                }
                            }
                            if editable.canEditEffort {
                                choiceSelectRow(
                                    label: binding.agentId.contains("codex") ? L10n.t("推理强度", "Reasoning Effort") : L10n.t("思考强度", "Thinking Effort"),
                                    selection: $draftEffort,
                                    choices: editable.effortChoices,
                                    icon: "brain"
                                )
                                if !visibleSettings.isEmpty || !readonlyConfigRows(for: binding).isEmpty {
                                    divider()
                                }
                            }

                            ForEach(Array(visibleSettings.enumerated()), id: \.element.id) { index, setting in
                                agentSettingRow(setting)
                                if index < visibleSettings.count - 1
                                    || !readonlyConfigRows(for: binding).isEmpty {
                                    divider()
                                }
                            }

                            ForEach(Array(readonlyConfigRows(for: binding).enumerated()), id: \.offset) { index, row in
                                detailRow(label: row.label, value: row.value)
                                if index < readonlyConfigRows(for: binding).count - 1 {
                                    divider()
                                }
                            }
                        }
                    }
                }

                if !binding.limits.isEmpty {
                    sectionCard(title: L10n.t("限额", "Quota & Limits")) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(binding.limits.enumerated()), id: \.offset) { _, limit in
                                limitRow(limit)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                generalLanguageSection

                if !binding.isAvailable {
                    let normId = AppConfig.normalizeProviderId(binding.agentId)
                    HStack(spacing: 8) {
                        if let progress = installProgressByAgent[normId] {
                            CircularInstallProgressRing(progress: progress)
                            Text(installStageByAgent[normId] ?? L10n.t("正在下载安装…", "Downloading & installing…"))
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.72))
                            Spacer()
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(OpenCodeTheme.Typography.microMono)
                                .foregroundStyle(Color.white.opacity(0.55))
                                .monospacedDigit()
                            Button {
                                cancelInstall(for: binding)
                            } label: {
                                Text(L10n.t("中断", "Cancel"))
                                    .font(OpenCodeTheme.Typography.micro)
                                    .foregroundStyle(Color(red: 0.95, green: 0.50, blue: 0.48))
                                    .padding(.horizontal, 8)
                                    .frame(height: 20)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(L10n.t("CLI 未安装或路径已失效", "CLI not installed or path invalid"))
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.42))
                            Spacer()
                            Button {
                                triggerInstall(for: binding)
                            } label: {
                                Text(L10n.t("一键下载 CLI", "Install CLI"))
                                    .font(OpenCodeTheme.Typography.micro)
                                    .foregroundStyle(Color.white.opacity(0.86))
                                    .padding(.horizontal, 9)
                                    .frame(height: 22)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isSaving)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }

                // Clears the bottom fade band at scroll end (ChatTranscript-style spacer).
                Color.clear.frame(height: Self.edgeFadeHeight)
            }
            .padding(.horizontal, 6)
            .padding(.top, 0)
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func cardTitle(for binding: AgentAccountBindingInfo) -> String {
        if let email = binding.emailMasked, !email.isEmpty { return email }
        if let account = binding.accountIdMasked, !account.isEmpty { return account }
        return binding.agentName
    }

    private func hasOfficialLogin(for binding: AgentAccountBindingInfo) -> Bool {
        if binding.kind == "subscription" { return true }
        if let email = binding.emailMasked, !email.isEmpty { return true }
        if let account = binding.accountIdMasked, !account.isEmpty { return true }
        return binding.details.contains {
            $0.label.contains("ChatGPT")
                || $0.label.contains("Claude 订阅") || $0.label.contains("Claude Subscription")
                || $0.label == "OAuth Provider"
                || (($0.label == "认证类型" || $0.label == "Auth Type") && $0.value.lowercased().contains("oauth"))
        }
    }

    private func runAuthAction(
        for binding: AgentAccountBindingInfo,
        action: String,
        provider: String? = nil,
        method: String? = nil
    ) async {
        await MainActor.run {
            isSaving = true
            saveMessage = nil
        }
        let result = await AgentClient.shared.performAccountAction(
            agentId: binding.agentId,
            action: action,
            provider: provider,
            method: method
        )
        await MainActor.run {
            isSaving = false
            saveMessage = result.message ?? (result.ok ? L10n.t("操作完成", "Done") : L10n.t("操作失败", "Operation failed"))
        }
    }

    private func triggerInstall(for binding: AgentAccountBindingInfo) {
        let normId = AppConfig.normalizeProviderId(binding.agentId)
        installTasksByAgent[normId]?.cancel()
        installTasksByAgent[normId] = Task {
            await startInstall(for: binding)
        }
    }

    private func cancelInstall(for binding: AgentAccountBindingInfo) {
        let normId = AppConfig.normalizeProviderId(binding.agentId)
        installTasksByAgent[normId]?.cancel()
        installTasksByAgent.removeValue(forKey: normId)
        installProgressByAgent.removeValue(forKey: normId)
        installStageByAgent.removeValue(forKey: normId)
        Task {
            let res = await AgentClient.shared.performAccountAction(
                agentId: binding.agentId,
                action: "cancel_install"
            )
            await MainActor.run {
                saveMessage = res.message ?? L10n.t("已中断安装", "Installation cancelled")
            }
        }
    }

    private func startInstall(for binding: AgentAccountBindingInfo) async {
        let normId = AppConfig.normalizeProviderId(binding.agentId)
        await MainActor.run {
            installProgressByAgent[normId] = 0.08
            installStageByAgent[normId] = L10n.t("准备下载…", "Preparing download…")
            saveMessage = nil
        }
        let startResult = await AgentClient.shared.performAccountAction(
            agentId: binding.agentId,
            action: "install"
        )
        if !startResult.ok {
            await MainActor.run {
                installProgressByAgent.removeValue(forKey: normId)
                installStageByAgent.removeValue(forKey: normId)
                saveMessage = startResult.message ?? L10n.t("启动安装失败", "Failed to start installation")
            }
            return
        }

        // Poll gateway install-status until done or error (cap ~180s)
        for _ in 0..<450 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            let st = await AgentClient.shared.fetchInstallStatus(agentId: binding.agentId)
            if Task.isCancelled { return }
            if st.status == "installing" {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.25)) {
                        installProgressByAgent[normId] = max(0.08, st.progress)
                    }
                    if !st.stage.isEmpty {
                        installStageByAgent[normId] = st.stage
                    }
                }
            } else if st.status == "done" {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.2)) {
                        installProgressByAgent[normId] = 1.0
                        installStageByAgent[normId] = L10n.t("安装完成", "Installed")
                    }
                }
                _ = await AgentClient.shared.refreshDiscoveredAgents(force: true)
                _ = await AgentClient.shared.refreshAccountCenter(force: true)
                await MainActor.run {
                    installProgressByAgent.removeValue(forKey: normId)
                    installStageByAgent.removeValue(forKey: normId)
                    saveMessage = st.message ?? L10n.t("\(binding.agentName) 安装完成", "\(binding.agentName) installed")
                }
                return
            } else if st.status == "error" {
                await MainActor.run {
                    installProgressByAgent.removeValue(forKey: normId)
                    installStageByAgent.removeValue(forKey: normId)
                    saveMessage = st.message ?? L10n.t("\(binding.agentName) 安装失败", "\(binding.agentName) installation failed")
                }
                return
            } else {
                // idle
                break
            }
        }

        await MainActor.run {
            installProgressByAgent.removeValue(forKey: normId)
            installStageByAgent.removeValue(forKey: normId)
        }
    }

    private func resetToOfficial(for binding: AgentAccountBindingInfo) async {
        await MainActor.run {
            isSaving = true
            saveMessage = nil
        }
        let result = await AgentClient.shared.updateAccountConfig(
            agentId: binding.agentId,
            baseUrl: "",
            clearApiKey: true
        )
        await MainActor.run {
            isSaving = false
            draftApiKey = ""
            if result.ok {
                draftBaseUrl = ""
            }
            saveMessage = result.ok ? L10n.t("已切回官方配置", "Switched back to official config") : (result.message ?? L10n.t("操作失败", "Operation failed"))
        }
    }

    private func clearApiKeyOnly(for binding: AgentAccountBindingInfo) async {
        await MainActor.run {
            isSaving = true
            saveMessage = nil
        }
        let result = await AgentClient.shared.updateAccountConfig(
            agentId: binding.agentId,
            clearApiKey: true
        )
        await MainActor.run {
            isSaving = false
            draftApiKey = ""
            saveMessage = result.ok ? L10n.t("已清除 API Key", "API Key cleared") : (result.message ?? L10n.t("清除失败", "Failed to clear"))
        }
    }

    private func saveConfig(for binding: AgentAccountBindingInfo, setActive: Bool) async {
        await MainActor.run {
            isSaving = true
            saveMessage = nil
        }
        var nextSettings = draftSettings
        var effectiveBaseUrl = binding.editable?.canEditBaseUrl == true ? draftBaseUrl : nil
        var effectiveApiKey = (binding.editable?.canEditApiKey == true && !draftApiKey.isEmpty) ? draftApiKey : nil

        let editingConnectCustom = usesConnectCatalog(for: binding)
            && (showConnectCustomEditor || selectedProviderId != nil)
        if binding.editable?.supportsMultiProvider == true && (useCustomApiMode || editingConnectCustom) {
            if selectedProviderId != nil {
                let pid = draftProviderId.trimmingCharacters(in: .whitespacesAndNewlines)
                nextSettings["provider_id"] = pid.isEmpty ? "custom" : pid
                nextSettings["custom_models"] = draftCustomModels
                if AppConfig.normalizeProviderId(binding.agentId) == "pi" {
                    nextSettings["api_type"] = draftApiType
                }
            } else {
                // On the Provider List level, only save global settings (model/effort/etc.) without overwriting any provider's Base URL
                effectiveBaseUrl = nil
                effectiveApiKey = nil
            }
        }

        let result = await AgentClient.shared.updateAccountConfig(
            agentId: binding.agentId,
            model: binding.editable?.canEditModel == true ? draftModel : nil,
            effort: binding.editable?.canEditEffort == true ? draftEffort : nil,
            baseUrl: effectiveBaseUrl,
            apiKey: effectiveApiKey,
            settings: nextSettings.isEmpty ? nil : nextSettings,
            setActive: setActive
        )
        await MainActor.run {
            isSaving = false
            saveMessage = result.ok ? (result.message ?? L10n.t("已保存", "Saved")) : (result.message ?? L10n.t("保存失败", "Save failed"))
            if result.ok {
                draftApiKey = ""
                providerTestResult = nil
                if selectedProviderId != nil {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selectedProviderId = nil
                    }
                }
                let isNowActive = setActive
                    || AppConfig.normalizeProviderId(binding.agentId)
                    == AppConfig.normalizeProviderId(state.config.activeProviderId)
                if setActive {
                    state.setActiveProvider(binding.agentId)
                }
                if isNowActive {
                    if !draftModel.isEmpty {
                        state.setExplicitAgentModel(draftModel)
                    }
                    if !draftEffort.isEmpty {
                        state.setExplicitOption(id: "effort", value: draftEffort)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func connectProviderSection(
        for binding: AgentAccountBindingInfo,
        editable: AgentEditableConfigInfo,
        oauthOnly: Bool
    ) -> some View {
        let allItems = editable.connectProviders.filter { item in
            if oauthOnly {
                return !item.isCustom && item.methods.contains("oauth")
            } else {
                if item.authType == "oauth" && item.status == "connected" {
                    return false
                }
                return item.isCustom || item.methods.contains("api_key") || !item.methods.contains("oauth")
            }
        }
        let query = connectSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let activeItems = allItems.filter { !$0.isCustom && ($0.status == "connected" || $0.status == "env") }
        let newItems = allItems.filter { !$0.isCustom && $0.status == "new" }
        let customItems = allItems.filter { $0.isCustom }
        let defaultPreviewNewCount = activeItems.isEmpty ? 3 : (activeItems.count == 1 ? 2 : 0)
        let compactItems = activeItems + Array(newItems.prefix(defaultPreviewNewCount)) + customItems
        let hiddenCount = max(0, allItems.count - compactItems.count)

        let maxExpandedUnfiltered = 40
        let maxSearchResults = 60
        let matchedItems: [AgentConnectProviderInfo] = {
            if !query.isEmpty {
                return allItems.filter {
                    $0.name.lowercased().contains(query) || $0.id.lowercased().contains(query)
                }
            }
            return showAllConnectProviders ? allItems : compactItems
        }()
        let visibleItems: [AgentConnectProviderInfo] = {
            if !query.isEmpty {
                return Array(matchedItems.prefix(maxSearchResults))
            }
            if showAllConnectProviders {
                return Array(matchedItems.prefix(maxExpandedUnfiltered))
            }
            return matchedItems
        }()
        let isTruncated = matchedItems.count > visibleItems.count

        let sectionTitle = oauthOnly ? L10n.t("OAuth 账户", "OAuth Accounts") : L10n.t("Provider 列表", "Providers")
        let expandAnimation = Animation.spring(response: 0.34, dampingFraction: 0.88)
        if oauthOnly && allItems.isEmpty {
            EmptyView()
        } else {
            sectionCard(title: sectionTitle) {
            VStack(alignment: .leading, spacing: 0) {
                if showAllConnectProviders {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.white.opacity(0.36))
                        TextField(oauthOnly ? L10n.t("搜索 OAuth 服务…", "Search OAuth services…") : L10n.t("搜索 Provider（如 deepseek、groq…）", "Search providers (e.g. deepseek, groq…)"), text: connectSearchTextBinding)
                            .textFieldStyle(.plain)
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(OpenCodeTheme.textStrong)
                        if !connectSearchText.isEmpty {
                            Button {
                                connectSearchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.white.opacity(0.36))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)),
                            removal: .opacity.combined(with: .move(edge: .top))
                        )
                    )

                    divider()
                        .transition(.opacity)
                }

                if visibleItems.isEmpty {
                    Text(oauthOnly ? L10n.t("未找到匹配的 OAuth 服务", "No matching OAuth services") : L10n.t("未找到匹配的 Provider", "No matching providers"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.42))
                        .padding(.vertical, 10)
                        .transition(.opacity)
                } else {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Text(item.name)
                                    .font(OpenCodeTheme.Typography.body)
                                    .foregroundStyle(OpenCodeTheme.textStrong)
                                    .lineLimit(1)

                                if item.isCustom && !editable.customProviders.isEmpty {
                                    Text(L10n.t("\(editable.customProviders.count) 个端点", "\(editable.customProviders.count) endpoint(s)"))
                                        .font(OpenCodeTheme.Typography.micro)
                                        .foregroundStyle(Color.white.opacity(0.38))
                                } else if item.status == "connected" {
                                    Text(item.authType == "environment" ? L10n.t("内置免费", "Built-in Free") : L10n.t("已连接", "Connected"))
                                        .font(OpenCodeTheme.Typography.micro)
                                        .foregroundStyle(Color.white.opacity(0.42))
                                } else if item.status == "env" {
                                    Text(L10n.t("环境变量", "Env Var"))
                                        .font(OpenCodeTheme.Typography.micro)
                                        .foregroundStyle(Color.white.opacity(0.42))
                                }

                                Spacer(minLength: 6)

                                if item.isCustom {
                                    Button {
                                        withAnimation(expandAnimation) {
                                            showConnectCustomEditor.toggle()
                                            if !showConnectCustomEditor {
                                                selectedProviderId = nil
                                            }
                                        }
                                    } label: {
                                        userCenterActionCapsule(
                                            title: showConnectCustomEditor ? L10n.t("收起", "Collapse") : L10n.t("配置", "Configure"),
                                            chevron: "chevron.up.chevron.down",
                                            emphasized: showConnectCustomEditor
                                        )
                                    }
                                    .buttonStyle(.plain)
                                } else if item.status == "connected" {
                                    if item.authType == "environment" {
                                        HStack(spacing: 4) {
                                            Image(systemName: "lock.fill")
                                                .font(.system(size: 9.5))
                                            Text(L10n.t("已锁定", "Locked"))
                                                .font(OpenCodeTheme.Typography.micro)
                                        }
                                        .foregroundStyle(Color.white.opacity(0.32))
                                    } else if binding.isAvailable {
                                        HStack(spacing: 6) {
                                            Button {
                                                if oauthOnly {
                                                    Task {
                                                        await runAuthAction(
                                                            for: binding,
                                                            action: "login",
                                                            provider: item.id,
                                                            method: item.preferredMethod ?? "oauth"
                                                        )
                                                    }
                                                } else {
                                                    withAnimation(expandAnimation) {
                                                        if editingApiKeyProviderId == item.id {
                                                            editingApiKeyProviderId = nil
                                                            providerApiKeyDraft = ""
                                                        } else {
                                                            editingApiKeyProviderId = item.id
                                                            providerApiKeyDraft = ""
                                                        }
                                                    }
                                                }
                                            } label: {
                                                userCenterActionCapsule(title: oauthOnly ? L10n.t("重连", "Reconnect") : L10n.t("改 Key", "Edit Key"))
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isSaving)

                                            Button {
                                                Task { await runAuthAction(for: binding, action: "logout", provider: item.id) }
                                            } label: {
                                                userCenterActionCapsule(
                                                    title: L10n.t("断开", "Disconnect"),
                                                    foreground: Color(red: 0.95, green: 0.50, blue: 0.48)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isSaving)
                                        }
                                    }
                                } else if binding.isAvailable {
                                    Button {
                                        if oauthOnly {
                                            Task {
                                                await runAuthAction(
                                                    for: binding,
                                                    action: "login",
                                                    provider: item.id,
                                                    method: item.preferredMethod ?? "oauth"
                                                )
                                            }
                                        } else {
                                            withAnimation(expandAnimation) {
                                                if editingApiKeyProviderId == item.id {
                                                    editingApiKeyProviderId = nil
                                                    providerApiKeyDraft = ""
                                                } else {
                                                    editingApiKeyProviderId = item.id
                                                    providerApiKeyDraft = ""
                                                }
                                            }
                                        }
                                    } label: {
                                        userCenterActionCapsule(
                                            title: item.status == "env" ? L10n.t("改存本地", "Save Locally") : L10n.t("连接", "Connect")
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isSaving)
                                }
                            }
                            .frame(height: Self.configRowHeight)

                            if !oauthOnly && !item.isCustom && editingApiKeyProviderId == item.id {
                                HStack(spacing: 6) {
                                    SecureField(L10n.t("输入 \(item.name) API Key", "Enter \(item.name) API Key"), text: $providerApiKeyDraft)
                                        .textFieldStyle(.plain)
                                        .font(OpenCodeTheme.Typography.micro)
                                        .foregroundStyle(OpenCodeTheme.textStrong)
                                        .padding(.horizontal, 10)
                                        .frame(height: 28)
                                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Button {
                                        let key = providerApiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                        guard !key.isEmpty else { return }
                                        Task {
                                            isSaving = true
                                            let res = await AgentClient.shared.updateAccountConfig(
                                                agentId: binding.agentId,
                                                settings: [
                                                    "auth.provider": item.id,
                                                    "auth.apiKey": key
                                                ]
                                            )
                                            await MainActor.run {
                                                isSaving = false
                                                saveMessage = res.message
                                                if res.ok {
                                                    editingApiKeyProviderId = nil
                                                    providerApiKeyDraft = ""
                                                }
                                            }
                                        }
                                    } label: {
                                        userCenterActionCapsule(title: L10n.t("保存", "Save"))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isSaving || providerApiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                    Button {
                                        withAnimation(expandAnimation) {
                                            editingApiKeyProviderId = nil
                                            providerApiKeyDraft = ""
                                        }
                                    } label: {
                                        userCenterActionCapsule(title: L10n.t("取消", "Cancel"), foreground: Color.white.opacity(0.6))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.bottom, 8)
                            }

                            if index < visibleItems.count - 1 {
                                divider()
                            }
                        }
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .top)),
                                removal: .opacity.combined(with: .move(edge: .top))
                            )
                        )
                    }
                }

                if isTruncated {
                    divider()
                    Text(L10n.t("已显示前 \(visibleItems.count) 项（共 \(matchedItems.count) 项），输入关键词可搜索全部", "Showing \(visibleItems.count) of \(matchedItems.count); type to search all"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.42))
                        .padding(.vertical, 6)
                }

                if query.isEmpty && (hiddenCount > 0 || showAllConnectProviders) {
                    divider()
                    Button {
                        withAnimation(expandAnimation) {
                            showAllConnectProviders.toggle()
                            if !showAllConnectProviders {
                                connectSearchText = ""
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(showAllConnectProviders ? L10n.t("收起", "Show Less") : L10n.t("展开全部 (+\(hiddenCount))", "Show All (+\(hiddenCount))"))
                                .font(OpenCodeTheme.Typography.uiMedium)
                                .foregroundStyle(Color.white.opacity(0.82))
                            Image(systemName: showAllConnectProviders ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.42))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            Color.white.opacity(showAllConnectProviders ? 0.14 : 0.08),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 7)
                }

                if !binding.isAvailable {
                    divider()
                    Text(oauthOnly ? L10n.t("安装 CLI 后可在此登录 OAuth 账户", "Install CLI to sign in with OAuth here") : L10n.t("安装 CLI 后可在此配置 Provider API Key", "Install CLI to configure Provider API Keys here"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.38))
                        .padding(.vertical, 6)
                }
            }
            .animation(expandAnimation, value: showAllConnectProviders)
            .animation(expandAnimation, value: connectSearchText)
            .clipped()
            }
        }
    }

    private func legendChip(glyph: String, label: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Text(glyph)
                .font(.system(size: 9))
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.42))
        }
    }

    private func shortProtocolLabel(_ apiType: String) -> String {
        switch apiType {
        case "openai-completions": return "OpenAI Chat"
        case "openai-responses": return "Responses"
        case "anthropic-messages": return "Anthropic"
        default: return apiType
        }
    }

    private var piProtocolFormatSection: some View {
        let effectiveProtocol = draftApiType.isEmpty ? "openai-completions" : draftApiType
        let options: [(id: String, title: String, desc: String)] = [
            ("openai-completions", "OpenAI Chat", L10n.t("兼容 /v1/chat/completions（中转站、DeepSeek、Ollama 等通用）", "Compatible with /v1/chat/completions (OpenAI, DeepSeek, Ollama, etc.)")),
            ("openai-responses", "OpenAI Responses", L10n.t("兼容 /v1/responses（新版 OpenAI Responses 协议）", "Compatible with /v1/responses (New OpenAI Responses API)")),
            ("anthropic-messages", "Anthropic", L10n.t("兼容 /v1/messages（Claude 官方或 Anthropic 协议中转）", "Compatible with /v1/messages (Claude or Anthropic-compatible proxies)"))
        ]
        let activeDesc = options.first(where: { $0.id == effectiveProtocol })?.desc ?? options[0].desc

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(L10n.t("API 协议格式", "API Protocol"))
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(Color.white.opacity(0.45))
                InfoHelpBadge(
                    text: L10n.t("选择该端点使用的请求协议格式，绝大多数中转站选 OpenAI Chat 即可", "Select the request protocol format; OpenAI Chat works for most proxies"),
                    activeHelpTip: $activeHelpTip
                )
            }

            HStack(spacing: 4) {
                ForEach(options, id: \.id) { opt in
                    modeSwitchPill(title: opt.title, selected: effectiveProtocol == opt.id) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            draftApiType = opt.id
                            providerTestResult = nil
                        }
                    }
                }
            }
            .padding(3)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Text(activeDesc)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(Color.white.opacity(0.38))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func multiProviderSection(
        for binding: AgentAccountBindingInfo,
        editable: AgentEditableConfigInfo,
        title: String = L10n.t("自定义 Provider", "Custom Provider")
    ) -> some View {
        let isPi = AppConfig.normalizeProviderId(binding.agentId) == "pi"
        if let currentPid = selectedProviderId {
            let isCreating = currentPid == "__new__"
            sectionCard(title: isCreating ? L10n.t("新增自定义 Provider", "New Custom Provider") : L10n.t("编辑 Provider · \(currentPid)", "Edit Provider · \(currentPid)")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedProviderId = nil
                                draftApiKey = ""
                                providerTestResult = nil
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.42))
                                Text(L10n.t("返回 Provider 列表", "Back to Providers"))
                                    .font(OpenCodeTheme.Typography.uiMedium)
                                    .foregroundStyle(Color.white.opacity(0.82))
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button {
                            let firstModel = draftCustomModels
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .first { !$0.isEmpty }
                            let pid = isCreating
                                ? draftProviderId.trimmingCharacters(in: .whitespacesAndNewlines)
                                : currentPid
                            Task {
                                await MainActor.run {
                                    isTestingProvider = true
                                    providerTestResult = nil
                                }
                                let res = await AgentClient.shared.testProviderConnection(
                                    agentId: binding.agentId,
                                    providerId: pid.isEmpty ? nil : pid,
                                    baseUrl: draftBaseUrl,
                                    apiKey: draftApiKey.isEmpty ? nil : draftApiKey,
                                    apiType: isPi ? (draftApiType.isEmpty ? "openai-completions" : draftApiType) : nil,
                                    model: firstModel
                                )
                                await MainActor.run {
                                    isTestingProvider = false
                                    providerTestResult = res
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if isTestingProvider {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "bolt.horizontal.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                Text(isTestingProvider ? L10n.t("测试中…", "Testing…") : L10n.t("测试连接", "Test Connection"))
                                    .font(OpenCodeTheme.Typography.uiMedium)
                            }
                            .foregroundStyle(Color.white.opacity(0.88))
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isTestingProvider || draftBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let testRes = providerTestResult {
                        HStack(spacing: 6) {
                            Image(systemName: testRes.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                            Text(testRes.message)
                                .font(OpenCodeTheme.Typography.micro)
                                .lineLimit(2)
                        }
                        .foregroundStyle(testRes.ok ? Color(red: 0.45, green: 0.88, blue: 0.60) : Color(red: 0.96, green: 0.56, blue: 0.48))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            (testRes.ok ? Color(red: 0.45, green: 0.88, blue: 0.60) : Color(red: 0.96, green: 0.56, blue: 0.48)).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                    }

                    if isCreating {
                        editField(
                            label: "Provider ID",
                            text: $draftProviderId,
                            mono: true,
                            help: L10n.t("填写自定义名称（如 ollama、openrouter、deepseek）", "Custom identifier (e.g. ollama, openrouter, deepseek)")
                        )
                        HStack(spacing: 6) {
                            ForEach(["ollama", "openrouter", "deepseek", "custom"], id: \.self) { preset in
                                Button {
                                    draftProviderId = preset
                                } label: {
                                    Text(preset)
                                        .font(OpenCodeTheme.Typography.microMono)
                                        .foregroundStyle(Color.white.opacity(draftProviderId == preset ? 0.92 : 0.55))
                                        .padding(.horizontal, 8)
                                        .frame(height: 20)
                                        .background(
                                            Color.white.opacity(draftProviderId == preset ? 0.14 : 0.05),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    editField(
                        label: "Base URL",
                        text: $draftBaseUrl,
                        mono: true,
                        help: L10n.t("填写 OpenAI/Anthropic 兼容端点地址（如 http://127.0.0.1:11434/v1）", "OpenAI/Anthropic compatible base URL (e.g. http://127.0.0.1:11434/v1)")
                    )

                    let matchedProvider = editable.customProviders.first { $0.id == currentPid }
                    let providerHasKey = !isCreating && (matchedProvider?.hasApiKey ?? false)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text("API Key")
                                .font(OpenCodeTheme.Typography.ui)
                                .foregroundStyle(Color.white.opacity(0.45))
                            Spacer(minLength: 8)
                            Text(providerHasKey ? L10n.t("已配置", "Configured") : L10n.t("未配置", "Not Set"))
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.42))
                        }
                        SecureField(providerHasKey ? L10n.t("已保存（留空则保持不变）", "Saved (leave blank to keep)") : L10n.t("输入 API Key", "Enter API Key"), text: $draftApiKey)
                            .textFieldStyle(.plain)
                            .font(OpenCodeTheme.Typography.mono)
                            .foregroundStyle(OpenCodeTheme.textStrong)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    if isPi {
                        piProtocolFormatSection
                    }

                    editField(
                        label: L10n.t("模型列表", "Models"),
                        text: $draftCustomModels,
                        mono: true,
                        help: L10n.t("该 Provider 下的自定义模型 ID（逗号分隔，如 qwen3-coder, deepseek-r1）", "Comma-separated custom model IDs (e.g. qwen3-coder, deepseek-r1)")
                    )
                }
                .padding(.vertical, 6)
            }
        } else {
            sectionCard(title: title) {
                VStack(alignment: .leading, spacing: 0) {
                    if editable.customProviders.isEmpty {
                        Text(L10n.t("尚未配置自定义 Provider，点击下方按钮新增", "No custom providers yet. Click below to add one"))
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(Color.white.opacity(0.42))
                            .padding(.vertical, 10)
                    } else {
                        ForEach(Array(editable.customProviders.enumerated()), id: \.element.id) { index, provider in
                            Button {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    selectedProviderId = provider.id
                                    draftProviderId = provider.id
                                    draftBaseUrl = provider.baseUrl ?? ""
                                    draftApiType = (provider.apiType?.isEmpty == false) ? provider.apiType! : "openai-completions"
                                    draftCustomModels = provider.models.joined(separator: ", ")
                                    draftApiKey = ""
                                    providerTestResult = nil
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(provider.hasApiKey ? Color(red: 0.45, green: 0.84, blue: 0.56) : Color.white.opacity(0.24))
                                                .frame(width: 6, height: 6)

                                            Text(provider.id)
                                                .font(OpenCodeTheme.Typography.uiSemibold)
                                                .foregroundStyle(OpenCodeTheme.textStrong)

                                            if let apiType = provider.apiType, !apiType.isEmpty {
                                                Text(shortProtocolLabel(apiType))
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(Color.white.opacity(0.48))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1.5)
                                                    .background(Color.white.opacity(0.06), in: Capsule())
                                            }
                                        }

                                        Text(provider.baseUrl ?? L10n.t("未设置 Base URL", "Base URL not set"))
                                            .font(OpenCodeTheme.Typography.microMono)
                                            .foregroundStyle(Color.white.opacity(0.40))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer(minLength: 6)

                                    HStack(spacing: 6) {
                                        if !provider.models.isEmpty {
                                            Text(L10n.t("\(provider.models.count) 模型", "\(provider.models.count) models"))
                                                .font(OpenCodeTheme.Typography.micro)
                                                .foregroundStyle(Color.white.opacity(0.45))
                                        }
                                        Text(provider.hasApiKey ? L10n.t("已配置", "Configured") : L10n.t("未配 Key", "No Key"))
                                            .font(OpenCodeTheme.Typography.micro)
                                            .foregroundStyle(provider.hasApiKey ? Color.white.opacity(0.45) : Color(red: 0.96, green: 0.68, blue: 0.42))
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.28))
                                    }
                                }
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if index < editable.customProviders.count - 1 {
                                divider()
                            }
                        }
                    }

                    divider()

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            selectedProviderId = "__new__"
                            draftProviderId = ""
                            draftBaseUrl = ""
                            draftApiType = "openai-completions"
                            draftCustomModels = ""
                            draftApiKey = ""
                            providerTestResult = nil
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 12))
                            Text(L10n.t("新增 Provider", "Add Provider"))
                                .font(OpenCodeTheme.Typography.uiMedium)
                        }
                        .foregroundStyle(Color.white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 7)
                }
            }
        }
    }

    private func editField(label: String, text: Binding<String>, mono: Bool, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(label)
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(Color.white.opacity(0.45))
                if let help, !help.isEmpty {
                    InfoHelpBadge(text: help, activeHelpTip: $activeHelpTip)
                }
            }
            TextField(label, text: text)
                .textFieldStyle(.plain)
                .font(mono ? OpenCodeTheme.Typography.mono : OpenCodeTheme.Typography.body)
                .foregroundStyle(OpenCodeTheme.textStrong)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    /// Selection row; optionally allows free-text custom ID input underneath (e.g. custom API models).
    private func choiceSelectRow(
        label: String,
        selection: Binding<String>,
        choices: [String],
        icon: String,
        allowCustomInput: Bool = false
    ) -> some View {
        let displayValue = selection.wrappedValue.isEmpty ? L10n.t("默认", "Default") : selection.wrappedValue
        let pickerId = "choice:\(label)"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                settingLabel(label)

                Spacer(minLength: 8)

                if choices.isEmpty {
                    TextField(L10n.t("留空默认", "Leave blank for default"), text: selection)
                        .textFieldStyle(.plain)
                        .font(OpenCodeTheme.Typography.mono)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .padding(.horizontal, 10)
                        .frame(width: 150, height: 28)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    AnchoredSelectCapsule(
                        pickerId: pickerId,
                        label: displayValue,
                        isOpen: activePicker?.id == pickerId
                    ) { anchorRect in
                        if activePicker?.id == pickerId {
                            withAnimation(.easeOut(duration: 0.14)) { activePicker = nil }
                            return
                        }
                        let options = choices.map { AgentModeOption(id: $0, label: $0) }
                        withAnimation(.easeOut(duration: 0.14)) {
                            activePicker = UserCenterPickerState(
                                id: pickerId,
                                anchorRect: anchorRect,
                                options: options,
                                selectedId: selection.wrappedValue,
                                iconForId: { _ in icon },
                                onSelect: { option in
                                    selection.wrappedValue = option.id
                                }
                            )
                        }
                    }
                }
            }
            .frame(height: Self.configRowHeight)

            if allowCustomInput && !choices.isEmpty {
                TextField(L10n.t("或输入自定义模型 ID（如 provider/model）", "Or enter custom model ID (e.g. provider/model)"), text: selection)
                    .textFieldStyle(.plain)
                    .font(OpenCodeTheme.Typography.mono)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .padding(.bottom, 7)
            }
        }
    }

    @ViewBuilder
    private func settingLabel(_ text: String, help helpText: String? = nil) -> some View {
        HStack(spacing: 4) {
            Text(text)
                .font(OpenCodeTheme.Typography.body)
                .foregroundStyle(Color.white.opacity(0.86))
                .lineLimit(1)
            if let helpText, !helpText.isEmpty {
                InfoHelpBadge(text: helpText, activeHelpTip: $activeHelpTip)
            }
        }
    }

    @ViewBuilder
    private func agentSettingRow(_ setting: AgentEditableSettingInfo) -> some View {
        let binding = Binding<String>(
            get: { draftSettings[setting.key] ?? setting.value },
            set: { draftSettings[setting.key] = $0 }
        )

        if setting.kind == "toggle" {
            let boolBinding = Binding<Bool>(
                get: { binding.wrappedValue == "true" },
                set: { binding.wrappedValue = $0 ? "true" : "false" }
            )
            HStack(spacing: 10) {
                settingLabel(setting.label, help: setting.description)
                Spacer(minLength: 8)
                Toggle("", isOn: boolBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .frame(height: Self.configRowHeight)
        } else if setting.kind == "select" {
            let currentVal = binding.wrappedValue
            let currentLabel = setting.choices.first(where: { $0.value == currentVal })?.label
                ?? (currentVal.isEmpty ? L10n.t("默认", "Default") : currentVal)
            let pickerId = "setting:\(setting.key)"
            HStack(spacing: 10) {
                settingLabel(setting.label, help: setting.description)
                Spacer(minLength: 8)
                AnchoredSelectCapsule(
                    pickerId: pickerId,
                    label: currentLabel,
                    isOpen: activePicker?.id == pickerId
                ) { anchorRect in
                    if activePicker?.id == pickerId {
                        withAnimation(.easeOut(duration: 0.14)) { activePicker = nil }
                        return
                    }
                    let options = setting.choices.map {
                        AgentModeOption(id: $0.value, label: $0.label)
                    }
                    withAnimation(.easeOut(duration: 0.14)) {
                        activePicker = UserCenterPickerState(
                            id: pickerId,
                            anchorRect: anchorRect,
                            options: options,
                            selectedId: currentVal,
                            iconForId: { _ in iconForSetting(setting.key) },
                            onSelect: { option in
                                binding.wrappedValue = option.id
                            }
                        )
                    }
                }
            }
            .frame(height: Self.configRowHeight)
        } else {
            HStack(spacing: 10) {
                settingLabel(setting.label, help: setting.description)
                Spacer(minLength: 8)
                TextField(setting.placeholder ?? setting.label, text: binding)
                    .textFieldStyle(.plain)
                    .font(OpenCodeTheme.Typography.mono)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .padding(.horizontal, 10)
                    .frame(width: 136, height: 28)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .frame(height: Self.configRowHeight)
        }
    }

    private func iconForSetting(_ key: String) -> String {
        switch key {
        case "env.authVar", "preferred_auth_method", "selectedAuthType", "apiKeyVar":
            return "person.badge.key"
        case "wire_api", "provider_id", "api_type":
            return "cable.connector"
        case "defaultProvider":
            return "server.rack"
        case "default_agent":
            return "person.2"
        case "permissions.defaultMode", "approval_policy", "approvalMode":
            return "hand.raised"
        case "alwaysThinkingEnabled", "small_model", "weak-model", "general.previewFeatures", "custom_models", "review_model":
            return "sparkles"
        case "autoCompactEnabled", "model_auto_compact_token_limit", "model_context_window", "compaction.enabled", "compaction.auto":
            return "arrow.down.right.and.arrow.up.left"
        case "language", "share":
            return "globe"
        case "sandbox_mode", "sandbox.mode":
            return "shield"
        case "sandbox.networkAccess":
            return "network"
        case "approvals_reviewer", "auto-lint", "general.checkpointing.enabled":
            return "checkmark.shield"
        case "web_search", "autoAcceptWebSearch":
            return "magnifyingglass"
        case "personality", "hints", "banner":
            return "text.bubble"
        case "theme", "editor.vimMode", "general.vimMode", "edit-format":
            return "paintbrush"
        case "notifications":
            return "bell"
        case "autoupdate", "auto-commits":
            return "arrow.triangle.2.circlepath"
        case "stream", "steeringMode", "followUpMode":
            return "bolt"
        case "hideThinkingBlock", "quietStartup":
            return "eye.slash"
        case "env.ANTHROPIC_DEFAULT_HAIKU_MODEL",
             "env.ANTHROPIC_DEFAULT_SONNET_MODEL",
             "env.ANTHROPIC_DEFAULT_OPUS_MODEL":
            return "cpu"
        case "env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC":
            return "eye.slash"
        default:
            return "slider.horizontal.3"
        }
    }

    private var generalLanguageSection: some View {
        let currentLang = AppLanguage.from(state.config.appLanguage)
        let pickerId = "app:language"
        return sectionCard(title: L10n.t("通用", "General")) {
            HStack(spacing: 10) {
                settingLabel(
                    L10n.t("界面语言", "Language"),
                    help: L10n.t("切换 Mochi 界面显示语言（支持跟随系统、简体中文与英文）", "Switch Mochi UI display language (Follow System, Simplified Chinese, or English)")
                )
                Spacer(minLength: 8)
                AnchoredSelectCapsule(
                    pickerId: pickerId,
                    label: currentLang.displayName,
                    isOpen: activePicker?.id == pickerId
                ) { anchorRect in
                    if activePicker?.id == pickerId {
                        withAnimation(.easeOut(duration: 0.14)) { activePicker = nil }
                        return
                    }
                    let options = AppLanguage.allCases.map { lang in
                        AgentModeOption(id: lang.rawValue, label: lang.displayName)
                    }
                    withAnimation(.easeOut(duration: 0.14)) {
                        activePicker = UserCenterPickerState(
                            id: pickerId,
                            anchorRect: anchorRect,
                            options: options,
                            selectedId: currentLang.rawValue,
                            iconForId: { _ in "globe" },
                            onSelect: { option in
                                state.setAppLanguage(AppLanguage.from(option.id))
                            }
                        )
                    }
                }
            }
            .frame(height: Self.configRowHeight)
        }
    }

    private func divider() -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
    }

    private func readonlyConfigRows(for binding: AgentAccountBindingInfo) -> [AgentAccountDetailRow] {
        let skip: Set<String> = [
            "套餐", "Plan", "账号", "Account", "有效期至", "Expires", "套餐类型", "Plan Type",
            "Base URL", "连通性", "Connectivity", "可用模型", "Available Models", "Provider",
            "ChatGPT 套餐（登录态）", "ChatGPT Plan (Session)", "Claude 订阅（登录态）", "Claude Subscription (Session)", "所属组织", "Organization",
            "默认模型", "Default Model", "思考强度", "Thinking Effort", "推理强度", "Reasoning Effort", "接入方式", "Connection Method", "API Key",
            "认证偏好", "Auth Preference", "自动压缩阈值", "Auto Compact Limit", "轻量模型", "Lightweight Model", "辅助模型", "Aux Model", "编辑格式", "Edit Format",
            "OAuth Provider", "API Provider", "认证类型", "Auth Type", "审批策略", "Approval Policy", "沙箱模式", "Sandbox Mode",
        ]
        return binding.details.filter {
            !skip.contains($0.label)
                && !$0.label.contains("ChatGPT")
                && !$0.label.contains("Claude 订阅")
                && !$0.label.contains("Claude Subscription")
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.45))
                .padding(.horizontal, 2)
            content()
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func rowsList(_ rows: [AgentAccountDetailRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                detailRow(label: row.label, value: row.value)
                if index < rows.count - 1 {
                    divider()
                }
            }
        }
    }

    private func infoRows(for binding: AgentAccountBindingInfo) -> [AgentAccountDetailRow] {
        var rows: [AgentAccountDetailRow] = []
        if let email = binding.emailMasked, !email.isEmpty {
            rows.append(.init(label: L10n.t("账号", "Account"), value: email))
        }
        if let accountId = binding.accountIdMasked, !accountId.isEmpty {
            rows.append(.init(label: "Account", value: accountId))
        }
        if let until = binding.subscriptionActiveUntil, !until.isEmpty {
            rows.append(.init(label: L10n.t("有效期至", "Expires"), value: String(until.prefix(10))))
        }
        if let planType = binding.planType, !planType.isEmpty {
            rows.append(.init(label: L10n.t("套餐类型", "Plan Type"), value: planType))
        }
        for detail in binding.details where detail.label.contains("ChatGPT")
            || detail.label.contains("Claude 订阅") || detail.label.contains("Claude Subscription")
            || detail.label == "所属组织" || detail.label == "Organization"
            || detail.label == "OAuth Provider"
            || detail.label == "API Provider" {
            rows.append(detail)
        }
        return rows
    }

    private func detailRow(label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(OpenCodeTheme.Typography.body)
                .foregroundStyle(Color.white.opacity(0.5))
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.86))
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
        }
        .frame(height: Self.configRowHeight)
    }

    private func limitRow(_ limit: AgentUsageLimitInfo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(limit.label)
                    .font(OpenCodeTheme.Typography.micro)
                    .foregroundStyle(Color.white.opacity(0.55))
                if let resetText = formattedResetTime(limit.resetsAt) {
                    Text(L10n.t("· \(resetText)重置", "· Resets \(resetText)"))
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.32))
                }
                Spacer()
                Text(limitValueText(limit))
                    .font(OpenCodeTheme.Typography.microMono)
                    .foregroundStyle(Color.white.opacity(0.42))
                    .monospacedDigit()
            }
            if let progress = limit.progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        if progress > 0 {
                            Capsule()
                                .fill(Color.white.opacity(0.45))
                                .frame(width: max(4, geo.size.width * min(1, progress)))
                        }
                    }
                }
                .frame(height: 3)
            }
        }
    }

    private func formattedResetTime(_ iso: String?) -> String? {
        guard let iso, !iso.isEmpty else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "MM/dd"
        return formatter.string(from: date)
    }

    // MARK: - Helpers

    private func connectionMethodLabel(for binding: AgentAccountBindingInfo) -> String {
        if let method = binding.details.first(where: { $0.label == "接入方式" || $0.label == "Connection Method" })?.value,
           !method.isEmpty {
            return method
        }
        return binding.kindLabel
    }

    private func connectionSummaryDetail(for binding: AgentAccountBindingInfo, excluding methodText: String) -> String {
        if let local = binding.localApi {
            let host = local.baseUrl
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
            return host.isEmpty ? local.statusLabel : "\(host) (\(local.statusLabel))"
        }
        if let model = binding.details.first(where: { $0.label == "默认模型" || $0.label == "Default Model" })?.value,
           !model.isEmpty, model != methodText {
            return model
        }
        if let provider = binding.details.first(where: { $0.label == "API Provider" || $0.label == "OAuth Provider" })?.value,
           !provider.isEmpty, provider != methodText {
            return provider
        }
        if let plan = binding.planName, !plan.isEmpty, plan != "本地 API", plan != "Local API", plan != methodText {
            return plan
        }
        return ""
    }

    private func bannerPlanOrStatus(for binding: AgentAccountBindingInfo) -> String {
        if let local = binding.localApi { return local.statusLabel }
        if let plan = binding.planName, !plan.isEmpty, plan != "本地 API", plan != "Local API" { return plan }
        return ""
    }

    private func heroPlan(for binding: AgentAccountBindingInfo) -> String {
        if binding.kind == "local_api" { return L10n.t("本地 API", "Local API") }
        if let plan = binding.planName, !plan.isEmpty, plan != "本地 API", plan != "Local API" { return plan }
        return binding.kindLabel
    }

    private func statusLabel(for binding: AgentAccountBindingInfo) -> String {
        if let local = binding.localApi { return local.statusLabel }
        switch binding.kind {
        case "subscription": return L10n.t("已登录", "Signed In")
        case "api_key": return L10n.t("已配置", "Configured")
        case "unauthenticated": return L10n.t("未绑定", "Not Connected")
        default: return binding.kindLabel
        }
    }

    private func statusColor(for binding: AgentAccountBindingInfo) -> Color {
        if let local = binding.localApi { return localApiStatusColor(local) }
        switch binding.kind {
        case "subscription", "api_key":
            return Color(red: 0.45, green: 0.82, blue: 0.55)
        case "unauthenticated":
            return Color.white.opacity(0.28)
        default:
            return Color.white.opacity(0.35)
        }
    }

    private func localApiStatusColor(_ local: AgentLocalApiInfo) -> Color {
        switch local.statusLabel {
        case "在线", "Online": return Color(red: 0.45, green: 0.82, blue: 0.55)
        case "需鉴权", "Auth Required": return Color(red: 0.95, green: 0.72, blue: 0.35)
        case "服务异常", "Service Error": return Color(red: 0.95, green: 0.45, blue: 0.42)
        default: return Color.white.opacity(0.35)
        }
    }

    private func limitValueText(_ limit: AgentUsageLimitInfo) -> String {
        if limit.unit == "%", let used = limit.used {
            return L10n.t("已用 \(formatNumber(used))%", "\(formatNumber(used))% used")
        }
        let unit = limit.unit.map { " \($0)" } ?? ""
        if let used = limit.used, let max = limit.limit {
            return "\(formatNumber(used)) / \(formatNumber(max))\(unit)"
        }
        if let max = limit.limit { return L10n.t("上限 \(formatNumber(max))\(unit)", "Limit \(formatNumber(max))\(unit)") }
        if let used = limit.used { return "\(formatNumber(used))\(unit)" }
        if let remaining = limit.remaining { return L10n.t("剩余 \(formatNumber(remaining))\(unit)", "\(formatNumber(remaining))\(unit) left") }
        return "—"
    }

    private func formatNumber(_ value: Double) -> String {
        if value >= 1000 {
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.maximumFractionDigits = 0
            return formatter.string(from: NSNumber(value: value)) ?? String(Int(value))
        }
        if value.rounded() == value { return String(Int(value)) }
        return String(format: "%.1f", value)
    }

    @ViewBuilder
    private func InfoHelpBadge(
        text: String,
        activeHelpTip: Binding<UserCenterHelpTipState?>
    ) -> some View {
        InfoHelpBadgeView(text: text, activeHelpTip: activeHelpTip)
    }
}

private struct InfoHelpBadgeView: View {
    let text: String
    @Binding var activeHelpTip: UserCenterView.UserCenterHelpTipState?
    @State private var frameInSpace: CGRect = .zero
    @State private var isHovered: Bool = false

    var body: some View {
        let isShowing = activeHelpTip?.text == text && activeHelpTip?.anchorRect == frameInSpace

        Image(systemName: "exclamationmark.circle")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.white.opacity(isHovered || isShowing ? 0.72 : 0.34))
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { frameInSpace = geo.frame(in: .named("userCenterSpace")) }
                        .onChange(of: geo.frame(in: .named("userCenterSpace"))) { newFrame in
                            frameInSpace = newFrame
                        }
                }
            )
            .onHover { hovering in
                isHovered = hovering
                withAnimation(.easeOut(duration: 0.12)) {
                    if hovering {
                        activeHelpTip = .init(text: text, anchorRect: frameInSpace)
                    } else if activeHelpTip?.text == text {
                        activeHelpTip = nil
                    }
                }
            }
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.12)) {
                    if isShowing {
                        activeHelpTip = nil
                    } else {
                        activeHelpTip = .init(text: text, anchorRect: frameInSpace)
                    }
                }
            }
    }
}

/// Action / select capsule matching composer “默认 ▴▾” scale: 28pt, no stroke.
@ViewBuilder
private func userCenterActionCapsule(
    title: String,
    foreground: Color = Color.white.opacity(0.82),
    chevron: String? = nil,
    emphasized: Bool = false
) -> some View {
    HStack(spacing: 5) {
        Text(title)
            .font(OpenCodeTheme.Typography.uiMedium)
            .foregroundStyle(foreground)
            .lineLimit(1)
        if let chevron {
            Image(systemName: chevron)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.42))
        }
    }
    .padding(.horizontal, 10)
    .frame(height: 28)
    .background(
        Color.white.opacity(emphasized ? 0.14 : 0.08),
        in: Capsule()
    )
}

/// Capsule selector aligned with the composer bar scale (28pt height, 12pt medium).
private struct AnchoredSelectCapsule: View {
    let pickerId: String
    let label: String
    let isOpen: Bool
    let onOpen: (CGRect) -> Void

    @State private var frameInSpace: CGRect = .zero

    var body: some View {
        Button {
            onOpen(frameInSpace)
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(OpenCodeTheme.Typography.uiMedium)
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 150)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.42))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                Color.white.opacity(isOpen ? 0.14 : 0.08),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { frameInSpace = geo.frame(in: .named("userCenterSpace")) }
                    .onChange(of: geo.frame(in: .named("userCenterSpace"))) { newFrame in
                        frameInSpace = newFrame
                    }
            }
        )
    }
}

/// Compact circular progress ring for in-app CLI download & installation.
private struct CircularInstallProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.16), lineWidth: 2)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0.04, progress))))
                .stroke(
                    Color(red: 0.45, green: 0.84, blue: 0.56),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 13, height: 13)
    }
}

/// Compact header trigger matching the left tab capsule language.
struct UserCenterHeaderButton: View {
    @ObservedObject private var state = AgentState.shared

    var body: some View {
        Button {
            state.toggleUserCenter()
        } label: {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(state.showUserCenter ? Color.white : Color.white.opacity(0.82))
                .frame(width: 30, height: 30)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(state.showUserCenter ? 0.14 : 0.0))
                )
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6, height: 6)
                        .offset(x: -5, y: 5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(state.showUserCenter ? L10n.t("关闭用户中心", "Close User Center") : L10n.t("用户中心", "User Center"))
    }

    private var statusDotColor: Color {
        guard let active = state.accountCenter.activeBinding ?? state.accountCenter.boundBindings.first else {
            return Color.white.opacity(0.25)
        }
        if let local = active.localApi {
            switch local.statusLabel {
            case "在线", "Online": return Color(red: 0.45, green: 0.82, blue: 0.55)
            case "需鉴权", "Auth Required": return Color(red: 0.95, green: 0.72, blue: 0.35)
            case "服务异常", "离线", "Service Error", "Offline": return Color(red: 0.95, green: 0.45, blue: 0.42)
            default: break
            }
        }
        switch active.kind {
        case "subscription", "api_key", "local_api":
            return Color(red: 0.45, green: 0.82, blue: 0.55)
        default:
            return Color.white.opacity(0.28)
        }
    }
}
