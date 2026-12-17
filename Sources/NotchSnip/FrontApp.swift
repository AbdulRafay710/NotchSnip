import AppKit

/// Makes NotchSnip the app in front for a while, and then the one before it again. macOS only sends pinches to
/// the app in front, and the rest of NotchSnip never needs to be.
@MainActor
final class FrontApp {
    private let own: pid_t
    private let current: @MainActor () -> pid_t?
    private let activate: @MainActor (pid_t) -> Void
    private var previous: pid_t?

    /// Tests pass their own, so they never switch the user's apps.
    init(
        own: pid_t = ProcessInfo.processInfo.processIdentifier,
        current: @escaping @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        activate: @escaping @MainActor (pid_t) -> Void = FrontApp.bringForward
    ) {
        self.own = own
        self.current = current
        self.activate = activate
    }

    /// `NSApp.isActive` can't answer this. It's already true when only the keyboard is ours.
    var isOurs: Bool { current() == own }

    func take() {
        guard !isOurs else { return }
        previous = current()
        activate(own)
    }

    /// Does nothing if the user already went to another app.
    func giveBack() {
        guard isOurs, let previous else { return }
        self.previous = nil
        activate(previous)
    }

    private static func bringForward(_ app: pid_t) {
        if app == ProcessInfo.processInfo.processIdentifier {
            NSApp.activate(ignoringOtherApps: true)
        } else if let app = NSRunningApplication(processIdentifier: app) {
            NSApp.yieldActivation(to: app)
            app.activate()
        }
    }
}
