import AppKit
import Observation

struct Screenshot: Identifiable {
    let id = UUID()
    let mode: CaptureMode
    let takenAt: Date
    let png: Data
    /// In points, so a Retina shot isn't shown at twice its size.
    let size: CGSize
    let thumbnail: NSImage?
    var savedTo: URL?
}

/// Takes screenshots, and keeps the last one for the preview and the Capture tab.
@MainActor @Observable
final class ScreenshotModel {
    enum Result { case taken, cancelled, failed }

    private(set) var last: Screenshot?
    private(set) var isAllowed: Bool
    /// macOS only asks once, ever, so after that the button opens System Settings instead. Kept between launches.
    private(set) var hasAskedForAccess: Bool {
        didSet { defaults.set(hasAskedForAccess, forKey: Self.hasAskedKey) }
    }
    private(set) var message: String?
    private(set) var isBusy = false
    /// The row under the pointer in the Capture tab.
    var hovered: CaptureMode?
    /// The windows with the user's drawings, which belong in the picture.
    @ObservationIgnored var drawings: () -> [CGWindowID] = { [] }

    @ObservationIgnored private let capturer: any ScreenCapturer
    @ObservationIgnored private let chooser: any SelectionChooser
    @ObservationIgnored private let folder: ScreenshotFolder
    @ObservationIgnored private let pointer: () -> CGPoint
    @ObservationIgnored private let defaults: UserDefaults
    private static let hasAskedKey = "hasAskedForScreenAccess"

    init(
        capturer: any ScreenCapturer = SystemScreenCapturer(),
        chooser: any SelectionChooser = SelectionOverlay(),
        folder: ScreenshotFolder = ScreenshotFolder(),
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        defaults: UserDefaults = .standard
    ) {
        self.capturer = capturer
        self.chooser = chooser
        self.folder = folder
        self.pointer = pointer
        self.defaults = defaults
        isAllowed = capturer.isAllowed
        hasAskedForAccess = defaults.bool(forKey: Self.hasAskedKey)
    }

    // MARK: Permission

    func refreshAccess() {
        let allowed = capturer.isAllowed
        if allowed != isAllowed { isAllowed = allowed }
    }

    func askForAccess() {
        capturer.askForAccess()
        if !hasAskedForAccess { hasAskedForAccess = true }
        refreshAccess()
    }

    // MARK: Taking

    /// Freezes the screens, asks what to keep, then copies it.
    func take(_ mode: CaptureMode, replacing old: Screenshot? = nil, clipboard: ClipboardModel) async -> Result {
        guard !isBusy else { return .cancelled }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let desktop = try await capturer.freeze(showing: drawings())
            let selection = mode == .screen
                ? .screen(at: pointer()) : await chooser.choose(mode, from: desktop)
            guard let selection else { return .cancelled }
            let picture = try await picture(of: selection, in: desktop)
            let size = CGSize(
                width: CGFloat(picture.image.width) / picture.scale,
                height: CGFloat(picture.image.height) / picture.scale)
            let png = try await Self.png(from: picture.image, size: size)
            clipboard.copyScreenshot(png, replacing: old?.png)
            last = Screenshot(
                mode: selection.mode, takenAt: .now, png: png, size: size,
                thumbnail: ClipboardModel.thumbnail(of: png))
            return .taken
        } catch {
            refreshAccess()
            message = "Couldn't take the screenshot. \(error.localizedDescription)"
            return .failed
        }
    }

    private func picture(
        of selection: CaptureSelection, in desktop: FrozenDesktop
    ) async throws -> (image: CGImage, scale: CGFloat) {
        switch selection {
        case .screen(let point):
            guard let screen = desktop.screen(at: point) else { throw Failure.nothingThere }
            return (screen.image, screen.scale)
        case .area(let area):
            guard let picture = desktop.cut(area) else { throw Failure.nothingThere }
            return picture
        case .window(let window) where window.isMenu:
            guard let picture = desktop.cut(window.frame) else { throw Failure.nothingThere }
            return picture
        case .window(let window):
            let (image, scale) = try await capturer.picture(of: window)
            return (image.withoutClearEdges(), scale)
        }
    }

    private enum Failure: LocalizedError {
        case nothingThere, notAPicture
        var errorDescription: String? {
            switch self {
            case .nothingThere: "That part of the screen is empty."
            case .notAPicture: "The picture couldn't be read."
            }
        }
    }

    /// A large screen takes a moment to compress, so this happens away from the main thread.
    @concurrent private static func png(from image: CGImage, size: CGSize) async throws -> Data {
        let picture = NSBitmapImageRep(cgImage: image)
        picture.size = size  // Records the Retina scale in the file.
        guard let png = picture.representation(using: .png, properties: [:]) else { throw Failure.notAPicture }
        return png
    }

    func change(to mode: CaptureMode) { chooser.change(to: mode) }
    func cancel() { chooser.cancel() }

    // MARK: Afterwards

    /// Cuts a shot down to `box`, in points from its bottom left, and copies the result in its place.
    func crop(_ shot: Screenshot, to box: CGRect, clipboard: ClipboardModel) async -> Screenshot? {
        guard let image = NSBitmapImageRep(data: shot.png)?.cgImage, shot.size.width > 0 else { return nil }
        let whole = FrozenScreen(frame: CGRect(origin: .zero, size: shot.size), image: image)
        let pixels = whole.pixels(for: box)
        guard !pixels.isEmpty, let cut = image.cropping(to: pixels) else { return nil }
        let size = CGSize(width: pixels.width / whole.scale, height: pixels.height / whole.scale)
        return await change(shot, to: cut, size: size, clipboard: clipboard)
    }

    /// Draws `strokes` onto a shot, and copies the result in its place.
    func mark(_ shot: Screenshot, with strokes: [Stroke], clipboard: ClipboardModel) async -> Screenshot? {
        guard let image = NSBitmapImageRep(data: shot.png)?.cgImage, shot.size.width > 0,
            let marked = InkRenderer.draw(strokes, over: image, size: shot.size)
        else { return nil }
        return await change(shot, to: marked, size: shot.size, clipboard: clipboard)
    }

    private func change(
        _ shot: Screenshot, to image: CGImage, size: CGSize, clipboard: ClipboardModel
    ) async -> Screenshot? {
        guard let png = try? await Self.png(from: image, size: size) else { return nil }
        let changed = Screenshot(
            mode: shot.mode, takenAt: shot.takenAt, png: png, size: size, thumbnail: ClipboardModel.thumbnail(of: png))
        replace(shot, with: changed, clipboard: clipboard)
        return changed
    }

    /// Copies `new`, and puts it where `old` was in the history and the Capture tab.
    func replace(_ old: Screenshot, with new: Screenshot, clipboard: ClipboardModel) {
        clipboard.copyScreenshot(new.png, replacing: old.png)
        if last?.id == old.id { last = new }
    }

    /// Saves a shot once, and returns its file. The View window can still hold an older shot than the last one.
    @discardableResult
    func save(_ shot: Screenshot) -> URL? {
        let isLast = shot.id == last?.id
        if let file = isLast ? last?.savedTo : shot.savedTo { return file }
        do {
            let file = try folder.save(shot.png, takenAt: shot.takenAt)
            if isLast { last?.savedTo = file }
            message = nil
            return file
        } catch {
            message = "Couldn't save the screenshot. \(error.localizedDescription)"
            return nil
        }
    }
}
