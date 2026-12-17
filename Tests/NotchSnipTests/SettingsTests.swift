import Foundation
import Testing
@testable import NotchSnip

@MainActor @Suite struct SettingsTests {
    let hidden = PanelState()
    let open: PanelState
    let shrunk: PanelState

    init() {
        var state = PanelState()
        state.start(.draw)
        open = state
        state.workBegan()
        shrunk = state
    }

    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func openAndClosedAreIndependent(whenOpen: Bool, whenClosed: Bool) {
        let outline = NotchOutlineSettings(whenOpen: whenOpen, whenClosed: whenClosed)
        #expect(outline.isVisible(for: open) == whenOpen)
        #expect(outline.isVisible(for: hidden) == whenClosed)
        #expect(!outline.isVisible(for: shrunk))
        for page in WelcomeStep.allCases {
            var welcome = open
            welcome.showWelcome(page)
            #expect(!outline.isVisible(for: welcome))
        }
        #expect(outline.isOff == (!whenOpen && !whenClosed))
    }

    @Test func choicesSurviveARestart() throws {
        try withTemporaryDefaults("restart") { defaults in
            let settings = SettingsModel(defaults: defaults)
            #expect(settings.outline == NotchOutlineSettings())

            settings.outline.whenOpen = false
            settings.outline.whenClosed = true
            settings.outline.style = .corners
            #expect(settings.panelStyle == .glass)
            settings.panelStyle = .smoke
            #expect(settings.captureTimer == .off)
            settings.captureTimer = .five
            #expect(SettingsModel(defaults: defaults).captureTimer == .five)
            #expect(settings.clipboardLayout == .list)
            settings.clipboardLayout = .cards

            let afterRestart = SettingsModel(defaults: defaults)
            #expect(afterRestart.outline == NotchOutlineSettings(whenOpen: false, whenClosed: true, style: .corners))
            #expect(afterRestart.panelStyle == .smoke)
            #expect(afterRestart.clipboardLayout == .cards)
        }
    }

    /// Styles have been renamed and removed, so a saved one may no longer exist.
    @Test func unknownSavedStylesFallBackToTheDefaults() throws {
        try withTemporaryDefaults("unknownStyle") { defaults in
            defaults.set("removed-style", forKey: "outlineStyle")
            defaults.set("removed-style", forKey: "panelStyle")
            let settings = SettingsModel(defaults: defaults)
            #expect(settings.outline.style == .hairline)
            #expect(settings.panelStyle == .glass)
        }
    }
}
