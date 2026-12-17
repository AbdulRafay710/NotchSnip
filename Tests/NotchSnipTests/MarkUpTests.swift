import AppKit
import Testing
@testable import NotchSnip

@MainActor @Suite struct MarkUpTests {
    let shots = TestScreenshots()
    let test = TestClipboard()

    /// The whole 100 × 60 screen, in a View window that's never shown, ready to be drawn on.
    private func openWindow(_ model: ScreenshotModel, _ clipboard: ClipboardModel) async throws -> ViewerWindow {
        _ = NSApplication.shared
        _ = await model.take(.screen, clipboard: clipboard)
        let window = ViewerWindow(
            shot: try #require(model.last), model: model, clipboard: clipboard, defaults: test.defaults)
        window.layoutIfNeeded()
        return window
    }

    private func can(_ window: ViewerWindow, _ step: MarkUp.Step) -> Bool { window.pane.markUp?.steps.contains(step) == true }

    /// A solid rectangle, drawn over the top left of the picture.
    private func drawRectangle(_ window: ViewerWindow, _ colour: InkColour = .green, to end: CGPoint = CGPoint(x: 30, y: 20)) throws {
        let markUp = try #require(window.pane.markUp), drawing = markUp.drawing
        markUp.pickTool(.shapes)
        drawing.pick(ShapeFill.solid)
        drawing.colour = colour
        drawing.press(at: CGPoint(x: 10, y: 5), on: 0, time: 0)
        drawing.drag(to: end, on: 0, time: 0.1)
        drawing.release()
    }

    private func image(_ shot: Screenshot) throws -> CGImage { try #require(NSBitmapImageRep(data: shot.png)?.cgImage) }

    @Test func doneReplacesTheShotEverywhereAndUndoBringsItBack() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard), original = window.shot
        try drawRectangle(window, InkColour(hex: 0x00FF00))
        await window.applyMarkUp()

        let marked = try image(window.shot)
        #expect(window.pane.markUp?.strokes.isEmpty == true && window.pane.markUp?.isDrawing == false)
        #expect(window.shot.size == original.size)
        #expect(marked.width == 200 && marked.height == 120)
        #expect(colour(of: marked, x: 40, y: 24) == "green")  // Twice the pixels, at the same place from the top left.
        #expect(colour(of: marked, x: 90, y: 24) == "red")
        #expect(colour(of: marked, x: 40, y: 100) == "blue")
        #expect(model.last?.id == window.shot.id)
        #expect(clipboard.recent.map(\.content) == [.image(png: window.shot.png)])
        #expect(test.pasteboard.data(forType: .png) == window.shot.png)

        window.take(.undo)
        #expect(window.shot.id == original.id)
        #expect(clipboard.recent.map(\.content) == [.image(png: original.png)])
        #expect(test.pasteboard.data(forType: .png) == original.png)

        #expect(can(window, .redo) && !can(window, .undo))
        window.take(.redo)
        #expect(window.shot.id == model.last?.id)
        #expect(colour(of: try image(window.shot), x: 40, y: 24) == "green")
        #expect(test.pasteboard.data(forType: .png) == window.shot.png)
        #expect(!can(window, .redo))
    }

    @Test func nothingDrawsUntilAToolIsPicked() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        let canvas = try #require(window.pane.canvas), markUp = try #require(window.pane.markUp)
        let middle = CGPoint(x: canvas.frame.midX, y: canvas.frame.midY)
        #expect(!markUp.isDrawing && !markUp.showsOptions)
        #expect(canvas.hitTest(middle) == nil)
        markUp.pickPens()
        #expect(markUp.isDrawing && markUp.showsOptions)
        #expect(canvas.hitTest(middle) === canvas)
        window.cancelOperation(nil)  // Esc puts the tool down, and keeps the window.
        #expect(canvas.hitTest(middle) == nil && window.pane.markUp != nil)
    }

    @Test func cancelAndDoneAppearWithTheFirstMarkAndGoWithTheLast() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        #expect(window.saveButton.window != nil && window.doneButton.window == nil)
        #expect(!can(window, .undo) && !can(window, .redo) && !can(window, .clear))
        try drawRectangle(window)
        #expect(window.saveButton.window == nil && window.doneButton.window != nil && window.cancelButton.window != nil)
        #expect(can(window, .undo) && can(window, .clear))
        window.take(.undo)
        #expect(window.saveButton.window != nil && window.doneButton.window == nil)
        window.take(.redo)
        window.take(.clear)
        #expect(window.pane.markUp?.strokes.isEmpty == true && window.saveButton.window != nil)
        window.take(.undo)  // Clear can be undone.
        #expect(window.pane.markUp?.strokes.count == 1)
    }

    @Test func copyPutsThePictureBackOnTheClipboard() async throws {
        let clipboard = test.makeModel()
        let window = try await openWindow(shots.makeModel(), clipboard)
        test.copy("something else")
        window.copyButton.performClick(nil)
        #expect(test.pasteboard.data(forType: .png) == window.shot.png)
        #expect(window.copyButton.title == "Copied")
        #expect(clipboard.recent.count == 1)  // The same shot isn't kept twice.
        try drawRectangle(window)
        #expect(window.copyButton.window == nil)  // Done copies marks.
        await window.applyMarkUp()
        #expect(window.copyButton.window != nil && window.copyButton.title == "Copy")
    }

    /// The controller gives the keyboard back then. Without it, the user's next ⌘V went nowhere.
    @Test func closingTellsTheController() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        var closes = 0
        window.onClose = { closes += 1 }
        window.cancelOperation(nil)
        #expect(closes == 1)
    }

    @Test func textAndCropWaitForTheMarks() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        try drawRectangle(window)
        window.start(.crop)
        window.start(.text)
        #expect(window.picture.crop == nil && !window.showsText)
        #expect(window.pane.markUp?.strokes.count == 1)
    }

    @Test func pickingAToolLeavesTheCropAndClickingCropAgainDoesToo() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        window.start(.crop)
        #expect(window.picture.crop != nil && window.pane.markUp?.job == .crop && window.pane.canvas?.isHidden == true)
        window.pane.markUp?.pickPens()
        #expect(window.picture.crop == nil && window.pane.markUp?.job == nil && window.pane.canvas?.isHidden == false)
        #expect(window.pane.markUp?.isDrawing == true)
        window.start(.crop)
        #expect(window.pane.markUp?.isDrawing == false)
        window.start(.crop)
        #expect(window.picture.crop == nil)
    }

    @Test func newMarksAfterUndoEndTheRedo() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        try drawRectangle(window)
        await window.applyMarkUp()
        window.take(.undo)
        let original = window.shot
        try drawRectangle(window)
        #expect(!can(window, .redo))  // It would throw the new mark away.
        await window.applyMarkUp()
        #expect(!can(window, .redo))
        window.take(.undo)
        #expect(window.shot.id == original.id)
    }

    @Test func aPinnedOriginalStays() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard), original = window.shot
        clipboard.togglePin(try #require(clipboard.recent.first))
        try drawRectangle(window)
        await window.applyMarkUp()
        #expect(clipboard.pinned.map(\.content) == [.image(png: original.png)])
        #expect(clipboard.recent.map(\.content) == [.image(png: window.shot.png)])
    }

    @Test func aSavedFileNeverChanges() async throws {
        let model = shots.makeModel()
        let window = try await openWindow(model, test.makeModel())
        window.saveButton.performClick(nil)
        let first = try #require(window.shot.savedTo), data = try Data(contentsOf: first)
        try drawRectangle(window)
        await window.applyMarkUp()
        #expect(window.saveButton.title == "Save")
        window.saveButton.performClick(nil)
        #expect(window.shot.savedTo != first)
        #expect(try Data(contentsOf: first) == data)
    }

    @Test func cancelOrDoneWithoutMarksChangesNothing() async throws {
        let clipboard = test.makeModel()
        let window = try await openWindow(shots.makeModel(), clipboard), original = window.shot
        try drawRectangle(window)
        window.cancelButton.performClick(nil)
        #expect(window.pane.markUp?.strokes.isEmpty == true)  // Cancelled marks don't come back.
        await window.applyMarkUp()
        #expect(window.shot.id == original.id)
        #expect(clipboard.recent.count == 1)
    }

    @Test func escNeverThrowsMarksAway() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        try drawRectangle(window)
        let drawing = try #require(window.pane.markUp?.drawing)
        #expect(drawing.selected != nil)
        window.cancelOperation(nil)  // The shape's handles go first.
        #expect(drawing.selected == nil)
        window.cancelOperation(nil)
        #expect(window.pane.markUp?.strokes.count == 1)
        #expect(window.pane.markUp?.isDrawing == false)  // Only the tool was put down.
        window.cancelOperation(nil)
        #expect(window.pane.markUp?.strokes.count == 1)
        window.cancelButton.performClick(nil)
        window.cancelOperation(nil)
        #expect(window.pane.markUp == nil)  // With nothing to lose, it closes the window.
    }

    @Test func commandZUndoesMarksInsteadOfTheWholeChange() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        try drawRectangle(window)
        await window.applyMarkUp()
        let marked = window.shot
        try drawRectangle(window)
        func press(_ flags: NSEvent.ModifierFlags) throws {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
            #expect(window.performKeyEquivalent(with: event))
        }
        try press(.command)
        #expect(window.pane.markUp?.strokes.isEmpty == true)
        #expect(window.shot.id == marked.id)
        try press([.command, .shift])
        #expect(window.pane.markUp?.strokes.count == 1)
    }

    @Test func toolsAreRememberedApartFromTheScreens() throws {
        let screen = DrawModel(defaults: test.defaults)
        screen.pick(.brush)
        let first = MarkUp(size: CGSize(width: 10, height: 10), scale: 1, defaults: test.defaults)
        #expect(first.drawing.tool == .pen)
        first.pickTool(.shapes)
        let again = MarkUp(size: CGSize(width: 10, height: 10), scale: 1, defaults: test.defaults)
        #expect(again.drawing.tool == .shapes)
        #expect(DrawModel(defaults: test.defaults).tool == .brush)
    }

    @Test func clickingAToolAgainOpensAndClosesItsOptions() {
        let markUp = MarkUp(size: CGSize(width: 10, height: 10), scale: 1, defaults: test.defaults)
        markUp.pickPens()
        #expect(markUp.showsOptions)
        markUp.pickPens()
        #expect(!markUp.showsOptions)
        markUp.pickPens()
        #expect(markUp.showsOptions)
        markUp.pickPen(.crayon)
        markUp.pickTool(.eraser)
        #expect(!markUp.showsOptions)  // It has none.
        markUp.pickTool(.shapes)
        #expect(markUp.showsOptions)
        markUp.pickTool(.shapes)
        #expect(!markUp.showsOptions)
        markUp.pickPens()
        #expect(markUp.drawing.tool == .crayon && markUp.showsOptions)
    }

    @Test func theWindowHasRoomForTheToolsAndTheirOptions() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        window.fitPicture(in: CGSize(width: 1400, height: 900))
        window.layoutIfNeeded()
        #expect(window.contentView?.frame.size == ViewerWindow.smallestSize)
        // The canvas lies exactly over the picture, beside the tools.
        let canvas = try #require(window.pane.canvas), picture = window.picture
        #expect(canvas.frame == picture.convert(picture.pictureFrame, to: canvas.superview))
        #expect(canvas.convert(canvas.bounds, to: window.pane).minX >= ViewerPane.border.left)
        #expect(canvas.zoom == 1)
        #expect(window.pane.markUp?.isNarrow == false)
        // The pill fits below the title bar.
        let pill = try #require(window.pane.subviews.first { $0.frame.width == ViewerPane.pillWidth })
        #expect(pill.frame.minY >= 8 && pill.frame.maxY <= window.contentLayoutRect.height)
    }

    @Test func thePictureStaysStillWhileCropping() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        let before = window.picture.pictureFrame
        window.start(.crop)
        window.layoutIfNeeded()
        #expect(window.picture.pictureFrame == before)
    }

    @Test func aPictureShownSmallerIsDrawnOnInItsOwnPoints() throws {
        let markUp = MarkUp(size: CGSize(width: 1000, height: 600), scale: 2, defaults: test.defaults)
        let canvas = MarkUpCanvas(markUp: markUp)
        canvas.frame = CGRect(x: 0, y: 0, width: 500, height: 300)
        markUp.pickTool(.shapes)
        canvas.refresh()
        #expect(canvas.zoom == 0.5)
        let window = NSWindow(contentRect: canvas.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(canvas)
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: CGPoint(x: x, y: 300 - y), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        canvas.mouseDown(with: try mouse(.leftMouseDown, 50, 40))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, 200, 100))
        canvas.mouseUp(with: try mouse(.leftMouseUp, 200, 100))
        #expect(markUp.strokes.first?.shape?.frame == CGRect(x: 100, y: 80, width: 300, height: 120))
        // Handles keep their reach on the screen, so it's twice as far in the picture.
        #expect(markUp.drawing.shapeSpot(at: CGPoint(x: 400 + 18, y: 200), on: 0) != nil)
        #expect(markUp.drawing.shapeSpot(at: CGPoint(x: 400 + 30, y: 200), on: 0) == nil)
    }

    @Test func marksKeepThePicturesOwnColours() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(try #require(CGColor(colorSpace: space, components: [1, 0, 0, 1])))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let picture = try #require(context.makeImage())
        let marked = try #require(InkRenderer.draw([], over: picture, size: CGSize(width: 8, height: 8)))
        #expect(marked.colorSpace?.name == CGColorSpace.displayP3)
        #expect(marked.dataProvider?.data as Data? == picture.dataProvider?.data as Data?)
    }
}
