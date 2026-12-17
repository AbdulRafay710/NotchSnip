import AppKit

/// A borderless window above the menu bar. Clicking it doesn't take focus away from the app in use.
/// The drawing windows build on it.
class NotchPanel: NSPanel {
    var onEscape: () -> Void = {}
    /// Returns true if the key was used, so it goes no further.
    var onKey: (NSEvent) -> Bool = { _ in false }

    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none  // macOS would fade the panel out and in when `returnKeyboard` hides it.
    }

    /// Gives the keyboard back to the app in use. Hiding a window is what makes macOS pass it on,
    /// so the panel goes away and comes straight back without it.
    func returnKeyboard() {
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }

    // Borderless windows refuse keyboard input by default, and Esc needs it.
    override var canBecomeKey: Bool { true }

    // AppKit would otherwise push the window down, below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // Keys with ⌘ arrive here, and all others as ordinary events.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey(event) || super.performKeyEquivalent(with: event)
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }

    // A focused control sends Esc as `cancelOperation`. Otherwise it arrives as a plain key press.
    override func cancelOperation(_ sender: Any?) { onEscape() }
    override func keyDown(with event: NSEvent) {
        let escapeKeyCode = 53
        if event.keyCode == escapeKeyCode { onEscape() } else { super.keyDown(with: event) }
    }
}

/// Keeps the panel's contents at one size, hanging from the top middle, however large the window is.
/// Otherwise every change of the window's width would push them sideways in the middle of an animation.
final class NotchContent: NSView {
    private let content: NSView
    private let size: CGSize

    init(_ content: NSView, size: CGSize) {
        self.content = content
        self.size = size
        super.init(frame: CGRect(origin: .zero, size: size))
        addSubview(content)
        place()
    }

    required init?(coder: NSCoder) { fatalError("Not used: the panel is made in code.") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    private func place() {
        content.frame = CGRect(
            x: (bounds.width - size.width) / 2, y: bounds.height - size.height, width: size.width, height: size.height)
    }
}
