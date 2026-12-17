import AppKit

/// A surface that can be drawn on: a whole screen, or the picture in the View window.
/// It shows the ink and the newest shape's handles, and passes the mouse on to `DrawModel`.
class InkView: NSView {
    let screen: DrawScreen
    let model: DrawModel

    /// Holds everything drawn, in the model's points. It's scaled when the view is smaller than what's drawn on.
    let paper = CALayer()
    private let ink = CALayer()
    private let live = CALayer()
    /// The newest shape's frame, white over a dark line so it shows on any background, and its handles.
    private let frameShade = CAShapeLayer()
    private let frameLine = CAShapeLayer()
    private let handles = CAShapeLayer()

    /// What `ink` shows now, so it's only drawn again when something changed.
    private var shown: (page: DrawPage, strokes: [UUID]) = (DrawPage(screen: 0), [])
    private var picture: CGImage?
    private(set) var isPressed = false
    /// Draw and hold: where the pointer stopped, and the wait before the stroke is tidied.
    private var stillPoint = CGPoint.zero
    private var holdTimer: Timer?
    private var cursor: (look: DrawCursor, cursor: NSCursor)?
    private var tookKeyboardAt: TimeInterval = 0
    private var pointerClock: CADisplayLink?
    private var lastPlace: CGPoint?

    private static let holdTime: TimeInterval = 0.55

    init(screen: DrawScreen, model: DrawModel) {
        self.screen = screen
        self.model = model
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        paper.anchorPoint = .zero
        paper.bounds = CGRect(origin: .zero, size: screen.frame.size)
        ink.frame = paper.bounds
        for layer in [ink, live] { layer.contentsScale = screen.scale }
        frameShade.strokeColor = NSColor.black.withAlphaComponent(0.35).cgColor
        frameLine.strokeColor = NSColor.white.cgColor
        handles.fillColor = NSColor.white.cgColor
        handles.strokeColor = NSColor.black.withAlphaComponent(0.45).cgColor
        for line in [frameShade, frameLine] { line.fillColor = nil }
        for line in [frameShade, frameLine, handles] { line.contentsScale = screen.scale }
        [ink, live, frameShade, frameLine, handles].forEach(paper.addSublayer)
        layer?.addSublayer(paper)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    /// Counts down from the top left, as the strokes do.
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 1 over a real screen, less when a large picture is shown smaller, and more when it's zoomed in.
    var zoom: CGFloat { screen.frame.width > 0 ? bounds.width / screen.frame.width : 1 }
    /// Keeps thin lines sharp when zoomed in.
    var sharpness: CGFloat { screen.scale * max(1, zoom) }

    /// Where the mouse is, in the model's points.
    func spot(of event: NSEvent) -> CGPoint { spot(at: convert(event.locationInWindow, from: nil)) }
    func spot(at point: CGPoint) -> CGPoint { CGPoint(x: point.x / zoom, y: point.y / zoom) }

    // MARK: Showing

    func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        paper.setAffineTransform(CGAffineTransform(scaleX: zoom, y: zoom))
        model.zoom = zoom
        let page = model.page(on: screen.id)
        ink.isHidden = model.isHidden
        // The shape with handles still changes, so it's drawn apart from the finished ink.
        let selected = model.selected.flatMap { $0.page == page ? $0 : nil }
        var finished = model.drawings.strokes(on: page)
        if selected != nil { finished.removeLast() }
        showInk(finished, on: page)
        if let stroke = model.live.flatMap({ $0.page == page ? $0.stroke : nil }) ?? selected?.stroke {
            let area = InkRenderer.area(of: stroke).intersection(paper.bounds)
            live.contents = InkRenderer.picture(of: [stroke], on: page.surface, area: area, scale: screen.scale)
            live.frame = area
        } else {
            live.contents = nil
        }
        showHandles(of: selected?.shape)
    }

    /// The same size on the screen, however small the picture is shown.
    private func showHandles(of shape: DrawnShape?) {
        let frame = shape.flatMap { $0.kind.isLine ? nil : CGPath(rect: $0.frame, transform: nil) }
        for line in [frameShade, frameLine, handles] { line.contentsScale = sharpness }
        frameShade.path = frame
        frameLine.path = frame
        frameShade.lineWidth = 2.6 / zoom
        frameLine.lineWidth = 1.1 / zoom
        handles.lineWidth = 1.2 / zoom
        let dots = CGMutablePath(), radius = 5.5 / zoom
        for point in shape?.handles ?? [] {
            dots.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
        }
        handles.path = dots
    }

    private func showInk(_ strokes: [Stroke], on page: DrawPage) {
        let ids = strokes.map(\.version), area = paper.bounds
        guard page != shown.page || ids != shown.strokes else { return }
        if strokes.isEmpty {
            picture = nil
        } else if let newest = strokes.last, page == shown.page, Array(ids.dropLast()) == shown.strokes {
            picture = InkRenderer.add([newest], to: picture, on: page.surface, area: area, scale: screen.scale)
        } else {
            picture = InkRenderer.picture(of: strokes, on: page.surface, area: area, scale: screen.scale)
        }
        ink.contents = picture
        shown = (page, ids)
    }

    // MARK: Pointer

    override func mouseEntered(with event: NSEvent) { showPointer() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
    /// macOS would set its arrow here.
    override func cursorUpdate(with event: NSEvent) { showPointer() }

    /// macOS can report mouse movements over a clear window almost half a second late. So while drawing,
    /// this asks where the pointer is on every frame instead of waiting to be told.
    func followPointer(_ follows: Bool) {
        lastPlace = nil  // What's under a still pointer may have changed too.
        guard follows != (pointerClock != nil) else { return }
        pointerClock?.invalidate()
        pointerClock = follows ? displayLink(target: self, selector: #selector(checkPointer)) : nil
        pointerClock?.add(to: .main, forMode: .common)
    }

    @objc private func checkPointer() {
        let place = NSEvent.mouseLocation
        guard !isPressed, place != lastPlace, window?.frame.contains(place) == true else { return }
        lastPlace = place
        showPointer()
        pointerMoved()
    }

    func pointerMoved() {}

    func tookKeyboard() {
        tookKeyboardAt = CACurrentMediaTime()
        // Too early for macOS to accept a pointer, and the mouse may not move again to ask for one.
        Task { [weak self] in
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(25))
                self?.showPointer()
            }
        }
    }

    /// macOS only shows an app's own pointer if the window under it has the keyboard.
    func claimKeyboard() {}

    private func showPointer() {
        guard model.mode == .drawing, let window,
            // The toolbar and the selection screen can be on top, with pointers of their own.
            NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
        else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.intersection(bounds).contains(point), let look = pointer(at: point) else { return }
        claimKeyboard()
        // macOS turns down pointers until it knows about the keyboard. The app thinks they worked, and skips
        // setting the same one again. A copy counts as another one.
        let isEarly = CACurrentMediaTime() - tookKeyboardAt < 0.5
        (isEarly ? NSCursor(image: look.image, hotSpot: look.hotSpot) : look).set()
    }

    /// The look at `point` in this view. Nil leaves it to whatever lies on top there.
    func pointer(at point: CGPoint) -> NSCursor? {
        guard model.tool == .shapes else { return toolCursor }
        return switch model.shapeSpot(at: spot(at: point), on: screen.id) {
        case .handle(let direction): .resizeShape(direction)
        case .inside: .moveShape
        case nil: .crosshair
        }
    }

    private var toolCursor: NSCursor {
        let look = DrawCursor(model: model, surface: model.page(on: screen.id).surface, zoom: zoom)
        if let cursor, cursor.look == look { return cursor.cursor }
        let new = look.make()
        cursor = (look, new)
        return new
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        let point = spot(of: event)
        model.press(at: point, on: screen.id, time: event.timestamp)
        waitForHold(at: point)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isPressed else { return }
        let point = spot(of: event)
        model.drag(to: point, on: screen.id, time: event.timestamp, even: event.modifierFlags.contains(.shift))
        // A hand is never perfectly still, so small movements don't count.
        if distance(from: stillPoint, to: point) * zoom > 4 { waitForHold(at: point) }
    }

    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        holdTimer?.invalidate()
        model.release()
        showPointer()  // A new shape has handles under it now.
    }

    private func waitForHold(at point: CGPoint) {
        stillPoint = point
        holdTimer?.invalidate()
        guard model.tool.isPen else { return }
        let timer = Timer(timeInterval: Self.holdTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.holdStill() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }
}

extension NSCursor {
    /// Four arrows, for moving a shape. macOS has no such pointer for apps, so this draws Apple's symbol
    /// in black with a white edge, like the Mac's other pointers.
    @MainActor static let moveShape: NSCursor = {
        let name = "arrow.up.and.down.and.arrow.left.and.right"
        func symbol(_ colour: NSColor) -> NSImage? {
            let look = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [colour]))
            return NSImage(systemSymbolName: name, accessibilityDescription: "Move")?.withSymbolConfiguration(look)
        }
        guard let white = symbol(.white), let black = symbol(.black) else { return .openHand }
        let edge: CGFloat = 1.5
        let size = CGSize(width: black.size.width + edge * 2, height: black.size.height + edge * 2)
        let picture = NSImage(size: size, flipped: false) { _ in
            for step in 0..<16 {
                let angle = CGFloat(step) * .pi / 8
                white.draw(at: CGPoint(x: edge + edge * cos(angle), y: edge + edge * sin(angle)),
                    from: .zero, operation: .sourceOver, fraction: 1)
            }
            black.draw(at: CGPoint(x: edge, y: edge), from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        return NSCursor(image: picture, hotSpot: CGPoint(x: size.width / 2, y: size.height / 2))
    }()

    static func resizeShape(_ direction: PullDirection) -> NSCursor {
        let position: FrameResizePosition = switch direction {
        case .sideways: .right
        case .upright: .top
        case .falling: .bottomRight
        case .rising: .topRight
        }
        return .frameResize(position: position, directions: .all)
    }
}

/// The pointer: a dot as large as the ink it will leave, or a ring for the eraser.
private struct DrawCursor: Equatable {
    let tool: DrawTool
    let colour: InkColour
    let width: CGFloat

    @MainActor init(model: DrawModel, surface: DrawSurface, zoom: CGFloat) {
        tool = model.tool
        colour = model.colour.visible(on: surface)
        width = tool == .laser ? 9 : max(6, model.width * zoom)
    }

    func make() -> NSCursor {
        let width = width, side = width + 6, colour = colour.nsColor
        let isEraser = tool == .eraser, isSeeThrough = tool == .highlighter
        let picture = NSImage(size: CGSize(width: side, height: side), flipped: false) { _ in
            let dot = NSBezierPath(ovalIn: CGRect(x: 3, y: 3, width: width, height: width))
            (isEraser ? NSColor.white.withAlphaComponent(0.35) : colour.withAlphaComponent(isSeeThrough ? 0.5 : 1)).setFill()
            dot.fill()
            NSColor.black.withAlphaComponent(0.45).setStroke()
            dot.lineWidth = 3
            dot.stroke()
            NSColor.white.setStroke()
            dot.lineWidth = 1.25
            dot.stroke()
            return true
        }
        return NSCursor(image: picture, hotSpot: CGPoint(x: side / 2, y: side / 2))
    }
}
