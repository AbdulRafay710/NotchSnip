import Testing
@testable import NotchSnip

@Suite struct PanelStateTests {
    @Test func startsHidden() {
        #expect(PanelState().isHidden)
    }

    @Test func hoverOpensAndLeavingHides() {
        var state = PanelState()
        state.hoverStarted()
        #expect(state.isExpanded)
        state.hoverEnded()
        #expect(state.isHidden)
    }

    @Test func remembersTheLastTab() {
        var state = PanelState()
        state.hoverStarted()
        state.select(.clipboard)
        state.hoverEnded()
        state.hoverStarted()
        #expect(state.tab == .clipboard)
    }

    @Test func activeFeatureStaysOpenWhenPointerLeaves() {
        var state = PanelState()
        state.start(.draw)
        state.hoverEnded()
        #expect(state.isExpanded)
        #expect(state.tab == .draw)
    }

    @Test func hoveringWhileWorkingReturnsToTheFeatureNotTheMenu() {
        var state = PanelState()
        state.start(.draw)
        state.workBegan()
        #expect(state.isCollapsed)
        state.hoverStarted()
        #expect(state.isExpanded)
        #expect(state.tab == .draw)
        #expect(state.activeTab == .draw)
    }

    @Test func lookingAtAnotherTabDoesNotEndTheFeature() {
        var state = PanelState()
        state.start(.draw)
        state.select(.clipboard)
        #expect(state.tab == .clipboard)
        #expect(state.activeTab == .draw)
        state.hoverEnded()
        #expect(state.tab == .draw)
    }

    @Test func workDoesNothingWithoutAnActiveFeature() {
        var state = PanelState()
        state.hoverStarted()
        state.workBegan()
        #expect(state.isExpanded)
    }

    @Test func closingHidesAndEndsTheFeature() {
        var state = PanelState()
        state.start(.draw)
        state.close()
        #expect(state.isHidden)
        #expect(state.activeTab == nil)
    }

    @Test func theSecondRowBelongsToTheOpenToolbarOnly() {
        var state = PanelState()
        state.showOptions(true)
        #expect(!state.showsOptions)
        state.start(.draw)
        state.showOptions(true)
        #expect(state.showsOptions)
        state.workBegan()
        state.hoverStarted()
        #expect(state.showsOptions)  // As it was left, so another pen is one click away.
        state.useMouse(true)
        state.close()
        #expect(!state.showsOptions)
    }

    @Test func openedByShortcutStaysUntilClosed() {
        var state = PanelState()
        state.open(.clipboard)
        state.hoverEnded()
        #expect(state.isExpanded)
        state.close()
        state.hoverStarted()
        state.hoverEnded()
        #expect(state.isHidden)
    }

    @Test func typingKeepsThePanelOpenWhenThePointerLeaves() {
        var state = PanelState()
        state.holdOpen()
        #expect(state.isHidden)
        state.hoverStarted()
        state.holdOpen()
        state.hoverEnded()
        #expect(state.isExpanded)
    }

    @Test func pickingAClipHidesThePanel() {
        var state = PanelState()
        state.open(.clipboard)
        state.finishQuickTask()
        #expect(state.isHidden)
    }

    @Test func previewReplacesThePanelAndHoveringDoesNotOpenTheMenu() {
        var state = PanelState()
        state.open(.clipboard)
        state.showPreview()
        #expect(state.showsPreview && !state.isExpanded && !state.isHidden)
        state.hoverStarted()
        #expect(state.showsPreview && !state.isExpanded)
        state.hidePreview()
        #expect(state.isHidden)
    }

    @Test func openingATabReplacesThePreview() {
        var state = PanelState()
        state.showPreview()
        state.open(.clipboard)
        #expect(state.isExpanded && !state.showsPreview)
    }

    @Test func screenshotsNeverEndDrawing() {
        var state = PanelState()
        state.start(.draw)
        state.select(.capture)
        state.showPreview()
        #expect(state.activeTab == .draw)
        #expect(!state.isCollapsed)
        state.hidePreview()
        #expect(state.isCollapsed)
        #expect(state.tab == .draw)
    }

    @Test func pickingAClipWhileDrawingReturnsToDraw() {
        var state = PanelState()
        state.start(.draw)
        state.workBegan()
        state.open(.clipboard)
        state.hoverStarted()  // Reaching for a clip must not switch back to Draw.
        #expect(state.tab == .clipboard)
        state.finishQuickTask()
        #expect(state.isExpanded)
        #expect(state.tab == .draw)
        #expect(state.activeTab == .draw)
    }
}
