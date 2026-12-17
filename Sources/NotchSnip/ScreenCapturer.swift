import AppKit
import ScreenCaptureKit

/// Takes the actual pictures. Tests use a pretend one, because the real one needs permission.
@MainActor
protocol ScreenCapturer {
    var isAllowed: Bool { get }
    func askForAccess()
    /// NotchSnip's own windows are left out, apart from `drawings`.
    func freeze(showing drawings: [CGWindowID]) async throws -> FrozenDesktop
    func picture(of window: FrozenWindow) async throws -> (image: CGImage, scale: CGFloat)
}

struct SystemScreenCapturer: ScreenCapturer {
    enum Failure: LocalizedError {
        case windowClosed, noScreens
        var errorDescription: String? {
            switch self {
            case .windowClosed: "That window has closed."
            case .noScreens: "macOS didn't share any screens."
            }
        }
    }

    var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// macOS shows its own prompt the first time only.
    func askForAccess() { CGRequestScreenCaptureAccess() }

    func freeze(showing drawings: [CGWindowID]) async throws -> FrozenDesktop {
        // Read first, while an open menu is certain to still be there.
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let own = ProcessInfo.processInfo.processIdentifier
        var windows = FrozenWindow.list(
            from: info, mainScreenHeight: NSScreen.screens.first?.frame.height ?? 0, ownProcess: own)

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ourselves = content.applications.filter { $0.processID == own }
        let canvases = content.windows.filter { drawings.contains($0.windowID) }
        var screens: [FrozenScreen] = []
        for screen in NSScreen.screens {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? CGDirectDisplayID,
                let display = content.displays.first(where: { $0.displayID == number })
            else { continue }
            let filter = SCContentFilter(display: display, excludingApplications: ourselves, exceptingWindows: canvases)
            screens.append(FrozenScreen(frame: screen.frame, image: try await picture(filter)))
        }
        guard !screens.isEmpty else { throw Failure.noScreens }
        for (index, window) in windows.enumerated() where window.isMenu {
            guard let match = content.windows.first(where: { $0.windowID == window.id }),
                let menu = try? await picture(SCContentFilter(desktopIndependentWindow: match))
            else { continue }
            windows[index] = window.withoutClearBorder(menu)
        }
        return FrozenDesktop(screens: screens, windows: windows)
    }

    /// The window alone, exactly where it was lit up. Photographing it as a single window would also
    /// draw the windows attached to it, such as the tabs and toolbar over Chrome's page in full screen.
    func picture(of window: FrozenWindow) async throws -> (image: CGImage, scale: CGFloat) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let match = content.windows.first(where: { $0.windowID == window.id }) else { throw Failure.windowClosed }
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screen = window.mainScreen(among: NSScreen.screens.map(\.frame)),
            let number = NSScreen.screens.first(where: { $0.frame == screen })?.deviceDescription[key] as? CGDirectDisplayID,
            let display = content.displays.first(where: { $0.displayID == number }),
            let area = window.area(on: screen)
        else { throw Failure.windowClosed }

        let filter = SCContentFilter(display: display, including: [match])
        let scale = CGFloat(filter.pointPixelScale)
        let settings = SCStreamConfiguration()
        settings.sourceRect = area
        settings.width = Int((area.width * scale).rounded())
        settings.height = Int((area.height * scale).rounded())
        settings.captureResolution = .best
        settings.showsCursor = false
        settings.ignoreShadowsDisplay = true
        settings.backgroundColor = .clear  // So rounded corners stay see-through, not black.
        return (try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings), scale)
    }

    private func picture(_ filter: SCContentFilter) async throws -> CGImage {
        let settings = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        settings.width = Int((filter.contentRect.width * scale).rounded())
        settings.height = Int((filter.contentRect.height * scale).rounded())
        settings.captureResolution = .best
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
    }
}
