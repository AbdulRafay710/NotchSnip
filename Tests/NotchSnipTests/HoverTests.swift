import AppKit
import Testing
@testable import NotchSnip

@MainActor @Suite struct HoverTests {
    @Test func followsThePointerWithoutAnyMouseEvents() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: 100, y: 100, width: 300, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        scroll.documentView = NSView(frame: CGRect(x: 0, y: 0, width: 600, height: 100))
        window.contentView?.addSubview(scroll)
        // Half of it is scrolled out of sight.
        let view = HoverView(frame: CGRect(x: 150, y: 0, width: 100, height: 100))
        scroll.documentView?.addSubview(view)
        var changes: [Bool] = [], pointer = CGPoint(x: 120, y: 150)
        view.changed = { changes.append($0) }
        view.pointer = { pointer }

        view.check()
        #expect(changes.isEmpty)
        pointer.x = 260
        view.check()
        view.check()
        #expect(changes == [true])
        pointer.x = 320  // Over it, but outside the part that shows.
        view.check()
        #expect(changes == [true, false])
        scroll.contentView.scroll(to: CGPoint(x: 100, y: 0))  // Scrolling moves it under a still pointer.
        pointer.x = 180
        view.check()
        #expect(changes == [true, false, true])
        #expect(view.hitTest(CGPoint(x: 10, y: 10)) == nil)
        view.stop()
    }
}
