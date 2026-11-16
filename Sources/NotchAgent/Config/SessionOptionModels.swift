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
        // Collaboration / workflow modes across agents (Claude Code, Codex, OpenCode, Gemini CLI, Cursor, Aider)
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
        "gemini": "gemini-cli",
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
        case "claude-code", "opencode", "cursor", "gemini-cli", "aider":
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
