import AppKit

public final class NotchWindow: NSPanel, NSDraggingDestination {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.isOpaque = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.backgroundColor = .clear
        self.isMovable = false
        self.hasShadow = false
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.level = .mainMenu + 3
        self.appearance = NSAppearance(named: .darkAqua)

        self.collectionBehavior = [
            .fullScreenAuxiliary,
            .stationary,
            .canJoinAllSpaces,
            .ignoresCycle
        ]

        self.registerForDraggedTypes([
            .fileURL,
            NSPasteboard.PasteboardType("public.file-url"),
            NSPasteboard.PasteboardType("NSFilenamesPboardType"),
            NSPasteboard.PasteboardType("com.apple.finder.node"),
            NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url"),
            NSPasteboard.PasteboardType("Apple URL pasteboard type")
        ])
    }

    /// 避免 AppKit 在屏幕参数改变或唤醒时，默认将窗口限制在 visibleFrame（避开菜单栏/刘海）内导致下移
    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        return frameRect
    }

    public override var canBecomeKey: Bool {
        return true
    }

    public override var canBecomeMain: Bool {
        return false
    }

    public override func mouseDown(with event: NSEvent) {
        makeKey()
        super.mouseDown(with: event)
    }

    // MARK: - Dragging Destination Forwarding
    public func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        contentView?.draggingEntered(sender) ?? []
    }

    public func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        contentView?.draggingUpdated(sender) ?? []
    }

    public func draggingExited(_ sender: NSDraggingInfo?) {
        contentView?.draggingExited(sender)
    }

    public func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        contentView?.prepareForDragOperation(sender) ?? false
    }

    public func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        contentView?.performDragOperation(sender) ?? false
    }
}

extension NSScreen {
    /// 寻找刘海窗口应该依附的屏幕：
    /// 1. 优先选择具备物理刘海的 MacBook 内置屏幕（safeAreaInsets.top > 0）
    /// 2. 其次选择主屏幕（screens[0]，即菜单栏与原点所在的屏幕）
    /// 3. 最后回退到 NSScreen.main
    public static var notchScreen: NSScreen? {
        if let notchScreen = NSScreen.screens.first(where: {
            $0.safeAreaInsets.top > 0 || ($0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil)
        }) {
            return notchScreen
        }
        if let primaryScreen = NSScreen.screens.first {
            return primaryScreen
        }
        return NSScreen.main
    }
}

/// Single source of truth for physical notch / pill cutout & collapsed island dimensions.
public struct NotchScreenMetrics: Equatable {
    public static let defaultClosedWidth: CGFloat = 210
    public static let defaultClosedHeight: CGFloat = 32
    /// Symmetric ear width on each side of the physical cutout (includes 6pt top corner curve + inner padding + content).
    public static let physicalNotchEarWidth: CGFloat = 76

    public let hasPhysicalNotch: Bool
    public let physicalNotchWidth: CGFloat
    public let closedWidth: CGFloat
    public let closedHeight: CGFloat
    public let cutoutCenterOffset: CGFloat

    public init(screen: NSScreen?) {
        let menuBarHeight: CGFloat
        if let screen = screen {
            menuBarHeight = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        } else {
            menuBarHeight = 0
        }
        self.init(
            screenFrame: screen?.frame ?? .zero,
            safeAreaTop: screen?.safeAreaInsets.top ?? 0,
            menuBarHeight: menuBarHeight,
            auxiliaryTopLeftArea: screen?.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: screen?.auxiliaryTopRightArea
        )
    }

    public init(
        screenWidth: CGFloat,
        safeAreaTop: CGFloat,
        menuBarHeight: CGFloat = 0,
        auxiliaryTopLeftArea: CGRect?,
        auxiliaryTopRightArea: CGRect?
    ) {
        self.init(
            screenFrame: CGRect(x: 0, y: 0, width: screenWidth, height: 1000),
            safeAreaTop: safeAreaTop,
            menuBarHeight: menuBarHeight,
            auxiliaryTopLeftArea: auxiliaryTopLeftArea,
            auxiliaryTopRightArea: auxiliaryTopRightArea
        )
    }

    public init(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        menuBarHeight: CGFloat = 0,
        auxiliaryTopLeftArea: CGRect?,
        auxiliaryTopRightArea: CGRect?
    ) {
        let hasAuxAreas = auxiliaryTopLeftArea != nil && auxiliaryTopRightArea != nil
        let hasNotch = safeAreaTop > 0 || hasAuxAreas
        self.hasPhysicalNotch = hasNotch

        if hasNotch {
            let notchWidth: CGFloat
            let centerOffset: CGFloat
            if let tl = auxiliaryTopLeftArea, let tr = auxiliaryTopRightArea {
                // Measure exact horizontal cutout span (works for both traditional notch and centered pill cutout)
                let gap = tr.minX - tl.maxX
                let rawWidth = gap > 0 ? gap : (screenFrame.width - tl.width - tr.width)
                notchWidth = max(0, rawWidth + 8)
                let cutoutMidX = (tl.maxX + tr.minX) / 2
                centerOffset = screenFrame.width > 0 ? (cutoutMidX - screenFrame.midX) : 0
            } else {
                notchWidth = 180
                centerOffset = 0
            }
            self.physicalNotchWidth = notchWidth
            self.closedWidth = notchWidth + Self.physicalNotchEarWidth * 2
            self.cutoutCenterOffset = centerOffset
            // Use the tallest top cutout/safe-area band so the black notch wraps around both traditional notches and pills
            self.closedHeight = max(
                Self.defaultClosedHeight,
                safeAreaTop,
                auxiliaryTopLeftArea?.height ?? 0,
                auxiliaryTopRightArea?.height ?? 0
            )
        } else {
            self.physicalNotchWidth = 0
            self.closedWidth = Self.defaultClosedWidth
            self.cutoutCenterOffset = 0
            // On non-notched displays / external monitors, match the actual menu bar height when visible (>= 22pt)
            self.closedHeight = menuBarHeight >= 22 ? menuBarHeight : Self.defaultClosedHeight
        }
    }
}

