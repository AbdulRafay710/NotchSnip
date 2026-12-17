import CoreGraphics
import Foundation

/// What is being drawn on: the screen itself, or a board covering it.
enum DrawSurface: CaseIterable {
    case screen, whiteboard, blackboard

    /// The board button goes round: screen, whiteboard, blackboard, screen.
    var next: DrawSurface {
        switch self {
        case .screen: .whiteboard
        case .whiteboard: .blackboard
        case .blackboard: .screen
        }
    }
}

/// Every screen has three pages, and each keeps its own drawings.
struct DrawPage: Hashable {
    let screen: CGDirectDisplayID
    var surface = DrawSurface.screen
}

struct StrokePoint: Equatable {
    /// In points from the top left of the screen.
    var location: CGPoint
    var width: CGFloat
}

/// One thing drawn: a line of ink, or a shape.
struct Stroke: Identifiable, Equatable {
    let id = UUID()
    let tool: DrawTool
    var colour: InkColour { didSet { version = UUID() } }
    var width: CGFloat { didSet { version = UUID() } }
    var shape: DrawnShape? { didSet { version = UUID() } }
    private(set) var points: [StrokePoint] = []
    /// New after every change to a finished stroke, so it's drawn again.
    private(set) var version = UUID()
    private var lastTime: TimeInterval = 0

    init(tool: DrawTool, colour: InkColour, width: CGFloat) {
        self.tool = tool
        self.colour = colour
        self.width = width
    }

    init(shape: DrawnShape, colour: InkColour, width: CGFloat) {
        self.init(tool: .shapes, colour: colour, width: width)
        self.shape = shape
    }

    /// A solid black block. Blurring can sometimes be undone, and this can't.
    init(cover frame: CGRect) {
        self.init(tool: .cover, colour: .black, width: DrawTool.cover.widths.lowerBound)
        shape = DrawnShape(
            kind: .rectangle, fill: .solid, start: frame.origin, end: CGPoint(x: frame.maxX, y: frame.maxY))
    }

    /// Draw and hold: the same ink as a straight line, rectangle or oval, if it was close to one.
    func tidied() -> Stroke? {
        guard let tidy = TidyStroke.points(for: points.map(\.location)) else { return nil }
        let width = points.reduce(0) { $0 + $1.width } / CGFloat(points.count)
        var stroke = self
        stroke.points = tidy.map { StrokePoint(location: $0, width: width) }
        stroke.version = UUID()
        return stroke
    }

    /// Adds a point, unless it's too close to the last one to matter.
    mutating func add(_ location: CGPoint, at time: TimeInterval) {
        guard let last = points.last else {
            lastTime = time
            points = [StrokePoint(location: location, width: tool == .fountainPen ? width * 0.6 : width)]
            return
        }
        let distance = hypot(location.x - last.location.x, location.y - last.location.y)
        guard distance >= 1.5 else { return }
        var pointWidth = width
        if tool == .fountainPen {
            // A mouse has no pressure, so speed stands in for it: slower is thicker.
            let speed = distance / max(time - lastTime, 0.001)
            let target = width * (1 - 0.75 * min(1, speed / 1400))
            pointWidth = last.width + (target - last.width) * 0.25
        }
        lastTime = time
        points.append(StrokePoint(location: location, width: pointWidth))
    }

    /// Whether the eraser at `point` touches it.
    func isTouched(at point: CGPoint, reach: CGFloat) -> Bool {
        let reach = reach + width / 2
        if let shape { return shape.isTouched(at: point, reach: reach) }
        guard points.count > 1 else { return points.contains { distance(from: $0.location, to: point) <= reach } }
        return zip(points, points.dropFirst()).contains {
            distance(from: point, toLine: $0.location, $1.location) <= reach
        }
    }
}

/// Everything drawn, and the way back. It knows nothing about windows or the mouse.
struct Drawings {
    /// What a page looked like before a change. Changes made together share a number.
    private struct Step {
        let number: Int
        let strokes: [Stroke]
    }

    private static let mostSteps = 100

    private var strokes: [DrawPage: [Stroke]] = [:]
    private var undoSteps: [DrawPage: [Step]] = [:]
    private var redoSteps: [DrawPage: [Step]] = [:]
    private var lastNumber = 0

    func strokes(on page: DrawPage) -> [Stroke] { strokes[page] ?? [] }

    mutating func add(_ stroke: Stroke, to page: DrawPage) {
        lastNumber += 1
        change(page, to: strokes(on: page) + [stroke])
    }

    /// Removes every stroke under the eraser. One drag of the eraser is undone in one go,
    /// so only its first hit starts a new step. Returns whether anything was erased.
    mutating func erase(at point: CGPoint, reach: CGFloat, from page: DrawPage, startsStep: Bool) -> Bool {
        let left = strokes(on: page).filter { !$0.isTouched(at: point, reach: reach) }
        guard left.count < strokes(on: page).count else { return false }
        if startsStep {
            lastNumber += 1
            change(page, to: left)
        } else {
            strokes[page] = left
        }
        return true
    }

    /// Swaps a stroke for a changed copy of itself. Like the eraser, one drag starts a single step.
    mutating func update(_ stroke: Stroke, on page: DrawPage, startsStep: Bool) {
        var new = strokes(on: page)
        guard let index = new.firstIndex(where: { $0.id == stroke.id }) else { return }
        new[index] = stroke
        if startsStep {
            lastNumber += 1
            change(page, to: new)
        } else {
            strokes[page] = new
        }
    }

    /// Puts other strokes on a page, as one step.
    mutating func replace(with new: [Stroke], on page: DrawPage) {
        lastNumber += 1
        change(page, to: new)
    }

    var isEmpty: Bool { strokes.values.allSatisfy(\.isEmpty) }

    /// Wipes several pages as one step.
    mutating func clear(_ pages: [DrawPage]) {
        lastNumber += 1
        for page in pages where !strokes(on: page).isEmpty { change(page, to: []) }
    }

    private mutating func change(_ page: DrawPage, to new: [Stroke]) {
        undoSteps[page, default: []].append(Step(number: lastNumber, strokes: strokes(on: page)))
        if undoSteps[page, default: []].count > Self.mostSteps { undoSteps[page]?.removeFirst() }
        redoSteps[page] = []
        strokes[page] = new
    }

    // MARK: Undo

    /// Undo and redo only touch the pages on show, so nothing changes out of sight.
    func canUndo(on pages: [DrawPage]) -> Bool { pages.contains { undoSteps[$0]?.isEmpty == false } }
    func canRedo(on pages: [DrawPage]) -> Bool { pages.contains { redoSteps[$0]?.isEmpty == false } }

    mutating func undo(on pages: [DrawPage]) { Self.step(pages, &lastNumber, &strokes, from: &undoSteps, to: &redoSteps) }
    mutating func redo(on pages: [DrawPage]) { Self.step(pages, &lastNumber, &strokes, from: &redoSteps, to: &undoSteps) }

    /// Takes back the newest change on `pages`, and remembers how to bring it back.
    private static func step(
        _ pages: [DrawPage], _ lastNumber: inout Int, _ strokes: inout [DrawPage: [Stroke]],
        from source: inout [DrawPage: [Step]], to target: inout [DrawPage: [Step]]
    ) {
        guard let newest = pages.compactMap({ source[$0]?.last?.number }).max() else { return }
        lastNumber += 1
        for page in pages where source[page]?.last?.number == newest {
            guard let step = source[page]?.popLast() else { continue }
            target[page, default: []].append(Step(number: lastNumber, strokes: strokes[page] ?? []))
            strokes[page] = step.strokes
        }
    }
}
