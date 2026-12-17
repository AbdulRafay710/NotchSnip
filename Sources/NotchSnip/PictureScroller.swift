import AppKit

/// Apple's own zooming and scrolling, for the picture in the View window: it stretches, springs back and glides as in
/// Apple's apps. It's clear and lies on top. The picture, the ink and the crop box follow `pictureFrame`.
class PictureScroller: NSScrollView {
    static let most: CGFloat = 8
    /// What a double-tap goes to.
    private static let close: CGFloat = 2.5

    /// Called whenever the picture's place changes.
    var onMove: () -> Void = {}
    /// Called when a jump has arrived.
    var onArrive: () -> Void = {}

    private let page = NSView()
    private var isFitting = false
    /// Where a jump is going, so pressing ⌘+ twice quickly counts as two.
    private var goal: CGFloat?
    /// Until it has sprung back.
    private var isPinching = false
    /// A gesture that met a stroke is left out until the next one, or the picture would jump when the stroke ends.
    private var skipsPinch = false
    private var skipsMove = false

    init() {
        super.init(frame: .zero)
        let centred = CentredClipView()
        centred.drawsBackground = false
        contentView = centred
        documentView = page
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
        allowsMagnification = true
        (minMagnification, maxMagnification) = (1, Self.most)
        usesPredominantAxisScrolling = false
        (hasVerticalScroller, hasHorizontalScroller, autohidesScrollers) = (true, true, true)
        centred.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: centred)
        NotificationCenter.default.addObserver(
            self, selector: #selector(settle), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }

    required init?(coder: NSCoder) { nil }

    /// It would otherwise read the trackpad by itself, also in the middle of a stroke.
    override class var isCompatibleWithResponsiveScrolling: Bool { false }
    /// The bars never take room from the picture, whatever System Settings says.
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
    /// Clicks go to the tools and the picture. `ViewerPane` passes the gestures on.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// Gestures it has no use for would go back to the pane, which would pass them on again.
    override var nextResponder: NSResponder? {
        get { nil }
        set {}
    }

    /// 1 shows the whole picture. `magnification` is still the old one when macOS says that something changed.
    var level: CGFloat { contentView.bounds.width > 0 ? contentView.frame.width / contentView.bounds.width : 1 }
    var isZoomed: Bool { level > 1.001 }

    /// Where the picture is, in this view.
    var pictureFrame: CGRect {
        let frame = convert(page.bounds, from: page)
        // Apple's scroll view leaves a picture that's being zoomed under the fingers until they let go, even over the title bar.
        return isPinching || goal != nil ? Self.keep(frame, in: bounds.size) : frame
    }

    /// In the middle while there's room. Otherwise it fills the space, so its edges never come inside.
    static func keep(_ frame: CGRect, in room: CGSize) -> CGRect {
        let place = { (start: CGFloat, length: CGFloat, room: CGFloat) in
            length < room ? (room - length) / 2 : min(0, max(room - length, start))
        }
        return CGRect(
            x: place(frame.minX, frame.width, room.width), y: place(frame.minY, frame.height, room.height),
            width: frame.width, height: frame.height)
    }

    /// Gives the picture its size when all of it shows. It shrinks to fit, but never grows by itself.
    func fit(_ size: CGSize, in space: CGRect) {
        guard size.width > 0, size.height > 0, space.width > 0, space.height > 0 else { return }
        let scale = min(1, space.width / size.width, space.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        guard frame != space || page.frame.size != fitted else { return }
        // Zoomed in, the same part stays in the middle.
        let shown = contentView.bounds, old = page.frame.size
        let middle = old.width > 0 ? CGPoint(x: shown.midX / old.width, y: shown.midY / old.height) : CGPoint(x: 0.5, y: 0.5)
        isFitting = true
        frame = space
        page.setFrameSize(fitted)
        let room = contentView.bounds.size
        show(CGPoint(x: middle.x * fitted.width - room.width / 2, y: middle.y * fitted.height - room.height / 2))
        isFitting = false
    }

    /// Puts `corner` at the bottom left, or as near as the edges allow.
    private func show(_ corner: CGPoint) {
        contentView.scroll(to: contentView.constrainBoundsRect(CGRect(origin: corner, size: contentView.bounds.size)).origin)
        reflectScrolledClipView(contentView)
    }

    @objc private func moved() { if !isFitting { onMove() } }

    /// Comes after springing back, which can leave the picture a few points off its place.
    @objc private func settle() {
        isPinching = false
        show(contentView.bounds.origin)
        onMove()
    }

    // MARK: Gestures

    /// `isBusy` is true in the middle of a stroke, which would be bent.
    func pinch(_ event: NSEvent, isBusy: Bool) {
        if event.phase == .began { skipsPinch = false }
        skipsPinch = skipsPinch || isBusy
        // The end always counts, or the picture could stay stretched.
        guard !skipsPinch || !event.phase.isDisjoint(with: [.ended, .cancelled]) else { return }
        goal = nil
        isPinching = true
        magnify(with: event)
    }

    func move(_ event: NSEvent, isBusy: Bool) {
        if event.phase == .began || event.phase == .mayBegin { skipsMove = false }
        let isWheel = event.phase.isEmpty && event.momentumPhase.isEmpty  // A mouse's wheel has no beginning or end.
        if isWheel { skipsMove = false }
        skipsMove = skipsMove || isBusy || !isZoomed
        guard !skipsMove || !event.phase.union(event.momentumPhase).isDisjoint(with: [.ended, .cancelled]) else { return }
        isPinching = false
        scrollWheel(with: event)
    }

    /// With the pointer, so the picture stops at its edges.
    func drag(by distance: CGSize) {
        let corner = contentView.bounds.origin
        show(CGPoint(x: corner.x - distance.width / level, y: corner.y - distance.height / level))
    }

    /// `point` is in the window, and stays where it is.
    func zoom(to new: CGFloat, around point: CGPoint, animated: Bool = false) {
        let level = min(Self.most, max(1, new)), part = page.convert(point, from: nil)
        let moves = animated && window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        goal = moves ? level : nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = moves ? 0.28 : 0  // Zero also stops a jump that's still on its way.
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().setMagnification(level, centeredAt: part)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                if self?.goal == level { self?.goal = nil }
                self?.onMove()
                self?.onArrive()
            }
        }
        if !moves { setMagnification(level, centeredAt: part) }
    }

    /// Closer, or back to the whole picture.
    func jump(around point: CGPoint) { zoom(to: (goal ?? level) > 1.001 ? 1 : Self.close, around: point, animated: true) }

    /// Nil goes back to the whole picture.
    func step(by times: CGFloat?, around point: CGPoint) {
        zoom(to: times.map { (goal ?? level) * $0 } ?? 1, around: point, animated: true)
    }
}

/// Keeps the picture in the middle where it's smaller than the room it has.
private final class CentredClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var shown = super.constrainBoundsRect(proposed)
        guard let page = documentView?.frame else { return shown }
        if shown.width > page.width { shown.origin.x = page.midX - shown.width / 2 }
        if shown.height > page.height { shown.origin.y = page.midY - shown.height / 2 }
        return shown
    }
}
