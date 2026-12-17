import AppKit
import SwiftUI

/// The Draw toolbar: one row, and a second with the colours and thickness of the tool in use.
struct DrawToolbar: View {
    static let rowHeight: CGFloat = 32
    static let rowSpacing: CGFloat = 8

    let model: DrawModel
    let controller: NotchController

    var body: some View {
        VStack(spacing: Self.rowSpacing) {
            HStack(spacing: 0) {
                ToolButton(tool: model.pen, model: model, name: "Pens", arrow: arrow(for: model.pen)) { controller.pickPens() }
                ForEach([DrawTool.laser, .eraser, .shapes], id: \.self) { tool in
                    ToolButton(tool: tool, model: model, arrow: arrow(for: tool)) { controller.pickTool(tool) }
                }
                divider
                action("arrow.uturn.backward", hint("Undo", "⌘Z"), isOn: model.canUndo) { model.undo() }
                action("arrow.uturn.forward", hint("Redo", "⇧⌘Z"), isOn: model.canRedo) { model.redo() }
                action("trash", hint("Clear", "⌫"), isOn: model.canClear) { model.clear() }
                divider
                action(
                    model.isHidden ? "eye.slash" : "eye", model.isHidden ? "Show drawings" : "Hide drawings",
                    isSelected: model.isHidden
                ) { model.toggleHidden() }
                action(boardIcon, boardHelp, isSelected: surface != .screen) { controller.switchBoard() }
                action("cursorarrow", hint("Mouse: click in your apps", "⌃⌥P"), isSelected: model.mode == .mouse) {
                    controller.useMouse()
                }
                Spacer(minLength: 6)
                Button("Done") { controller.finishDrawing() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(.white.opacity(0.14), in: .capsule)
                    .contentShape(.capsule)
                    .help("Put the drawings away (Esc)")
            }
            .frame(height: Self.rowHeight)
            if controller.state.showsOptions {
                DrawOptions(model: model) { controller.pickPen($0) }
                    .frame(height: Self.rowHeight)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 20).padding(.horizontal, 5)
    }

    private func arrow(for tool: DrawTool) -> ToolButton.Arrow {
        guard tool.hasOptions else { return .none }
        let isOpen = controller.state.showsOptions && model.mode == .drawing && model.tool == tool
        return isOpen ? .up : .down
    }

    private func action(
        _ icon: String, _ help: String, isOn: Bool = true, isSelected: Bool = false, _ action: @escaping () -> Void
    ) -> some View {
        StepButton(icon: icon, name: help, isOn: isOn, isSelected: isSelected, action: action)
    }

    /// Only mentions a shortcut that works.
    private func hint(_ name: String, _ shortcut: String) -> String {
        model.hasShortcuts ? "\(name) (\(shortcut))" : name
    }

    private var surface: DrawSurface { controller.notchSurface }
    private var boardIcon: String {
        switch surface {
        case .screen: "rectangle.lefthalf.filled"
        case .whiteboard: "rectangle.fill"
        case .blackboard: "rectangle"
        }
    }
    private var boardHelp: String {
        switch surface {
        case .screen: hint("Whiteboard", "W")
        case .whiteboard: hint("Blackboard", "W")
        case .blackboard: hint("Back to the screen", "W")
        }
    }
}

/// What every button in the toolbar looks like.
private struct ToolLook: ViewModifier {
    let isSelected: Bool
    /// For the pill beside a screenshot.
    var isRound = false

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .medium))
            .frame(width: isRound ? 34 : 31, height: isRound ? 34 : DrawToolbar.rowHeight)
            .background(.white.opacity(isSelected ? 0.22 : 0), in: .rect(cornerRadius: isRound ? 17 : 9))
            .contentShape(.rect)
    }
}

/// A button that does something at once, such as undo.
struct StepButton: View {
    let icon: String
    let name: String
    var isOn = true
    var isSelected = false
    var isRound = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).modifier(ToolLook(isSelected: isSelected, isRound: isRound))
        }
        .buttonStyle(.plain)
        .opacity(isOn ? 1 : 0.35)
        .disabled(!isOn)
        .help(name)
        .accessibilityLabel(name)
    }
}

struct ToolButton: View {
    /// Shows that clicking the tool again opens or closes its options, which are below it or to its right.
    enum Arrow {
        case none, down, up, right, left

        var icon: String {
            switch self {
            case .none, .down: "chevron.down"
            case .up: "chevron.up"
            case .right: "chevron.right"
            case .left: "chevron.left"
            }
        }
        var isBeside: Bool { self == .right || self == .left }
    }

    let tool: DrawTool
    let model: DrawModel
    var name: String?
    var arrow = Arrow.none
    var isRound = false
    let action: () -> Void

    private var isSelected: Bool { model.mode == .drawing && model.tool == tool }

    var body: some View {
        Button(action: action) {
            ToolIcon(tool: tool)
                .imageScale(tool == .cover ? .small : .medium)  // Wider than the others, so it needs room for its arrow.
                .offset(x: arrow.isBeside ? -2.5 : 0, y: arrow == .none || arrow.isBeside ? 0 : -3)
                .modifier(ToolLook(isSelected: isSelected, isRound: isRound))
                .overlay(alignment: arrow.isBeside ? .trailing : .bottom) {
                    if arrow != .none {
                        Image(systemName: arrow.icon)
                            .font(.system(size: 6.5, weight: .heavy))
                            .foregroundStyle(.white.opacity(isSelected ? 1 : 0.65))
                            .padding(arrow.isBeside ? .trailing : .bottom, arrow.isBeside ? 2 : 3)
                    }
                }
        }
        .buttonStyle(.plain)
        .help(name ?? (model.hasShortcuts ? "\(tool.name) (\(tool.key.uppercased()))" : tool.name))
        .accessibilityLabel(name ?? tool.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The second row: the pens or the shapes, then colours and thickness.
struct DrawOptions: View {
    let model: DrawModel
    /// Puts the colours and thickness on a row of their own.
    var isNarrow = false
    let pickPen: (DrawTool) -> Void

    var body: some View {
        let layout = isNarrow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            HStack(spacing: 8) { kinds }
            HStack(spacing: 8) { look }
        }
    }

    @ViewBuilder private var kinds: some View {
        if model.tool.isPen {
            HStack(spacing: 0) {
                ForEach(DrawTool.pens, id: \.self) { pen in
                    ToolButton(tool: pen, model: model) { pickPen(pen) }
                }
            }
            if !isNarrow { OptionDivider() }
        } else if model.tool == .shapes {
            ShapeButtons(model: model)
            OptionDivider()
            FillButtons(model: model)
            if !isNarrow { OptionDivider() }
        } else {
            Text(model.tool.name)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 8)
        }
    }

    @ViewBuilder private var look: some View {
        Swatches(model: model)
        AnyColourButton(model: model)
        if model.tool.hasThickness {
            OptionDivider()
            ThicknessSlider(model: model).frame(minWidth: 50, maxWidth: 110)
            if model.tool.isPen { ThicknessDot(model: model) }
        }
        if !isNarrow { Spacer(minLength: 0) }
    }
}

private struct OptionDivider: View {
    var body: some View { Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 20) }
}

private struct ShapeButtons: View {
    let model: DrawModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ShapeKind.allCases, id: \.self) { kind in
                Button { model.pick(kind) } label: {
                    Image(systemName: kind.icon).modifier(ToolLook(isSelected: model.shapeKind == kind))
                }
                .buttonStyle(.plain)
                .help(kind.name)
                .accessibilityLabel(kind.name)
                .accessibilityAddTraits(model.shapeKind == kind ? .isSelected : [])
            }
        }
    }
}

/// Outline, see-through or solid. Lines and arrows have nothing to fill.
private struct FillButtons: View {
    let model: DrawModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ShapeFill.allCases, id: \.self) { fill in
                Button { model.pick(fill) } label: {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(fill == .solid ? 1 : fill == .seeThrough ? 0.35 : 0))
                        .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.white, lineWidth: 1.6) }
                        .frame(width: 16, height: 13)
                        .modifier(ToolLook(isSelected: model.shapeFill == fill))
                }
                .buttonStyle(.plain)
                .help(fill.name)
                .accessibilityLabel(fill.name)
                .accessibilityAddTraits(model.shapeFill == fill ? .isSelected : [])
            }
        }
        .opacity(model.shapeKind.isLine ? 0.35 : 1)
        .disabled(model.shapeKind.isLine)
    }
}

/// The right-click menu: the tools, colours and thickness beside the pointer.
struct DrawMenu: View {
    let model: DrawModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(DrawTool.onScreen, id: \.self) { tool in
                    ToolButton(tool: tool, model: model) { model.pick(tool) }
                }
            }
            if model.tool == .shapes {
                HStack(spacing: 9) {
                    ShapeButtons(model: model)
                    OptionDivider()
                    FillButtons(model: model)
                    Spacer(minLength: 0)
                }
            }
            HStack(spacing: 9) {
                if model.tool.hasOptions {
                    Swatches(model: model)
                    Spacer(minLength: 0)
                    if model.tool.hasThickness { ThicknessSlider(model: model).frame(width: 100) }
                } else {
                    Text("Click or drag over a stroke to remove it.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(.horizontal, 5)
            .frame(height: 28)
        }
        .frame(width: 295)
        .padding(8)
        .background(Color(white: 0.09).opacity(0.94), in: .rect(cornerRadius: 15))
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.28)) }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

private struct Swatches: View {
    let model: DrawModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(InkColour.palette, id: \.colour) { entry in
                Button { model.colour = entry.colour } label: {
                    Swatch(fill: Color(nsColor: entry.colour.nsColor), isSelected: model.colour == entry.colour)
                }
                .buttonStyle(.plain)
                .help(entry.name)
                .accessibilityLabel(entry.name)
                .accessibilityAddTraits(model.colour == entry.colour ? .isSelected : [])
            }
        }
    }
}

private struct Swatch<Fill: ShapeStyle>: View {
    let fill: Fill
    let isSelected: Bool

    var body: some View {
        Circle().fill(fill)
            .overlay { Circle().strokeBorder(.white.opacity(0.3)) }
            .frame(width: 17, height: 17)
            .padding(2.5)
            .overlay { if isSelected { Circle().strokeBorder(.white, lineWidth: 1.5) } }
            .contentShape(.circle)
    }
}

/// Opens the Mac's own colour picker.
private struct AnyColourButton: View {
    let model: DrawModel

    private var isOther: Bool { !InkColour.palette.contains { $0.colour == model.colour } }

    var body: some View {
        Button { ColourPicker.shared.open(for: model) } label: {
            Swatch(
                fill: AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center),
                isSelected: isOther)
        }
        .buttonStyle(.plain)
        .help("Any other colour")
        .accessibilityLabel("Any other colour")
    }
}

/// macOS draws its own sliders grey in a window that isn't in front, which the panel never is.
private struct ThicknessSlider: View {
    let model: DrawModel
    private let knob: CGFloat = 15

    var body: some View {
        GeometryReader { space in
            let travel = space.size.width - knob
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28)).frame(height: 4)
                Circle().fill(.white).frame(width: knob, height: knob).offset(x: travel * model.thickness)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                model.thickness = (drag.location.x - knob / 2) / travel
            })
        }
        .frame(height: 22)
        .help("Thickness")
        .accessibilityElement()
        .accessibilityLabel("Thickness")
        .accessibilityValue("\(Int(model.thickness * 100)) percent")
        .accessibilityAdjustableAction { model.thickness += $0 == .increment ? 0.1 : -0.1 }
    }
}

/// How thick the ink will be, in its colour.
private struct ThicknessDot: View {
    let model: DrawModel

    var body: some View {
        Circle().fill(Color(nsColor: model.colour.nsColor))
            .overlay { Circle().strokeBorder(.white.opacity(0.35)) }
            .frame(width: min(26, model.width), height: min(26, model.width))
            .frame(width: 26)
            .accessibilityHidden(true)
    }
}

/// What's left of the toolbar while the user draws: the tool and its colour, beside the notch.
struct DrawTab: View {
    let model: DrawModel

    var body: some View {
        HStack(spacing: 5) {
            Group {
                if model.tool == .shapes { Image(systemName: model.shapeKind.icon) } else { ToolIcon(tool: model.tool) }
            }
            .font(.system(size: 12, weight: .medium))
            if model.tool.hasOptions {
                Circle().fill(Color(nsColor: model.colour.nsColor))
                    .overlay { Circle().strokeBorder(.white.opacity(0.55)) }
                    .frame(width: 9, height: 9)
            }
        }
        .foregroundStyle(.white)
        .frame(width: NotchGeometry.drawTabWidth)
        .accessibilityElement()
        .accessibilityLabel("Drawing with the \(model.tool.name.lowercased())")
    }
}

/// The Mac's colour picker, raised above the drawings.
@MainActor
final class ColourPicker: NSObject {
    static let shared = ColourPicker()
    private weak var model: DrawModel?

    func open(for model: DrawModel) {
        self.model = nil  // Setting the picker's colour also reports a change.
        let picker = NSColorPanel.shared
        picker.showsAlpha = false
        picker.hidesOnDeactivate = false  // NotchSnip is never the app in front.
        picker.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        picker.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        picker.color = model.colour.nsColor
        picker.setTarget(self)
        picker.setAction(#selector(changed))
        self.model = model
        picker.orderFrontRegardless()
    }

    func close() {
        model = nil
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
    }

    @objc private func changed(_ picker: NSColorPanel) {
        if let colour = InkColour(picker.color) { model?.colour = colour }
    }
}
