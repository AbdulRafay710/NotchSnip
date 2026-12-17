import AppKit

/// Asks the user what to keep. Tests use a pretend one that answers by itself.
@MainActor
protocol SelectionChooser: AnyObject {
    /// Nil when the user cancels.
    func choose(_ mode: CaptureMode, from desktop: FrozenDesktop) async -> CaptureSelection?
    /// Another capture shortcut was pressed while choosing.
    func change(to mode: CaptureMode)
    func cancel()
}

/// Covers each screen with its frozen picture, and lets the user drag an area or click a window on it.
@MainActor
final class SelectionOverlay: SelectionChooser {
    private var state: SelectionState?
    private var windows: [SelectionWindow] = []
    private var answer: CheckedContinuation<CaptureSelection?, Never>?

    func choose(_ mode: CaptureMode, from desktop: FrozenDesktop) async -> CaptureSelection? {
        cancel()
        state = SelectionState(desktop: desktop, mode: mode, pointer: NSEvent.mouseLocation)
        windows = desktop.screens.map { SelectionWindow(screen: $0, overlay: self) }
        redraw()
        windows.forEach { $0.orderFrontRegardless() }
        let underPointer = windows.first { $0.frame.contains(NSEvent.mouseLocation) } ?? windows.first
        underPointer?.makeKey()  // Esc and Space need the keyboard.
        NSCursor.crosshair.set()
        return await withCheckedContinuation { answer = $0 }
    }

    func change(to mode: CaptureMode) {
        guard let state else { return }
        if mode == .screen { return finish(.screen(at: state.pointer)) }
        self.state?.change(to: mode)
        redraw()
    }

    func cancel() { finish(nil) }

    private func finish(_ selection: CaptureSelection?) {
        guard state != nil else { return }
        windows.forEach { $0.orderOut(nil) }
        windows = []
        state = nil
        answer?.resume(returning: selection)
        answer = nil
        NSCursor.arrow.set()
    }

    private func redraw() {
        guard let state else { return }
        windows.forEach { $0.selectionView.show(state) }
    }

    // MARK: Mouse and keyboard

    func moved(to point: CGPoint) { state?.move(to: point); redraw() }
    func pressed(at point: CGPoint) { state?.press(at: point); redraw() }
    func dragged(to point: CGPoint) { state?.drag(to: point); redraw() }
    func released(at point: CGPoint) {
        if let selection = state?.release(at: point) { finish(selection) } else { redraw() }
    }

    func keyPressed(_ event: NSEvent) {
        let escape: UInt16 = 53, space: UInt16 = 49
        if event.keyCode == escape {
            cancel()
        } else if event.keyCode == space, !event.isARepeat, let mode = state?.mode {
            change(to: mode == .area ? .window : .area)
        }
    }
}

private final class SelectionWindow: NSPanel {
    let selectionView: SelectionView
    private unowned let overlay: SelectionOverlay

    init(screen: FrozenScreen, overlay: SelectionOverlay) {
        self.overlay = overlay
        selectionView = SelectionView(screen: screen, overlay: overlay)
        super.init(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver  // Above open menus.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        contentView = selectionView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func keyDown(with event: NSEvent) { overlay.keyPressed(event) }
    override func cancelOperation(_ sender: Any?) { overlay.cancel() }
}

/// The frozen picture with a light dim, a thin line round the selection, and its size beside the pointer.
final class SelectionView: NSView {
    private let screen: FrozenScreen
    private weak var overlay: SelectionOverlay?
    private let dim = CAShapeLayer()
    private let line = CAShapeLayer()
    private let sizeLabel = PillLabel(fontSize: 11, inset: CGSize(width: 8, height: 3), radius: 7)
    private let hint = PillLabel(fontSize: 12, inset: CGSize(width: 15, height: 7), radius: 15)

    init(screen: FrozenScreen, overlay: SelectionOverlay?) {
        self.screen = screen
        self.overlay = overlay
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        layer?.contents = screen.image
        dim.fillColor = NSColor.black.withAlphaComponent(0.28).cgColor
        dim.fillRule = .evenOdd
        line.fillColor = nil
        line.strokeColor = NSColor.white.cgColor
        line.lineWidth = 1
        [dim, line].forEach { layer?.addSublayer($0) }
        [sizeLabel, hint].forEach(addSubview)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func show(_ state: SelectionState) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let local = { (rect: CGRect) in rect.offsetBy(dx: -self.screen.frame.minX, dy: -self.screen.frame.minY) }
        let highlight = state.highlight.map(local).flatMap { $0.intersects(bounds) ? $0 : nil }
        let radius: CGFloat = state.mode == .window ? 10 : 0
        let shape = highlight.map {
            CGPath(
                roundedRect: $0, cornerWidth: min(radius, $0.width / 2), cornerHeight: min(radius, $0.height / 2),
                transform: nil)
        }
        let covered = CGMutablePath()
        covered.addRect(bounds)
        if let shape { covered.addPath(shape) }
        dim.path = covered
        line.path = shape

        let hasPointer = state.desktop.screen(at: state.pointer)?.frame == screen.frame
        let pointer = CGPoint(x: state.pointer.x - screen.frame.minX, y: state.pointer.y - screen.frame.minY)
        sizeLabel.isHidden = !hasPointer || state.highlight == nil
        if let size = state.highlight?.size {
            sizeLabel.text = "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
            let box = sizeLabel.frame.size
            sizeLabel.setFrameOrigin(CGPoint(
                x: min(pointer.x + 14, bounds.maxX - box.width - 4), y: max(pointer.y - 16 - box.height, 4)))
        }
        hint.isHidden = !hasPointer || state.area != nil
        hint.text = state.mode == .window
            ? "Click a window or menu · Space for area · Esc to cancel"
            : "Drag to select · Space for window · Esc to cancel"
        hint.setFrameOrigin(CGPoint(x: (bounds.width - hint.frame.width) / 2, y: 40))
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { moved() }
    override func mouseMoved(with event: NSEvent) { moved() }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        overlay?.pressed(at: NSEvent.mouseLocation)
    }
    override func mouseDragged(with event: NSEvent) { overlay?.dragged(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { overlay?.released(at: NSEvent.mouseLocation) }

    private func moved() {
        NSCursor.crosshair.set()
        overlay?.moved(to: NSEvent.mouseLocation)
    }
}

/// Small white text on a dark rounded background. It never gets in the way of the mouse.
private final class PillLabel: NSView {
    private let label = NSTextField(labelWithString: "")
    private let inset: CGSize

    init(fontSize: CGFloat, inset: CGSize, radius: CGFloat) {
        self.inset = inset
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.09, alpha: 0.88).cgColor
        layer?.cornerRadius = radius
        label.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        label.textColor = .white
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    var text: String {
        get { label.stringValue }
        set {
            guard newValue != label.stringValue else { return }
            label.stringValue = newValue
            label.sizeToFit()
            label.setFrameOrigin(CGPoint(x: inset.width, y: inset.height))
            setFrameSize(CGSize(
                width: label.frame.width + inset.width * 2, height: label.frame.height + inset.height * 2))
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
