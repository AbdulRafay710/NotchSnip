import CoreGraphics

/// What the user chose to keep.
enum CaptureSelection: Equatable {
    case screen(at: CGPoint)
    case area(CGRect)
    case window(FrozenWindow)

    /// The user can switch modes while choosing, and Retake repeats the one they ended with.
    var mode: CaptureMode {
        switch self {
        case .screen: .screen
        case .area: .area
        case .window: .window
        }
    }
}

/// The rules for choosing an area or a window. It knows nothing about windows or the mouse,
/// so every rule can be tested on its own.
struct SelectionState {
    /// Anything smaller is a click or a slip, not an area.
    static let smallestArea: CGFloat = 4

    let desktop: FrozenDesktop
    private(set) var mode: CaptureMode
    private(set) var pointer: CGPoint
    private(set) var area: CGRect?
    private var start: CGPoint?

    init(desktop: FrozenDesktop, mode: CaptureMode, pointer: CGPoint) {
        self.desktop = desktop
        self.mode = mode
        self.pointer = pointer
    }

    private var window: FrozenWindow? { mode == .window ? desktop.window(at: pointer) : nil }

    /// The part that stays bright.
    var highlight: CGRect? { mode == .window ? window?.frame : area }

    mutating func change(to mode: CaptureMode) {
        self.mode = mode
        area = nil
        start = nil
    }

    mutating func move(to point: CGPoint) { pointer = point }

    mutating func press(at point: CGPoint) {
        pointer = point
        area = nil
        start = mode == .area ? point : nil
    }

    /// An area stays on the screen where it began.
    mutating func drag(to point: CGPoint) {
        pointer = point
        guard let start, let frame = desktop.screen(at: start)?.frame else { return }
        let end = CGPoint(x: min(max(point.x, frame.minX), frame.maxX), y: min(max(point.y, frame.minY), frame.maxY))
        area = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// Nil means there's nothing to take yet, so the user can try again.
    mutating func release(at point: CGPoint) -> CaptureSelection? {
        pointer = point
        if mode == .window { return window.map(CaptureSelection.window) }
        defer { area = nil; start = nil }
        guard let area, area.width >= Self.smallestArea, area.height >= Self.smallestArea else { return nil }
        return .area(area)
    }
}
