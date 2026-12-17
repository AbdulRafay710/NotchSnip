import AppKit

@main
@MainActor
final class NotchSnipApp: NSObject, NSApplicationDelegate {
    private var controller: NotchController?

    static func main() {
        let delegate = NotchSnipApp()
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)  // No Dock icon.
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchController()
        controller.show()
        controller.clipboard.startWatching()
        GlobalShortcut.clipboard.register { [weak controller] in controller?.toggleClipboard() }
        if controller.drawing.hasShortcuts {
            GlobalShortcut.draw.register { [weak controller] in controller?.toggleDrawing() }
        }
        for mode in CaptureMode.allCases {
            mode.shortcut.register { [weak controller] in controller?.capture(mode) }
        }
        self.controller = controller
        if !controller.settings.hasSeenWelcome { controller.showWelcomeSoon(at: controller.settings.welcomePage) }
    }
}
