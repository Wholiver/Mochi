import SwiftUI
import Combine

public struct ChatMessage: Identifiable, Equatable, Codable {
    public let id: UUID
    public let role: String // "user", "assistant", "system", "tool"
    public var content: String
    public let timestamp: Date
    public var toolName: String?
    public var isError: Bool
    /// Intermediate human status line (`narrate`), distinct from the final reply.
    public var isNarration: Bool
    public var attachments: [String]

    public init(
        id: UUID = UUID(),
        role: String,
        content: String,
        timestamp: Date = Date(),
        toolName: String? = nil,
        isError: Bool = false,
        isNarration: Bool = false,
        attachments: [String] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.toolName = toolName
        self.isError = isError
        self.isNarration = isNarration
        self.attachments = attachments
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp, toolName, isError, isNarration, attachments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(String.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        toolName = try c.decodeIfPresent(String.self, forKey: .toolName)
        isError = try c.decodeIfPresent(Bool.self, forKey: .isError) ?? false
        isNarration = try c.decodeIfPresent(Bool.self, forKey: .isNarration) ?? false
        attachments = try c.decodeIfPresent([String].self, forKey: .attachments) ?? []
    }
}

public struct ChatSession: Identifiable, Equatable, Codable {
    public let id: UUID
    public var title: String
    public var messages: [ChatMessage]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "新对话",
        messages: [ChatMessage] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
    }

    public var preview: String {
        if let last = messages.last(where: { $0.role == "user" || $0.role == "assistant" }) {
            var text = last.content.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty && !last.attachments.isEmpty {
                let count = last.attachments.count
                let first = URL(fileURLWithPath: last.attachments[0]).lastPathComponent
                text = count == 1 ? "[附件] \(first)" : "[附件] \(count) 个文件"
            }
            return text.count > 36 ? String(text.prefix(36)) + "…" : text
        }
        return "空对话"
    }
}

public enum ChatPane: Equatable {
    /// Main home: Bloub + activity heatmap
    case hub
    /// Conversation session picker
    case list
    /// Active transcript after sending / opening a session
    case thread
}

public struct SubAgentTaskInfo: Identifiable, Equatable, Codable {
    public let id: String
    public let name: String // "Claude Code" or "Codex" or "CLI Runner"
    public var status: String // "Running", "Completed", "Failed", "Terminated"
    public var currentCommand: String
    public var logs: [String]
    public let startedAt: Date
    public var endedAt: Date?

    public var isRunning: Bool { status == "Running" }

    public init(
        id: String = UUID().uuidString,
        name: String,
        status: String = "Running",
        currentCommand: String = "",
        logs: [String] = [],
        startedAt: Date = Date(),
        endedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.currentCommand = currentCommand
        self.logs = logs
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

public struct SafetyConfirmation: Identifiable, Equatable {
    public let id: UUID
    public let command: String
    public let reason: String
    public let onConfirm: () -> Void
    public let onReject: () -> Void

    public init(id: UUID = UUID(), command: String, reason: String, onConfirm: @escaping () -> Void, onReject: @escaping () -> Void) {
        self.id = id
        self.command = command
        self.reason = reason
        self.onConfirm = onConfirm
        self.onReject = onReject
    }

    public static func == (lhs: SafetyConfirmation, rhs: SafetyConfirmation) -> Bool {
        lhs.id == rhs.id && lhs.command == rhs.command
    }
}

@MainActor
public final class AgentState: ObservableObject {
    public static let shared = AgentState()

    @Published public var config: AppConfig = .load()
    @Published public var isExpanded: Bool = false
    @Published public var bloubState: String = "idle"
    @Published public var bloubShape: String = "squircle"
    @Published public var chatSessions: [ChatSession] = []
    @Published public var activeSessionId: UUID? = nil
    @Published public var chatPane: ChatPane = .hub
    @Published public var currentInput: String = ""
    @Published public var isThinking: Bool = false
    @Published public var streamingResponse: String = ""
    /// Humanized intermediate narration from the agent runtime (`narrate` SSE events).
    @Published public var currentNarration: String = ""
    /// When true, the next stream delta starts a new assistant bubble (multi-step narrate).
    private var streamingSegmentSealed: Bool = false
    @Published public var activeTasks: [SubAgentTaskInfo] = []
    @Published public var currentSafetyPrompt: SafetyConfirmation? = nil
    @Published public var showSettings: Bool = false
    @Published public var showSubAgentDrawer: Bool = false

    /// 标记用户当前是否正在与输入组件交互（输入框获焦、有未发送文本、有附件等），处于输入状态下全屏切换不自动收起
    @Published public var isInputActive: Bool = false

    /// 用户拖拽或选取添加到输入框的附件文件列表
    @Published public var attachedFiles: [URL] = []

    /// 标记用户是否正拖拽文件掠过刘海区域（防止被通用鼠标离开逻辑误收起）
    @Published public var isDraggingFileOverNotch: Bool = false

    /// 正在拖拽中的文件名列表（用于全屏拖拽界面实时展示）
    @Published public var draggingFileNames: [String] = []

    /// 请求将输入框聚焦
    @Published public var shouldFocusInput: Bool = false

    /// 正在后台运行生成任务的会话集合，保证切换视图或收起刘海时不中断后台任务
    @Published public var runningSessionIds: Set<UUID> = []

    /// 用户在对话界面中动态拉伸调整的高度（离开对话界面后自动置为 nil 恢复默认）
    @Published public var conversationCustomHeight: CGFloat? = nil

    /// 用户是否正在拖拽拉伸刘海高度（拖拽中彻底抑制自动收起与点击穿透）
    @Published public var isDraggingNotchHeight: Bool = false

    /// Expanded notch content height (grows with multi-line composer / custom resize).
    @Published public var notchOpenHeight: CGFloat = 312

    public static var sessionsFileURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/notch-agent/sessions.json")
    }

    public static var tasksFileURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/notch-agent/tasks.json")
    }

    private var saveSessionsWorkItem: DispatchWorkItem?

    private init() {
        self.bloubShape = config.characterShape
        self.chatSessions = Self.loadSessionsFromDisk()
        self.activeTasks = Self.loadTasksFromDisk()
        // Restart cannot resume in-flight tool rows; clear stale Running so compact status stays idle.
        var clearedStaleRunning = false
        for i in activeTasks.indices where activeTasks[i].status == "Running" {
            activeTasks[i].status = "Terminated"
            activeTasks[i].endedAt = activeTasks[i].endedAt ?? Date()
            clearedStaleRunning = true
        }
        if clearedStaleRunning {
            saveTasksToDisk()
        }
        // Restore last active session if it still exists; otherwise leave nil (hub starts fresh).
        if let saved = Self.loadActiveSessionId(),
           chatSessions.contains(where: { $0.id == saved }) {
            self.activeSessionId = saved
        }
    }

    // MARK: - Persistence across restarts

    public func saveAll() {
        saveSessionsToDisk(immediate: true)
        saveTasksToDisk()
        saveActiveSessionId()
    }

    public func saveSessionsToDisk(immediate: Bool = false) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let url = Self.sessionsFileURL
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(self.chatSessions) {
                try? data.write(to: url, options: .atomic)
            }
            self.saveActiveSessionId()
        }
        saveSessionsWorkItem?.cancel()
        if immediate {
            work.perform()
        } else {
            saveSessionsWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func saveActiveSessionId() {
        let url = Self.activeSessionFileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let id = activeSessionId {
            try? id.uuidString.data(using: .utf8)?.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func loadActiveSessionId() -> UUID? {
        let url = activeSessionFileURL
        guard let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let id = UUID(uuidString: str) else {
            return nil
        }
        return id
    }

    public static var activeSessionFileURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/notch-agent/active-session.txt")
    }

    public func saveTasksToDisk() {
        let url = Self.tasksFileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(self.activeTasks) {
            try? data.write(to: url)
        }
    }

    public static func loadSessionsFromDisk() -> [ChatSession] {
        let url = sessionsFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ChatSession].self, from: data)) ?? []
    }

    public static func loadTasksFromDisk() -> [SubAgentTaskInfo] {
        let url = tasksFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SubAgentTaskInfo].self, from: data)) ?? []
    }

    // MARK: - State & Sessions Management

    // MARK: - Model Options & Custom Models

    public static func makeModelOption(id: String, isCurrent: Bool = false) -> PromptModelOption {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        let tag: String
        let name: String

        if lower.contains("deepseek-reasoner") || lower == "deepseek-r1" || lower.contains("/deepseek-r1") {
            tag = isCurrent ? "当前" : "Reason"
            name = "DeepSeek R1"
        } else if lower == "deepseek-chat" || lower == "deepseek-v3" {
            tag = isCurrent ? "当前" : "Cloud"
            name = "DeepSeek V3"
        } else if lower.contains("deepseek-ai/deepseek-v3") {
            tag = isCurrent ? "当前" : "Cloud"
            name = "DeepSeek V3 (硅基)"
        } else if lower == "gpt-4o" {
            tag = isCurrent ? "当前" : "Cloud"
            name = "GPT-4o"
        } else if lower.contains("gpt-4o-mini") {
            tag = isCurrent ? "当前" : "Fast"
            name = "GPT-4o Mini"
        } else if lower.contains("qwen") {
            tag = isCurrent ? "当前" : "Local"
            name = trimmed.contains("2.5") ? "Qwen 2.5 Coder" : trimmed
        } else if lower.contains("gemini") {
            tag = isCurrent ? "当前" : "Google"
            name = trimmed
        } else if lower.contains("claude") {
            tag = isCurrent ? "当前" : "Anthropic"
            name = trimmed
        } else {
            tag = isCurrent ? "当前" : "Custom"
            name = trimmed
        }

        return PromptModelOption(id: trimmed, name: name, tag: tag)
    }

    public var availableModelOptions: [PromptModelOption] {
        var options: [PromptModelOption] = []
        var seenIds = Set<String>()

        // 1. Current active model from config
        let current = config.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty {
            options.append(Self.makeModelOption(id: current, isCurrent: true))
            seenIds.insert(current)
        }

        // 2. Custom models added by user
        for m in config.customModels {
            let trimmed = m.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !seenIds.contains(trimmed) {
                options.append(Self.makeModelOption(id: trimmed, isCurrent: false))
                seenIds.insert(trimmed)
            }
        }

        // 3. Preset standard models
        let presets = [
            ("gpt-4o", "GPT-4o", "Cloud"),
            ("deepseek-chat", "DeepSeek V3", "Cloud"),
            ("deepseek-reasoner", "DeepSeek R1", "Reason"),
            ("qwen2.5-coder", "Qwen 2.5 Coder", "Local")
        ]

        for (id, name, tag) in presets {
            if !seenIds.contains(id) {
                options.append(PromptModelOption(id: id, name: name, tag: tag))
                seenIds.insert(id)
            }
        }

        return options
    }

    public func addCustomModel(_ modelId: String) {
        let trimmed = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !config.customModels.contains(trimmed) {
            config.customModels.insert(trimmed, at: 0)
        }
        config.save()
        objectWillChange.send()
    }

    public func removeCustomModel(_ modelId: String) {
        let trimmed = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        config.customModels.removeAll(where: { $0 == trimmed })
        config.save()
        objectWillChange.send()
    }

    /// Messages of the active session (empty when none).
    public var chatMessages: [ChatMessage] {
        guard let id = activeSessionId,
              let session = chatSessions.first(where: { $0.id == id }) else {
            return []
        }
        return session.messages
    }

    public var sortedSessions: [ChatSession] {
        chatSessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func isSessionRunning(_ id: UUID) -> Bool {
        runningSessionIds.contains(id)
    }

    /// Thinking indicator for the currently viewed session only.
    public var isActiveSessionThinking: Bool {
        guard let id = activeSessionId else { return false }
        return runningSessionIds.contains(id) || (isThinking && activeSessionId == id)
    }

    // MARK: - Attached Files & Input Management

    public func addAttachedFiles(_ urls: [URL]) {
        for url in urls {
            let standardized = url.standardizedFileURL
            if !attachedFiles.contains(where: { $0.standardizedFileURL == standardized }) {
                attachedFiles.append(standardized)
            }
        }
        isInputActive = true
        shouldFocusInput = true
    }

    public func removeAttachedFile(_ url: URL) {
        let standardized = url.standardizedFileURL
        attachedFiles.removeAll(where: { $0.standardizedFileURL == standardized || $0 == url })
    }

    public func clearAttachedFiles() {
        attachedFiles.removeAll()
        draggingFileNames.removeAll()
    }

    public func prepareForInput() {
        showSettings = false
        shouldFocusInput = true
        isInputActive = true
    }

    public func setBloubState(_ state: String) {
        self.bloubState = state
    }

    public func startThinking(sessionId: UUID? = nil) {
        if let sid = sessionId {
            runningSessionIds.insert(sid)
            if activeSessionId == nil {
                activeSessionId = sid
            }
        }
        self.isThinking = true
        self.streamingResponse = ""
        self.currentNarration = ""
        self.streamingSegmentSealed = false
        self.setBloubState("thinking")
        saveActiveSessionId()
    }

    public func finishThinking(sessionId: UUID? = nil) {
        if let sid = sessionId {
            runningSessionIds.remove(sid)
        }
        if runningSessionIds.isEmpty {
            self.isThinking = false
            self.streamingResponse = ""
            self.currentNarration = ""
            self.streamingSegmentSealed = false
            // Clear any tool rows still marked Running for this finished turn.
            for i in activeTasks.indices where activeTasks[i].status == "Running" {
                activeTasks[i].status = "Completed"
                activeTasks[i].endedAt = Date()
            }
            saveTasksToDisk()
            self.setBloubState("idle")
        }
    }

    public func finishAllThinking() {
        runningSessionIds.removeAll()
        self.isThinking = false
        self.streamingResponse = ""
        self.currentNarration = ""
        self.streamingSegmentSealed = false
        for i in activeTasks.indices where activeTasks[i].status == "Running" {
            activeTasks[i].status = "Terminated"
            activeTasks[i].endedAt = Date()
        }
        saveTasksToDisk()
        self.setBloubState("idle")
    }

    /// Close the current streaming bubble so the next delta becomes a new message.
    /// Used between multi-step narrate → tools → narrate cycles.
    public func sealStreamingAssistantSegment() {
        streamingSegmentSealed = true
        currentNarration = ""
    }

    /// 后台流式追加助手回复内容，精准定位目标 Session，离开对话界面后继续写入不中断
    public func appendStreamingAssistantMessage(
        sessionId: UUID,
        delta: String,
        isNarration: Bool = false
    ) {
        ensureActiveSession(targetId: sessionId)
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionId }) else { return }

        let canContinueLast: Bool = {
            guard !streamingSegmentSealed else { return false }
            guard let lastIdx = chatSessions[idx].messages.indices.last else { return false }
            let last = chatSessions[idx].messages[lastIdx]
            guard last.role == "assistant" else { return false }
            guard isThinking || runningSessionIds.contains(sessionId) else { return false }
            // Keep chunks of the same segment together; don't merge narrate into final (or vice versa).
            return last.isNarration == isNarration
        }()

        if canContinueLast, let lastIdx = chatSessions[idx].messages.indices.last {
            chatSessions[idx].messages[lastIdx].content += delta
            chatSessions[idx].updatedAt = Date()
        } else {
            streamingSegmentSealed = false
            let msg = ChatMessage(role: "assistant", content: delta, isNarration: isNarration)
            chatSessions[idx].messages.append(msg)
            chatSessions[idx].updatedAt = Date()
        }

        if activeSessionId == sessionId {
            streamingResponse += delta
        }

        saveSessionsToDisk()
    }

    public func upsertToolTask(callId: String, tool: String, command: String) {
        if let idx = activeTasks.firstIndex(where: { $0.id == callId }) {
            activeTasks[idx].status = "Running"
            activeTasks[idx].currentCommand = command
        } else {
            let task = SubAgentTaskInfo(
                id: callId,
                name: tool,
                status: "Running",
                currentCommand: command,
                logs: []
            )
            activeTasks.insert(task, at: 0)
        }
        saveTasksToDisk()
    }

    public func finishToolTask(callId: String, result: String, isError: Bool) {
        if let idx = activeTasks.firstIndex(where: { $0.id == callId }) {
            activeTasks[idx].status = isError ? "Failed" : "Completed"
            activeTasks[idx].endedAt = Date()
            let firstLines = result.split(separator: "\n").prefix(5).map(String.init)
            activeTasks[idx].logs.append(contentsOf: firstLines)
        }
        saveTasksToDisk()
    }

    public func syncTodos(todos: [[String: Any]]) {
        for item in todos {
            guard let text = item["text"] as? String else { continue }
            let id = (item["id"] as? String) ?? text
            let rawStatus = (item["status"] as? String) ?? "pending"
            let mappedStatus: String
            switch rawStatus {
            case "completed": mappedStatus = "Completed"
            case "in_progress": mappedStatus = "Running"
            default: mappedStatus = "Pending"
            }

            if let idx = activeTasks.firstIndex(where: { $0.id == id }) {
                activeTasks[idx].status = mappedStatus
            } else {
                let task = SubAgentTaskInfo(
                    id: id,
                    name: "任务步骤",
                    status: mappedStatus,
                    currentCommand: text
                )
                activeTasks.append(task)
            }
        }
        saveTasksToDisk()
    }

    public func addMessage(
        role: String,
        content: String,
        toolName: String? = nil,
        isError: Bool = false,
        attachments: [String] = []
    ) {
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackTitle = attachments.first.flatMap { URL(fileURLWithPath: $0).lastPathComponent }
        let seedTitle = trimmedContent.isEmpty ? fallbackTitle : trimmedContent
        ensureActiveSession(seedingTitleFrom: role == "user" ? seedTitle : nil)
        guard let id = activeSessionId,
              let idx = chatSessions.firstIndex(where: { $0.id == id }) else { return }

        let msg = ChatMessage(
            role: role,
            content: content,
            toolName: toolName,
            isError: isError,
            attachments: attachments
        )
        chatSessions[idx].messages.append(msg)
        chatSessions[idx].updatedAt = Date()
        if role == "user", chatSessions[idx].title == "新对话" || chatSessions[idx].messages.filter({ $0.role == "user" }).count == 1 {
            if let titleSource = seedTitle, !titleSource.isEmpty {
                chatSessions[idx].title = Self.makeTitle(from: titleSource)
            }
        }
        saveSessionsToDisk()
    }

    /// Continue the current session thread (create one if missing).
    public func beginOrContinueThread() {
        ensureActiveSession()
        chatPane = .thread
        saveActiveSessionId()
    }

    /// Always allocate a brand-new conversation (used when sending from hub/home).
    @discardableResult
    public func beginFreshThread(titleHint: String? = nil) -> UUID {
        conversationCustomHeight = nil
        streamingResponse = ""
        currentNarration = ""
        var session = ChatSession()
        if let titleHint, !titleHint.isEmpty {
            session.title = Self.makeTitle(from: titleHint)
        }
        chatSessions.insert(session, at: 0)
        activeSessionId = session.id
        chatPane = .thread
        saveSessionsToDisk(immediate: true)
        return session.id
    }

    public func openSession(_ id: UUID) {
        guard chatSessions.contains(where: { $0.id == id }) else { return }
        activeSessionId = id
        chatPane = .thread
        saveActiveSessionId()
    }

    /// 离开对话详情返回会话列表：对话继续在后台运行，并重置自定义高度为默认
    public func showSessionList() {
        conversationCustomHeight = nil
        chatPane = .list
        saveActiveSessionId()
    }

    /// 离开对话详情返回主页：对话继续在后台运行，并重置自定义高度为默认
    public func showHub() {
        conversationCustomHeight = nil
        chatPane = .hub
    }

    /// 发起全新对话：回到主页输入，不绑定旧 session
    public func startNewChat() {
        conversationCustomHeight = nil
        activeSessionId = nil
        streamingResponse = ""
        currentNarration = ""
        chatPane = .hub
        saveActiveSessionId()
    }

    public func clearChat() {
        conversationCustomHeight = nil
        if let id = activeSessionId {
            chatSessions.removeAll { $0.id == id }
            runningSessionIds.remove(id)
        }
        activeSessionId = nil
        streamingResponse = ""
        currentNarration = ""
        chatPane = .list
        saveSessionsToDisk(immediate: true)
    }

    public func deleteSession(_ id: UUID) {
        chatSessions.removeAll { $0.id == id }
        runningSessionIds.remove(id)
        if activeSessionId == id {
            activeSessionId = nil
            conversationCustomHeight = nil
            streamingResponse = ""
            currentNarration = ""
        }
        chatPane = .list
        saveSessionsToDisk(immediate: true)
    }

    private func ensureActiveSession(seedingTitleFrom content: String? = nil, targetId: UUID? = nil) {
        if let tid = targetId {
            if chatSessions.contains(where: { $0.id == tid }) {
                if activeSessionId == nil { activeSessionId = tid }
                return
            }
            var session = ChatSession(id: tid)
            if let content, !content.isEmpty {
                session.title = Self.makeTitle(from: content)
            }
            chatSessions.insert(session, at: 0)
            if activeSessionId == nil { activeSessionId = tid }
            saveSessionsToDisk(immediate: true)
            return
        }
        if let id = activeSessionId, chatSessions.contains(where: { $0.id == id }) {
            return
        }
        var session = ChatSession()
        if let content, !content.isEmpty {
            session.title = Self.makeTitle(from: content)
        }
        chatSessions.insert(session, at: 0)
        activeSessionId = session.id
        saveSessionsToDisk(immediate: true)
    }

    private static func makeTitle(from content: String) -> String {
        let text = content.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "新对话" }
        return text.count > 20 ? String(text.prefix(20)) + "…" : text
    }

    public var runningTasks: [SubAgentTaskInfo] {
        activeTasks.filter(\.isRunning)
    }

    public var historicalTasks: [SubAgentTaskInfo] {
        activeTasks
            .filter { !$0.isRunning }
            .sorted { ($0.endedAt ?? $0.startedAt) > ($1.endedAt ?? $1.startedAt) }
    }

    public func markTaskFinished(id: String, status: String) {
        guard let idx = activeTasks.firstIndex(where: { $0.id == id }) else { return }
        activeTasks[idx].status = status
        activeTasks[idx].endedAt = Date()
        trimTaskHistoryIfNeeded()
        saveTasksToDisk()
    }

    public func clearTaskHistory() {
        activeTasks.removeAll { !$0.isRunning }
        saveTasksToDisk()
    }

    private func trimTaskHistoryIfNeeded(limit: Int = 30) {
        let history = historicalTasks
        guard history.count > limit else { return }
        let keepIds = Set(history.prefix(limit).map(\.id))
        activeTasks.removeAll { task in
            !task.isRunning && !keepIds.contains(task.id)
        }
    }
}
