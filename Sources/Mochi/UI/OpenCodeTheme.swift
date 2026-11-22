import SwiftUI

/// Color tokens from OpenCode Desktop theme `oc-2` dark
/// Source: Resources/opencode-ui/theme/oc-2.json (copied verbatim from opencode packages/ui)
public enum OpenCodeTheme {
    // Palette
    public static let neutral = Color(red: 0.1216, green: 0.1216, blue: 0.1216) // #1f1f1f
    public static let ink = Color(red: 0.9451, green: 0.9255, blue: 0.9098) // #f1ece8

    // Text
    public static let textStrong = Color(red: 0.9294, green: 0.9294, blue: 0.9294) // #EDEDED
    public static let textBase = Color(red: 0.6275, green: 0.6275, blue: 0.6275) // #A0A0A0
    public static let textWeak = Color(red: 0.4392, green: 0.4392, blue: 0.4392) // #707070
    public static let textWeaker = Color(red: 0.3137, green: 0.3137, blue: 0.3137) // #505050

    // Surfaces / borders (oc-2 dark overrides)
    public static let backgroundBase = Color(red: 0.1216, green: 0.1216, blue: 0.1216) // #1f1f1f
    public static let surfaceBase = Color(red: 0.1098, green: 0.1098, blue: 0.1098) // #1C1C1C
    public static let surfaceRaised = Color(red: 0.1373, green: 0.1373, blue: 0.1373) // #232323
    public static let surfaceRaisedHover = Color(red: 0.1569, green: 0.1569, blue: 0.1569) // #282828
    public static let surfaceBaseHover = Color.white.opacity(0.05) // #FFFFFF0D
    public static let borderWeak = Color(red: 0.1569, green: 0.1569, blue: 0.1569) // #282828
    public static let borderWeaker = Color(red: 0.1373, green: 0.1373, blue: 0.1373) // #232323

    // Icons
    public static let iconBase = Color(red: 0.4941, green: 0.4941, blue: 0.4941) // #7E7E7E
    public static let iconStrong = Color(red: 0.9294, green: 0.9294, blue: 0.9294) // #EDEDED
    public static let iconInvert = Color(red: 0.1216, green: 0.1216, blue: 0.1216) // #1f1f1f

    // Radii from packages/ui/src/styles/theme.css
    public static let radiusSm: CGFloat = 4 // --radius-sm: 0.25rem
    public static let radiusMd: CGFloat = 6 // --radius-md: 0.375rem
    public static let radiusDock: CGFloat = 12 // dock-surface.css

    // Unified 4-step typographic scale matching the 13pt composer bar (heatmap keeps its own small scale)
    public enum Typography {
        public static let bodySize: CGFloat = 13.0
        public static let uiSize: CGFloat = 12.0
        public static let monoSize: CGFloat = 12.0
        public static let microSize: CGFloat = 11.0

        public static let body = Font.system(size: bodySize, weight: .regular)
        public static let bodyMedium = Font.system(size: bodySize, weight: .medium)
        public static let ui = Font.system(size: uiSize, weight: .regular)
        public static let uiMedium = Font.system(size: uiSize, weight: .medium)
        public static let uiSemibold = Font.system(size: uiSize, weight: .semibold)
        public static let mono = Font.system(size: monoSize, weight: .regular, design: .monospaced)
        public static let monoMedium = Font.system(size: monoSize, weight: .medium, design: .monospaced)
        public static let monoCompact = Font.system(size: 11.5, weight: .regular, design: .monospaced)
        public static let micro = Font.system(size: microSize, weight: .medium)
        public static let microSemibold = Font.system(size: microSize, weight: .semibold)
        public static let microMono = Font.system(size: microSize, weight: .regular, design: .monospaced)
    }
}
