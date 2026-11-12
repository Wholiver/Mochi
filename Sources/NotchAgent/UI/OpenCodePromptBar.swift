import SwiftUI
import UniformTypeIdentifiers

private struct TrailingWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 160
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Composer tray — multi-line input with inline capsule attachments (Cursor / modern AI prompt style).
/// Adapts seamlessly between single-line pill (Image 2) and expanded card with bottom toolbar (Image 3).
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
    var onAttach: () -> Void
    var onSend: () -> Void
    var onRemoveFile: ((URL) -> Void)? = nil
    var onSelectModel: ((PromptModelOption) -> Void)? = nil

    @State private var dynamicLineCount: Int = 1
    @State private var trailingControlsWidth: CGFloat = 160
    @State private var popoverKind: String? = nil
    @State private var popoverQuery: String = ""

    private let editorLineHeight: CGFloat = 19
    /// Control size for + and send buttons.
    private let controlSize: CGFloat = 26

    /// Expand when text wraps, or when attachments would crowd the single-line tray.
    private var isMultiLine: Bool {
        dynamicLineCount > 1 || attachedFiles.count >= 2
    }

    private var editorHeight: CGFloat {
        if isMultiLine {
            // Capsule rows are taller than plain text rows.
            let lineH: CGFloat = attachedFiles.isEmpty
                ? editorLineHeight
                : max(editorLineHeight, AttachmentCapsuleStyle.capsuleHeight)
            let lines = min(ComposerMetrics.maxLines, max(2, dynamicLineCount))
            return CGFloat(lines) * lineH + 4
        } else {
            return controlSize
        }
    }

    public var body: some View {
        ZStack(alignment: isMultiLine ? .bottom : .center) {
            // Text Editor Area
            VStack(alignment: .leading, spacing: 0) {
                NotchMultilineEditor(
                    text: $text,
                    attachedFiles: $attachedFiles,
                    isFocused: isFocused,
                    placeholder: "说说要我帮你做什么…",
                    onSubmit: onSend,
                    onLineCountChanged: { count in
                        if dynamicLineCount != count {
                            dynamicLineCount = count
                        }
                    },
                    onAttachFile: onAttach,
                    onPopoverChange: { kind, query in
                        withAnimation(.easeOut(duration: 0.12)) {
                            popoverKind = kind
                            popoverQuery = query
                        }
                    }
                )
                .frame(height: editorHeight)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, isMultiLine ? 4 : (controlSize + 8))
                .padding(.trailing, isMultiLine ? 4 : (trailingControlsWidth + 8))

                if isMultiLine {
                    Spacer()
                        .frame(height: controlSize + 8)
                }
            }

            // Toolbar: single unified instance of attachButton and rightControls
            HStack(alignment: .center, spacing: 6) {
                attachButton

                Spacer(minLength: 8)
                    .allowsHitTesting(false)

                rightControls
            }
            .frame(height: controlSize)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Color(red: 0.12, green: 0.12, blue: 0.13),
            in: RoundedRectangle(cornerRadius: isMultiLine ? 16 : 20, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: isMultiLine ? 16 : 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            if isModelMenuOpen {
                modelListMenu
                    .padding(.trailing, 36)
                    .offset(y: -36)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let kind = popoverKind {
                if kind == "at" {
                    atMentionPopover
                        .padding(.leading, 8)
                        .offset(y: -38)
                } else if kind == "slash" {
                    slashCommandsPopover
                        .padding(.leading, 8)
                        .offset(y: -38)
                }
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isMultiLine)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: dynamicLineCount)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: attachedFiles.count)
        .onDrop(of: [.fileURL], isTargeted: isDropTargeted) { handleDrop($0) }
        .onPreferenceChange(TrailingWidthKey.self) { newWidth in
            if newWidth > 40 && abs(trailingControlsWidth - newWidth) > 1 {
                trailingControlsWidth = newWidth
            }
        }
    }

    private var rightControls: some View {
        HStack(alignment: .center, spacing: 6) {
            modelListButton
            sendButton
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: TrailingWidthKey.self, value: geo.size.width)
            }
        )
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
        .help("添加附件")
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
        .help("发送 · ⌘↩")
    }

    private var modelListButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.12)) {
                isModelMenuOpen.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedModel.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 130)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.4))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                Color.white.opacity(isModelMenuOpen ? 0.14 : 0.08),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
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

            Divider()
                .background(Color.white.opacity(0.1))
                .padding(.vertical, 2)

            Button {
                withAnimation(.easeOut(duration: 0.1)) {
                    isModelMenuOpen = false
                }
                AgentState.shared.showSettings = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.7))
                    Text("管理模型与配置...")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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

    private var atMentionPopover: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("AGENTS")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.38))
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)

            let agents: [(id: String, name: String, desc: String)] = [
                ("build", "build", "全能编码构建 Agent"),
                ("plan", "plan", "只读分析规划 Agent"),
                ("general", "general", "日常通用问答 Agent"),
                ("mac", "mac", "桌面自动化操控 Agent")
            ]
            let filteredAgents = agents.filter { popoverQuery.isEmpty || $0.name.localizedCaseInsensitiveContains(popoverQuery) }

            ForEach(filteredAgents, id: \.id) { agent in
                Button {
                    NotificationCenter.default.post(
                        name: NSNotification.Name("NotchInsertPill"),
                        object: ["type": "agent", "name": agent.name]
                    )
                    withAnimation(.easeOut(duration: 0.1)) { popoverKind = nil }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "brain")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(red: 0.99, green: 0.84, blue: 0.23))
                        Text("@\(agent.name)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                        Spacer(minLength: 8)
                        Text(agent.desc)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(Color.clear, in: RoundedRectangle(cornerRadius: 6))
            }

            if !attachedFiles.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.08))
                    .padding(.vertical, 2)

                Text("FILES")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.38))
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .padding(.bottom, 2)

                ForEach(attachedFiles, id: \.self) { file in
                    Button {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("NotchInsertPill"),
                            object: ["type": "file", "path": file.path]
                        )
                        withAnimation(.easeOut(duration: 0.1)) { popoverKind = nil }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(red: 0.98, green: 0.70, blue: 0.51))
                            Text(file.lastPathComponent)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(Color.clear, in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(4)
        .frame(minWidth: 220, maxWidth: 280)
        .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 14, y: 4)
    }

    private var slashCommandsPopover: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("COMMANDS")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.38))
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)

            let commands: [(trigger: String, title: String, desc: String)] = [
                ("clear", "清空会话", "开始新会话并清理上下文"),
                ("compact", "压缩上下文", "精简历史消息节省 Token"),
                ("help", "使用帮助", "查看快捷键与 Agent 指南"),
                ("status", "系统状态", "检查运行时与模型配置"),
                ("skills", "技能中心", "查看当前可用能力技能"),
                ("models", "模型管理", "快速管理大语言模型")
            ]
            let filtered = commands.filter { popoverQuery.isEmpty || $0.trigger.localizedCaseInsensitiveContains(popoverQuery) }

            ForEach(filtered, id: \.trigger) { cmd in
                Button {
                    text = "/\(cmd.trigger)"
                    withAnimation(.easeOut(duration: 0.1)) { popoverKind = nil }
                    if cmd.trigger == "clear" || cmd.trigger == "compact" {
                        onSend()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "terminal")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(red: 0.0, green: 0.81, blue: 0.73))
                        Text("/\(cmd.trigger)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                        Spacer(minLength: 8)
                        Text(cmd.desc)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.4))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(Color.clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(4)
        .frame(minWidth: 230, maxWidth: 300)
        .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 14, y: 4)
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
}

// MARK: - Line counting

enum ComposerMetrics {
    static let maxLines = 6
    static let lineHeight: CGFloat = 18
    /// Base expanded height for home / files / settings tab.
    static let stableOpenHeight: CGFloat = 312
    /// Default expanded height for the conversation thread area (taller for reading messages comfortably).
    static let conversationDefaultHeight: CGFloat = 460
    static let baseOpenHeight: CGFloat = stableOpenHeight
    static let conversationOpenHeight: CGFloat = conversationDefaultHeight
    static let tasksOpenHeight: CGFloat = conversationDefaultHeight
    static let bodyContentHeight: CGFloat = 220
    static let attachmentRowExtra: CGFloat = 0

    static func visibleLineCount(for text: String) -> Int {
        if text.isEmpty { return 1 }
        let hard = text.components(separatedBy: "\n").count
        return min(maxLines, max(1, hard))
    }

    static func composerExtra(text: String, hasAttachments: Bool = false, lineCount: Int = 1) -> CGFloat {
        // Window height remains stable; the composer expands inside the view.
        return 0
    }

    static func openHeight(text: String = "", hasAttachments: Bool = false, isConversation: Bool = false, lineCount: Int = 1) -> CGFloat {
        return isConversation ? conversationDefaultHeight : stableOpenHeight
    }
}
