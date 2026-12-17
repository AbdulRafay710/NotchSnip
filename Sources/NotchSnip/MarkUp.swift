import AppKit
import SwiftUI
import VisionKit

/// Drawing on one screenshot: the tools, and everything drawn on it so far. Nothing draws until a tool is picked.
@MainActor @Observable
final class MarkUp {
    private static let page = DrawPage(screen: 0)

    let drawing: DrawModel
    let screen: DrawScreen
    /// What else the column of tools can start.
    enum Job { case text, crop }
    /// The one in use, if any.
    var job: Job?
    @ObservationIgnored var onJob: (Job) -> Void = { _ in }
    enum Step { case undo, redo, clear }
    /// The ones that would do something now. The window decides, because undo also brings back earlier pictures.
    var steps: Set<Step> = []
    @ObservationIgnored var onStep: (Step) -> Void = { _ in }
    /// Called before a tool is picked, so the window can leave the text or the crop.
    @ObservationIgnored var onPick: () -> Void = {}

    private var hasOpenOptions = true
    /// The pens or shapes, colours and thickness, beside the column of tools.
    var showsOptions: Bool { isDrawing && drawing.tool.hasOptions && hasOpenOptions }
    var isDrawing: Bool { drawing.mode == .drawing }
    /// A small window has no room for the options in one row.
    var isNarrow = false
    /// Called when the options change size.
    @ObservationIgnored var onOptionsChange: () -> Void = {}
    /// Finds the emails and phone numbers, the first time they're needed.
    @ObservationIgnored private let findDetails: () async throws -> [CGRect]
    private(set) var details = Details.unknown

    enum Details: Equatable { case unknown, looking, found([CGRect]), failed }

    /// `size` is in points, and `scale` is how many of the picture's pixels make one.
    init(
        size: CGSize, scale: CGFloat, defaults: UserDefaults, findDetails: @escaping () async throws -> [CGRect] = { [] }
    ) {
        self.findDetails = findDetails
        drawing = DrawModel(defaults: defaults, name: "markUp")
        screen = DrawScreen(id: Self.page.screen, frame: CGRect(origin: .zero, size: size), scale: scale)
        drawing.screens = [screen]
    }

    var strokes: [Stroke] { drawing.drawings.strokes(on: Self.page) }
    /// False after undoing everything, because redo would bring it back.
    var isUntouched: Bool { !drawing.canUndo && !drawing.canRedo }

    /// The six pens share a button, as they do beside the notch.
    func pickPens() { pick(isDrawing && drawing.tool.isPen ? drawing.tool : drawing.pen) }

    func pickPen(_ pen: DrawTool) {
        hasOpenOptions = true
        take(pen)
    }

    func pickTool(_ tool: DrawTool) { pick(tool) }

    /// Clicking the tool in use again closes its options, or opens them.
    private func pick(_ tool: DrawTool) {
        hasOpenOptions = !(isDrawing && drawing.tool == tool) || !hasOpenOptions
        take(tool)
    }

    private func take(_ tool: DrawTool) {
        onPick()
        drawing.pick(tool)
        if tool == .cover { look() }
        onOptionsChange()
    }

    /// The marks stay. Clicks do nothing until a tool is picked again.
    func putDown() {
        ColourPicker.shared.close()
        drawing.stop()
        onOptionsChange()
    }

    // MARK: Hiding

    private func look() {
        guard details == .unknown else { return }
        details = .looking
        Task {
            do { details = .found(try await findDetails()) } catch { details = .failed }
            onOptionsChange()
            drawing.onChange()
        }
    }

    var found: [CGRect] { if case .found(let boxes) = details { boxes } else { [] } }
    var covers: [Stroke] { strokes.filter { $0.tool == .cover } }
    /// What was found and still shows.
    var uncovered: [CGRect] {
        let covers = covers.compactMap(\.shape?.frame)
        // The boxes are a little larger than the text, so a cover drawn by hand may stop just short of one's edge.
        return found.filter { box in !covers.contains { $0.contains(box.insetBy(dx: 2, dy: box.height * 0.15)) } }
    }

    /// No wider than the box, which already has room to spare, or it would clip the word before it.
    private static func cover(_ box: CGRect) -> Stroke { Stroke(cover: box.insetBy(dx: 0, dy: -1)) }

    func coverAll() { drawing.replace(with: strokes + uncovered.map(Self.cover), on: Self.page) }
    func removeCovers() { drawing.replace(with: strokes.filter { $0.tool != .cover }, on: Self.page) }

    /// What a click would do there: remove a cover, or cover something that was found.
    func canClick(at point: CGPoint) -> Bool {
        covers.contains { $0.shape?.frame.contains(point) == true } || uncovered.contains { $0.contains(point) }
    }

    func click(at point: CGPoint) {
        if let cover = covers.last(where: { $0.shape?.frame.contains(point) == true }) {
            drawing.replace(with: strokes.filter { $0.id != cover.id }, on: Self.page)
        } else if let box = uncovered.first(where: { $0.contains(point) }) {
            drawing.replace(with: strokes + [Self.cover(box)], on: Self.page)
        }
    }
}

// MARK: The View window's contents

/// One smoky grey surface, with the tools in a pill on the left and the screenshot beside it.
final class ViewerPane: NSView {
    static let pillWidth: CGFloat = 46
    private static let pillEdge: CGFloat = 16
    /// The smoky border around the picture, below the title bar.
    static let border = NSEdgeInsets(top: 14, left: pillEdge + pillWidth + 16, bottom: 22, right: 22)

    let picture: CropView
    /// Holds the picture and what lies over it. Zoomed in, it hides what would cover the rest of the window.
    private let stage = NSView()
    /// Does the zooming and moving. What's in `stage` follows it.
    let scroller = PictureScroller()
    private(set) var markUp: MarkUp?
    private(set) var canvas: MarkUpCanvas?
    private var pill: NSView?
    private var options: FirstClickView<MarkUpOptions>?
    /// Apple's own text selection, over the picture.
    private(set) var textView: ImageAnalysisOverlayView?
    private var message: NSView?
    /// Called after anything is drawn, erased or undone.
    var onMarksChange: () -> Void = {}
    var onShowFile: (URL) -> Void = { _ in }
    var onZoom: () -> Void = {}

    private let title = NSTextField(labelWithString: "")
    /// Where the title bar's buttons end on the left, and how wide they are on the right.
    private var titleEdges = (left: CGFloat(0), right: CGFloat(0))

    init(picture: CropView) {
        self.picture = picture
        super.init(frame: .zero)
        wantsLayer = true
        title.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        title.textColor = .white.withAlphaComponent(0.65)
        title.lineBreakMode = .byClipping
        stage.wantsLayer = true
        stage.addSubview(picture)
        [stage, scroller, title].forEach(addSubview)
        scroller.onMove = { [weak self] in self?.zoomed() }
        scroller.onArrive = { [weak self] in self?.placeOptions() }
        picture.onDoubleClick = { [weak self] in self?.scroller.jump(around: $0) }
        picture.onDrag = { [weak self] in self?.scroller.drag(by: $0) }
        picture.onHold = { [weak self] isHeld in
            self?.canvas?.isHeld = isHeld
            if !isHeld { self?.needsLayout = true }
        }
    }

    required init?(coder: NSCoder) { nil }

    /// Light from the top, like the notch panel's smoky glass.
    override func makeBackingLayer() -> CALayer {
        let smoke = CAGradientLayer()
        smoke.type = .radial
        smoke.colors = [NSColor(white: 0.37, alpha: 1), NSColor(white: 0.225, alpha: 1), NSColor(white: 0.14, alpha: 1)].map(\.cgColor)
        smoke.locations = [0, 0.5, 1]
        smoke.startPoint = CGPoint(x: 0.5, y: 1)
        smoke.endPoint = CGPoint(x: 1.7, y: 0.1)
        return smoke
    }

    func show(_ new: MarkUp?) {
        canvas?.followPointer(false)
        [canvas, pill, options].forEach { $0?.removeFromSuperview() }
        (markUp, canvas, pill, options) = (new, nil, nil, nil)
        defer { needsLayout = true }
        guard let new else { return }
        let canvas = MarkUpCanvas(markUp: new)
        let pill = FirstClickView(rootView: MarkUpTools(markUp: new))
        let options = FirstClickView(rootView: MarkUpOptions(markUp: new))
        options.isHidden = true
        (self.canvas, self.pill, self.options) = (canvas, pill, options)
        stage.addSubview(canvas)
        [options, pill].forEach(addSubview)
        new.drawing.onChange = { [weak self, weak canvas, weak new] in
            guard let self, let canvas, let new else { return }
            canvas.refresh()
            canvas.followPointer(new.isDrawing)
            if new.drawing.tool == .cover { placeOptions() }  // Its message changes with the covers.
            if new.drawing.live == nil { onMarksChange() }  // Nothing has joined the marks in the middle of a stroke.
        }
        new.onOptionsChange = { [weak self] in self?.placeOptions() }
        canvas.onPress = { [weak self, weak options] isPressed in
            if !isPressed { self?.needsLayout = true }  // The picture waited for the stroke.
            options?.animator().alphaValue = isPressed ? 0.12 : 1  // So what's under it can be drawn on.
        }
        canvas.optionsFrame = { [weak self, weak options] in
            guard let self, let canvas = self.canvas, let options, self.markUp?.showsOptions == true else { return .null }
            return canvas.convert(options.frame, from: self)
        }
    }

    private var titleBarHeight: CGFloat { bounds.height - (window?.contentLayoutRect.height ?? bounds.height) }

    override func layout() {
        super.layout()
        let floor = bounds.height - titleBarHeight
        placePicture()
        if let pill {
            let size = pill.fittingSize
            pill.frame = CGRect(x: Self.pillEdge, y: (floor - size.height) / 2, width: size.width, height: size.height)
        }
        let isNarrow = bounds.width - optionsEdge - 8 < MarkUpOptions.oneRowWidth
        if let markUp, markUp.isNarrow != isNarrow { markUp.isNarrow = isNarrow }
        placeOptions()
        placeTitle()
    }

    /// The picture, with the drawing surface and the lit up words exactly over it.
    private func placePicture() {
        guard !isBusy else { return }  // Springing back can still be going on when a stroke starts.
        let border = Self.border
        let space = CGRect(
            x: border.left, y: border.bottom, width: bounds.width - border.left - border.right,
            height: bounds.height - titleBarHeight - border.top - border.bottom)
        // The crop handles at the picture's edges reach into the border.
        let whole = space.insetBy(dx: -CropView.margin, dy: -CropView.margin)
        if let size = picture.image?.size { scroller.fit(size, in: space) }
        let isZoomed = scroller.isZoomed
        // Zoomed in, the picture would fill that room too, so it only gets what the handles need.
        stage.frame = !isZoomed ? whole : picture.crop == nil ? space : space.insetBy(dx: -7, dy: -7)
        stage.clipsToBounds = isZoomed
        stage.layer?.cornerRadius = isZoomed ? CropView.cornerRadius : 0
        picture.frame = stage.convert(whole, from: self)
        picture.pictureFrame = picture.convert(scroller.pictureFrame, from: scroller)
        picture.layoutSubtreeIfNeeded()
        let frame = picture.convert(picture.pictureFrame, to: stage)
        if let canvas {
            canvas.frame = frame
            canvas.refresh()
        }
        canvas?.isMovable = isZoomed
        textView?.frame = frame
        textView?.setContentsRectNeedsUpdate()
    }

    // MARK: Zoom

    /// The picture must stay still under a stroke or a crop handle.
    private var isBusy: Bool { canvas?.isPressed == true || picture.isPulling }

    /// The view under the pointer passes these on, whichever tool is in hand.
    override func magnify(with event: NSEvent) {
        scroller.pinch(event, isBusy: isBusy)
        if event.phase == .ended || event.phase == .cancelled { placeOptions() }
    }

    override func scrollWheel(with event: NSEvent) { scroller.move(event, isBusy: isBusy) }

    /// A double-tap with two fingers: closer, or back to the whole picture. A double-click does the same, with no tool in hand.
    override func smartMagnify(with event: NSEvent) { if !isBusy { scroller.jump(around: event.locationInWindow) } }

    /// `point` is in the window.
    func zoom(to level: CGFloat, around point: CGPoint) {
        if !isBusy { scroller.zoom(to: level, around: point) }
    }

    /// The keys: around the middle of what shows. Nil is the whole picture.
    func zoom(by times: CGFloat?) {
        guard !isBusy else { return }
        let middle = scroller.convert(CGPoint(x: scroller.bounds.midX, y: scroller.bounds.midY), to: nil)
        scroller.step(by: times, around: middle)
    }

    private func zoomed() {
        placePicture()
        if let markUp { canvas?.followPointer(markUp.isDrawing) }  // Something else is under the pointer now.
        onZoom()
    }

    private var optionsEdge: CGFloat { Self.border.left + 6 }

    /// The options only know their new size once SwiftUI has caught up.
    private func placeOptions() {
        Task { [weak self] in
            guard let self, let options, let markUp else { return }
            let size = options.fittingSize
            options.isHidden = !markUp.showsOptions
            let top = CGRect(
                x: optionsEdge, y: bounds.maxY - titleBarHeight - size.height - 4, width: size.width, height: size.height)
            let bottom = CGRect(origin: CGPoint(x: top.minX, y: 8), size: size)
            options.frame = markUp.drawing.tool == .cover && hides(top) > hides(bottom) ? bottom : top
        }
    }

    /// How many found details would be out of sight under the options.
    private func hides(_ frame: CGRect) -> Int {
        guard let canvas, let markUp else { return 0 }
        let area = canvas.convert(frame, from: self), zoom = canvas.zoom
        return markUp.found.count {
            area.intersects(CGRect(x: $0.minX * zoom, y: $0.minY * zoom, width: $0.width * zoom, height: $0.height * zoom))
        }
    }

    // MARK: Text

    /// Lights up the words, so they can be selected like any text.
    func showText(_ analysis: ImageAnalysis?, delegate: (any ImageAnalysisOverlayViewDelegate)? = nil) {
        textView?.removeFromSuperview()
        textView = nil
        guard let analysis else { return }
        let view = ImageAnalysisOverlayView(frame: picture.convert(picture.pictureFrame, to: stage))
        view.delegate = delegate
        view.preferredInteractionTypes = .textSelection
        view.isSupplementaryInterfaceHidden = true
        view.analysis = analysis
        view.selectableItemsHighlighted = true
        stage.addSubview(view)
        textView = view
    }

    // MARK: Title and warning

    /// What's in the middle of the title bar. It's left out when there's no room between the buttons.
    func setTitle(_ text: String, between left: CGFloat, and right: CGFloat) {
        title.stringValue = text
        titleEdges = (left, right)
        placeTitle()
    }

    private func placeTitle() {
        let size = title.fittingSize, room = titleEdges.left + 10...max(titleEdges.left + 10, bounds.width - titleEdges.right - 10)
        title.isHidden = size.width > room.upperBound - room.lowerBound
        // In the middle of the window, unless the buttons are in the way.
        let x = min(max((bounds.width - size.width) / 2, room.lowerBound), room.upperBound - size.width)
        title.frame = CGRect(
            x: x, y: bounds.maxY - (titleBarHeight + size.height) / 2, width: size.width, height: size.height)
    }

    /// Shows a warning over the bottom of the picture for a while. `file` is the one it's about, if there is one.
    func warn(_ text: String?, file: URL? = nil) {
        message?.removeFromSuperview()
        message = nil
        guard let text else { return }
        let view = FirstClickView(rootView: ViewerWarning(
            text: text, showFile: file.map { file in { [weak self] in self?.onShowFile(file) } },
            close: { [weak self] in self?.warn(nil) }))
        let size = view.fittingSize
        view.frame = CGRect(x: (bounds.width - size.width) / 2, y: 14, width: size.width, height: size.height)
        view.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
        addSubview(view)
        message = view
        Task { [weak self, weak view] in
            try? await Task.sleep(for: .seconds(10))
            if let self, let view, message === view { warn(nil) }
        }
    }
    var isWarning: Bool { message != nil }
}

/// The surface over the picture.
final class MarkUpCanvas: InkView {
    var onPress: (Bool) -> Void = { _ in }
    var optionsFrame: () -> CGRect = { .null }
    private let markUp: MarkUp
    /// Dashed boxes around the emails and phone numbers that still show.
    private let outlines = CAShapeLayer()

    init(markUp: MarkUp) {
        self.markUp = markUp
        super.init(screen: markUp.screen, model: markUp.drawing)
        layer?.masksToBounds = true  // A stroke can run over the picture's edge.
        layer?.cornerRadius = CropView.cornerRadius
        outlines.strokeColor = NSColor.systemOrange.cgColor
        outlines.fillColor = NSColor.systemOrange.withAlphaComponent(0.16).cgColor
        outlines.contentsScale = markUp.screen.scale
        paper.addSublayer(outlines)
    }

    required init?(coder: NSCoder) { nil }

    /// With no tool in hand, clicks do nothing here.
    override func hitTest(_ point: NSPoint) -> NSView? { model.mode == .drawing ? super.hitTest(point) : nil }

    /// Zoomed in with no tool in hand, the picture can be dragged.
    var isMovable = false { didSet { if isMovable != oldValue { showHand() } } }
    var isHeld = false { didSet { showHand() } }

    private func showHand() {
        guard model.mode != .drawing, let window, NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber,
            visibleRect.intersection(bounds).contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        else { return }
        (isMovable ? isHeld ? NSCursor.closedHand : .openHand : .arrow).set()
    }

    override func mouseEntered(with event: NSEvent) { model.mode == .drawing ? super.mouseEntered(with: event) : showHand() }

    override func cursorUpdate(with event: NSEvent) {
        model.mode == .drawing ? super.cursorUpdate(with: event) : isMovable ? showHand() : NSCursor.arrow.set()
    }

    override func refresh() {
        super.refresh()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let boxes = CGMutablePath()
        if model.tool == .cover {
            for box in markUp.uncovered { boxes.addRoundedRect(in: box.insetBy(dx: 0, dy: -1), cornerWidth: 3, cornerHeight: 3) }
        }
        outlines.path = boxes
        outlines.contentsScale = sharpness
        outlines.lineWidth = 1.5 / zoom
        outlines.lineDashPattern = [4 / zoom, 3 / zoom].map { NSNumber(value: $0) }
    }

    override func pointer(at point: CGPoint) -> NSCursor? {
        if optionsFrame().contains(point) { return .arrow }
        guard model.tool == .cover else { return super.pointer(at: point) }
        return markUp.canClick(at: spot(at: point)) ? .pointingHand : .crosshair
    }

    override func mouseDown(with event: NSEvent) {
        if model.tool == .cover, markUp.canClick(at: spot(of: event)) { return markUp.click(at: spot(of: event)) }
        onPress(true)
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        onPress(false)
    }
}

/// Takes the first click even when the window isn't in use yet.
final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: Tools

private struct MarkUpTools: View {
    let markUp: MarkUp

    private var drawing: DrawModel { markUp.drawing }

    var body: some View {
        VStack(spacing: 1) {
            ToolButton(tool: drawing.pen, model: drawing, name: "Pens", arrow: arrow(for: drawing.pen), isRound: true) {
                markUp.pickPens()
            }
            ForEach([DrawTool.shapes, .eraser, .cover], id: \.self) { tool in
                ToolButton(tool: tool, model: drawing, arrow: arrow(for: tool), isRound: true) { markUp.pickTool(tool) }
            }
            divider
            if ImageAnalyzer.isSupported { job(.text, "text.viewfinder", "Copy text") }
            job(.crop, "crop", "Crop")
            divider
            step(.undo, "arrow.uturn.backward", "Undo (⌘Z)")
            step(.redo, "arrow.uturn.forward", "Redo (⇧⌘Z)")
            step(.clear, "trash", "Clear marks")
        }
        .padding(.vertical, 7)
        .frame(width: ViewerPane.pillWidth)
        .background(.black.opacity(0.5), in: .capsule)
        .overlay {
            Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom))
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.2)).frame(width: 20, height: 1).padding(.vertical, 4)
    }

    private func step(_ step: MarkUp.Step, _ icon: String, _ name: String) -> some View {
        StepButton(icon: icon, name: name, isOn: markUp.steps.contains(step), isRound: true) { markUp.onStep(step) }
    }

    /// These need the finished picture, so they wait for Done or Cancel.
    private func job(_ job: MarkUp.Job, _ icon: String, _ name: String) -> some View {
        let isOn = markUp.strokes.isEmpty
        return StepButton(
            icon: icon, name: isOn ? name : "\(name): press Done or Cancel first", isOn: isOn,
            isSelected: markUp.job == job, isRound: true
        ) { markUp.onJob(job) }
    }

    private func arrow(for tool: DrawTool) -> ToolButton.Arrow {
        guard tool.hasOptions else { return .none }
        return markUp.showsOptions && drawing.tool == tool ? .left : .right
    }
}

struct MarkUpOptions: View {
    static let oneRowWidth: CGFloat = 580

    let markUp: MarkUp

    var body: some View {
        content
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(white: 0.11), in: .rect(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.28)) }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        if markUp.drawing.tool == .cover {
            HStack(spacing: 12) {
                Text(advice).font(.system(size: 12))
                if !markUp.uncovered.isEmpty {
                    button("Cover All") { markUp.coverAll() }
                } else if !markUp.covers.isEmpty {
                    button("Remove All") { markUp.removeCovers() }
                }
            }
            .padding(.leading, 4)
            .frame(height: DrawToolbar.rowHeight)
        } else {
            DrawOptions(model: markUp.drawing, isNarrow: markUp.isNarrow) { markUp.pickPen($0) }
        }
    }

    /// It never claims that nothing was missed.
    private var advice: String {
        switch markUp.details {
        case .unknown, .looking: "Looking for emails and phone numbers. The first time can take a minute."
        case .failed: "Couldn't look for emails and phone numbers. Drag to cover things yourself."
        case .found([]): "No emails or phone numbers found. Drag to cover anything else."
        case .found(let all):
            switch markUp.uncovered.count {
            case 0: "Covered all \(all.count) it found. Click a cover to remove it, or drag to add one."
            case all.count: "Found \(all.count). Click one to cover it, or drag over anything else."
            case let left: "\(left) of \(all.count) still showing. Click one to cover it, or drag over anything else."
            }
        }
    }

    private func button(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(name, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(.white.opacity(0.18), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
    }
}

/// Amber, so it stands out in a grey window.
private struct ViewerWarning: View {
    let text: String
    let showFile: (() -> Void)?
    let close: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
            if let showFile {
                Button("Show File", action: showFile)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(.black.opacity(0.14), in: .rect(cornerRadius: 7))
                    .contentShape(.rect)
            }
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22).contentShape(.rect)
            }
            .accessibilityLabel("Close")
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0))
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .frame(height: 36)
        .background(Color(red: 1, green: 0.76, blue: 0.20), in: .rect(cornerRadius: 11))
        .fixedSize()
    }
}
