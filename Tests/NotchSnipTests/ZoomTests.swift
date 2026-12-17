import AppKit
import Testing
@testable import NotchSnip

/// The picture's place under Apple's scroll view, without a window.
@MainActor @Suite struct PictureScrollerTests {
    let space = CGRect(x: 0, y: 0, width: 400, height: 300)

    private func scroller(_ size: CGSize = CGSize(width: 800, height: 400)) -> PictureScroller {
        _ = NSApplication.shared
        let scroller = PictureScroller()
        scroller.fit(size, in: space)
        return scroller
    }

    @Test func startsWithTheWholePictureInTheMiddle() {
        #expect(scroller().pictureFrame == CGRect(x: 0, y: 50, width: 400, height: 200))
        #expect(scroller(CGSize(width: 100, height: 60)).pictureFrame.size == CGSize(width: 100, height: 60))  // Never grows by itself.
        #expect(!scroller().isZoomed)
    }

    @Test func whatsUnderTheFingersStaysThere() {
        let scroller = scroller(), point = CGPoint(x: 100, y: 150)  // A quarter along, and halfway up.
        for level in [2.0, 3.5, 6] {
            scroller.zoom(to: level, around: point)
            let frame = scroller.pictureFrame
            #expect(abs((point.x - frame.minX) / frame.width - 0.25) < 0.001)
            #expect(abs((point.y - frame.minY) / frame.height - 0.5) < 0.001)
        }
    }

    @Test func staysBetweenTheWholePictureAndEightTimes() {
        let scroller = scroller(), whole = scroller.pictureFrame
        scroller.zoom(to: 50, around: CGPoint(x: 30, y: 80))
        #expect(scroller.level == 8)
        scroller.zoom(to: 0.2, around: CGPoint(x: 30, y: 80))
        #expect(!scroller.isZoomed && scroller.pictureFrame == whole)
    }

    @Test func draggingStopsAtTheEdgesAndComesStraightBack() {
        let scroller = scroller(), whole = scroller.pictureFrame
        scroller.drag(by: CGSize(width: 50, height: 50))
        #expect(scroller.pictureFrame == whole)  // It has nowhere to go.
        scroller.zoom(to: 2, around: CGPoint(x: 200, y: 150))
        scroller.drag(by: CGSize(width: 5000, height: 5000))
        // A scroll view counts from the top, so this is the bottom left corner.
        #expect(scroller.pictureFrame.minX == 0 && scroller.pictureFrame.maxY == 300)
        scroller.drag(by: CGSize(width: -30, height: 0))
        #expect(scroller.pictureFrame.minX == -30 && scroller.pictureFrame.maxY == 300)
    }

    @Test func aSideWithRoomLeftStaysInTheMiddle() {
        let scroller = scroller(CGSize(width: 400, height: 50))
        scroller.zoom(to: 3, around: CGPoint(x: 20, y: 140))
        #expect(scroller.pictureFrame.midY == 150)
    }

    @Test func aLargerWindowKeepsTheSamePartInTheMiddle() {
        let scroller = scroller()
        scroller.zoom(to: 4, around: CGPoint(x: 100, y: 150))
        let middle = { (200 * scroller.frame.width / 400 - scroller.pictureFrame.minX) / scroller.pictureFrame.width }
        let before = middle()
        scroller.fit(CGSize(width: 800, height: 400), in: CGRect(x: 0, y: 0, width: 600, height: 450))
        #expect(scroller.level == 4 && scroller.pictureFrame.width == 2400)
        #expect(abs(middle() - before) < 0.001)
    }
}

/// Which gestures reach Apple's scroll view. What it does with them can't be tested here: it needs a running app.
@MainActor @Suite struct GestureTests {
    private final class Scroller: PictureScroller {
        var pinches = 0, moves = 0
        override func magnify(with event: NSEvent) { pinches += 1 }
        override func scrollWheel(with event: NSEvent) { moves += 1 }
    }

    private let scroller: Scroller

    init() {
        _ = NSApplication.shared
        scroller = Scroller()
        scroller.fit(CGSize(width: 400, height: 300), in: CGRect(x: 0, y: 0, width: 400, height: 300))
    }

    /// What a trackpad sends: 1 is the start, 2 a change and 4 the end.
    private func pinch(_ phase: Int64) throws -> NSEvent {
        let event = try #require(CGEvent(source: nil))
        event.type = try #require(CGEventType(rawValue: 29))
        event.setIntegerValueField(try #require(CGEventField(rawValue: 110)), value: 8)
        event.setIntegerValueField(try #require(CGEventField(rawValue: 132)), value: phase)
        return try #require(NSEvent(cgEvent: event))
    }

    /// A mouse's wheel has no phases.
    private func slide(_ phase: Int64 = 0, glide: Int64 = 0) throws -> NSEvent {
        let event = try #require(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 10, wheel2: -6, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: glide)
        return try #require(NSEvent(cgEvent: event))
    }

    @Test func aPinchThatMetAStrokeWaitsForTheNextOne() throws {
        scroller.pinch(try pinch(1), isBusy: false)
        scroller.pinch(try pinch(2), isBusy: false)
        #expect(scroller.pinches == 2)
        scroller.pinch(try pinch(2), isBusy: true)
        scroller.pinch(try pinch(2), isBusy: false)  // The stroke is over, but this is still the same pinch.
        #expect(scroller.pinches == 2)
        scroller.pinch(try pinch(4), isBusy: false)  // Without its end, the picture could stay stretched.
        #expect(scroller.pinches == 3)
        scroller.pinch(try pinch(1), isBusy: false)
        #expect(scroller.pinches == 4)
    }

    @Test func slidingNeedsAZoomedPictureAndNoStroke() throws {
        for event in [try slide(1), try slide(2), try slide()] { scroller.move(event, isBusy: false) }
        #expect(scroller.moves == 0)
        scroller.zoom(to: 3, around: CGPoint(x: 200, y: 150))
        for event in [try slide(1), try slide(2), try slide(4), try slide(glide: 1)] { scroller.move(event, isBusy: false) }
        #expect(scroller.moves == 4)
        scroller.move(try slide(glide: 2), isBusy: true)  // A stroke starts while it glides.
        scroller.move(try slide(glide: 2), isBusy: false)
        #expect(scroller.moves == 4)
        scroller.move(try slide(), isBusy: true)
        scroller.move(try slide(), isBusy: false)
        #expect(scroller.moves == 5)
    }

    @Test func aStretchedPictureStaysInTheMiddleAndOffTheTools() {
        let room = CGSize(width: 400, height: 300)
        // Pinched smaller, with the fingers in a corner.
        #expect(PictureScroller.keep(CGRect(x: 90, y: 70, width: 300, height: 200), in: room) == CGRect(x: 50, y: 50, width: 300, height: 200))
        // Larger, with an edge that came inside.
        #expect(PictureScroller.keep(CGRect(x: 30, y: -500, width: 800, height: 600), in: room).origin == CGPoint(x: 0, y: -300))
        let fine = CGRect(x: -100, y: -120, width: 800, height: 600)
        #expect(PictureScroller.keep(fine, in: room) == fine)
    }
}

/// Pinches only reach the app in front, so the View window makes NotchSnip that app and then hands back.
@MainActor @Suite struct FrontAppTests {
    /// Pretend apps: NotchSnip is 1, and the user is in 7.
    @MainActor final class Desk {
        var front: pid_t? = 7
        lazy var app = FrontApp(own: 1, current: { self.front }, activate: { self.front = $0 })
    }

    @Test func theUsersAppComesBack() {
        let desk = Desk()
        desk.app.take()
        #expect(desk.front == 1)
        desk.app.take()  // Every click asks again, which mustn't forget the user's app.
        desk.app.giveBack()
        #expect(desk.front == 7)
    }

    @Test func leavesTheUserWhereTheyWentThemselves() {
        let desk = Desk()
        desk.app.take()
        desk.front = 9
        desk.app.giveBack()
        #expect(desk.front == 9)
        desk.app.take()
        desk.app.giveBack()
        #expect(desk.front == 9)
    }

    /// Over a full-screen app, macOS puts that app in front when the pointer reaches the notch. The picture used to close.
    @Test func pointingAtTheNotchOnlyBorrowsTheFront() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first).frame
        let desk = Desk()
        var pointer = CGPoint(x: screen.midX, y: screen.maxY)
        let viewer = ScreenshotViewer(front: desk.app, pointer: { pointer })
        desk.app.take()
        desk.front = 7
        viewer.lostFocus()
        viewer.checkPointer()
        #expect(desk.front == 7)  // Not while the pointer is there, or the two would take turns.
        pointer.y = screen.midY
        viewer.checkPointer()
        #expect(desk.front == 1)
    }

    @Test func aClickInTheMenuBarIsTheUsersChoice() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first).frame
        // macOS may report the click before the lost keyboard, or after it.
        for clickFirst in [true, false] {
            let desk = Desk()
            var pointer = CGPoint(x: screen.minX + 60, y: screen.maxY - 5)
            let viewer = ScreenshotViewer(front: desk.app, pointer: { pointer })
            desk.app.take()
            desk.front = 7
            if clickFirst { viewer.clickedElsewhere() }
            viewer.lostFocus()
            if !clickFirst { viewer.clickedElsewhere() }
            pointer.y = screen.midY
            viewer.checkPointer()
            #expect(desk.front == 7)
        }
    }

    @Test func aClickInTheWindowAsksForTheFront() throws {
        _ = NSApplication.shared
        let shots = TestScreenshots(), test = TestClipboard()
        let picture = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 10, pixelsHigh: 10, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let shot = Screenshot(
            mode: .screen, takenAt: .now, png: try #require(picture.representation(using: .png, properties: [:])),
            size: CGSize(width: 10, height: 10), thumbnail: NSImage())
        let window = ViewerWindow(shot: shot, model: shots.makeModel(), clipboard: test.makeModel(), defaults: test.defaults)
        var clicks = 0
        window.onClick = { clicks += 1 }
        window.sendEvent(try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: CGPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        #expect(clicks == 1)
    }
}

@MainActor @Suite struct ViewerZoomTests {
    let shots = TestScreenshots()
    let test = TestClipboard()

    /// The whole 100 × 60 screen, in a View window that's never shown.
    private func openWindow() async throws -> ViewerWindow {
        _ = NSApplication.shared
        let model = shots.makeModel(), clipboard = test.makeModel()
        _ = await model.take(.screen, clipboard: clipboard)
        let window = ViewerWindow(shot: try #require(model.last), model: model, clipboard: clipboard, defaults: test.defaults)
        window.layoutIfNeeded()
        return window
    }

    /// A point of the picture, counted from its top left, in the window.
    private func place(_ x: CGFloat, _ y: CGFloat, in window: ViewerWindow) -> CGPoint {
        let frame = window.picture.convert(window.picture.pictureFrame, to: nil)
        let scale = frame.width / window.shot.size.width
        return CGPoint(x: frame.minX + x * scale, y: frame.maxY - y * scale)
    }

    private func mouse(
        _ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1, in window: ViewerWindow
    ) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    private func drag(_ view: NSView, from start: CGPoint, to end: CGPoint, in window: ViewerWindow) throws {
        view.mouseDown(with: try mouse(.leftMouseDown, start, in: window))
        view.mouseDragged(with: try mouse(.leftMouseDragged, end, in: window))
        view.mouseUp(with: try mouse(.leftMouseUp, end, in: window))
    }

    private func near(_ first: CGRect?, _ second: CGRect) -> Bool {
        guard let first else { return false }
        return abs(first.minX - second.minX) < 0.01 && abs(first.minY - second.minY) < 0.01
            && abs(first.maxX - second.maxX) < 0.01 && abs(first.maxY - second.maxY) < 0.01
    }

    @Test func marksLandUnderThePointer() async throws {
        let window = try await openWindow(), canvas = try #require(window.pane.canvas), markUp = try #require(window.pane.markUp)
        window.pane.zoom(to: 8, around: place(70, 20, in: window))
        #expect(canvas.zoom == 8)
        #expect(canvas.frame == window.picture.convert(window.picture.pictureFrame, to: canvas.superview))
        markUp.pickTool(.shapes)
        try drag(canvas, from: place(60, 15, in: window), to: place(80, 25, in: window), in: window)
        #expect(near(markUp.strokes.first?.shape?.frame, CGRect(x: 60, y: 15, width: 20, height: 10)))
        // A handle is as easy to grab as before, so its reach is smaller in the picture.
        #expect(markUp.drawing.shapeSpot(at: CGPoint(x: 80.5, y: 25), on: 0) != nil)
        #expect(markUp.drawing.shapeSpot(at: CGPoint(x: 86, y: 25), on: 0) == nil)  // Reachable without the zoom.

        // The marks keep their place when the whole picture is back.
        window.pane.zoom(to: 1, around: place(70, 20, in: window))
        #expect(canvas.zoom == 1)
        #expect(near(markUp.strokes.first?.shape?.frame, CGRect(x: 60, y: 15, width: 20, height: 10)))
    }

    @Test func theEraserOnlyTakesWhatItsRingTouches() async throws {
        let window = try await openWindow(), canvas = try #require(window.pane.canvas), markUp = try #require(window.pane.markUp)
        markUp.pickTool(.shapes)
        markUp.drawing.pick(.line)
        try drag(canvas, from: place(20, 10, in: window), to: place(20, 50, in: window), in: window)
        markUp.pickTool(.eraser)
        window.pane.zoom(to: 8, around: place(25, 30, in: window))
        try drag(canvas, from: place(28, 30, in: window), to: place(28, 31, in: window), in: window)
        #expect(markUp.strokes.count == 1)  // Near enough without the zoom, but not at eight times.
        try drag(canvas, from: place(20, 30, in: window), to: place(20, 31, in: window), in: window)
        #expect(markUp.strokes.isEmpty)
    }

    @Test func aStrokeIsntBentByZoomingHalfway() async throws {
        let window = try await openWindow(), canvas = try #require(window.pane.canvas), markUp = try #require(window.pane.markUp)
        markUp.pickPens()
        canvas.mouseDown(with: try mouse(.leftMouseDown, place(50, 30, in: window), in: window))
        window.pane.zoom(to: 4, around: place(50, 30, in: window))
        #expect(!window.pane.scroller.isZoomed)
        canvas.mouseUp(with: try mouse(.leftMouseUp, place(50, 30, in: window), in: window))
        window.pane.zoom(to: 4, around: place(50, 30, in: window))
        #expect(window.pane.scroller.isZoomed)
    }

    @Test func theCropBoxFollowsThePointer() async throws {
        let window = try await openWindow()
        window.start(.crop)
        window.pane.zoom(to: 8, around: place(100, 60, in: window))  // The bottom right corner.
        window.layoutIfNeeded()
        try drag(window.picture, from: place(100, 60, in: window), to: place(90, 50, in: window), in: window)
        #expect(near(window.picture.crop?.box, CGRect(x: 0, y: 10, width: 90, height: 50)))  // Counted from the bottom left.
    }

    @Test func thePictureStaysOffTheToolsAndTheTitleBar() async throws {
        let window = try await openWindow(), canvas = try #require(window.pane.canvas), markUp = try #require(window.pane.markUp)
        markUp.pickPens()
        window.pane.zoom(to: 8, around: place(50, 30, in: window))
        let stage = try #require(canvas.superview)
        #expect(canvas.frame.width > stage.bounds.width && stage.clipsToBounds)
        #expect(stage.frame.minX == ViewerPane.border.left)
        #expect(stage.frame.maxY == window.contentLayoutRect.height - ViewerPane.border.top)
        #expect(window.pane.hitTest(CGPoint(x: stage.frame.midX, y: stage.frame.midY)) === canvas)
        // The canvas reaches this far, but out of sight.
        #expect(window.pane.hitTest(CGPoint(x: stage.frame.minX - 4, y: 30)) !== canvas)
    }

    @Test func theTitleShowsTheZoomAndCopiesStayWhole() async throws {
        let window = try await openWindow()
        let title = { window.pane.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.first }
        #expect(title() == "Screenshot · 100 × 60")
        window.pane.zoom(to: 2.5, around: place(50, 30, in: window))
        #expect(title() == "Screenshot · 100 × 60 · 250%")
        window.copyButton.performClick(nil)
        #expect(test.pasteboard.data(forType: .png) == window.shot.png)
    }

    @Test func croppingShowsTheWholeNewPicture() async throws {
        let window = try await openWindow()
        window.pane.zoom(to: 4, around: place(50, 30, in: window))
        window.start(.crop)
        window.picture.crop?.drag(.init(x: 1, y: 0), from: CGRect(x: 0, y: 0, width: 100, height: 60), by: CGSize(width: -50, height: 0))
        #expect(window.pane.scroller.isZoomed)
        await window.applyCrop()
        #expect(window.shot.size.width == 50 && !window.pane.scroller.isZoomed)
        window.pane.zoom(to: 4, around: place(20, 30, in: window))
        window.take(.undo)
        #expect(window.shot.size.width == 100 && !window.pane.scroller.isZoomed)
    }

    @Test func aDoubleClickZoomsButNotWhileDrawingOrCropping() async throws {
        let window = try await openWindow()
        var jumps = 0
        window.picture.onDoubleClick = { _ in jumps += 1 }
        let middle = place(50, 30, in: window)
        // To whatever is under the pointer, because a window that was never shown ignores clicks.
        let click = { (clicks: Int) in
            let view = try #require(window.pane.hitTest(middle))
            view.mouseDown(with: try mouse(.leftMouseDown, middle, clicks: clicks, in: window))
            view.mouseUp(with: try mouse(.leftMouseUp, middle, clicks: clicks, in: window))
        }
        try click(1)
        #expect(jumps == 0)
        try click(2)
        #expect(jumps == 1)
        try click(3)
        #expect(jumps == 1)
        try click(4)  // The second half of another quick double-click.
        #expect(jumps == 2)
        window.pane.markUp?.pickTool(.pen)
        try click(2)
        #expect(jumps == 2)
        window.pane.markUp?.putDown()
        window.pane.markUp?.drawing.clear()
        window.start(.crop)
        #expect(window.picture.crop != nil)
        try click(2)
        #expect(jumps == 2)
    }

    private func press(_ key: String, _ flags: NSEvent.ModifierFlags = .command, in window: ViewerWindow) throws -> Bool {
        window.performKeyEquivalent(with: try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)))
    }

    @Test func theKeysZoomInAndOut() async throws {
        let window = try await openWindow(), scroller = window.pane.scroller
        let arrives = { (level: CGFloat) in
            for _ in 0..<200 where abs(scroller.level - level) > 0.001 { try await Task.sleep(for: .milliseconds(10)) }
            return abs(scroller.level - level) <= 0.001
        }
        #expect(try press("=", in: window))
        #expect(try press("+", [.command, .shift], in: window))  // Right after it, so it counts from where that was going.
        #expect(try await arrives(2.25))
        #expect(try press("-", in: window))
        #expect(try await arrives(1.5))
        #expect(try press("0", in: window))
        #expect(try await arrives(1))
        #expect(try press("-", in: window))
        #expect(try await arrives(1))
    }

    @Test func draggingMovesAZoomedPictureWithNoToolInHand() async throws {
        let window = try await openWindow(), whole = window.picture.pictureFrame
        try drag(window.picture, from: place(50, 30, in: window), to: place(60, 35, in: window), in: window)
        #expect(window.picture.pictureFrame == whole)
        window.pane.zoom(to: 8, around: place(50, 30, in: window))
        let before = window.picture.pictureFrame, start = place(50, 30, in: window)
        try drag(window.picture, from: start, to: CGPoint(x: start.x + 20, y: start.y - 12), in: window)
        let after = window.picture.pictureFrame
        #expect(abs(after.minX - before.minX - 20) < 0.01 && abs(after.minY - before.minY + 12) < 0.01)
        #expect(window.pane.canvas?.frame == window.picture.convert(after, to: window.pane.canvas?.superview))
    }

    @Test func thePictureWaitsForAStrokeBeforeItMoves() async throws {
        let window = try await openWindow(), canvas = try #require(window.pane.canvas), markUp = try #require(window.pane.markUp)
        markUp.pickPens()
        window.pane.zoom(to: 8, around: place(50, 30, in: window))
        let before = canvas.frame, start = place(50, 30, in: window)
        canvas.mouseDown(with: try mouse(.leftMouseDown, start, in: window))
        window.pane.scroller.drag(by: CGSize(width: 15, height: 0))  // As if it was still springing back.
        window.layoutIfNeeded()
        #expect(canvas.frame == before)
        canvas.mouseUp(with: try mouse(.leftMouseUp, start, in: window))
        window.layoutIfNeeded()
        #expect(abs(canvas.frame.minX - before.minX - 15) < 0.01)
    }
}
