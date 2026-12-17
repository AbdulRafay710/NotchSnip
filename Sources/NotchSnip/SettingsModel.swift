import Foundation
import Observation
import ServiceManagement

enum SettingsSection: String, CaseIterable {
    case general = "General"
    case appearance = "Appearance"
    case about = "About"

    var symbol: String {
        switch self {
        case .general: "switch.2"
        case .appearance: "paintbrush"
        case .about: "info.circle"
        }
    }
}

/// What the Settings tab shows and changes. It's a class rather than `@State`,
/// because the macOS 27 SDK needs full Xcode to build `@State`.
@MainActor @Observable
final class SettingsModel {
    /// Nil shows the overview.
    var section: SettingsSection?
    var outline: NotchOutlineSettings {
        didSet { outline.save(to: defaults) }
    }
    var panelStyle: PanelStyle {
        didSet { defaults.set(panelStyle.rawValue, forKey: Self.panelStyleKey) }
    }
    var clipboardLayout: ClipboardLayout {
        didSet { defaults.set(clipboardLayout.rawValue, forKey: Self.clipboardLayoutKey) }
    }
    var captureTimer: CaptureTimer {
        didSet { defaults.set(captureTimer.rawValue, forKey: Self.captureTimerKey) }
    }
    /// The welcome opens by itself until the user has finished it once.
    var hasSeenWelcome: Bool {
        didSet { defaults.set(hasSeenWelcome, forKey: Self.hasSeenWelcomeKey) }
    }
    /// The welcome's page, so it opens there again after macOS restarts the app for the screen permission.
    var welcomePage: WelcomeStep {
        didSet { defaults.set(welcomePage.rawValue, forKey: Self.welcomePageKey) }
    }
    private(set) var startsAtLogin = LoginItem.isEnabled
    private(set) var message: String?

    @ObservationIgnored private let defaults: UserDefaults
    private static let panelStyleKey = "panelStyle"
    private static let clipboardLayoutKey = "clipboardLayout"
    private static let captureTimerKey = "captureTimer"
    private static let hasSeenWelcomeKey = "hasSeenWelcome"
    private static let welcomePageKey = "welcomePage"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        outline = NotchOutlineSettings(from: defaults)
        panelStyle = defaults.string(forKey: Self.panelStyleKey).flatMap(PanelStyle.init) ?? .glass
        clipboardLayout = defaults.string(forKey: Self.clipboardLayoutKey).flatMap(ClipboardLayout.init) ?? .list
        captureTimer = CaptureTimer(rawValue: defaults.integer(forKey: Self.captureTimerKey)) ?? .off
        hasSeenWelcome = defaults.bool(forKey: Self.hasSeenWelcomeKey)
        welcomePage = WelcomeStep(rawValue: defaults.integer(forKey: Self.welcomePageKey)) ?? .point
    }

    /// Picks up changes made in System Settings.
    func refresh() {
        startsAtLogin = LoginItem.isEnabled
        message = nil
    }

    func setStartsAtLogin(_ enabled: Bool) {
        refresh()
        do {
            try LoginItem.setEnabled(enabled)
            if enabled && LoginItem.needsApproval {
                message = "Allow NotchSnip in System Settings > General > Login Items."
            }
        } catch {
            message = "Couldn't change this setting. \(error.localizedDescription)"
        }
        startsAtLogin = LoginItem.isEnabled
    }
}

/// When to trace the camera cutout, and how.
struct NotchOutlineSettings: Equatable {
    var whenOpen = true
    var whenClosed = false
    var style = NotchOutlineStyle.hairline

    var isOff: Bool { !whenOpen && !whenClosed }

    /// The small tab shown while working never has the line, because it's a different shape. Neither does the
    /// welcome, which has a glow there instead.
    func isVisible(for state: PanelState) -> Bool {
        (state.isExpanded && whenOpen) || (state.isHidden && whenClosed)
    }
}

extension NotchOutlineSettings {
    private static let whenOpenKey = "outlineWhenOpen"
    private static let whenClosedKey = "outlineWhenClosed"
    private static let styleKey = "outlineStyle"

    /// Anything missing or unreadable keeps its default.
    init(from defaults: UserDefaults) {
        self.init()
        if let saved = defaults.object(forKey: Self.whenOpenKey) as? Bool { whenOpen = saved }
        if let saved = defaults.object(forKey: Self.whenClosedKey) as? Bool { whenClosed = saved }
        if let saved = defaults.string(forKey: Self.styleKey).flatMap(NotchOutlineStyle.init) { style = saved }
    }

    func save(to defaults: UserDefaults) {
        defaults.set(whenOpen, forKey: Self.whenOpenKey)
        defaults.set(whenClosed, forKey: Self.whenClosedKey)
        defaults.set(style.rawValue, forKey: Self.styleKey)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
