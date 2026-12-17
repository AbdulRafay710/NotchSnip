import AppKit
import ImageIO
import Observation

enum ClipboardStatus {
    /// The user hasn't turned on the history yet.
    case off
    case recording
    /// macOS would ask about every copy, so nothing is read until the user chooses Always Allow.
    case needsAlwaysAllow
}

/// What the Clipboard tab shows and changes. It also watches for new copies.
@MainActor @Observable
final class ClipboardModel {
    private(set) var history: ClipboardHistory
    private(set) var status = ClipboardStatus.off
    private(set) var message: String?
    private(set) var thumbnails: [Clip.ID: NSImage] = [:]
    var search = ""
    var hovered: Clip.ID?

    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private let store: PinStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var lastChange: Int
    @ObservationIgnored private var timer: Timer?
    private static let isOnKey = "clipboardHistoryIsOn"

    init(pasteboard: NSPasteboard = .general, store: PinStore = PinStore(), defaults: UserDefaults = .standard) {
        self.pasteboard = pasteboard
        self.store = store
        self.defaults = defaults
        history = ClipboardHistory(pinned: store.load())
        lastChange = pasteboard.changeCount
        history.pinned.forEach(addThumbnail)
        refreshStatus()
    }

    var isOn: Bool { status != .off }
    var pinned: [Clip] { filtered(history.pinned) }
    var recent: [Clip] { filtered(history.recent) }

    private func filtered(_ clips: [Clip]) -> [Clip] {
        search.isEmpty ? clips : clips.filter { $0.matches(search) }
    }

    // MARK: Watching

    /// macOS doesn't announce new copies, so this looks twice a second.
    /// Reading the change count is cheap and needs no permission.
    func startWatching() {
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForCopy() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func checkForCopy() {
        refreshStatus()
        guard status == .recording, pasteboard.changeCount != lastChange else { return }
        record()
    }

    /// Reads what's on the clipboard now, which makes macOS ask for permission the first time.
    func turnOn() {
        defaults.set(true, forKey: Self.isOnKey)
        refreshStatus()
        if status == .recording { record() }
        refreshStatus()
    }

    /// For switches. macOS can stop everything to ask for permission, so the first read waits until the switch has moved.
    func setIsOn(_ on: Bool) {
        guard on else { return turnOff() }
        defaults.set(true, forKey: Self.isOnKey)
        lastChange = pasteboard.changeCount
        refreshStatus()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, status == .recording else { return }
            record()
            refreshStatus()
        }
    }

    /// Stops recording and forgets the history. Pins stay, because the user asked to keep those.
    private func turnOff() {
        defaults.set(false, forKey: Self.isOnKey)
        refreshStatus()
        clear()
    }

    private func record() {
        lastChange = pasteboard.changeCount
        guard let content = Clip.Content(from: pasteboard) else { return }
        change { $0.add(content) }
    }

    private func refreshStatus() {
        let new: ClipboardStatus = if !defaults.bool(forKey: Self.isOnKey) { .off }
            else if isBlocked { .needsAlwaysAllow }
            else { .recording }
        if new != status { status = new }
    }

    private var isBlocked: Bool {
        guard #available(macOS 15.4, *) else { return false }
        return pasteboard.accessBehavior == .ask || pasteboard.accessBehavior == .alwaysDeny
    }

    // MARK: Using clips

    func copy(_ clip: Clip) { copy(clip.content) }

    /// Screenshots join the history even when it's off, because the user asked for the copy.
    /// A retake replaces the shot before it, unless that one is pinned.
    func copyScreenshot(_ png: Data, replacing old: Data? = nil) {
        if let old, let clip = history.recent.first(where: { $0.content == .image(png: old) }) { delete(clip) }
        copy(.image(png: png))
    }

    /// Text from a screenshot. The history treats it like any other copy, so it's only kept when that's on.
    func copyText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func copy(_ content: Clip.Content) {
        content.write(to: pasteboard)
        lastChange = pasteboard.changeCount  // Our own copy isn't news.
        change { $0.add(content) }
    }

    func togglePin(_ clip: Clip) { change { $0.togglePin(clip.id) } }
    func delete(_ clip: Clip) { change { $0.delete(clip.id) } }
    func clear() { change { $0.clear() } }

    private func change(_ edit: (inout ClipboardHistory) -> Void) {
        let oldPins = history.pinned
        edit(&history)

        let clips = history.pinned + history.recent
        let ids = Set(clips.map(\.id))
        thumbnails = thumbnails.filter { ids.contains($0.key) }
        clips.forEach(addThumbnail)

        guard history.pinned != oldPins else { return }
        do {
            try store.save(history.pinned)
            message = nil
        } catch {
            message = "Couldn't save your pins. \(error.localizedDescription)"
        }
    }

    private func addThumbnail(for clip: Clip) {
        guard case .image(let png) = clip.content, thumbnails[clip.id] == nil else { return }
        thumbnails[clip.id] = Self.thumbnail(of: png)
    }

    /// A small copy, so scrolling never has to open full-size images.
    static func thumbnail(of png: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 400,
            ] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}
