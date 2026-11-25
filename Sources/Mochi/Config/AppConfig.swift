import Foundation

public struct PromptModelOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let tag: String

    public init(id: String, name: String, tag: String) {
        self.id = id
        self.name = name
        self.tag = tag
    }
}

public struct AppConfig: Codable {
    /// Active external ACP provider id (codex / claude / cursor / …).
    public var activeProviderId: String
    /// Working directory passed to ACP session/new.
    public var workspacePath: String
    public var characterShape: String
    public var characterColor: String
    public var globalHotkey: String
    public var autoExpandOnHover: Bool
    public var autoCollapseOnFullScreen: Bool
    public var hasCompletedOnboarding: Bool
    /// Per-agent last selected model id (normalized providerId -> modelId).
    public var lastSelectedModelsByAgent: [String: String]
    /// UI language preference ("system" | "zh-Hans" | "en").
    public var appLanguage: String
    /// Whether Mochi automatically checks for updates on launch and periodically.
    public var autoCheckForUpdates: Bool

    // Legacy fields kept for decode compatibility; ignored by the ACP gateway.
    public var llmBaseURL: String
    public var llmApiKey: String
    public var llmModel: String
    public var customModels: [String]

    public init(
        activeProviderId: String = "codex",
        workspacePath: String = NSHomeDirectory(),
        characterShape: String = "squircle",
        characterColor: String = "#ffffff",
        globalHotkey: String = "⌥Space",
        autoExpandOnHover: Bool = true,
        autoCollapseOnFullScreen: Bool = true,
        hasCompletedOnboarding: Bool = false,
        lastSelectedModelsByAgent: [String: String] = [:],
        appLanguage: String = "system",
        autoCheckForUpdates: Bool = true,
        llmBaseURL: String = "",
        llmApiKey: String = "",
        llmModel: String = "",
        customModels: [String] = []
    ) {
        self.activeProviderId = activeProviderId
        self.workspacePath = workspacePath
        self.characterShape = characterShape
        self.characterColor = characterColor
        self.globalHotkey = globalHotkey
        self.autoExpandOnHover = autoExpandOnHover
        self.autoCollapseOnFullScreen = autoCollapseOnFullScreen
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.lastSelectedModelsByAgent = lastSelectedModelsByAgent
        self.appLanguage = appLanguage
        self.autoCheckForUpdates = autoCheckForUpdates
        self.llmBaseURL = llmBaseURL
        self.llmApiKey = llmApiKey
        self.llmModel = llmModel
        self.customModels = customModels
    }

    enum CodingKeys: String, CodingKey {
        case activeProviderId, workspacePath
        case llmBaseURL, llmApiKey, llmModel, customModels, characterShape, characterColor
        case globalHotkey, autoExpandOnHover, autoCollapseOnFullScreen, hasCompletedOnboarding
        case lastSelectedModelsByAgent, appLanguage, autoCheckForUpdates
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawProvider = try container.decodeIfPresent(String.self, forKey: .activeProviderId) ?? "codex"
        activeProviderId = AppConfig.normalizeProviderId(rawProvider)
        workspacePath = try container.decodeIfPresent(String.self, forKey: .workspacePath) ?? NSHomeDirectory()
        llmBaseURL = try container.decodeIfPresent(String.self, forKey: .llmBaseURL) ?? ""
        llmApiKey = try container.decodeIfPresent(String.self, forKey: .llmApiKey) ?? ""
        llmModel = try container.decodeIfPresent(String.self, forKey: .llmModel) ?? ""
        customModels = try container.decodeIfPresent([String].self, forKey: .customModels) ?? []
        characterShape = try container.decodeIfPresent(String.self, forKey: .characterShape) ?? "squircle"
        characterColor = try container.decodeIfPresent(String.self, forKey: .characterColor) ?? "#ffffff"
        globalHotkey = try container.decodeIfPresent(String.self, forKey: .globalHotkey) ?? "⌥Space"
        autoExpandOnHover = try container.decodeIfPresent(Bool.self, forKey: .autoExpandOnHover) ?? true
        autoCollapseOnFullScreen = try container.decodeIfPresent(Bool.self, forKey: .autoCollapseOnFullScreen) ?? true
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        lastSelectedModelsByAgent = try container.decodeIfPresent([String: String].self, forKey: .lastSelectedModelsByAgent) ?? [:]
        appLanguage = try container.decodeIfPresent(String.self, forKey: .appLanguage) ?? "system"
        autoCheckForUpdates = try container.decodeIfPresent(Bool.self, forKey: .autoCheckForUpdates) ?? true
    }

    public static let `default` = AppConfig()

    /// Fallback seed when gateway discovery is unavailable. Ids match gateway canonical ids.
    public static let builtinProviders: [PromptModelOption] = [
        PromptModelOption(id: "codex", name: "Codex CLI", tag: "OpenAI"),
        PromptModelOption(id: "claude-code", name: "Claude Code", tag: "Anthropic"),
        PromptModelOption(id: "cursor", name: "Cursor Agent", tag: "Anysphere"),
        PromptModelOption(id: "antigravity", name: "Antigravity", tag: "Google"),
        PromptModelOption(id: "opencode", name: "OpenCode", tag: "ACP Native"),
        PromptModelOption(id: "pi", name: "Pi", tag: "Coding Agent"),
    ]

    /// Normalize legacy config ids (claude → claude-code, gemini / gemini-cli / agy → antigravity).
    public static func normalizeProviderId(_ id: String) -> String {
        ProviderIdNormalizer.normalize(id)
    }

    public static var configURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/mochi/config.json")
    }

    public static func load() -> AppConfig {
        let fileURL = configURL
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            let conf = AppConfig.default
            conf.save()
            return conf
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            print("Failed to load config, falling back to default: \(error)")
            return .default
        }
    }

    public func save() {
        let fileURL = AppConfig.configURL
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            try? data.write(to: fileURL)
        }
    }
}
