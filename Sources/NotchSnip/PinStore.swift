import Foundation

/// Saves pinned clips in one file that only this user can open. The rest of the history is never saved.
struct PinStore {
    var file = URL.applicationSupportDirectory.appending(path: "NotchSnip/pins.plist")

    func load() -> [Clip] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        do {
            return try PropertyListDecoder().decode([Clip].self, from: data)
        } catch {
            // Keep a file we can't read, because the next save would replace it.
            let backup = file.deletingLastPathComponent().appending(path: "pins-unreadable.plist")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: file, to: backup)
            return []
        }
    }

    func save(_ pins: [Clip]) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try encoder.encode(pins).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
