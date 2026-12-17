import AppKit
import SwiftUI

extension View {
    /// Like `onHover`, but at once. macOS reports the pointer's movements late over a clear window such as the panel,
    /// so this asks where the pointer is on every frame. Only for things that are gone when the panel is closed.
    func onQuickHover(_ changed: @escaping (Bool) -> Void) -> some View { background(HoverArea(changed: changed)) }
}

private struct HoverArea: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> HoverView { HoverView() }
    func updateNSView(_ view: HoverView, context: Context) { view.changed = changed }
    static func dismantleNSView(_ view: HoverView, coordinator: ()) { view.stop() }
}

final class HoverView: NSView {
    var changed: (Bool) -> Void = { _ in }
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private(set) var isInside = false
    private var link: CADisplayLink?

    /// Clicks go to what's in front.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(check))
        link?.add(to: .main, forMode: .common)  // Also while scrolling.
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc func check() {
        guard let window else { return }
        // `visibleRect` leaves out what's scrolled out of sight, but it can be larger than the view.
        let inside = visibleRect.intersection(bounds).contains(convert(window.convertPoint(fromScreen: pointer()), from: nil))
        guard inside != isInside else { return }
        isInside = inside
        changed(inside)
    }
}
