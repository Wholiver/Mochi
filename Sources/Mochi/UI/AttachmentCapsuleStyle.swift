import SwiftUI
import AppKit

public struct AttachmentCapsuleStyle {
    public let icon: String
    public let tint: Color
    public let bgTint: Color
    public let strokeTint: Color
    public let nsTint: NSColor
    public let nsBgTint: NSColor
    public let nsStrokeTint: NSColor

    /// Matches composer + / send control size.
    public static let capsuleHeight: CGFloat = 26
    /// Composer body font size — used to vertically center the capsule with typed text.
    public static let bodyFontSize: CGFloat = 13

    /// Neutral chip surface + clear soft accents (homepage-like, not neon / muddy brown).
    public static func style(for path: String) -> AttachmentCapsuleStyle {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        switch ext {
        case "png", "jpg", "jpeg", "webp", "gif", "svg", "heic", "tiff", "bmp":
            // Soft indigo — photos
            return make(icon: "photo", r: 0.55, g: 0.62, b: 0.98)
        case "swift", "ts", "js", "json", "py", "sh", "bash", "zsh", "html", "css", "c", "cpp", "rs", "go", "sql":
            // Emerald — code
            return make(icon: "curlybraces", r: 0.35, g: 0.82, b: 0.62)
        case "pdf", "doc", "docx", "txt", "rtf", "pages":
            // Coral — docs
            return make(icon: "doc.text.fill", r: 0.96, g: 0.48, b: 0.48)
        case "md", "markdown":
            // Lilac — notes
            return make(icon: "note.text", r: 0.78, g: 0.58, b: 0.96)
        case "mp3", "wav", "m4a", "aac", "mp4", "mov", "mkv":
            // Magenta rose — media
            return make(icon: "play.circle.fill", r: 0.92, g: 0.48, b: 0.72)
        case "zip", "tar", "gz", "7z", "rar", "dmg", "pkg":
            // Amber — archives
            return make(icon: "archivebox.fill", r: 0.98, g: 0.74, b: 0.32)
        default:
            // Warm sand
            return make(icon: "doc.fill", r: 0.90, g: 0.82, b: 0.68)
        }
    }

    private static func make(icon: String, r: CGFloat, g: CGFloat, b: CGFloat) -> AttachmentCapsuleStyle {
        let tint = Color(red: r, green: g, blue: b)
        let nsTint = NSColor(calibratedRed: r, green: g, blue: b, alpha: 1)
        // Same surface language as model selector: soft white wash, tinted just a little.
        let bg = NSColor(
            calibratedRed: 0.14 + r * 0.10,
            green: 0.14 + g * 0.10,
            blue: 0.14 + b * 0.10,
            alpha: 1
        )
        return AttachmentCapsuleStyle(
            icon: icon,
            tint: tint,
            bgTint: Color(nsColor: bg),
            strokeTint: tint.opacity(0.55),
            nsTint: nsTint,
            nsBgTint: bg,
            nsStrokeTint: NSColor(calibratedRed: r, green: g, blue: b, alpha: 0.55)
        )
    }

    /// HiDPI capsule bitmap for inline NSTextView attachments.
    public static func renderImage(for path: String, index: Int?, maxWidth: CGFloat = 168) -> (image: NSImage, bounds: NSRect) {
        let style = AttachmentCapsuleStyle.style(for: path)
        let name = URL(fileURLWithPath: path).lastPathComponent
        let displayName = name.isEmpty ? L10n.t("附件", "Attachment") : name
        let height = capsuleHeight
        let labelFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)

        let textAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: NSColor.white.withAlphaComponent(0.94),
        ]
        let textSize = (displayName as NSString).size(withAttributes: textAttrs)

        let leftPad: CGFloat = 8
        let badgeSize: CGFloat = index != nil ? 16 : 0
        let badgeGap: CGFloat = index != nil ? 5 : 0
        let iconSize: CGFloat = 12
        let iconGap: CGFloat = 5
        let closeSize: CGFloat = 12
        let closeGap: CGFloat = 6
        let rightPad: CGFloat = 8
        let chrome = leftPad + badgeSize + badgeGap + iconSize + iconGap + closeGap + closeSize + rightPad
        let textWidth = min(textSize.width, max(28, maxWidth - chrome))
        let totalWidth = ceil(chrome + textWidth)
        let size = NSSize(width: totalWidth, height: height)

        let image = NSImage(size: size, flipped: false) { rect in
            let pillRect = rect.insetBy(dx: 0.5, dy: 0.5)
            let pill = NSBezierPath(roundedRect: pillRect, xRadius: height / 2, yRadius: height / 2)
            style.nsBgTint.setFill()
            pill.fill()
            style.nsStrokeTint.setStroke()
            pill.lineWidth = 1
            pill.stroke()

            var x = leftPad

            if let index {
                let badgeRect = NSRect(
                    x: x,
                    y: (height - badgeSize) / 2,
                    width: badgeSize,
                    height: badgeSize
                )
                style.nsTint.setFill()
                NSBezierPath(ovalIn: badgeRect).fill()

                let badgeStr = "\(index)" as NSString
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 9, weight: .bold),
                    .foregroundColor: NSColor.black.withAlphaComponent(0.82),
                ]
                let strSize = badgeStr.size(withAttributes: badgeAttrs)
                badgeStr.draw(
                    in: NSRect(
                        x: badgeRect.midX - strSize.width / 2,
                        y: badgeRect.midY - strSize.height / 2 - 0.5,
                        width: strSize.width,
                        height: strSize.height
                    ),
                    withAttributes: badgeAttrs
                )
                x += badgeSize + badgeGap
            }

            let iconConfig = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
                .applying(.init(paletteColors: [style.nsTint]))
            if let icon = NSImage(systemSymbolName: style.icon, accessibilityDescription: nil)?
                .withSymbolConfiguration(iconConfig) {
                icon.draw(
                    in: NSRect(x: x, y: (height - iconSize) / 2, width: iconSize, height: iconSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1
                )
            }
            x += iconSize + iconGap

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingMiddle
            var finalAttrs = textAttrs
            finalAttrs[.paragraphStyle] = paragraph
            (displayName as NSString).draw(
                in: NSRect(
                    x: x,
                    y: (height - textSize.height) / 2 - 0.5,
                    width: textWidth,
                    height: textSize.height
                ),
                withAttributes: finalAttrs
            )
            x += textWidth + closeGap

            let closeConfig = NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
                .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.45)]))
            if let closeIcon = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(closeConfig) {
                closeIcon.draw(
                    in: NSRect(x: x, y: (height - closeSize) / 2, width: closeSize, height: closeSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1
                )
            }

            return true
        }

        // Center the 26pt pill on the body-text midline so "ni'hao" doesn't sit on the floor.
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let y = (bodyFont.capHeight - height) / 2
        let bounds = NSRect(x: 0, y: y, width: totalWidth, height: height)
        return (image, bounds)
    }
}

public struct AttachmentCapsule: View {
    public let path: String
    public var index: Int? = nil
    public var maxWidth: CGFloat = 168
    public var onRemove: (() -> Void)? = nil
    public var onTapText: (() -> Void)? = nil

    @State private var isHovered = false

    public init(
        path: String,
        index: Int? = nil,
        maxWidth: CGFloat = 168,
        onRemove: (() -> Void)? = nil,
        onTapText: (() -> Void)? = nil
    ) {
        self.path = path
        self.index = index
        self.maxWidth = maxWidth
        self.onRemove = onRemove
        self.onTapText = onTapText
    }

    private var fileName: String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? L10n.t("附件", "Attachment") : name
    }

    private var style: AttachmentCapsuleStyle {
        AttachmentCapsuleStyle.style(for: path)
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let index {
                Text("\(index)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.82))
                    .frame(width: 16, height: 16)
                    .background(style.tint, in: Circle())
            }

            Image(systemName: style.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(style.tint)

            Text(fileName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.94))
                .lineLimit(1)
                .truncationMode(.middle)

            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("移除附件", "Remove attachment"))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: AttachmentCapsuleStyle.capsuleHeight)
        .frame(maxWidth: maxWidth)
        .background(style.bgTint.opacity(isHovered ? 1 : 0.96), in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(style.strokeTint.opacity(isHovered ? 0.9 : 0.7), lineWidth: 1)
        )
        .contentShape(Capsule(style: .continuous))
        .onHover { isHovered = $0 }
        .onTapGesture {
            if let onTapText {
                onTapText()
            } else {
                let url = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: url.path) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        }
        .help(path)
    }
}
