import Foundation

/// One thing the user copied.
struct Clip: Identifiable, Equatable, Codable {
    enum Content: Equatable, Codable {
        /// The formatted versions are kept beside the plain one, so each app can paste the one it supports.
        case text(String, rtf: Data? = nil, html: Data? = nil)
        case image(png: Data)

        /// The same words count as the same clip, whatever their formatting.
        func isSameClip(as other: Content) -> Bool {
            switch (self, other) {
            case (.text(let a, _, _), .text(let b, _, _)): a == b
            case (.image(let a), .image(let b)): a == b
            default: false
            }
        }
    }

    var id = UUID()
    let content: Content
    let copiedAt: Date

    /// Images match the word "image", since there's nothing else to search in them.
    func matches(_ search: String) -> Bool {
        switch content {
        case .text(let text, _, _): text.localizedCaseInsensitiveContains(search)
        case .image: "image".localizedCaseInsensitiveContains(search)
        }
    }

    func age(at now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(copiedAt) / 60)
        if minutes < 1 { return "Now" }
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 { return "\(minutes / 60) hr" }
        return copiedAt.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// The rules for what the clipboard history keeps, newest first. It knows nothing about
/// the system clipboard or files, so every rule can be tested on its own.
struct ClipboardHistory: Equatable {
    static let limit = 30

    private(set) var pinned: [Clip]
    private(set) var recent: [Clip] = []

    var isEmpty: Bool { pinned.isEmpty && recent.isEmpty }

    init(pinned: [Clip] = []) {
        self.pinned = pinned
    }

    /// Copying something again moves it to the top. Pins stay exactly as they were pinned.
    mutating func add(_ content: Clip.Content, at date: Date = .now) {
        guard !pinned.contains(where: { $0.content.isSameClip(as: content) }) else { return }
        let existing = recent.firstIndex { $0.content.isSameClip(as: content) }.map { recent.remove(at: $0) }
        insertRecent(Clip(id: existing?.id ?? UUID(), content: content, copiedAt: date))
    }

    mutating func togglePin(_ id: Clip.ID) {
        if let index = recent.firstIndex(where: { $0.id == id }) {
            pinned.insert(recent.remove(at: index), at: 0)
        } else if let index = pinned.firstIndex(where: { $0.id == id }) {
            insertRecent(pinned.remove(at: index))
        }
    }

    mutating func delete(_ id: Clip.ID) {
        pinned.removeAll { $0.id == id }
        recent.removeAll { $0.id == id }
    }

    /// Pins stay until the user removes them.
    mutating func clear() {
        recent = []
    }

    private mutating func insertRecent(_ clip: Clip) {
        recent.insert(clip, at: 0)
        recent = Array(recent.prefix(Self.limit))
    }
}
