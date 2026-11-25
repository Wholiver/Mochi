import SwiftUI

/// Floating `/` command/resource autocomplete popover docked above `OpenCodePromptBar`.
/// Displays platform-specific Skills, Plugins, and MCP servers for the active agent.
public struct SlashCommandPopoverView: View {
    public let agentDisplayName: String
    public let items: [SlashCatalogItem]
    public let isLoading: Bool
    public var trigger: String = "/"
    public let query: String
    @Binding public var selectedIndex: Int
    public let onSelect: (SlashCatalogItem) -> Void
    public let onDismiss: () -> Void

    @State private var hoveredKey: String?

    private struct SectionGroup: Identifiable {
        let category: SlashItemCategory
        let items: [(globalIndex: Int, item: SlashCatalogItem)]
        var id: SlashItemCategory { category }
    }

    private var groupedSections: [SectionGroup] {
        let byCategory = Dictionary(grouping: items.enumerated().map { ($0.offset, $0.element) }) {
            $0.1.category
        }
        return SlashItemCategory.allCases
            .sorted { $0.sortOrder < $1.sortOrder }
            .compactMap { cat in
                guard let list = byCategory[cat], !list.isEmpty else { return nil }
                return SectionGroup(category: cat, items: list)
            }
    }

    private var showSectionHeaders: Bool {
        groupedSections.count > 1
    }

    private var scrollHeight: CGFloat {
        let headerHeight: CGFloat = showSectionHeaders ? 22 : 0
        let estimated = CGFloat(items.count) * 28 + CGFloat(groupedSections.count) * headerHeight + 12
        return min(148, max(36, estimated))
    }

    public var body: some View {
        let drawerShape = UnevenRoundedRectangle(
            topLeadingRadius: 20,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 20,
            style: .continuous
        )

        VStack(alignment: .leading, spacing: 0) {
            if isLoading && items.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                    Text(L10n.t("正在加载 \(agentDisplayName) 可用项…", "Loading \(agentDisplayName) items…"))
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.55))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            } else if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.38))
                    Text(query.isEmpty
                         ? L10n.t("暂无可用项", "No items available")
                         : L10n.t("未找到 \"\(trigger)\(query)\"", "No matches for \"\(trigger)\(query)\""))
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.48))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(groupedSections) { group in
                                if showSectionHeaders {
                                    Text(group.category.sectionTitle)
                                        .font(OpenCodeTheme.Typography.microSemibold)
                                        .foregroundStyle(Color.white.opacity(0.42))
                                        .padding(.horizontal, 8)
                                        .padding(.top, group.category == groupedSections.first?.category ? 2 : 6)
                                        .padding(.bottom, 2)
                                }

                                ForEach(group.items, id: \.item.uniqueKey) { entry in
                                    rowView(item: entry.item, index: entry.globalIndex)
                                        .id(entry.item.uniqueKey)
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .frame(height: scrollHeight)
                    .onChange(of: selectedIndex) { newIdx in
                        guard items.indices.contains(newIdx) else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(items[newIdx].uniqueKey, anchor: .center)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 22)
        .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: drawerShape)
        .overlay(
            drawerShape
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func rowView(item: SlashCatalogItem, index: Int) -> some View {
        let isSelected = index == selectedIndex
        let isHovered = hoveredKey == item.uniqueKey

        Button {
            onSelect(item)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: iconName(for: item.category))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isSelected ? 0.85 : 0.48))
                    .frame(width: 14, alignment: .center)

                Text(item.name)
                    .font(isSelected ? OpenCodeTheme.Typography.uiSemibold : OpenCodeTheme.Typography.uiMedium)
                    .foregroundStyle(Color.white.opacity(isSelected ? 0.96 : 0.82))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if !item.description.isEmpty {
                    Text(item.description)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 6)

                if let source = item.source, source == "project" || source.hasPrefix("plugin:") {
                    Text(source == "project" ? L10n.t("项目", "Project") : source.replacingOccurrences(of: "plugin:", with: ""))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.38))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.06), in: Capsule())
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                        ? Color.white.opacity(0.08)
                        : (isHovered ? Color.white.opacity(0.04) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredKey = hovering ? item.uniqueKey : (hoveredKey == item.uniqueKey ? nil : hoveredKey)
        }
    }

    private func iconName(for category: SlashItemCategory) -> String {
        switch category {
        case .skill: return "bolt"
        case .plugin: return "puzzlepiece.extension"
        case .mcp: return "point.3.connected.trianglepath.dotted"
        case .command: return "terminal"
        }
    }
}
