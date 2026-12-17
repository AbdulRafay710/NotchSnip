import SwiftUI

/// The panel's left, bottom and right edges. The top is left open, where it meets the notch.
struct UOutline: Shape {
    var radius: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
            tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: radius)
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
            tangent2End: CGPoint(x: rect.maxX, y: rect.midY), radius: radius)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

/// All three are black near the notch. Glass is the default, with smoky glass further down and a hair-thin edge.
/// Raw values are saved in the user's settings, so don't rename them.
enum PanelStyle: String, CaseIterable {
    case glass, silverEdge, smoke

    var name: String {
        switch self {
        case .glass: "Glass"
        case .silverEdge: "Silver edge"
        case .smoke: "Smoke"
        }
    }
}

struct PanelBackground: View {
    let style: PanelStyle
    let radius: CGFloat
    let notchHeight: CGFloat

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
    }

    var body: some View {
        ZStack {
            switch style {
            case .glass:
                glass
                fade([
                    .init(color: .black, location: 0.35),
                    .init(color: .black.opacity(0.80), location: 0.65),
                    .init(color: .black.opacity(0.42), location: 1),
                ])
                edge(brightness: 0.72, width: 1)
            case .silverEdge:
                Color.black
                silverGlow
                edge(brightness: 0.66, width: 1.5)
            case .smoke:
                glass
                fade([
                    .init(color: .black, location: 0),
                    .init(color: Color(white: 0.10).opacity(0.80), location: 0.25),
                    .init(color: Color(white: 0.22).opacity(0.62), location: 1),
                ])
                edge(brightness: 0.66, width: 1)
            }
            cornerGloss
        }
        .clipShape(shape)
    }

    @ViewBuilder private var glass: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.clear, in: shape)
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
    }

    /// Solid black beside the notch, so the two read as one piece, then the given fade below it.
    private func fade(_ stops: [Gradient.Stop]) -> some View {
        VStack(spacing: 0) {
            Color.black.frame(height: notchHeight)
            LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
        }
    }

    private var silverGlow: some View {
        UOutline(radius: radius)
            .stroke(Color(white: 0.75), lineWidth: 12).blur(radius: 8).opacity(0.45)
            .mask(fadeFromTop)
    }

    /// Half of a line on the edge is clipped away, so it's drawn at twice the width.
    private func edge(brightness: Double, width: CGFloat) -> some View {
        UOutline(radius: radius)
            .stroke(Color(white: brightness), lineWidth: width * 2)
            .mask(fadeFromTop)
    }

    /// Light catching the two curves, like the rim of a piece of glass.
    private var cornerGloss: some View {
        ZStack {
            UOutline(radius: radius).stroke(.white.opacity(0.25), lineWidth: 8).blur(radius: 4)
            UOutline(radius: radius).stroke(.white.opacity(0.80), lineWidth: 2)
        }
        .mask {
            ZStack {
                RadialGradient(colors: [.black, .clear], center: .bottomLeading, startRadius: 0, endRadius: radius * 2.2)
                RadialGradient(colors: [.black, .clear], center: .bottomTrailing, startRadius: 0, endRadius: radius * 2.2)
            }
        }
    }

    /// Hides the edges beside the notch, so they don't draw lines across the menu bar.
    private var fadeFromTop: some View {
        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35))
    }
}
