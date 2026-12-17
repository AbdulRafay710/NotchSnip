import AppKit

/// The picture in the View window, with a crop box over it when the user asks for one.
final class CropView: NSView {
    /// Room around the picture, so the handles at its edges can be seen and grabbed while cropping.
    static let margin: CGFloat = 14
    /// Only for show. The picture itself keeps its corners, and shows them while cropping.
    static let cornerRadius: CGFloat = 8

    private let picture = NSImageView()
    private let shade = CALayer()
    private let dim = CAShapeLayer()
    private let line = CAShapeLayer()
    private let dots = CAShapeLayer()
    private let overlay = NSView()
    private var drag: (handle: CropState.Handle, box: CGRect, point: CGPoint)?

    /// Nil when not cropping.
    var crop: CropState? { didSet { cropChanged(); onChange() } }
    var onChange: () -> Void = {}
    /// The place is in the window.
    var onDoubleClick: (CGPoint) -> Void = { _ in }
    /// Dragging the picture itself, when there's no crop box.
    var onDrag: (CGSize) -> Void = { _ in }
    var onHold: (Bool) -> Void = { _ in }
    private var lastPoint: CGPoint?
    var isPulling: Bool { drag != nil }

    init(image: NSImage) {
        super.init(frame: .zero)
        picture.image = image
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.layer?.masksToBounds = true
        shade.shadowOpacity = 0.45
        shade.shadowRadius = 10
        shade.shadowOffset = CGSize(width: 0, height: -5)
        wantsLayer = true
        layer?.addSublayer(shade)
        overlay.wantsLayer = true
        dim.fillColor = NSColor.black.withAlphaComponent(0.5).cgColor
        dim.fillRule = .evenOdd
        line.fillColor = nil
        line.strokeColor = NSColor.white.cgColor
        line.lineWidth = 1
        dots.fillColor = NSColor.white.cgColor
        dots.shadowOpacity = 0.5
        dots.shadowRadius = 1.5
        dots.shadowOffset = .zero
        [picture, overlay].forEach(addSubview)
        [dim, line, dots].forEach { overlay.layer?.addSublayer($0) }
    }

    required init?(coder: NSCoder) { nil }

    var image: NSImage? {
        get { picture.image }
        set { picture.image = newValue }
    }

    /// Where the picture is drawn. Zoomed in, it's larger than this view.
    var pictureFrame = CGRect.zero { didSet { if pictureFrame != oldValue { cropChanged() } } }

    private var scale: CGFloat { pictureFrame.width / (picture.image?.size.width ?? 1) }

    override func layout() {
        super.layout()
        picture.frame = pictureFrame
        overlay.frame = bounds
        drawCrop()
    }

    private func cropChanged() {
        picture.frame = pictureFrame
        drawCrop()
        window?.invalidateCursorRects(for: self)
    }

    /// A point of the crop box, in this view.
    private func place(_ point: CGPoint) -> CGPoint {
        CGPoint(x: pictureFrame.minX + point.x * scale, y: pictureFrame.minY + point.y * scale)
    }

    private var boxFrame: CGRect? {
        crop.map {
            CGRect(origin: place($0.box.origin), size: CGSize(width: $0.box.width * scale, height: $0.box.height * scale))
        }
    }

    private func drawCrop() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        picture.layer?.cornerRadius = crop == nil ? Self.cornerRadius : 0
        shade.shadowPath = CGPath(rect: pictureFrame.insetBy(dx: 2, dy: 2), transform: nil)
        guard let crop, let box = boxFrame else {
            [dim, line, dots].forEach { $0.path = nil }
            return
        }
        let covered = CGMutablePath()
        covered.addRect(pictureFrame)
        covered.addRect(box)
        dim.path = covered
        line.path = CGPath(rect: box, transform: nil)
        let circles = CGMutablePath()
        for handle in CropState.Handle.all {
            let centre = place(crop.position(of: handle))
            circles.addEllipse(in: CGRect(x: centre.x - 5, y: centre.y - 5, width: 10, height: 10))
        }
        dots.path = circles
    }

    // MARK: Mouse

    /// The closest handle within reach, or the whole box when the point is inside it.
    func handle(at point: CGPoint) -> CropState.Handle? {
        guard let crop, let box = boxFrame else { return nil }
        let distance = { (handle: CropState.Handle) in
            let centre = self.place(crop.position(of: handle))
            return hypot(centre.x - point.x, centre.y - point.y)
        }
        let closest = CropState.Handle.all.min { distance($0) < distance($1) }
        if let closest, distance(closest) <= Self.margin { return closest }
        return box.contains(point) ? .move : nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Clicks only arrive here while no tool is in hand.
    override func mouseDown(with event: NSEvent) {
        // macOS keeps counting when double-clicks follow each other quickly, so the next one is click 4.
        if event.clickCount.isMultiple(of: 2), crop == nil { return onDoubleClick(event.locationInWindow) }
        if crop == nil {
            lastPoint = event.locationInWindow
            return onHold(true)
        }
        press(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = lastPoint else { return pull(to: convert(event.locationInWindow, from: nil)) }
        let point = event.locationInWindow
        lastPoint = point
        onDrag(CGSize(width: point.x - last.x, height: point.y - last.y))
    }

    override func mouseUp(with event: NSEvent) {
        (drag, lastPoint) = (nil, nil)
        onHold(false)
    }

    func press(at point: CGPoint) {
        guard let crop, let handle = handle(at: point) else { return drag = nil }
        drag = (handle, crop.box, point)
    }

    func pull(to point: CGPoint) {
        guard let drag else { return }
        // Worked out first, because `scale` reads `crop`, and Swift stops the app if that happens during the change.
        let distance = CGSize(width: (point.x - drag.point.x) / scale, height: (point.y - drag.point.y) / scale)
        crop?.drag(drag.handle, from: drag.box, by: distance)
    }

    override func resetCursorRects() {
        guard let crop, let box = boxFrame else { return }
        addCursorRect(box, cursor: .openHand)
        for handle in CropState.Handle.all {
            let centre = place(crop.position(of: handle))
            let position: NSCursor.FrameResizePosition = switch (handle.x, handle.y) {
            case (-1, -1): .bottomLeft
            case (-1, 1): .topLeft
            case (1, -1): .bottomRight
            case (1, 1): .topRight
            case (-1, _): .left
            case (1, _): .right
            case (_, -1): .bottom
            default: .top
            }
            addCursorRect(
                CGRect(x: centre.x - 10, y: centre.y - 10, width: 20, height: 20),
                cursor: .frameResize(position: position, directions: .all))
        }
    }
}
