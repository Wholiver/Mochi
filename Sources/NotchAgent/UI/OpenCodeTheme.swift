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
}
