import AppKit
import Testing
@testable import NotchSnip

@MainActor @Suite struct HideTests {
    let shots = TestScreenshots()
    let test = TestClipboard()
    /// Two details on the 100 × 60 picture, as if macOS had read them.
    private let first = CGRect(x: 10, y: 5, width: 30, height: 10), second = CGRect(x: 60, y: 40, width: 30, height: 10)

    private func makeMarkUp(_ find: @escaping () async throws -> [CGRect]) async -> MarkUp {
        let markUp = MarkUp(size: CGSize(width: 100, height: 60), scale: 2, defaults: test.defaults, findDetails: find)
        markUp.pickTool(.cover)
        await wait { markUp.details != .looking }
        return markUp
    }

    private func wait(until isDone: () -> Bool) async {
        for _ in 0..<200 where !isDone() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func openWindow(_ model: ScreenshotModel, _ clipboard: ClipboardModel) async throws -> ViewerWindow {
        _ = NSApplication.shared
        _ = await model.take(.screen, clipboard: clipboard)
        let window = ViewerWindow(
            shot: try #require(model.last), model: model, clipboard: clipboard, defaults: test.defaults)
        window.findDetails = { [first, second] _ in [first, second] }
        return window
    }

    /// Covers everything found, and presses Done.
    private func coverAll(_ window: ViewerWindow) async throws {
        let markUp = try #require(window.pane.markUp)
        markUp.pickTool(.cover)
        await wait { markUp.details != .looking }
        markUp.coverAll()
        await window.applyMarkUp()
    }

    // MARK: Finding

    @Test func findsEmailsAndPhoneNumbersInALine() {
        func found(_ line: String) -> [String] { PrivateDetails.ranges(in: line).map { String(line[$0]) } }
        #expect(found("Write to jane.doe@example.com or call (555) 010-4477.") == ["jane.doe@example.com", "(555) 010-4477"])
        #expect(found("Support +1 555 010 9921") == ["+1 555 010 9921"])
        #expect(found("See https://example.com on Tuesday, 14:30. Total $1,249.00") == [])
        #expect(found("") == [])
    }

    /// macOS shrinks large pictures before reading them, and missed most small text on a big screen.
    @Test(arguments: [CGSize(width: 2560, height: 1440), CGSize(width: 1512, height: 982), CGSize(width: 900, height: 2000)])
    func everyEmailIsWholeInSomePiece(size: CGSize) {
        let pieces = PrivateDetails.pieces(of: size), whole = CGRect(origin: .zero, size: size)
        #expect(pieces.allSatisfy { whole.contains($0) })
        let emails = stride(from: 0, through: size.width - 390, by: 45).flatMap { x in
            stride(from: 0, through: size.height - 40, by: 15).map { CGRect(x: x, y: $0, width: 390, height: 40) }
        }
        #expect(emails.allSatisfy { email in pieces.dropFirst().contains { $0.contains(email) } })
    }

    @Test func aSmallPictureIsReadOnce() {
        #expect(PrivateDetails.pieces(of: CGSize(width: 600, height: 400)) == [CGRect(x: 0, y: 0, width: 600, height: 400)])
    }

    @Test func boxesFoundTwiceBecomeOneButNeighbouringLinesStayApart() {
        let half = CGRect(x: 0, y: 0, width: 60, height: 10), other = CGRect(x: 40, y: 1, width: 60, height: 10)
        let nextLine = CGRect(x: 0, y: 9, width: 60, height: 10)
        #expect(PrivateDetails.merged([half, other]) == [CGRect(x: 0, y: 0, width: 100, height: 11)])
        #expect(PrivateDetails.merged([half, nextLine]).count == 2)
    }

    // MARK: Covering

    @Test func clickingCoversOneAndClickingAgainRemovesIt() async {
        let markUp = await makeMarkUp { [first, second] in [first, second] }
        #expect(markUp.uncovered == [first, second] && markUp.covers.isEmpty)  // Nothing is covered by itself.
        let inside = CGPoint(x: 20, y: 10)
        markUp.click(at: inside)
        #expect(markUp.uncovered == [second])
        #expect(markUp.canClick(at: inside))
        markUp.click(at: inside)
        #expect(markUp.uncovered == [first, second])
        #expect(!markUp.canClick(at: CGPoint(x: 50, y: 30)))
    }

    @Test func coverAllAndRemoveAllAreOneStepEachAndKeepDrawings() async {
        let markUp = await makeMarkUp { [first, second] in [first, second] }
        markUp.drawing.pick(.pen)
        markUp.drawing.press(at: CGPoint(x: 50, y: 30), on: 0, time: 0)
        markUp.drawing.release()
        markUp.pickTool(.cover)
        markUp.coverAll()
        #expect(markUp.uncovered.isEmpty && markUp.covers.count == 2)
        markUp.drawing.undo()
        #expect(markUp.covers.isEmpty && markUp.strokes.count == 1)
        markUp.drawing.redo()
        markUp.removeCovers()
        #expect(markUp.strokes.map(\.tool) == [.pen])
    }

    @Test func draggingCoversAnythingElse() async {
        let markUp = await makeMarkUp { [first] in [first] }
        markUp.drawing.press(at: CGPoint(x: 12, y: 6), on: 0, time: 0)
        markUp.drawing.drag(to: CGPoint(x: 30, y: 14), on: 0, time: 0.1)
        markUp.drawing.release()
        #expect(markUp.uncovered == [first])  // It only covers part of the email.
        #expect(markUp.drawing.selected == nil)  // Covers have no handles.
        markUp.drawing.press(at: CGPoint(x: 8, y: 4), on: 0, time: 1)
        markUp.drawing.drag(to: CGPoint(x: 42, y: 16), on: 0, time: 1.1)
        markUp.drawing.release()
        #expect(markUp.uncovered.isEmpty)
    }

    @Test func failingToLookStillAllowsCoversByHand() async {
        let markUp = await makeMarkUp { throw CancellationError() }
        #expect(markUp.details == .failed)
        markUp.drawing.press(at: CGPoint(x: 10, y: 10), on: 0, time: 0)
        markUp.drawing.drag(to: CGPoint(x: 50, y: 30), on: 0, time: 0.1)
        markUp.drawing.release()
        #expect(markUp.covers.count == 1)
    }

    @Test func onlyLooksWhenHidingIsPickedAndOnlyOnce() async {
        var looks = 0
        let markUp = MarkUp(size: CGSize(width: 10, height: 10), scale: 1, defaults: test.defaults) { looks += 1; return [] }
        #expect(markUp.details == .unknown)
        markUp.pickTool(.cover)
        markUp.pickTool(.cover)
        markUp.pickPens()
        markUp.pickTool(.cover)
        await wait { markUp.details != .looking }
        #expect(looks == 1)
    }

    @Test func theScreensToolsDoNotIncludeHiding() {
        #expect(!DrawTool.onScreen.contains(.cover))
        #expect(DrawTool.onScreen.count == DrawTool.allCases.count - 1)
    }

    // MARK: Done

    @Test func coveredPartsAreSolidInTheCopy() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard)
        try await coverAll(window)
        let picture = try #require(NSBitmapImageRep(data: window.shot.png))
        let black = try #require(picture.colorAt(x: 50, y: 20))
        for box in [first, second] {
            let shows = (Int(box.minX * 2)..<Int(box.maxX * 2)).contains { x in
                (Int(box.minY * 2)..<Int(box.maxY * 2)).contains { picture.colorAt(x: x, y: $0) != black }
            }
            #expect(!shows)
        }
        #expect(black.redComponent < 0.15 && black.alphaComponent == 1)
        #expect(clipboard.recent.map(\.content) == [.image(png: window.shot.png)])
        #expect(!window.pane.isWarning)  // No other copy is left.
    }

    @Test func warnsWhenASavedFileStillShowsIt() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        window.saveButton.performClick(nil)
        try await coverAll(window)
        #expect(window.pane.isWarning)
        window.saveButton.performClick(nil)
        #expect(window.pane.isWarning)  // The older file is still there.
        window.take(.undo)
        #expect(!window.pane.isWarning)
    }

    @Test func warnsWhenAPinStillShowsIt() async throws {
        let clipboard = test.makeModel()
        let window = try await openWindow(shots.makeModel(), clipboard)
        clipboard.togglePin(try #require(clipboard.recent.first))
        try await coverAll(window)
        #expect(window.pane.isWarning)
    }

    @Test func drawingWithoutCoversNeverWarns() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        window.saveButton.performClick(nil)
        let drawing = try #require(window.pane.markUp?.drawing)
        drawing.pick(.pen)
        drawing.press(at: CGPoint(x: 50, y: 30), on: 0, time: 0)
        drawing.release()
        await window.applyMarkUp()
        #expect(!window.pane.isWarning)
    }

    // MARK: Text

    /// A window on a picture that says "Hello notch board". Reading it uses the real Live Text.
    private func openText(_ clipboard: ClipboardModel) async throws -> ViewerWindow {
        let size = CGSize(width: 500, height: 200)
        let picture = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1000, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        picture.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        NSColor.white.setFill()
        CGRect(origin: .zero, size: size).fill()
        ("Hello notch board" as NSString).draw(
            at: CGPoint(x: 40, y: 80), withAttributes: [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        shots.capturer.desktop = FrozenDesktop(
            screens: [FrozenScreen(frame: CGRect(origin: .zero, size: size), image: try #require(picture.cgImage))], windows: [])
        return try await openWindow(shots.makeModel(), clipboard)
    }

    @Test func textCanBeCopiedWholeOrInPart() async throws {
        let clipboard = test.makeModel()
        let window = try await openText(clipboard)
        await window.showText()
        let view = try #require(window.pane.textView)
        window.copyButton.performClick(nil)
        #expect(test.pasteboard.string(forType: .string) == "Hello notch board")
        view.selectedRanges = [try #require(view.text.range(of: "notch"))]
        window.copyButton.performClick(nil)
        #expect(test.pasteboard.string(forType: .string) == "notch")
        #expect(clipboard.recent.count == 1)  // History is off, so only the screenshot is in it.
        window.start(.text)  // Clicking Text again leaves it.
        #expect(!window.showsText && window.pane.textView == nil && window.copyButton.title == "Copy")
    }

    @Test func aPictureWithoutTextSaysSoAndEscLeaves() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        await window.showText()
        #expect(window.showsText && window.pane.textView == nil)
        #expect(window.copyButton.window == nil)
        window.cancelOperation(nil)
        #expect(!window.showsText)
    }

    @Test func leavingWhileReadingShowsNothingLater() async throws {
        let window = try await openText(test.makeModel())
        let reading = Task { await window.showText() }
        await wait { window.showsText }
        window.cancelOperation(nil)
        await reading.value
        #expect(window.pane.textView == nil && !window.showsText)
    }
}
