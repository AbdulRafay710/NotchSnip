import CoreGraphics

/// The rules for dragging a crop box. It knows nothing about windows or the mouse.
/// Positions are in the picture's points, from its bottom left.
struct CropState: Equatable {
    /// Which sides a drag moves: -1 is left or bottom, 1 is right or top, 0 is neither.
    /// Zero for both moves the whole box.
    struct Handle: Hashable {
        let x: Int, y: Int
        static let move = Handle(x: 0, y: 0)
        static let all = [-1, 0, 1].flatMap { x in [-1, 0, 1].map { Handle(x: x, y: $0) } }.filter { $0 != .move }
    }

    static let smallestSide: CGFloat = 20

    let picture: CGSize
    private(set) var box: CGRect

    init(picture: CGSize) {
        self.picture = picture
        box = CGRect(origin: .zero, size: picture)
    }

    var isWhole: Bool { box == CGRect(origin: .zero, size: picture) }

    func position(of handle: Handle) -> CGPoint {
        CGPoint(
            x: box.midX + CGFloat(handle.x) * box.width / 2, y: box.midY + CGFloat(handle.y) * box.height / 2)
    }

    /// `start` is the box when the drag began, so rounding never adds up along the way.
    mutating func drag(_ handle: Handle, from start: CGRect, by distance: CGSize) {
        let x = Self.side(handle.x, low: start.minX, high: start.maxX, limit: picture.width, by: distance.width, moves: handle == .move)
        let y = Self.side(handle.y, low: start.minY, high: start.maxY, limit: picture.height, by: distance.height, moves: handle == .move)
        box = CGRect(x: x.low, y: y.low, width: x.high - x.low, height: y.high - y.low)
    }

    private static func side(
        _ side: Int, low: CGFloat, high: CGFloat, limit: CGFloat, by distance: CGFloat, moves: Bool
    ) -> (low: CGFloat, high: CGFloat) {
        if moves {
            let shift = min(max(distance, -low), limit - high)
            return (low + shift, high + shift)
        }
        let smallest = min(smallestSide, limit)
        return switch side {
        case -1: (max(0, min(low + distance, high - smallest)), high)
        case 1: (low, min(limit, max(high + distance, low + smallest)))
        default: (low, high)
        }
    }
}
