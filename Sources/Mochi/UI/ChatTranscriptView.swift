import SwiftUI
import AppKit

// MARK: - Native Code Block View
public struct NativeCodeBlockView: View {
    let language: String
    let code: String

    @State private var copied: Bool = false

    public init(language: String, code: String) {
        self.language = language
        self.code = code
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(red: 0.35, green: 0.82, blue: 0.62))
                    .frame(width: 5.5, height: 5.5)

                Text(language.uppercased())
                    .font(OpenCodeTheme.Typography.microMono)
                    .foregroundStyle(Color.white.opacity(0.65))

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    withAnimation(.easeInOut(duration: 0.15)) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        withAnimation(.easeInOut(duration: 0.15)) { copied = false }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(copied ? L10n.t("已复制", "Copied") : L10n.t("复制代码", "Copy"))
                            .font(OpenCodeTheme.Typography.micro)
                    }
                    .foregroundStyle(copied ? Color.green : Color.white.opacity(0.65))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(red: 0.12, green: 0.12, blue: 0.14))

            Divider()
                .background(Color.white.opacity(0.08))

            // Code Content
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(OpenCodeTheme.Typography.mono)
                    .foregroundStyle(Color(red: 0.90, green: 0.92, blue: 0.94))
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .background(Color(red: 0.08, green: 0.08, blue: 0.10))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
        )
        .padding(.vertical, 4)
    }
}

// MARK: - Thinking Accordion View
public struct ThinkingAccordionView: View {
    let content: String
    let isLive: Bool

    @State private var isExpanded: Bool = true

    public init(content: String, isLive: Bool = false) {
        self.content = content
        self.isLive = isLive
        _isExpanded = State(initialValue: isLive)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 0.99, green: 0.78, blue: 0.35))

                    Text(L10n.t("思考与推理过程", "Thinking & Reasoning"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 0.99, green: 0.88, blue: 0.65))

                    if isLive {
                        HStack(spacing: 2.5) {
                            Circle().fill(Color(red: 0.99, green: 0.78, blue: 0.35)).frame(width: 3.5, height: 3.5)
                            Circle().fill(Color(red: 0.99, green: 0.78, blue: 0.35).opacity(0.5)).frame(width: 3.5, height: 3.5)
                            Circle().fill(Color(red: 0.99, green: 0.78, blue: 0.35).opacity(0.3)).frame(width: 3.5, height: 3.5)
                        }
                    }

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.4))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .background(Color(red: 0.99, green: 0.78, blue: 0.35).opacity(0.15))

                Text(thinkingAttributedText(content, singleLine: false))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .lineSpacing(3)
                    .padding(10)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            Color(red: 0.13, green: 0.12, blue: 0.08).opacity(0.65),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(red: 0.99, green: 0.78, blue: 0.35).opacity(0.22), lineWidth: 0.8)
        )
        .padding(.vertical, 2)
    }
}

// MARK: - Native Tool Card View
public struct NativeToolCardView: View {
    let toolName: String
    let content: String
    let isError: Bool

    @State private var isExpanded: Bool = false

    private var toolIcon: String {
        let name = toolName.lowercased()
        if name.contains("bash") || name.contains("sh") || name.contains("terminal") || name.contains("exec") {
            return "terminal.fill"
        }
        if name.contains("file") || name.contains("read") || name.contains("cat") {
            return "doc.text.fill"
        }
        if name.contains("edit") || name.contains("write") || name.contains("patch") {
            return "pencil.line"
        }
        if name.contains("search") || name.contains("grep") || name.contains("find") {
            return "magnifyingglass"
        }
        if name.contains("mac") || name.contains("click") || name.contains("ui") {
            return "macbook.and.iphone"
        }
        return "wrench.and.screwdriver.fill"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: toolIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isError ? Color.red : Color(red: 0.0, green: 0.81, blue: 0.73))

                    Text(toolName)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.88))

                    Text(isError ? L10n.t("执行失败", "Failed") : L10n.t("执行成功", "Succeeded"))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(isError ? Color.red : Color.green.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(isError ? Color.red.opacity(0.12) : Color.green.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 3))

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.35))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .background(Color.white.opacity(0.08))

                ScrollView(.horizontal, showsIndicators: false) {
                    Text(content)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(isError ? Color(red: 1.0, green: 0.6, blue: 0.6) : Color.white.opacity(0.75))
                        .lineSpacing(2.5)
                        .padding(8)
                        .textSelection(.enabled)
                }
                .background(Color(red: 0.07, green: 0.07, blue: 0.08))
            }
        }
        .background(
            Color(red: 0.11, green: 0.11, blue: 0.13),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isError ? Color.red.opacity(0.25) : Color.white.opacity(0.09), lineWidth: 0.8)
        )
        .padding(.vertical, 2)
    }
}

// MARK: - Native Micro-Diff Hunk View
public struct NativeInlineDiffView: View {
    let diff: NativeDiffHunkFile
    var onApply: (() -> Void)? = nil
    var onDiscard: (() -> Void)? = nil

    @State private var isExpanded: Bool = true

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.52))
                        .frame(width: 14, alignment: .center)

                    Text(diff.filePath)
                        .font(OpenCodeTheme.Typography.monoCompact)
                        .foregroundStyle(Color.white.opacity(0.86))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text("+\(diff.additions)")
                        .font(OpenCodeTheme.Typography.microMono)
                        .foregroundStyle(Color(red: 0.62, green: 0.95, blue: 0.60))

                    Text("-\(diff.deletions)")
                        .font(OpenCodeTheme.Typography.microMono)
                        .foregroundStyle(Color(red: 0.99, green: 0.38, blue: 0.30))

                    Spacer(minLength: 4)

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.38))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 1)

                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 1) {
                        if !diff.lines.isEmpty {
                            ForEach(diff.lines) { line in
                                HStack(spacing: 8) {
                                    Text(line.type == "add" ? "+" : (line.type == "del" ? "-" : " "))
                                        .font(OpenCodeTheme.Typography.microMono)
                                        .foregroundStyle(
                                            line.type == "add" ? Color(red: 0.62, green: 0.95, blue: 0.60) :
                                            line.type == "del" ? Color(red: 0.99, green: 0.38, blue: 0.30) :
                                            Color.white.opacity(0.35)
                                        )
                                        .frame(width: 10, alignment: .center)

                                    Text(line.content)
                                        .font(OpenCodeTheme.Typography.monoCompact)
                                        .foregroundStyle(
                                            line.type == "add" ? Color(red: 0.78, green: 0.98, blue: 0.76) :
                                            line.type == "del" ? Color(red: 0.99, green: 0.58, blue: 0.52) :
                                            Color.white.opacity(0.68)
                                        )
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 1.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    line.type == "add" ? Color.green.opacity(0.09) :
                                    line.type == "del" ? Color.red.opacity(0.09) :
                                    Color.clear
                                )
                            }
                        } else if !diff.patch.isEmpty {
                            Text(diff.patch)
                                .font(OpenCodeTheme.Typography.monoCompact)
                                .foregroundStyle(Color.white.opacity(0.75))
                                .padding(10)
                        }
                    }
                    .padding(.vertical, 5)
                }
                .background(Color.black.opacity(0.28))
            }
        }
    }
}

// MARK: - Chat Transcript View Main
public struct ChatTranscriptView: View {
    let messages: [ChatMessage]
    let isThinking: Bool

    @ObservedObject private var state = AgentState.shared
    /// Follow live output to the bottom. User scroll-up pauses; scroll-back or new turn resumes.
    @State private var stickToBottom = true
    @State private var isProgrammaticScroll = false
    @State private var contentVersion = 0
    @State private var isDiffsExpanded = false
    @State private var isPlanDocExpanded = false

    public init(messages: [ChatMessage], isThinking: Bool, statusLine: String = "") {
        self.messages = messages
        self.isThinking = isThinking
    }

    private var showThinkingBubble: Bool {
        guard isThinking else { return false }
        guard let last = messages.last else { return true }
        if last.role == "assistant" && last.content.isEmpty {
            return false
        }
        return last.role == "user"
    }

    /// Changes on every streaming token / tool / thinking update (not only message count).
    private var streamFingerprint: Int {
        let last = messages.last
        let toolChars = last?.toolCalls.reduce(0) { partial, call in
            partial
                + call.tool.count
                + call.summary.count
                + call.status.count
                + (call.output?.count ?? 0)
        } ?? 0
        let thinkingChars = last?.thinking?.content.count ?? 0
        return messages.count &* 1_000_003
            &+ (last?.content.count ?? 0)
            &+ toolChars
            &+ thinkingChars
            &+ (showThinkingBubble ? 1 : 0)
            &+ contentVersion
    }

    public var body: some View {
        let entries = buildTranscriptEntries(from: messages)
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    if entries.isEmpty && !isThinking {
                        VStack(spacing: 8) {
                            Image(systemName: "bubble.left.and.text.bubble.right")
                                .font(.system(size: 20, weight: .light))
                                .foregroundStyle(Color.white.opacity(0.24))
                            Text(L10n.t("开始一段新对话", "Start a new conversation"))
                                .font(OpenCodeTheme.Typography.bodyMedium)
                                .foregroundStyle(Color.white.opacity(0.55))
                            Text(L10n.t("在下方输入需求开始对话", "Type your request below to get started"))
                                .font(OpenCodeTheme.Typography.ui)
                                .foregroundStyle(Color.white.opacity(0.32))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: max(120, geo.size.height - 16), alignment: .center)
                    } else {
                        let latestUserMessageId = messages.last(where: { $0.role == "user" })?.id
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(entries) { entry in
                                switch entry {
                                case .single(let message):
                                    TranscriptRowView(
                                        message: message,
                                        isThinking: isThinking && message.id == messages.last?.id,
                                        canRollback: message.id == latestUserMessageId
                                    )
                                        .id(entry.id)
                                case .assistantTurn(_, let turnMessages):
                                    AssistantTurnView(
                                        messages: turnMessages,
                                        isLiveTurn: isThinking && entry.id == entries.last?.id
                                    )
                                    .id(entry.id)
                                }
                            }

                        // Plan Full Document Card (when Plan content exists)
                        if let plan = state.currentSessionPlan,
                           !plan.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                        isPlanDocExpanded.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: "list.bullet.clipboard")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Color.white.opacity(0.55))
                                            .frame(width: 14, alignment: .center)

                                        Text(plan.title)
                                            .font(OpenCodeTheme.Typography.uiSemibold)
                                            .foregroundStyle(Color.white.opacity(0.86))

                                        Text(L10n.t("完整方案", "Full Plan"))
                                            .font(OpenCodeTheme.Typography.micro)
                                            .foregroundStyle(Color.white.opacity(0.45))

                                        Spacer(minLength: 4)

                                        Image(systemName: isPlanDocExpanded ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.4))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if isPlanDocExpanded {
                                    Rectangle()
                                        .fill(Color.white.opacity(0.07))
                                        .frame(height: 1)

                                    MarkdownBlocksView(content: plan.content)
                                        .padding(10)
                                }
                            }
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .id("plan_doc_section")
                        }

                        // Active Diff Hunks (collapsed by default, seamless connected stack)
                        if !state.activeDiffs.isEmpty {
                            let totalAdds = state.activeDiffs.map(\.additions).reduce(0, +)
                            let totalDels = state.activeDiffs.map(\.deletions).reduce(0, +)
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                        isDiffsExpanded.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Color.white.opacity(0.55))
                                            .frame(width: 14, alignment: .center)

                                        Text(L10n.t("文件改动 (\(state.activeDiffs.count))", "File Changes (\(state.activeDiffs.count))"))
                                            .font(OpenCodeTheme.Typography.uiSemibold)
                                            .foregroundStyle(Color.white.opacity(0.86))

                                        Text("+\(totalAdds)")
                                            .font(OpenCodeTheme.Typography.microMono)
                                            .foregroundStyle(Color(red: 0.62, green: 0.95, blue: 0.60))

                                        Text("-\(totalDels)")
                                            .font(OpenCodeTheme.Typography.microMono)
                                            .foregroundStyle(Color(red: 0.99, green: 0.38, blue: 0.30))

                                        Spacer(minLength: 4)

                                        Image(systemName: isDiffsExpanded ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.4))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if isDiffsExpanded {
                                    ForEach(Array(state.activeDiffs.enumerated()), id: \.element.id) { _, diff in
                                        Rectangle()
                                            .fill(Color.white.opacity(0.07))
                                            .frame(height: 1)

                                        NativeInlineDiffView(diff: diff)
                                    }
                                }
                            }
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .id("diffs_section")
                        }

                        if showThinkingBubble {
                            ThinkingBubble()
                                .id("thinking")
                        }

                        Color.clear
                            .frame(height: 18)
                            .id("bottom")
                            .onAppear {
                                // User scrolled back to bottom → resume follow.
                                stickToBottom = true
                            }
                            .onDisappear {
                                // Ignore disappear caused by our own scrollTo / content growth race.
                                guard !isProgrammaticScroll else { return }
                                stickToBottom = false
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, 4)
                        .background(
                            ScrollViewContentHeightReader(version: $contentVersion)
                        )
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .mask(
                    VStack(spacing: 0) {
                        Color.black

                        LinearGradient(
                            colors: [.black, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 22)
                    }
                )
                .onChange(of: streamFingerprint) { _ in
                    guard isThinking, stickToBottom else { return }
                    scrollToBottom(proxy, animated: false)
                }
                .onChange(of: messages.count) { _ in
                    // New user turn always re-engages follow-output.
                    if messages.last?.role == "user" {
                        stickToBottom = true
                        scrollToBottom(proxy)
                        return
                    }
                    guard stickToBottom else { return }
                    scrollToBottom(proxy)
                }
                .onChange(of: isThinking) { thinking in
                    if thinking {
                        stickToBottom = true
                        scrollToBottom(proxy, animated: false)
                    }
                }
                .onChange(of: showThinkingBubble) { show in
                    if show, stickToBottom { scrollToBottom(proxy) }
                }
                .onAppear {
                    stickToBottom = true
                    scrollToBottom(proxy, animated: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        isProgrammaticScroll = true
        DispatchQueue.main.async {
            let action = {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            if animated {
                withAnimation(.easeOut(duration: 0.18)) { action() }
            } else {
                action()
            }
            // Keep the flag long enough to cover layout + onDisappear flicker from growth.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                isProgrammaticScroll = false
            }
        }
    }
}

// MARK: - Transcript Row View
private struct TranscriptRowView: View {
    let message: ChatMessage
    let isThinking: Bool
    let canRollback: Bool

    var body: some View {
        if message.isNarration {
            EmptyView()
        } else if message.role == "tool" {
            NativeToolCardView(toolName: message.toolName ?? L10n.t("工具调用", "Tool Call"), content: message.content, isError: message.isError)
        } else {
            MessageBubble(message: message, isThinking: isThinking, canRollback: canRollback)
        }
    }
}

// MARK: - Shimmer Text & Process Eyebrow Components

public struct ShimmerText: View {
    let text: String
    let baseColor: Color

    @State private var phase: CGFloat = 0.0

    public init(
        _ text: String,
        baseColor: Color = Color.white.opacity(0.46)
    ) {
        self.text = text
        self.baseColor = baseColor
    }

    public var body: some View {
        Text(text)
            .font(OpenCodeTheme.Typography.uiMedium)
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(baseColor)
            .overlay {
                GeometryReader { geo in
                    let w = max(geo.size.width, 1)
                    let bandWidth = max(w * 0.55, 80)
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Color.white.opacity(0.95), location: 0.5),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: bandWidth, height: geo.size.height)
                    .offset(x: -bandWidth + phase * (w + bandWidth * 2))
                }
                .mask(
                    Text(text)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                )
                .allowsHitTesting(false)
            }
            .onAppear {
                phase = 0.0
                withAnimation(
                    .linear(duration: 1.65)
                    .repeatForever(autoreverses: false)
                ) {
                    phase = 1.0
                }
            }
    }
}

// MARK: - Turn Grouping & Codex-Style Helpers

private enum TranscriptEntry: Identifiable {
    case single(ChatMessage)
    case assistantTurn(id: UUID, messages: [ChatMessage])

    var id: UUID {
        switch self {
        case .single(let m): return m.id
        case .assistantTurn(let id, _): return id
        }
    }
}

private func buildTranscriptEntries(from messages: [ChatMessage]) -> [TranscriptEntry] {
    var entries: [TranscriptEntry] = []
    var currentTurn: [ChatMessage] = []

    func flushTurn() {
        guard !currentTurn.isEmpty else { return }
        entries.append(.assistantTurn(id: currentTurn[0].id, messages: currentTurn))
        currentTurn.removeAll()
    }

    for msg in messages {
        if msg.role == "assistant" && !msg.isNarration {
            currentTurn.append(msg)
        } else {
            flushTurn()
            entries.append(.single(msg))
        }
    }
    flushTurn()
    return entries
}

private func codexToolSymbol(for tool: String) -> String {
    let name = tool.lowercased()
    if name == "task" || name == "agent" || name == "subagent" || name.contains("collab") {
        return "arrow.triangle.branch"
    }
    if name.contains("ask") || name.contains("question") {
        return "questionmark.bubble"
    }
    if name.contains("todo") || name.contains("plan") {
        return "checklist"
    }
    if name.contains("bash") || name.contains("sh") || name.contains("terminal") || name.contains("exec") || name.contains("command") || name.contains("shell") {
        return "terminal"
    }
    if name.contains("read") || name.contains("view") || name.contains("cat") || name.contains("open") {
        return "doc.text"
    }
    if name.contains("delete") || name.contains("remove") || name.contains("unlink") {
        return "trash"
    }
    if name.contains("edit") || name.contains("write") || name.contains("patch") || name.contains("replace") || name.contains("create") || name.contains("multiedit") {
        return "pencil.line"
    }
    if name.contains("search") || name.contains("grep") || name.contains("ripgrep") || name == "rg" {
        return "magnifyingglass"
    }
    if name.contains("find") || name.contains("glob") || name.contains("list") || name.contains("ls") || name.contains("dir") {
        return "folder"
    }
    if name.contains("web") || name.contains("fetch") || name.contains("http") || name.contains("curl") || name.contains("browser") {
        return "globe"
    }
    if name.contains("git") {
        return "point.3.connected.trianglepath.dotted"
    }
    if name.contains("mcp") || name.contains("/") {
        return "puzzlepiece.extension"
    }
    return "wrench.and.screwdriver"
}

private func codexToolAccentColor(for tool: String, status: String) -> Color {
    if status == "running" {
        return Color.white.opacity(0.88)
    }
    return Color.white.opacity(0.52)
}

private func formatWorkDuration(_ seconds: Double) -> String {
    let s = max(0.1, seconds)
    if s >= 60 {
        let mins = Int(s) / 60
        let rem = Int(s) % 60
        return rem > 0 ? L10n.t("\(mins) 分 \(rem) 秒", "\(mins)m \(rem)s") : L10n.t("\(mins) 分钟", "\(mins)m")
    } else if s >= 10 {
        return L10n.t("\(Int(round(s))) 秒", "\(Int(round(s)))s")
    } else {
        return L10n.t(String(format: "%.1f 秒", s), String(format: "%.1fs", s))
    }
}

private func summarizeWhatWasDone(phases: [ChatMessage]) -> String {
    let allTools = phases.flatMap(\.toolCalls)
    if allTools.isEmpty {
        let hasThinking = phases.contains(where: { $0.thinking != nil && !($0.thinking?.content.isEmpty ?? true) })
        return hasThinking ? L10n.t("完成思考与规划", "Completed thinking & planning") : L10n.t("完成处理", "Completed")
    }

    var cmdCount = 0
    var readCount = 0
    var editCount = 0
    var searchCount = 0
    var webCount = 0
    var otherCount = 0

    for t in allTools {
        let name = t.tool.lowercased()
        if name.contains("bash") || name.contains("sh") || name.contains("terminal") || name.contains("exec") || name.contains("command") || name.contains("shell") {
            cmdCount += 1
        } else if name.contains("read") || name.contains("view") || name.contains("cat") || name.contains("open") {
            readCount += 1
        } else if name.contains("edit") || name.contains("write") || name.contains("patch") || name.contains("replace") || name.contains("create") {
            editCount += 1
        } else if name.contains("search") || name.contains("grep") || name.contains("find") || name.contains("glob") || name.contains("list") || name.contains("ls") {
            searchCount += 1
        } else if name.contains("web") || name.contains("fetch") || name.contains("http") || name.contains("curl") || name.contains("browser") {
            webCount += 1
        } else {
            otherCount += 1
        }
    }

    var parts: [String] = []
    if cmdCount > 0 { parts.append(L10n.t("执行 \(cmdCount) 个命令", "Ran \(cmdCount) command(s)")) }
    if readCount > 0 { parts.append(L10n.t("读取 \(readCount) 个文件", "Read \(readCount) file(s)")) }
    if editCount > 0 { parts.append(L10n.t("修改 \(editCount) 个文件", "Edited \(editCount) file(s)")) }
    if searchCount > 0 { parts.append(L10n.t("搜索 \(searchCount) 次", "\(searchCount) search(es)")) }
    if webCount > 0 { parts.append(L10n.t("联网查询 \(webCount) 次", "\(webCount) web lookup(s)")) }
    if otherCount > 0 { parts.append(L10n.t("调用 \(otherCount) 个工具", "Used \(otherCount) tool(s)")) }

    return parts.prefix(3).joined(separator: L10n.t("、", ", "))
}

/// 前端状态 1：运行中（无边框流光翻牌器）
/// 去除 /bin/zsh -c '...' 等冗余壳层前缀，让命令摘要更易读
private func cleanToolSummary(_ raw: String) -> String {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let prefixes = ["/bin/zsh -c ", "/bin/bash -c ", "/bin/sh -c ", "zsh -c ", "bash -c "]
    for prefix in prefixes {
        if trimmed.hasPrefix(prefix) {
            trimmed = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) ||
               (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) {
                if trimmed.count >= 2 {
                    trimmed = String(trimmed.dropFirst().dropLast())
                }
            }
            break
        }
    }
    return trimmed
}

private func thinkingAttributedText(_ raw: String, singleLine: Bool) -> AttributedString {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return AttributedString("") }

    // Separate adjacent Codex reasoning summary headings (`**...****...**`) so Markdown parses each bold span cleanly.
    let separated = trimmed.replacingOccurrences(
        of: "****",
        with: singleLine ? "** · **" : "**\n\n**"
    )
    let normalized = singleLine
        ? separated
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        : separated

    let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace
    )
    return (try? AttributedString(markdown: normalized, options: options))
        ?? AttributedString(normalized)
}

/// 单条思考步骤行（默认单行折叠，与工具调用行保持一致的极简齐平风格）
private struct CodexThinkingRow: View {
    let thinking: ThinkingProcess
    @State private var isExpanded = false

    private var cleanText: String {
        thinking.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var singleLinePreview: AttributedString {
        thinkingAttributedText(cleanText, singleLine: true)
    }

    private var expandedAttributedText: AttributedString {
        thinkingAttributedText(cleanText, singleLine: false)
    }

    var body: some View {
        if !cleanText.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "text.alignleft")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.48))
                            .frame(width: 13, alignment: .center)

                        Text(L10n.t("思考", "Thinking"))
                            .font(OpenCodeTheme.Typography.uiMedium)
                            .foregroundStyle(Color.white.opacity(0.68))

                        if !isExpanded, !cleanText.isEmpty {
                            Text(singleLinePreview)
                                .font(OpenCodeTheme.Typography.ui)
                                .foregroundStyle(Color.white.opacity(0.38))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }

                        Spacer(minLength: 6)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.30))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .frame(minHeight: 20, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    ScrollView(.vertical, showsIndicators: true) {
                        Text(expandedAttributedText)
                            .font(OpenCodeTheme.Typography.ui)
                            .foregroundStyle(Color.white.opacity(0.54))
                            .lineSpacing(3.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 140)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.03))
                    )
                }
            }
        }
    }
}

/// 单条工具调用行（Codex 极简风格，无容器包裹）
private struct CodexToolCallRow: View {
    let tool: ToolCallItem
    let isExpanded: Bool
    let onToggleExpand: () -> Void

    @ObservedObject private var state = AgentState.shared

    private var iconColor: Color {
        codexToolAccentColor(for: tool.tool, status: tool.status)
    }

    private var isSubagentTool: Bool {
        let n = tool.tool.lowercased()
        return n == "task" || n == "agent" || n == "subagent" || n.contains("collab")
    }

    private var linkedSubagent: SubagentTranscript? {
        guard isSubagentTool, let sid = state.activeSessionId else { return nil }
        return state.subagentTranscripts[sid]?[tool.id]
    }

    var body: some View {
        let cleanedSummary = cleanToolSummary(tool.summary)

        VStack(alignment: .leading, spacing: 3) {
            Button {
                if isSubagentTool, linkedSubagent != nil {
                    withAnimation(.easeOut(duration: 0.2)) {
                        state.selectedSubagentId = tool.id
                    }
                } else {
                    onToggleExpand()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: codexToolSymbol(for: tool.tool))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(iconColor)
                        .frame(width: 13, alignment: .center)

                    if tool.status == "running" {
                        ShimmerText(isSubagentTool ? (tool.subagentName ?? tool.tool) : tool.tool)
                    } else {
                        Text(isSubagentTool ? (tool.subagentName ?? tool.tool) : tool.tool)
                            .font(OpenCodeTheme.Typography.uiMedium)
                            .foregroundStyle(Color.white.opacity(0.78))
                    }

                    if !cleanedSummary.isEmpty {
                        Text(cleanedSummary)
                            .font(OpenCodeTheme.Typography.monoCompact)
                            .foregroundStyle(Color.white.opacity(tool.status == "running" ? 0.62 : 0.44))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 6)

                    if tool.status == "running" {
                        Text(L10n.t("执行中", "Running"))
                            .font(OpenCodeTheme.Typography.microMono)
                            .foregroundStyle(Color.white.opacity(0.65))
                    } else if tool.duration > 0 {
                        Text(String(format: "%.1fs", tool.duration))
                            .font(OpenCodeTheme.Typography.microMono)
                            .foregroundStyle(Color.white.opacity(0.34))
                            .monospacedDigit()
                    }

                    if isSubagentTool && linkedSubagent != nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.42))
                    } else if let out = tool.output, !out.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.30))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                }
                .frame(minHeight: 20, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded, let out = tool.output, !out.isEmpty {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(out.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(OpenCodeTheme.Typography.monoCompact)
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineSpacing(2.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 120)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.03))
                )
            }
        }
    }
}

private struct ParsedErrorInfo {
    let title: String
    let message: String
    let code: String?
    let rawDetails: String?

    static func parse(_ content: String) -> ParsedErrorInfo {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        var title = L10n.t("执行失败", "Execution Failed")
        var payload = trimmed

        if let colonRange = trimmed.range(of: ":") {
            let prefix = String(trimmed[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rest = String(trimmed[colonRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty && prefix.count <= 24 && !rest.isEmpty {
                title = prefix
                payload = rest
            }
        }

        if let jsonStart = payload.firstIndex(of: "{"),
           let data = String(payload[jsonStart...]).data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let errObj = (obj["error"] as? [String: Any]) ?? obj
            if let msg = errObj["message"] as? String, !msg.isEmpty {
                let code = (errObj["code"] as? String) ?? (errObj["type"] as? String)
                return ParsedErrorInfo(title: title, message: msg, code: code, rawDetails: payload)
            }
        }

        return ParsedErrorInfo(title: title, message: payload, code: nil, rawDetails: nil)
    }
}

private struct ErrorCardView: View {
    let info: ParsedErrorInfo
    @State private var showRawDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(Color(red: 0.96, green: 0.46, blue: 0.46))

                Text(info.title)
                    .font(OpenCodeTheme.Typography.uiSemibold)
                    .foregroundStyle(Color.white.opacity(0.90))

                if let code = info.code, !code.isEmpty {
                    Text(code)
                        .font(OpenCodeTheme.Typography.microMono)
                        .foregroundStyle(Color(red: 0.96, green: 0.56, blue: 0.56).opacity(0.9))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color(red: 0.95, green: 0.35, blue: 0.35).opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                }

                Spacer(minLength: 4)

                if info.rawDetails != nil {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showRawDetails.toggle()
                        }
                    } label: {
                        Text(showRawDetails ? L10n.t("收起详情", "Hide Details") : L10n.t("详情", "Details"))
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(info.message)
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.84))
                .lineSpacing(3.5)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if showRawDetails, let raw = info.rawDetails {
                Text(raw)
                    .font(OpenCodeTheme.Typography.microMono)
                    .foregroundStyle(Color.white.opacity(0.48))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.92, green: 0.34, blue: 0.34).opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(red: 0.95, green: 0.42, blue: 0.42).opacity(0.20), lineWidth: 1)
        )
    }
}

/// 文本回复（无容器包裹，与主界面深色玻璃融为一体；错误消息使用结构化错误卡片）
private struct AssistantTextBubble: View {
    let content: String
    let isError: Bool

    var body: some View {
        if isError {
            ErrorCardView(info: ParsedErrorInfo.parse(content))
        } else {
            MarkdownBlocksView(content: content)
                .padding(.vertical, 2)
        }
    }
}

/// 整个 Assistant 回合视图（实时展示完整工作时间线，结束后自动折叠为「工作了多久 · 干了什么」，可随时展开）
private struct AssistantTurnView: View {
    let messages: [ChatMessage]
    let isLiveTurn: Bool

    @State private var isExpanded: Bool
    @State private var isHovered: Bool = false
    @State private var expandedToolId: String? = nil

    init(messages: [ChatMessage], isLiveTurn: Bool) {
        self.messages = messages
        self.isLiveTurn = isLiveTurn
        self._isExpanded = State(initialValue: isLiveTurn)
    }

    private var finalContentIndex: Int? {
        messages.lastIndex { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var hasWorkProcess: Bool {
        let hasTools = messages.contains { !$0.toolCalls.isEmpty }
        let hasThinking = messages.contains { t in
            guard let th = t.thinking else { return false }
            return th.duration > 0 || !th.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let nonEmptyCount = messages.filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        return hasTools || hasThinking || nonEmptyCount > 1
    }

    private var timelineStepCount: Int {
        messages.reduce(0) { acc, m in
            acc
                + (m.thinking != nil ? 1 : 0)
                + m.toolCalls.count
                + (m.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : 1)
        }
    }

    private var totalWorkDuration: Double {
        if let recorded = messages.last(where: { $0.workDuration != nil })?.workDuration {
            return recorded
        }
        let thinkSum = messages.compactMap { $0.thinking?.duration }.reduce(0, +)
        let toolSum = messages.flatMap(\.toolCalls).map(\.duration).reduce(0, +)
        let sum = thinkSum + toolSum
        if sum > 0 { return sum }
        if let first = messages.first?.timestamp, let last = messages.last?.timestamp {
            return max(0.1, last.timeIntervalSince(first))
        }
        return 0.1
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                if isLiveTurn && !hasWorkProcess && finalContentIndex == nil {
                    HStack(spacing: 7) {
                        AgentSpinnerGlyph(isAnimating: true, color: .white, restingOpacity: 0.75)
                        ShimmerText(L10n.t("正在思考与规划...", "Thinking & planning..."))
                    }
                    .frame(height: 22, alignment: .leading)
                } else {
                    if hasWorkProcess {
                        processSummaryPill(
                            text: isLiveTurn
                                ? L10n.t("正在工作 · \(summarizeWhatWasDone(phases: messages))", "Working · \(summarizeWhatWasDone(phases: messages))")
                                : L10n.t("工作了 \(formatWorkDuration(totalWorkDuration)) · \(summarizeWhatWasDone(phases: messages))", "Worked for \(formatWorkDuration(totalWorkDuration)) · \(summarizeWhatWasDone(phases: messages))"),
                            isLive: isLiveTurn
                        )

                        if isExpanded {
                            timelinePanel {
                                timelineRows
                            }
                        }
                    }

                    if isLiveTurn {
                        if let lastMsg = messages.last,
                           !lastMsg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            AssistantTextBubble(content: lastMsg.content, isError: lastMsg.isError)
                        }
                    } else if let finalIdx = finalContentIndex {
                        AssistantTextBubble(
                            content: messages[finalIdx].content,
                            isError: messages[finalIdx].isError
                        )
                    }
                }
            }
            .frame(maxWidth: 480, alignment: .leading)

            Spacer(minLength: 40)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: isLiveTurn) { live in
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) {
                isExpanded = live
            }
        }
    }

    @ViewBuilder
    private var timelineRows: some View {
        let activeContentIndex = isLiveTurn ? (messages.count - 1) : finalContentIndex
        ForEach(Array(messages.enumerated()), id: \.element.id) { index, msg in
            if let thinking = msg.thinking {
                CodexThinkingRow(thinking: thinking)
            }

            ForEach(msg.toolCalls) { tool in
                CodexToolCallRow(
                    tool: tool,
                    isExpanded: expandedToolId == tool.id,
                    onToggleExpand: {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                            expandedToolId = (expandedToolId == tool.id) ? nil : tool.id
                        }
                    }
                )
            }

            if index != activeContentIndex,
               !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                inlineMarkdownText(msg.content.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(Color.white.opacity(0.70))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func processSummaryPill(text: String, isLive: Bool) -> some View {
        Button {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 7) {
                AgentSpinnerGlyph(
                    isAnimating: isLive,
                    color: .white,
                    restingOpacity: (isHovered || isExpanded) ? 0.85 : 0.45
                )

                if isLive {
                    ShimmerText(text)
                } else {
                    Text(text)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(isHovered || isExpanded ? Color.white.opacity(0.92) : Color.white.opacity(0.56))
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isHovered || isExpanded ? Color.white.opacity(0.75) : Color.white.opacity(0.32))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .frame(height: 22, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private func timelinePanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        TimelinePanelContainer(
            autoScrollToBottom: isLiveTurn,
            stepCount: timelineStepCount,
            content: content
        )
        .clipped()
        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
    }
}

// MARK: - Bubble & Layout Helpers
private struct TimelinePanelContainer<Content: View>: View {
    let autoScrollToBottom: Bool
    let stepCount: Int
    let content: Content
    @State private var measuredHeight: CGFloat = 0

    init(autoScrollToBottom: Bool = false, stepCount: Int = 0, @ViewBuilder content: () -> Content) {
        self.autoScrollToBottom = autoScrollToBottom
        self.stepCount = stepCount
        self.content = content()
    }

    var body: some View {
        let clampedHeight = measuredHeight > 0 ? min(measuredHeight, 210) : nil
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: measuredHeight > 210) {
                VStack(alignment: .leading, spacing: 6) {
                    content
                    Color.clear
                        .frame(height: 1)
                        .id("timeline-bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .preference(key: TimelineHeightKey.self, value: geo.size.height)
                    }
                )
            }
            .frame(height: clampedHeight)
            .frame(maxHeight: 210)
            .onChange(of: stepCount) { _ in
                guard autoScrollToBottom else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("timeline-bottom", anchor: .bottom)
                }
            }
            .onPreferenceChange(TimelineHeightKey.self) { h in
                if abs(h - measuredHeight) > 0.5 {
                    measuredHeight = h
                }
            }
        }
    }
}

private struct TimelineHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ScrollViewContentHeightReader: View {
    @Binding var version: Int
    @State private var lastHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .preference(key: ContentHeightKey.self, value: geo.size.height)
        }
        .onPreferenceChange(ContentHeightKey.self) { height in
            guard height > 0, abs(height - lastHeight) > 1 else { return }
            lastHeight = height
            version &+= 1
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private enum BubbleSegment: Identifiable {
    case text(String, id: UUID = UUID())
    case capsule(path: String, index: Int, id: UUID = UUID())

    var id: UUID {
        switch self {
        case .text(_, let id): return id
        case .capsule(_, _, let id): return id
        }
    }
}

private func parseBubbleSegments(content: String, attachments: [String]) -> [BubbleSegment] {
    let raw = content.trimmingCharacters(in: .whitespacesAndNewlines)

    if attachments.isEmpty {
        return raw.isEmpty ? [] : [.text(raw)]
    }

    if raw.isEmpty {
        return attachments.enumerated().map { .capsule(path: $0.element, index: $0.offset + 1) }
    }

    let pattern = "[【\\[](?:第?([一二两三四五六七八九十\\d]+)个?(?:胶囊|文件|附件)|(?:胶囊|文件|附件)\\s*([一二两三四五六七八九十\\d]+))[】\\]]|@([一二两三四五六七八九十\\d]+)"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
        var segments: [BubbleSegment] = attachments.enumerated().map { .capsule(path: $0.element, index: $0.offset + 1) }
        segments.append(.text(raw))
        return segments
    }

    let nsString = raw as NSString
    let matches = regex.matches(in: raw, options: [], range: NSRange(location: 0, length: nsString.length))

    if matches.isEmpty {
        var segments: [BubbleSegment] = attachments.enumerated().map { .capsule(path: $0.element, index: $0.offset + 1) }
        segments.append(.text(raw))
        return segments
    }

    let chineseNums: [String: Int] = [
        "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5,
        "六": 6, "七": 7, "八": 8, "九": 9, "十": 10
    ]

    var segments: [BubbleSegment] = []
    var usedIndices = Set<Int>()
    var cursor = 0

    for m in matches {
        if m.range.location > cursor {
            let slice = nsString.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            if !slice.isEmpty {
                segments.append(.text(slice))
            }
        }

        var matchedIndex: Int? = nil
        for g in 1...3 {
            let r = m.range(at: g)
            if r.location != NSNotFound {
                let s = nsString.substring(with: r).trimmingCharacters(in: .whitespaces)
                if let cn = chineseNums[s] {
                    matchedIndex = cn
                } else if let num = Int(s) {
                    matchedIndex = num
                }
                break
            }
        }

        if let idx = matchedIndex, idx >= 1, idx <= attachments.count {
            usedIndices.insert(idx)
            segments.append(.capsule(path: attachments[idx - 1], index: idx))
        } else {
            segments.append(.text(nsString.substring(with: m.range)))
        }

        cursor = m.range.location + m.range.length
    }

    if cursor < nsString.length {
        let rest = nsString.substring(from: cursor)
        if !rest.isEmpty {
            segments.append(.text(rest))
        }
    }

    for (i, path) in attachments.enumerated() {
        let capsuleIdx = i + 1
        if !usedIndices.contains(capsuleIdx) {
            segments.append(.capsule(path: path, index: capsuleIdx))
        }
    }

    return segments
}

private struct MessageBubble: View {
    let message: ChatMessage
    let isThinking: Bool
    let canRollback: Bool

    @ObservedObject private var state = AgentState.shared
    @State private var isDrawerExpanded: Bool = false
    @State private var isHoveringUserRow: Bool = false

    private var isUser: Bool { message.role == "user" }
    private var isTool: Bool { message.role == "tool" }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if isUser { Spacer(minLength: 40) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                if isUser {
                    userBubble

                    if canRollback,
                       let cpId = message.checkpointId,
                       let sid = state.activeSessionId,
                       !state.isActiveSessionThinking {
                        Button {
                            AgentClient.shared.rollbackCheckpoint(sessionId: sid, checkpointId: cpId)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 10, weight: .medium))
                                Text(L10n.t("撤回", "Undo"))
                                    .font(OpenCodeTheme.Typography.micro)
                            }
                            .foregroundStyle(Color.white.opacity(isHoveringUserRow ? 0.72 : 0.30))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(state.isRollingBack)
                        .help(L10n.t("安全回滚到上一条对话", "Safely roll back to the previous turn"))
                    }
                } else {
                    assistantBubble
                }
            }
            .frame(maxWidth: 480, alignment: isUser ? .trailing : .leading)

            if !isUser { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .contentShape(Rectangle())
        .onHover { hovering in
            if isUser {
                withAnimation(.easeOut(duration: 0.15)) {
                    isHoveringUserRow = hovering
                }
            }
        }
    }

    private var userBubble: some View {
        let segments = parseBubbleSegments(content: message.content, attachments: message.attachments)
        return FlowLayout(spacing: 5, alignment: .leading) {
            ForEach(segments) { segment in
                switch segment {
                case .text(let text, _):
                    Text(styledUserText(text))
                        .font(OpenCodeTheme.Typography.body)
                        .lineSpacing(3.5)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)

                case .capsule(let path, let index, _):
                    AttachmentCapsule(path: path, index: index, maxWidth: 140)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.8)
        )
    }

    private func styledUserText(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        attributed.foregroundColor = Color.white.opacity(0.95)

        let nsText = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|(?<=\s))[\/@][A-Za-z0-9._:-]+(?=$|\s)"#) else {
            return attributed
        }
        let catalog = AgentState.shared.slashCatalogItems
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches {
            guard let swiftRange = Range(match.range, in: text),
                  let attrRange = Range(swiftRange, in: attributed) else { continue }
            let token = String(text[swiftRange])
            let isAtToken = token.hasPrefix("@")
            let bareName = String(token.dropFirst())
            let matchedItem = catalog.first { item in
                let nameMatches = item.name == bareName
                    || item.insertText.trimmingCharacters(in: .whitespacesAndNewlines) == token
                guard nameMatches else { return false }
                return isAtToken
                    ? (item.category == .plugin || item.category == .mcp)
                    : (item.category == .skill || item.category == .command)
            }
            let color: Color?
            if let item = matchedItem {
                color = slashCategoryColor(item.category)
            } else if catalog.isEmpty && !isAtToken {
                color = slashCategoryColor(.skill)
            } else {
                color = nil
            }
            if let color {
                attributed[attrRange].foregroundColor = color
            }
        }
        return attributed
    }

    private func slashCategoryColor(_ category: SlashItemCategory) -> Color {
        switch category {
        case .skill:
            return Color(red: 0.898, green: 0.663, blue: 0.369)
        case .plugin:
            return Color(red: 0.898, green: 0.753, blue: 0.482)
        case .mcp:
            return Color(red: 0.475, green: 0.722, blue: 1.0)
        case .command:
            return Color.white.opacity(0.72)
        }
    }

    @ViewBuilder
    private var assistantBubble: some View {
        AssistantTextBubble(content: message.content, isError: message.isError)
    }

    private var foreground: Color {
        if message.isError { return Color(red: 1.0, green: 0.55, blue: 0.55) }
        return Color.white.opacity(0.90)
    }

    private var background: Color {
        if message.isError { return Color.red.opacity(0.12) }
        return Color.white.opacity(0.06)
    }
}

// MARK: - Flow Layout
private struct FlowLayout: Layout {
    var spacing: CGFloat = 5
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 460
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            var size = subview.sizeThatFits(ProposedViewSize(width: max(1, maxWidth - currentX), height: nil))
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
            maxLineWidth = max(maxLineWidth, currentX - spacing)
        }
        return CGSize(width: min(maxLineWidth, maxWidth), height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var lines: [[(subview: LayoutSubview, size: CGSize)]] = []
        var currentLine: [(subview: LayoutSubview, size: CGSize)] = []
        var currentX: CGFloat = 0

        for subview in subviews {
            var size = subview.sizeThatFits(ProposedViewSize(width: max(1, maxWidth - currentX), height: nil))
            if currentX + size.width > maxWidth && !currentLine.isEmpty {
                lines.append(currentLine)
                currentLine = []
                currentX = 0
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            currentLine.append((subview, size))
            currentX += size.width + spacing
        }
        if !currentLine.isEmpty {
            lines.append(currentLine)
        }

        var currentY = bounds.minY
        for line in lines {
            let lineWidth = line.reduce(0) { $0 + $1.size.width } + CGFloat(max(0, line.count - 1)) * spacing
            let lineHeight = line.map(\.size.height).max() ?? 0

            var startX = bounds.minX
            if alignment == .trailing {
                startX = bounds.maxX - lineWidth
            }

            var itemX = startX
            for item in line {
                let itemY = currentY + (lineHeight - item.size.height) / 2
                item.subview.place(
                    at: CGPoint(x: itemX, y: itemY),
                    proposal: ProposedViewSize(item.size)
                )
                itemX += item.size.width + spacing
            }
            currentY += lineHeight + spacing
        }
    }
}

/// 与主界面 ActivityHeatmap 一致的 2x2 圆角微矩阵指示器（运行中顺时针呼吸，完成后静置定格）
private struct AgentSpinnerGlyph: View {
    var isAnimating: Bool = true
    var color: Color = .white
    var restingOpacity: Double = 0.50
    // 顺时针追踪序列：左上(0) -> 右上(1) -> 右下(3) -> 左下(2)
    private static let order = [0, 1, 3, 2]

    var body: some View {
        if isAnimating {
            TimelineView(.periodic(from: .now, by: 0.16)) { context in
                let step = Int(context.date.timeIntervalSinceReferenceDate / 0.16) % 4
                grid(activeStep: step)
            }
        } else {
            grid(activeStep: nil)
        }
    }

    private func grid(activeStep: Int?) -> some View {
        VStack(spacing: 1.5) {
            HStack(spacing: 1.5) {
                cell(index: 0, activeStep: activeStep)
                cell(index: 1, activeStep: activeStep)
            }
            HStack(spacing: 1.5) {
                cell(index: 2, activeStep: activeStep)
                cell(index: 3, activeStep: activeStep)
            }
        }
        .frame(width: 13, height: 13, alignment: .center)
    }

    private func cell(index: Int, activeStep: Int?) -> some View {
        let opacity: Double
        if let activeStep {
            let pos = Self.order.firstIndex(of: index) ?? 0
            let dist = (activeStep - pos + 4) % 4
            opacity = switch dist {
            case 0: 0.92
            case 1: 0.52
            case 2: 0.24
            default: 0.12
            }
        } else {
            // 静置定格态：对角微亮呼应热力图阶梯明暗
            opacity = (index == 0 || index == 3) ? restingOpacity : restingOpacity * 0.48
        }
        return RoundedRectangle(cornerRadius: 1.1, style: .continuous)
            .fill(color.opacity(opacity))
            .frame(width: 4.2, height: 4.2)
    }
}

/// 初始等待态（与运行中流光行无缝衔接，无气泡、无三点）
private struct ThinkingBubble: View {
    var body: some View {
        HStack(spacing: 6) {
            AgentSpinnerGlyph()
            ShimmerText(L10n.t("正在思考与规划...", "Thinking & planning..."))
            Spacer(minLength: 0)
        }
        .frame(height: 22, alignment: .leading)
    }
}
