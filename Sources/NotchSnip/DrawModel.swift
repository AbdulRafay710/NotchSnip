import AppKit
import Observation

/// A screen that can be drawn on.
struct DrawScreen: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    var scale: CGFloat = 2
}

/// The Draw feature: which tool is in use, what's drawn, and what's showing.
@MainActor @Observable
final class DrawModel {
    enum Mode {
        /// Put away. The drawings are kept until they're cleared or the app quits.
        case off
        case drawing
        /// Clicks go to the apps underneath, with the drawings still showing.
        case mouse
    }

    private(set) var mode = Mode.off
    private(set) var tool: DrawTool
    /// The last pen used, which the toolbar's pen button picks.
    private(set) var pen: DrawTool
    private(set) var isHidden = false
    private(set) var drawings = Drawings()
    /// The stroke being drawn, before it joins the others.
    private(set) var live: (stroke: Stroke, page: DrawPage)?
    /// The rough version, once draw and hold has tidied the stroke being drawn.
    private var rough: Stroke?
    /// The newest shape keeps its handles until the next click elsewhere.
    private var selection: (id: Stroke.ID, page: DrawPage)?
    private var surfaces: [CGDirectDisplayID: DrawSurface] = [:]
    private var colours: [DrawTool: InkColour]
    private var thicknesses: [DrawTool: Double]
    /// Updated when a screen is connected or removed.
    var screens: [DrawScreen] = []
    /// Every Draw shortcut, including ⌃⌥P. The user wants them off for now. Esc still works.
    @ObservationIgnored var hasShortcuts = false

    /// Called after anything that changes what's on the screens.
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: Key
    /// Below 1 when a large picture is shown smaller. Handles and the eraser keep their reach on the screen.
    @ObservationIgnored var zoom: CGFloat = 1
    @ObservationIgnored private var eraseHasStarted = false
    /// What the pointer is doing to the newest shape.
    @ObservationIgnored private var grip: Grip?
    @ObservationIgnored private var gripHasMoved = false

    /// The names its choices are saved under.
    private struct Key {
        let name: String
        var tool: String { name + "Tool" }
        var pen: String { name + "Pen" }
        var shape: String { name + "Shape" }
        var fill: String { name + "Fill" }
        var colours: String { name + "Colours" }
        var thicknesses: String { name + "Thicknesses" }
    }

    private enum Grip {
        case handle(opposite: CGPoint, movesStart: Bool)
        case move(from: CGPoint, original: DrawnShape)
    }

    static let eraserReach: CGFloat = 10
    static let handleReach: CGFloat = 11

    /// `name` starts the names of its saved settings, so the screen and screenshots each remember their own tools.
    init(defaults: UserDefaults = .standard, name: String = "draw") {
        let key = Key(name: name)
        self.defaults = defaults
        self.key = key
        tool = defaults.string(forKey: key.tool).flatMap(DrawTool.init) ?? .pen
        pen = defaults.string(forKey: key.pen).flatMap(DrawTool.init) ?? .pen
        shapeKind = defaults.string(forKey: key.shape).flatMap(ShapeKind.init) ?? .rectangle
        shapeFill = defaults.string(forKey: key.fill).flatMap(ShapeFill.init) ?? .outline
        let savedColours = defaults.dictionary(forKey: key.colours) as? [String: Int] ?? [:]
        let savedThicknesses = defaults.dictionary(forKey: key.thicknesses) as? [String: Double] ?? [:]
        colours = Dictionary(uniqueKeysWithValues: DrawTool.allCases.map {
            ($0, savedColours[$0.rawValue].map(InkColour.init(hex:)) ?? $0.firstColour)
        })
        thicknesses = Dictionary(uniqueKeysWithValues: DrawTool.allCases.map {
            ($0, savedThicknesses[$0.rawValue].map { min(1, max(0, $0)) } ?? 0.3)
        })
    }

    // MARK: Tools

    func pick(_ tool: DrawTool) {
        if tool != .shapes { selection = nil }
        self.tool = tool
        mode = .drawing
        isHidden = false
        defaults.set(tool.rawValue, forKey: key.tool)
        if tool.isPen {
            pen = tool
            defaults.set(tool.rawValue, forKey: key.pen)
        }
        onChange()
    }

    /// Each tool remembers its own colour and thickness.
    var colour: InkColour {
        get { colours[tool] ?? tool.firstColour }
        set {
            colours[tool] = newValue
            let saved = Dictionary(uniqueKeysWithValues: colours.map { ($0.key.rawValue, $0.value.hex) })
            defaults.set(saved, forKey: key.colours)
            restyle { $0.colour = newValue }
            onChange()
        }
    }

    /// From 0, the thinnest, to 1.
    var thickness: Double {
        get { thicknesses[tool] ?? 0.3 }
        set {
            thicknesses[tool] = min(1, max(0, newValue))
            let saved = Dictionary(uniqueKeysWithValues: thicknesses.map { ($0.key.rawValue, $0.value) })
            defaults.set(saved, forKey: key.thicknesses)
            restyle { $0.width = width }
            onChange()
        }
    }

    var width: CGFloat {
        tool.widths.lowerBound + (tool.widths.upperBound - tool.widths.lowerBound) * thickness
    }

    // MARK: Shapes

    /// Another kind is for the next shape, so it lets go of the newest one.
    private(set) var shapeKind: ShapeKind
    /// Changes the newest shape too, while it has its handles.
    private(set) var shapeFill: ShapeFill

    func pick(_ kind: ShapeKind) {
        shapeKind = kind
        defaults.set(kind.rawValue, forKey: key.shape)
        letGo()
    }

    func pick(_ fill: ShapeFill) {
        shapeFill = fill
        defaults.set(fill.rawValue, forKey: key.fill)
        restyle { $0.shape?.fill = fill }
        onChange()
    }

    /// The shape with handles, if it's still there.
    var selected: (stroke: Stroke, shape: DrawnShape, page: DrawPage)? {
        guard let selection, !isHidden, visiblePages.contains(selection.page),
            let stroke = drawings.strokes(on: selection.page).last, stroke.id == selection.id, let shape = stroke.shape
        else { return nil }
        return (stroke, shape, selection.page)
    }

    /// Fixes the newest shape in place.
    func letGo() {
        selection = nil
        onChange()
    }

    private func restyle(_ change: (inout Stroke) -> Void) {
        guard tool == .shapes, var (stroke, _, page) = selected else { return }
        change(&stroke)
        drawings.update(stroke, on: page, startsStep: false)
    }

    private func grab(at point: CGPoint, on screen: CGDirectDisplayID) -> Grip? {
        guard let (stroke, shape, page) = selected, page.screen == screen else { return nil }
        let handles = shape.handles
        if let index = handles.firstIndex(where: { distance(from: $0, to: point) <= Self.handleReach / zoom }) {
            return .handle(
                opposite: handles[(index + handles.count / 2) % handles.count],
                movesStart: shape.kind.isLine && index == 0)
        }
        let isOn = shape.contains(point) || shape.isTouched(at: point, reach: 6 / zoom + stroke.width / 2)
        return isOn ? .move(from: point, original: shape) : nil
    }

    /// What a click would do to the newest shape, for the pointer's look.
    enum ShapeSpot: Equatable { case handle(PullDirection), inside }
    func shapeSpot(at point: CGPoint, on screen: CGDirectDisplayID) -> ShapeSpot? {
        switch grab(at: point, on: screen) {
        case .handle(let opposite, _): selected.map { .handle($0.shape.pullDirection(from: opposite)) }
        case .move: .inside
        case nil: nil
        }
    }

    private func pull(_ grip: Grip, to point: CGPoint, even: Bool) {
        guard var (stroke, shape, page) = selected else { return }
        switch grip {
        case .move(let from, let original):
            shape = original.moved(by: CGSize(width: point.x - from.x, height: point.y - from.y))
        case .handle(let opposite, let movesStart):
            let point = even ? DrawnShape.evenEnd(of: shape.kind, from: opposite, to: point) : point
            shape.start = movesStart ? point : opposite
            shape.end = movesStart ? opposite : point
        }
        guard shape != stroke.shape else { return }
        stroke.shape = shape
        drawings.update(stroke, on: page, startsStep: !gripHasMoved)
        gripHasMoved = true
    }

    // MARK: Starting and stopping

    func start() {
        mode = .drawing
        onChange()
    }

    /// A board would hide the apps the user wants to click, so it's put away too.
    func useMouse() {
        mode = .mouse
        surfaces = [:]
        live = nil
        selection = nil
        onChange()
    }

    func stop() {
        mode = .off
        surfaces = [:]
        isHidden = false
        live = nil
        selection = nil
        onChange()
    }

    // MARK: Boards and pages

    func page(on screen: CGDirectDisplayID) -> DrawPage {
        DrawPage(screen: screen, surface: surfaces[screen] ?? .screen)
    }

    var visiblePages: [DrawPage] { screens.map { page(on: $0.id) } }
    var showsBoard: Bool { visiblePages.contains { $0.surface != .screen } }

    func switchBoard(on screen: CGDirectDisplayID) {
        surfaces[screen] = page(on: screen).surface.next
        mode = .drawing
        live = nil
        selection = nil
        onChange()
    }

    // MARK: Strokes

    func press(at point: CGPoint, on screen: CGDirectDisplayID, time: TimeInterval) {
        isHidden = false
        rough = nil
        switch tool {
        case .laser: break  // Never kept.
        case .shapes:
            grip = grab(at: point, on: screen)
            gripHasMoved = false
            if grip == nil {
                selection = nil
                let shape = DrawnShape(kind: shapeKind, fill: shapeFill, start: point, end: point)
                live = (Stroke(shape: shape, colour: colour, width: width), page(on: screen))
            }
        case .cover: live = (Stroke(cover: CGRect(origin: point, size: .zero)), page(on: screen))
        case .eraser:
            eraseHasStarted = false
            erase(at: point, on: screen)
        default:
            var stroke = Stroke(tool: tool, colour: colour, width: width)
            stroke.add(point, at: time)
            live = (stroke, page(on: screen))
        }
        onChange()
    }

    /// `even` is Shift, for squares, circles and lines at tidy angles.
    func drag(to point: CGPoint, on screen: CGDirectDisplayID, time: TimeInterval, even: Bool = false) {
        if tool == .eraser { erase(at: point, on: screen) }
        if let grip {
            pull(grip, to: point, even: even)
        } else if let shape = live?.stroke.shape {
            live?.stroke.shape?.end = even ? DrawnShape.evenEnd(of: shape.kind, from: shape.start, to: point) : point
        } else if rough == nil {  // A tidied stroke is finished.
            live?.stroke.add(point, at: time)
        }
        onChange()
    }

    /// The pointer stopped, with the button still down. Tidies the stroke if it's close to a shape.
    func holdStill() {
        guard tool.isPen, rough == nil, let stroke = live?.stroke, let tidy = stroke.tidied() else { return }
        rough = stroke
        live?.stroke = tidy
        onChange()
    }

    func release() {
        grip = nil
        guard let (stroke, page) = live else { return }
        live = nil
        if let shape = stroke.shape {
            // A click without a drag leaves nothing.
            if distance(from: shape.start, to: shape.end) > 5 {
                drawings.add(stroke, to: page)
                if stroke.tool == .shapes { selection = (stroke.id, page) }
            }
        } else {
            drawings.add(rough ?? stroke, to: page)
            // Tidying is a step of its own, so undo brings the rough one back.
            if rough != nil { drawings.update(stroke, on: page, startsStep: true) }
            rough = nil
        }
        onChange()
    }

    private func erase(at point: CGPoint, on screen: CGDirectDisplayID) {
        let didErase = drawings.erase(
            at: point, reach: Self.eraserReach / zoom, from: page(on: screen), startsStep: !eraseHasStarted)
        if didErase { eraseHasStarted = true }
    }

    // MARK: Undo, clear and hide

    var canUndo: Bool { drawings.canUndo(on: visiblePages) }
    var canRedo: Bool { drawings.canRedo(on: visiblePages) }
    var canClear: Bool { !isHidden && visiblePages.contains { !drawings.strokes(on: $0).isEmpty } }

    func undo() {
        guard live == nil else { return }
        isHidden = false
        drawings.undo(on: visiblePages)
        onChange()
    }

    func redo() {
        guard live == nil else { return }
        isHidden = false
        drawings.redo(on: visiblePages)
        onChange()
    }

    /// Puts other strokes on a page, as one step that undo takes back.
    func replace(with strokes: [Stroke], on page: DrawPage) {
        guard live == nil else { return }
        drawings.replace(with: strokes, on: page)
        onChange()
    }

    /// Wipes what's showing. Undo brings it back.
    func clear() {
        guard canClear, live == nil else { return }
        selection = nil
        drawings.clear(visiblePages)
        onChange()
    }

    func toggleHidden() {
        selection = nil
        isHidden.toggle()
        onChange()
    }
}
