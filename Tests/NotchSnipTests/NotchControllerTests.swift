import AppKit
import Testing
@testable import NotchSnip

/// Runs the real controller and window with a pretend pointer.
@MainActor @Suite struct NotchControllerTests {
    final class Pointer { var location = CGPoint(x: 100, y: 100) }

    let pointer = Pointer()
    let test = TestClipboard()
    let shots = TestScreenshots()
    let controller: NotchController
    let onNotch = CGPoint(x: 756, y: 970)
    let away = CGPoint(x: 100, y: 100)

    init() {
        controller = Self.makeController(test: test, shots: shots, pointer: pointer)
    }

    private static func makeController(
        test: TestClipboard, shots: TestScreenshots, pointer: Pointer, secondLength: TimeInterval = 0.1
    ) -> NotchController {
        _ = NSApplication.shared
        let geometry = NotchGeometry(
            screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
            leftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            rightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
        )
        return NotchController(
            geometry: geometry, settings: SettingsModel(defaults: test.defaults), clipboard: test.makeModel(),
            screenshots: shots.makeModel(), drawing: DrawModel(defaults: test.defaults),
            screens: { [DrawScreen(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))] }, openDelay: .milliseconds(50), closeDelay: .milliseconds(50),
            previewTime: 0.4, secondLength: secondLength,
            pointer: { pointer.location })
    }

    func move(to point: CGPoint, wait: Duration = .milliseconds(200)) async throws {
        pointer.location = point
        controller.pointerMoved()
        try await Task.sleep(for: wait)
        // Other tests can hold up the main thread, so let anything that's overdue finish first.
        if wait > .milliseconds(100) { try await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func hoverOpensThePanelAndLeavingLetsClicksThroughAgain() async throws {
        #expect(controller.panel.ignoresMouseEvents)
        try await move(to: onNotch)
        #expect(controller.state.isExpanded)
        #expect(!controller.panel.ignoresMouseEvents)
        try await move(to: away)
        #expect(controller.state.isHidden)
        #expect(controller.panel.ignoresMouseEvents)
    }

    @Test func passingOverTheNotchDoesNotOpenIt() async throws {
        try await move(to: onNotch, wait: .milliseconds(5))
        try await move(to: away)
        #expect(controller.state.isHidden)
    }

    @Test func returningBeforeItClosesKeepsItOpen() async throws {
        try await move(to: onNotch)
        try await move(to: away, wait: .milliseconds(5))
        // Back inside, but no mouse event arrives because the pointer is over our window.
        pointer.location = onNotch
        try await Task.sleep(for: .milliseconds(300))
        #expect(controller.state.isExpanded)
        try await move(to: away)
        #expect(controller.state.isHidden)
    }

    @Test func drawingShrinksOnOutsideClickAndHoverBringsDrawBack() async throws {
        try await move(to: onNotch)
        controller.startDrawing()
        try await move(to: away)
        #expect(controller.state.isExpanded)
        controller.clickedOutside()
        #expect(controller.state.isCollapsed)
        #expect(controller.panel.ignoresMouseEvents)
        try await move(to: onNotch)
        #expect(controller.state.isExpanded)
        #expect(controller.state.tab == .draw)
    }

    @Test func escapeKeyClosesThePanel() throws {
        controller.startDrawing()
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: controller.panel.windowNumber, context: nil, characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        controller.panel.sendEvent(escape)
        #expect(controller.state.isHidden)
    }

    @Test func clickingOutsideClosesThePanel() async throws {
        try await move(to: onNotch)
        controller.clickedOutside()
        #expect(controller.state.isHidden)
    }

    @Test func shortcutOpensAndClosesTheClipboard() async throws {
        controller.toggleClipboard()
        #expect(controller.state.tab == .clipboard)
        try await move(to: onNotch)
        try await move(to: away)
        #expect(controller.state.isExpanded)
        controller.toggleClipboard()
        #expect(controller.state.isHidden)
    }

    @Test func pickingAClipCopiesItClosesAndClearsTheSearch() throws {
        controller.clipboard.turnOn()
        test.copy("a")
        controller.clipboard.checkForCopy()
        test.copy("b")
        controller.clipboard.checkForCopy()
        controller.toggleClipboard()
        controller.clipboard.search = "a"
        controller.pick(try #require(controller.clipboard.recent.first))
        #expect(test.pasteboard.string(forType: .string) == "a")
        #expect(controller.state.isHidden)
        #expect(controller.clipboard.search.isEmpty)
    }

    @Test func windowMatchesTheOpenTab() async throws {
        controller.toggleClipboard()
        #expect(controller.panel.frame.height == ClipboardLayout.list.panelHeight)
        controller.select(.draw)
        // It shrinks once the animation is over.
        try await waitUntil { controller.panel.frame.height == 131 }
        #expect(controller.panel.frame.height == 131)
        #expect(controller.panel.frame.maxY == 982)
    }

    @Test func settingsOpensOnTheOverviewEveryTime() async throws {
        try await move(to: onNotch)
        controller.select(.settings)
        #expect(controller.settings.section == nil)
        controller.settings.section = .appearance
        try await move(to: away)
        try await move(to: onNotch)
        #expect(controller.state.tab == .settings)
        #expect(controller.settings.section == nil)
    }

    // MARK: Drawing

    func key(_ text: String, code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: controller.panel.windowNumber, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    func drawStroke() {
        controller.drawing.press(at: CGPoint(x: 10, y: 10), on: 1, time: 0)
        controller.drawing.drag(to: CGPoint(x: 90, y: 10), on: 1, time: 0.1)
        controller.drawing.release()
    }

    var strokeCount: Int { controller.drawing.drawings.strokes(on: controller.drawing.page(on: 1)).count }

    @Test func theDrawTabWaitsForATool() async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        #expect(controller.drawing.mode == .mouse)
        #expect(controller.state.activeTab == nil)
        controller.pickTool(.pen)
        #expect(controller.drawing.mode == .drawing)
        #expect(controller.state.activeTab == .draw)
        controller.close()
        #expect(controller.drawing.mode == .off)
        #expect(controller.state.isHidden)
        try await move(to: away)
        try await move(to: onNotch)
        #expect(controller.state.tab == .capture)  // The menu again, not an empty toolbar.
    }

    @Test func onlyLookingAtDrawLeavesNothingOn() async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        try await move(to: away)
        #expect(controller.state.isHidden)
        #expect(controller.drawing.mode == .off)
    }

    @Test func drawWorksAfterOnlyLookingAtItBefore() async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        try await move(to: away)
        try await move(to: onNotch)
        #expect(controller.state.tab == .draw)
        #expect(controller.drawing.mode == .mouse)  // Ready for a tool, not switched off.
        #expect(controller.drawing.screens.count == 1)
    }

    /// Giving the keyboard back hides the panel for a moment, so it must wait until the panel closes.
    @Test func theOpenPanelNeverBlinksToGiveTheKeyboardBack() async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        #expect(controller.keepsKeyboard)
        controller.pickTool(.pen)
        controller.useMouse()
        #expect(controller.keepsKeyboard)
        controller.pickTool(.pen)
        controller.select(.clipboard)
        #expect(controller.keepsKeyboard)
        controller.clickedOutside()
        #expect(!controller.keepsKeyboard)
        controller.startDrawing()
        controller.clickedOutside()
        #expect(controller.keepsKeyboard)  // Still drawing, so Esc must work.
        controller.close()
        #expect(!controller.keepsKeyboard)
    }

    @Test func doneLeavesTheDrawingsUp() async throws {
        controller.startDrawing()
        controller.switchBoard()
        drawStroke()
        controller.finishDrawing()
        #expect(controller.state.isHidden)
        #expect(controller.state.activeTab == nil)
        #expect(controller.drawing.mode == .mouse)  // Showing, and clicks reach the user's apps.
        #expect(!controller.drawing.showsBoard)  // It would cover them.
        #expect(!controller.keepsKeyboard)
        // Using something else doesn't take them away either.
        try await move(to: onNotch)
        controller.select(.settings)
        try await move(to: away)
        controller.toggleClipboard()
        controller.panel.onEscape()
        #expect(controller.drawing.mode == .mouse)
        // Esc in Draw still does.
        try await move(to: onNotch)
        controller.select(.draw)
        controller.panel.onEscape()
        #expect(controller.drawing.mode == .off)
    }

    @Test func doneWithNothingDrawnSwitchesDrawOff() {
        controller.startDrawing()
        controller.finishDrawing()
        #expect(controller.drawing.mode == .off)
        #expect(controller.state.isHidden)
    }

    @Test func drawingsComeBackWithTheDrawTab() async throws {
        controller.startDrawing()
        drawStroke()
        controller.close()
        try await move(to: onNotch)
        controller.select(.draw)
        #expect(controller.drawing.mode == .mouse)
        #expect(controller.state.activeTab == .draw)
        try await move(to: away)
        #expect(controller.state.isHidden)  // Out of the way, with the drawings still showing.
        #expect(controller.drawing.mode == .mouse)
        #expect(strokeCount == 1)
    }

    @Test(arguments: [PanelTab.clipboard, .settings, .capture])
    func anotherTabPutsThePenDown(tab: PanelTab) async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        controller.pickTool(.brush)
        drawStroke()
        controller.select(tab)
        #expect(controller.drawing.mode == .mouse)
        try await move(to: away)
        #expect(controller.state.isHidden)
        try await move(to: onNotch)
        #expect(controller.state.tab == .draw)
        #expect(controller.drawing.mode == .mouse)
        #expect(strokeCount == 1)
    }

    @Test func theGreenDotMeansAToolIsInHand() async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        #expect(controller.state.dottedTab == nil)
        controller.pickTool(.pen)
        drawStroke()
        #expect(controller.state.dottedTab == .draw)
        controller.select(.clipboard)
        #expect(controller.state.dottedTab == nil)
        controller.select(.draw)
        #expect(controller.state.dottedTab == nil)
        controller.pickTool(.pen)
        #expect(controller.state.dottedTab == .draw)
        controller.useMouse()
        #expect(controller.state.dottedTab == nil)
    }

    @Test func aBoardStaysForCaptureOnly() {
        controller.startDrawing()
        controller.switchBoard()
        controller.select(.capture)
        #expect(controller.notchSurface == .whiteboard)
        #expect(controller.drawing.mode == .drawing)
        controller.select(.clipboard)
        #expect(controller.notchSurface == .screen)
        #expect(controller.drawing.mode == .mouse)
    }

    @Test func clickingAToolAgainOpensAndClosesItsSecondRow() {
        controller.startDrawing()
        controller.pickTool(.brush)
        #expect(!controller.state.showsOptions)
        controller.pickTool(.brush)
        #expect(controller.state.showsOptions)
        controller.pickTool(.crayon)  // Stays open for the next tool.
        #expect(controller.state.showsOptions)
        controller.pickTool(.crayon)
        #expect(!controller.state.showsOptions)
    }

    @Test func thePensShareAButton() async throws {
        try await move(to: onNotch)
        controller.select(.draw)
        controller.pickPens()
        #expect(controller.drawing.tool == .pen)
        #expect(controller.state.showsOptions)  // The other pens are there at once.
        controller.pickPen(.crayon)
        #expect(controller.drawing.tool == .crayon)
        #expect(controller.state.showsOptions)
        controller.pickPens()
        #expect(!controller.state.showsOptions)
        controller.pickTool(.eraser)
        controller.pickPens()
        #expect(controller.drawing.tool == .crayon)  // The last pen used.
    }

    @Test func shapesOpenTheirRowAtOnce() {
        controller.startDrawing()
        controller.pickTool(.shapes)
        #expect(controller.state.showsOptions)
        controller.pickTool(.shapes)
        #expect(!controller.state.showsOptions)
    }

    @Test func aToolWithoutASecondRowClosesItFromTheMenuToo() {
        controller.startDrawing()
        controller.pickTool(.shapes)
        controller.drawing.pick(.eraser)  // As the right-click menu does.
        #expect(!controller.state.showsOptions)
    }

    @Test func escapeFixesAShapeBeforeItLeavesDraw() {
        controller.startDrawing()
        controller.pickTool(.shapes)
        drawStroke()
        #expect(controller.drawing.selected != nil)
        controller.panel.onEscape()
        #expect(controller.drawing.selected == nil)
        #expect(controller.drawing.mode == .drawing)
        #expect(strokeCount == 1)
        controller.panel.onEscape()
        #expect(controller.drawing.mode == .off)
    }

    @Test func aScreenshotNeverShowsTheHandles() {
        controller.startDrawing()
        controller.pickTool(.shapes)
        drawStroke()
        controller.capture(.screen)
        #expect(controller.drawing.selected == nil)
        #expect(strokeCount == 1)
    }

    @Test func theWindowMakesRoomForTheSecondRow() async throws {
        controller.startDrawing()
        try await waitUntil { controller.panel.frame.height == 131 }
        controller.pickTool(.pen)
        #expect(controller.panel.frame.height == 171)  // At once, so the row isn't cut off.
        controller.pickTool(.pen)
        try await waitUntil { controller.panel.frame.height == 131 }
    }

    @Test func theSecondRowClosesForEverythingThatHasNone() {
        controller.startDrawing()
        for action in [{ controller.pickTool(.eraser) }, { controller.useMouse() }] {
            controller.pickTool(.pen)
            if !controller.state.showsOptions { controller.pickTool(.pen) }
            #expect(controller.state.showsOptions)
            action()
            #expect(!controller.state.showsOptions)
        }
        controller.pickTool(.eraser)
        controller.pickTool(.eraser)
        #expect(!controller.state.showsOptions)
    }

    @Test func drawShortcutsAreOffForNow() throws {
        controller.startDrawing()
        let tool = controller.drawing.tool
        drawStroke()
        for event in [try key("h"), try key("w"), try key("\u{7F}", code: 51), try key("z", .command)] {
            #expect(!controller.drawingKey(event))
        }
        #expect(controller.drawing.tool == tool)
        #expect(strokeCount == 1)
        #expect(controller.notchSurface == .screen)
        controller.panel.sendEvent(try key("\u{1B}", code: 53))  // Esc isn't one of them.
        #expect(controller.drawing.mode == .off)
    }

    @Test func otherTabsAreOneClickAwayWhileDrawing() async throws {
        controller.startDrawing()
        controller.useMouse()
        controller.select(.clipboard)
        #expect(controller.state.tab == .clipboard)
        #expect(controller.state.activeTab == .draw)
        controller.select(.draw)
        #expect(controller.state.tab == .draw)
        #expect(controller.drawing.mode == .mouse)  // As it was left.
        controller.select(.capture)
        controller.clickedOutside()
        #expect(!controller.state.isExpanded)
        try await move(to: onNotch)
        #expect(controller.state.tab == .draw)
    }

    @Test func mouseModeLeavesTheNotchLookingNormal() async throws {
        controller.startDrawing()
        controller.clickedOutside()
        #expect(controller.state.isCollapsed)  // The pen shows beside the notch.
        controller.useMouse()
        #expect(controller.state.isHidden)
        #expect(controller.geometry.visibleSize(for: controller.state, layout: .list) == controller.geometry.notch.size)
        #expect(controller.panel.ignoresMouseEvents)
        try await move(to: onNotch)
        #expect(controller.state.tab == .draw)  // Draw is still in use.
        controller.pickTool(.marker)
        controller.clickedOutside()
        #expect(controller.state.isCollapsed)
    }

    @Test func keysPickToolsUndoClearAndSwitchBoards() throws {
        controller.drawing.hasShortcuts = true
        controller.startDrawing()
        controller.panel.sendEvent(try key("h"))
        #expect(controller.drawing.tool == .highlighter)
        drawStroke()
        #expect(controller.panel.performKeyEquivalent(with: try key("z", .command)))
        #expect(strokeCount == 0)
        #expect(controller.panel.performKeyEquivalent(with: try key("Z", [.command, .shift])))
        #expect(strokeCount == 1)
        controller.panel.sendEvent(try key("\u{7F}", code: 51))
        #expect(strokeCount == 0)
        controller.panel.sendEvent(try key("w"))
        #expect(controller.drawing.page(on: 1).surface == .whiteboard)
        #expect(controller.notchSurface == .whiteboard)
        #expect(!controller.drawingKey(try key("q")))
    }

    @Test func typingInTheClipboardNeverPicksATool() throws {
        controller.drawing.hasShortcuts = true
        controller.startDrawing()
        controller.toggleClipboard()
        #expect(!controller.drawingKey(try key("h")))
        controller.startDrawing()
        controller.useMouse()
        #expect(!controller.drawingKey(try key("h")))
    }

    @Test func escapeFromTheClipboardKeepsTheDrawings() throws {
        controller.startDrawing()
        controller.toggleClipboard()
        controller.panel.onEscape()
        #expect(controller.state.isHidden)
        #expect(controller.state.tab == .draw)
        #expect(controller.drawing.mode == .mouse)
        controller.startDrawing()
        controller.panel.onEscape()
        #expect(controller.state.isHidden)
        #expect(controller.drawing.mode == .off)
    }

    @Test func theDrawShortcutStartsThenSwitchesToTheMouseAndBack() {
        controller.toggleDrawing()
        #expect(controller.drawing.mode == .drawing && controller.state.isExpanded)
        controller.toggleDrawing()
        #expect(controller.drawing.mode == .mouse)
        controller.clickedOutside()
        #expect(controller.state.isHidden)
        controller.toggleDrawing()
        #expect(controller.drawing.mode == .drawing)
        #expect(controller.state.isCollapsed)  // Straight back to drawing, without the toolbar in the way.
    }

    @Test func aScreenshotLeavesTheDrawingsAlone() async throws {
        controller.startDrawing()
        drawStroke()
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview }
        #expect(controller.drawing.mode == .drawing)
        #expect(strokeCount == 1)
    }

    // MARK: Screenshots

    /// Waits for the capture, which runs in the background.
    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func screenshotShowsThePreviewThenGoesAway() async throws {
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview }
        #expect(!controller.panel.ignoresMouseEvents)
        #expect(controller.panel.frame.size == NotchGeometry.previewSize)
        controller.clickedOutside()  // Pasting into another app must not close it.
        #expect(controller.state.showsPreview)
        try await waitUntil { controller.state.isHidden }
        #expect(controller.panel.ignoresMouseEvents)
    }

    @Test func pointingAtThePreviewKeepsItOpen() async throws {
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview }
        controller.previewHovered(true)
        #expect(controller.previewEnds == nil)
        try await Task.sleep(for: .milliseconds(700))
        #expect(controller.state.showsPreview)
        controller.previewHovered(false)
        try await waitUntil { controller.state.isHidden }
    }

    @Test func previewStaysUnderAStillPointer() async throws {
        pointer.location = onNotch
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview }
        try await Task.sleep(for: .milliseconds(900))
        #expect(controller.state.showsPreview)
        pointer.location = away
        try await waitUntil { controller.state.isHidden }
    }

    @Test func screenshotWhileDrawingReturnsToDraw() async throws {
        controller.startDrawing()
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview }
        #expect(controller.state.activeTab == .draw)
        try await waitUntil { controller.state.isCollapsed }
        try await move(to: onNotch)
        #expect(controller.state.isExpanded)
        #expect(controller.state.tab == .draw)
    }

    @Test func cancellingShowsNoPreview() async throws {
        shots.chooser.answer = nil
        controller.capture(.area)
        try await waitUntil { shots.chooser.asked == [.area] && !controller.screenshots.isBusy }
        #expect(controller.state.isHidden)
        #expect(controller.clipboard.recent.isEmpty)
    }

    @Test func withoutPermissionTheCaptureTabOpensInstead() async throws {
        shots.capturer.isAllowed = false
        controller.capture(.screen)
        #expect(controller.state.isExpanded)
        #expect(controller.state.tab == .capture)
        #expect(shots.capturer.freezes == 0)
    }

    @Test func aFailedScreenshotSaysSoInTheCaptureTab() async throws {
        shots.capturer.fails = true
        controller.capture(.screen)
        try await waitUntil { controller.state.isExpanded }
        #expect(controller.state.tab == .capture)
        #expect(controller.screenshots.message != nil)
    }

    @Test func retakeRepeatsTheSameMode() async throws {
        controller.capture(.area)
        try await waitUntil { controller.state.showsPreview }
        controller.retakeScreenshot()
        try await waitUntil { shots.chooser.asked == [.area, .area] && controller.state.showsPreview }
    }

    @Test func savingRestartsTheCountdown() async throws {
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview }
        let ends = try #require(controller.previewEnds)
        try await Task.sleep(for: .milliseconds(50))
        controller.saveScreenshot()
        let newEnds = try #require(controller.previewEnds)
        #expect(newEnds > ends)
        #expect(controller.screenshots.last?.savedTo != nil)
    }

    // MARK: Timer

    @Test func aTimedShotWaitsThenShoots() async throws {
        controller.select(.capture)
        controller.capture(.screen, timer: .three)
        #expect(controller.countdown.isRunning)
        #expect(controller.state.isHidden)
        try await Task.sleep(for: .milliseconds(120))
        #expect(shots.capturer.freezes == 0)
        controller.clickedOutside()  // Setting things up is the point of the timer.
        #expect(controller.countdown.isRunning)
        try await waitUntil { controller.state.showsPreview }
        #expect(!controller.countdown.isRunning)
        #expect(shots.capturer.freezes == 1)
    }

    @Test func cancellingTheCountdownTakesNothing() async throws {
        controller.capture(.screen, timer: .three)
        controller.countdown.cancel()
        try await Task.sleep(for: .milliseconds(450))
        #expect(shots.capturer.freezes == 0)
        #expect(controller.state.isHidden)
    }

    @Test func aShortcutDuringTheCountdownTakesOnlyItsOwnShot() async throws {
        controller.capture(.area, timer: .three)
        controller.capture(.screen)
        #expect(!controller.countdown.isRunning)
        try await waitUntil { controller.state.showsPreview }
        try await Task.sleep(for: .milliseconds(400))
        #expect(shots.capturer.freezes == 1)
        #expect(controller.screenshots.last?.mode == .screen)
    }

    @Test func shortcutsIgnoreTheSavedTimer() async throws {
        controller.settings.captureTimer = .ten
        controller.capture(.screen)
        #expect(!controller.countdown.isRunning)
        try await waitUntil { controller.state.showsPreview }
    }

    @Test func retakeWaitsOnlyIfTheFirstShotDid() async throws {
        controller.capture(.screen, timer: .three)
        try await waitUntil { controller.state.showsPreview }
        controller.retakeScreenshot()
        #expect(controller.countdown.isRunning)
        controller.capture(.screen)
        try await waitUntil { controller.state.showsPreview && shots.capturer.freezes == 2 }
        controller.retakeScreenshot()
        #expect(!controller.countdown.isRunning)
    }

    @Test func theNotchDoesNotOpenThePanelDuringTheCountdown() async throws {
        // Real seconds, so a busy Mac doesn't reach the end first.
        let controller = Self.makeController(test: test, shots: shots, pointer: pointer, secondLength: 1)
        controller.capture(.screen, timer: .ten)
        pointer.location = onNotch
        controller.pointerMoved()
        try await Task.sleep(for: .milliseconds(300))
        #expect(controller.countdown.isRunning)
        #expect(!controller.state.isExpanded)
        controller.countdown.cancel()
    }

    @Test func aTimedShotWhileDrawingReturnsToDraw() async throws {
        controller.startDrawing()
        controller.capture(.screen, timer: .three)
        #expect(controller.state.activeTab == .draw)
        try await waitUntil { controller.state.showsPreview }
        try await waitUntil { controller.state.isCollapsed }
        #expect(controller.state.activeTab == .draw)
    }

    @Test func openingTheClipboardEndsTheCountdown() async throws {
        controller.capture(.screen, timer: .three)
        controller.toggleClipboard()
        #expect(!controller.countdown.isRunning)
        #expect(controller.state.tab == .clipboard)
    }

    @Test func countdownCountsWholeSecondsDown() throws {
        let countdown = Countdown()
        countdown.start(5, geometry: controller.geometry, isShown: false) {}
        let ends = try #require(countdown.ends)
        #expect(countdown.secondsLeft(at: ends.addingTimeInterval(-4.5)) == 5)
        #expect(countdown.secondsLeft(at: ends.addingTimeInterval(-0.2)) == 1)
        #expect(countdown.timeLeft(at: ends.addingTimeInterval(-2.5)) == 0.5)
        #expect(countdown.timeLeft(at: ends.addingTimeInterval(3)) == 0)
        countdown.cancel()
    }

    @Test func hoverButtonsDoNotReappearOnTheNextOpen() async throws {
        try await move(to: onNotch)
        controller.clipboard.hovered = UUID()
        try await move(to: away)
        #expect(controller.clipboard.hovered == nil)
    }

    // MARK: A welcome that is waiting

    /// After macOS restarts the app, the pointer can already be on the notch before the welcome appears.
    @Test func theNotchOpensAWelcomeThatIsAboutToAppear() async throws {
        controller.showWelcomeSoon(at: .allow, after: .seconds(5))
        try await move(to: onNotch)
        #expect(controller.state.welcome == .allow)
        #expect(!controller.state.isExpanded)  // The tabs never showed.
    }

    @Test func aWaitingWelcomeOpensByItself() async throws {
        controller.showWelcomeSoon(at: .tools, after: .milliseconds(50))
        for _ in 0..<60 where controller.state.welcome == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(controller.state.welcome == .tools)
    }

    @Test func whatTheUserOpensDuringTheWaitWins() async throws {
        controller.showWelcomeSoon(at: .point, after: .milliseconds(100))
        controller.toggleClipboard()
        try await Task.sleep(for: .milliseconds(1500))  // Long enough for the wait to end, however busy the tests are.
        #expect(controller.state.welcome == nil)
        #expect(controller.state.tab == .clipboard)
        controller.close()
        try await move(to: onNotch)
        #expect(controller.state.welcome == nil)  // It isn't waiting any more.
        #expect(controller.state.isExpanded)
    }

    @Test func theNotchBringsBackAWelcomeThatMadeWayForSystemSettings() async throws {
        controller.showWelcome(at: .allow)
        controller.appCameToFront("com.apple.systempreferences")
        #expect(controller.state.welcome == nil)
        try await move(to: onNotch)
        #expect(controller.state.welcome == .allow)
        #expect(!controller.state.isExpanded)
    }
}
