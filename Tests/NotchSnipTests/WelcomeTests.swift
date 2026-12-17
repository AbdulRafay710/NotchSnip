import AppKit
import Testing
@testable import NotchSnip

@Suite struct WelcomeStateTests {
    @Test func staysOpenWhereverThePointerIs() {
        var state = PanelState()
        state.showWelcome()
        state.hoverStarted()
        state.hoverEnded()
        #expect(state.welcome == .point)
        #expect(state.isOpen && !state.isExpanded && !state.isHidden)
    }

    @Test func pagesGoForwardsAndBack() {
        #expect(WelcomeStep.point.next == .tools)
        #expect(WelcomeStep.tools.next == .allow)
        #expect(WelcomeStep.allow.next == .choices)
        #expect(WelcomeStep.choices.next == nil)
        #expect(WelcomeStep.choices.previous == .allow)
        #expect(WelcomeStep.allow.previous == .tools)
        #expect(WelcomeStep.point.previous == nil)
    }

    @Test func openingAnythingElseReplacesIt() {
        var start = PanelState()
        start.showWelcome()
        let others: [(inout PanelState) -> Void] = [
            { $0.open(.clipboard) }, { $0.start(.draw) }, { $0.showPreview() }, { $0.stepAside() }, { $0.close() },
        ]
        for open in others {
            var state = start
            open(&state)
            #expect(state.welcome == nil)
        }
    }

    @Test func theFeatureInUseComesBackAfterIt() {
        var state = PanelState()
        state.start(.draw)
        state.showWelcome()
        #expect(!state.isCollapsed)
        state.stepAside()
        #expect(state.isCollapsed)
        #expect(state.activeTab == .draw)
    }
}

/// The small moving picture on the first page.
@MainActor @Suite struct NotchDemoTests {
    private let frame = 1.0 / 60

    @Test func nothingJumpsFromOneFrameToTheNext() {
        // Two rounds, so the join between the end and the beginning is checked too.
        for part in [NotchDemo.pointer, NotchDemo.panel] {
            let steps = stride(from: 0, to: NotchDemo.length * 2, by: frame).map { abs(part($0 + frame) - part($0)) }
            #expect(steps.max()! < 0.08)
            #expect(steps.max()! > 0.01)  // It does move.
        }
    }

    @Test func startsAndEndsAtRest() {
        for time in [0, NotchDemo.length - 0.001, NotchDemo.length] {
            #expect(NotchDemo.pointer(at: time) == 0)
            #expect(NotchDemo.panel(at: time) == 0)
        }
        #expect(NotchDemo.panel(at: NotchDemo.openTime) == 1)
    }

    @Test func thePanelOpensOnlyOnceThePointerIsThere() {
        for time in stride(from: 0, to: NotchDemo.openTime, by: frame) where NotchDemo.panel(at: time) > 0.05 {
            #expect(NotchDemo.pointer(at: time) > 0.5)
        }
    }
}

/// The light around the real notch on the first page.
@MainActor @Suite struct NotchGlowTests {
    @Test func breathesWithoutJumping() {
        let frame = 1.0 / 60
        let times = Array(stride(from: 0, to: NotchGlow.length * 2, by: frame))
        let strengths = times.map(NotchGlow.strength)
        #expect(abs(strengths.min()! - NotchGlow.dimmest) < 0.001)
        #expect(abs(strengths.max()! - NotchGlow.brightest) < 0.001)
        #expect(zip(strengths, strengths.dropFirst()).allSatisfy { abs($0 - $1) < 0.01 })
        #expect(abs(NotchGlow.strength(at: NotchGlow.length) - NotchGlow.strength(at: 0)) < 0.001)
    }

    @Test(arguments: [
        (CGPoint(x: 756, y: 970), true), (CGPoint(x: 756, y: 982), true),  // The second is the very top of the screen.
        (CGPoint(x: 600, y: 970), false), (CGPoint(x: 756, y: 940), false),
    ])
    func knowsWhenThePointerIsOnTheNotch(point: CGPoint, expected: Bool) {
        _ = NSApplication.shared
        let test = TestClipboard(), shots = TestScreenshots()
        let controller = NotchController(
            geometry: NotchGeometry(
                screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
                leftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
                rightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)),
            settings: SettingsModel(defaults: test.defaults), clipboard: test.makeModel(),
            screenshots: shots.makeModel(), drawing: DrawModel(defaults: test.defaults),
            screens: { [] }, pointer: { point })
        #expect(controller.isPointingAtNotch == expected)
    }
}

/// The real controller and window, with a pretend pointer.
@MainActor @Suite struct WelcomeControllerTests {
    let test = TestClipboard()
    let shots = TestScreenshots()
    let controller: NotchController

    init() {
        _ = NSApplication.shared
        controller = NotchController(
            geometry: NotchGeometry(
                screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
                leftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
                rightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)),
            settings: SettingsModel(defaults: test.defaults), clipboard: test.makeModel(),
            screenshots: shots.makeModel(), drawing: DrawModel(defaults: test.defaults),
            screens: { [DrawScreen(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))] },
            pointer: { CGPoint(x: 100, y: 100) })
    }

    @Test func finishingItIsRemembered() {
        #expect(!controller.settings.hasSeenWelcome)
        controller.showWelcome()
        #expect(!controller.panel.ignoresMouseEvents)
        controller.turnWelcome(to: .tools)
        controller.turnWelcome(to: .allow)
        controller.turnWelcome(to: .choices)
        #expect(!SettingsModel(defaults: test.defaults).hasSeenWelcome)
        controller.finishWelcome()
        #expect(controller.state.isHidden)
        #expect(controller.panel.ignoresMouseEvents)
        #expect(SettingsModel(defaults: test.defaults).hasSeenWelcome)
    }

    @Test func clicksElsewhereDoNotCloseIt() {
        controller.showWelcome()
        controller.clickedOutside()
        #expect(controller.state.welcome == .point)
    }

    @Test func escapeFinishesIt() {
        controller.showWelcome()
        controller.panel.onEscape()
        #expect(controller.state.isHidden)
        #expect(controller.settings.hasSeenWelcome)
    }

    @Test func aPageCannotOpenItAgain() {
        controller.turnWelcome(to: .tools)
        #expect(controller.state.isHidden)
    }

    /// The window is clear, so it must hold both shapes until the panel has finished changing from one to the other.
    @Test func theWindowHasRoomWhileSettingsTurnsIntoTheWelcome() async throws {
        controller.toggleClipboard()
        controller.select(.settings)
        try await Task.sleep(for: .milliseconds(700))
        let settings = controller.panel.frame
        controller.showWelcome()
        #expect(controller.panel.frame.contains(settings))
        try await Task.sleep(for: .milliseconds(900))
        let welcome = controller.panel.frame
        #expect(welcome.size == controller.geometry.welcomeSize)

        controller.turnWelcome(to: .tools)
        #expect(controller.panel.frame == welcome)  // The same size for every page.
    }

    /// The contents used to slide sideways when the window's width changed in the middle of an animation.
    @Test func theContentsStayPutWhenTheWindowChangesSize() throws {
        let content = NSView()
        let holder = NotchContent(content, size: CGSize(width: 560, height: 400))
        for size in [CGSize(width: 440, height: 232), CGSize(width: 560, height: 372), CGSize(width: 440, height: 144)] {
            holder.setFrameSize(size)
            #expect(content.frame.size == CGSize(width: 560, height: 400))
            #expect(content.frame.midX == size.width / 2)
            #expect(content.frame.maxY == size.height)
        }
        for layout in ClipboardLayout.allCases { #expect(layout.panelHeight <= 400) }
    }

    @Test func everyLinkIsSecure() {
        for link in AppLink.allCases { #expect(link.url.scheme == "https") }
    }
}

/// The page that asks for screen permission, with a pretend macOS that hasn't allowed it yet.
@MainActor @Suite struct WelcomePermissionTests {
    let test = TestClipboard()
    let shots = TestScreenshots()
    let controller: NotchController
    let settingsID = "com.apple.systempreferences"
    private let opened = Opened()

    final class Opened { var pages: [URL] = [] }

    init() {
        _ = NSApplication.shared
        shots.capturer.isAllowed = false
        controller = Self.makeController(test: test, shots: shots)
        controller.openPage = { [opened] in opened.pages.append($0) }
    }

    private static func makeController(test: TestClipboard, shots: TestScreenshots) -> NotchController {
        NotchController(
            geometry: NotchGeometry(
                screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
                leftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
                rightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)),
            settings: SettingsModel(defaults: test.defaults), clipboard: test.makeModel(),
            screenshots: shots.makeModel(), drawing: DrawModel(defaults: test.defaults),
            screens: { [DrawScreen(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))] },
            pointer: { CGPoint(x: 100, y: 100) })
    }

    @Test func allowAsksMacOSOnceThenOpensSystemSettings() throws {
        controller.showWelcome(at: .allow)
        controller.allowScreenshotsInWelcome()
        #expect(shots.capturer.asks == 1)
        #expect(opened.pages.isEmpty)  // macOS's own question is up, with its own button for System Settings.
        #expect(controller.state.welcome == .allow)  // It stays: the question sits in the middle of the screen.
        #expect(controller.screenshots.hasAskedForAccess)

        controller.allowScreenshotsInWelcome()
        let page = try #require(opened.pages.first)
        #expect(page.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(controller.state.welcome == .allow)
    }

    /// macOS asks only once, ever, so after a restart the button must still open System Settings.
    @Test func havingAskedIsRememberedAfterARestart() {
        #expect(!shots.makeModel().hasAskedForAccess)
        controller.allowScreenshotsInWelcome()
        let restarted = Self.makeController(test: test, shots: shots)
        #expect(restarted.screenshots.hasAskedForAccess)
    }

    @Test func nothingOpensOnceAllowed() {
        controller.showWelcome(at: .allow)
        shots.capturer.isAllowed = true
        controller.allowScreenshotsInWelcome()
        controller.allowScreenshotsInWelcome()
        #expect(controller.screenshots.isAllowed)
        #expect(opened.pages.isEmpty)
    }

    @Test func accessIsCheckedAgainOnThePage() {
        controller.showWelcome()
        shots.capturer.isAllowed = true  // Turned on in System Settings meanwhile.
        #expect(!controller.screenshots.isAllowed)
        controller.turnWelcome(to: .tools)
        controller.turnWelcome(to: .allow)
        #expect(controller.screenshots.isAllowed)
    }

    @Test func itMakesWayForSystemSettingsAndComesBackOnTheSamePage() {
        controller.showWelcome(at: .allow)
        controller.appCameToFront(settingsID)
        #expect(controller.state.welcome == nil)
        #expect(controller.state.isHidden)
        shots.capturer.isAllowed = true
        controller.appCameToFront("com.example.browser")
        #expect(controller.state.welcome == .allow)
        #expect(controller.screenshots.isAllowed)
        #expect(!controller.settings.hasSeenWelcome)  // Making way doesn't count as finishing it.
    }

    @Test func otherAppsDoNotMoveIt() {
        controller.showWelcome()
        controller.appCameToFront("com.example.browser")
        #expect(controller.state.welcome == .point)
        controller.close()
        controller.appCameToFront(settingsID)
        controller.appCameToFront("com.example.browser")
        #expect(controller.state.welcome == nil)  // Nothing was waiting, so nothing comes back.
    }

    @Test func whatTheUserOpenedMeanwhileWins() {
        controller.showWelcome(at: .allow)
        controller.appCameToFront(settingsID)
        controller.toggleClipboard()
        controller.appCameToFront("com.example.browser")
        #expect(controller.state.welcome == nil)
        #expect(controller.state.tab == .clipboard)
    }

    /// macOS offers to quit and reopen the app once the permission is on, so the welcome opens where it was.
    @Test func itReopensOnThePageItWasOn() {
        controller.showWelcome()
        controller.turnWelcome(to: .tools)
        controller.turnWelcome(to: .allow)
        #expect(SettingsModel(defaults: test.defaults).welcomePage == .allow)
        controller.finishWelcome()
        #expect(SettingsModel(defaults: test.defaults).welcomePage == .point)
    }

    @Test func theMainButtonFitsEachLabel() {
        // The fixed sizes it had before.
        #expect(abs(WelcomePage.width(of: "Next") - 62) <= 3)
        #expect(abs(WelcomePage.width(of: "Get Started") - 104) <= 3)
        #expect(WelcomePage.width(of: "Open System Settings") < 180)
    }
}

@MainActor @Suite struct ClipboardSwitchTests {
    let test = TestClipboard()

    @Test func turningItOffForgetsTheHistoryButKeepsPins() throws {
        let model = test.makeModel()
        model.turnOn()
        for text in ["keep", "forget"] {
            test.copy(text)
            model.checkForCopy()
        }
        model.togglePin(try #require(model.recent.last { $0.matches("keep") }))

        model.setIsOn(false)
        #expect(!model.isOn)
        #expect(model.recent.isEmpty)
        #expect(model.pinned.count == 1)
        test.copy("after")
        model.checkForCopy()
        #expect(model.recent.isEmpty)
        #expect(!test.makeModel().isOn)
    }

    @Test func turningItOnReadsTheClipboardOnceTheSwitchHasMoved() async throws {
        test.copy("already there")
        let model = test.makeModel()
        model.setIsOn(true)
        #expect(model.isOn)
        model.checkForCopy()
        #expect(model.recent.isEmpty)
        for _ in 0..<50 where model.recent.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(model.recent.count == 1)
    }

    @Test func changingYourMindReadsNothing() async throws {
        test.copy("private")
        let model = test.makeModel()
        model.setIsOn(true)
        model.setIsOn(false)
        try await Task.sleep(for: .milliseconds(900))
        #expect(model.recent.isEmpty)
    }
}
