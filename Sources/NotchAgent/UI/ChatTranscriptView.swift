import SwiftUI
import AppKit

/// Compact message list — messages only, no session header chrome.
public struct ChatTranscriptView: View {
    let messages: [ChatMessage]
    let isThinking: Bool

    @State private var isNearBottom = true
    @State private var contentVersion = 0

    public init(messages: [ChatMessage], isThinking: Bool, statusLine: String = "") {
        self.messages = messages
        self.isThinking = isThinking
    }

    /// Dots only while waiting for the first assistant token of this turn.
    private var showThinkingBubble: Bool {
        guard isThinking else { return false }
        guard let last = messages.last else { return true }
        return last.role == "user"
    }

    public var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(messages) { message in
                            MessageBubble(message: message)
                                .id(message.id)
                        }

                        if showThinkingBubble {
                            ThinkingBubble()
                                .id("thinking")
                        }

                        Color.clear
                            .frame(height: 8)
                            .id("bottom")
                            .onAppear { isNearBottom = true }
                            .onDisappear { isNearBottom = false }
                    }
                    .padding(.bottom, 4)
                    .background(
                        ScrollViewContentHeightReader(version: $contentVersion)
                    )
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .onChange(of: messages.count) { _ in
                    guard isNearBottom || isThinking else { return }
                    scrollToBottom(proxy)
                }
                .onChange(of: contentVersion) { _ in
                    guard isNearBottom && isThinking else { return }
                    scrollToBottom(proxy, animated: false)
                }
                .onChange(of: showThinkingBubble) { show in
                    if show { scrollToBottom(proxy) }
                }
                .onAppear {
                    scrollToBottom(proxy, animated: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let action = {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) { action() }
        } else {
            action()
        }
    }
}

/// Bumps a version when scroll content size changes (streaming text growth).
private struct ScrollViewContentHeightReader: View {
    @Binding var version: Int

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .preference(key: ContentHeightKey.self, value: geo.size.height)
        }
        .onPreferenceChange(ContentHeightKey.self) { _ in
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

// MARK: - Bubbles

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

    private var isUser: Bool { message.role == "user" }
    private var isTool: Bool { message.role == "tool" }
    private var isNarration: Bool { message.isNarration }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if isUser { Spacer(minLength: 40) }

            let segments = parseBubbleSegments(content: message.content, attachments: message.attachments)

            FlowLayout(spacing: 5, alignment: isUser ? .trailing : .leading) {
                ForEach(segments) { segment in
                    switch segment {
                    case .text(let text, _):
                        Text(text)
                            .font(.system(
                                size: isNarration ? 12.5 : 13,
                                weight: .regular,
                                design: isTool ? .monospaced : .default
                            ))
                            .foregroundStyle(foreground)
                            .lineSpacing(3)
                            .multilineTextAlignment(isUser ? .trailing : .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)

                    case .capsule(let path, let index, _):
                        AttachmentCapsule(path: path, index: index, maxWidth: 140)
                    }
                }
            }
            .padding(.horizontal, isNarration ? 10 : 11)
            .padding(.vertical, isNarration ? 5 : 7)
            .background(background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .frame(maxWidth: 460, alignment: isUser ? .trailing : .leading)

            if !isUser { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    private var foreground: Color {
        if message.isError { return Color(red: 1.0, green: 0.55, blue: 0.55) }
        if isUser { return .white }
        if isTool { return Color.white.opacity(0.7) }
        if isNarration { return Color.white.opacity(0.62) }
        return Color.white.opacity(0.88)
    }

    private var background: Color {
        if message.isError { return Color.red.opacity(0.12) }
        if isUser { return Color.white.opacity(0.12) }
        if isTool { return Color.white.opacity(0.05) }
        if isNarration { return Color.white.opacity(0.03) }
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

private struct ThinkingBubble: View {
    var body: some View {
        HStack {
            ThinkingDots()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Spacer(minLength: 40)
        }
    }
}

private struct ThinkingDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.28)) { context in
            let phase = Int(context.date.timeIntervalSinceReferenceDate / 0.28) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(Color.white.opacity(i == phase ? 0.85 : 0.28))
                        .frame(width: 4, height: 4)
                }
            }
        }
    }
}
