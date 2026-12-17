import AppKit
import VisionKit

/// Shows a screenshot in its own window. NotchSnip is the app in front while the user works in it, because pinches
/// only go there. Closing it returns the user to the app they were in.
@MainActor
final class ScreenshotViewer {
    private(set) var window: ViewerWindow?
    private(set) var isHidden = false
    var onClose: () -> Void = {}
    /// While NotchSnip is in front, macOS doesn't report the pointer's movements outside this window.
    var onPointerMoved: () -> Void = {}
    private let front: FrontApp
    private let pointer: () -> CGPoint
    private var pointerTimer: Timer?
    private var lastClick = Date.distantPast
    /// macOS put the user's app in front by itself, because the pointer went to the top of the screen.
    private var lostAtTop = false

    init(front: FrontApp = FrontApp(), pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }) {
        self.front = front
        self.pointer = pointer
    }

    func show(_ shot: Screenshot, model: ScreenshotModel, clipboard: ClipboardModel) {
        // One that was hidden comes back as it was, with its crop, marks and undo.
        if let window, isHidden, window.shot.id == shot.id {
            isHidden = false
            return place(window)
        }
        // A window stays on the desktop where it first opened, so each shot gets a new one on the current desktop.
        window?.onClose = {}  // The new one takes over, so there's nothing to give back yet.
        window?.close()
        isHidden = false
        let window = ViewerWindow(shot: shot, model: model, clipboard: clipboard)
        window.onLostFocus = { [weak self] in self?.lostFocus() }
        window.onClick = { [weak self] in self?.front.take() }
        window.onClose = { [weak self] in
            self?.stopFollowingPointer()
            self?.front.giveBack()
            self?.onClose()
        }
        self.window = window
        place(window)
    }

    /// Centres the window on the screen with the pointer, and gives it the keyboard.
    private func place(_ window: ViewerWindow) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let space = screen?.visibleFrame ?? .zero
        window.fitPicture(in: space.size)
        window.setFrameOrigin(CGPoint(
            x: space.midX - window.frame.width / 2, y: space.midY - window.frame.height / 2))
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        front.take()  // After the window is there, or macOS might look for one on another desktop.
        followPointer()
    }

    private func followPointer() {
        pointerTimer?.invalidate()
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
    }

    func checkPointer() {
        if lostAtTop, !isPointerAtTop {
            lostAtTop = false
            if NSApp.keyWindow == nil {  // Otherwise the user is typing in the panel.
                front.take()
                window?.makeKey()
            }
        }
        if front.isOurs { onPointerMoved() }
    }

    private func stopFollowingPointer() {
        lostAtTop = false
        pointerTimer?.invalidate()
        pointerTimer = nil
    }

    // MARK: Full screen

    /// Over a full-screen app, macOS puts that app in front as soon as the pointer reaches the top of the screen,
    /// where the notch is. The user is still here then, so the window stays and NotchSnip comes back in front after.
    func lostFocus() {
        if isPointerAtTop, Date().timeIntervalSince(lastClick) > 0.5 { lostAtTop = true } else { hideOverFullScreen() }
    }

    func clickedElsewhere() {
        lastClick = Date()
        lostAtTop = false
        hideOverFullScreen()
    }

    private var isPointerAtTop: Bool {
        let point = pointer()
        // The very top counts too, which `contains` leaves out.
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: 0, dy: -1).contains(point) }) else { return false }
        return point.y > screen.frame.maxY - 40
    }

    /// macOS keeps this window above a full-screen app even after the user goes back to that app,
    /// so it hides then. On a normal desktop it simply goes behind, like any window.
    private func hideOverFullScreen() {
        Task {
            try? await Task.sleep(for: .milliseconds(150))  // Lets macOS bring the clicked window forward first.
            guard let window, window.isVisible, NSApp.keyWindow == nil,
                let app = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
            else { return }
            let mainHeight = NSScreen.screens.first?.frame.height ?? 0
            let screens = NSScreen.screens.map { screen in
                // Full-screen windows stop below the camera. The window list counts from the top.
                CGRect(
                    x: screen.frame.minX, y: mainHeight - screen.frame.maxY + screen.safeAreaInsets.top,
                    width: screen.frame.width, height: screen.frame.height - screen.safeAreaInsets.top)
            }
            guard Self.coversFullScreen(CGWindowID(window.windowNumber), app: app, in: info, screens: screens) else { return }
            isHidden = true
            stopFollowingPointer()
            window.orderOut(nil)
        }
    }

    /// Whether our window is above, and over, the front window of an app that fills a screen's height.
    /// Two apps sharing a full screen are each narrower than it, so only the height counts.
    static func coversFullScreen(
        _ viewer: CGWindowID, app: Int32, in info: [[String: Any]], screens: [CGRect]
    ) -> Bool {
        let frame = { (window: [String: Any]) in
            (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        }
        guard let ours = info.firstIndex(where: { $0[kCGWindowNumber as String] as? CGWindowID == viewer }),
            let theirs = info.firstIndex(where: {
                $0[kCGWindowOwnerPID as String] as? Int32 == app && $0[kCGWindowLayer as String] as? Int == 0
                    && frame($0).height >= 100
            }), ours < theirs
        else { return false }
        let front = frame(info[theirs])
        return front.intersects(frame(info[ours]))
            && screens.contains { front.intersects($0) && front.minY <= $0.minY + 1 && front.maxY >= $0.maxY - 1 }
    }

    /// Full size when it fits, smaller when it doesn't, and never too small to hold the tools and buttons.
    /// `frame` is the room the window needs around the picture.
    static func windowSize(for picture: CGSize, frame: CGSize, in space: CGSize) -> CGSize {
        let smallest = ViewerWindow.smallestSize
        guard picture.width > 0, picture.height > 0 else { return smallest }
        let scale = min(1, space.width * 0.8 / picture.width, space.height * 0.8 / picture.height)
        return CGSize(
            width: max(smallest.width, picture.width * scale + frame.width),
            height: max(smallest.height, picture.height * scale + frame.height))
    }
}

/// A screenshot with its tools always ready. The title bar holds Copy and Save. Cancel and Done take their place
/// while there are marks or a crop to finish.
final class ViewerWindow: NSPanel {
    /// Fits the pill of tools, and their options in one row.
    static let smallestSize = CGSize(width: 680, height: 400)

    private(set) var shot: Screenshot
    /// The pictures before each crop and mark up, so Undo can bring them back, and the ones Redo can.
    private var earlier: [Screenshot] = []
    private var later: [Screenshot] = []
    private let model: ScreenshotModel
    private let clipboard: ClipboardModel
    private let defaults: UserDefaults
    private var isWorking = false
    private var saveFailed = false
    /// While the words are lit up, or being read.
    private(set) var showsText = false
    /// What the middle of the title bar says while the words are lit up.
    private var textNote = ""
    /// For a moment after copying, so the button can say so.
    private var didCopy: Task<Void, Never>? { didSet { oldValue?.cancel() } }

    let pane: ViewerPane
    var picture: CropView { pane.picture }
    let copyButton = TitleBarButton(), cancelButton = TitleBarButton(), doneButton = TitleBarButton()
    let saveButton = TitleBarButton(), moreButton = TitleBarButton()
    private let buttons = NSStackView(), saveGroup = NSStackView()

    var onLostFocus: () -> Void = {}, onClose: () -> Void = {}, onClick: () -> Void = {}
    /// Tests replace these, so they never open the real apps.
    var openFile: @MainActor (URL) -> Void = ViewerWindow.openInPreview
    var showInFinder: @MainActor (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }

    var findDetails: (Screenshot) async throws -> [CGRect] = { try await PrivateDetails.find(in: $0.png, size: $0.size) }

    init(shot: Screenshot, model: ScreenshotModel, clipboard: ClipboardModel, defaults: UserDefaults = .standard) {
        self.shot = shot
        self.model = model
        self.clipboard = clipboard
        self.defaults = defaults
        pane = ViewerPane(picture: CropView(image: Self.image(of: shot)))
        super.init(
            contentRect: CGRect(origin: .zero, size: Self.smallestSize),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered, defer: false)
        title = "Screenshot"
        titleVisibility = .hidden  // The pane shows its own, where there's room for it.
        titlebarAppearsTransparent = true
        appearance = NSAppearance(named: .darkAqua)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = false
        allowsToolTipsWhenApplicationIsInactive = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentMinSize = Self.smallestSize
        contentView = pane
        picture.onChange = { [weak self] in self?.updateTitle() }
        pane.onMarksChange = { [weak self] in self?.updateButtons() }
        pane.onZoom = { [weak self] in self?.updateTitle() }
        pane.onShowFile = { [weak self] in self?.showInFinder($0) }
        addButtons()
        prepareTools()
    }

    private static func image(of shot: Screenshot) -> NSImage {
        let image = NSImage(data: shot.png) ?? NSImage()
        image.size = shot.size
        return image
    }

    // MARK: Buttons

    private func addButtons() {
        let actions: [(TitleBarButton, String, Selector)] = [
            (copyButton, "Copy", #selector(copyShown)), (cancelButton, "Cancel", #selector(cancelChange)),
            (doneButton, "Done", #selector(finishChange)), (saveButton, "Save", #selector(saveOrShow)),
            (moreButton, "", #selector(openMenu)),
        ]
        for (button, title, action) in actions {
            button.title = title
            button.target = self
            button.action = action
        }
        moreButton.showArrow(name: "More ways to open it")
        for button in [doneButton, saveButton, moreButton] { button.isProminent = true }
        (saveButton.joins, moreButton.joins) = (.right, .left)
        saveButton.keyEquivalent = "s"
        saveButton.keyEquivalentModifierMask = .command

        saveGroup.spacing = 1
        saveGroup.setViews([saveButton, moreButton], in: .trailing)
        buttons.orientation = .horizontal
        buttons.spacing = 6
        buttons.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 8)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .trailing
        accessory.view = buttons
        addTitlebarAccessoryViewController(accessory)
    }

    private var titleBarHeight: CGFloat { frame.height - contentLayoutRect.height }
    private var hasMarks: Bool { pane.markUp?.strokes.isEmpty == false }

    /// Runs often while drawing, so it only touches what changed.
    private func updateButtons() {
        let isFree = picture.crop == nil && !showsText, drawing = pane.markUp?.drawing
        var steps: Set<MarkUp.Step> = []
        if isFree, drawing?.canUndo == true || !earlier.isEmpty { steps.insert(.undo) }
        if isFree, drawing?.canRedo == true || canRedoPicture { steps.insert(.redo) }
        if isFree, hasMarks { steps.insert(.clear) }
        if let markUp = pane.markUp, markUp.steps != steps { markUp.steps = steps }
        copyButton.title = didCopy != nil
            ? "Copied" : showsText && pane.textView?.hasActiveTextSelection != true ? "Copy All" : "Copy"
        saveButton.title = shot.savedTo != nil ? "Show in Finder" : saveFailed ? "Couldn't save. Try again" : "Save"
        let shown: [NSView] = picture.crop != nil || hasMarks
            ? [cancelButton, doneButton] : (showsText && pane.textView == nil ? [] : [copyButton]) + [saveGroup]
        // Hidden buttons would still answer their shortcuts, so they're taken out instead.
        if buttons.views != shown { buttons.setViews(shown, in: .trailing) }
        let job: MarkUp.Job? = picture.crop != nil ? .crop : showsText ? .text : nil
        if let markUp = pane.markUp, markUp.job != job { markUp.job = job }
        if pane.scroller.isZoomed { pane.needsLayout = true }  // The crop's handles need more room.
        pane.canvas?.isHidden = job != nil  // It would hide the crop's own pointers.
        updateTitle()
    }

    private func updateTitle() {
        let size = picture.crop?.box.size ?? shot.size
        let measure = "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
        // The title bar gives the buttons exactly the width their holder asks for.
        let width = buttons.fittingSize.width
        if buttons.frame.width != width { buttons.setFrameSize(CGSize(width: width, height: titleBarHeight)) }
        let level = pane.scroller.level, zoom = pane.scroller.isZoomed ? " · \(Int((level * 100).rounded()))%" : ""
        pane.setTitle(
            showsText ? textNote : picture.crop != nil ? measure + zoom : "Screenshot · \(measure)\(zoom)",
            between: standardWindowButton(.zoomButton)?.frame.maxX ?? 70, and: width)
    }

    // MARK: Saving

    /// Saves the first time. After that, the same button shows the file.
    @objc private func saveOrShow() { shot.savedTo == nil ? _ = save() : showFile() }

    @objc private func showFile() {
        if let file = shot.savedTo ?? save() { showInFinder(file) }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        for (name, action, app) in [
            ("Open in Preview", #selector(openPreview), "com.apple.Preview"),
            ("Show in Finder", #selector(showFile), "com.apple.finder"),
        ] {
            let item = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
            item.target = self
            let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app).map {
                NSWorkspace.shared.icon(forFile: $0.path)
            }
            icon?.size = CGSize(width: 18, height: 18)
            item.image = icon
        }
        return menu
    }

    /// Below Save, with its right edge in line with the button's.
    @objc private func openMenu() {
        let menu = makeMenu()
        menu.appearance = appearance
        menu.popUp(positioning: nil, at: CGPoint(x: saveGroup.bounds.maxX - menu.size.width, y: -5), in: saveGroup)
    }

    @discardableResult
    private func save() -> URL? {
        shot.savedTo = model.save(shot)
        saveFailed = shot.savedTo == nil
        updateButtons()
        return shot.savedTo
    }

    /// Saves first, because edits made to a temporary copy would be easy to lose.
    @objc private func openPreview() {
        if let file = shot.savedTo ?? save() { openFile(file) }
    }

    private static func openInPreview(_ file: URL) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") else {
            NSWorkspace.shared.open(file)
            return
        }
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Cropping and marking up

    /// Puts new tools around the picture, with none of them in hand.
    private func prepareTools() {
        let scale = CGFloat(NSBitmapImageRep(data: shot.png)?.pixelsWide ?? 0) / max(1, shot.size.width)
        let markUp = MarkUp(size: shot.size, scale: max(1, scale), defaults: defaults) { [weak self, shot] in
            try await self?.findDetails(shot) ?? []
        }
        markUp.onPick = { [weak self] in
            self?.pane.warn(nil)
            self?.leaveJob()
            if self?.isKeyWindow == true { self?.pane.canvas?.tookKeyboard() }
        }
        markUp.onJob = { [weak self] in self?.start($0) }
        markUp.onStep = { [weak self] in self?.take($0) }
        pane.show(markUp)
        updateButtons()
    }

    /// Clicking Text or Crop again leaves it.
    func start(_ job: MarkUp.Job) {
        let isAgain = pane.markUp?.job == job
        guard !isWorking, !hasMarks else { return }
        pane.warn(nil)
        leaveJob()
        guard !isAgain else { return }
        pane.markUp?.putDown()
        switch job {
        case .crop: startCrop()
        case .text: Task { await showText() }
        }
    }

    /// Leaves the text, or the crop without changing the picture.
    private func leaveJob() {
        if showsText { leaveText() }
        if picture.crop != nil { cancelCrop() }
    }

    /// Leaves without changing the picture.
    @objc private func cancelChange() {
        guard !isWorking else { return }
        if picture.crop != nil { return cancelCrop() }
        ColourPicker.shared.close()
        prepareTools()
    }

    @objc private func finishChange() { Task { picture.crop == nil ? await applyMarkUp() : await applyCrop() } }

    private func startCrop() {
        picture.crop = CropState(picture: shot.size)
        updateButtons()
    }

    private func cancelCrop() {
        picture.crop = nil
        updateButtons()
    }

    func applyCrop() async {
        guard let crop = picture.crop, !isWorking else { return }
        guard !crop.isWhole else { return cancelCrop() }
        isWorking = true
        defer { isWorking = false }
        guard let cropped = await model.crop(shot, to: crop.box, clipboard: clipboard) else { return cancelCrop() }
        finished(with: cropped)
    }

    private func finished(with new: Screenshot) {
        earlier.append(shot)
        later = []
        show(new)
    }

    func applyMarkUp() async {
        guard let strokes = pane.markUp?.strokes, !strokes.isEmpty, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        // If it fails, the marks stay where they are instead of being lost.
        guard let marked = await model.mark(shot, with: strokes, clipboard: clipboard) else { return NSSound.beep() }
        finished(with: marked)
        if strokes.contains(where: { $0.tool == .cover }) { warnAboutCopies() }
    }

    /// The covers only protect the new picture. A file saved before them, or a pin, still shows everything.
    private func warnAboutCopies() {
        let file = earlier.compactMap(\.savedTo).last { FileManager.default.fileExists(atPath: $0.path) }, isSaved = file != nil
        let isPinned = earlier.contains { old in clipboard.pinned.contains { $0.content == .image(png: old.png) } }
        guard isSaved || isPinned else { return }
        let copy = isSaved && isPinned
            ? "The file you saved and your pinned copy still show"
            : isSaved ? "The file you saved earlier still shows" : "Your pinned copy still shows"
        pane.warn("\(copy) what you covered.", file: file)
    }

    // MARK: Copying

    /// The picture. While its words are lit up, the selected ones, or all of them.
    @objc private func copyShown() {
        if let view = pane.textView {
            clipboard.copyText(view.hasActiveTextSelection ? view.selectedText : view.text)
        } else if picture.crop == nil, !hasMarks, !showsText {
            clipboard.copyScreenshot(shot.png)
        } else {
            return  // Done copies these.
        }
        didCopy = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.didCopy = nil
            self?.updateButtons()
        }
        updateButtons()
    }

    // MARK: Text

    func showText() async {
        guard !isWorking, !showsText else { return }
        showsText = true
        textNote = "Reading…"
        updateButtons()
        let id = shot.id, image = NSBitmapImageRep(data: shot.png)?.cgImage
        var analysis: ImageAnalysis?
        if let image {
            analysis = try? await ImageAnalyzer().analyze(image, orientation: .up, configuration: .init([.text]))
        }
        guard showsText, shot.id == id else { return }  // The user has moved on.
        let hasText = analysis?.hasResults(for: .text) == true
        textNote = hasText ? "Drag over words to select them" : "No text found"
        pane.showText(hasText ? analysis : nil, delegate: self)
        updateButtons()
    }

    private func leaveText() {
        showsText = false
        didCopy = nil
        pane.showText(nil)
        updateButtons()
    }

    // MARK: Undo

    /// Going back to a picture loses any marks, even undone ones, so Redo offers those first.
    private var canRedoPicture: Bool { !later.isEmpty && pane.markUp?.isUntouched == true }

    func take(_ step: MarkUp.Step) {
        switch step {
        case .undo: undoChange()
        case .redo: redoChange()
        case .clear: pane.markUp?.drawing.clear()
        }
    }

    /// The marks first, then the crops and finished marks before them.
    private func undoChange() {
        guard !isWorking, picture.crop == nil, !showsText else { return }
        if let drawing = pane.markUp?.drawing, drawing.canUndo { return drawing.undo() }
        guard let old = earlier.popLast() else { return }
        later.append(shot)
        model.replace(shot, with: old, clipboard: clipboard)
        show(old)
    }

    private func redoChange() {
        guard !isWorking, picture.crop == nil, !showsText else { return }
        if let drawing = pane.markUp?.drawing, drawing.canRedo { return drawing.redo() }
        guard canRedoPicture, let new = later.popLast() else { return }
        earlier.append(shot)
        model.replace(shot, with: new, clipboard: clipboard)
        show(new)
    }

    private func show(_ new: Screenshot) {
        if new.size != shot.size { pane.scroller.zoom(to: 1, around: .zero) }  // Another part of it would be in the middle.
        shot = new
        saveFailed = false
        didCopy = nil
        pane.warn(nil)
        ColourPicker.shared.close()
        picture.image = Self.image(of: new)
        picture.crop = nil
        prepareTools()
        fitAroundCentre()
    }

    func fitPicture(in space: CGSize) {
        let border = ViewerPane.border
        setContentSize(ScreenshotViewer.windowSize(
            for: shot.size,
            frame: CGSize(width: border.left + border.right, height: titleBarHeight + border.top + border.bottom), in: space))
    }

    private func fitAroundCentre() {
        guard let space = screen?.visibleFrame.size else { return }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        fitPicture(in: space)
        setFrameOrigin(CGPoint(x: centre.x - frame.width / 2, y: centre.y - frame.height / 2))
    }

    // MARK: Keyboard

    override var canBecomeKey: Bool { true }
    override func becomeKey() { super.becomeKey(); pane.canvas?.tookKeyboard() }
    override func resignKey() { super.resignKey(); onLostFocus() }

    /// This kind of window gets the keyboard from a click, but doesn't bring its app to the front.
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown].contains(event.type) { onClick() }
        super.sendEvent(event)
    }

    /// Also stops the canvas from following the pointer.
    override func close() {
        ColourPicker.shared.close()
        pane.show(nil)
        super.close()
        onClose()
    }

    /// Esc leaves one thing at a time, then closes the window. It never throws marks away: Cancel is for that.
    override func cancelOperation(_ sender: Any?) {
        if showsText || picture.crop != nil { return leaveJob() }
        guard let markUp = pane.markUp else { return close() }
        if markUp.drawing.selected != nil {
            markUp.drawing.letGo()
        } else if markUp.isDrawing {
            markUp.putDown()
        } else if !hasMarks {
            close()
        }
    }

    override func keyDown(with event: NSEvent) {
        let returnKey: UInt16 = 36, enter: UInt16 = 76
        if picture.crop != nil, [returnKey, enter].contains(event.keyCode) { finishChange() } else { super.keyDown(with: event) }
    }

    // There's no menu bar to provide these.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if keys == .command, event.charactersIgnoringModifiers == "w" { close(); return true }
        if keys == .command, event.charactersIgnoringModifiers == "c" { copyShown(); return true }
        if event.charactersIgnoringModifiers?.lowercased() == "z" {
            if keys == .command { undoChange(); return true }
            if keys == [.command, .shift] { redoChange(); return true }
        }
        // With + on its own key or above =, and on a number pad.
        if keys.subtracting([.shift, .numericPad]) == .command {
            switch event.charactersIgnoringModifiers {
            case "+", "=": pane.zoom(by: 1.5); return true
            case "-": pane.zoom(by: 1 / 1.5); return true
            case "0": pane.zoom(by: nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension ViewerWindow: ImageAnalysisOverlayViewDelegate {
    func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView) {
        didCopy = nil
        updateButtons()
    }
}

/// A plain grey button. macOS's own title bar buttons gain white outlines when the window is in use.
final class TitleBarButton: NSButton {
    enum Side { case left, right }

    /// White instead of grey, for the main choice.
    var isProminent = false { didSet { contentTintColor = isProminent ? .black : .white } }
    /// The side where it meets another button, which gets sharper corners.
    var joins: Side?
    private var isHovered = false { didSet { needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        isBordered = false
        font = .systemFont(ofSize: 12, weight: .medium)
        contentTintColor = .white
        // Otherwise macOS can measure a long title as two lines, and only show the first.
        lineBreakMode = .byClipping
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func showArrow(name: String) {
        image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: name)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
        imagePosition = .imageOnly
        toolTip = name
        setAccessibilityLabel(name)
    }

    override var intrinsicContentSize: NSSize {
        CGSize(width: imagePosition == .imageOnly ? 20 : ceil(super.intrinsicContentSize.width) + 20, height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        let strength = isHighlighted ? 0.3 : isHovered ? 0.22 : 0.13
        NSColor.white.withAlphaComponent(isProminent ? 0.75 + strength / 2 : strength).setFill()
        let left: CGFloat = joins == .left ? 2.5 : 7, right: CGFloat = joins == .right ? 2.5 : 7
        let shape = CGMutablePath(), box = bounds
        shape.move(to: CGPoint(x: box.midX, y: box.minY))
        for (corner, next, radius) in [
            (CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.midY), right),
            (CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.midX, y: box.maxY), right),
            (CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX, y: box.midY), left),
            (CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.midX, y: box.minY), left),
        ] { shape.addArc(tangent1End: corner, tangent2End: next, radius: radius) }
        shape.closeSubpath()
        NSBezierPath(cgPath: shape).fill()
        super.draw(dirtyRect)
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    // A button taken out from under the pointer never hears that the pointer left.
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); isHovered = false }
}
