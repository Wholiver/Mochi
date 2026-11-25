import Foundation

/// Supported UI languages for Mochi.
public enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    /// Resolved concrete language (never `.system`).
    public var resolved: AppLanguage {
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.lowercased().hasPrefix("zh") ? .zhHans : .en
        case .zhHans, .en:
            return self
        }
    }

    /// Short code sent to WebViews and gateway (`"zh"` or `"en"`).
    public var shortCode: String {
        resolved == .zhHans ? "zh" : "en"
    }

    public var localeIdentifier: String {
        resolved == .zhHans ? "zh_CN" : "en_US"
    }

    public var displayName: String {
        switch self {
        case .system:
            return L10n.t("跟随系统", "Follow System")
        case .zhHans:
            return "简体中文"
        case .en:
            return "English"
        }
    }

    public static func from(_ raw: String?) -> AppLanguage {
        guard let raw else { return .system }
        if let exact = AppLanguage(rawValue: raw) {
            return exact
        }
        let lower = raw.lowercased()
        if lower.hasPrefix("zh") { return .zhHans }
        if lower.hasPrefix("en") { return .en }
        return .system
    }
}

/// Lightweight runtime localization helper supporting instant Chinese / English switching.
public enum L10n {
    private static let lock = NSLock()
    private static var _overrideLanguage: AppLanguage?
    private static var _storedLanguage: AppLanguage = AppLanguage.from(AppConfig.load().appLanguage)

    /// Optional override used by tests or before `AgentState.shared` is touched.
    public static var overrideLanguage: AppLanguage? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _overrideLanguage
        }
        set {
            lock.lock()
            _overrideLanguage = newValue
            lock.unlock()
        }
    }

    public static func syncLanguage(_ raw: String) {
        let parsed = AppLanguage.from(raw)
        lock.lock()
        _storedLanguage = parsed
        lock.unlock()
    }

    public static var configuredLanguage: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return _overrideLanguage ?? _storedLanguage
    }

    public static var currentLanguage: AppLanguage {
        configuredLanguage.resolved
    }

    public static var isChinese: Bool {
        currentLanguage == .zhHans
    }

    public static var shortCode: String {
        currentLanguage.shortCode
    }

    public static var locale: Locale {
        Locale(identifier: currentLanguage.localeIdentifier)
    }

    public static func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    public static func format(_ zh: String, _ en: String, _ args: CVarArg...) -> String {
        let template = isChinese ? zh : en
        return String(format: template, locale: locale, arguments: args)
    }
}

public extension Notification.Name {
    static let mochiLanguageDidChange = Notification.Name("MochiLanguageDidChange")
}
