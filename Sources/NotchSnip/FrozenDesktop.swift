import AppKit

enum CaptureMode: CaseIterable {
    case screen, area, window
}

/// A window or menu that was on screen when the picture was taken. All positions here are in
/// AppKit screen coordinates (origin at the bottom left of the main screen).
struct FrozenWindow: Equatable {
    let id: CGWindowID
    let frame: CGRect
    /// Menus close as soon as the user clicks elsewhere, so they can only be cut from the frozen picture.
    let isMenu: Bool
}

struct FrozenScreen {
    let frame: CGRect
    let image: CGImage

    /// Pixels per point: 2 on Retina screens.
    var scale: CGFloat { CGFloat(image.width) / frame.width }

    /// Where an area of the screen is in the picture, whose origin is at the top left.
    func pixels(for area: CGRect) -> CGRect {
        let area = area.intersection(frame)
        guard !area.isEmpty else { return .null }
        let left = ((area.minX - frame.minX) * scale).rounded(), right = ((area.maxX - frame.minX) * scale).rounded()
        let top = ((frame.maxY - area.maxY) * scale).rounded(), bottom = ((frame.maxY - area.minY) * scale).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

/// Every screen as it looked at one moment. The user chooses what to keep from this,
/// so menus and anything moving stay put.
struct FrozenDesktop {
    let screens: [FrozenScreen]
    /// Front to back.
    let windows: [FrozenWindow]

    func screen(at point: CGPoint) -> FrozenScreen? {
        // The pointer can sit exactly on the top or right edge, which `contains` leaves out.
        screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(point) } ?? screens.first
    }

    func window(at point: CGPoint) -> FrozenWindow? {
        windows.first { $0.frame.contains(point) }
    }

    /// Cuts an area out of the screen that holds most of it.
    func cut(_ area: CGRect) -> (image: CGImage, scale: CGFloat)? {
        let size = { (screen: FrozenScreen) in
            let shared = screen.frame.intersection(area)
            return shared.isEmpty ? 0 : shared.width * shared.height
        }
        guard let screen = screens.max(by: { size($0) < size($1) }), size(screen) > 0,
            let image = screen.image.cropping(to: screen.pixels(for: area))
        else { return nil }
        return (image, screen.scale)
    }
}

extension FrozenWindow {
    /// Since macOS 26, a standard menu sits inside a larger see-through window, this far from each side.
    /// Measured on macOS 27. Apps that draw their own menus, such as Chrome, don't have the border.
    static let clearMenuBorder: CGFloat = 75

    /// The screen holding most of the window, out of these screens' frames.
    func mainScreen(among screens: [CGRect]) -> CGRect? {
        func shown(_ screen: CGRect) -> CGFloat {
            let part = frame.intersection(screen)
            return part.isNull ? 0 : part.width * part.height
        }
        return screens.filter { shown($0) > 0 }.max { shown($0) < shown($1) }
    }

    /// Where the window is on that screen, counted from its top left, as ScreenCaptureKit wants it.
    /// Parts beyond the screen's edge are left out, because they can't be seen.
    func area(on screen: CGRect) -> CGRect? {
        let part = frame.intersection(screen)
        guard !part.isNull, part.width >= 1, part.height >= 1 else { return nil }
        return CGRect(x: part.minX - screen.minX, y: screen.maxY - part.maxY, width: part.width, height: part.height)
    }

    /// Uses a picture of the menu alone to tell whether it has the border, and leaves it out if so.
    func withoutClearBorder(_ picture: CGImage) -> FrozenWindow {
        let inner = frame.insetBy(dx: Self.clearMenuBorder, dy: Self.clearMenuBorder)
        guard isMenu, !inner.isNull, inner.width >= 20, inner.height >= 20 else { return self }
        let pixels = NSBitmapImageRep(cgImage: picture)
        let wide = pixels.pixelsWide, high = pixels.pixelsHigh
        let edge = Int(10 * CGFloat(wide) / frame.width)
        guard edge < wide, edge < high else { return self }
        let sides = [(edge, high / 2), (wide - 1 - edge, high / 2), (wide / 2, edge), (wide / 2, high - 1 - edge)]
        let clear = sides.filter { (pixels.colorAt(x: $0.0, y: $0.1)?.alphaComponent ?? 1) < 0.2 }
        // Two are enough, because a menu near a corner can have its other sides off the screen.
        return clear.count >= 2 ? FrozenWindow(id: id, frame: inner, isMenu: true) : self
    }

    /// Reads macOS's window list, leaving out our own windows, the Dock, the menu bar and the desktop.
    static func list(from info: [[String: Any]], mainScreenHeight: CGFloat, ownProcess: Int32) -> [FrozenWindow] {
        info.compactMap { window in
            guard let id = window[kCGWindowNumber as String] as? CGWindowID,
                let layer = window[kCGWindowLayer as String] as? Int,
                let owner = window[kCGWindowOwnerPID as String] as? Int32, owner != ownProcess,
                (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                frame.width >= 20, frame.height >= 20
            else { return nil }
            let isMenu = layer == CGWindowLevelForKey(.popUpMenuWindow)
            let isWindow = (0..<Int(CGWindowLevelForKey(.dockWindow))).contains(layer)
            guard isMenu || isWindow else { return nil }
            return FrozenWindow(
                id: id,
                frame: CGRect(
                    x: frame.minX, y: mainScreenHeight - frame.maxY, width: frame.width, height: frame.height),
                isMenu: isMenu)
        }
    }
}

extension CGImage {
    /// Leaves out see-through rows and columns along the edges. Some windows, such as Chrome's,
    /// are reported wider than what they draw, and the rest came out as an empty strip.
    func withoutClearEdges() -> CGImage {
        let wide = width, high = height
        guard let context = CGContext(
            data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return self }
        context.draw(self, in: CGRect(x: 0, y: 0, width: wide, height: high))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        // The first row in memory is the top of the picture. Nearly clear counts as clear.
        func isSeen(_ x: Int, _ y: Int) -> Bool { pixels[(y * wide + x) * 4 + 3] > 8 }

        guard let top = (0..<high).first(where: { y in (0..<wide).contains { isSeen($0, y) } }) else { return self }
        let bottom = (top..<high).last { y in (0..<wide).contains { isSeen($0, y) } } ?? top
        let left = (0..<wide).first { x in (top...bottom).contains { isSeen(x, $0) } } ?? 0
        let right = (left..<wide).last { x in (top...bottom).contains { isSeen(x, $0) } } ?? wide - 1
        let kept = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        guard kept.width < CGFloat(wide) || kept.height < CGFloat(high) else { return self }
        return cropping(to: kept) ?? self
    }
}
