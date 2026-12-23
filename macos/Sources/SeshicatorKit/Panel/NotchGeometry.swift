import AppKit

enum NotchMode: Equatable {
    case collapsed, hover, expanded
}

/// Measurements of the camera housing on the chosen screen, plus the island's size per mode.
struct NotchGeometry: Equatable {
    static let fallbackNotchWidth: CGFloat = 180

    let screenFrame: CGRect
    let notchSize: CGSize
    let hasNotch: Bool

    /// Prefers the built-in display with a notch; otherwise the main screen.
    static func current() -> NotchGeometry? {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens.first else {
            return nil
        }
        return NotchGeometry(screen: screen)
    }

    init(screen: NSScreen) {
        let frame = screen.frame
        let topInset = screen.safeAreaInsets.top
        if topInset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchSize = CGSize(width: frame.width - left.width - right.width, height: topInset)
            hasNotch = true
        } else {
            let menuBarHeight = max(frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            notchSize = CGSize(width: Self.fallbackNotchWidth, height: menuBarHeight)
            hasNotch = false
        }
        screenFrame = frame
    }

    init(screenFrame: CGRect, notchSize: CGSize, hasNotch: Bool) {
        self.screenFrame = screenFrame
        self.notchSize = notchSize
        self.hasNotch = hasNotch
    }

    // MARK: Island sizes

    /// Collapsed: barely wider than the camera housing, one glyph per side.
    var collapsedSize: CGSize { collapsedSize(sideSlots: false) }

    /// `sideSlots` adds a symmetric extra slot on each side (left shows the running subagent count).
    func collapsedSize(sideSlots: Bool) -> CGSize {
        let wing = Layout.compactWingWidth + (sideSlots ? Layout.compactSlotWidth : 0)
        return CGSize(width: notchSize.width + 2 * wing, height: notchSize.height + Layout.collapsedDrop)
    }

    /// Hover/expanded top row: wide enough for the activity line and usage gauges.
    var wideRowWidth: CGFloat { notchSize.width + 2 * Layout.wingWidth }

    /// `contentHeight` is the measured height of the hover/expanded detail below the top row;
    /// it is clamped to the mode's maximum, which falls back when nothing was measured yet.
    func shapeSize(for mode: NotchMode, visible: Bool, contentHeight: CGFloat? = nil, sideSlots: Bool = false) -> CGSize {
        guard visible else { return notchSize }
        switch mode {
        case .collapsed:
            return collapsedSize(sideSlots: sideSlots)
        case .hover:
            let extra = min(contentHeight ?? Layout.hoverExtraHeight, Layout.hoverMaxHeight)
            return CGSize(width: wideRowWidth + Layout.hoverExtraWidth, height: notchSize.height + extra)
        case .expanded:
            let extra = min(contentHeight ?? Layout.expandedExtraHeight, Layout.expandedExtraHeight)
            return CGSize(width: max(Layout.expandedWidth, wideRowWidth), height: notchSize.height + extra)
        }
    }

    /// The panel is sized once for the largest state, plus room for the glow to spill out.
    var panelFrame: CGRect {
        let largest = shapeSize(for: .expanded, visible: true)
        let width = largest.width + 2 * Layout.glowMargin
        let height = largest.height + Layout.glowMargin
        return CGRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height, width: width, height: height)
    }

    /// Where the island currently is, in screen coordinates (for hover hit-testing).
    func shapeRect(for mode: NotchMode, visible: Bool, contentHeight: CGFloat? = nil, sideSlots: Bool = false) -> CGRect {
        let size = shapeSize(for: mode, visible: visible, contentHeight: contentHeight, sideSlots: sideSlots)
        return CGRect(x: screenFrame.midX - size.width / 2, y: screenFrame.maxY - size.height, width: size.width, height: size.height)
    }
}

enum Layout {
    // Collapsed island: each side shows one glyph with `compactGlyphInset` of black on both sides.
    static let compactGlyphSize: CGFloat = 12
    static let compactGlyphInset: CGFloat = 8
    /// The camera housing reaches a few points below the menu-bar safe area; the collapsed
    /// island drops this far past it so its bottom edge clears the hardware notch.
    static let collapsedDrop: CGFloat = 1
    /// Includes the ear flare; the visible strip beside the camera is this minus `earRadius`.
    static var compactWingWidth: CGFloat { earRadius + compactGlyphSize + 2 * compactGlyphInset }
    /// Extra outer slot per side while subagents run: one more glyph plus its inset.
    static var compactSlotWidth: CGFloat { compactGlyphSize + compactGlyphInset }

    /// Hover/expanded top row: distance from the island's side edge to the first/last item.
    static let wingEdgeInset: CGFloat = 14
    /// Gap between the wing content and the camera cutout.
    static let wingNotchGap: CGFloat = 8
    static let wingWidth: CGFloat = 165
    static let hoverExtraWidth: CGFloat = 40
    static let hoverExtraHeight: CGFloat = 140
    static let hoverMaxHeight: CGFloat = 200
    static let expandedWidth: CGFloat = 640
    /// Upper bound for the expanded detail (focus card, three session cards, usage meters).
    static let expandedExtraHeight: CGFloat = 720
    static let glowMargin: CGFloat = 28
    static let earRadius: CGFloat = 8
    static let contentInset: CGFloat = 16

    static func bottomRadius(for mode: NotchMode) -> CGFloat {
        switch mode {
        case .collapsed: return 12
        case .hover: return 22
        case .expanded: return 28
        }
    }
}
