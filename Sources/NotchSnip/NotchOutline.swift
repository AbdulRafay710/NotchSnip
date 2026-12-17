import SwiftUI

/// Raw values are saved in the user's settings, so don't rename them.
enum NotchOutlineStyle: String, CaseIterable {
    case hairline, corners, underline

    var name: String {
        switch self {
        case .hairline: "Hairline"
        case .corners: "Corners"
        case .underline: "Underline"
        }
    }
}

/// A thin line around the camera cutout.
struct NotchOutline: View {
    let style: NotchOutlineStyle
    let size: CGSize

    /// A little squarer than the real notch, so the line never hides behind the cutout's corners.
    private let radius: CGFloat = 9
    private let lineWidth: CGFloat = 1
    private let grey = Color(white: 0.58)

    var body: some View {
        ZStack {
            // Fills any gap between the cutout and the line while the panel is closed.
            UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
                .fill(.black)
            line.padding([.horizontal, .bottom], lineWidth / 2)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var line: some View {
        let outline = UOutline(radius: radius)
        switch style {
        case .hairline:
            outline.stroke(grey, lineWidth: lineWidth)
        case .corners:
            outline.stroke(grey, lineWidth: lineWidth).mask {
                ZStack {
                    RadialGradient(colors: [.black, .black, .clear], center: .bottomLeading, startRadius: 0, endRadius: 26)
                    RadialGradient(colors: [.black, .black, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 26)
                }
            }
        case .underline:
            VStack {
                Spacer()
                LinearGradient(colors: [.clear, grey, grey, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(height: lineWidth)
                    .padding(.horizontal, radius)
                    .offset(y: lineWidth / 2)
            }
        }
    }
}
