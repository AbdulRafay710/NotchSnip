import AppKit
import Testing
@testable import NotchSnip

/// Uses its own settings file and deletes it afterwards, so tests never touch the real one.
@MainActor
func withTemporaryDefaults(_ name: String, _ body: (UserDefaults) throws -> Void) throws {
    let suite = "NotchSnipTests.\(name)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        defaults.synchronize()
        let file = URL.libraryDirectory.appending(path: "Preferences/\(suite).plist")
        try? FileManager.default.removeItem(at: file)
    }
    try body(defaults)
}

/// A private clipboard, pin file and settings file, so tests never touch the user's own.
@MainActor
final class TestClipboard {
    nonisolated(unsafe) let pasteboard = NSPasteboard.withUniqueName()
    let folder = URL.temporaryDirectory.appending(path: "NotchSnipTests-\(UUID().uuidString)")
    let defaults: UserDefaults
    private let suite = "NotchSnipTests.clipboard.\(UUID().uuidString)"

    init() {
        defaults = UserDefaults(suiteName: suite)!
    }

    var store: PinStore { PinStore(file: folder.appending(path: "pins.plist")) }

    /// Like starting the app again: the pins and settings stay, the memory doesn't.
    func makeModel() -> ClipboardModel {
        ClipboardModel(pasteboard: pasteboard, store: store, defaults: defaults)
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    deinit {
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(
            at: URL.libraryDirectory.appending(path: "Preferences/\(suite).plist"))
    }
}

/// A small solid picture.
@MainActor
func samplePicture(_ color: NSColor = .red) -> NSBitmapImageRep {
    let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for x in 0..<8 { for y in 0..<8 { picture.setColor(color, atX: x, y: y) } }
    return picture
}

/// A pretend screen, a pretend user choosing what to keep, and a temporary Pictures folder.
@MainActor
final class TestScreenshots {
    final class Capturer: ScreenCapturer {
        enum Failure: Error { case pretend }
        var isAllowed = true
        var fails = false
        var freezes = 0
        var windowPictures = 0
        var windowPicture = quarters(width: 40, height: 20)
        var desktop = FrozenDesktop(
            screens: [FrozenScreen(frame: CGRect(x: 0, y: 0, width: 100, height: 60), image: quarters(width: 200, height: 120))],
            windows: [])

        var asks = 0
        func askForAccess() { asks += 1 }
        var drawings: [CGWindowID] = []
        func freeze(showing drawings: [CGWindowID]) async throws -> FrozenDesktop {
            self.drawings = drawings
            freezes += 1
            if fails { throw Failure.pretend }
            return desktop
        }
        func picture(of window: FrozenWindow) async throws -> (image: CGImage, scale: CGFloat) {
            windowPictures += 1
            return (windowPicture, 2)
        }
    }

    final class Chooser: SelectionChooser {
        var answer: CaptureSelection? = .area(CGRect(x: 0, y: 30, width: 50, height: 30))
        var asked: [CaptureMode] = []
        func choose(_ mode: CaptureMode, from desktop: FrozenDesktop) async -> CaptureSelection? {
            asked.append(mode)
            return answer
        }
        func change(to mode: CaptureMode) {}
        func cancel() {}
    }

    let capturer = Capturer()
    let chooser = Chooser()
    let folder = ScreenshotFolder(
        folder: URL.temporaryDirectory.appending(path: "NotchSnipTests-\(UUID().uuidString)"),
        timeZone: TimeZone(identifier: "UTC")!)

    private let suite = "NotchSnipTests.screenshots.\(UUID().uuidString)"
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    /// Like starting the app again: whether macOS asked stays, the last shot doesn't.
    func makeModel(pointer: CGPoint = CGPoint(x: 10, y: 10)) -> ScreenshotModel {
        ScreenshotModel(capturer: capturer, chooser: chooser, folder: folder, pointer: { pointer }, defaults: defaults)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder.folder)
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: URL.libraryDirectory.appending(path: "Preferences/\(suite).plist"))
    }
}

/// Red top left, green top right, blue bottom left, white bottom right, so tests can tell which part they got.
func quarters(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let half = CGSize(width: width / 2, height: height / 2)
    let parts: [(CGFloat, CGFloat, CGColor)] = [
        (0, half.height, CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)),
        (half.width, half.height, CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)),
        (0, 0, CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),
        (half.width, 0, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
    ]
    for (x, y, color) in parts {
        context.setFillColor(color)
        context.fill(CGRect(origin: CGPoint(x: x, y: y), size: half))
    }
    return context.makeImage()!
}

/// "red", "green", "blue" or "white" at one pixel, counted from the top left.
func colour(of image: CGImage, x: Int, y: Int) -> String {
    let picture = NSBitmapImageRep(cgImage: image)
    guard let colour = picture.colorAt(x: x, y: y) else { return "none" }
    switch (colour.redComponent > 0.5, colour.greenComponent > 0.5, colour.blueComponent > 0.5) {
    case (true, true, true): return "white"
    case (true, false, false): return "red"
    case (false, true, false): return "green"
    case (false, false, true): return "blue"
    default: return "other"
    }
}

/// A window's picture that only draws in `drawn`, with rounded corners, and is see-through elsewhere.
/// `drawn` counts from the top left, like the picture's own pixels.
func windowPicture(width: Int, height: Int, drawn: CGRect, corner: CGFloat = 3) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(srgbRed: 0.9, green: 0.9, blue: 0.9, alpha: 1))
    let flipped = CGRect(x: drawn.minX, y: CGFloat(height) - drawn.maxY, width: drawn.width, height: drawn.height)
    context.addPath(CGPath(roundedRect: flipped, cornerWidth: corner, cornerHeight: corner, transform: nil))
    context.fillPath()
    return context.makeImage()!
}
