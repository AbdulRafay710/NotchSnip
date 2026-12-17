import AppKit
import Vision

/// Finds the emails and phone numbers in a picture, on this Mac. It can miss some, so the user can cover more by hand.
enum PrivateDetails {
    private struct NotAPicture: Error {}

    /// Where they are, in points from the picture's top left. macOS needs up to a minute to get ready the first time
    /// an app asks, and a moment after that.
    @concurrent static func find(in png: Data, size: CGSize) async throws -> [CGRect] {
        guard let image = NSBitmapImageRep(data: png)?.cgImage, size.width > 0 else { throw NotAPicture() }
        let scale = CGFloat(image.width) / size.width
        var found: [CGRect] = []
        for piece in pieces(of: size) {
            let pixels = CGRect(
                x: piece.minX * scale, y: piece.minY * scale, width: piece.width * scale, height: piece.height * scale)
            guard let part = image.cropping(to: pixels) else { continue }
            found += try read(part).map {
                CGRect(
                    x: piece.minX + $0.minX * piece.width, y: piece.minY + $0.minY * piece.height,
                    width: $0.width * piece.width, height: $0.height * piece.height)
            }
        }
        return merged(found)
    }

    /// macOS shrinks a large picture before reading it, and misses small text. So the picture is also read in pieces.
    /// They overlap by more than an email is long, so each one is whole in some piece.
    static func pieces(of size: CGSize) -> [CGRect] {
        let piece = CGSize(width: 1000, height: 640), overlap = CGSize(width: 400, height: 60)
        func starts(_ length: CGFloat, _ piece: CGFloat, _ overlap: CGFloat) -> [CGFloat] {
            length <= piece ? [0] : Array(stride(from: 0, to: length - piece, by: piece - overlap)) + [length - piece]
        }
        let whole = CGRect(origin: .zero, size: size)
        let parts = starts(size.height, piece.height, overlap.height).flatMap { y in
            starts(size.width, piece.width, overlap.width).map { x in
                CGRect(origin: CGPoint(x: x, y: y), size: piece).intersection(whole)
            }
        }
        return parts == [whole] ? parts : [whole] + parts
    }

    /// Joins the boxes that pieces found twice, or found half of.
    static func merged(_ boxes: [CGRect]) -> [CGRect] {
        boxes.reduce(into: []) { joined, box in
            var box = box
            while let index = joined.firstIndex(where: { overlaps($0, box) }) { box = box.union(joined.remove(at: index)) }
            joined.append(box)
        }
    }

    /// Boxes on neighbouring lines can touch, so they must share at least half of the smaller one's height.
    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && shared.width > 0 && shared.height > min(a.height, b.height) / 2
    }

    /// Boxes from 0 to 1, from the top left.
    private static func read(_ image: CGImage) throws -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false  // Names and numbers aren't words to correct.
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).flatMap { line -> [CGRect] in
            guard let text = line.topCandidates(1).first else { return [] }
            return ranges(in: text.string).map { range in
                // The whole line is covered rather than nothing, if macOS can't say where this part is.
                let box = (try? text.boundingBox(for: range))?.boundingBox ?? line.boundingBox
                return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            }
        }
    }

    /// The emails and phone numbers in one line of text.
    static func ranges(in line: String) -> [Range<String.Index>] {
        let types: NSTextCheckingResult.CheckingType = [.link, .phoneNumber]
        guard let detector = try? NSDataDetector(types: types.rawValue) else { return [] }
        return detector.matches(in: line, range: NSRange(line.startIndex..., in: line))
            .filter { $0.resultType == .phoneNumber || $0.url?.scheme == "mailto" }
            .compactMap { Range($0.range, in: line) }
    }
}
