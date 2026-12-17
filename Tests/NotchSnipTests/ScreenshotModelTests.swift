import AppKit
import Testing
@testable import NotchSnip

@MainActor @Suite struct ScreenshotModelTests {
    let shots = TestScreenshots()
    let test = TestClipboard()

    @Test func copiesTheShotAndAddsItToTheHistoryEvenWhenItIsOff() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        #expect(await model.take(.area, clipboard: clipboard) == .taken)
        let shot = try #require(model.last)
        #expect(clipboard.status == .off)
        #expect(test.pasteboard.data(forType: .png) == shot.png)
        #expect(clipboard.recent.map(\.content) == [.image(png: shot.png)])
        #expect(shot.size == CGSize(width: 50, height: 30))
        #expect(shot.mode == .area)
    }

    @Test func theFileRemembersItsRetinaScale() async throws {
        let model = shots.makeModel()
        _ = await model.take(.area, clipboard: test.makeModel())
        let shot = try #require(model.last)
        let picture = try #require(NSBitmapImageRep(data: shot.png))
        #expect(picture.pixelsWide == 100)
        #expect(picture.size.width.rounded() == 50)
    }

    @Test func historyThatIsOnDoesNotRecordTheShotTwice() async {
        let model = shots.makeModel(), clipboard = test.makeModel()
        clipboard.turnOn()
        _ = await model.take(.area, clipboard: clipboard)
        clipboard.checkForCopy()
        #expect(clipboard.recent.count == 1)
    }

    @Test func entireScreenTakesTheOneUnderThePointerWithoutAsking() async throws {
        shots.capturer.desktop = FrozenDesktop(
            screens: shots.capturer.desktop.screens
                + [FrozenScreen(frame: CGRect(x: 100, y: 0, width: 80, height: 40), image: quarters(width: 80, height: 40))],
            windows: [])
        let model = shots.makeModel(pointer: CGPoint(x: 150, y: 20))
        #expect(await model.take(.screen, clipboard: test.makeModel()) == .taken)
        #expect(model.last?.size == CGSize(width: 80, height: 40))
        #expect(shots.chooser.asked.isEmpty)
    }

    @Test func menusAreCutFromTheFrozenPictureAndWindowsArePhotographed() async {
        let model = shots.makeModel(), frame = CGRect(x: 0, y: 30, width: 50, height: 30)
        shots.chooser.answer = .window(FrozenWindow(id: 1, frame: frame, isMenu: true))
        _ = await model.take(.window, clipboard: test.makeModel())
        #expect(shots.capturer.windowPictures == 0)
        #expect(model.last?.size == frame.size)
        shots.chooser.answer = .window(FrozenWindow(id: 1, frame: frame, isMenu: false))
        _ = await model.take(.window, clipboard: test.makeModel())
        #expect(shots.capturer.windowPictures == 1)
        #expect(model.last?.size == CGSize(width: 20, height: 10))
    }

    @Test func windowShotsLoseAnEmptyStripAtTheirEdge() async {
        // Chrome came out 185 points wider than it draws, as a see-through strip on the right.
        let model = shots.makeModel()
        shots.capturer.windowPicture = windowPicture(width: 40, height: 20, drawn: CGRect(x: 0, y: 0, width: 32, height: 20))
        shots.chooser.answer = .window(FrozenWindow(id: 1, frame: CGRect(x: 0, y: 30, width: 20, height: 10), isMenu: false))
        _ = await model.take(.window, clipboard: test.makeModel())
        #expect(shots.capturer.windowPictures == 1)
        #expect(model.last?.size == CGSize(width: 16, height: 10))
    }

    @Test func retakeReplacesTheOldShotUnlessItIsPinned() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        _ = await model.take(.area, clipboard: clipboard)
        shots.chooser.answer = .area(CGRect(x: 0, y: 0, width: 50, height: 30))
        _ = await model.take(.area, replacing: model.last, clipboard: clipboard)
        let retaken = try #require(model.last)
        #expect(clipboard.recent.map(\.content) == [.image(png: retaken.png)])

        clipboard.togglePin(try #require(clipboard.recent.first))
        shots.chooser.answer = .area(CGRect(x: 50, y: 0, width: 50, height: 30))
        _ = await model.take(.area, replacing: model.last, clipboard: clipboard)
        #expect(clipboard.pinned.count == 1)
        #expect(clipboard.recent.count == 1)
    }

    @Test func cancellingARetakeKeepsTheOldShot() async {
        let model = shots.makeModel(), clipboard = test.makeModel()
        _ = await model.take(.area, clipboard: clipboard)
        let png = model.last?.png
        shots.chooser.answer = nil
        #expect(await model.take(.area, replacing: model.last, clipboard: clipboard) == .cancelled)
        #expect(model.last?.png == png)
        #expect(clipboard.recent.count == 1)
    }

    @Test func savesOnceIntoTheFolder() async throws {
        let model = shots.makeModel()
        _ = await model.take(.area, clipboard: test.makeModel())
        let shot = try #require(model.last)
        let file = try #require(model.save(shot))
        #expect(model.save(shot) == file)
        #expect(model.last?.savedTo == file)
        #expect(try Data(contentsOf: file) == model.last?.png)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shots.folder.folder.path).count == 1)
    }

    @Test func theViewWindowSavesItsOwnShotEvenAfterANewerOne() async throws {
        let model = shots.makeModel()
        _ = await model.take(.area, clipboard: test.makeModel())
        let older = try #require(model.last)
        shots.chooser.answer = .area(CGRect(x: 0, y: 0, width: 50, height: 30))
        _ = await model.take(.area, clipboard: test.makeModel())
        let file = try #require(model.save(older))
        #expect(try Data(contentsOf: file) == older.png)
        #expect(model.last?.savedTo == nil)
    }

    @Test func savedFilesAreNamedByTimeAndNeverReplaced() throws {
        let date = Date(timeIntervalSince1970: 0)
        #expect(try shots.folder.save(Data([1]), takenAt: date).lastPathComponent == "Screenshot 1970-01-01 at 00.00.00.png")
        let second = try shots.folder.save(Data([2]), takenAt: date)
        #expect(second.lastPathComponent == "Screenshot 1970-01-01 at 00.00.00 2.png")
    }

    @Test func everyShortcutHasItsOwnKey() {
        #expect(Set(GlobalShortcut.allCases.map(\.label)).count == GlobalShortcut.allCases.count)
        #expect(CaptureMode.allCases.map(\.shortcut.label) == ["⌃⌥3", "⌃⌥4", "⌃⌥5"])
    }

    /// Wide enough for its title, inside its holder, and clear of the close button.
    private func isReachable(_ button: NSButton, in window: NSWindow) -> Bool {
        let place = button.convert(button.bounds, to: nil), holder = button.superview
        return button.bounds.width >= button.intrinsicContentSize.width && button.bounds.width > 30
            && holder.map { $0.bounds.contains(button.frame) } == true
            && place.minX >= 70 && place.maxX <= window.frame.width
    }

    @Test func viewWindowButtonSavesThenOffersFinder() async throws {
        _ = NSApplication.shared
        let model = shots.makeModel()
        _ = await model.take(.area, clipboard: test.makeModel())
        // Never shown, so nothing appears on the real screen.
        let window = ViewerWindow(shot: try #require(model.last), model: model, clipboard: test.makeModel())
        #expect(window.saveButton.title == "Save")
        window.layoutIfNeeded()
        #expect(isReachable(window.saveButton, in: window))
        window.saveButton.performClick(nil)
        #expect(window.saveButton.title == "Show in Finder")
        #expect(model.last?.savedTo != nil)
    }

    // MARK: Crop

    /// The whole 100 × 60 screen, opened in a View window that's never shown.
    private func openWindow(_ model: ScreenshotModel, _ clipboard: ClipboardModel) async throws -> ViewerWindow {
        _ = NSApplication.shared
        _ = await model.take(.screen, clipboard: clipboard)
        let window = ViewerWindow(shot: try #require(model.last), model: model, clipboard: clipboard)
        window.layoutIfNeeded()
        return window
    }

    private func image(_ shot: Screenshot) throws -> CGImage {
        try #require(NSBitmapImageRep(data: shot.png)?.cgImage)
    }

    @Test func croppingReplacesTheShotEverywhereAndUndoBringsItBack() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard), original = window.shot
        window.start(.crop)
        window.picture.crop?.drag(.init(x: 1, y: -1), from: CGRect(x: 0, y: 0, width: 100, height: 60), by: CGSize(width: -50, height: 30))
        await window.applyCrop()

        #expect(window.shot.size == CGSize(width: 50, height: 30))
        #expect(colour(of: try image(window.shot), x: 50, y: 30) == "red")
        #expect(model.last?.id == window.shot.id)
        #expect(clipboard.recent.map(\.content) == [.image(png: window.shot.png)])
        #expect(test.pasteboard.data(forType: .png) == window.shot.png)

        window.take(.undo)
        #expect(window.shot.id == original.id)
        #expect(model.last?.id == original.id)
        #expect(clipboard.recent.map(\.content) == [.image(png: original.png)])
        #expect(test.pasteboard.data(forType: .png) == original.png)
    }

    @Test func croppingKeepsAPinnedOriginal() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard), original = window.shot
        clipboard.togglePin(try #require(clipboard.recent.first))
        let cropped = await model.crop(original, to: CGRect(x: 0, y: 0, width: 50, height: 30), clipboard: clipboard)
        #expect(clipboard.pinned.map(\.content) == [.image(png: original.png)])
        #expect(clipboard.recent.map(\.content) == [.image(png: try #require(cropped).png)])
    }

    @Test func croppingAnOlderShotLeavesTheNewestAlone() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard)
        _ = await model.take(.area, clipboard: clipboard)
        let newest = model.last?.id
        _ = await model.crop(window.shot, to: CGRect(x: 0, y: 0, width: 50, height: 30), clipboard: clipboard)
        #expect(model.last?.id == newest)
    }

    @Test func croppingASavedShotMakesASecondFileAndKeepsTheFirst() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard)
        window.saveButton.performClick(nil)
        let first = try #require(window.shot.savedTo), firstData = try Data(contentsOf: first)
        window.start(.crop)
        window.picture.crop?.drag(.init(x: 1, y: 0), from: CGRect(x: 0, y: 0, width: 100, height: 60), by: CGSize(width: -50, height: 0))
        await window.applyCrop()
        #expect(window.saveButton.title == "Save")
        window.saveButton.performClick(nil)
        #expect(window.shot.savedTo != first)
        #expect(try Data(contentsOf: first) == firstData)
        window.take(.undo)
        #expect(window.saveButton.title == "Show in Finder")
        #expect(window.shot.savedTo == first)
    }

    @Test func cancellingOrKeepingTheWholePictureChangesNothing() async throws {
        let model = shots.makeModel(), clipboard = test.makeModel()
        let window = try await openWindow(model, clipboard), original = window.shot
        window.start(.crop)
        window.cancelOperation(nil)  // Esc leaves the crop, not the window.
        #expect(window.picture.crop == nil)
        window.start(.crop)
        await window.applyCrop()
        #expect(window.shot.id == original.id)
        #expect(clipboard.recent.count == 1)
    }

    @Test func draggingAHandleInTheWindowMovesTheBox() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        window.start(.crop)
        window.layoutIfNeeded()
        let view = window.picture, frame = view.pictureFrame
        #expect(frame.width == 100)  // Small pictures aren't enlarged.
        view.press(at: CGPoint(x: frame.minX, y: frame.minY))
        view.pull(to: CGPoint(x: frame.minX + 30, y: frame.minY + 10))
        #expect(view.crop?.box == CGRect(x: 30, y: 10, width: 70, height: 50))
        #expect(view.handle(at: CGPoint(x: frame.minX + 65, y: frame.minY + 35)) == .move)
        #expect(view.handle(at: CGPoint(x: frame.minX - 60, y: frame.minY)) == nil)
    }

    @Test func everyTitleBarButtonFitsTheSmallestWindow() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        window.start(.crop)
        window.picture.crop?.drag(.init(x: 1, y: 0), from: CGRect(x: 0, y: 0, width: 100, height: 60), by: CGSize(width: -50, height: 0))
        window.layoutIfNeeded()
        #expect(isReachable(window.doneButton, in: window) && isReachable(window.cancelButton, in: window))
        await window.applyCrop()
        window.saveButton.performClick(nil)  // Now "Show in Finder", which is wider.
        window.setContentSize(ViewerWindow.smallestSize)
        window.layoutIfNeeded()
        #expect(window.titleVisibility == .hidden)  // macOS's own title once showed behind Undo.
        #expect(isReachable(window.saveButton, in: window))
        let place = { (button: NSButton) in button.convert(button.bounds, to: nil) }
        let row = [window.copyButton, window.saveButton, window.moreButton].map(place)
        #expect(zip(row, row.dropFirst()).allSatisfy { $0.maxX <= $1.minX })
        #expect(row.allSatisfy { abs($0.midY - row[0].midY) <= 0.5 && $0.width >= 20 && $0.maxX <= window.frame.width })
    }

    @Test func theMenuBesideSaveSavesFirstSoEditsHaveAHome() async throws {
        let window = try await openWindow(shots.makeModel(), test.makeModel())
        var opened: [URL] = [], shown: [URL] = []
        window.openFile = { opened.append($0) }
        window.showInFinder = { shown.append($0) }
        let menu = window.makeMenu()
        #expect(menu.items.map(\.title) == ["Open in Preview", "Show in Finder"])
        menu.performActionForItem(at: 0)
        menu.performActionForItem(at: 0)
        menu.performActionForItem(at: 1)
        let file = try #require(window.shot.savedTo)
        #expect(opened == [file, file] && shown == [file])
        #expect(FileManager.default.fileExists(atPath: file.path))
        window.saveButton.performClick(nil)
        #expect(shown == [file, file])
    }

    @Test func viewWindowHidesOnlyWhenItSitsOverAFullScreenApp() {
        func window(_ id: Int, app: Int, _ frame: CGRect, layer: Int = 0) -> [String: Any] {
            [
                kCGWindowNumber as String: NSNumber(value: id), kCGWindowOwnerPID as String: NSNumber(value: app),
                kCGWindowLayer as String: NSNumber(value: layer),
                kCGWindowBounds as String: frame.dictionaryRepresentation,
            ]
        }
        // The built-in screen below its camera, with a second screen on its right.
        let screens = [CGRect(x: 0, y: 32, width: 1512, height: 950), CGRect(x: 1512, y: 0, width: 3440, height: 1440)]
        let viewer = window(1, app: 7, CGRect(x: 500, y: 300, width: 500, height: 400))
        let full = window(2, app: 42, screens[0]), half = window(3, app: 42, CGRect(x: 756, y: 32, width: 756, height: 950))
        let ordinary = window(4, app: 42, CGRect(x: 100, y: 60, width: 1200, height: 800))
        let elsewhere = window(5, app: 42, screens[1])
        func hides(_ windows: [[String: Any]]) -> Bool {
            ScreenshotViewer.coversFullScreen(1, app: 42, in: windows, screens: screens)
        }
        #expect(hides([viewer, full]))
        #expect(hides([viewer, half]))
        #expect(hides([window(9, app: 42, screens[0], layer: 25), viewer, full]))
        #expect(!hides([full, viewer]))
        #expect(!hides([viewer, ordinary, full]))
        #expect(!hides([viewer, elsewhere]))
        #expect(!hides([full]))
    }

    @Test func viewWindowFitsTheScreenAndNeverEnlarges() {
        let space = CGSize(width: 1000, height: 800)
        func size(_ width: CGFloat, _ height: CGFloat) -> CGSize {
            ScreenshotViewer.windowSize(
                for: CGSize(width: width, height: height), frame: CGSize(width: 100, height: 70), in: space)
        }
        #expect(size(600, 400) == CGSize(width: 700, height: 470))
        #expect(size(2000, 1000) == CGSize(width: 900, height: 470))
        #expect(size(50, 20) == ViewerWindow.smallestSize)
    }
}
