import AppKit
import SwiftUI

/// Compact header trigger placed to the left of UserCenterHeaderButton.
struct ExtensionCenterHeaderButton: View {
    @ObservedObject private var state = AgentState.shared

    var body: some View {
        Button {
            state.toggleExtensionCenter()
        } label: {
            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(state.showExtensionCenter ? Color.white : Color.white.opacity(0.82))
                .frame(width: 30, height: 30)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(state.showExtensionCenter ? 0.14 : 0.0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(state.showExtensionCenter ? L10n.t("关闭扩展中心", "Close Extensions") : L10n.t("扩展中心 (Skills · Plugins · MCP)", "Extensions (Skills · Plugins · MCP)"))
    }
}

/// Extension Center matching Mochi's pitch-black oc-2 dark design language.
struct ExtensionCenterView: View {
    @ObservedObject private var state = AgentState.shared
    @State private var selectedAgentId: String = ""
    @State private var showCustomForm: Bool = false
    @State private var showAgentPicker: Bool = false
    @State private var capabilities: AgentExtensionCapabilities? = nil
    @State private var selectedScope: ExtensionScope = .user

    private struct AgentChoice: Identifiable {
        let id: String
        let name: String
    }

    private var agentChoices: [AgentChoice] {
        var seen = Set<String>()
        var list: [AgentChoice] = []
        for agent in state.discoveredAgents {
            let norm = AppConfig.normalizeProviderId(agent.id)
            if !seen.contains(norm) {
                seen.insert(norm)
                list.append(AgentChoice(id: norm, name: agent.name))
            }
        }
        let defaults: [(String, String)] = [
            ("claude-code", "Claude Code"),
            ("codex", "Codex"),
            ("opencode", "OpenCode"),
            ("antigravity", "Antigravity"),
            ("cursor", "Cursor"),
            ("pi", "Pi"),
        ]
        for (id, name) in defaults where !seen.contains(id) {
            seen.insert(id)
            list.append(AgentChoice(id: id, name: name))
        }
        return list
    }

    private var activeAgent: AgentChoice {
        let target = selectedAgentId.isEmpty
            ? AppConfig.normalizeProviderId(state.config.activeProviderId)
            : selectedAgentId
        return agentChoices.first(where: { $0.id == target })
            ?? agentChoices.first
            ?? AgentChoice(id: "claude-code", name: "Claude Code")
    }

    private var hasProjectWorkspace: Bool {
        !state.config.workspacePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 6) {
                topToolbar(activeAgent)
                    .padding(.horizontal, 6)

                ExtensionManagerView(
                    agentId: activeAgent.id,
                    agentName: activeAgent.name,
                    cwd: state.config.workspacePath,
                    selectedScope: $selectedScope,
                    showCustomForm: $showCustomForm,
                    onCapabilitiesUpdate: { caps in
                        self.capabilities = caps
                    }
                )
                .id(activeAgent.id)
                .transition(.opacity)
            }
            .padding(.top, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if showAgentPicker {
                Color.black.opacity(0.001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.12)) {
                            showAgentPicker = false
                        }
                    }

                agentPickerDropdown(activeAgent)
                    .padding(.leading, 6)
                    .padding(.top, 37)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: selectedAgentId)
        .onAppear {
            if selectedAgentId.isEmpty {
                selectedAgentId = AppConfig.normalizeProviderId(state.config.activeProviderId)
            }
        }
        .onChange(of: selectedAgentId) {
            showCustomForm = false
            showAgentPicker = false
            capabilities = nil
        }
    }

    // MARK: - Top Toolbar (Matches UserCenterView Surface & Capsule Scale)

    private func topToolbar(_ agent: AgentChoice) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    showAgentPicker.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    AgentBrandIconView(providerId: agent.id, size: 16)
                    Text(agent.name)
                        .font(OpenCodeTheme.Typography.uiSemibold)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    Color.white.opacity(showAgentPicker ? 0.11 : 0.05),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .fixedSize()

            capabilityStrip(agent)

            Spacer(minLength: 6)

            if hasProjectWorkspace {
                scopeSegmentedControl
            }

            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    showCustomForm.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: showCustomForm ? "chevron.up" : "plus")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(showCustomForm ? L10n.t("收起", "Collapse") : L10n.t("自定义", "Custom"))
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(showCustomForm ? OpenCodeTheme.textStrong : Color.white.opacity(0.82))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    Color.white.opacity(showCustomForm ? 0.13 : 0.05),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
    }

    private func capabilityStrip(_ agent: AgentChoice) -> some View {
        let supportsSkill = capabilities?.supportsSkill ?? true
        let supportsPlugin = capabilities?.supportsPlugin ?? (agent.id != "codex")
        let supportsMcp = capabilities?.supportsMcp ?? true
        return HStack(spacing: 7) {
            capabilityTag("Skills", supported: supportsSkill)
            if supportsPlugin {
                capabilityTag("Plugins", supported: true)
            }
            capabilityTag("MCP", supported: supportsMcp)
        }
        .padding(.leading, 2)
    }

    private func capabilityTag(_ label: String, supported: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(supported ? Color(red: 0.45, green: 0.84, blue: 0.56) : Color.white.opacity(0.24))
                .frame(width: 5.5, height: 5.5)
            Text(label)
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(supported ? Color.white.opacity(0.62) : Color.white.opacity(0.32))
        }
    }

    private var scopeSegmentedControl: some View {
        HStack(spacing: 2) {
            scopePill(.user, label: L10n.t("全局", "Global"))
            scopePill(.project, label: L10n.t("项目", "Project"))
        }
        .padding(3)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func scopePill(_ scope: ExtensionScope, label: String) -> some View {
        let active = selectedScope == scope
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                selectedScope = scope
            }
        } label: {
            Text(label)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(active ? OpenCodeTheme.textStrong : Color.white.opacity(0.45))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    active ? Color.white.opacity(0.11) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    private func agentPickerDropdown(_ active: AgentChoice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(agentChoices) { choice in
                let isSelected = choice.id == active.id
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selectedAgentId = choice.id
                        showAgentPicker = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        AgentBrandIconView(providerId: choice.id, size: 16)
                        Text(choice.name)
                            .font(OpenCodeTheme.Typography.uiMedium)
                            .foregroundStyle(isSelected ? OpenCodeTheme.textStrong : Color.white.opacity(0.75))
                        Spacer(minLength: 12)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color(red: 0.45, green: 0.84, blue: 0.56))
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(
                        isSelected ? Color.white.opacity(0.09) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(width: 186)
        .background(OpenCodeTheme.surfaceBase, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
    }
}

/// Per-agent Extension Manager (Skills, Plugins, MCP) in Mochi's oc-2 dark style.
struct ExtensionManagerView: View {
    private static let edgeFadeHeight: CGFloat = 12

    let agentId: String
    let agentName: String
    let cwd: String?
    @Binding var selectedScope: ExtensionScope
    @Binding var showCustomForm: Bool
    var onCapabilitiesUpdate: ((AgentExtensionCapabilities) -> Void)? = nil

    private enum ViewFilter: String, Equatable {
        case all
        case skill
        case plugin
        case mcp
        case installed
    }

    @State private var response: ExtensionCatalogResponse?
    @State private var catalogItems: [CatalogExtensionItem] = []
    @State private var nextCursor: String? = nil
    @State private var nextSkillPage: Int? = nil
    @State private var nextPluginPage: Int? = nil
    @State private var isLoadingMore: Bool = false
    @State private var isLoading: Bool = false
    @State private var searchText: String = ""
    @State private var activeFilter: ViewFilter = .all
    @State private var busyKey: String?
    @State private var hoveredKey: String?
    @State private var statusBanner: (ok: Bool, text: String)?
    @State private var inspectedItem: CatalogExtensionItem? = nil
    @State private var loadToken: UUID = UUID()

    // Custom install form
    @State private var customCategory: ExtensionCategory = .skill
    @State private var customId: String = ""
    @State private var customSource: String = ""
    @State private var customMcpTransport: String = "stdio"
    @State private var customMcpCommand: String = "npx"
    @State private var customMcpArgs: String = ""
    @State private var customMcpUrl: String = ""
    @State private var customMcpEnv: String = ""

    private var cleanCwd: String? {
        let trimmed = (cwd ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var apiCategory: String {
        switch activeFilter {
        case .skill: return "skill"
        case .plugin: return "plugin"
        case .mcp: return "mcp"
        case .all, .installed: return "all"
        }
    }

    private var filteredInstalledItems: [InstalledExtensionItem] {
        let items = response?.installed ?? []
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter {
            $0.name.lowercased().contains(q)
                || $0.description.lowercased().contains(q)
                || $0.source.lowercased().contains(q)
        }
    }

    private let gridColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let item = inspectedItem {
                detailInspector(item)
                    .padding(.horizontal, 6)
                    .transition(.opacity)
            } else {
                searchAndFilterBar
                    .padding(.horizontal, 6)

                if let banner = statusBanner {
                    statusRow(ok: banner.ok, text: banner.text)
                        .padding(.horizontal, 6)
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        Color.clear.frame(height: 4)

                        if showCustomForm {
                            customInstallCard
                        }

                        if isLoading && (response == nil || catalogItems.isEmpty) && activeFilter != .installed {
                            loadingStateView
                        } else if activeFilter == .installed {
                            installedGridSection(filteredInstalledItems)
                        } else if response != nil {
                            if let caps = response?.capabilities,
                               !caps.supportsPlugin,
                               let note = caps.pluginNote,
                               !note.isEmpty,
                               activeFilter == .all {
                                capabilityNoticeBanner(note)
                            }
                            catalogGridSection(catalogItems)
                        } else {
                            retryStateCard
                        }

                        Color.clear.frame(height: Self.edgeFadeHeight)
                    }
                    .padding(.horizontal, 6)
                }
                .mask(
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: 6)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.edgeFadeHeight)
                    }
                )
            }
        }
        .animation(.easeOut(duration: 0.15), value: inspectedItem?.uniqueKey)
        .task(id: "\(agentId)|\(apiCategory)|\(searchText)") {
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled else { return }
            }
            await loadCatalog()
        }
    }

    // MARK: - Search & Segmented Filter Bar

    private var searchAndFilterBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.42))
                TextField(L10n.t("搜索 Skill / Plugin / MCP（支持中英文）…", "Search Skills / Plugins / MCP…"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .onSubmit {
                        Task { await loadCatalog() }
                    }
                if isLoading {
                    ProgressView().controlSize(.mini)
                } else if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        Task { await loadCatalog() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    filterSegment(.all, title: L10n.t("全部", "All"))
                    filterSegment(.skill, title: "Skills")
                    if response?.capabilities.supportsPlugin != false {
                        filterSegment(.plugin, title: "Plugins")
                    }
                    filterSegment(.mcp, title: "MCP")
                }
                .padding(3)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                installedSegmentButton(count: response?.installed.count ?? 0)
            }
        }
    }

    private func filterSegment(_ filter: ViewFilter, title: String) -> some View {
        let active = activeFilter == filter
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                activeFilter = filter
            }
        } label: {
            Text(title)
                .font(OpenCodeTheme.Typography.uiMedium)
                .foregroundStyle(active ? OpenCodeTheme.textStrong : Color.white.opacity(0.48))
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(
                    active ? Color.white.opacity(0.11) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func installedSegmentButton(count: Int) -> some View {
        let active = activeFilter == .installed
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                activeFilter = active ? .all : .installed
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(count > 0 ? Color(red: 0.45, green: 0.84, blue: 0.56) : Color.white.opacity(0.25))
                    .frame(width: 5.5, height: 5.5)
                Text(L10n.t("已安装", "Installed"))
                    .font(OpenCodeTheme.Typography.uiMedium)
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(active ? 0.82 : 0.52))
                }
            }
            .foregroundStyle(active ? OpenCodeTheme.textStrong : Color.white.opacity(0.68))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                Color.white.opacity(active ? 0.11 : 0.05),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: - Loading & Notices

    private var loadingStateView: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(L10n.t("正在加载 \(agentName) 扩展市场…", "Loading \(agentName) marketplace…"))
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 36)
    }

    private var retryStateCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 16))
                .foregroundStyle(OpenCodeTheme.textWeak)
            Text(L10n.t("加载未完成或网络超时", "Loading incomplete or timed out"))
                .font(OpenCodeTheme.Typography.uiMedium)
                .foregroundStyle(OpenCodeTheme.textStrong.opacity(0.85))
            Button {
                Task { await loadCatalog() }
            } label: {
                Text(L10n.t("重新加载", "Reload"))
                    .font(OpenCodeTheme.Typography.microSemibold)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(Color.white.opacity(0.09), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func capabilityNoticeBanner(_ note: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(Color(red: 0.95, green: 0.72, blue: 0.35))
            Text(note)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(Color.white.opacity(0.68))
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func statusRow(ok: Bool, text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(ok ? Color(red: 0.45, green: 0.84, blue: 0.56) : Color(red: 0.95, green: 0.72, blue: 0.35))
            Text(text)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(Color.white.opacity(0.86))
                .lineLimit(2)
            Spacer()
            Button {
                statusBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.white.opacity(0.42))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            (ok ? Color(red: 0.45, green: 0.84, blue: 0.56) : Color(red: 0.95, green: 0.72, blue: 0.35)).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
    }

    // MARK: - Marketplace 2-Column Card Grid

    private func catalogGridSection(_ items: [CatalogExtensionItem]) -> some View {
        Group {
            if items.isEmpty {
                emptyStateCard(
                    icon: "magnifyingglass",
                    title: L10n.t("没有匹配的推荐扩展", "No matching extensions"),
                    subtitle: L10n.t("可尝试其他关键词，或点击右上角「自定义」直接安装", "Try another keyword or click Custom in the top-right")
                )
            } else {
                VStack(spacing: 8) {
                    LazyVGrid(columns: gridColumns, spacing: 8) {
                        ForEach(items, id: \.uniqueKey) { item in
                            catalogCard(item)
                        }
                    }

                    if hasNextPage {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(L10n.t("正在加载更多…", "Loading more…"))
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .onAppear {
                            Task { await triggerAutoLoadMore() }
                        }
                    }
                }
            }
        }
    }

    private func catalogCard(_ item: CatalogExtensionItem) -> some View {
        let rowKey = "install:\(item.uniqueKey)"
        let isHovered = hoveredKey == rowKey

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                extensionIconView(iconUrl: item.iconUrl, category: item.category, size: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .lineLimit(1)
                    Text(item.author ?? item.source)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(OpenCodeTheme.textWeak)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if item.installed {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .semibold))
                        Text(L10n.t("已安装", "Installed"))
                            .font(OpenCodeTheme.Typography.micro)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(Color(red: 0.45, green: 0.84, blue: 0.56))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Color(red: 0.45, green: 0.84, blue: 0.56).opacity(0.12), in: Capsule())
                } else {
                    Button {
                        Task { await installCatalogItem(item) }
                    } label: {
                        if busyKey == rowKey {
                            ProgressView().controlSize(.mini)
                                .frame(width: 44, height: 24)
                        } else {
                            Text(L10n.t("安装", "Install"))
                                .font(OpenCodeTheme.Typography.microSemibold)
                                .foregroundStyle(OpenCodeTheme.textStrong)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(
                                    Color.white.opacity(isHovered ? 0.15 : 0.09),
                                    in: Capsule()
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(busyKey != nil)
                }
            }

            Text(item.description.isEmpty ? L10n.t("暂无简介", "No description") : item.description)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(OpenCodeTheme.textBase)
                .lineSpacing(2)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)

            HStack(spacing: 5) {
                tagPill(item.category.displayName)
                if let author = item.author,
                   item.source != author,
                   !item.description.localizedCaseInsensitiveContains(item.source) {
                    Text(item.source)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(OpenCodeTheme.textWeak)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if isHovered {
                    Text(L10n.t("详情", "Details"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(OpenCodeTheme.textBase)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isHovered ? OpenCodeTheme.surfaceRaised : OpenCodeTheme.surfaceBaseHover,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onTapGesture {
            inspectedItem = item
        }
        .onHover { inside in
            hoveredKey = inside ? rowKey : (hoveredKey == rowKey ? nil : hoveredKey)
        }
    }

    // MARK: - Installed Extensions Grid

    private func installedGridSection(_ items: [InstalledExtensionItem]) -> some View {
        Group {
            if items.isEmpty {
                emptyStateCard(
                    icon: "puzzlepiece.extension",
                    title: searchText.isEmpty ? L10n.t("暂无已安装的扩展", "No installed extensions") : L10n.t("没有匹配的已安装扩展", "No matching installed extensions"),
                    subtitle: searchText.isEmpty ? L10n.t("前往「全部」发现并安装工具", "Browse All to discover and install tools") : L10n.t("尝试清空搜索词查看全部已安装扩展", "Clear search to see all installed extensions")
                )
            } else {
                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(items, id: \.uniqueKey) { item in
                        installedCard(item)
                    }
                }
            }
        }
    }

    private func installedCard(_ item: InstalledExtensionItem) -> some View {
        let rowKey = "uninstall:\(item.uniqueKey)"
        let isHovered = hoveredKey == rowKey

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                categoryIcon(item.category, size: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        tagPill(item.category.displayName)
                        tagPill(item.scope == .project ? L10n.t("项目", "Project") : L10n.t("全局", "Global"))
                    }
                }

                Spacer(minLength: 4)

                if item.removable {
                    Button {
                        Task { await uninstall(item) }
                    } label: {
                        if busyKey == rowKey {
                            ProgressView().controlSize(.mini)
                                .frame(width: 44, height: 24)
                        } else {
                            Text(L10n.t("卸载", "Uninstall"))
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color(red: 0.95, green: 0.45, blue: 0.42))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(
                                    Color(red: 0.95, green: 0.45, blue: 0.42).opacity(isHovered ? 0.18 : 0.12),
                                    in: Capsule()
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(busyKey != nil)
                } else {
                    Text(L10n.t("内置", "Built-in"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.42))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Color.white.opacity(0.06), in: Capsule())
                }
            }

            Text(item.description.isEmpty ? item.source : item.description)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(OpenCodeTheme.textBase)
                .lineSpacing(2)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)

            Text(item.location ?? item.source)
                .font(OpenCodeTheme.Typography.microMono)
                .foregroundStyle(OpenCodeTheme.textWeak)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isHovered ? OpenCodeTheme.surfaceRaised : OpenCodeTheme.surfaceBaseHover,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .onHover { inside in
            hoveredKey = inside ? rowKey : (hoveredKey == rowKey ? nil : hoveredKey)
        }
    }

    // MARK: - Detail Inspector View

    private func detailInspector(_ item: CatalogExtensionItem) -> some View {
        let rowKey = "install:\(item.uniqueKey)"
        let currentInstalled = catalogItems.first(where: { $0.uniqueKey == item.uniqueKey })?.installed ?? item.installed

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    inspectedItem = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(L10n.t("返回市场", "Back"))
                            .font(OpenCodeTheme.Typography.uiMedium)
                    }
                    .foregroundStyle(Color.white.opacity(0.68))
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                HStack(alignment: .center, spacing: 11) {
                    extensionIconView(iconUrl: item.iconUrl, category: item.category, size: 38)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.name)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(OpenCodeTheme.textStrong)
                            tagPill(item.category.displayName)
                        }
                        Text(item.source)
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(Color.white.opacity(0.45))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if currentInstalled {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                            Text(L10n.t("已安装", "Installed"))
                                .font(OpenCodeTheme.Typography.uiMedium)
                        }
                        .foregroundStyle(Color(red: 0.45, green: 0.84, blue: 0.56))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            Color(red: 0.45, green: 0.84, blue: 0.56).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                    } else {
                        Button {
                            Task { await installCatalogItem(item) }
                        } label: {
                            HStack(spacing: 5) {
                                if busyKey == rowKey {
                                    ProgressView().controlSize(.mini)
                                }
                                Text(busyKey == rowKey ? L10n.t("安装中…", "Installing…") : L10n.t("安装到 \(agentName)", "Install to \(agentName)"))
                                    .font(OpenCodeTheme.Typography.uiSemibold)
                            }
                            .foregroundStyle(OpenCodeTheme.textStrong)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(busyKey != nil)
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("简介", "Overview"))
                        .font(OpenCodeTheme.Typography.uiSemibold)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                    Text(item.description.isEmpty ? L10n.t("暂无详细说明", "No detailed description") : item.description)
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(OpenCodeTheme.textBase)
                        .lineSpacing(2.5)

                    if let specLine = specPreview(item) {
                        divider()
                        Text(L10n.t("安装规格", "Install Spec"))
                            .font(OpenCodeTheme.Typography.uiSemibold)
                            .foregroundStyle(OpenCodeTheme.textStrong)
                        Text(specLine)
                            .font(OpenCodeTheme.Typography.monoCompact)
                            .foregroundStyle(Color.white.opacity(0.75))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }

                    if item.repository != nil || item.homepage != nil {
                        divider()
                        HStack(spacing: 8) {
                            if let repo = item.repository, let url = URL(string: repo) {
                                linkButton(L10n.t("查看源码仓库", "View Source"), url: url, icon: "chevron.left.forwardslash.chevron.right")
                            }
                            if let home = item.homepage, let url = URL(string: home), home != item.repository {
                                linkButton(L10n.t("访问主页", "Homepage"), url: url, icon: "arrow.up.right")
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .padding(.bottom, 12)
        }
    }

    private func specPreview(_ item: CatalogExtensionItem) -> String? {
        if let skill = item.skillSource, !skill.isEmpty {
            return "skill: \(skill)"
        }
        if let plugin = item.pluginSpec, !plugin.isEmpty {
            return "plugin: \(plugin)"
        }
        if let mcp = item.mcpSpec {
            if mcp.transport == "stdio" {
                let cmd = mcp.command ?? ""
                let args = (mcp.args ?? []).joined(separator: " ")
                return "\(cmd) \(args)".trimmingCharacters(in: .whitespaces)
            } else if let url = mcp.url {
                return "\(mcp.transport.uppercased()): \(url)"
            }
        }
        return nil
    }

    private func linkButton(_ title: String, url: URL, icon: String) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(OpenCodeTheme.Typography.micro)
            }
            .foregroundStyle(Color.white.opacity(0.78))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Custom Install Card (UserCenterView sectionCard style)

    private var customInstallCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(L10n.t("自定义安装", "Custom Install"))
                    .font(OpenCodeTheme.Typography.uiSemibold)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                Spacer()
                ForEach(availableCustomCategories, id: \.self) { cat in
                    let active = customCategory == cat
                    Button {
                        customCategory = cat
                    } label: {
                        Text(cat.displayName)
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(active ? OpenCodeTheme.textStrong : Color.white.opacity(0.5))
                            .padding(.horizontal, 9)
                            .frame(height: 22)
                            .background(
                                active ? Color.white.opacity(0.12) : Color.white.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 34)

            divider()

            if customCategory == .skill {
                customField(L10n.t("名称 (可选)", "Name (Optional)"), text: $customId, placeholder: L10n.t("如 web-design-guidelines", "e.g. web-design-guidelines"))
                divider()
                customField("GitHub / URL", text: $customSource, placeholder: L10n.t("owner/repo@skill 或 raw URL", "owner/repo@skill or raw URL"))
            } else if customCategory == .plugin {
                customField(L10n.t("插件标识", "Plugin ID"), text: $customSource, placeholder: pluginPlaceholder)
            } else {
                customMcpFields
            }

            divider()

            customInstallSubmitButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder
    private var customMcpFields: some View {
        customField(L10n.t("MCP 名称", "MCP Name"), text: $customId, placeholder: L10n.t("如 context7 或 my-mcp", "e.g. context7 or my-mcp"))
        divider()
        HStack(spacing: 6) {
            Text(L10n.t("传输方式", "Transport"))
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.55))
            Spacer()
            ForEach(["stdio", "http"], id: \.self) { mode in
                let active = customMcpTransport == mode
                Button {
                    customMcpTransport = mode
                } label: {
                    Text(mode.uppercased())
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(active ? OpenCodeTheme.textStrong : Color.white.opacity(0.5))
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(
                            active ? Color.white.opacity(0.12) : Color.white.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 36)
        divider()
        if customMcpTransport == "stdio" {
            customField("Command", text: $customMcpCommand, placeholder: "npx / uvx / node")
            divider()
            customField("Args", text: $customMcpArgs, placeholder: "-y @upstash/context7-mcp@latest")
            divider()
            customField(L10n.t("Env (可选)", "Env (Optional)"), text: $customMcpEnv, placeholder: "API_KEY=xxx")
        } else {
            customField("URL", text: $customMcpUrl, placeholder: "https://mcp.example.com/mcp")
        }
    }

    private var customInstallSubmitButton: some View {
        let labelText = busyKey == "custom" ? L10n.t("正在安装…", "Installing…") : L10n.t("按 \(agentName) 协议安装", "Install for \(agentName)")
        return Button {
            Task { await performCustomInstall() }
        } label: {
            HStack(spacing: 5) {
                if busyKey == "custom" {
                    ProgressView().controlSize(.mini)
                }
                Text(labelText)
                    .font(OpenCodeTheme.Typography.uiSemibold)
            }
            .foregroundStyle(OpenCodeTheme.textStrong)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busyKey != nil)
        .padding(.vertical, 8)
    }

    private var availableCustomCategories: [ExtensionCategory] {
        var list: [ExtensionCategory] = [.skill]
        if response?.capabilities.supportsPlugin != false {
            list.append(.plugin)
        }
        list.append(.mcp)
        return list
    }

    private var pluginPlaceholder: String {
        switch AppConfig.normalizeProviderId(agentId) {
        case "claude-code": return "plugin-name@claude-plugins-official"
        case "opencode": return L10n.t("npm 包名或本地路径", "npm package or local path")
        case "pi": return L10n.t("npm:package 或 git:github.com/...", "npm:package or git:github.com/...")
        default: return "owner/repo"
        }
    }

    private func customField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 106, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(OpenCodeTheme.Typography.monoCompact)
                .foregroundStyle(OpenCodeTheme.textStrong)
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .frame(height: 36)
    }

    // MARK: - Helpers & Visual Atoms

    private func emptyStateCard(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.white.opacity(0.28))
            Text(title)
                .font(OpenCodeTheme.Typography.uiMedium)
                .foregroundStyle(OpenCodeTheme.textStrong.opacity(0.85))
            Text(subtitle)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(Color.white.opacity(0.42))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func divider() -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
    }

    private func extensionIconView(iconUrl: String?, category: ExtensionCategory, size: CGFloat) -> some View {
        let radius = max(5, size * 0.22)
        return CachedExtensionIconView(
            iconUrl: iconUrl,
            size: size,
            cornerRadius: radius,
            fallback: { categoryIcon(category, size: size) }
        )
    }

    private func categoryIcon(_ category: ExtensionCategory, size: CGFloat) -> some View {
        let iconName = categoryIconName(category)
        let radius = max(5, size * 0.22)
        return Image(systemName: iconName)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(OpenCodeTheme.iconStrong.opacity(0.85))
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func categoryIconName(_ category: ExtensionCategory) -> String {
        switch category {
        case .skill: return "bolt.fill"
        case .plugin: return "puzzlepiece.extension.fill"
        case .mcp: return "point.3.connected.trianglepath.dotted"
        }
    }

    private func tagPill(_ text: String) -> some View {
        Text(text)
            .font(OpenCodeTheme.Typography.micro)
            .foregroundStyle(OpenCodeTheme.textBase)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Pagination & API Actions

    private var hasNextPage: Bool {
        switch activeFilter {
        case .skill:
            return nextSkillPage != nil
        case .plugin:
            return nextPluginPage != nil
        case .mcp:
            return nextCursor != nil && !(nextCursor ?? "").isEmpty
        case .all:
            return nextSkillPage != nil
                || nextPluginPage != nil
                || (nextCursor != nil && !(nextCursor ?? "").isEmpty)
        case .installed:
            return false
        }
    }

    private func triggerAutoLoadMore() async {
        guard !isLoading && !isLoadingMore && hasNextPage else { return }
        let cursor = (activeFilter == .all || activeFilter == .mcp) ? nextCursor : nil
        let skillPage = (activeFilter == .all || activeFilter == .skill) ? nextSkillPage : nil
        let pluginPage = (activeFilter == .all || activeFilter == .plugin) ? nextPluginPage : nil
        await loadMore(cursor: cursor, skillPage: skillPage, pluginPage: pluginPage)
    }

    private func tieredShuffled(_ items: [CatalogExtensionItem]) -> [CatalogExtensionItem] {
        guard items.count > 2 else { return items }
        let t1End = min(12, items.count)
        let t2End = min(36, items.count)
        let tier1 = Array(items[0..<t1End]).shuffled()
        let tier2 = t1End < t2End ? Array(items[t1End..<t2End]).shuffled() : []
        let tier3 = t2End < items.count ? Array(items[t2End..<items.count]) : []
        return tier1 + tier2 + tier3
    }

    private func loadCatalog() async {
        let token = UUID()
        let cacheKey = "\(agentId)|\(apiCategory)|\(searchText)"
        let isBrowsing = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var servedFromCache = false
        await MainActor.run {
            self.loadToken = token
            self.isLoading = true
            if let cached = ExtensionCatalogMemoryCache.shared.get(cacheKey) {
                servedFromCache = true
                self.response = cached
                self.catalogItems = isBrowsing ? tieredShuffled(cached.catalog) : cached.catalog
                self.nextCursor = cached.nextCursor
                self.nextSkillPage = cached.nextSkillPage
                self.nextPluginPage = cached.nextPluginPage
                onCapabilitiesUpdate?(cached.capabilities)
            } else if apiCategory != "all",
                      let allCached = ExtensionCatalogMemoryCache.shared.get("\(agentId)|all|\(searchText)") {
                servedFromCache = true
                let filtered = allCached.catalog.filter { $0.category.rawValue == apiCategory }
                self.response = allCached
                self.catalogItems = isBrowsing ? tieredShuffled(filtered) : filtered
                onCapabilitiesUpdate?(allCached.capabilities)
            }
        }

        let result = await AgentClient.shared.fetchExtensionCatalog(
            agentId: agentId,
            cwd: cleanCwd,
            query: searchText,
            category: apiCategory
        )

        await MainActor.run {
            guard self.loadToken == token else { return }
            if let result {
                ExtensionCatalogMemoryCache.shared.set(cacheKey, value: result)
                self.response = result
                if !servedFromCache || !isBrowsing {
                    self.catalogItems = result.catalog
                }
                self.nextCursor = result.nextCursor
                self.nextSkillPage = result.nextSkillPage
                self.nextPluginPage = result.nextPluginPage
                onCapabilitiesUpdate?(result.capabilities)
            }
            self.isLoading = false
        }
    }

    private func loadMore(cursor: String?, skillPage: Int?, pluginPage: Int?) async {
        isLoadingMore = true
        let result = await AgentClient.shared.fetchExtensionCatalog(
            agentId: agentId,
            cwd: cleanCwd,
            query: searchText,
            category: apiCategory,
            cursor: cursor,
            skillPage: skillPage,
            pluginPage: pluginPage
        )
        await MainActor.run {
            if let more = result {
                var seen = Set(self.catalogItems.map(\.uniqueKey))
                for item in more.catalog where !seen.contains(item.uniqueKey) {
                    seen.insert(item.uniqueKey)
                    self.catalogItems.append(item)
                }
                if cursor != nil { self.nextCursor = more.nextCursor }
                if skillPage != nil { self.nextSkillPage = more.nextSkillPage }
                if pluginPage != nil { self.nextPluginPage = more.nextPluginPage }
            }
            self.isLoadingMore = false
        }
    }

    private func installCatalogItem(_ item: CatalogExtensionItem) async {
        let key = "install:\(item.uniqueKey)"
        busyKey = key
        let req = ExtensionInstallRequest(
            agentId: agentId,
            category: item.category,
            scope: selectedScope,
            cwd: cleanCwd,
            id: item.id,
            name: item.name,
            description: item.description,
            skillSource: item.skillSource,
            pluginSpec: item.pluginSpec,
            mcpSpec: item.mcpSpec
        )
        let res = await AgentClient.shared.installExtension(req)
        await MainActor.run {
            busyKey = nil
            statusBanner = (res.ok, res.message)
        }
        if res.ok {
            await loadCatalog()
        }
    }

    private func uninstall(_ item: InstalledExtensionItem) async {
        let key = "uninstall:\(item.uniqueKey)"
        busyKey = key
        let req = ExtensionUninstallRequest(
            agentId: agentId,
            category: item.category,
            scope: item.scope,
            cwd: cleanCwd,
            id: item.id
        )
        let res = await AgentClient.shared.uninstallExtension(req)
        await MainActor.run {
            busyKey = nil
            statusBanner = (res.ok, res.message)
        }
        if res.ok {
            await loadCatalog()
        }
    }

    private func performCustomInstall() async {
        busyKey = "custom"
        var req: ExtensionInstallRequest
        if customCategory == .skill {
            let src = customSource.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = customId.trimmingCharacters(in: .whitespacesAndNewlines)
            let derivedId = !name.isEmpty ? name : (src.split(separator: "@").last.map(String.init) ?? src)
            req = ExtensionInstallRequest(
                agentId: agentId,
                category: .skill,
                scope: selectedScope,
                cwd: cleanCwd,
                id: derivedId.isEmpty ? "custom-skill" : derivedId,
                name: name.isEmpty ? nil : name,
                skillSource: src.isEmpty ? nil : src
            )
        } else if customCategory == .plugin {
            let spec = customSource.trimmingCharacters(in: .whitespacesAndNewlines)
            req = ExtensionInstallRequest(
                agentId: agentId,
                category: .plugin,
                scope: selectedScope,
                cwd: cleanCwd,
                id: spec,
                pluginSpec: spec
            )
        } else {
            let name = customId.trimmingCharacters(in: .whitespacesAndNewlines)
            let argsList = customMcpArgs
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            var envMap: [String: String] = [:]
            for pair in customMcpEnv.split(separator: ",") {
                let parts = pair.split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    envMap[String(parts[0]).trimmingCharacters(in: .whitespaces)] =
                        String(parts[1]).trimmingCharacters(in: .whitespaces)
                }
            }
            let spec = InstallableMcpSpec(
                transport: customMcpTransport,
                command: customMcpTransport == "stdio" ? customMcpCommand.trimmingCharacters(in: .whitespaces) : nil,
                args: customMcpTransport == "stdio" ? argsList : nil,
                env: envMap.isEmpty ? nil : envMap,
                url: customMcpTransport != "stdio" ? customMcpUrl.trimmingCharacters(in: .whitespaces) : nil
            )
            req = ExtensionInstallRequest(
                agentId: agentId,
                category: .mcp,
                scope: selectedScope,
                cwd: cleanCwd,
                id: name.isEmpty ? "custom-mcp" : name,
                name: name.isEmpty ? nil : name,
                mcpSpec: spec
            )
        }

        let res = await AgentClient.shared.installExtension(req)
        await MainActor.run {
            busyKey = nil
            statusBanner = (res.ok, res.message)
            if res.ok {
                showCustomForm = false
                customId = ""
                customSource = ""
                customMcpArgs = ""
                customMcpUrl = ""
                customMcpEnv = ""
            }
        }
        if res.ok {
            await loadCatalog()
        }
    }
}


// MARK: - In-Memory Image & Catalog Caches (Prevents Scroll/Tab Unload Flicker)

@MainActor
final class ExtensionCatalogMemoryCache {
    static let shared = ExtensionCatalogMemoryCache()
    private var storage: [String: ExtensionCatalogResponse] = [:]
    private var preloadingKeys: Set<String> = []

    func get(_ key: String) -> ExtensionCatalogResponse? {
        storage[key]
    }

    func set(_ key: String, value: ExtensionCatalogResponse) {
        storage[key] = value
    }

    /// Warms up the default catalog and top icons in the background on app launch.
    func preload(agentId: String, cwd: String?) async {
        let normAgent = AppConfig.normalizeProviderId(agentId)
        let key = "\(normAgent)|all|"
        if storage[key] != nil || preloadingKeys.contains(key) { return }
        preloadingKeys.insert(key)
        defer { preloadingKeys.remove(key) }

        if let result = await AgentClient.shared.fetchExtensionCatalog(
            agentId: normAgent,
            cwd: cwd,
            query: "",
            category: "all"
        ) {
            storage[key] = result
            let iconUrls = result.catalog.prefix(16).compactMap(\.iconUrl)
            Task.detached(priority: .utility) {
                await ExtensionIconImageCache.shared.prefetch(urls: iconUrls)
            }
        }
    }
}

private final class ExtensionIconImageCache: @unchecked Sendable {
    static let shared = ExtensionIconImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 256
    }

    func image(for urlString: String) -> NSImage? {
        cache.object(forKey: urlString as NSString)
    }

    func setImage(_ image: NSImage, for urlString: String) {
        cache.setObject(image, forKey: urlString as NSString)
    }

    func prefetch(urls: [String]) async {
        for raw in urls where !raw.isEmpty {
            if image(for: raw) != nil { continue }
            guard let url = URL(string: raw) else { continue }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = NSImage(data: data) {
                setImage(img, for: raw)
            }
        }
    }
}

private struct CachedExtensionIconView<Fallback: View>: View {
    let iconUrl: String?
    let size: CGFloat
    let cornerRadius: CGFloat
    @ViewBuilder let fallback: () -> Fallback

    @State private var loadedImage: NSImage? = nil

    var body: some View {
        let cached = iconUrl.flatMap { ExtensionIconImageCache.shared.image(for: $0) }
        let displayImage = loadedImage ?? cached

        Group {
            if let nsImage = displayImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                fallback()
            }
        }
        .frame(width: size, height: size)
        .task(id: iconUrl) {
            guard let raw = iconUrl, !raw.isEmpty,
                  ExtensionIconImageCache.shared.image(for: raw) == nil,
                  let url = URL(string: raw) else {
                return
            }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = NSImage(data: data) {
                ExtensionIconImageCache.shared.setImage(img, for: raw)
                if !Task.isCancelled {
                    await MainActor.run {
                        self.loadedImage = img
                    }
                }
            }
        }
    }
}
