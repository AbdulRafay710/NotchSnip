import CoreGraphics
import Testing
@testable import NotchSnip

@Suite struct NotchGeometryTests {
    // Measured on a 14-inch MacBook Pro.
    let geometry = NotchGeometry(
        screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
        leftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
        rightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
    )

    @Test func findsTheNotchBetweenTheMenuBarAreas() {
        #expect(geometry.notch == CGRect(x: 663.5, y: 950, width: 185, height: 32))
    }

    @Test func hiddenPanelIgnoresTheMenuBarBesideTheNotch() {
        let hover = geometry.hoverRect(for: PanelState(), layout: .list)
        #expect(hover.contains(CGPoint(x: 756, y: 970)))
        #expect(!hover.contains(CGPoint(x: 660, y: 970)))
        #expect(!hover.contains(CGPoint(x: 852, y: 970)))
        #expect(!hover.contains(CGPoint(x: 756, y: 945)))
    }

    @Test func topEdgeOfTheScreenCountsAsTheNotch() {
        #expect(geometry.hoverRect(for: PanelState(), layout: .list).contains(CGPoint(x: 756, y: 982)))
    }

    @Test func panelIsCentredOnTheNotchAndTouchesTheTop() {
        for layout in ClipboardLayout.allCases {
            for tab in PanelTab.allCases {
                var state = PanelState()
                state.open(tab)
                let frame = geometry.windowFrame(for: state, layout: layout)
                #expect(frame.midX == geometry.notch.midX)
                #expect(frame.maxY == 982)
                // A window larger than the panel would block the apps underneath.
                #expect(frame.size == geometry.visibleSize(for: state, layout: layout))
            }
        }
    }

    @Test func countdownGrowsOnlyToTheRightOfTheNotch() {
        let frame = geometry.countdownFrame, notch = geometry.notch
        #expect(frame.minX == notch.minX - NotchGeometry.countdownMargin)
        #expect(frame.maxX == notch.maxX + NotchGeometry.countdownWidth + NotchGeometry.countdownMargin)
        #expect(frame.maxY == notch.maxY)
    }

    @Test func drawTabGrowsOnlyToTheRightOfTheNotch() {
        var state = PanelState()
        state.start(.draw)
        state.workBegan()
        let hover = geometry.hoverRect(for: state, layout: .list), notch = geometry.notch
        #expect(hover.minX == notch.minX)
        #expect(hover.maxX == notch.maxX + NotchGeometry.drawTabWidth)
        #expect(hover.minY == notch.minY)  // Nothing hangs over the drawing.
    }

    @Test func previewWindowIsNoLargerThanThePreview() {
        var state = PanelState()
        state.showPreview()
        let frame = geometry.windowFrame(for: state, layout: .list)
        #expect(frame.size == geometry.visibleSize(for: state, layout: .list))
        #expect(frame.midX == geometry.notch.midX)
        #expect(frame.maxY == 982)
    }

    @Test func outlineReachesJustPastTheNotch() {
        #expect(geometry.hasNotch)
        #expect(geometry.outlineSize == CGSize(width: 188, height: 33.5))
    }

    @Test func screenWithoutANotchUsesTheTopCentre() {
        let external = NotchGeometry(
            screen: CGRect(x: 1512, y: 0, width: 1920, height: 1080), leftArea: nil, rightArea: nil)
        #expect(!external.hasNotch)
        #expect(external.notch.midX == 2472)
        #expect(external.notch.maxY == 1080)
    }
}
