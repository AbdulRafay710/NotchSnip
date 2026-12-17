import Foundation
import Testing
@testable import NotchSnip

@Suite struct ClipboardHistoryTests {
    private func history(copying texts: String...) -> ClipboardHistory {
        var history = ClipboardHistory()
        texts.forEach { history.add(.text($0)) }
        return history
    }

    private func texts(_ clips: [Clip]) -> [String] {
        clips.compactMap { if case .text(let text, _, _) = $0.content { text } else { nil } }
    }

    @Test func newestComesFirst() {
        #expect(texts(history(copying: "a", "b", "c").recent) == ["c", "b", "a"])
    }

    @Test func copyingAgainMovesToTheTopWithoutADuplicate() {
        var history = history(copying: "a", "b")
        let id = history.recent[1].id
        history.add(.text("a"))
        #expect(texts(history.recent) == ["a", "b"])
        #expect(history.recent[0].id == id)
    }

    @Test func sameWordsWithNewFormattingKeepTheNewest() {
        var history = ClipboardHistory()
        history.add(.text("a", rtf: Data([1])))
        history.add(.text("a", rtf: Data([2])))
        #expect(history.recent.map(\.content) == [.text("a", rtf: Data([2]))])
    }

    @Test func keepsOnlyTheLast30() {
        var history = ClipboardHistory()
        (1...31).forEach { history.add(.text("\($0)")) }
        #expect(history.recent.count == 30)
        #expect(texts(history.recent).first == "31")
        #expect(texts(history.recent).last == "2")
    }

    @Test func pinsDoNotCountTowardsThe30() {
        var history = history(copying: "keep")
        history.togglePin(history.recent[0].id)
        (1...40).forEach { history.add(.text("\($0)")) }
        #expect(texts(history.pinned) == ["keep"])
        #expect(history.recent.count == 30)
    }

    @Test func unpinningGoesToTheTopAndStillKeeps30() {
        var history = history(copying: "keep")
        history.togglePin(history.recent[0].id)
        (1...30).forEach { history.add(.text("\($0)")) }
        history.togglePin(history.pinned[0].id)
        #expect(history.pinned.isEmpty)
        #expect(texts(history.recent).first == "keep")
        #expect(history.recent.count == 30)
    }

    @Test func copyingPinnedTextLeavesThePinAlone() {
        var history = ClipboardHistory()
        history.add(.text("a", rtf: Data([1])))
        history.togglePin(history.recent[0].id)
        let pin = history.pinned
        history.add(.text("a"))
        #expect(history.pinned == pin)
        #expect(history.recent.isEmpty)
    }

    @Test func clearKeepsPinsAndDeleteRemovesThem() {
        var history = history(copying: "a", "b")
        history.togglePin(history.recent[0].id)
        history.clear()
        #expect(texts(history.pinned) == ["b"])
        #expect(history.recent.isEmpty)
        history.delete(history.pinned[0].id)
        #expect(history.pinned.isEmpty)
    }

    @Test func searchIgnoresCapitalsAndFindsImages() {
        let text = Clip(content: .text("Hello there"), copiedAt: .now)
        let image = Clip(content: .image(png: Data()), copiedAt: .now)
        #expect(text.matches("hello"))
        #expect(!text.matches("image"))
        #expect(image.matches("Ima"))
    }

    @Test func agesAreShort() {
        let clip = Clip(content: .text("a"), copiedAt: .now)
        #expect(clip.age(at: clip.copiedAt + 30) == "Now")
        #expect(clip.age(at: clip.copiedAt + 5 * 60) == "5 min")
        #expect(clip.age(at: clip.copiedAt + 3 * 3600) == "3 hr")
    }
}
