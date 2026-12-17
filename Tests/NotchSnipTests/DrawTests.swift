import AppKit
import Testing
@testable import NotchSnip

@Suite struct DrawingsTests {
    let screen = DrawPage(screen: 1)
    let white = DrawPage(screen: 1, surface: .whiteboard)
    let other = DrawPage(screen: 2)

    func line(_ y: CGFloat, tool: DrawTool = .pen, width: CGFloat = 4) -> Stroke {
        var stroke = Stroke(tool: tool, colour: .red, width: width)
        for step in 0...10 { stroke.add(CGPoint(x: CGFloat(step) * 10, y: y), at: Double(step) * 0.01) }
        return stroke
    }

    @Test func appleHasEverySymbolWeUse() {
        for tool in DrawTool.allCases {
            #expect((tool.symbol == nil) == [.marker, .fountainPen].contains(tool), "\(tool.name)")
        }
        for tab in PanelTab.allCases { #expect((tab.symbol == nil) == (tab == .draw), "\(tab.title)") }
        for name in DrawTool.allCases.compactMap(\.symbol) + PanelTab.allCases.compactMap(\.symbol) {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    @MainActor @Test func ourOwnIconsFitTheirSquare() {
        for icon in [OwnIcon.marker, .fountainPen, .draw] {
            let lines = icon.lines.strokedPath(OwnIcon.line).boundingRect
            #expect(CGRect(x: 0, y: 0, width: 24, height: 24).contains(lines.union(icon.solid.boundingRect)), "\(lines)")
        }
    }

    @Test func undoAndRedoStepThroughStrokes() {
        var drawings = Drawings()
        #expect(!drawings.canUndo(on: [screen]))
        let first = line(10), second = line(50)
        drawings.add(first, to: screen)
        drawings.add(second, to: screen)
        drawings.undo(on: [screen])
        #expect(drawings.strokes(on: screen) == [first])
        drawings.undo(on: [screen])
        #expect(drawings.strokes(on: screen).isEmpty)
        #expect(!drawings.canUndo(on: [screen]))
        drawings.redo(on: [screen])
        drawings.redo(on: [screen])
        #expect(drawings.strokes(on: screen) == [first, second])
        #expect(!drawings.canRedo(on: [screen]))
    }

    @Test func aNewStrokeEndsRedo() {
        var drawings = Drawings()
        drawings.add(line(10), to: screen)
        drawings.undo(on: [screen])
        drawings.add(line(50), to: screen)
        #expect(!drawings.canRedo(on: [screen]))
    }

    @Test func pagesKeepTheirOwnDrawingsAndUndo() {
        var drawings = Drawings()
        drawings.add(line(10), to: screen)
        drawings.add(line(20), to: white)
        drawings.undo(on: [screen])  // The whiteboard isn't showing, so it stays.
        #expect(drawings.strokes(on: screen).isEmpty)
        #expect(drawings.strokes(on: white).count == 1)
    }

    @Test func undoTakesTheNewestStrokeOnEitherScreen() {
        var drawings = Drawings()
        drawings.add(line(10), to: screen)
        drawings.add(line(20), to: other)
        drawings.add(line(30), to: screen)
        drawings.undo(on: [screen, other])
        drawings.undo(on: [screen, other])
        #expect(drawings.strokes(on: screen).count == 1)
        #expect(drawings.strokes(on: other).isEmpty)
        drawings.redo(on: [screen, other])
        #expect(drawings.strokes(on: other).count == 1)
        #expect(drawings.strokes(on: screen).count == 1)
    }

    @Test func clearingBothScreensIsOneStep() {
        var drawings = Drawings()
        drawings.add(line(10), to: screen)
        drawings.add(line(20), to: other)
        drawings.clear([screen, other])
        #expect(drawings.strokes(on: screen).isEmpty && drawings.strokes(on: other).isEmpty)
        drawings.undo(on: [screen, other])
        #expect(drawings.strokes(on: screen).count == 1 && drawings.strokes(on: other).count == 1)
        drawings.redo(on: [screen, other])
        #expect(drawings.strokes(on: screen).isEmpty && drawings.strokes(on: other).isEmpty)
    }

    @Test func eraserRemovesWholeStrokesAndOneDragIsOneStep() {
        var drawings = Drawings()
        for y in [10, 50, 90] { drawings.add(line(CGFloat(y)), to: screen) }
        // Between two points, and only near one line.
        let near = drawings.erase(at: CGPoint(x: 45, y: 15), reach: 10, from: screen, startsStep: true)
        let between = drawings.erase(at: CGPoint(x: 45, y: 30), reach: 10, from: screen, startsStep: false)
        let next = drawings.erase(at: CGPoint(x: 45, y: 52), reach: 10, from: screen, startsStep: false)
        #expect(near && !between && next)
        #expect(drawings.strokes(on: screen).count == 1)
        drawings.undo(on: [screen])
        #expect(drawings.strokes(on: screen).count == 3)
    }

    @Test func aThickStrokeIsEasierToTouch() {
        #expect(!line(10, width: 4).isTouched(at: CGPoint(x: 50, y: 30), reach: 10))
        #expect(line(10, width: 24).isTouched(at: CGPoint(x: 50, y: 30), reach: 10))
        var dot = Stroke(tool: .pen, colour: .red, width: 4)
        dot.add(CGPoint(x: 5, y: 5), at: 0)
        #expect(dot.isTouched(at: CGPoint(x: 9, y: 5), reach: 10))
    }

    @Test func pointsTooCloseTogetherAreSkipped() {
        var stroke = Stroke(tool: .pen, colour: .red, width: 4)
        stroke.add(CGPoint(x: 0, y: 0), at: 0)
        stroke.add(CGPoint(x: 0.5, y: 0), at: 0.01)
        stroke.add(CGPoint(x: 5, y: 0), at: 0.02)
        #expect(stroke.points.map(\.location.x) == [0, 5])
    }

    @Test func fountainPenIsThinnerWhenFast() throws {
        var slow = Stroke(tool: .fountainPen, colour: .red, width: 10)
        var fast = slow
        for step in 0...20 {
            slow.add(CGPoint(x: step * 5, y: 0), at: Double(step) * 0.1)
            fast.add(CGPoint(x: step * 5, y: 0), at: Double(step) * 0.002)
        }
        let slowEnd = try #require(slow.points.last).width, fastEnd = try #require(fast.points.last).width
        #expect(slowEnd > 9 && fastEnd < 4 && fastEnd > 0)
        #expect(line(0).points.allSatisfy { $0.width == 4 })
    }
}

@MainActor @Suite struct DrawModelTests {
    func withModel(_ name: String, _ body: (DrawModel, UserDefaults) throws -> Void) throws {
        try withTemporaryDefaults("draw.\(name)") { defaults in
            let model = DrawModel(defaults: defaults)
            model.screens = [DrawScreen(id: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100))]
            try body(model, defaults)
        }
    }

    func stroke(_ model: DrawModel, y: CGFloat = 10) {
        model.press(at: CGPoint(x: 0, y: y), on: 1, time: 0)
        model.drag(to: CGPoint(x: 50, y: y), on: 1, time: 0.1)
        model.release()
    }

    func count(_ model: DrawModel) -> Int { model.drawings.strokes(on: model.page(on: 1)).count }

    @Test func eachToolRemembersItsColourAndThicknessAfterARestart() throws {
        try withModel("remembers") { model, defaults in
            model.pick(.pen)
            model.colour = .green
            model.thickness = 0.8
            model.pick(.highlighter)
            #expect(model.colour == .yellow)
            model.colour = InkColour(hex: 0x123456)

            let again = DrawModel(defaults: defaults)
            #expect(again.mode == .off)
            #expect(again.tool == .highlighter)
            #expect(again.colour.hex == 0x123456)
            again.pick(.pen)
            #expect(again.colour == .green)
            #expect(again.thickness == 0.8)
        }
    }

    @Test func boardButtonGoesRoundAndEachBoardKeepsItsDrawing() throws {
        try withModel("boards") { model, _ in
            model.start()
            stroke(model)
            model.switchBoard(on: 1)
            #expect(model.page(on: 1).surface == .whiteboard)
            #expect(count(model) == 0)
            stroke(model)
            stroke(model, y: 40)
            model.switchBoard(on: 1)
            #expect(model.page(on: 1).surface == .blackboard)
            #expect(count(model) == 0)
            model.switchBoard(on: 1)
            #expect(model.page(on: 1).surface == .screen)
            #expect(count(model) == 1)
            model.switchBoard(on: 1)
            #expect(count(model) == 2)
        }
    }

    @Test func puttingDrawAwayKeepsTheDrawingsButNotTheBoard() throws {
        try withModel("away") { model, _ in
            model.start()
            stroke(model)
            model.switchBoard(on: 1)
            model.stop()
            #expect(model.mode == .off)
            model.start()
            #expect(model.page(on: 1).surface == .screen)
            #expect(count(model) == 1)
        }
    }

    @Test func mouseModeShowsTheAppsAgain() throws {
        try withModel("mouse") { model, _ in
            model.start()
            model.switchBoard(on: 1)
            model.useMouse()
            #expect(model.page(on: 1).surface == .screen)
            model.pick(.brush)
            #expect(model.mode == .drawing)
        }
    }

    @Test func laserAndEraserLeaveNoStroke() throws {
        try withModel("laser") { model, _ in
            model.pick(.laser)
            stroke(model)
            #expect(count(model) == 0 && !model.canUndo)
            model.pick(.pen)
            stroke(model)
            stroke(model, y: 60)
            model.pick(.eraser)
            model.press(at: CGPoint(x: 20, y: 12), on: 1, time: 0)
            model.drag(to: CGPoint(x: 20, y: 60), on: 1, time: 0.1)
            model.release()
            #expect(count(model) == 0)
            model.undo()
            #expect(count(model) == 2)
        }
    }

    @Test func clearNeedsSomethingShowingAndCanBeUndone() throws {
        try withModel("clear") { model, _ in
            model.start()
            #expect(!model.canClear)
            stroke(model)
            model.toggleHidden()
            #expect(!model.canClear)
            model.clear()
            model.toggleHidden()
            #expect(count(model) == 1)
            model.clear()
            #expect(count(model) == 0)
            model.undo()
            #expect(count(model) == 1)
        }
    }

    @Test func drawingWhileHiddenShowsEverythingAgain() throws {
        try withModel("hidden") { model, _ in
            model.start()
            stroke(model)
            model.toggleHidden()
            #expect(model.isHidden)
            stroke(model)
            #expect(!model.isHidden)
        }
    }

    @Test func everyToolHasItsOwnKey() {
        let keys = DrawTool.onScreen.map(\.key) + ["w"]
        #expect(Set(keys).count == keys.count)
    }

    @Test func onlyTheEraserHasNoSecondRow() {
        #expect(DrawTool.allCases.filter { !$0.hasOptions } == [.eraser])
    }

    // MARK: Ink

    /// The middle of a thick line drawn across a small picture.
    func inkColour(_ tool: DrawTool, _ colour: InkColour, on surface: DrawSurface, dark: Bool = false) throws -> NSColor {
        var stroke = Stroke(tool: tool, colour: colour, width: 20)
        for x in stride(from: 0, through: 60, by: 5) { stroke.add(CGPoint(x: x, y: 30), at: Double(x)) }
        var picture: CGImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            picture = InkRenderer.picture(
                of: [stroke], on: surface, area: CGRect(x: 0, y: 0, width: 60, height: 60), scale: 1)
        }
        let image = try #require(picture)
        return try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 30, y: 30))
    }

    @Test func inkKeepsItsColourInDarkMode() throws {
        for dark in [false, true] {
            let black = try inkColour(.pen, .black, on: .screen, dark: dark)
            #expect(black.redComponent < 0.2 && black.alphaComponent > 0.95)
            let white = try inkColour(.pen, .white, on: .screen, dark: dark)
            #expect(white.redComponent > 0.95)
        }
    }

    @Test func blackAndWhiteInkStayVisibleOnTheBoards() throws {
        #expect(try inkColour(.pen, .black, on: .blackboard).redComponent > 0.95)
        #expect(try inkColour(.pen, .white, on: .whiteboard).redComponent < 0.2)
        #expect(try inkColour(.pen, .red, on: .blackboard).redComponent > 0.9)
    }

    @Test func onlyTheHighlighterIsSeeThrough() throws {
        let alpha = try inkColour(.highlighter, .yellow, on: .screen).alphaComponent
        #expect(alpha > 0.3 && alpha < 0.5)
        #expect(try inkColour(.brush, .green, on: .screen).alphaComponent > 0.9)
    }

    @Test func aStrokeLooksTheSameDrawnAloneOrWithTheRest() throws {
        let area = CGRect(x: 0, y: 0, width: 60, height: 60)
        for tool in DrawTool.allCases where tool.hasThickness {
            var under = Stroke(tool: .pen, colour: .red, width: 20)
            for y in stride(from: 0, through: 60, by: 5) { under.add(CGPoint(x: 30, y: y), at: Double(y)) }
            var over = Stroke(tool: tool, colour: .blue, width: 20)
            for x in stride(from: 0, through: 60, by: 5) { over.add(CGPoint(x: x, y: 30), at: Double(x)) }
            let first = InkRenderer.picture(of: [under], on: .screen, area: area, scale: 1)
            let added = try #require(InkRenderer.add([over], to: first, on: .screen, area: area, scale: 1))
            let together = try #require(InkRenderer.picture(of: [under, over], on: .screen, area: area, scale: 1))
            let one = try #require(NSBitmapImageRep(cgImage: added).colorAt(x: 30, y: 30))
            let two = try #require(NSBitmapImageRep(cgImage: together).colorAt(x: 30, y: 30))
            #expect(abs(one.redComponent - two.redComponent) < 0.03, "\(tool)")
            #expect(abs(one.blueComponent - two.blueComponent) < 0.03, "\(tool)")
        }
    }

    @Test func paletteColoursSurviveSaving() {
        for (colour, _) in InkColour.palette { #expect(InkColour(hex: colour.hex) == colour) }
    }
}
