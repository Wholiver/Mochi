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
    public var llmBaseURL: String
    public var llmApiKey: String
    public var llmModel: String
    public var customModels: [String]
    public var characterShape: String
    public var characterColor: String
    public var globalHotkey: String
    public var autoExpandOnHover: Bool
    public var autoCollapseOnFullScreen: Bool

    public init(
        llmBaseURL: String = "https://api.openai.com/v1",
        llmApiKey: String = "",
        llmModel: String = "gpt-4o",
        customModels: [String] = ["gpt-4o", "deepseek-chat", "deepseek-reasoner", "qwen2.5-coder"],
        characterShape: String = "squircle",
        characterColor: String = "#ffffff",
        globalHotkey: String = "⌥Space",
        autoExpandOnHover: Bool = true,
        autoCollapseOnFullScreen: Bool = true
    ) {
        self.llmBaseURL = llmBaseURL
        self.llmApiKey = llmApiKey
        self.llmModel = llmModel
        self.customModels = customModels
        self.characterShape = characterShape
        self.characterColor = characterColor
        self.globalHotkey = globalHotkey
        self.autoExpandOnHover = autoExpandOnHover
        self.autoCollapseOnFullScreen = autoCollapseOnFullScreen
    }

    enum CodingKeys: String, CodingKey {
        case llmBaseURL, llmApiKey, llmModel, customModels, characterShape, characterColor
        case globalHotkey, autoExpandOnHover, autoCollapseOnFullScreen
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        llmBaseURL = try container.decodeIfPresent(String.self, forKey: .llmBaseURL) ?? "https://api.openai.com/v1"
        llmApiKey = try container.decodeIfPresent(String.self, forKey: .llmApiKey) ?? ""
        llmModel = try container.decodeIfPresent(String.self, forKey: .llmModel) ?? "gpt-4o"
        customModels = try container.decodeIfPresent([String].self, forKey: .customModels) ?? ["gpt-4o", "deepseek-chat", "deepseek-reasoner", "qwen2.5-coder"]
        characterShape = try container.decodeIfPresent(String.self, forKey: .characterShape) ?? "squircle"
        characterColor = try container.decodeIfPresent(String.self, forKey: .characterColor) ?? "#ffffff"
        globalHotkey = try container.decodeIfPresent(String.self, forKey: .globalHotkey) ?? "⌥Space"
        autoExpandOnHover = try container.decodeIfPresent(Bool.self, forKey: .autoExpandOnHover) ?? true
        autoCollapseOnFullScreen = try container.decodeIfPresent(Bool.self, forKey: .autoCollapseOnFullScreen) ?? true
    }

    public static let `default` = AppConfig()

    public static var configURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/notch-agent/config.json")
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
            var config = try JSONDecoder().decode(AppConfig.self, from: data)
            let current = config.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !current.isEmpty && !config.customModels.contains(current) {
                config.customModels.insert(current, at: 0)
            }
            return config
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
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(self) {
            try? data.write(to: fileURL)
        }
    }
}
