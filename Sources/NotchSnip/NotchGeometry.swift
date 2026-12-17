import CoreGraphics

/// Where the notch and the panel are, in AppKit screen coordinates (origin at the bottom left).
struct NotchGeometry: Equatable {
    static let openWidth: CGFloat = 560
    /// How far the notch grows to the right while the user draws.
    static let drawTabWidth: CGFloat = 50
    static let previewSize = CGSize(width: 440, height: 144)
    static let welcomeWidth: CGFloat = 440
    /// How far the notch grows to the right for the countdown, and the room for the line around it.
    static let countdownWidth: CGFloat = 44
    static let countdownMargin: CGFloat = 3
    static let fallbackNotchSize = CGSize(width: 185, height: 32)

    /// How far the notch outline reaches past the cutout, where there are no pixels to draw on.
    static let outlineMargin: CGFloat = 1.5

    let notch: CGRect
    let hasNotch: Bool

    /// `leftArea` and `rightArea` are the parts of the menu bar on each side of the notch.
    /// Screens without a notch have neither, so they get a notch-sized area at the top centre.
    init(screen: CGRect, leftArea: CGRect?, rightArea: CGRect?) {
        if let leftArea, let rightArea, rightArea.minX > leftArea.maxX {
            hasNotch = true
            notch = CGRect(
                x: leftArea.maxX,
                y: leftArea.minY,
                width: rightArea.minX - leftArea.maxX,
                height: screen.maxY - leftArea.minY
            )
        } else {
            hasNotch = false
            let size = Self.fallbackNotchSize
            notch = CGRect(
                x: screen.midX - size.width / 2,
                y: screen.maxY - size.height,
                width: size.width,
                height: size.height
            )
        }
    }

    /// Tabs have different heights. The window matches the open tab, so it never covers more than you can see.
    func openSize(for state: PanelState, layout: ClipboardLayout) -> CGSize {
        let height: CGFloat = switch state.tab {
        case .capture: 240
        case .draw: notch.height + (state.showsOptions ? 139 : 99)
        case .settings: 250
        case .clipboard: layout.panelHeight
        }
        return CGSize(width: Self.openWidth, height: height)
    }

    /// The same for every page, so the panel stays still while they slide.
    var welcomeSize: CGSize { CGSize(width: Self.welcomeWidth, height: notch.height + 200) }

    /// The window keeps its open size while the panel is hidden. Only the shape inside it shrinks.
    func windowFrame(for state: PanelState, layout: ClipboardLayout) -> CGRect {
        rect(of: state.isOpen ? visibleSize(for: state, layout: layout) : openSize(for: state, layout: layout))
    }

    var countdownFrame: CGRect {
        let margin = Self.countdownMargin
        return CGRect(
            x: notch.minX - margin, y: notch.minY - margin,
            width: notch.width + Self.countdownWidth + margin * 2, height: notch.height + margin)
    }

    var outlineSize: CGSize {
        CGSize(width: notch.width + Self.outlineMargin * 2, height: notch.height + Self.outlineMargin)
    }

    func visibleSize(for state: PanelState, layout: ClipboardLayout) -> CGSize {
        if state.showsPreview { return Self.previewSize }
        if state.welcome != nil { return welcomeSize }
        if state.isExpanded { return openSize(for: state, layout: layout) }
        if state.isCollapsed {
            return CGSize(width: notch.width + Self.drawTabWidth, height: notch.height)
        }
        return notch.size
    }

    /// The area that counts as hovering. It reaches past the top of the screen because
    /// the pointer can sit exactly on the edge, which `CGRect.contains` leaves out.
    func hoverRect(for state: PanelState, layout: ClipboardLayout) -> CGRect {
        var rect = rect(of: visibleSize(for: state, layout: layout))
        rect.origin.x += offset(for: state)
        rect.size.height += 10
        return rect
    }

    /// The tab beside the notch only grows to the right, so its middle isn't the notch's.
    func offset(for state: PanelState) -> CGFloat { state.isCollapsed ? Self.drawTabWidth / 2 : 0 }

    private func rect(of size: CGSize) -> CGRect {
        CGRect(
            x: notch.midX - size.width / 2,
            y: notch.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
