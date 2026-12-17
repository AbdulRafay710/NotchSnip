import SwiftUI

/// An icon drawn for this app, for the places where Apple's symbols don't fit. Drawn on a 24 point square.
struct OwnIcon: View {
    static let line = StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)

    var lines = Path()
    var solid = Path()

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 24, y: size.height / 24)
            context.stroke(lines, with: .foreground, style: Self.line)
            context.fill(solid, with: .foreground)
        }
        .frame(width: 17, height: 17)
    }

    /// Turns something drawn pointing straight down, so it points to the bottom left like a pen in a hand.
    private static func turned(around point: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: point.x, y: point.y).rotated(by: .pi / 4).translatedBy(x: -point.x, y: -point.y)
    }

    static let marker: OwnIcon = {
        var lines = Path(), tip = Path()
        lines.addPath(Path(roundedRect: CGRect(x: 8.4, y: 0, width: 7.2, height: 12.6),
                           cornerRadii: RectangleCornerRadii(topLeading: 1.6, topTrailing: 1.6)))
        lines.addLines([CGPoint(x: 8.4, y: 12.6), CGPoint(x: 9.9, y: 16.6), CGPoint(x: 14.1, y: 16.6), CGPoint(x: 15.6, y: 12.6)])
        tip.addLines([CGPoint(x: 9.9, y: 16.6), CGPoint(x: 14.1, y: 16.6), CGPoint(x: 14.1, y: 19.8), CGPoint(x: 9.9, y: 22.9)])
        tip.closeSubpath()
        let turn = turned(around: CGPoint(x: 12, y: 12))
        return OwnIcon(lines: lines.applying(turn), solid: tip.applying(turn))
    }()

    static let fountainPen: OwnIcon = {
        var lines = Path()
        lines.move(to: CGPoint(x: 12, y: 23))
        lines.addCurve(to: CGPoint(x: 6.9, y: 11), control1: CGPoint(x: 9.6, y: 18.6), control2: CGPoint(x: 6.6, y: 15.6))
        lines.addLine(to: CGPoint(x: 9, y: 5.4))
        lines.addLine(to: CGPoint(x: 15, y: 5.4))
        lines.addLine(to: CGPoint(x: 17.1, y: 11))
        lines.addCurve(to: CGPoint(x: 12, y: 23), control1: CGPoint(x: 17.4, y: 15.6), control2: CGPoint(x: 14.4, y: 18.6))
        lines.closeSubpath()
        // The end of the pen that holds the nib, then the slit and its hole.
        lines.addLines([CGPoint(x: 9, y: 5.4), CGPoint(x: 9, y: 1), CGPoint(x: 15, y: 1), CGPoint(x: 15, y: 5.4)])
        lines.addLines([CGPoint(x: 12, y: 22), CGPoint(x: 12, y: 13.6)])
        let hole = Path(ellipseIn: CGRect(x: 10.3, y: 10.1, width: 3.4, height: 3.4))
        let turn = turned(around: CGPoint(x: 12, y: 12))
        return OwnIcon(lines: lines.applying(turn), solid: hole.applying(turn))
    }()

    /// A pencil at the end of the line it's drawing, for the Draw tab.
    static let draw: OwnIcon = {
        let tip = CGPoint(x: 11.4, y: 17.3)
        var pencil = Path()
        pencil.addLines([tip, CGPoint(x: 9.24, y: 13.07), CGPoint(x: 9.24, y: 3.5)])
        pencil.addQuadCurve(to: CGPoint(x: 10.53, y: 2.21), control: CGPoint(x: 9.24, y: 2.21))
        pencil.addLine(to: CGPoint(x: 12.27, y: 2.21))
        pencil.addQuadCurve(to: CGPoint(x: 13.56, y: 3.5), control: CGPoint(x: 13.56, y: 2.21))
        pencil.addLine(to: CGPoint(x: 13.56, y: 13.07))
        pencil.closeSubpath()
        pencil.addLines([CGPoint(x: 9.24, y: 5.71), CGPoint(x: 13.56, y: 5.71)])

        var lines = pencil.applying(turned(around: tip))
        lines.move(to: CGPoint(x: 1.7, y: 8.7))
        lines.addCurve(to: CGPoint(x: 8.3, y: 7.9), control1: CGPoint(x: 3.9, y: 5.3), control2: CGPoint(x: 8.7, y: 4.7))
        lines.addCurve(to: CGPoint(x: 2.3, y: 16.3), control1: CGPoint(x: 7.9, y: 11), control2: CGPoint(x: 2, y: 12.4))
        lines.addCurve(to: CGPoint(x: 11.2, y: 17.5), control1: CGPoint(x: 2.6, y: 20.1), control2: CGPoint(x: 8.3, y: 20.3))
        return OwnIcon(lines: lines)
    }()
}

/// A tool's picture: one of Apple's symbols, or an icon of our own.
struct ToolIcon: View {
    let tool: DrawTool

    var body: some View {
        switch tool {
        case .marker: OwnIcon.marker
        case .fountainPen: OwnIcon.fountainPen
        default: Image(systemName: tool.symbol ?? "pencil")
        }
    }
}
