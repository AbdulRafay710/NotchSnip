import AppKit
import Testing
@testable import NotchSnip

@Suite struct DrawnShapeTests {
    let box = DrawnShape(
        kind: .rectangle, fill: .outline, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 110, y: 60))

    func shape(_ kind: ShapeKind, _ fill: ShapeFill = .outline) -> DrawnShape {
        DrawnShape(kind: kind, fill: fill, start: box.start, end: box.end)
    }

    @Test func onlyFilledShapesAreTouchedInside() {
        let middle = CGPoint(x: 60, y: 35), edge = CGPoint(x: 60, y: 11), corner = CGPoint(x: 13, y: 13)
        #expect(!shape(.rectangle).isTouched(at: middle, reach: 5))
        #expect(shape(.rectangle).isTouched(at: edge, reach: 5))
        #expect(shape(.rectangle, .seeThrough).isTouched(at: middle, reach: 5))
        #expect(shape(.oval, .solid).isTouched(at: middle, reach: 5))
        #expect(!shape(.oval, .solid).isTouched(at: corner, reach: 5))  // The oval isn't in its frame's corner.
        #expect(shape(.arrow, .solid).isTouched(at: middle, reach: 5))  // On the line itself.
        #expect(!shape(.line, .solid).isTouched(at: CGPoint(x: 100, y: 20), reach: 5))
    }

    @Test func handlesShowWhichWayTheyPull() {
        #expect(box.handles.map { box.pullDirection(from: $0) } == [.falling, .rising, .falling, .rising])
        func line(to end: CGPoint) -> PullDirection {
            DrawnShape(kind: .line, fill: .outline, start: .zero, end: end).pullDirection(from: .zero)
        }
        #expect(line(to: CGPoint(x: -90, y: 10)) == .sideways)
        #expect(line(to: CGPoint(x: 10, y: 90)) == .upright)
        #expect(line(to: CGPoint(x: -90, y: -80)) == .falling)
        #expect(line(to: CGPoint(x: 90, y: -80)) == .rising)
    }

    @Test func shiftMakesSquaresAndTidyAngles() {
        let start = CGPoint(x: 100, y: 100)
        #expect(DrawnShape.evenEnd(of: .oval, from: start, to: CGPoint(x: 160, y: 80)) == CGPoint(x: 160, y: 40))
        let flat = DrawnShape.evenEnd(of: .line, from: start, to: CGPoint(x: 200, y: 105))
        #expect(abs(flat.y - 100) < 0.001)
        let slanted = DrawnShape.evenEnd(of: .arrow, from: start, to: CGPoint(x: 150, y: 152))
        #expect(abs((slanted.x - 100) - (slanted.y - 100)) < 0.001)
    }

    // MARK: Draw and hold

    /// A hand that shakes a little, the same way every time.
    func shaky(_ points: [CGPoint]) -> [CGPoint] {
        points.enumerated().map { CGPoint(x: $1.x + 2 * sin(Double($0) * 1.7), y: $1.y + 2 * cos(Double($0) * 2.3)) }
    }

    func path(_ corners: [CGPoint]) -> [CGPoint] {
        zip(corners, corners.dropFirst()).flatMap { start, end in
            (0..<20).map {
                let part = Double($0) / 20
                return CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
            }
        } + corners.suffix(1)
    }

    @Test func aRoughLineBecomesStraightAndLevel() throws {
        let tidy = try #require(TidyStroke.points(for: shaky(path([CGPoint(x: 0, y: 50), CGPoint(x: 300, y: 58)]))))
        #expect(Set(tidy.map(\.y)).count == 1)
        let steep = try #require(TidyStroke.points(for: path([.zero, CGPoint(x: 100, y: 100)])))
        #expect(steep.allSatisfy { abs($0.x - $0.y) < 0.001 })
    }

    @Test func aRoughRectangleGetsCorners() throws {
        let corners = [
            CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 4), CGPoint(x: 197, y: 90), CGPoint(x: 2, y: 88), CGPoint(x: 1, y: 3),
        ]
        let tidy = try #require(TidyStroke.points(for: shaky(path(corners))))
        let xs = tidy.map(\.x), ys = tidy.map(\.y)
        let left = try #require(xs.min()), right = try #require(xs.max())
        let top = try #require(ys.min()), bottom = try #require(ys.max())
        #expect(tidy.allSatisfy { [left, right].contains($0.x) || [top, bottom].contains($0.y) })
        #expect(tidy.contains(CGPoint(x: right, y: bottom)))
        #expect(right - left > 190 && bottom - top > 85)
    }

    @Test func aRoughCircleBecomesRound() throws {
        let rough = (0...60).map {
            let angle = Double($0) * 0.103
            return CGPoint(x: 100 + 50 * cos(angle), y: 100 + 53 * sin(angle))
        }
        let tidy = try #require(TidyStroke.points(for: shaky(rough)))
        let reaches = tidy.map { distance(from: $0, to: CGPoint(x: 100, y: 100)) }
        #expect(try #require(reaches.max()) - (try #require(reaches.min())) < 4)
    }

    @Test func otherStrokesAreLeftAlone() {
        let wave = (0...80).map { CGPoint(x: Double($0) * 4, y: 40 * sin(Double($0) * 0.4)) }
        #expect(TidyStroke.points(for: wave) == nil)
        #expect(TidyStroke.points(for: [CGPoint(x: 5, y: 5)]) == nil)
        #expect(TidyStroke.points(for: path([.zero, CGPoint(x: 20, y: 0)])) == nil)  // Too short to judge.
        let corner = path([.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)])
        #expect(TidyStroke.points(for: corner) == nil)
    }
}

@MainActor @Suite struct ShapeDrawingTests {
    func withModel(_ body: (DrawModel, UserDefaults) throws -> Void) throws {
        try withTemporaryDefaults("ShapeDrawingTests.\(UUID())") { defaults in
            let model = DrawModel(defaults: defaults)
            model.screens = [DrawScreen(id: 1, frame: CGRect(x: 0, y: 0, width: 800, height: 600))]
            model.start()
            model.pick(.shapes)
            try body(model, defaults)
        }
    }

    func drag(_ model: DrawModel, _ start: CGPoint, _ end: CGPoint, even: Bool = false) {
        model.press(at: start, on: 1, time: 0)
        model.drag(to: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2), on: 1, time: 0.1, even: even)
        model.drag(to: end, on: 1, time: 0.2, even: even)
        model.release()
    }

    func strokes(_ model: DrawModel) -> [Stroke] { model.drawings.strokes(on: model.page(on: 1)) }

    @Test func aNewShapeKeepsItsHandlesUntilTheNextClickElsewhere() throws {
        try withModel { model, _ in
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 150))
            #expect(model.selected?.shape.frame == CGRect(x: 100, y: 100, width: 100, height: 50))
            drag(model, CGPoint(x: 400, y: 400), CGPoint(x: 450, y: 450))
            #expect(strokes(model).count == 2)
            #expect(model.selected?.shape.start == CGPoint(x: 400, y: 400))
            model.press(at: CGPoint(x: 700, y: 20), on: 1, time: 1)
            model.release()  // A click alone leaves nothing.
            #expect(strokes(model).count == 2)
            #expect(model.selected == nil)
        }
    }

    @Test func handlesResizeAndTheInsideMovesEachAsOneStep() throws {
        try withModel { model, _ in
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 150))
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 80, y: 90))  // The first corner.
            #expect(model.selected?.shape.frame == CGRect(x: 80, y: 90, width: 120, height: 60))
            drag(model, CGPoint(x: 140, y: 120), CGPoint(x: 150, y: 140))
            #expect(model.selected?.shape.frame == CGRect(x: 90, y: 110, width: 120, height: 60))
            #expect(strokes(model).count == 1)
            model.undo()
            #expect(model.selected?.shape.frame == CGRect(x: 80, y: 90, width: 120, height: 60))
            model.undo()
            model.undo()
            #expect(strokes(model).isEmpty)
            #expect(model.selected == nil)
        }
    }

    @Test func anArrowKeepsItsDirectionWhenAnEndIsPulled() throws {
        try withModel { model, _ in
            model.pick(.arrow)
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100))
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 50, y: 160))
            #expect(model.selected?.shape.start == CGPoint(x: 50, y: 160))
            #expect(model.selected?.shape.end == CGPoint(x: 200, y: 100))
        }
    }

    @Test func shiftKeepsAShapeEven() throws {
        try withModel { model, _ in
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 130), even: true)
            #expect(model.selected?.shape.frame.size == CGSize(width: 100, height: 100))
        }
    }

    @Test func stylesChangeTheNewestShapeAndAreRemembered() throws {
        try withModel { model, defaults in
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 150))
            model.pick(.seeThrough)
            model.colour = .green
            model.thickness = 1
            let shape = try #require(strokes(model).first)
            #expect(shape.shape?.fill == .seeThrough)
            #expect(shape.colour == .green)
            #expect(shape.width == 14)
            model.pick(.oval)  // For the next one, so it lets go.
            #expect(model.selected == nil)
            model.colour = .blue
            #expect(strokes(model).first?.colour == .green)

            let restarted = DrawModel(defaults: defaults)
            #expect(restarted.shapeKind == .oval)
            #expect(restarted.shapeFill == .seeThrough)
            #expect(restarted.tool == .shapes)
        }
    }

    @Test func everythingElseLetsGoOfTheShape() throws {
        try withModel { model, _ in
            for action in [
                { model.pick(DrawTool.pen) }, { model.useMouse() }, { model.toggleHidden() }, { model.stop() },
                { model.switchBoard(on: 1) }, { model.letGo() },
            ] {
                model.start()
                model.pick(DrawTool.shapes)
                drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 150))
                #expect(model.selected != nil)
                action()
                model.pick(DrawTool.shapes)
                #expect(model.selected == nil)
                model.clear()
            }
        }
    }

    @Test func eraserAndClearWorkOnShapes() throws {
        try withModel { model, _ in
            drag(model, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 150))
            model.pick(.eraser)
            drag(model, CGPoint(x: 150, y: 125), CGPoint(x: 152, y: 125))  // Inside an outline, so nothing.
            #expect(strokes(model).count == 1)
            drag(model, CGPoint(x: 150, y: 90), CGPoint(x: 150, y: 110))
            #expect(strokes(model).isEmpty)
            model.undo()
            #expect(strokes(model).count == 1)
            model.clear()
            #expect(strokes(model).isEmpty)
        }
    }

    @Test func holdingStillTidiesAndUndoBringsTheRoughOneBack() throws {
        try withModel { model, _ in
            model.pick(.crayon)
            model.press(at: CGPoint(x: 10, y: 50), on: 1, time: 0)
            for step in 1...40 {
                model.drag(to: CGPoint(x: 10 + step * 5, y: 50 + step % 3), on: 1, time: Double(step) * 0.01)
            }
            let rough = try #require(model.live?.stroke.points)
            model.holdStill()
            model.drag(to: CGPoint(x: 300, y: 300), on: 1, time: 1)  // Letting go often moves the pointer a little.
            model.release()
            #expect(strokes(model).count == 1)
            #expect(Set(try #require(strokes(model).first).points.map(\.location.y)).count == 1)
            #expect(strokes(model).first?.tool == .crayon)
            model.undo()
            #expect(strokes(model).first?.points == rough)
            model.undo()
            #expect(strokes(model).isEmpty)
        }
    }

    @Test func holdingStillDoesNothingToOtherTools() throws {
        try withModel { model, _ in
            model.press(at: .zero, on: 1, time: 0)
            model.drag(to: CGPoint(x: 100, y: 3), on: 1, time: 0.1)
            model.holdStill()
            #expect(model.live?.stroke.shape?.end == CGPoint(x: 100, y: 3))
            model.release()
        }
    }

    @Test func theDrawingWindowOnlyTakesTheKeyboardWhileDrawing() throws {
        try withModel { model, _ in
            let window = CanvasWindow(screen: model.screens[0], model: model, canvases: DrawCanvases(model: model))
            #expect(window.canBecomeKey)  // macOS shows our pointers only then.
            model.useMouse()
            #expect(!window.canBecomeKey)  // Typing belongs to the user's app.
        }
    }

    // MARK: Pictures

    func colour(at point: CGPoint, of stroke: Stroke, on surface: DrawSurface = .screen) throws -> NSColor {
        let area = CGRect(x: 0, y: 0, width: 120, height: 80)
        let picture = try #require(InkRenderer.picture(of: [stroke], on: surface, area: area, scale: 2))
        return try #require(NSBitmapImageRep(cgImage: picture).colorAt(x: Int(point.x * 2), y: Int(point.y * 2)))
    }

    @Test func fillsLookRightAndColoursSwapOnBoards() throws {
        func box(_ fill: ShapeFill, _ colour: InkColour = .blue) -> Stroke {
            Stroke(
                shape: DrawnShape(
                    kind: .rectangle, fill: fill, start: CGPoint(x: 20, y: 10), end: CGPoint(x: 100, y: 50)),
                colour: colour, width: 4)
        }
        let middle = CGPoint(x: 60, y: 30), edge = CGPoint(x: 60, y: 10), outside = CGPoint(x: 60, y: 70)
        #expect(try colour(at: middle, of: box(.outline)).alphaComponent == 0)
        #expect(abs(try colour(at: middle, of: box(.seeThrough)).alphaComponent - 0.28) < 0.02)
        #expect(try colour(at: middle, of: box(.solid)).alphaComponent == 1)
        #expect(try colour(at: edge, of: box(.outline)).alphaComponent == 1)
        #expect(try colour(at: outside, of: box(.solid)).alphaComponent == 0)  // The right way up.
        #expect(try colour(at: middle, of: box(.solid, .black), on: .blackboard).redComponent > 0.95)
    }
}
