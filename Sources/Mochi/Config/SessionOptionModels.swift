import Foundation

/// Mirrors shared/protocol.ts AgentSessionOptionCatalog for Swift UI.
public struct SessionOptionChoice: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { value }
    public let value: String
    public let label: String

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }
}

public struct SessionCatalogOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let choices: [SessionOptionChoice]
    public let defaultValue: String?
    public let midSessionCommand: String?

    public init(
        id: String,
        label: String,
        choices: [SessionOptionChoice],
        defaultValue: String? = nil,
        midSessionCommand: String? = nil
    ) {
        self.id = id
        self.label = label
        self.choices = choices
        self.defaultValue = defaultValue
        self.midSessionCommand = midSessionCommand
    }
}

public struct SessionCatalogModel: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let isDefault: Bool
    public let options: [SessionCatalogOption]

    public init(id: String, label: String, isDefault: Bool = false, options: [SessionCatalogOption] = []) {
        self.id = id
        self.label = label
        self.isDefault = isDefault
        self.options = options
    }
}

public struct AgentModeOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let description: String?
    public let isDefault: Bool

    public init(
        id: String,
        label: String,
        description: String? = nil,
        isDefault: Bool = false
    ) {
        self.id = id
        self.label = label
        self.description = description
        self.isDefault = isDefault
    }

    private static let knownTranslations: [String: String] = [
        // Collaboration / workflow modes across agents (Claude Code, Codex, OpenCode, Antigravity, Cursor, Aider)
        "default": "默认",
        "plan": "规划",
        "build": "构建",
        "agent": "代理",
        "code": "编码",
        "architect": "架构",
        "ask": "问答",
        // CLI config / custom default
        "__cli_default__": "默认 (CLI 配置)",
        "custom (config.toml)": "自定义 (config.toml)",
        "custom (opencode.json)": "自定义 (opencode.json)",
        "custom (settings.json)": "自定义 (settings.json)",
        "default (settings.json)": "默认 (settings.json)",
        "default (cli)": "默认 (CLI 配置)",
        // Permission / approval levels across agents
        "manual": "请求批准",
        "ask before edits/network": "请求批准",
        "auto": "帮我批准",
        "approve for me": "帮我批准",
        "acceptedits": "自动接受编辑",
        "accept edits": "自动接受编辑",
        "auto_edit": "自动接受编辑",
        "bypasspermissions": "完全访问权限",
        "danger-full-access": "完全访问权限",
        "full access": "完全访问权限",
        "autoapprove": "完全访问权限",
        "auto approve": "完全访问权限",
        "yolo": "完全访问权限",
        "force": "完全访问权限",
        "yes-always": "完全访问权限",
        "dontask": "免询问 (仅白名单)",
        // Codex CLI sandbox / approval presets
        "read-only": "仅只读",
        "read-only (ask)": "仅只读",
        "workspace-write": "请求批准",
        "workspace write": "请求批准",
        "untrusted": "请求批准",
        "on-request": "按需批准",
        "never": "完全访问权限",
    ]

    public var isFullAccess: Bool {
        switch id.lowercased() {
        case "bypasspermissions", "danger-full-access", "autoapprove", "yolo", "force", "yes-always", "never":
            return true
        default:
            return false
        }
    }

    /// Localized display label for known modes; falls back to the raw agent-provided label/id for any new/unknown modes.
    public var displayLabel: String {
        let lowerId = id.lowercased()
        let lowerLabel = label.lowercased()
        if lowerId == "__cli_default__" {
            return Self.knownTranslations[lowerLabel]
                ?? Self.knownTranslations[lowerId]
                ?? (label.isEmpty ? "默认 (CLI 配置)" : label)
        }
        if lowerId == "default", lowerLabel == "manual" {
            return "请求批准"
        }
        return Self.knownTranslations[lowerId]
            ?? Self.knownTranslations[lowerLabel]
            ?? (label.isEmpty ? id : label)
    }

    /// Short label for compact pill / badge display.
    public var compactLabel: String {
        switch displayLabel {
        case "完全访问权限": return "完全访问"
        case "自定义 (config.toml)", "自定义 (opencode.json)", "自定义 (settings.json)": return "自定义"
        case "默认 (settings.json)", "默认 (CLI 配置)": return "默认配置"
        case "自动接受编辑": return "自动编辑"
        case "免询问 (仅白名单)": return "免询问"
        default: return displayLabel
        }
    }
}

public struct AgentSessionOptionCatalog: Equatable, Sendable {
    public let agentId: String
    public let supportsExecutionMode: Bool
    public let supportsWorktree: Bool
    public let modes: [AgentModeOption]
    public let approvalModes: [AgentModeOption]
    public let modeLaunchFlag: String?
    public let modelLaunchFlag: String?
    public let modelMidSessionCommand: String?
    public let models: [SessionCatalogModel]

    public init(
        agentId: String,
        supportsExecutionMode: Bool = false,
        supportsWorktree: Bool = true,
        modes: [AgentModeOption] = [],
        approvalModes: [AgentModeOption] = [],
        modeLaunchFlag: String? = nil,
        modelLaunchFlag: String? = nil,
        modelMidSessionCommand: String? = nil,
        models: [SessionCatalogModel] = []
    ) {
        self.agentId = agentId
        self.supportsExecutionMode = supportsExecutionMode
        self.supportsWorktree = supportsWorktree
        self.modes = modes
        self.approvalModes = approvalModes
        self.modeLaunchFlag = modeLaunchFlag
        self.modelLaunchFlag = modelLaunchFlag
        self.modelMidSessionCommand = modelMidSessionCommand
        self.models = models
    }

    public var defaultMode: AgentModeOption? {
        modes.first(where: { $0.isDefault }) ?? modes.first
    }

    public func mode(id: String?) -> AgentModeOption? {
        guard let id, !id.isEmpty else { return defaultMode }
        return modes.first(where: { $0.id == id }) ?? defaultMode
    }

    public var defaultApprovalMode: AgentModeOption? {
        approvalModes.first(where: { $0.isDefault }) ?? approvalModes.first
    }

    public func approvalMode(id: String?) -> AgentModeOption? {
        guard let id, !id.isEmpty else { return defaultApprovalMode }
        return approvalModes.first(where: { $0.id == id }) ?? defaultApprovalMode
    }

    public var defaultModel: SessionCatalogModel? {
        models.first(where: { $0.isDefault }) ?? models.first
    }

    public func model(id: String?) -> SessionCatalogModel? {
        guard let id, !id.isEmpty else { return defaultModel }
        return models.first(where: { $0.id == id }) ?? defaultModel
    }
}

public struct DiscoveredAgentInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let tag: String
    public let binaryPath: String
    public let version: String
    public let isAvailable: Bool
    public let authStatus: String
    public let sessionOptions: AgentSessionOptionCatalog?
    public let sessionOptionsSource: String
    public let isProfile: Bool
    public let baseAgentId: String?

    public init(
        id: String,
        name: String,
        tag: String,
        binaryPath: String = "",
        version: String = "",
        isAvailable: Bool = false,
        authStatus: String = "unknown",
        sessionOptions: AgentSessionOptionCatalog? = nil,
        sessionOptionsSource: String = "empty",
        isProfile: Bool = false,
        baseAgentId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.tag = tag
        self.binaryPath = binaryPath
        self.version = version
        self.isAvailable = isAvailable
        self.authStatus = authStatus
        self.sessionOptions = sessionOptions
        self.sessionOptionsSource = sessionOptionsSource
        self.isProfile = isProfile
        self.baseAgentId = baseAgentId
    }

    public var asPromptOption: PromptModelOption {
        PromptModelOption(id: id, name: name, tag: isAvailable ? tag : "未安装")
    }
}

public struct AgentProfileInfo: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public var baseAgentId: String
    public var label: String
    public var command: String?
    public var args: [String]?
    public var env: [String: String]?

    public init(
        id: String,
        baseAgentId: String,
        label: String,
        command: String? = nil,
        args: [String]? = nil,
        env: [String: String]? = nil
    ) {
        self.id = id
        self.baseAgentId = baseAgentId
        self.label = label
        self.command = command
        self.args = args
        self.env = env
    }
}

public enum ProviderIdNormalizer {
    private static let aliases: [String: String] = [
        "claude": "claude-code",
        "gemini": "antigravity",
        "gemini-cli": "antigravity",
        "agy": "antigravity",
    ]

    public static func normalize(_ id: String) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return aliases[trimmed] ?? trimmed
    }
}

/// Offline fallback when gateway is unreachable: empty model lists (no invented ids).
/// Real catalogs arrive from GET /api/agents after live CLI discovery.
enum OfflineSessionCatalogs {
    static func catalog(for agentId: String) -> AgentSessionOptionCatalog? {
        let id = ProviderIdNormalizer.normalize(agentId)
        let modelFlag: String?
        let midCmd: String?
        switch id {
        case "claude-code", "opencode", "cursor", "antigravity", "aider":
            modelFlag = "--model"
            midCmd = id == "claude-code" ? "/model {value}" : nil
        case "codex":
            modelFlag = "-m"
            midCmd = nil
        default:
            modelFlag = nil
            midCmd = nil
        }
        return AgentSessionOptionCatalog(
            agentId: id,
            supportsExecutionMode: false,
            supportsWorktree: true,
            modes: [],
            modelLaunchFlag: modelFlag,
            modelMidSessionCommand: midCmd,
            models: []
        )
    }
}

enum SessionOptionJSONParser {
    static func parseCatalog(_ raw: [String: Any]?) -> AgentSessionOptionCatalog? {
        guard let raw else { return nil }
        let agentId = raw["agentId"] as? String ?? ""
        let modelsRaw = raw["models"] as? [[String: Any]] ?? []
        let models: [SessionCatalogModel] = modelsRaw.map { m in
            let optionsRaw = m["options"] as? [[String: Any]] ?? []
            let options: [SessionCatalogOption] = optionsRaw.map { o in
                let choicesRaw = o["choices"] as? [[String: Any]] ?? []
                let choices = choicesRaw.compactMap { c -> SessionOptionChoice? in
                    guard let value = c["value"] as? String else { return nil }
                    return SessionOptionChoice(value: value, label: (c["label"] as? String) ?? value)
                }
                return SessionCatalogOption(
                    id: (o["id"] as? String) ?? "",
                    label: (o["label"] as? String) ?? "",
                    choices: choices,
                    defaultValue: o["defaultValue"] as? String,
                    midSessionCommand: o["midSessionCommand"] as? String
                )
            }
            return SessionCatalogModel(
                id: (m["id"] as? String) ?? "",
                label: (m["label"] as? String) ?? "",
                isDefault: (m["isDefault"] as? Bool) ?? false,
                options: options
            )
        }
        let modesRaw = raw["modes"] as? [[String: Any]] ?? []
        let modes: [AgentModeOption] = modesRaw.compactMap { m in
            guard let id = m["id"] as? String, !id.isEmpty else { return nil }
            return AgentModeOption(
                id: id,
                label: (m["label"] as? String) ?? id,
                description: m["description"] as? String,
                isDefault: (m["isDefault"] as? Bool) ?? false
            )
        }
        let approvalModesRaw = raw["approvalModes"] as? [[String: Any]] ?? []
        let approvalModes: [AgentModeOption] = approvalModesRaw.compactMap { m in
            guard let id = m["id"] as? String, !id.isEmpty else { return nil }
            return AgentModeOption(
                id: id,
                label: (m["label"] as? String) ?? id,
                description: m["description"] as? String,
                isDefault: (m["isDefault"] as? Bool) ?? false
            )
        }
        return AgentSessionOptionCatalog(
            agentId: agentId,
            supportsExecutionMode: (raw["supportsExecutionMode"] as? Bool) ?? !modes.isEmpty,
            supportsWorktree: (raw["supportsWorktree"] as? Bool) ?? true,
            modes: modes,
            approvalModes: approvalModes,
            modeLaunchFlag: raw["modeLaunchFlag"] as? String,
            modelLaunchFlag: raw["modelLaunchFlag"] as? String,
            modelMidSessionCommand: raw["modelMidSessionCommand"] as? String,
            models: models
        )
    }

    static func parseAgent(_ raw: [String: Any]) -> DiscoveredAgentInfo? {
        guard let id = raw["id"] as? String, let name = raw["name"] as? String else { return nil }
        return DiscoveredAgentInfo(
            id: id,
            name: name,
            tag: (raw["tag"] as? String) ?? "Agent",
            binaryPath: (raw["binaryPath"] as? String) ?? "",
            version: (raw["version"] as? String) ?? "",
            isAvailable: (raw["isAvailable"] as? Bool) ?? false,
            authStatus: (raw["authStatus"] as? String) ?? "unknown",
            sessionOptions: parseCatalog(raw["sessionOptions"] as? [String: Any]),
            sessionOptionsSource: (raw["sessionOptionsSource"] as? String) ?? "empty",
            isProfile: (raw["isProfile"] as? Bool) ?? false,
            baseAgentId: raw["baseAgentId"] as? String
        )
    }
}

// MARK: - User Center account bindings

public struct AgentUsageLimitInfo: Equatable, Sendable {
    public let label: String
    public let used: Double?
    public let limit: Double?
    public let remaining: Double?
    public let unit: String?
    public let resetsAt: String?

    public init(
        label: String,
        used: Double? = nil,
        limit: Double? = nil,
        remaining: Double? = nil,
        unit: String? = nil,
        resetsAt: String? = nil
    ) {
        self.label = label
        self.used = used
        self.limit = limit
        self.remaining = remaining
        self.unit = unit
        self.resetsAt = resetsAt
    }

    public var progress: Double? {
        guard let used, let limit, limit > 0 else { return nil }
        return min(1, max(0, used / limit))
    }
}

public struct AgentLocalApiInfo: Equatable, Sendable {
    public let baseUrl: String
    public let reachable: Bool
    public let statusCode: Int?
    public let modelCount: Int?
    public let providerLabel: String?
    public let statusLabel: String

    public init(
        baseUrl: String,
        reachable: Bool,
        statusCode: Int? = nil,
        modelCount: Int? = nil,
        providerLabel: String? = nil,
        statusLabel: String
    ) {
        self.baseUrl = baseUrl
        self.reachable = reachable
        self.statusCode = statusCode
        self.modelCount = modelCount
        self.providerLabel = providerLabel
        self.statusLabel = statusLabel
    }
}

public struct AgentAccountDetailRow: Equatable, Sendable {
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct AgentSettingChoiceInfo: Equatable, Hashable, Sendable {
    public let value: String
    public let label: String

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }
}

public struct AgentEditableSettingInfo: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let label: String
    public let description: String?
    public let kind: String // "select", "toggle", "text"
    public var value: String
    public let choices: [AgentSettingChoiceInfo]
    public let placeholder: String?

    public init(
        key: String,
        label: String,
        description: String? = nil,
        kind: String,
        value: String = "",
        choices: [AgentSettingChoiceInfo] = [],
        placeholder: String? = nil
    ) {
        self.key = key
        self.label = label
        self.description = description
        self.kind = kind
        self.value = value
        self.choices = choices
        self.placeholder = placeholder
    }
}

public struct AgentCustomProviderInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let baseUrl: String?
    public let apiType: String?
    public let hasApiKey: Bool
    public let models: [String]

    public init(
        id: String,
        baseUrl: String? = nil,
        apiType: String? = nil,
        hasApiKey: Bool = false,
        models: [String] = []
    ) {
        self.id = id
        self.baseUrl = baseUrl
        self.apiType = apiType
        self.hasApiKey = hasApiKey
        self.models = models
    }
}

/// One row in an OpenCode `/connect` or Pi `/login`·`/connect` style catalog.
public struct AgentConnectProviderInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let methods: [String]
    public let status: String
    public let authType: String?
    public let preferredMethod: String?
    public let isCustom: Bool

    public init(
        id: String,
        name: String,
        methods: [String] = [],
        status: String = "new",
        authType: String? = nil,
        preferredMethod: String? = nil,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.methods = methods
        self.status = status
        self.authType = authType
        self.preferredMethod = preferredMethod
        self.isCustom = isCustom
    }
}

public struct AgentEditableConfigInfo: Equatable, Sendable {
    public var model: String?
    public var effort: String?
    public var baseUrl: String?
    public var hasApiKey: Bool
    public var modelChoices: [String]
    public var effortChoices: [String]
    public var canEditModel: Bool
    public var canEditEffort: Bool
    public var canEditBaseUrl: Bool
    public var canEditApiKey: Bool
    public var canLogin: Bool
    public var supportsMultiProvider: Bool
    public var customProviders: [AgentCustomProviderInfo]
    public var connectProviders: [AgentConnectProviderInfo]
    public var connectHint: String?
    public var settings: [AgentEditableSettingInfo]

    public init(
        model: String? = nil,
        effort: String? = nil,
        baseUrl: String? = nil,
        hasApiKey: Bool = false,
        modelChoices: [String] = [],
        effortChoices: [String] = [],
        canEditModel: Bool = false,
        canEditEffort: Bool = false,
        canEditBaseUrl: Bool = false,
        canEditApiKey: Bool = false,
        canLogin: Bool = true,
        supportsMultiProvider: Bool = false,
        customProviders: [AgentCustomProviderInfo] = [],
        connectProviders: [AgentConnectProviderInfo] = [],
        connectHint: String? = nil,
        settings: [AgentEditableSettingInfo] = []
    ) {
        self.model = model
        self.effort = effort
        self.baseUrl = baseUrl
        self.hasApiKey = hasApiKey
        self.modelChoices = modelChoices
        self.effortChoices = effortChoices
        self.canEditModel = canEditModel
        self.canEditEffort = canEditEffort
        self.canEditBaseUrl = canEditBaseUrl
        self.canEditApiKey = canEditApiKey
        self.canLogin = canLogin
        self.supportsMultiProvider = supportsMultiProvider
        self.customProviders = customProviders
        self.connectProviders = connectProviders
        self.connectHint = connectHint
        self.settings = settings
    }
}

public struct AgentAccountBindingInfo: Identifiable, Equatable, Sendable {
    public var id: String { agentId }
    public let agentId: String
    public let agentName: String
    public let kind: String
    public let isAvailable: Bool
    public let isBound: Bool
    public let planName: String?
    public let planType: String?
    public let emailMasked: String?
    public let accountIdMasked: String?
    public let subscriptionActiveUntil: String?
    public let localApi: AgentLocalApiInfo?
    public let limits: [AgentUsageLimitInfo]
    public let details: [AgentAccountDetailRow]
    public let editable: AgentEditableConfigInfo?
    public let lastCheckedAt: String

    public init(
        agentId: String,
        agentName: String,
        kind: String,
        isAvailable: Bool,
        isBound: Bool,
        planName: String? = nil,
        planType: String? = nil,
        emailMasked: String? = nil,
        accountIdMasked: String? = nil,
        subscriptionActiveUntil: String? = nil,
        localApi: AgentLocalApiInfo? = nil,
        limits: [AgentUsageLimitInfo] = [],
        details: [AgentAccountDetailRow] = [],
        editable: AgentEditableConfigInfo? = nil,
        lastCheckedAt: String = ""
    ) {
        self.agentId = agentId
        self.agentName = agentName
        self.kind = kind
        self.isAvailable = isAvailable
        self.isBound = isBound
        self.planName = planName
        self.planType = planType
        self.emailMasked = emailMasked
        self.accountIdMasked = accountIdMasked
        self.subscriptionActiveUntil = subscriptionActiveUntil
        self.localApi = localApi
        self.limits = limits
        self.details = details
        self.editable = editable
        self.lastCheckedAt = lastCheckedAt
    }

    public var kindLabel: String {
        switch kind {
        case "subscription": return "订阅账号"
        case "api_key": return "API Key"
        case "local_api": return "本地 API"
        case "unauthenticated": return "未绑定"
        default: return "未知"
        }
    }
}

public struct AccountCenterInfo: Equatable, Sendable {
    public let activeProviderId: String
    public let gatewayConnected: Bool
    public let bindings: [AgentAccountBindingInfo]
    public let refreshedAt: String

    public static let empty = AccountCenterInfo(
        activeProviderId: "",
        gatewayConnected: false,
        bindings: [],
        refreshedAt: ""
    )

    public init(
        activeProviderId: String,
        gatewayConnected: Bool,
        bindings: [AgentAccountBindingInfo],
        refreshedAt: String
    ) {
        self.activeProviderId = activeProviderId
        self.gatewayConnected = gatewayConnected
        self.bindings = bindings
        self.refreshedAt = refreshedAt
    }

    public var boundBindings: [AgentAccountBindingInfo] {
        bindings.filter(\.isBound)
    }

    public var activeBinding: AgentAccountBindingInfo? {
        let target = AppConfig.normalizeProviderId(activeProviderId)
        return bindings.first(where: { AppConfig.normalizeProviderId($0.agentId) == target })
            ?? bindings.first(where: { $0.isBound })
    }
}

enum AccountCenterJSONParser {
    static func parse(_ raw: [String: Any]) -> AccountCenterInfo {
        let bindingsRaw = raw["bindings"] as? [[String: Any]] ?? []
        let bindings = bindingsRaw.compactMap(parseBinding)
        return AccountCenterInfo(
            activeProviderId: (raw["activeProviderId"] as? String) ?? "",
            gatewayConnected: (raw["gatewayConnected"] as? Bool) ?? true,
            bindings: bindings,
            refreshedAt: (raw["refreshedAt"] as? String) ?? ""
        )
    }

    static func parseBinding(_ raw: [String: Any]) -> AgentAccountBindingInfo? {
        guard let agentId = raw["agentId"] as? String else { return nil }
        let localRaw = raw["localApi"] as? [String: Any]
        let localApi: AgentLocalApiInfo? = {
            guard let localRaw, let baseUrl = localRaw["baseUrl"] as? String else { return nil }
            return AgentLocalApiInfo(
                baseUrl: baseUrl,
                reachable: (localRaw["reachable"] as? Bool) ?? false,
                statusCode: localRaw["statusCode"] as? Int,
                modelCount: localRaw["modelCount"] as? Int,
                providerLabel: localRaw["providerLabel"] as? String,
                statusLabel: (localRaw["statusLabel"] as? String) ?? "未知"
            )
        }()
        let limits = (raw["limits"] as? [[String: Any]] ?? []).map { row in
            AgentUsageLimitInfo(
                label: (row["label"] as? String) ?? "",
                used: doubleValue(row["used"]),
                limit: doubleValue(row["limit"]),
                remaining: doubleValue(row["remaining"]),
                unit: row["unit"] as? String,
                resetsAt: row["resetsAt"] as? String
            )
        }
        let details = (raw["details"] as? [[String: Any]] ?? []).compactMap { row -> AgentAccountDetailRow? in
            guard let label = row["label"] as? String, let value = row["value"] as? String else { return nil }
            return AgentAccountDetailRow(label: label, value: value)
        }
        let editableRaw = raw["editable"] as? [String: Any]
        let editable = editableRaw.map { parseEditable($0) }
        return AgentAccountBindingInfo(
            agentId: agentId,
            agentName: (raw["agentName"] as? String) ?? agentId,
            kind: (raw["kind"] as? String) ?? "unknown",
            isAvailable: (raw["isAvailable"] as? Bool) ?? false,
            isBound: (raw["isBound"] as? Bool) ?? false,
            planName: raw["planName"] as? String,
            planType: raw["planType"] as? String,
            emailMasked: raw["emailMasked"] as? String,
            accountIdMasked: raw["accountIdMasked"] as? String,
            subscriptionActiveUntil: raw["subscriptionActiveUntil"] as? String,
            localApi: localApi,
            limits: limits,
            details: details,
            editable: editable,
            lastCheckedAt: (raw["lastCheckedAt"] as? String) ?? ""
        )
    }

    public static func parseEditable(_ editableRaw: [String: Any]) -> AgentEditableConfigInfo {
        let settingsRaw = editableRaw["settings"] as? [[String: Any]] ?? []
        let settings: [AgentEditableSettingInfo] = settingsRaw.compactMap { item in
            guard let key = item["key"] as? String,
                  let label = item["label"] as? String,
                  let kind = item["kind"] as? String else { return nil }
            let choicesRaw = item["choices"] as? [[String: Any]] ?? []
            let choices = choicesRaw.compactMap { ch -> AgentSettingChoiceInfo? in
                guard let value = ch["value"] as? String,
                      let chLabel = ch["label"] as? String else { return nil }
                return AgentSettingChoiceInfo(value: value, label: chLabel)
            }
            return AgentEditableSettingInfo(
                key: key,
                label: label,
                description: item["description"] as? String,
                kind: kind,
                value: (item["value"] as? String) ?? "",
                choices: choices,
                placeholder: item["placeholder"] as? String
            )
        }
        let providersRaw = editableRaw["customProviders"] as? [[String: Any]] ?? []
        let customProviders = providersRaw.compactMap { p -> AgentCustomProviderInfo? in
            guard let pid = p["id"] as? String, !pid.isEmpty else { return nil }
            return AgentCustomProviderInfo(
                id: pid,
                baseUrl: p["baseUrl"] as? String,
                apiType: p["apiType"] as? String,
                hasApiKey: (p["hasApiKey"] as? Bool) ?? false,
                models: (p["models"] as? [String]) ?? []
            )
        }
        let connectRaw = editableRaw["connectProviders"] as? [[String: Any]] ?? []
        let connectProviders = connectRaw.compactMap { p -> AgentConnectProviderInfo? in
            guard let pid = p["id"] as? String, !pid.isEmpty else { return nil }
            let methods = (p["methods"] as? [String]) ?? []
            return AgentConnectProviderInfo(
                id: pid,
                name: (p["name"] as? String) ?? pid,
                methods: methods,
                status: (p["status"] as? String) ?? "new",
                authType: p["authType"] as? String,
                preferredMethod: p["preferredMethod"] as? String,
                isCustom: (p["isCustom"] as? Bool) ?? false
            )
        }
        return AgentEditableConfigInfo(
            model: editableRaw["model"] as? String,
            effort: editableRaw["effort"] as? String,
            baseUrl: editableRaw["baseUrl"] as? String,
            hasApiKey: (editableRaw["hasApiKey"] as? Bool) ?? false,
            modelChoices: (editableRaw["modelChoices"] as? [String]) ?? [],
            effortChoices: (editableRaw["effortChoices"] as? [String]) ?? [],
            canEditModel: (editableRaw["canEditModel"] as? Bool) ?? false,
            canEditEffort: (editableRaw["canEditEffort"] as? Bool) ?? false,
            canEditBaseUrl: (editableRaw["canEditBaseUrl"] as? Bool) ?? false,
            canEditApiKey: (editableRaw["canEditApiKey"] as? Bool) ?? false,
            canLogin: (editableRaw["canLogin"] as? Bool) ?? true,
            supportsMultiProvider: (editableRaw["supportsMultiProvider"] as? Bool) ?? false,
            customProviders: customProviders,
            connectProviders: connectProviders,
            connectHint: editableRaw["connectHint"] as? String,
            settings: settings
        )
    }

    private static func doubleValue(_ raw: Any?) -> Double? {
        if let n = raw as? Double { return n }
        if let n = raw as? Int { return Double(n) }
        if let n = raw as? NSNumber { return n.doubleValue }
        return nil
    }
}
