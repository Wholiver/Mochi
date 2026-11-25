import SwiftUI

/// Session picker — return here from a thread to choose or start another chat.
public struct ConversationListView: View {
    let sessions: [ChatSession]
    var onSelect: (UUID) -> Void
    var onNew: () -> Void
    var onDelete: (UUID) -> Void

    public init(
        sessions: [ChatSession],
        onSelect: @escaping (UUID) -> Void,
        onNew: @escaping () -> Void,
        onDelete: @escaping (UUID) -> Void
    ) {
        self.sessions = sessions
        self.onSelect = onSelect
        self.onNew = onNew
        self.onDelete = onDelete
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if sessions.isEmpty {
                Text(L10n.t("还没有对话。在下方输入指令开始", "No conversations yet. Type a prompt below to start"))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.32))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 8)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(sessions) { session in
                            sessionRow(session)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func sessionRow(_ session: ChatSession) -> some View {
        Button {
            onSelect(session.id)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                    Text(session.preview)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.35))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(relativeTime(session.updatedAt))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.28))
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.t("删除", "Delete"), role: .destructive) {
                onDelete(session.id)
            }
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return L10n.t("刚刚", "Just now") }
        if seconds < 3600 { return L10n.t("\(seconds / 60) 分钟前", "\(seconds / 60)m ago") }
        if seconds < 86_400 { return L10n.t("\(seconds / 3600) 小时前", "\(seconds / 3600)h ago") }
        return L10n.t("\(seconds / 86_400) 天前", "\(seconds / 86_400)d ago")
    }
}
