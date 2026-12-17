import AppKit
import Observation
import SwiftUI

/// Connects the mouse and the window to the rules in `PanelState`.
@MainActor @Observable
final class NotchController {
    private(set) var state = PanelState()
    private(set) var geometry: NotchGeometry
    /// Goes up each time the shortcut asks for the search field.
    private(set) var searchRequests = 0
    /// When the welcome opened, so its little demo starts from the beginning.
    private(set) var welcomeBegan = Date.distantPast
    /// When the screenshot preview goes away. Nil while the pointer keeps it open.
    private(set) var previewEnds: Date?

    @ObservationIgnored let panel: NotchPanel
    @ObservationIgnored let settings: SettingsModel
    @ObservationIgnored let clipboard: ClipboardModel
    @ObservationIgnored let screenshots: ScreenshotModel
    @ObservationIgnored let drawing: DrawModel
    @ObservationIgnored private let canvases: DrawCanvases
    @ObservationIgnored private let screens: @MainActor () -> [DrawScreen]
    @ObservationIgnored let countdown = Countdown()
    @ObservationIgnored private let viewer = ScreenshotViewer()
    @ObservationIgnored private var lastTimer = CaptureTimer.off
    @ObservationIgnored private let previewTime: TimeInterval
    @ObservationIgnored private let secondLength: TimeInterval
    @ObservationIgnored private var previewTimer: Task<Void, Never>?
    @ObservationIgnored private let openDelay: Duration
    @ObservationIgnored private let closeDelay: Duration
    @ObservationIgnored private let pointer: () -> CGPoint
    @ObservationIgnored private var isHovering = false
    @ObservationIgnored private var pendingHover: Task<Void, Never>?
    @ObservationIgnored private var eventMonitors: [Any] = []
    /// The welcome's page while it waits: to open at start-up, or for System Settings to go. Pointing at the notch
    /// meanwhile opens the welcome, not the tabs, so they never flash up before it.
    @ObservationIgnored private var welcomeWaits: WelcomeStep?
    /// Opens System Settings. Tests replace it, so they never do.
    @ObservationIgnored var openPage: (URL) -> Void = { NSWorkspace.shared.open($0) }

    /// The delays stop the panel from opening when the pointer only passes over the notch,
    /// and from closing when it slips out for a moment.
    init(
        geometry: NotchGeometry = .current(),
        settings: SettingsModel = SettingsModel(),
        clipboard: ClipboardModel = ClipboardModel(),
        screenshots: ScreenshotModel = ScreenshotModel(),
        drawing: DrawModel = DrawModel(),
        screens: @escaping @MainActor () -> [DrawScreen] = DrawScreen.connected,
        openDelay: Duration = .milliseconds(150),
        closeDelay: Duration = .milliseconds(250),
        previewTime: TimeInterval = 3,
        secondLength: TimeInterval = 1,
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }
    ) {
        self.geometry = geometry
        self.settings = settings
        self.clipboard = clipboard
        self.screenshots = screenshots
        self.drawing = drawing
        self.screens = screens
        canvases = DrawCanvases(model: drawing)
        self.previewTime = previewTime
        self.secondLength = secondLength
        self.openDelay = openDelay
        self.closeDelay = closeDelay
        self.pointer = pointer
        panel = NotchPanel(frame: geometry.windowFrame(for: PanelState(), layout: settings.clipboardLayout))
        panel.ignoresMouseEvents = true
        let content = NSHostingView(rootView: NotchView(controller: self))
        content.sizingOptions = []  // The window's size comes from `fitWindow`.
        panel.contentView = NotchContent(content, size: CGSize(width: NotchGeometry.openWidth, height: 400))
        panel.onEscape = { [weak self] in self?.escape() }
        panel.onKey = { [weak self] in self?.drawingKey($0) ?? false }
        canvases.onStrokeBegan = { [weak self] in self?.strokeBegan() }
        canvases.onPointerMoved = { [weak self] in self?.pointerMoved() }
        canvases.onEscape = panel.onEscape
        canvases.onKey = panel.onKey
        drawing.onChange = { [weak self] in
            guard let self else { return }
            canvases.refresh()
            // The right-click menu can pick a tool that has no second row.
            if state.showsOptions, !drawing.tool.hasOptions { update { $0.showOptions(false) } }
        }
        viewer.onClose = { [weak self] in self?.settleKeyboard() }
        viewer.onPointerMoved = { [weak self] in self?.pointerMoved() }
        screenshots.drawings = { [weak self] in self?.canvases.windowNumbers ?? [] }
    }

    func show() {
        panel.orderFrontRegardless()

        // Watching the mouse needs no permission, unlike watching the keyboard.
        let moved = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        let clicked = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.clickedOutside()
                self?.viewer.clickedElsewhere()
            }
        }
        eventMonitors = [moved, clicked].compactMap { $0 }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.appCameToFront(id) }
        }
    }

    func select(_ tab: PanelTab) {
        if tab == .draw {
            if drawing.mode == .off { openDraw() }
        } else {
            leaveDraw(for: tab)
        }
        update { $0.select(tab) }
    }

    /// Settings always opens on its overview, with no section picked. Capture checks its permission.
    private func pageOpened(from old: PanelState, to new: PanelState) {
        guard new.isExpanded, !old.isExpanded || old.tab != new.tab else { return }
        switch new.tab {
        case .settings:
            settings.section = nil
            settings.refresh()
        case .capture: screenshots.refreshAccess()
        case .clipboard, .draw: break
        }
    }

    /// Finishes whatever is in use, and hides the panel. Drawings are put away, not deleted.
    func close() {
        putDrawingsAway()
        update { $0.close() }
    }

    /// Esc steps back once: from the right-click menu, then from a shape's handles, then from another tab,
    /// then out of Draw, which puts the drawings away.
    private func escape() {
        if state.welcome != nil {
            finishWelcome()
        } else if canvases.hasMenu {
            canvases.closeMenu()
        } else if drawing.selected != nil, state.tab == .draw {
            drawing.letGo()  // Fixes the newest shape in place.
        } else if state.tab != .draw {
            finishQuickTask()
        } else {
            close()
        }
    }

    func holdOpen() { update { $0.holdOpen() } }

    /// ⌃⌥V opens the Clipboard tab ready for typing, and pressing it again closes it.
    func toggleClipboard() {
        guard !screenshots.isBusy else { return }
        countdown.cancel()
        if state.isHeldOpen && state.tab == .clipboard {
            finishQuickTask()
        } else {
            leaveDraw(for: .clipboard)
            update { $0.open(.clipboard) }
            panel.makeKey()
            searchRequests += 1
        }
    }

    func pick(_ clip: Clip) {
        clipboard.copy(clip)
        finishQuickTask()
    }

    private func finishQuickTask() {
        update { $0.finishQuickTask() }
        clipboard.search = ""
        settleKeyboard()
    }

    /// Drawing needs the keyboard for Esc and its shortcuts. An open panel keeps it too if a click gave it one,
    /// because giving it back hides the panel for a moment.
    var keepsKeyboard: Bool { drawing.mode == .drawing || state.isExpanded }

    /// Takes the keyboard for drawing, or gives it back to the app in use. When another NotchSnip window closes,
    /// macOS hands its keyboard to the panel, even while that's hidden, and the user's ⌘V would end up there.
    private func settleKeyboard() {
        if drawing.mode == .drawing {
            if !canvases.hasKeyboard, !canvases.takeKeyboard(at: pointer()) { panel.makeKey() }
            return
        }
        if canvases.hasKeyboard { panel.makeKey() }  // Only the panel knows how to give it back.
        if !keepsKeyboard { panel.returnKeyboard() }
    }

    // MARK: Welcome and links

    func showWelcome(at step: WelcomeStep = .point) {
        guard !screenshots.isBusy else { return }
        countdown.cancel()
        stopPreviewTimer()
        welcomeWaits = nil
        welcomeBegan = Date()
        settings.refresh()
        screenshots.refreshAccess()
        update { $0.showWelcome(step) }
    }

    /// Opens the welcome after a moment, because starting up would make its animation stutter.
    func showWelcomeSoon(at step: WelcomeStep, after delay: Duration = .milliseconds(700)) {
        welcomeWaits = step
        Task {
            try? await Task.sleep(for: delay)
            guard let step = welcomeWaits else { return }
            welcomeWaits = nil
            guard !state.isOpen else { return }  // The user opened something else meanwhile.
            showWelcome(at: step)
        }
    }

    /// Without any bounce, because a page that swings past its place shows the edge of the next one.
    func turnWelcome(to step: WelcomeStep) {
        guard state.welcome != nil else { return }
        if step == .allow { screenshots.refreshAccess() }
        settings.welcomePage = step
        update(.smooth(duration: 0.42)) { $0.showWelcome(step) }
    }

    func finishWelcome() {
        settings.hasSeenWelcome = true
        settings.welcomePage = .point
        welcomeWaits = nil
        update { $0.stepAside() }
    }

    /// The welcome's Allow button. The first time, macOS asks, and the welcome stays: the question sits in the middle
    /// of the screen. After that, macOS only lets the user turn it on in System Settings.
    func allowScreenshotsInWelcome() {
        let hadAsked = screenshots.hasAskedForAccess
        screenshots.askForAccess()
        if !screenshots.isAllowed, hadAsked { openPage(Self.screenRecordingPage) }
    }

    /// The welcome steps aside while System Settings is in front, where it would cover the top of the window,
    /// and comes back on the same page afterwards, unless the user opened something else in the meantime.
    func appCameToFront(_ bundleID: String?) {
        if bundleID == Self.systemSettingsID {
            guard let step = state.welcome else { return }
            welcomeWaits = step
            update { $0.stepAside() }
        } else if let step = welcomeWaits {
            welcomeWaits = nil
            guard !state.isOpen else { return }
            showWelcome(at: step)
        }
    }

    private static let systemSettingsID = "com.apple.systempreferences"
    private static let screenRecordingPage = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    func open(_ link: AppLink) {
        finishQuickTask()  // The browser would otherwise open behind the panel.
        NSWorkspace.shared.open(link.url)
    }

    func openClipboardPermission() {
        close()
        let page = "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"
        if let url = URL(string: page) { NSWorkspace.shared.open(url) }
    }

    // MARK: Drawing

    /// The Draw tab opens with the mouse still working. Drawing starts when the user picks a tool.
    /// Earlier drawings come back at once, and only then is Draw in use before that.
    private func openDraw() {
        showCanvases()
        drawing.useMouse()
        if !drawing.drawings.isEmpty { update { $0.start(.draw) } }
        drawModeChanged()
    }

    private func showCanvases() {
        drawing.screens = screens()
        if panel.isVisible { canvases.show() }  // It isn't in tests, so nothing covers the real screen.
    }

    /// Another tab puts the pen down, so going back to work never draws by accident.
    /// A board stays for Capture, because the user may want a picture of it.
    private func leaveDraw(for tab: PanelTab) {
        guard drawing.mode == .drawing, tab != .capture || !drawing.showsBoard else { return }
        useMouse()
    }

    /// Starts with the last tool used.
    func startDrawing() {
        guard !screenshots.isBusy else { return }
        countdown.cancel()
        stopPreviewTimer()
        showCanvases()
        drawing.start()
        update { $0.start(.draw) }
        settleKeyboard()
    }

    /// ⌃⌥P starts drawing, then switches between drawing and the mouse.
    func toggleDrawing() {
        guard !screenshots.isBusy else { return }
        switch drawing.mode {
        case .off: startDrawing()
        case .drawing: useMouse()
        case .mouse:
            drawing.start()
            drawModeChanged()
        }
    }

    /// Clicks reach the user's apps, with the drawings still showing.
    func useMouse() {
        drawing.useMouse()
        ColourPicker.shared.close()
        update { $0.showOptions(false) }
        drawModeChanged()
    }

    /// The Done button. The drawings stay on the screen, and everything else goes back to normal.
    func finishDrawing() {
        useMouse()
        update { $0.close() }
    }

    /// The six pens share a button. It picks the last one used, with the others in the second row.
    func pickPens() {
        if drawing.mode == .drawing, drawing.tool.isPen {
            update { $0.showOptions(!$0.showsOptions) }
        } else {
            pickPen(drawing.pen)
        }
    }

    func pickPen(_ pen: DrawTool) {
        drawing.pick(pen)
        update { $0.showOptions(true) }
        drawModeChanged()
    }

    /// Clicking the tool in use again opens its second row, or closes it. Shapes opens it at once.
    func pickTool(_ tool: DrawTool) {
        let isAgain = drawing.mode == .drawing && drawing.tool == tool
        drawing.pick(tool)
        update { $0.showOptions(tool.hasOptions && (isAgain ? !$0.showsOptions : $0.showsOptions || tool == .shapes)) }
        drawModeChanged()
    }

    private func drawModeChanged() {
        update {
            if drawing.mode == .drawing, $0.activeTab == nil { $0.start(.draw) }
            $0.useMouse(drawing.mode == .mouse)
        }
        settleKeyboard()
    }

    /// What's on the screen with the notch. The toolbar's board button changes that one.
    var notchSurface: DrawSurface { notchScreen.map { drawing.page(on: $0.id).surface } ?? .screen }
    private var notchScreen: DrawScreen? {
        drawing.screens.first { $0.frame.contains(CGPoint(x: geometry.notch.midX, y: geometry.notch.midY)) }
    }

    func switchBoard() {
        guard let notchScreen else { return }
        drawing.switchBoard(on: notchScreen.id)
        drawModeChanged()
    }

    private func putDrawingsAway() {
        guard drawing.mode != .off else { return }
        drawing.stop()
        if canvases.hasKeyboard { panel.makeKey() }
        canvases.hide()
        ColourPicker.shared.close()
    }

    private func strokeBegan() {
        update { $0.workBegan() }
        settleKeyboard()  // Another app may have taken it, for example with ⌘Tab.
    }

    /// Single keys only mean something while drawing. Returns whether the key was one of them.
    func drawingKey(_ event: NSEvent) -> Bool {
        guard drawing.hasShortcuts, drawing.mode == .drawing, !state.isExpanded || state.tab == .draw
        else { return false }
        let backspace: UInt16 = 51
        let key = event.charactersIgnoringModifiers?.lowercased()
        switch event.modifierFlags.intersection([.command, .shift, .option, .control]) {
        case .command where key == "z": drawing.undo()
        case [.command, .shift] where key == "z": drawing.redo()
        case [] where event.keyCode == backspace: drawing.clear()
        case [] where key == "w":
            guard let screen = drawing.screens.first(where: { $0.frame.contains(pointer()) }) else { return false }
            drawing.switchBoard(on: screen.id)
        case []:
            guard let tool = DrawTool.onScreen.first(where: { $0.key == key }) else { return false }
            drawing.pick(tool)
            update { $0.showOptions($0.showsOptions && tool.hasOptions) }
        default: return false
        }
        return true
    }

    // MARK: Screenshots

    /// Takes a screenshot. While the user is still choosing one, this switches to the new mode instead.
    /// Only the Capture tab's buttons and Retake use the timer. A shortcut takes its shot at once,
    /// and ends a countdown that's running.
    func capture(_ mode: CaptureMode, replacing old: Screenshot? = nil, timer: CaptureTimer = .off) {
        guard !screenshots.isBusy else { return screenshots.change(to: mode) }
        countdown.cancel()
        screenshots.refreshAccess()
        guard screenshots.isAllowed else { return openCapture() }
        stopPreviewTimer()
        canvases.tidyForScreenshot()
        update { $0.stepAside() }
        guard timer != .off else { return shoot(mode, replacing: old, timer: timer) }
        countdown.start(TimeInterval(timer.rawValue) * secondLength, geometry: geometry, isShown: panel.isVisible) {
            [weak self] in self?.shoot(mode, replacing: old, timer: timer)
        }
    }

    private func shoot(_ mode: CaptureMode, replacing old: Screenshot?, timer: CaptureTimer) {
        canvases.tidyForScreenshot()
        Task {
            let result = await screenshots.take(mode, replacing: old, clipboard: clipboard)
            settleKeyboard()  // Choosing an area takes it, and the user may paste at once.
            switch result {
            case .taken:
                lastTimer = timer
                update { $0.showPreview() }
                startPreviewTimer()
            case .failed: openCapture()
            case .cancelled: break
            }
        }
    }

    func retakeScreenshot() {
        guard let last = screenshots.last else { return }
        capture(last.mode, replacing: last, timer: lastTimer)
    }

    func saveScreenshot() {
        guard let last = screenshots.last else { return }
        screenshots.save(last)
        if state.showsPreview, previewEnds != nil { startPreviewTimer() }
    }

    func viewScreenshot() {
        guard let last = screenshots.last else { return }
        stopPreviewTimer()
        stepAsideForWindow()
        viewer.show(last, model: screenshots, clipboard: clipboard)
    }

    func showScreenshotInFinder() {
        guard let file = screenshots.last?.savedTo else { return }
        stopPreviewTimer()
        stepAsideForWindow()
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    /// A window would open underneath the drawings, so they're put away first.
    private func stepAsideForWindow() {
        if drawing.mode == .off { update { $0.stepAside() } } else { close() }
    }

    func allowScreenshots() {
        let hadAsked = screenshots.hasAskedForAccess
        screenshots.askForAccess()
        guard !screenshots.isAllowed else { return }
        close()  // The prompt and System Settings would otherwise sit behind the panel.
        if hadAsked { openPage(Self.screenRecordingPage) }
    }

    /// Shows what went wrong, or the permission to turn on.
    private func openCapture() {
        stopPreviewTimer()
        update { $0.open(.capture) }
        panel.makeKey()
    }

    /// The preview waits while the pointer is on it, then starts its countdown again.
    func previewHovered(_ inside: Bool) {
        guard state.showsPreview else { return }
        if inside { stopPreviewTimer() } else { startPreviewTimer() }
    }

    /// From 1 down to 0.
    func previewTimeLeft(at date: Date) -> Double {
        guard let previewEnds else { return 1 }
        return min(1, max(0, previewEnds.timeIntervalSince(date) / previewTime))
    }

    private func startPreviewTimer() {
        stopPreviewTimer()
        previewEnds = Date(timeIntervalSinceNow: previewTime)
        previewTimer = Task { [weak self, previewTime] in
            try? await Task.sleep(for: .seconds(previewTime))
            guard !Task.isCancelled, let self else { return }
            // It can appear under a still pointer, which sends no hover event.
            if state.showsPreview, isPointerInside { return startPreviewTimer() }
            update { $0.hidePreview() }
        }
    }

    private func stopPreviewTimer() {
        previewTimer?.cancel()
        previewTimer = nil
        previewEnds = nil
    }

    /// A click in another app. In Mouse mode the toolbar gets out of the way.
    /// The screenshot preview ignores these clicks, so the user can paste right away.
    func clickedOutside() {
        guard !state.showsPreview, state.welcome == nil else { return }
        update { $0.activeTab == nil ? $0.close() : $0.workBegan() }
    }

    func pointerMoved() {
        guard !countdown.isRunning else { return }  // The notch cancels the countdown then.
        let inside = isPointerInside
        guard inside != isHovering else { return }
        isHovering = inside
        pendingHover?.cancel()
        pendingHover = Task { [weak self, openDelay, closeDelay] in
            try? await Task.sleep(for: inside ? openDelay : closeDelay)
            guard !Task.isCancelled else { return }
            self?.finishHover(expectedInside: inside)
        }
    }

    private var isPointerInside: Bool {
        geometry.hoverRect(for: state, layout: settings.clipboardLayout).contains(pointer())
    }

    /// For the welcome's glow. It reaches past the top of the screen, like `NotchGeometry.hoverRect`.
    var isPointingAtNotch: Bool {
        var area = geometry.notch
        area.size.height += 10
        return area.contains(pointer())
    }

    /// Checks the pointer again, because no mouse events arrive while it is over our own window.
    private func finishHover(expectedInside: Bool) {
        isHovering = isPointerInside
        guard isHovering == expectedInside, !countdown.isRunning else { return }
        if expectedInside, let step = welcomeWaits, !state.isOpen { return showWelcome(at: step) }
        update { expectedInside ? $0.hoverStarted() : $0.hoverEnded() }
        // The panel reopens on the last tab. Draw switched itself off if no tool was picked.
        if state.isExpanded, state.tab == .draw, drawing.mode == .off { openDraw() }
    }

    private func update(
        _ animation: Animation = .spring(duration: 0.35, bounce: 0.15), _ change: (inout PanelState) -> Void
    ) {
        var newState = state
        change(&newState)
        guard newState != state else { return }
        let didClose = state.isExpanded && !newState.isExpanded
        let canClick = newState.isOpen
        fitWindow(to: newState)
        pageOpened(from: state, to: newState)
        withAnimation(animation) { state = newState }
        // When the panel isn't open, clicks must reach the menu bar and apps underneath.
        panel.ignoresMouseEvents = !canClick
        isHovering = isPointerInside
        if didClose {
            clipboard.search = ""
            clipboard.hovered = nil
            screenshots.hovered = nil
        }
        if didClose, newState.activeTab == nil, drawing.drawings.isEmpty { putDrawingsAway() }  // Only looked at Draw.
        if !canClick { settleKeyboard() }  // Clicking Save in the preview takes it too.
    }

    /// Grows the window before the panel animates, and shrinks it once the animation is over.
    private func fitWindow(to newState: PanelState) {
        let frame = geometry.windowFrame(for: newState, layout: settings.clipboardLayout)
        // The preview only appears when nothing larger is showing, so it needn't wait.
        let room = frame.union(panel.frame)
        if newState.showsPreview || room == frame {
            panel.setFrame(frame, display: true)
        } else {
            panel.setFrame(room, display: true)  // Wider but shorter, for example. Both must fit until it's over.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                self?.resetWindowFrame()
            }
        }
    }

    private func resetWindowFrame() {
        panel.setFrame(geometry.windowFrame(for: state, layout: settings.clipboardLayout), display: true)
    }

    private func screensChanged() {
        geometry = .current()
        countdown.cancel()
        screenshots.cancel()
        if drawing.mode != .off {
            canvases.hide()
            drawing.screens = screens()
            if panel.isVisible { canvases.show() }
        }
        resetWindowFrame()
        isHovering = isPointerInside
    }
}

extension DrawScreen {
    @MainActor static func connected() -> [DrawScreen] {
        NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let id = screen.deviceDescription[key] as? CGDirectDisplayID else { return nil }
            return DrawScreen(id: id, frame: screen.frame, scale: screen.backingScaleFactor)
        }
    }
}

extension NotchGeometry {
    /// Prefers the screen with a notch, then the main screen.
    @MainActor static func current() -> NotchGeometry {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        return NotchGeometry(
            screen: screen?.frame ?? .zero,
            leftArea: screen?.auxiliaryTopLeftArea,
            rightArea: screen?.auxiliaryTopRightArea
        )
    }
}
