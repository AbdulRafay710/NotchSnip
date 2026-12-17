import AppKit
import SwiftUI

/// The clear windows that are drawn on, one over each screen.
@MainActor
final class DrawCanvases {
    var onStrokeBegan: () -> Void = {}
    var onEscape: () -> Void = {}
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onPointerMoved: () -> Void = {}

    private let model: DrawModel
    private var windows: [CanvasWindow] = []

    init(model: DrawModel) { self.model = model }

    /// So screenshots can include the drawings. NotchSnip's other windows are left out of them.
    var windowNumbers: [CGWindowID] { windows.map { CGWindowID($0.windowNumber) } }
    var hasKeyboard: Bool { windows.contains(where: \.isKeyWindow) }

    /// Before the pointer gets there, so it has the right look at once. Returns whether a screen was under it.
    func takeKeyboard(at point: CGPoint) -> Bool {
        guard let window = windows.first(where: { $0.frame.contains(point) }) else { return false }
        window.makeKey()
        return true
    }

    var hasMenu: Bool { windows.contains { $0.canvas.hasMenu } }

    func show() {
        guard windows.isEmpty else { return }
        windows = model.screens.map { CanvasWindow(screen: $0, model: model, canvases: self) }
        refresh()
        windows.forEach { $0.orderFrontRegardless() }
    }

    func hide() {
        for window in windows {
            window.canvas.followPointer(false)
            window.orderOut(nil)
        }
        windows = []
    }

    func refresh() {
        for window in windows {
            window.ignoresMouseEvents = model.mode != .drawing
            if model.mode != .drawing { window.canvas.closeMenu() }
            window.canvas.refresh()
            window.canvas.followPointer(model.mode == .drawing)
        }
    }

    func closeMenu() { windows.forEach { $0.canvas.closeMenu() } }

    /// Removes what shouldn't be in a screenshot. Only the drawings should.
    func tidyForScreenshot() {
        closeMenu()
        model.letGo()
        windows.forEach { $0.canvas.endLaser() }
    }
}

/// macOS only shows an app's own pointer if the window under it has the keyboard, so this takes it while drawing.
final class CanvasWindow: NotchPanel {
    let canvas: CanvasView

    init(screen: DrawScreen, model: DrawModel, canvases: DrawCanvases) {
        canvas = CanvasView(screen: screen, model: model, canvases: canvases)
        super.init(frame: screen.frame)
        // Above the menu bar, so a board covers it, and below the notch panel.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        onEscape = canvases.onEscape
        onKey = canvases.onKey
        contentView = canvas
        setFrame(screen.frame, display: false)
    }

    // In Mouse mode macOS would hand it the keyboard the panel gives up, instead of the user's app.
    override var canBecomeKey: Bool { canvas.model.mode == .drawing }

    override func becomeKey() {
        super.becomeKey()
        canvas.tookKeyboard()
    }
}

/// One screen's drawings, with the laser and the right-click menu on top.
final class CanvasView: InkView {
    private weak var canvases: DrawCanvases?
    private let glow = CAShapeLayer()
    private let core = CAShapeLayer()
    private var trail: [(point: CGPoint, time: TimeInterval, starts: Bool)] = []
    private var laserClock: CADisplayLink?
    private var toolMenu: NSView?

    private static let laserTime: TimeInterval = 0.9

    init(screen: DrawScreen, model: DrawModel, canvases: DrawCanvases?) {
        self.canvases = canvases
        super.init(screen: screen, model: model)
        for line in [glow, core] {
            line.fillColor = nil
            line.lineCap = .round
            line.lineJoin = .round
            layer?.addSublayer(line)
        }
        glow.lineWidth = 5
        glow.shadowOpacity = 0.9
        glow.shadowRadius = 7
        glow.shadowOffset = .zero
        core.lineWidth = 1.8
        core.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
    }

    required init?(coder: NSCoder) { nil }

    override func refresh() {
        super.refresh()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.backgroundColor = model.page(on: screen.id).surface.background?.cgColor
        CATransaction.commit()
        fitMenu()
    }

    // MARK: Mouse

    override func pointerMoved() { canvases?.onPointerMoved() }

    override func claimKeyboard() {
        // Typing in the Mac's colour picker shouldn't end because the pointer left it.
        if let window, !window.isKeyWindow, !(NSApp.keyWindow is NSColorPanel) { window.makeKey() }
    }

    override func pointer(at point: CGPoint) -> NSCursor? {
        toolMenu?.frame.contains(point) == true ? .arrow : super.pointer(at: point)
    }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return rightMouseDown(with: event) }
        closeMenu()
        canvases?.onStrokeBegan()
        super.mouseDown(with: event)
        if model.tool == .laser { shine(at: spot(of: event), starts: true) }
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        if isPressed, model.tool == .laser { shine(at: spot(of: event), starts: false) }
    }

    // MARK: Right-click menu

    var hasMenu: Bool { toolMenu != nil }

    override func rightMouseDown(with event: NSEvent) {
        guard !isPressed else { return }
        closeMenu()
        let menu = MenuView(rootView: DrawMenu(model: model))
        let point = convert(event.locationInWindow, from: nil)
        place(menu, at: CGPoint(x: point.x - 12, y: point.y + 12))
        addSubview(menu)
        toolMenu = menu
        NSCursor.arrow.set()
    }

    private func place(_ menu: NSView, at corner: CGPoint) {
        let size = menu.fittingSize, margin: CGFloat = 8
        menu.frame = CGRect(
            x: min(max(margin, corner.x), bounds.maxX - size.width - margin),
            y: min(max(margin, corner.y), bounds.maxY - size.height - margin),
            width: size.width, height: size.height)
    }

    /// Shapes need another row in the menu. It only knows its new size once SwiftUI has caught up.
    private func fitMenu() {
        guard toolMenu != nil else { return }
        Task { [weak self] in
            guard let self, let toolMenu else { return }
            place(toolMenu, at: toolMenu.frame.origin)
        }
    }

    func closeMenu() {
        toolMenu?.removeFromSuperview()
        toolMenu = nil
    }

    // MARK: Laser

    private func shine(at point: CGPoint, starts: Bool) {
        trail.append((point, CACurrentMediaTime(), starts))
        glow.strokeColor = model.colour.visible(on: model.page(on: screen.id).surface).nsColor.cgColor
        glow.shadowColor = glow.strokeColor
        if laserClock == nil {
            laserClock = displayLink(target: self, selector: #selector(drawLaser))
            laserClock?.add(to: .main, forMode: .common)
        }
        drawLaser()
    }

    /// Runs on every frame while there's a trail. Its oldest end shrinks away.
    @objc private func drawLaser() {
        let oldest = CACurrentMediaTime() - Self.laserTime
        trail.removeAll { $0.time < oldest }
        let path = CGMutablePath()
        for (index, dot) in trail.enumerated() {
            if index == 0 || dot.starts {
                path.move(to: dot.point)
                path.addLine(to: dot.point)  // A click on its own shows a dot.
            } else {
                path.addLine(to: dot.point)
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.path = path
        core.path = path
        CATransaction.commit()
        if trail.isEmpty { endLaser() }
    }

    func endLaser() {
        laserClock?.invalidate()
        laserClock = nil
        trail = []
        glow.path = nil
        core.path = nil
    }
}

/// The canvas never has the keyboard, so every click in its menu counts as a first click.
private final class MenuView: NSHostingView<DrawMenu> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension DrawSurface {
    var background: NSColor? {
        switch self {
        case .screen: nil
        case .whiteboard: NSColor(white: 0.985, alpha: 1)
        case .blackboard: NSColor(srgbRed: 0.114, green: 0.122, blue: 0.118, alpha: 1)
        }
    }
}

