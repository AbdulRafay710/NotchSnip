import AppKit

/// The tools, in the Draw toolbar's order. Raw values are saved in the user's settings.
enum DrawTool: String, CaseIterable {
    case pen, fountainPen, brush, crayon, marker, highlighter, laser, eraser, shapes
    /// Covers private details with black blocks. Only for screenshots.
    case cover

    static let onScreen = allCases.filter { $0 != .cover }
    /// These share one button in the toolbar, and leave ink that draw and hold can tidy.
    static let pens: [DrawTool] = [.pen, .fountainPen, .brush, .crayon, .marker, .highlighter]
    var isPen: Bool { Self.pens.contains(self) }

    var name: String {
        switch self {
        case .pen: "Pen"
        case .fountainPen: "Fountain pen"
        case .brush: "Brush"
        case .crayon: "Crayon"
        case .marker: "Marker"
        case .highlighter: "Highlighter"
        case .laser: "Laser"
        case .eraser: "Eraser"
        case .shapes: "Shapes"
        case .cover: "Hide details"
        }
    }

    /// Apple's symbol for it. The fountain pen and marker have none, because `OwnIcon` draws them.
    var symbol: String? {
        switch self {
        case .pen: "pencil"
        case .brush: "paintbrush.pointed"
        case .crayon: "scribble.variable"
        case .highlighter: "highlighter"
        case .laser: "laser.burst"
        case .eraser: "eraser"
        case .shapes: "square.on.circle"
        case .cover: "eye.slash"
        case .fountainPen, .marker: nil
        }
    }

    /// The key that picks it while drawing: the first letter of its name.
    var key: String { String(name.prefix(1)).lowercased() }

    /// Whether clicking it again opens a second row in the toolbar.
    var hasOptions: Bool { self != .eraser }
    var hasThickness: Bool { ![.eraser, .laser, .cover].contains(self) }

    /// In points, from the thinnest to the thickest.
    var widths: ClosedRange<CGFloat> {
        switch self {
        case .pen: 2...10
        case .fountainPen: 4...16
        case .brush: 8...36
        case .crayon: 8...32
        case .marker: 8...32
        case .highlighter: 12...40
        case .laser: 5...5
        case .eraser: 20...20
        case .shapes: 2...14
        case .cover: 3...3
        }
    }

    var firstColour: InkColour {
        switch self {
        case .pen, .crayon, .laser, .shapes: .red
        case .fountainPen, .marker: .blue
        case .brush: .green
        case .highlighter: .yellow
        case .eraser: .white
        case .cover: .black
        }
    }
}

struct InkColour: Hashable {
    var red, green, blue: Double

    static let black = InkColour(hex: 0x1C1C1E)
    static let white = InkColour(hex: 0xFFFFFF)
    static let red = InkColour(hex: 0xFF453A)
    static let yellow = InkColour(hex: 0xFFD60A)
    static let green = InkColour(hex: 0x32D158)
    static let blue = InkColour(hex: 0x2F8CFF)

    /// The colours always on show. Any other colour comes from the Mac's own colour picker.
    static let palette: [(colour: InkColour, name: String)] = [
        (.black, "Black"), (.white, "White"), (.red, "Red"), (.yellow, "Yellow"), (.green, "Green"), (.blue, "Blue"),
    ]

    init(hex: Int) {
        red = Double(hex >> 16 & 0xFF) / 255
        green = Double(hex >> 8 & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    init?(_ colour: NSColor) {
        guard let colour = colour.usingColorSpace(.sRGB) else { return nil }
        red = colour.redComponent
        green = colour.greenComponent
        blue = colour.blueComponent
    }

    /// For saving in the user's settings.
    var hex: Int {
        let parts = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return parts[0] << 16 | parts[1] << 8 | parts[2]
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    /// Black ink would vanish on the blackboard and white on the whiteboard, so they swap there.
    func visible(on surface: DrawSurface) -> InkColour {
        switch (surface, self) {
        case (.blackboard, .black): .white
        case (.whiteboard, .white): .black
        default: self
        }
    }
}
