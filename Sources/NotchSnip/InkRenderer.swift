import AppKit
import PencilKit

/// Turns strokes into pictures with Apple's inks. Apple's drawing canvas doesn't exist on the Mac, but its inks do.
@MainActor
enum InkRenderer {
    /// `area` is in points from the top left of the screen.
    static func picture(of strokes: [Stroke], on surface: DrawSurface, area: CGRect, scale: CGFloat) -> CGImage? {
        add(strokes, to: nil, on: surface, area: area, scale: scale)
    }

    /// Draws `strokes` over a picture of the earlier ones, which is quicker than drawing them all again.
    static func add(
        _ strokes: [Stroke], to earlier: CGImage?, on surface: DrawSurface, area: CGRect, scale: CGFloat
    ) -> CGImage? {
        let width = Int((area.width * scale).rounded()), height = Int((area.height * scale).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        if let earlier { context.draw(earlier, in: whole) }
        for layer in layers(of: strokes) {
            if let stroke = layer.first, let shape = stroke.shape {
                draw(shape, like: stroke, on: surface, in: context, area: area, scale: scale)
                continue
            }
            let drawing = PKDrawing(strokes: layer.map { ink($0, on: surface) })
            if let picture = picture(of: drawing, area: area, scale: scale) { context.draw(picture, in: whole) }
        }
        return context.makeImage()
    }

    /// A copy of a screenshot with strokes on it. It keeps the screenshot's own pixels and colours.
    static func draw(_ strokes: [Stroke], over picture: CGImage, size: CGSize) -> CGImage? {
        let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        let space = picture.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space, size.width > 0,
            let marks = Self.picture(
                of: strokes, on: .screen, area: CGRect(origin: .zero, size: size), scale: whole.width / size.width),
            let context = CGContext(
                data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(picture, in: whole)
        context.draw(marks, in: whole)
        return context.makeImage()
    }

    private static func draw(
        _ shape: DrawnShape, like stroke: Stroke, on surface: DrawSurface, in context: CGContext, area: CGRect,
        scale: CGFloat
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        // Shapes count from the top left, and pictures from the bottom left.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        let path = shape.path(width: stroke.width), colour = stroke.colour.visible(on: surface).nsColor
        if shape.fill != .outline, !shape.kind.isLine {
            context.setFillColor(colour.withAlphaComponent(shape.fill == .solid ? 1 : 0.28).cgColor)
            context.addPath(path)
            context.fillPath()
        }
        context.setStrokeColor(colour.cgColor)
        context.setLineWidth(stroke.width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(path)
        context.strokePath()
    }

    /// The part of the screen a stroke covers, with room for rough edges.
    static func area(of stroke: Stroke) -> CGRect {
        if let shape = stroke.shape {
            let room = DrawnShape.headLength(width: stroke.width) + stroke.width
            return shape.frame.insetBy(dx: -room, dy: -room).integral
        }
        let dots = stroke.points.map(\.location)
        guard let first = dots.first else { return .null }
        let line = dots.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }
        return line.insetBy(dx: -stroke.width - 8, dy: -stroke.width - 8).integral
    }

    /// Brush and marker ink would mix with the strokes under them, and change colour when the stroke ends.
    /// Drawing those on their own keeps the colour you picked. Shapes aren't ink, so they're drawn alone too.
    private static func layers(of strokes: [Stroke]) -> [[Stroke]] {
        strokes.reduce(into: []) { layers, stroke in
            if let previous = layers.last?.last, !previous.tool.standsAlone, !stroke.tool.standsAlone {
                layers[layers.count - 1].append(stroke)
            } else {
                layers.append([stroke])
            }
        }
    }

    /// In dark mode, Apple's inks swap black and white. The light look keeps colours as they are.
    private static func picture(of drawing: PKDrawing, area: CGRect, scale: CGFloat) -> CGImage? {
        var picture: CGImage?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            picture = drawing.image(from: area, scale: scale).cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return picture
    }

    private static func ink(_ stroke: Stroke, on surface: DrawSurface) -> PKStroke {
        let points = stroke.points.map {
            PKStrokePoint(
                location: $0.location, timeOffset: 0, size: CGSize(width: $0.width, height: $0.width), opacity: 1,
                force: 1, azimuth: .pi / 4, altitude: .pi / 2)
        }
        var colour = stroke.colour.visible(on: surface).nsColor
        if stroke.tool == .highlighter { colour = colour.withAlphaComponent(0.4) }
        // The same seed each time, or the crayon's grain would flicker while drawing.
        let seed = UInt32(truncatingIfNeeded: stroke.id.hashValue)
        return PKStroke(
            ink: PKInk(stroke.tool.ink, color: colour),
            path: PKStrokePath(controlPoints: points, creationDate: .distantPast), randomSeed: seed)
    }
}

extension DrawTool {
    fileprivate var standsAlone: Bool { [.brush, .marker, .shapes, .cover].contains(self) }

    fileprivate var ink: PKInk.InkType {
        switch self {
        case .fountainPen: .fountainPen
        case .brush: .watercolor
        case .crayon: .crayon
        case .marker: .marker
        case .pen, .highlighter, .laser, .eraser, .shapes, .cover: .monoline
        }
    }
}
