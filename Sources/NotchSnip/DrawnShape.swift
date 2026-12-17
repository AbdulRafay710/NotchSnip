import CoreGraphics

/// Raw values are saved in the user's settings.
enum ShapeKind: String, CaseIterable {
    case rectangle, oval, line, arrow

    var name: String {
        switch self {
        case .rectangle: "Rectangle"
        case .oval: "Oval"
        case .line: "Line"
        case .arrow: "Arrow"
        }
    }

    var icon: String {
        switch self {
        case .rectangle: "rectangle"
        case .oval: "oval"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        }
    }

    /// Lines and arrows have two ends instead of four corners, and nothing to fill.
    var isLine: Bool { self == .line || self == .arrow }
}

/// Raw values are saved in the user's settings.
enum ShapeFill: String, CaseIterable {
    case outline, seeThrough, solid

    var name: String {
        switch self {
        case .outline: "Outline"
        case .seeThrough: "See-through"
        case .solid: "Solid"
        }
    }
}

/// The resize arrows. Falling goes from the top left to the bottom right.
enum PullDirection { case sideways, upright, falling, rising }

/// A shape's kind, fill and place, in points from the top left of the screen. It's drawn from `start` to `end`.
struct DrawnShape: Equatable {
    let kind: ShapeKind
    var fill: ShapeFill
    var start: CGPoint
    var end: CGPoint

    var frame: CGRect {
        CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// Where the small round handles go: both ends of a line, or the four corners.
    var handles: [CGPoint] {
        kind.isLine ? [start, end] : [start, CGPoint(x: end.x, y: start.y), end, CGPoint(x: start.x, y: end.y)]
    }

    /// Which way the handle facing this one pulls, for the pointer's look. Corners always pull diagonally.
    func pullDirection(from opposite: CGPoint) -> PullDirection {
        let across = (opposite.x == start.x ? end.x : start.x) - opposite.x
        let down = (opposite.y == start.y ? end.y : start.y) - opposite.y
        if kind.isLine, abs(across) > abs(down) * 2.4 { return .sideways }
        if kind.isLine, abs(down) > abs(across) * 2.4 { return .upright }
        return (across > 0) == (down > 0) ? .falling : .rising
    }

    func path(width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        switch kind {
        case .rectangle:
            let corner = min(4, frame.width / 2, frame.height / 2)
            path.addRoundedRect(in: frame, cornerWidth: corner, cornerHeight: corner)
        case .oval: path.addEllipse(in: frame)
        case .line: path.addLines(between: [start, end])
        case .arrow:
            path.addLines(between: [start, end])
            let angle = atan2(end.y - start.y, end.x - start.x)
            let length = min(Self.headLength(width: width), distance(from: start, to: end))
            let sides = [2.6, -2.6].map {
                CGPoint(x: end.x + length * cos(angle + $0), y: end.y + length * sin(angle + $0))
            }
            path.addLines(between: [sides[0], end, sides[1]])
        }
        return path
    }

    static func headLength(width: CGFloat) -> CGFloat { 12 + width * 2.4 }

    /// Whether `point` is on the shape, or inside one that's filled.
    func isTouched(at point: CGPoint, reach: CGFloat) -> Bool {
        if fill != .outline, contains(point) { return true }
        return zip(edge, edge.dropFirst()).contains { distance(from: point, toLine: $0, $1) <= reach }
    }

    func contains(_ point: CGPoint) -> Bool {
        switch kind {
        case .rectangle: frame.contains(point)
        case .oval: CGPath(ellipseIn: frame, transform: nil).contains(point)
        case .line, .arrow: false
        }
    }

    private var edge: [CGPoint] {
        switch kind {
        case .rectangle: handles + [start]
        case .oval: oval(in: frame)
        case .line, .arrow: [start, end]
        }
    }

    func moved(by offset: CGSize) -> DrawnShape {
        var shape = self
        shape.start = CGPoint(x: start.x + offset.width, y: start.y + offset.height)
        shape.end = CGPoint(x: end.x + offset.width, y: end.y + offset.height)
        return shape
    }

    /// With Shift, the point that makes a square, a circle, or a line at a tidy angle.
    static func evenEnd(of kind: ShapeKind, from start: CGPoint, to end: CGPoint) -> CGPoint {
        let x = end.x - start.x, y = end.y - start.y
        guard kind.isLine else {
            let side = max(abs(x), abs(y))
            return CGPoint(x: start.x + (x < 0 ? -side : side), y: start.y + (y < 0 ? -side : side))
        }
        let step = CGFloat.pi / 12, angle = (atan2(y, x) / step).rounded() * step, length = hypot(x, y)
        return CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
    }
}

func distance(from first: CGPoint, to second: CGPoint) -> CGFloat { hypot(second.x - first.x, second.y - first.y) }

func distance(from point: CGPoint, toLine start: CGPoint, _ end: CGPoint) -> CGFloat {
    let line = CGPoint(x: end.x - start.x, y: end.y - start.y)
    let offset = CGPoint(x: point.x - start.x, y: point.y - start.y)
    let length = line.x * line.x + line.y * line.y
    let along = length == 0 ? 0 : min(1, max(0, (offset.x * line.x + offset.y * line.y) / length))
    return hypot(offset.x - along * line.x, offset.y - along * line.y)
}

private func oval(in frame: CGRect) -> [CGPoint] {
    (0...72).map {
        let angle = CGFloat($0) * .pi / 36
        return CGPoint(x: frame.midX + frame.width / 2 * cos(angle), y: frame.midY + frame.height / 2 * sin(angle))
    }
}

/// Draw and hold: works out which shape a rough stroke was meant to be.
enum TidyStroke {
    /// The points of a straight line, rectangle or oval. Nothing if the stroke isn't close to one.
    static func points(for rough: [CGPoint]) -> [CGPoint]? {
        guard let first = rough.first, let last = rough.last else { return nil }
        let length = zip(rough, rough.dropFirst()).reduce(0) { $0 + distance(from: $1.0, to: $1.1) }
        guard length >= 45 else { return nil }
        let gap = distance(from: first, to: last)
        if gap / length > 0.93 { return dense([first, levelled(from: first, to: last)]) }

        var frame = rough.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        let short = min(frame.width, frame.height), long = max(frame.width, frame.height)
        guard gap < length * 0.22, short >= 18 else { return nil }
        if long - short < long * 0.12 {  // Close enough to a square or circle to be meant as one.
            let side = (long + short) / 2
            frame = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
        }
        let corners = [
            CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
            CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY),
            CGPoint(x: frame.minX, y: frame.minY),
        ]
        let round = oval(in: frame)
        let offRectangle = error(of: rough, against: corners) / short, offOval = error(of: rough, against: round) / short
        guard min(offRectangle, offOval) <= 0.13 else { return nil }
        return offRectangle < offOval ? dense(corners) : dense(round, sharp: false)
    }

    /// Lines within four degrees of flat or upright become exactly that.
    private static func levelled(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let x = abs(end.x - start.x), y = abs(end.y - start.y), slope = tan(4 * CGFloat.pi / 180)
        if y < x * slope { return CGPoint(x: end.x, y: start.y) }
        if x < y * slope { return CGPoint(x: start.x, y: end.y) }
        return end
    }

    /// How far the stroke is from an outline, on average.
    private static func error(of points: [CGPoint], against outline: [CGPoint]) -> CGFloat {
        points.reduce(0) { total, point in
            total + (zip(outline, outline.dropFirst()).map { distance(from: point, toLine: $0, $1) }.min() ?? 0)
        } / CGFloat(points.count)
    }

    /// Fills in points along each side. The inks round corners off, unless the corner is repeated.
    private static func dense(_ outline: [CGPoint], sharp: Bool = true) -> [CGPoint] {
        var points: [CGPoint] = []
        for (start, end) in zip(outline, outline.dropFirst()) {
            if sharp, !points.isEmpty { points += [start, start] }
            let steps = max(1, Int(distance(from: start, to: end) / 6))
            points += (0..<steps).map {
                let part = CGFloat($0) / CGFloat(steps)
                return CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
            }
        }
        return points + outline.suffix(1)
    }
}
