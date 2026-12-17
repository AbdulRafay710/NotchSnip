import AppKit
import Testing
@testable import NotchSnip

@Suite struct SelectionTests {
    /// A Retina screen with a larger standard one to its right, sitting a little lower.
    let desktop = FrozenDesktop(
        screens: [
            FrozenScreen(frame: CGRect(x: 0, y: 0, width: 100, height: 60), image: quarters(width: 200, height: 120)),
            FrozenScreen(frame: CGRect(x: 100, y: -20, width: 200, height: 100), image: quarters(width: 200, height: 100)),
        ],
        windows: [
            FrozenWindow(id: 1, frame: CGRect(x: 10, y: 10, width: 30, height: 30), isMenu: true),
            FrozenWindow(id: 2, frame: CGRect(x: 0, y: 0, width: 80, height: 50), isMenu: false),
        ])

    private func state(_ mode: CaptureMode) -> SelectionState {
        SelectionState(desktop: desktop, mode: mode, pointer: .zero)
    }

    @Test func cutsTheRightPartOfARetinaScreen() throws {
        let top = try #require(desktop.cut(CGRect(x: 0, y: 30, width: 50, height: 30)))
        #expect(top.scale == 2)
        #expect(top.image.width == 100 && top.image.height == 60)
        #expect(colour(of: top.image, x: 2, y: 2) == "red")
        #expect(colour(of: top.image, x: 97, y: 57) == "red")
        let bottom = try #require(desktop.cut(CGRect(x: 50, y: 0, width: 50, height: 30)))
        #expect(colour(of: bottom.image, x: 2, y: 2) == "white")
    }

    @Test func cutsFromTheSecondScreen() throws {
        let cut = try #require(desktop.cut(CGRect(x: 110, y: -15, width: 40, height: 20)))
        #expect(cut.scale == 1)
        #expect(cut.image.width == 40 && cut.image.height == 20)
        #expect(colour(of: cut.image, x: 5, y: 5) == "blue")
    }

    @Test func partsOffScreenAreLeftOut() throws {
        let cut = try #require(desktop.cut(CGRect(x: -20, y: 40, width: 40, height: 40)))
        #expect(cut.image.width == 40 && cut.image.height == 40)
        #expect(desktop.cut(CGRect(x: 500, y: 500, width: 10, height: 10)) == nil)
    }

    @Test func draggingAnyDirectionGivesTheSameArea() {
        var state = state(.area)
        state.press(at: CGPoint(x: 40, y: 10))
        state.drag(to: CGPoint(x: 10, y: 50))
        #expect(state.highlight == CGRect(x: 10, y: 10, width: 30, height: 40))
        #expect(state.release(at: CGPoint(x: 10, y: 50)) == .area(CGRect(x: 10, y: 10, width: 30, height: 40)))
    }

    @Test func anAreaStaysOnTheScreenWhereItBegan() {
        var state = state(.area)
        state.press(at: CGPoint(x: 50, y: 10))
        state.drag(to: CGPoint(x: 250, y: -10))
        #expect(state.area == CGRect(x: 50, y: 0, width: 50, height: 10))
    }

    @Test func aPlainClickIsNotAnArea() {
        var state = state(.area)
        state.press(at: CGPoint(x: 50, y: 10))
        state.drag(to: CGPoint(x: 51, y: 11))
        #expect(state.release(at: CGPoint(x: 51, y: 11)) == nil)
        #expect(state.area == nil)
    }

    @Test func clickingPicksTheFrontWindowAndEmptySpacePicksNothing() {
        var state = state(.window)
        state.move(to: CGPoint(x: 20, y: 20))
        #expect(state.highlight == desktop.windows[0].frame)
        #expect(state.release(at: CGPoint(x: 20, y: 20)) == .window(desktop.windows[0]))
        #expect(state.release(at: CGPoint(x: 60, y: 20)) == .window(desktop.windows[1]))
        #expect(state.release(at: CGPoint(x: 95, y: 55)) == nil)
    }

    // MARK: Crop box

    @Test func cropHandlesStopAtTheEdgesAndTheSmallestSize() {
        var crop = CropState(picture: CGSize(width: 200, height: 100))
        crop.drag(.init(x: -1, y: 1), from: crop.box, by: CGSize(width: -50, height: 50))
        #expect(crop.isWhole)
        crop.drag(.init(x: -1, y: 0), from: crop.box, by: CGSize(width: 500, height: 40))
        #expect(crop.box == CGRect(x: 180, y: 0, width: 20, height: 100))
    }

    @Test func movingTheCropBoxKeepsItsSizeAndStaysInside() {
        var crop = CropState(picture: CGSize(width: 200, height: 100))
        crop.drag(.init(x: 1, y: 1), from: crop.box, by: CGSize(width: -100, height: -50))
        crop.drag(.move, from: crop.box, by: CGSize(width: 30, height: 500))
        #expect(crop.box == CGRect(x: 30, y: 50, width: 100, height: 50))
    }

    @Test func aTinyPictureCanStillBeCroppedSafely() {
        var crop = CropState(picture: CGSize(width: 8, height: 8))
        crop.drag(.init(x: 1, y: 0), from: crop.box, by: CGSize(width: -5, height: 0))
        #expect(crop.isWhole)
    }

    @Test func switchingModesForgetsTheArea() {
        var state = state(.area)
        state.press(at: CGPoint(x: 10, y: 10))
        state.drag(to: CGPoint(x: 40, y: 40))
        state.change(to: .window)
        #expect(state.area == nil)
        state.change(to: .area)
        #expect(state.highlight == nil)
    }

    /// A see-through picture with a solid middle, like a menu photographed alone.
    private func menuPicture(_ size: CGSize, border: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.3, green: 0.3, blue: 0.3, alpha: 0.9))
        context.fill(CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2)
            .insetBy(dx: border * 2, dy: border * 2))
        return context.makeImage()!
    }

    @Test func aWindowIsPhotographedExactlyWhereItWasLitUp() {
        // Chrome's page in full screen on the user's MacBook: under the tabs and toolbar, which are windows too.
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let page = FrozenWindow(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 861), isMenu: false)
        #expect(page.mainScreen(among: [laptop]) == laptop)
        #expect(page.area(on: laptop) == CGRect(x: 0, y: 121, width: 1512, height: 861))
    }

    @Test func aWindowAcrossTwoScreensIsTakenFromTheOneShowingMostOfIt() {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), monitor = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        let window = FrozenWindow(id: 1, frame: CGRect(x: 1400, y: 100, width: 800, height: 600), isMenu: false)
        #expect(window.mainScreen(among: [laptop, monitor]) == monitor)
        #expect(window.area(on: monitor) == CGRect(x: 0, y: 540, width: 688, height: 600))
        let gone = FrozenWindow(id: 2, frame: CGRect(x: -900, y: 0, width: 800, height: 600), isMenu: false)
        #expect(gone.mainScreen(among: [laptop, monitor]) == nil)
        #expect(gone.area(on: laptop) == nil)
    }

    @Test func clearEdgesAreLeftOutOfWindowPictures() {
        let strip = windowPicture(width: 60, height: 40, drawn: CGRect(x: 0, y: 0, width: 45, height: 40))
        #expect(strip.withoutClearEdges().width == 45)
        #expect(strip.withoutClearEdges().height == 40)
        let around = windowPicture(width: 60, height: 40, drawn: CGRect(x: 5, y: 3, width: 40, height: 30)).withoutClearEdges()
        #expect(around.width == 40)
        #expect(around.height == 30)
    }

    @Test func roundedCornersOrAnEmptyPictureKeepTheirSize() {
        let whole = windowPicture(width: 60, height: 40, drawn: CGRect(x: 0, y: 0, width: 60, height: 40), corner: 10)
        #expect(whole.withoutClearEdges() === whole)
        let empty = windowPicture(width: 60, height: 40, drawn: .zero)
        #expect(empty.withoutClearEdges() === empty)
    }

    @Test func standardMenusLoseTheirClearBorder() {
        // The File menu in the user's photo: a 402 × 433 window around a much smaller menu.
        let menu = FrozenWindow(id: 1, frame: CGRect(x: 20, y: 500, width: 402, height: 433), isMenu: true)
        let trimmed = menu.withoutClearBorder(menuPicture(menu.frame.size, border: 75))
        #expect(trimmed.frame == CGRect(x: 95, y: 575, width: 252, height: 283))
    }

    @Test func menusDrawnByAppsAndOrdinaryWindowsKeepTheirSize() {
        let frame = CGRect(x: 20, y: 500, width: 402, height: 433)
        let chrome = FrozenWindow(id: 1, frame: frame, isMenu: true)
        #expect(chrome.withoutClearBorder(menuPicture(frame.size, border: 0)) == chrome)
        let window = FrozenWindow(id: 2, frame: frame, isMenu: false)
        #expect(window.withoutClearBorder(menuPicture(frame.size, border: 75)) == window)
        let small = FrozenWindow(id: 3, frame: CGRect(x: 0, y: 0, width: 120, height: 60), isMenu: true)
        #expect(small.withoutClearBorder(menuPicture(small.frame.size, border: 0)) == small)
    }

    @Test func readsTheWindowListAndSkipsWhatCannotBePicked() {
        func window(_ id: Int, layer: Int32, owner: Int = 7, alpha: Double = 1, width: Int = 300) -> [String: Any] {
            [
                kCGWindowNumber as String: NSNumber(value: id), kCGWindowLayer as String: NSNumber(value: layer),
                kCGWindowOwnerPID as String: NSNumber(value: owner), kCGWindowAlpha as String: NSNumber(value: alpha),
                kCGWindowBounds as String: CGRect(x: 10, y: 100, width: width, height: 200).dictionaryRepresentation,
            ]
        }
        let list = FrozenWindow.list(
            from: [
                window(1, layer: CGWindowLevelForKey(.popUpMenuWindow)),
                window(2, layer: CGWindowLevelForKey(.statusWindow)),
                window(3, layer: CGWindowLevelForKey(.dockWindow)),
                window(4, layer: 0, owner: 42),
                window(5, layer: 0, alpha: 0),
                window(6, layer: 0, width: 5),
                window(7, layer: CGWindowLevelForKey(.desktopWindow)),
                window(8, layer: 0),
            ],
            mainScreenHeight: 900, ownProcess: 42)
        #expect(list.map(\.id) == [1, 8])
        #expect(list.map(\.isMenu) == [true, false])
        // macOS counts from the top of the screen, AppKit from the bottom.
        #expect(list.last?.frame == CGRect(x: 10, y: 600, width: 300, height: 200))
    }
}
