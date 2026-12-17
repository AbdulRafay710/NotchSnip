import Foundation

/// Saves screenshots as PNG files in Pictures/NotchSnip.
struct ScreenshotFolder {
    var folder = URL.picturesDirectory.appending(path: "NotchSnip")
    var timeZone = TimeZone.current

    /// Never replaces a file: a second shot in the same second gets a number.
    func save(_ png: Data, takenAt date: Date) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "Screenshot \(formatter.string(from: date))"
        var file = folder.appending(path: "\(name).png")
        var number = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = folder.appending(path: "\(name) \(number).png")
            number += 1
        }
        try png.write(to: file, options: .withoutOverwriting)
        return file
    }
}
