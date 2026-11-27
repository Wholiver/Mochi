import SwiftUI
import Combine

public struct NativeDiffLine: Identifiable, Equatable, Codable {
    public var id: String { "\(type)_\(oldLine ?? 0)_\(newLine ?? 0)_\(content)" }
    public let type: String // "add", "del", "context"
    public let oldLine: Int?
    public let newLine: Int?
    public let content: String

    public init(type: String, oldLine: Int? = nil, newLine: Int? = nil, content: String) {
        self.type = type
        self.oldLine = oldLine
        self.newLine = newLine
        self.content = content
    }
}

public struct NativeDiffHunkFile: Identifiable, Equatable, Codable {
    public var id: String { filePath }
    public let filePath: String
    public let additions: Int
    public let deletions: Int
    public let lines: [NativeDiffLine]
    public let patch: String

    public init(filePath: String, additions: Int, deletions: Int, lines: [NativeDiffLine] = [], patch: String = "") {
        self.filePath = filePath
        self.additions = additions
        self.deletions = deletions
        self.lines = lines
        self.patch = patch
    }
}

public struct ThinkingProcess: Identifiable, Codable, Equatable, Sendable {
    public var id: String { content }
    public var content: String
    public var duration: Double // seconds
    public var isComplete: Bool

    public init(content: String = "", duration: Double = 0.0, isComplete: Bool = false) {
        self.content = content
        self.duration = duration
        self.isComplete = isComplete
    }
}

public struct ToolCallItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var tool: String
    public var summary: String
    public var status: String // "running", "completed", "failed"
    public var duration: Double // seconds
    public var output: String?
    public var parentCallId: String?
    public var subagentName: String?
    public var subagentModel: String?

    public init(
        id: String = UUID().uuidString,
        tool: String,
        summary: String = "",
        status: String = "running",
        duration: Double = 0.0,
        output: String? = nil,
        parentCallId: String? = nil,
        subagentName: String? = nil,
        subagentModel: String? = nil
    ) {
        self.id = id
        self.tool = tool
        self.summary = summary
        self.status = status
        self.duration = duration
        self.output = output
        self.parentCallId = parentCallId
        self.subagentName = subagentName
        self.subagentModel = subagentModel
    }
}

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
    public var thinking: ThinkingProcess?
    public var toolCalls: [ToolCallItem]
    public var workDuration: Double?
    public var checkpointId: String?

    public init(
        id: UUID = UUID(),
        role: String,
        content: String,
        timestamp: Date = Date(),
        toolName: String? = nil,
        isError: Bool = false,
        isNarration: Bool = false,
        attachments: [String] = [],
        thinking: ThinkingProcess? = nil,
        toolCalls: [ToolCallItem] = [],
        workDuration: Double? = nil,
        checkpointId: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.toolName = toolName
        self.isError = isError
        self.isNarration = isNarration
        self.attachments = attachments
        self.thinking = thinking
        self.toolCalls = toolCalls
        self.workDuration = workDuration
        self.checkpointId = checkpointId
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp, toolName, isError, isNarration, attachments
        case thinking, toolCalls, workDuration, checkpointId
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
        thinking = try c.decodeIfPresent(ThinkingProcess.self, forKey: .thinking)
        toolCalls = try c.decodeIfPresent([ToolCallItem].self, forKey: .toolCalls) ?? []
        workDuration = try c.decodeIfPresent(Double.self, forKey: .workDuration)
        checkpointId = try c.decodeIfPresent(String.self, forKey: .checkpointId)
    }
}

public struct ChatSession: Identifiable, Equatable, Codable {
    public let id: UUID
    public var title: String
    public var messages: [ChatMessage]
    public var updatedAt: Date
    public var providerId: String?
    public var providerSessionId: String?
    public var cwd: String?

    public init(
        id: UUID = UUID(),
        title: String = L10n.t("新对话", "New Chat"),
        messages: [ChatMessage] = [],
        updatedAt: Date = Date(),
        providerId: String? = nil,
        providerSessionId: String? = nil,
        cwd: String? = nil
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
        self.providerId = providerId
        self.providerSessionId = providerSessionId
        self.cwd = cwd
    }

    public var preview: String {
        if let last = messages.last(where: { $0.role == "user" || $0.role == "assistant" }) {
            var text = last.content.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty && !last.attachments.isEmpty {
                let count = last.attachments.count
                let first = URL(fileURLWithPath: last.attachments[0]).lastPathComponent
                text = count == 1 ? L10n.t("[附件] \(first)", "[Attachment] \(first)") : L10n.t("[附件] \(count) 个文件", "[Attachments] \(count) files")
            }
            return text.count > 36 ? String(text.prefix(36)) + "…" : text
        }
        return L10n.t("空对话", "Empty Chat")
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

public struct ExternalAgentMessagePayload: Codable, Sendable {
    public let role: String
    public let content: String
    public let timestamp: String?
    public let thinking: ThinkingProcess?
    public let toolCalls: [ToolCallItem]?
    public let workDuration: Double?

    public init(
        role: String,
        content: String,
        timestamp: String? = nil,
        thinking: ThinkingProcess? = nil,
        toolCalls: [ToolCallItem]? = nil,
        workDuration: Double? = nil
    ) {
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.thinking = thinking
        self.toolCalls = toolCalls
        self.workDuration = workDuration
    }
}

public struct ExternalAgentSessionPayload: Codable, Sendable {
    public let id: String?
    public let providerId: String
    public let providerSessionId: String
    public let title: String
    public let cwd: String?
    public let createdAt: Double?
    public let updatedAt: Double?
    public let messages: [ExternalAgentMessagePayload]

    public init(
        id: String? = nil,
        providerId: String,
        providerSessionId: String,
        title: String,
        cwd: String? = nil,
        createdAt: Double? = nil,
        updatedAt: Double? = nil,
        messages: [ExternalAgentMessagePayload] = []
    ) {
        self.id = id
        self.providerId = providerId
        self.providerSessionId = providerSessionId
        self.title = title
        self.cwd = cwd
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }
}

public struct ConfirmOptionItem: Identifiable, Equatable {
    public let id: String
    public let label: String
    public let kind: String?

    public init(id: String, label: String, kind: String? = nil) {
        self.id = id
        self.label = label
        self.kind = kind
    }
}

public struct AskQuestionChoiceItem: Identifiable, Equatable {
    public var id: String { label }
    public let label: String
    public let description: String?

    public init(label: String, description: String? = nil) {
        self.label = label
        self.description = description
    }
}

public struct AskQuestionPromptItem: Identifiable, Equatable {
    public let id: String
    public let header: String?
    public let question: String
    public let multiSelect: Bool
    public let options: [AskQuestionChoiceItem]

    public init(
        id: String,
        header: String? = nil,
        question: String,
        multiSelect: Bool = false,
        options: [AskQuestionChoiceItem] = []
    ) {
        self.id = id
        self.header = header
        self.question = question
        self.multiSelect = multiSelect
        self.options = options
    }
}

public struct PlanStepEntry: Identifiable, Equatable, Codable {
    public let id: String
    public var content: String
    public var status: String // "pending", "in_progress", "completed", "cancelled"

    public init(id: String, content: String, status: String = "pending") {
        self.id = id
        self.content = content
        self.status = status
    }
}

public struct SessionPlanState: Equatable {
    public var title: String
    public var explanation: String?
    public var content: String
    public var steps: [PlanStepEntry]
    public var isComplete: Bool

    public init(
        title: String = L10n.t("实施计划", "Implementation Plan"),
        explanation: String? = nil,
        content: String = "",
        steps: [PlanStepEntry] = [],
        isComplete: Bool = false
    ) {
        self.title = title
        self.explanation = explanation
        self.content = content
        self.steps = steps
        self.isComplete = isComplete
    }

    public var completedCount: Int {
        steps.filter { $0.status == "completed" }.count
    }

    public var isEmpty: Bool {
        steps.isEmpty && content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct SubagentTranscript: Identifiable, Equatable {
    public let id: String
    public var name: String
    public var status: String // "running", "completed", "failed"
    public var messages: [ChatMessage]

    public init(
        id: String,
        name: String = "Subagent",
        status: String = "running",
        messages: [ChatMessage] = []
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.messages = messages
    }
}

public struct QueuedPromptItem: Identifiable, Equatable {
    public let id: UUID
    public let sessionId: UUID
    public let text: String
    public let attachments: [URL]
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        sessionId: UUID,
        text: String,
        attachments: [URL] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sessionId = sessionId
        self.text = text
        self.attachments = attachments
        self.createdAt = createdAt
    }
}

public struct SessionCheckpoint: Identifiable, Equatable {
    public var id: String { checkpointId }
    public let checkpointId: String
    public let turnIndex: Int
    public let canRevertFiles: Bool
    public let providerId: String

    public init(checkpointId: String, turnIndex: Int, canRevertFiles: Bool, providerId: String) {
        self.checkpointId = checkpointId
        self.turnIndex = turnIndex
        self.canRevertFiles = canRevertFiles
        self.providerId = providerId
    }
}

public struct SafetyConfirmation: Identifiable, Equatable {
    public let id: UUID
    public let kind: String // "permission", "ask", "plan"
    public let tool: String?
    public let path: String?
    public let diff: String?
    public let command: String
    public let reason: String
    public let options: [ConfirmOptionItem]
    public let questions: [AskQuestionPromptItem]
    public let planContent: String?
    public let subagentId: String?
    public let subagentName: String?
    public let onConfirm: () -> Void
    public let onReject: () -> Void
    public let onSubmit: ((_ approved: Bool, _ optionId: String?, _ answers: [String: Any]?, _ feedback: String?) -> Void)?

    public init(
        id: UUID = UUID(),
        kind: String = "permission",
        tool: String? = nil,
        path: String? = nil,
        diff: String? = nil,
        command: String,
        reason: String,
        options: [ConfirmOptionItem] = [],
        questions: [AskQuestionPromptItem] = [],
        planContent: String? = nil,
        subagentId: String? = nil,
        subagentName: String? = nil,
        onConfirm: @escaping () -> Void,
        onReject: @escaping () -> Void,
        onSubmit: ((_ approved: Bool, _ optionId: String?, _ answers: [String: Any]?, _ feedback: String?) -> Void)? = nil
    ) {
        self.id = id
        self.kind = kind
        self.tool = tool
        self.path = path
        self.diff = diff
        self.command = command
        self.reason = reason
        self.options = options
        self.questions = questions
        self.planContent = planContent
        self.subagentId = subagentId
        self.subagentName = subagentName
        self.onConfirm = onConfirm
        self.onReject = onReject
        self.onSubmit = onSubmit
    }

    public static func == (lhs: SafetyConfirmation, rhs: SafetyConfirmation) -> Bool {
        lhs.id == rhs.id && lhs.command == rhs.command && lhs.kind == rhs.kind
    }
}

/// Collapsed-notch banner message ("刘海消息") shown when `!AgentState.shared.isExpanded`.
public struct NotchBannerMessage: Identifiable, Equatable {
    public enum Kind: String, Equatable, Sendable {
        case confirm
        case error
        case terminalDone
        case agentDone
        case running
        case info

        public var priority: Int {
            switch self {
            case .confirm: return 4
            case .error: return 3
            case .terminalDone, .agentDone: return 2
            case .running, .info: return 1
            }
        }
    }

    public enum Tone: String, Equatable, Sendable {
        case neutral
        case success
        case warning
        case danger
    }

    public let id: UUID
    public let kind: Kind
    public let tone: Tone
    public let badge: String
    public let text: String
    public let icon: String?
    public let primaryActionTitle: String?
    public let secondaryActionTitle: String?
    public let autoDismissAfter: TimeInterval?
    public let onPrimaryAction: (() -> Void)?
    public let onSecondaryAction: (() -> Void)?
    public let onBodyTap: (() -> Void)?
    public let onDismissAsRead: (() -> Void)?

    public var requiresAction: Bool {
        primaryActionTitle != nil || secondaryActionTitle != nil
    }

    public init(
        id: UUID = UUID(),
        kind: Kind,
        tone: Tone = .neutral,
        badge: String,
        text: String,
        icon: String? = nil,
        primaryActionTitle: String? = nil,
        secondaryActionTitle: String? = nil,
        autoDismissAfter: TimeInterval? = nil,
        onPrimaryAction: (() -> Void)? = nil,
        onSecondaryAction: (() -> Void)? = nil,
        onBodyTap: (() -> Void)? = nil,
        onDismissAsRead: (() -> Void)? = nil
    ) {
        self.id = id
        self.kind = kind
        self.tone = tone
        self.badge = badge
        self.text = text
        self.icon = icon
        self.primaryActionTitle = primaryActionTitle
        self.secondaryActionTitle = secondaryActionTitle
        self.autoDismissAfter = autoDismissAfter
        self.onPrimaryAction = onPrimaryAction
        self.onSecondaryAction = onSecondaryAction
        self.onBodyTap = onBodyTap
        self.onDismissAsRead = onDismissAsRead
    }

    public static func == (lhs: NotchBannerMessage, rhs: NotchBannerMessage) -> Bool {
        lhs.id == rhs.id
            && lhs.kind == rhs.kind
            && lhs.tone == rhs.tone
            && lhs.badge == rhs.badge
            && lhs.text == rhs.text
            && lhs.icon == rhs.icon
            && lhs.primaryActionTitle == rhs.primaryActionTitle
            && lhs.secondaryActionTitle == rhs.secondaryActionTitle
    }
}

@MainActor
public final class AgentState: ObservableObject {
    public static let shared = AgentState()

    @Published public var config: AppConfig = .load()
    @Published public var screenMetrics: NotchScreenMetrics = NotchScreenMetrics(screen: NSScreen.notchScreen)
    @Published public var isFullScreen: Bool = false
    @Published public var isExpanded: Bool = false {
        didSet {
            if isExpanded && !oldValue {
                dismissNotchMessage(markAsRead: true)
            }
        }
    }
    @Published public var isTerminalActive: Bool = false
    @Published public var activeNotchMessage: NotchBannerMessage? = nil
    @Published public var compactNotchSize: CGSize = .zero
    @Published public var compactNotchUsesExtraRow: Bool = false
    private var notchMessageDismissTask: Task<Void, Never>? = nil

    /// Two-row compact banners have their own close/action buttons and block hover-to-expand;
    /// single-row banners allow hover-to-expand and are dismissed as read on expand.
    public var isBlockingHoverExpandForNotchMessage: Bool {
        activeNotchMessage != nil && compactNotchUsesExtraRow
    }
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
    @Published public var selectedSubagentId: String? = nil
    @Published public var subagentTranscripts: [UUID: [String: SubagentTranscript]] = [:]
    @Published public var sessionPlans: [UUID: SessionPlanState] = [:]
    @Published public var queuedPrompts: [QueuedPromptItem] = []
    @Published public var sessionCheckpoints: [UUID: [SessionCheckpoint]] = [:]
    @Published public var isRollingBack: Bool = false
    @Published public var showSettings: Bool = false
    @Published public var showUserCenter: Bool = false
    @Published public var showExtensionCenter: Bool = false
    @Published public var showGeneralSettings: Bool = false
    @Published public var userCenterSelectedAgentId: String = ""
    @Published public var userCenterShowAllConnectProviders: Bool = false
    @Published public var userCenterConnectSearchText: String = ""
    @Published public var userCenterShowConnectCustomEditor: Bool = false
    @Published public var userCenterSaveMessage: String? = nil
    @Published public var userCenterInstallProgressByAgent: [String: Double] = [:]
    @Published public var userCenterInstallStageByAgent: [String: String] = [:]
    private var installTasksByAgent: [String: Task<Void, Never>] = [:]
    @Published public var accountCenter: AccountCenterInfo = .empty
    @Published public var isAccountCenterLoading: Bool = false
    @Published public var showSubAgentDrawer: Bool = false
    public enum OptionsRightSubmenu: Equatable, Sendable {
        case mode
        case approval
        case model
    }

    @Published public var isModelSubmenuOpen: Bool = false
    @Published public var activeRightSubmenu: OptionsRightSubmenu? = nil
    @Published public var isOptionsMenuOpen: Bool = false
    @Published public var isSlashMenuOpen: Bool = false
    @Published public var inspectedSubmenuModelId: String? = nil
    private var modelRowHovered: Bool = false
    private var modelSubmenuHovered: Bool = false
    private var effortSubmenuHovered: Bool = false
    private var hoveredRightRow: OptionsRightSubmenu? = nil
    private var rightSubmenuHovered: Bool = false
    private var modelSubmenuCloseTask: Task<Void, Never>? = nil

    public var isAnyRightSubmenuOpen: Bool {
        isModelSubmenuOpen || activeRightSubmenu != nil
    }

    /// 标记用户当前是否正在与输入组件交互（输入框获焦、有未发送文本、有附件等），处于输入状态下全屏切换不自动收起
    @Published public var isInputActive: Bool = false
    /// 标记 WKWebView 富文本编辑器当前是否真正获焦
    @Published public var isEditorFocused: Bool = false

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

    /// High-frequency controls
    /// Explicit mode id within the current agent catalog; nil = agent default (do not inject).
    @Published public var selectedAgentModeId: String? = nil
    /// Explicit approval/bypass level id within the current agent catalog; nil = agent default.
    @Published public var selectedAgentApprovalModeId: String? = nil
    @Published public var thinkingEffort: String = "med" // "none" | "low" | "med" | "high"
    @Published public var worktreeIsolated: Bool = false
    @Published public var activeDiffs: [NativeDiffHunkFile] = []

    /// Agents from GET /api/agents (includes sessionOptions catalog + profiles).
    @Published public var discoveredAgents: [DiscoveredAgentInfo] = []
    /// Explicit model id within the current agent catalog; nil = CLI default (do not inject).
    @Published public var selectedAgentModelId: String? = nil
    /// Explicit option id → value; only keys the user picked.
    @Published public var explicitSessionOptions: [String: String] = [:]
    /// User-defined agent profiles from settings.
    @Published public var agentProfiles: [AgentProfileInfo] = []
    /// Discovered slash items (skills, plugins, MCPs) for the active agent platform.
    @Published public var slashCatalogItems: [SlashCatalogItem] = []
    @Published public var slashCatalogAgentId: String = ""
    @Published public var slashCatalogCwd: String = ""
    @Published public var isLoadingSlashCatalog: Bool = false
    @Published public var attachedSlashTokens: [String] = []

    /// Startup bootstrap gate: keeps the loading view visible until the gateway & agent catalog are ready.
    @Published public var isBootstrappingAgent: Bool = !AgentState.isRunningTests
    @Published public var bootstrapStatusText: String = L10n.t("正在启动后台 Agent…", "Starting background Agent…")
    @Published public var bootstrapFailed: Bool = false
    /// First-launch welcome guide shown in place of the heatmap on Home.
    @Published public var showOnboarding: Bool = false

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    private static var storageBaseDir: URL {
        if isRunningTests {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("mochi-tests", isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/mochi", isDirectory: true)
    }

    public static var sessionsFileURL: URL {
        storageBaseDir.appendingPathComponent("sessions.json")
    }

    public static var tasksFileURL: URL {
        storageBaseDir.appendingPathComponent("tasks.json")
    }

    private var saveSessionsWorkItem: DispatchWorkItem?

    private init() {
        self.bloubShape = "squircle"
        var loadedSessions = Self.loadSessionsFromDisk()
        let purgedInternalCount = loadedSessions.count
        loadedSessions.removeAll { Self.isInternalHelperSession($0) }
        var needsSave = loadedSessions.count != purgedInternalCount
        self.chatSessions = loadedSessions
        let fallbackProvider = AppConfig.normalizeProviderId(config.activeProviderId)
        for i in chatSessions.indices where (chatSessions[i].providerId?.isEmpty ?? true) {
            chatSessions[i].providerId = fallbackProvider
            needsSave = true
        }
        // Restore last active session if it still exists; otherwise leave nil (hub starts fresh).
        if let saved = Self.loadActiveSessionId(),
           chatSessions.contains(where: { $0.id == saved }) {
            self.activeSessionId = saved
        }
        if needsSave {
            saveSessionsToDisk(immediate: true)
        }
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
        restoreAgentModelSelectionIfNeeded()
        self.showOnboarding = !Self.isRunningTests && !config.hasCompletedOnboarding
    }

    public func completeOnboarding() {
        showOnboarding = false
        if !config.hasCompletedOnboarding {
            config.hasCompletedOnboarding = true
            if !Self.isRunningTests {
                config.save()
            }
        }
    }

    public func reopenOnboarding() {
        showOnboarding = true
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
        storageBaseDir.appendingPathComponent("active-session.txt")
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
        let trimmed = AppConfig.normalizeProviderId(id)
        if let discovered = AgentState.shared.discoveredAgents.first(where: { $0.id == trimmed }) {
            return PromptModelOption(
                id: discovered.id,
                name: discovered.name,
                tag: isCurrent ? L10n.t("当前", "Current") : (discovered.isAvailable ? discovered.tag : L10n.t("未安装", "Not Installed"))
            )
        }
        if let builtin = AppConfig.builtinProviders.first(where: { $0.id == trimmed }) {
            return PromptModelOption(
                id: builtin.id,
                name: builtin.name,
                tag: isCurrent ? L10n.t("当前", "Current") : builtin.tag
            )
        }
        return PromptModelOption(id: trimmed, name: trimmed, tag: isCurrent ? L10n.t("当前", "Current") : "Agent")
    }

    public var availableModelOptions: [PromptModelOption] {
        let current = AppConfig.normalizeProviderId(config.activeProviderId)
        if !discoveredAgents.isEmpty {
            return discoveredAgents.map { agent in
                PromptModelOption(
                    id: agent.id,
                    name: agent.name,
                    tag: agent.id == current ? L10n.t("当前", "Current") : (agent.isAvailable ? agent.tag : L10n.t("未安装", "Not Installed"))
                )
            }
        }
        return AppConfig.builtinProviders.map { provider in
            PromptModelOption(
                id: provider.id,
                name: provider.name,
                tag: provider.id == current ? L10n.t("当前", "Current") : provider.tag
            )
        }
    }

    public var effectiveProviderId: String {
        AppConfig.normalizeProviderId(config.activeProviderId)
    }

    public var currentDiscoveredAgent: DiscoveredAgentInfo? {
        let current = effectiveProviderId
        return discoveredAgents.first(where: { $0.id == current })
            ?? discoveredAgents.first(where: { $0.id == AppConfig.normalizeProviderId(current) })
    }

    public var currentSessionCatalog: AgentSessionOptionCatalog? {
        if let catalog = currentDiscoveredAgent?.sessionOptions {
            return catalog
        }
        let current = effectiveProviderId
        if let profile = agentProfiles.first(where: { $0.id == current || $0.id.lowercased() == current }) {
            let baseId = AppConfig.normalizeProviderId(profile.baseAgentId)
            if let baseCatalog = discoveredAgents.first(where: { $0.id == baseId })?.sessionOptions {
                return baseCatalog
            }
            return OfflineSessionCatalogs.catalog(for: baseId)
        }
        // Offline fallback catalogs for builtin seeds
        return OfflineSessionCatalogs.catalog(for: current)
    }

    public var currentAgentModes: [AgentModeOption] {
        currentSessionCatalog?.modes ?? []
    }

    public var activeAgentMode: AgentModeOption? {
        currentSessionCatalog?.mode(id: selectedAgentModeId)
    }

    public var currentApprovalModes: [AgentModeOption] {
        currentSessionCatalog?.approvalModes ?? []
    }

    public var activeApprovalMode: AgentModeOption? {
        currentSessionCatalog?.approvalMode(id: selectedAgentApprovalModeId)
    }

    public var currentCatalogModel: SessionCatalogModel? {
        currentSessionCatalog?.model(id: selectedAgentModelId)
    }

    public var currentEffortOption: SessionCatalogOption? {
        currentCatalogModel?.options.first(where: { $0.id == "effort" || $0.id == "thinking" })
    }

    /// Model currently targeted by the right-side thinking-level slider popup.
    public var inspectedEffortModel: SessionCatalogModel? {
        let targetId = inspectedSubmenuModelId ?? selectedAgentModelId
        return currentSessionCatalog?.model(id: targetId)
    }

    /// Real effort/thinking option from the agent catalog for `inspectedEffortModel`, if supported.
    public var inspectedEffortOption: SessionCatalogOption? {
        guard let option = inspectedEffortModel?.options.first(where: { $0.id == "effort" || $0.id == "thinking" }),
              !option.choices.isEmpty else {
            return nil
        }
        return option
    }

    public var isEffortSubmenuVisible: Bool {
        isOptionsMenuOpen && isModelSubmenuOpen && inspectedEffortOption != nil
    }

    public func setAppLanguage(_ language: AppLanguage) {
        config.appLanguage = language.rawValue
        L10n.syncLanguage(language.rawValue)
        config.save()
        NotificationCenter.default.post(name: .mochiLanguageDidChange, object: language)
        Task {
            _ = await AgentClient.shared.refreshDiscoveredAgents(force: true)
            _ = await AgentClient.shared.refreshAccountCenter(force: true, silent: true)
        }
    }

    public func setActiveProvider(_ providerId: String) {
        let normalized = AppConfig.normalizeProviderId(providerId)
        let previous = AppConfig.normalizeProviderId(config.activeProviderId)
        config.activeProviderId = normalized
        config.save()
        // Switching agent restores its last used model and clears mode/approval/effort options
        if normalized != previous {
            selectedAgentModelId = nil
            selectedAgentModeId = nil
            selectedAgentApprovalModeId = nil
            explicitSessionOptions = [:]
            thinkingEffort = "med"
        }
        restoreAgentModelSelectionIfNeeded()
        if currentDiscoveredAgent?.sessionOptions == nil {
            Task { _ = await AgentClient.shared.refreshDiscoveredAgents() }
        }
        objectWillChange.send()
    }

    /// Updates the default workspace used for new conversations. Existing started threads keep their pinned cwd.
    public func setWorkspacePath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != config.workspacePath else { return }
        config.workspacePath = trimmed
        config.save()
        if let id = activeSessionId,
           let idx = chatSessions.firstIndex(where: { $0.id == id }) {
            let hasProviderSession = !(chatSessions[idx].providerSessionId?.isEmpty ?? true)
            if chatSessions[idx].messages.isEmpty && !hasProviderSession {
                chatSessions[idx].cwd = trimmed
                saveSessionsToDisk()
            }
        }
        if !Self.isRunningTests {
            Task { await AgentClient.shared.syncWorkspacePath(trimmed) }
        }
        objectWillChange.send()
    }

    /// Pins a session cwd once; later global workspace changes do not rebind an active thread.
    public func pinSessionCwdIfNeeded(_ sessionId: UUID, path: String? = nil) {
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionId }) else { return }
        let existing = chatSessions[idx].cwd?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard existing.isEmpty else { return }
        let candidate = (path ?? config.workspacePath).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        chatSessions[idx].cwd = candidate
        saveSessionsToDisk()
    }

    public func setModelRowHovered(_ hovered: Bool) {
        modelRowHovered = hovered
        if hovered {
            hoveredRightRow = .model
            activeRightSubmenu = .model
        } else if hoveredRightRow == .model {
            hoveredRightRow = nil
        }
        updateModelSubmenuHoverState()
    }

    public func setModelSubmenuHovered(_ hovered: Bool) {
        modelSubmenuHovered = hovered
        rightSubmenuHovered = hovered
        updateModelSubmenuHoverState()
    }

    public func setEffortSubmenuHovered(_ hovered: Bool) {
        effortSubmenuHovered = hovered
        updateModelSubmenuHoverState()
    }

    public func setRightRowHovered(_ row: OptionsRightSubmenu, hovered: Bool) {
        if row == .model {
            setModelRowHovered(hovered)
            return
        }
        if hovered {
            modelRowHovered = false
            hoveredRightRow = row
            activeRightSubmenu = row
            isModelSubmenuOpen = false
            inspectedSubmenuModelId = nil
        } else if hoveredRightRow == row {
            hoveredRightRow = nil
        }
        updateModelSubmenuHoverState()
    }

    public func setRightSubmenuHovered(_ hovered: Bool) {
        rightSubmenuHovered = hovered
        if activeRightSubmenu == .model || isModelSubmenuOpen {
            modelSubmenuHovered = hovered
        }
        updateModelSubmenuHoverState()
    }

    public func closeModelSubmenu() {
        modelSubmenuCloseTask?.cancel()
        modelRowHovered = false
        modelSubmenuHovered = false
        effortSubmenuHovered = false
        hoveredRightRow = nil
        rightSubmenuHovered = false
        inspectedSubmenuModelId = nil
        isModelSubmenuOpen = false
        activeRightSubmenu = nil
    }

    private func updateModelSubmenuHoverState() {
        modelSubmenuCloseTask?.cancel()
        if modelRowHovered || modelSubmenuHovered || effortSubmenuHovered {
            activeRightSubmenu = .model
            if !isModelSubmenuOpen {
                inspectedSubmenuModelId = selectedAgentModelId
                isModelSubmenuOpen = true
            }
        } else if let row = hoveredRightRow, row != .model {
            isModelSubmenuOpen = false
            inspectedSubmenuModelId = nil
            activeRightSubmenu = row
        } else if rightSubmenuHovered, activeRightSubmenu != nil {
            // keep current right submenu open while pointer is inside it
        } else {
            modelSubmenuCloseTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled,
                      !modelRowHovered,
                      !modelSubmenuHovered,
                      !effortSubmenuHovered,
                      hoveredRightRow == nil,
                      !rightSubmenuHovered else { return }
                inspectedSubmenuModelId = nil
                isModelSubmenuOpen = false
                activeRightSubmenu = nil
            }
        }
    }

    public func setExplicitAgentMode(_ modeId: String?) {
        selectedAgentModeId = modeId
        objectWillChange.send()
    }

    public func setExplicitApprovalMode(_ approvalModeId: String?) {
        selectedAgentApprovalModeId = approvalModeId
        objectWillChange.send()
    }

    public func setExplicitAgentModel(_ modelId: String?) {
        let trimmed = modelId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveModel = (trimmed?.isEmpty == false && trimmed != "__cli_default__") ? trimmed : nil
        selectedAgentModelId = effectiveModel
        let providerId = effectiveProviderId
        if let effectiveModel {
            config.lastSelectedModelsByAgent[providerId] = effectiveModel
        } else {
            config.lastSelectedModelsByAgent.removeValue(forKey: providerId)
        }
        config.save()
        // Drop option values that don't exist on the new model
        if let model = currentSessionCatalog?.model(id: effectiveModel) {
            let validIds = Set(model.options.map(\.id))
            explicitSessionOptions = explicitSessionOptions.filter { validIds.contains($0.key) }
        } else {
            explicitSessionOptions = [:]
        }
        objectWillChange.send()
    }

    public func restoreAgentModelSelectionIfNeeded() {
        let providerId = effectiveProviderId
        let catalogModels = (currentSessionCatalog?.models ?? []).filter {
            $0.id != "__cli_default__" && !$0.id.isEmpty
        }
        if let saved = config.lastSelectedModelsByAgent[providerId]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty,
           saved != "__cli_default__" {
            if catalogModels.isEmpty || catalogModels.contains(where: { $0.id == saved }) {
                selectedAgentModelId = saved
                return
            }
        }
        if let current = selectedAgentModelId,
           !current.isEmpty,
           current != "__cli_default__",
           (catalogModels.isEmpty || catalogModels.contains(where: { $0.id == current })) {
            return
        }
        selectedAgentModelId = catalogModels.first(where: { $0.isDefault })?.id
            ?? catalogModels.first?.id
    }

    public func setExplicitOption(id: String, value: String?) {
        if let value, !value.isEmpty {
            explicitSessionOptions[id] = value
            if id == "effort" || id == "thinking" {
                thinkingEffort = Self.legacyEffortFromCatalog(value)
            }
        } else {
            explicitSessionOptions.removeValue(forKey: id)
        }
        objectWillChange.send()
    }

    public func cycleEffortOption() {
        guard let option = currentEffortOption, !option.choices.isEmpty else { return }
        let current = explicitSessionOptions[option.id]
            ?? option.defaultValue
            ?? option.choices.first?.value
        guard let current else { return }
        let idx = option.choices.firstIndex(where: { $0.value == current }) ?? -1
        let next = option.choices[(idx + 1) % option.choices.count]
        setExplicitOption(id: option.id, value: next.value)
    }

    public var effortDisplayLabel: String {
        guard let option = currentEffortOption else { return "" }
        let value = explicitSessionOptions[option.id]
        if value == nil {
            return L10n.t("\(option.label):默认", "\(option.label): Default")
        }
        let choice = option.choices.first(where: { $0.value == value })
        return "\(option.label):\(choice?.label ?? value ?? "")"
    }

    /// Payload for POST /api/chat — only includes explicitly picked keys.
    public func buildExplicitSessionOptionsPayload() -> [String: Any]? {
        var payload: [String: Any] = [:]
        if let model = selectedAgentModelId, !model.isEmpty {
            payload["model"] = model
        }
        if let mode = selectedAgentModeId, !mode.isEmpty {
            payload["mode"] = mode
        }
        if let approvalMode = selectedAgentApprovalModeId,
           !approvalMode.isEmpty,
           approvalMode != "__cli_default__" {
            payload["approvalMode"] = approvalMode
        }
        if !explicitSessionOptions.isEmpty {
            payload["options"] = explicitSessionOptions
        }
        return payload.isEmpty ? nil : payload
    }

    private static func legacyEffortFromCatalog(_ value: String) -> String {
        switch value {
        case "minimal", "none": return "none"
        case "low": return "low"
        case "medium", "med": return "med"
        case "high", "xhigh": return "high"
        default: return value
        }
    }

    public func applyDiscoveredAgents(_ agents: [DiscoveredAgentInfo], activeProviderId: String?, profiles: [AgentProfileInfo]) {
        discoveredAgents = agents
        agentProfiles = profiles
        if let active = activeProviderId, !active.isEmpty {
            let normalized = AppConfig.normalizeProviderId(active)
            // Only adopt gateway active if local config is empty/unknown
            let local = AppConfig.normalizeProviderId(config.activeProviderId)
            if agents.contains(where: { $0.id == local }) == false,
               agents.contains(where: { $0.id == normalized }) {
                config.activeProviderId = normalized
                config.save()
            }
        }
        // Migrate legacy local id in place
        let migrated = AppConfig.normalizeProviderId(config.activeProviderId)
        if migrated != config.activeProviderId {
            config.activeProviderId = migrated
            config.save()
        }
        restoreAgentModelSelectionIfNeeded()
        if let selectedMode = selectedAgentModeId,
           let modes = currentSessionCatalog?.modes,
           !modes.isEmpty,
           !modes.contains(where: { $0.id == selectedMode }) {
            selectedAgentModeId = nil
        }
        if let selectedApproval = selectedAgentApprovalModeId,
           let approvalModes = currentSessionCatalog?.approvalModes,
           !approvalModes.isEmpty,
           !approvalModes.contains(where: { $0.id == selectedApproval }) {
            selectedAgentApprovalModeId = nil
        }
        objectWillChange.send()
    }

    public func addCustomModel(_ modelId: String) {
        let trimmed = AppConfig.normalizeProviderId(modelId)
        guard !trimmed.isEmpty else { return }
        setActiveProvider(trimmed)
    }

    public func removeCustomModel(_ modelId: String) {
        // External agent providers are fixed T1 set; removal is a no-op.
        _ = modelId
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
        showUserCenter = false
        showExtensionCenter = false
        showGeneralSettings = false
        shouldFocusInput = true
        isInputActive = true
    }

    public func toggleUserCenter() {
        let next = !showUserCenter
        showUserCenter = next
        if next {
            showExtensionCenter = false
            showGeneralSettings = false
            showSettings = false
            isOptionsMenuOpen = false
            closeModelSubmenu()
            Task { _ = await AgentClient.shared.refreshAccountCenter(force: true) }
        }
    }

    public func toggleExtensionCenter() {
        let next = !showExtensionCenter
        showExtensionCenter = next
        if next {
            showUserCenter = false
            showGeneralSettings = false
            showSettings = false
            isOptionsMenuOpen = false
            closeModelSubmenu()
        }
    }

    public func toggleGeneralSettings() {
        let next = !showGeneralSettings
        showGeneralSettings = next
        if next {
            showUserCenter = false
            showExtensionCenter = false
            showSettings = false
            isOptionsMenuOpen = false
            closeModelSubmenu()
        }
    }

    public func applyAccountCenter(_ info: AccountCenterInfo) {
        accountCenter = info
        isAccountCenterLoading = false
    }

    @MainActor
    public func startAgentInstall(agentId: String, agentName: String) {
        let normId = AppConfig.normalizeProviderId(agentId)
        installTasksByAgent[normId]?.cancel()
        installTasksByAgent[normId] = Task { [weak self] in
            await self?.runAgentInstall(agentId: agentId, agentName: agentName)
        }
    }

    @MainActor
    public func cancelAgentInstall(agentId: String) {
        let normId = AppConfig.normalizeProviderId(agentId)
        installTasksByAgent[normId]?.cancel()
        installTasksByAgent.removeValue(forKey: normId)
        userCenterInstallProgressByAgent.removeValue(forKey: normId)
        userCenterInstallStageByAgent.removeValue(forKey: normId)
        Task {
            let res = await AgentClient.shared.performAccountAction(
                agentId: agentId,
                action: "cancel_install"
            )
            await MainActor.run {
                self.userCenterSaveMessage = res.message ?? L10n.t("已中断安装", "Installation cancelled")
            }
        }
    }

    @MainActor
    private func runAgentInstall(agentId: String, agentName: String) async {
        let normId = AppConfig.normalizeProviderId(agentId)
        userCenterInstallProgressByAgent[normId] = 0.08
        userCenterInstallStageByAgent[normId] = L10n.t("准备下载…", "Preparing download…")
        userCenterSaveMessage = nil

        let startResult = await AgentClient.shared.performAccountAction(
            agentId: agentId,
            action: "install"
        )
        if !startResult.ok {
            userCenterInstallProgressByAgent.removeValue(forKey: normId)
            userCenterInstallStageByAgent.removeValue(forKey: normId)
            userCenterSaveMessage = startResult.message ?? L10n.t("启动安装失败", "Failed to start installation")
            return
        }

        // Poll gateway install-status until done or error (cap ~180s)
        for _ in 0..<450 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            let st = await AgentClient.shared.fetchInstallStatus(agentId: agentId)
            if Task.isCancelled { return }
            if st.status == "installing" {
                withAnimation(.easeOut(duration: 0.25)) {
                    userCenterInstallProgressByAgent[normId] = max(0.08, st.progress)
                }
                if !st.stage.isEmpty {
                    userCenterInstallStageByAgent[normId] = st.stage
                }
            } else if st.status == "done" {
                withAnimation(.easeOut(duration: 0.2)) {
                    userCenterInstallProgressByAgent[normId] = 1.0
                    userCenterInstallStageByAgent[normId] = L10n.t("安装完成", "Installed")
                }
                _ = await AgentClient.shared.refreshDiscoveredAgents(force: true)
                _ = await AgentClient.shared.refreshAccountCenter(force: true)
                userCenterInstallProgressByAgent.removeValue(forKey: normId)
                userCenterInstallStageByAgent.removeValue(forKey: normId)
                userCenterSaveMessage = st.message ?? L10n.t("\(agentName) 安装完成", "\(agentName) installed")
                return
            } else if st.status == "error" {
                userCenterInstallProgressByAgent.removeValue(forKey: normId)
                userCenterInstallStageByAgent.removeValue(forKey: normId)
                userCenterSaveMessage = st.message ?? L10n.t("\(agentName) 安装失败", "\(agentName) installation failed")
                return
            } else {
                break
            }
        }

        userCenterInstallProgressByAgent.removeValue(forKey: normId)
        userCenterInstallStageByAgent.removeValue(forKey: normId)
    }

    public func applyUpdatedBinding(_ binding: AgentAccountBindingInfo) {
        var next = accountCenter.bindings
        let targetId = AppConfig.normalizeProviderId(binding.agentId)
        if let idx = next.firstIndex(where: { AppConfig.normalizeProviderId($0.agentId) == targetId }) {
            next[idx] = binding
        } else {
            next.append(binding)
        }
        accountCenter = AccountCenterInfo(
            activeProviderId: accountCenter.activeProviderId,
            gatewayConnected: accountCenter.gatewayConnected,
            bindings: next,
            refreshedAt: ISO8601DateFormatter().string(from: Date())
        )
        objectWillChange.send()
    }

    public func applyUpdatedEditable(agentId: String, editable: AgentEditableConfigInfo) {
        var next = accountCenter.bindings
        let targetId = AppConfig.normalizeProviderId(agentId)
        guard let idx = next.firstIndex(where: { AppConfig.normalizeProviderId($0.agentId) == targetId }) else {
            return
        }
        let old = next[idx]
        next[idx] = AgentAccountBindingInfo(
            agentId: old.agentId,
            agentName: old.agentName,
            kind: old.kind,
            isAvailable: old.isAvailable,
            isBound: old.isBound || editable.hasApiKey || !editable.customProviders.isEmpty,
            planName: old.planName,
            planType: old.planType,
            emailMasked: old.emailMasked,
            accountIdMasked: old.accountIdMasked,
            subscriptionActiveUntil: old.subscriptionActiveUntil,
            localApi: old.localApi,
            limits: old.limits,
            details: old.details,
            editable: editable,
            lastCheckedAt: old.lastCheckedAt
        )
        accountCenter = AccountCenterInfo(
            activeProviderId: accountCenter.activeProviderId,
            gatewayConnected: accountCenter.gatewayConnected,
            bindings: next,
            refreshedAt: ISO8601DateFormatter().string(from: Date())
        )
        objectWillChange.send()
    }

    public func setBloubState(_ state: String) {
        self.bloubState = state
    }

    private var turnStartTimes: [UUID: Date] = [:]

    public func startThinking(sessionId: UUID? = nil) {
        if let sid = sessionId {
            runningSessionIds.insert(sid)
            if turnStartTimes[sid] == nil {
                turnStartTimes[sid] = Date()
            }
            if activeSessionId == nil {
                activeSessionId = sid
            }
        }
        self.isThinking = true
        self.streamingResponse = ""
        self.currentNarration = ""
        self.streamingSegmentSealed = false
        saveActiveSessionId()
    }

    public func finishThinking(sessionId: UUID? = nil) {
        let targetSessionId = sessionId ?? activeSessionId
        let elapsed: Double? = targetSessionId.flatMap { turnStartTimes.removeValue(forKey: $0) }
            .map { max(0.1, Date().timeIntervalSince($0)) }

        if let sid = sessionId {
            runningSessionIds.remove(sid)
        }
        if let targetSessionId, let sIdx = chatSessions.firstIndex(where: { $0.id == targetSessionId }) {
            var didModify = false
            for mIdx in chatSessions[sIdx].messages.indices {
                for tIdx in chatSessions[sIdx].messages[mIdx].toolCalls.indices {
                    if chatSessions[sIdx].messages[mIdx].toolCalls[tIdx].status == "running" {
                        chatSessions[sIdx].messages[mIdx].toolCalls[tIdx].status = "completed"
                        didModify = true
                    }
                }
            }
            if let elapsed,
               let lastAssistantIdx = chatSessions[sIdx].messages.lastIndex(where: { $0.role == "assistant" }) {
                chatSessions[sIdx].messages[lastAssistantIdx].workDuration = elapsed
                didModify = true
            }
            if didModify {
                saveSessionsToDisk()
            }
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

    /// Update thinking process on the active or streaming assistant message.
    public func updateThinking(
        sessionId: UUID,
        content: String,
        duration: Double = 0.0,
        isComplete: Bool = false
    ) {
        ensureActiveSession(targetId: sessionId)
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionId }) else { return }

        // If the last assistant message already has content, this thinking belongs to the next phase after intermediate text!
        let shouldCreateNew: Bool = {
            guard !streamingSegmentSealed else { return true }
            guard let last = chatSessions[idx].messages.last else { return true }
            guard last.role == "assistant" else { return true }
            return !last.content.isEmpty
        }()

        if !shouldCreateNew, let lastIdx = chatSessions[idx].messages.indices.last {
            chatSessions[idx].messages[lastIdx].thinking = ThinkingProcess(
                content: content,
                duration: duration,
                isComplete: isComplete
            )
            chatSessions[idx].updatedAt = Date()
        } else {
            streamingSegmentSealed = false
            let msg = ChatMessage(
                role: "assistant",
                content: "",
                thinking: ThinkingProcess(content: content, duration: duration, isComplete: isComplete)
            )
            chatSessions[idx].messages.append(msg)
            chatSessions[idx].updatedAt = Date()
        }
        saveSessionsToDisk()
    }

    /// Upsert tool call on the active or streaming assistant message.
    public func upsertToolCall(
        sessionId: UUID,
        callId: String,
        tool: String,
        summary: String,
        status: String,
        duration: Double = 0.0,
        output: String? = nil,
        parentCallId: String? = nil,
        subagentName: String? = nil,
        subagentModel: String? = nil
    ) {
        if let parentCallId, !parentCallId.isEmpty {
            upsertSubagentToolCall(
                sessionId: sessionId,
                subagentId: parentCallId,
                subagentName: subagentName,
                callId: callId,
                tool: tool,
                summary: summary,
                status: status,
                duration: duration,
                output: output
            )
            return
        }

        ensureActiveSession(targetId: sessionId)
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionId }) else { return }

        // If the last assistant message already has content, this tool call belongs to the next phase after intermediate text!
        let shouldCreateNew: Bool = {
            guard !streamingSegmentSealed else { return true }
            guard let last = chatSessions[idx].messages.last else { return true }
            guard last.role == "assistant" else { return true }
            if last.toolCalls.contains(where: { $0.id == callId }) { return false }
            return !last.content.isEmpty
        }()

        let targetMsgIdx: Int
        if !shouldCreateNew, let lastIdx = chatSessions[idx].messages.indices.last {
            targetMsgIdx = lastIdx
        } else {
            streamingSegmentSealed = false
            let msg = ChatMessage(role: "assistant", content: "")
            chatSessions[idx].messages.append(msg)
            targetMsgIdx = chatSessions[idx].messages.count - 1
        }

        if let toolIdx = chatSessions[idx].messages[targetMsgIdx].toolCalls.firstIndex(where: { $0.id == callId }) {
            chatSessions[idx].messages[targetMsgIdx].toolCalls[toolIdx].status = status
            chatSessions[idx].messages[targetMsgIdx].toolCalls[toolIdx].summary = summary.isEmpty ? chatSessions[idx].messages[targetMsgIdx].toolCalls[toolIdx].summary : summary
            if duration > 0 {
                chatSessions[idx].messages[targetMsgIdx].toolCalls[toolIdx].duration = duration
            }
            if let out = output {
                chatSessions[idx].messages[targetMsgIdx].toolCalls[toolIdx].output = out
            }
        } else {
            let item = ToolCallItem(
                id: callId,
                tool: tool,
                summary: summary,
                status: status,
                duration: duration,
                output: output,
                parentCallId: parentCallId,
                subagentName: subagentName,
                subagentModel: subagentModel
            )
            chatSessions[idx].messages[targetMsgIdx].toolCalls.append(item)

            // Register subagent transcript entry when main agent invokes a subagent tool
            let lowerTool = tool.lowercased()
            if lowerTool == "task" || lowerTool == "agent" || lowerTool == "subagent" {
                ensureSubagentTranscript(
                    sessionId: sessionId,
                    subagentId: callId,
                    name: subagentName ?? (summary.isEmpty ? "Subagent" : summary),
                    status: status
                )
            }
        }
        if let toolIdx = chatSessions[idx].messages[targetMsgIdx].toolCalls.firstIndex(where: { $0.id == callId }) {
            let lowerTool = chatSessions[idx].messages[targetMsgIdx].toolCalls[toolIdx].tool.lowercased()
            if lowerTool == "task" || lowerTool == "agent" || lowerTool == "subagent" {
                updateSubagentStatus(sessionId: sessionId, subagentId: callId, status: status)
            }
        }
        chatSessions[idx].updatedAt = Date()
        saveSessionsToDisk()

        // Also keep task list in sync
        if status == "running" {
            upsertToolTask(callId: callId, tool: tool, command: summary)
        } else {
            finishToolTask(callId: callId, result: output ?? "", isError: status == "failed")
        }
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

    public func syncTodos(todos: [[String: Any]], sessionId: UUID? = nil) {
        var stepEntries: [PlanStepEntry] = []
        for (idx, item) in todos.enumerated() {
            let text = (item["content"] as? String) ?? (item["text"] as? String) ?? ""
            guard !text.isEmpty else { continue }
            let id = (item["id"] as? String) ?? "todo-\(idx)"
            let rawStatus = (item["status"] as? String) ?? "pending"
            stepEntries.append(PlanStepEntry(id: id, content: text, status: rawStatus))

            let mappedStatus: String
            switch rawStatus {
            case "completed": mappedStatus = "Completed"
            case "in_progress", "running": mappedStatus = "Running"
            default: mappedStatus = "Pending"
            }

            if let idx = activeTasks.firstIndex(where: { $0.id == id }) {
                activeTasks[idx].status = mappedStatus
            } else {
                let task = SubAgentTaskInfo(
                    id: id,
                    name: L10n.t("任务步骤", "Task Steps"),
                    status: mappedStatus,
                    currentCommand: text
                )
                activeTasks.append(task)
            }
        }
        if !stepEntries.isEmpty, let sid = sessionId ?? activeSessionId {
            var current = sessionPlans[sid] ?? SessionPlanState()
            current.steps = stepEntries
            sessionPlans[sid] = current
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
        if role == "user", chatSessions[idx].title == "新对话" || chatSessions[idx].title == "New Chat" || chatSessions[idx].messages.filter({ $0.role == "user" }).count == 1 {
            if let titleSource = seedTitle, !titleSource.isEmpty {
                chatSessions[idx].title = Self.makeTitle(from: titleSource)
            }
        }
        if chatSessions[idx].providerId == nil {
            chatSessions[idx].providerId = AppConfig.normalizeProviderId(config.activeProviderId)
        }
        saveSessionsToDisk()
    }

    /// Updates a session with metadata/title emitted by the underlying agent CLI.
    public func applySessionMeta(
        sessionId: UUID,
        providerId: String?,
        providerSessionId: String?,
        title: String?
    ) {
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionId }) else { return }
        var changed = false

        if let providerId, !providerId.isEmpty {
            let normalized = AppConfig.normalizeProviderId(providerId)
            if chatSessions[idx].providerId != normalized {
                chatSessions[idx].providerId = normalized
                changed = true
            }
        }

        if let providerSessionId, !providerSessionId.isEmpty,
           chatSessions[idx].providerSessionId != providerSessionId {
            chatSessions[idx].providerSessionId = providerSessionId
            changed = true
        }

        if let title {
            let cleanTitle = Self.makeTitle(from: title)
            if !cleanTitle.isEmpty, cleanTitle != "新对话", cleanTitle != "New Chat", chatSessions[idx].title != cleanTitle {
                chatSessions[idx].title = cleanTitle
                changed = true
            }
        }

        if changed {
            saveSessionsToDisk()
        }
    }

    public static let internalTitleGenPromptPrefix = "Generate a concise 4-10 word conversation title"

    public static func isInternalHelperSession(_ session: ChatSession) -> Bool {
        if let firstUser = session.messages.first(where: { $0.role == "user" }) {
            let trimmed = firstUser.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix(internalTitleGenPromptPrefix) ||
               trimmed.hasPrefix("\"\(internalTitleGenPromptPrefix)") {
                return true
            }
        }
        let trimmedPreview = session.preview.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedPreview.hasPrefix(internalTitleGenPromptPrefix) ||
            trimmedPreview.hasPrefix("\"\(internalTitleGenPromptPrefix)")
    }

    /// Automatically sync detected external agent conversations (Codex, Claude Code, OpenCode) into local chatSessions.
    /// When `activeIdsByProvider` is supplied, any previously synced session whose `providerSessionId` is no longer present
    /// in its provider's unarchived/non-deleted ID set is removed.
    @discardableResult
    public func mergeExternalAgentSessions(
        _ detected: [ExternalAgentSessionPayload],
        activeIdsByProvider: [String: Set<String>]? = nil
    ) -> Int {
        var changedCount = 0
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallbackIso = ISO8601DateFormatter()

        let beforeHelperPurge = chatSessions.count
        chatSessions.removeAll { Self.isInternalHelperSession($0) }
        changedCount += (beforeHelperPurge - chatSessions.count)

        if let activeIdsByProvider, !activeIdsByProvider.isEmpty {
            let beforeCount = chatSessions.count
            chatSessions.removeAll { session in
                guard let psid = session.providerSessionId?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !psid.isEmpty,
                      let rawPid = session.providerId?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawPid.isEmpty else {
                    return false
                }
                let normPid = AppConfig.normalizeProviderId(rawPid)
                guard let activeSet = activeIdsByProvider[normPid] else {
                    return false
                }
                if activeSet.contains(psid) || isSessionRunning(session.id) {
                    return false
                }
                return true
            }
            let removed = beforeCount - chatSessions.count
            if removed > 0 {
                changedCount += removed
                if let activeId = activeSessionId, !chatSessions.contains(where: { $0.id == activeId }) {
                    activeSessionId = nil
                    if chatPane == .thread {
                        chatPane = .list
                    }
                    saveActiveSessionId()
                }
            }
        }

        for item in detected {
            let psid = item.providerSessionId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !psid.isEmpty else { continue }
            if let firstUser = item.messages.first(where: { $0.role.lowercased() == "user" })?.content
                .trimmingCharacters(in: .whitespacesAndNewlines),
               firstUser.hasPrefix(Self.internalTitleGenPromptPrefix) {
                continue
            }

            let sessionDate: Date
            if let up = item.updatedAt, up > 0 {
                sessionDate = Date(timeIntervalSince1970: up / 1000.0)
            } else {
                sessionDate = Date()
            }

            func processRichness(_ msgs: [ChatMessage]) -> Int {
                msgs.reduce(0) { sum, m in
                    sum + (m.thinking != nil ? 1 : 0) + (m.toolCalls.isEmpty ? 0 : 1 + m.toolCalls.count)
                }
            }

            let convertedMessages: [ChatMessage] = item.messages.compactMap { msg in
                let content = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
                let tools = msg.toolCalls ?? []
                guard !content.isEmpty || msg.thinking != nil || !tools.isEmpty else { return nil }
                let role = msg.role.lowercased() == "assistant" ? "assistant" : "user"
                let msgDate: Date
                if let ts = msg.timestamp, let d = isoFormatter.date(from: ts) ?? fallbackIso.date(from: ts) {
                    msgDate = d
                } else {
                    msgDate = sessionDate
                }
                return ChatMessage(
                    id: UUID(),
                    role: role,
                    content: content,
                    timestamp: msgDate,
                    isError: false,
                    isNarration: false,
                    attachments: [],
                    thinking: msg.thinking,
                    toolCalls: tools,
                    workDuration: msg.workDuration
                )
            }

            let cleanTitle = Self.makeTitle(from: item.title)
            let normProvider = AppConfig.normalizeProviderId(item.providerId)
            let cleanCwd = item.cwd?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveCwd = (cleanCwd?.isEmpty == false) ? cleanCwd : nil

            if let idx = chatSessions.firstIndex(where: { $0.providerSessionId == psid }) {
                var updated = false
                let currentTitle = chatSessions[idx].title.trimmingCharacters(in: .whitespacesAndNewlines)
                let firstUser = convertedMessages.first(where: { $0.role == "user" })?.content
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? chatSessions[idx].messages.first(where: { $0.role == "user" })?.content
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? ""
                let rawPromptTitle = firstUser.isEmpty ? "" : Self.makeTitle(from: firstUser)
                let isCurrentPlaceholder = currentTitle.isEmpty ||
                    currentTitle == "新对话" ||
                    currentTitle == "New Chat" ||
                    currentTitle == "Codex 对话" ||
                    currentTitle == "Claude Code 对话" ||
                    currentTitle == "OpenCode 对话" ||
                    currentTitle.lowercased().hasPrefix("new session") ||
                    (!rawPromptTitle.isEmpty && currentTitle == rawPromptTitle)
                let isNewCleanGeneric = cleanTitle.isEmpty ||
                    cleanTitle == "新对话" ||
                    cleanTitle == "New Chat" ||
                    cleanTitle == "Codex 对话" ||
                    cleanTitle == "Claude Code 对话" ||
                    cleanTitle == "OpenCode 对话" ||
                    cleanTitle.lowercased().hasPrefix("new session") ||
                    (!rawPromptTitle.isEmpty && cleanTitle == rawPromptTitle)
                if isCurrentPlaceholder && !isNewCleanGeneric && currentTitle != cleanTitle {
                    chatSessions[idx].title = cleanTitle
                    updated = true
                }
                let existingMsgs = chatSessions[idx].messages
                let newRichness = processRichness(convertedMessages)
                let existingRichness = processRichness(existingMsgs)
                let hasDuplicateAdjacentUser = zip(existingMsgs, existingMsgs.dropFirst()).contains {
                    $0.role == "user" && $1.role == "user" && $0.content == $1.content
                }
                let shouldUpgradeProcess =
                    (existingRichness == 0 && newRichness > 0) ||
                    (newRichness > existingRichness && (convertedMessages.count >= existingMsgs.count || hasDuplicateAdjacentUser))
                let shouldDeduplicate = existingRichness == 0 && newRichness == 0 && hasDuplicateAdjacentUser && !convertedMessages.isEmpty
                let shouldAppendMore = convertedMessages.count > existingMsgs.count && newRichness >= existingRichness

                if shouldUpgradeProcess || shouldDeduplicate || shouldAppendMore {
                    var merged = convertedMessages
                    for i in 0..<min(merged.count, existingMsgs.count) {
                        if merged[i].role == existingMsgs[i].role {
                            if merged[i].thinking == nil, let oldThinking = existingMsgs[i].thinking {
                                merged[i].thinking = oldThinking
                            }
                            if merged[i].toolCalls.isEmpty, !existingMsgs[i].toolCalls.isEmpty {
                                merged[i].toolCalls = existingMsgs[i].toolCalls
                            }
                            if merged[i].workDuration == nil, let oldDur = existingMsgs[i].workDuration {
                                merged[i].workDuration = oldDur
                            }
                        }
                    }
                    chatSessions[idx].messages = merged
                    chatSessions[idx].updatedAt = sessionDate
                    updated = true
                }
                if chatSessions[idx].providerId?.isEmpty ?? true {
                    chatSessions[idx].providerId = normProvider
                    updated = true
                }
                if chatSessions[idx].cwd == nil, let effectiveCwd {
                    chatSessions[idx].cwd = effectiveCwd
                    updated = true
                }
                if updated {
                    changedCount += 1
                }
            } else {
                let newSession = ChatSession(
                    id: UUID(),
                    title: cleanTitle.isEmpty ? L10n.t("新对话", "New Chat") : cleanTitle,
                    messages: convertedMessages,
                    updatedAt: sessionDate,
                    providerId: normProvider,
                    providerSessionId: psid,
                    cwd: effectiveCwd
                )
                chatSessions.append(newSession)
                changedCount += 1
            }
        }

        if changedCount > 0 {
            chatSessions.sort { $0.updatedAt > $1.updatedAt }
            saveSessionsToDisk(immediate: true)
        }
        return changedCount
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
        var session = ChatSession(
            providerId: AppConfig.normalizeProviderId(config.activeProviderId),
            cwd: config.workspacePath
        )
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
        guard let session = chatSessions.first(where: { $0.id == id }) else { return }
        activeSessionId = id
        chatPane = .thread
        if let pid = session.providerId, !pid.isEmpty,
           AppConfig.normalizeProviderId(pid) != AppConfig.normalizeProviderId(config.activeProviderId) {
            setActiveProvider(pid)
        }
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

    public static func makeTitle(from content: String) -> String {
        let text = content.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return L10n.t("新对话", "New Chat") }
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

    // MARK: - Subagent Transcripts

    public func ensureSubagentTranscript(sessionId: UUID, subagentId: String, name: String, status: String = "running") {
        var map = subagentTranscripts[sessionId] ?? [:]
        if var existing = map[subagentId] {
            if !name.isEmpty && existing.name == "Subagent" {
                existing.name = name
            }
            existing.status = status
            map[subagentId] = existing
        } else {
            map[subagentId] = SubagentTranscript(id: subagentId, name: name, status: status, messages: [])
        }
        subagentTranscripts[sessionId] = map
    }

    public func updateSubagentStatus(sessionId: UUID, subagentId: String, status: String) {
        guard var map = subagentTranscripts[sessionId], var transcript = map[subagentId] else { return }
        transcript.status = status
        map[subagentId] = transcript
        subagentTranscripts[sessionId] = map
    }

    public func upsertSubagentToolCall(
        sessionId: UUID,
        subagentId: String,
        subagentName: String?,
        callId: String,
        tool: String,
        summary: String,
        status: String,
        duration: Double,
        output: String?
    ) {
        ensureSubagentTranscript(sessionId: sessionId, subagentId: subagentId, name: subagentName ?? "Subagent")
        var map = subagentTranscripts[sessionId] ?? [:]
        var transcript = map[subagentId] ?? SubagentTranscript(id: subagentId, name: subagentName ?? "Subagent")
        if transcript.messages.isEmpty || transcript.messages.last?.role != "assistant" {
            transcript.messages.append(ChatMessage(role: "assistant", content: ""))
        }
        let mIdx = transcript.messages.count - 1
        if let tIdx = transcript.messages[mIdx].toolCalls.firstIndex(where: { $0.id == callId }) {
            transcript.messages[mIdx].toolCalls[tIdx].status = status
            if !summary.isEmpty {
                transcript.messages[mIdx].toolCalls[tIdx].summary = summary
            }
            if duration > 0 {
                transcript.messages[mIdx].toolCalls[tIdx].duration = duration
            }
            if let output {
                transcript.messages[mIdx].toolCalls[tIdx].output = output
            }
        } else {
            transcript.messages[mIdx].toolCalls.append(
                ToolCallItem(
                    id: callId,
                    tool: tool,
                    summary: summary,
                    status: status,
                    duration: duration,
                    output: output,
                    parentCallId: subagentId,
                    subagentName: subagentName
                )
            )
        }
        map[subagentId] = transcript
        subagentTranscripts[sessionId] = map
    }

    public func appendSubagentText(sessionId: UUID, subagentId: String, subagentName: String?, delta: String) {
        ensureSubagentTranscript(sessionId: sessionId, subagentId: subagentId, name: subagentName ?? "Subagent")
        var map = subagentTranscripts[sessionId] ?? [:]
        var transcript = map[subagentId] ?? SubagentTranscript(id: subagentId, name: subagentName ?? "Subagent")
        if let lastIdx = transcript.messages.indices.last, transcript.messages[lastIdx].role == "assistant" {
            transcript.messages[lastIdx].content += delta
        } else {
            transcript.messages.append(ChatMessage(role: "assistant", content: delta))
        }
        map[subagentId] = transcript
        subagentTranscripts[sessionId] = map
    }

    public func appendSubagentThinking(sessionId: UUID, subagentId: String, subagentName: String?, content: String, duration: Double, isComplete: Bool) {
        ensureSubagentTranscript(sessionId: sessionId, subagentId: subagentId, name: subagentName ?? "Subagent")
        var map = subagentTranscripts[sessionId] ?? [:]
        var transcript = map[subagentId] ?? SubagentTranscript(id: subagentId, name: subagentName ?? "Subagent")
        if transcript.messages.isEmpty || transcript.messages.last?.role != "assistant" {
            transcript.messages.append(ChatMessage(role: "assistant", content: ""))
        }
        let mIdx = transcript.messages.count - 1
        transcript.messages[mIdx].thinking = ThinkingProcess(content: content, duration: duration, isComplete: isComplete)
        map[subagentId] = transcript
        subagentTranscripts[sessionId] = map
    }

    public var currentSubagentTranscript: SubagentTranscript? {
        guard let sid = activeSessionId, let subId = selectedSubagentId else { return nil }
        return subagentTranscripts[sid]?[subId]
    }

    public var activeSessionSubagents: [SubagentTranscript] {
        guard let sid = activeSessionId, let map = subagentTranscripts[sid] else { return [] }
        return Array(map.values).sorted { $0.id < $1.id }
    }

    // MARK: - Session Plan State

    public func updateSessionPlan(
        sessionId: UUID,
        title: String? = nil,
        explanation: String? = nil,
        content: String? = nil,
        steps: [PlanStepEntry]? = nil,
        isComplete: Bool? = nil
    ) {
        var plan = sessionPlans[sessionId] ?? SessionPlanState()
        if let title, !title.isEmpty { plan.title = title }
        if let explanation, !explanation.isEmpty { plan.explanation = explanation }
        if let content { plan.content = content }
        if let steps { plan.steps = steps }
        if let isComplete { plan.isComplete = isComplete }
        sessionPlans[sessionId] = plan
    }

    public var currentSessionPlan: SessionPlanState? {
        guard let sid = activeSessionId else { return nil }
        guard let plan = sessionPlans[sid], !plan.isEmpty else { return nil }
        return plan
    }

    // MARK: - Message Queue

    public func enqueuePrompt(sessionId: UUID, text: String, attachments: [URL] = []) {
        let item = QueuedPromptItem(sessionId: sessionId, text: text, attachments: attachments)
        queuedPrompts.append(item)
    }

    public func removeQueuedPrompt(id: UUID) {
        queuedPrompts.removeAll { $0.id == id }
    }

    public func popNextQueuedPrompt(for sessionId: UUID) -> QueuedPromptItem? {
        guard let idx = queuedPrompts.firstIndex(where: { $0.sessionId == sessionId }) else { return nil }
        return queuedPrompts.remove(at: idx)
    }

    public func queuedPrompts(for sessionId: UUID?) -> [QueuedPromptItem] {
        guard let sessionId else { return [] }
        return queuedPrompts.filter { $0.sessionId == sessionId }
    }

    // MARK: - Mode Switching & Checkpoints

    public func switchOutOfPlanMode(preferredMode: String? = nil) {
        let modes = currentSessionCatalog?.modes ?? []
        if let preferredMode, !preferredMode.isEmpty,
           modes.contains(where: { $0.id.lowercased() == preferredMode.lowercased() }) {
            let matched = modes.first(where: { $0.id.lowercased() == preferredMode.lowercased() })?.id
            setExplicitAgentMode(matched)
            return
        }
        // Pick an Edit/Agent mode (e.g. acceptEdits, default, build, agent, code) rather than plan
        let editCandidates = ["acceptEdits", "default", "build", "agent", "code"]
        for cand in editCandidates {
            if let match = modes.first(where: { $0.id.lowercased() == cand.lowercased() }) {
                setExplicitAgentMode(match.id)
                return
            }
        }
        if let fallback = modes.first(where: { $0.id.lowercased() != "plan" && $0.id.lowercased() != "architect" }) {
            setExplicitAgentMode(fallback.id)
        } else {
            setExplicitAgentMode(nil)
        }
    }

    public func recordCheckpoint(
        sessionId: UUID,
        checkpointId: String,
        turnIndex: Int,
        canRevertFiles: Bool,
        providerId: String
    ) {
        var list = sessionCheckpoints[sessionId] ?? []
        let cp = SessionCheckpoint(
            checkpointId: checkpointId,
            turnIndex: turnIndex,
            canRevertFiles: canRevertFiles,
            providerId: providerId
        )
        list.append(cp)
        if list.count > 20 {
            list.removeFirst(list.count - 20)
        }
        sessionCheckpoints[sessionId] = list

        // Attach checkpointId to the latest user message in this session so user can rewind from any turn
        if canRevertFiles,
           let sIdx = chatSessions.firstIndex(where: { $0.id == sessionId }),
           let lastUserIdx = chatSessions[sIdx].messages.lastIndex(where: { $0.role == "user" }) {
            chatSessions[sIdx].messages[lastUserIdx].checkpointId = checkpointId
        }
    }

    public func numTurnsToRollback(sessionId: UUID, checkpointId: String?) -> Int {
        guard let list = sessionCheckpoints[sessionId], !list.isEmpty else { return 1 }
        if let checkpointId,
           let idx = list.lastIndex(where: { $0.checkpointId == checkpointId }) {
            return max(1, list.count - idx)
        }
        return 1
    }

    public var latestRevertibleCheckpoint: SessionCheckpoint? {
        guard let sid = activeSessionId, let list = sessionCheckpoints[sid] else { return nil }
        return list.last(where: { $0.canRevertFiles })
    }

    public func applyLocalRollbackResult(sessionId: UUID, checkpointId: String, revertedFiles: [String]) {
        if var list = sessionCheckpoints[sessionId],
           let idx = list.lastIndex(where: { $0.checkpointId == checkpointId }) {
            list.removeSubrange(idx..<list.count)
            sessionCheckpoints[sessionId] = list
        }
        activeDiffs.removeAll()
        if let sIdx = chatSessions.firstIndex(where: { $0.id == sessionId }) {
            let targetIdx = chatSessions[sIdx].messages.lastIndex(where: { $0.checkpointId == checkpointId })
                ?? chatSessions[sIdx].messages.lastIndex(where: { $0.role == "user" })
            if let cutIdx = targetIdx {
                chatSessions[sIdx].messages.removeSubrange(cutIdx..<chatSessions[sIdx].messages.count)
            }
            let summaryText = revertedFiles.isEmpty
                ? L10n.t("已安全回滚到上一条对话（工作区无文件改动）", "Safely rolled back to the previous turn (no workspace file changes)")
                : L10n.t("已安全回滚到上一条对话并恢复 \(revertedFiles.count) 个文件：\(revertedFiles.joined(separator: ", "))", "Safely rolled back to the previous turn and restored \(revertedFiles.count) file(s): \(revertedFiles.joined(separator: ", "))")
            chatSessions[sIdx].messages.append(ChatMessage(role: "system", content: summaryText))
            chatSessions[sIdx].updatedAt = Date()
            saveSessionsToDisk()
        }
    }

    // MARK: - Collapsed Notch Banner Messages

    public func presentNotchMessage(_ message: NotchBannerMessage, forceReplace: Bool = false) {
        guard !isExpanded else { return }
        if !forceReplace, let current = activeNotchMessage, current.kind.priority > message.kind.priority {
            return
        }
        notchMessageDismissTask?.cancel()
        notchMessageDismissTask = nil
        compactNotchUsesExtraRow = message.requiresAction
        activeNotchMessage = message

        if let delay = message.autoDismissAfter, delay > 0 {
            let targetId = message.id
            notchMessageDismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.dismissNotchMessage(id: targetId)
            }
        }
    }

    public func dismissNotchMessage(id: UUID? = nil, markAsRead: Bool = false) {
        if let id, activeNotchMessage?.id != id {
            return
        }
        let dismissed = activeNotchMessage
        notchMessageDismissTask?.cancel()
        notchMessageDismissTask = nil
        compactNotchUsesExtraRow = false
        activeNotchMessage = nil
        if markAsRead {
            dismissed?.onDismissAsRead?()
        }
    }
}
