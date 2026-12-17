import SwiftUI

/// The welcome: how to open the app, what's in it, the screen permission, and two choices. All pages are always there, side by side,
/// and the panel shows one at a time. So a page never appears out of nowhere, and turning back halfway is smooth too.
struct WelcomePage: View {
    let step: WelcomeStep
    let controller: NotchController

    private var movesLess: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var body: some View {
        let size = controller.geometry.welcomeSize
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ForEach(WelcomeStep.allCases, id: \.self) { page in
                    contents(of: page)
                        .frame(width: size.width)
                        .offset(x: movesLess ? 0 : CGFloat(page.rawValue - step.rawValue) * size.width)
                        .opacity(page == step ? 1 : 0)
                        .allowsHitTesting(page == step)
                        .accessibilityHidden(page != step)
                }
            }
            Spacer(minLength: 0)
            bottomBar.padding(.horizontal, 18)
        }
        .padding(.top, controller.geometry.notch.height + 14)
        .padding(.bottom, 16)
        .frame(width: size.width, height: size.height)
        .background(alignment: .top) {
            if controller.geometry.hasNotch {
                NotchGlow(
                    size: controller.geometry.outlineSize, began: controller.welcomeBegan, isOn: step == .point,
                    movesLess: movesLess, isPointedAt: { controller.isPointingAtNotch })
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.white)
        .toggleStyle(PanelSwitchStyle())
    }

    @ViewBuilder private func contents(of page: WelcomeStep) -> some View {
        switch page {
        case .point:
            let hasNotch = controller.geometry.hasNotch
            WelcomeText(
                title: hasNotch ? "Point at the notch" : "Point at the top of the screen",
                detail: hasNotch
                    ? "NotchSnip hides there until you need it."
                    : "NotchSnip hides there, in the middle, until you need it."
            ) {
                // Runs only while it's on show.
                TimelineView(.animation(paused: step != .point || movesLess)) { timeline in
                    NotchDemo(time: movesLess ? NotchDemo.openTime : timeline.date.timeIntervalSince(controller.welcomeBegan))
                }
            }
        case .tools:
            WelcomeText(title: "Three tools in one place", detail: "The shortcuts work in any app.") {
                VStack(spacing: 7) {
                    ToolRow(name: "Capture", keys: CaptureMode.allCases.map(\.shortcut.label)) { Image(systemName: "camera.viewfinder") }
                    ToolRow(name: "Draw", keys: []) { OwnIcon.draw }
                    ToolRow(name: "Clipboard", keys: [GlobalShortcut.clipboard.label]) { Image(systemName: "doc.on.clipboard") }
                }
                .frame(width: 270)
            }
        case .allow:
            let shots = controller.screenshots
            WelcomeText(
                title: "Let NotchSnip take screenshots",
                detail: shots.isAllowed ? "All set. Your shortcuts are ready."
                    : shots.hasAskedForAccess ? "Turn on NotchSnip in System Settings, then come back here."
                    : "macOS asks once. Nothing is taken until you ask for a shot."
            ) {
                HStack(spacing: 11) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 14, weight: .medium))
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.1), in: .rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Screenshots").fontWeight(.semibold)
                        // macOS's name for it, so it's recognised in macOS's own question and in System Settings.
                        Text("macOS calls this Screen Recording").foregroundStyle(.white.opacity(0.65))
                    }
                    .lineLimit(1).fixedSize()
                    Spacer(minLength: 8)
                    Label("Allowed", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .opacity(shots.isAllowed ? 1 : 0)
                        .accessibilityHidden(!shots.isAllowed)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(width: 370)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
                .accessibilityElement(children: .combine)
            }
        case .choices:
            WelcomeText(
                title: "Ready when you are", detail: controller.settings.message ?? "You can change these later in Settings.",
                isWarning: controller.settings.message != nil
            ) {
                VStack(spacing: 0) {
                    choice("Start at login", isOn: Binding(
                        get: { controller.settings.startsAtLogin }, set: { controller.settings.setStartsAtLogin($0) }))
                    SeparatorLine()
                    choice("Keep a clipboard history", note: "(the last 30 copies)", isOn: Binding(
                        get: { controller.clipboard.isOn }, set: { controller.clipboard.setIsOn($0) }))
                }
                .frame(width: 340)
            }
        }
    }

    private func choice(_ title: String, note: String = "", isOn: Binding<Bool>) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Text(note).foregroundStyle(.white.opacity(0.65))
            Spacer(minLength: 8)
            Toggle("", isOn: isOn).accessibilityLabel(title)
        }
        .frame(height: 34)
    }

    /// The permission page, until access is given. Later skips it.
    private var asksForAccess: Bool { step == .allow && !controller.screenshots.isAllowed }

    /// The white button: Allow on the permission page, then Next, and Get Started at the end.
    private var main: (title: String, run: () -> Void) {
        if asksForAccess {
            let title = controller.screenshots.hasAskedForAccess ? "Open System Settings" : "Allow"
            return (title, { controller.allowScreenshotsInWelcome() })
        }
        if let next = step.next { return ("Next", { controller.turnWelcome(to: next) }) }
        return ("Get Started", { controller.finishWelcome() })
    }

    private static let mainTitles = ["Next", "Allow", "Open System Settings", "Get Started"]
    private static let mainFont = Font.system(size: 12, weight: .semibold)

    /// Measured, so the button fits its label exactly and can grow smoothly from one to the next.
    static func width(of title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width) + 34
    }

    private var bottomBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(WelcomeStep.allCases, id: \.self) { page in
                    Capsule().fill(.white.opacity(page == step ? 1 : 0.28)).frame(width: page == step ? 16 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Page \(step.rawValue + 1) of \(WelcomeStep.allCases.count)")
            Spacer()
            Button("Later") { if let next = step.next { controller.turnWelcome(to: next) } }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 8).frame(height: 28)
                .contentShape(.rect)
                .opacity(asksForAccess ? 1 : 0)
                .disabled(!asksForAccess)
                .accessibilityHidden(!asksForAccess)
            PanelButton(title: "Back") {
                if let previous = step.previous { controller.turnWelcome(to: previous) }
            }
            .opacity(step.previous == nil ? 0 : 1)
            .disabled(step.previous == nil)
            .accessibilityHidden(step.previous == nil)
            Button(action: main.run) {
                // Every label is there, so the button grows evenly while one fades into the other.
                ZStack {
                    ForEach(Self.mainTitles, id: \.self) { title in
                        Text(title).opacity(title == main.title ? 1 : 0)
                    }
                }
                .font(Self.mainFont)
                .lineLimit(1).fixedSize()
                .foregroundStyle(.black)
                .frame(width: Self.width(of: main.title), height: 28)
                .background(.white, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(main.title)
            // Access can change while the page is open, when the user comes back from System Settings.
            .animation(.smooth(duration: 0.3), value: main.title)
        }
    }
}

private struct WelcomeText<Picture: View>: View {
    let title: String
    let detail: String
    var isWarning = false
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(detail)
                .foregroundStyle(isWarning ? .orange : .white.opacity(0.65))
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 18).padding(.top, 2)
            picture.frame(height: 76).padding(.top, 10)
        }
    }
}

private struct ToolRow<Icon: View>: View {
    let name: String
    let keys: [String]
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 5) {
            icon.font(.system(size: 13, weight: .medium)).frame(width: 18, height: 18).padding(.trailing, 4)
            Text(name).fontWeight(.semibold)
            Spacer(minLength: 8)
            if keys.isEmpty { Text("In the Draw tab").foregroundStyle(.white.opacity(0.65)) }
            ForEach(keys, id: \.self) { key in
                Text(key).font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 5).frame(height: 18)
                    .background(.white.opacity(0.14), in: .rect(cornerRadius: 5))
            }
        }
        .frame(height: 20)
    }
}

/// A soft light around the real notch, to show where to point. It breathes slowly, and brightens under the pointer.
struct NotchGlow: View {
    let size: CGSize
    let began: Date
    let isOn: Bool
    let movesLess: Bool
    /// Asked on every frame, because no mouse events arrive at the very top of the screen.
    let isPointedAt: () -> Bool

    /// One breath.
    static let length: TimeInterval = 3.6
    static let dimmest = 0.23, brightest = 0.54

    static func strength(at time: TimeInterval) -> Double {
        let breath = (1 - cos(time / length * 2 * .pi)) / 2
        return dimmest + (brightest - dimmest) * breath
    }

    var body: some View {
        ZStack {
            TimelineView(.animation(paused: !isOn)) { timeline in
                let strength = movesLess ? 0.45 : Self.strength(at: timeline.date.timeIntervalSince(began))
                let isPointed = isOn && isPointedAt()
                ZStack {
                    light.opacity(strength)
                    light.opacity(isPointed ? 0.85 : 0).animation(.easeInOut(duration: 0.4), value: isPointed)
                }
            }
            .opacity(isOn ? 1 : 0)
            // The camera's own area stays dark, also while the light fades.
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(.black)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Drawn once. After that only its opacity changes, which is cheap.
    private var light: some View {
        let reach: CGFloat = 80  // How far the softest light goes.
        return Canvas { context, _ in
            for (extra, blur, color) in Self.layers {
                let radius = 9 + extra
                // It starts well above the screen, or the light would fade towards the top edge.
                let notch = CGRect(
                    x: reach - extra, y: -60, width: size.width + extra * 2, height: size.height + 60 + extra)
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: blur))
                    layer.fill(
                        UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius).path(in: notch),
                        with: .color(color))
                }
            }
        }
        .frame(width: size.width + reach * 2, height: size.height + reach)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    /// How much larger than the notch each light is, how soft, and its colour.
    private static let layers: [(extra: CGFloat, blur: CGFloat, color: Color)] = [
        (9, 24, Color(red: 0.78, green: 0.81, blue: 0.88).opacity(0.46)),
        (3, 10, Color(red: 0.89, green: 0.90, blue: 0.94).opacity(0.67)),
        (1, 3, .white.opacity(0.87)),
    ]
}

/// A small screen where a pointer moves to the notch, the panel opens, and it closes again. Every position comes
/// from the time alone, so it never jumps, and the end runs into the beginning.
struct NotchDemo: View {
    let time: TimeInterval

    static let length: TimeInterval = 4
    /// A moment with the panel open, for people who turned movement down.
    static let openTime: TimeInterval = 2

    /// How near the pointer is to the notch, from 0 to 1.
    static func pointer(at time: TimeInterval) -> Double { ease(time, 0.4, 1.25) - ease(time, 2.7, 3.5) }
    /// How far the panel has opened, from 0 to 1.
    static func panel(at time: TimeInterval) -> Double { ease(time, 1.2, 1.65) - ease(time, 2.95, 3.35) }

    /// From 0 to 1 between two times, starting and stopping gently.
    private static func ease(_ time: TimeInterval, _ start: TimeInterval, _ end: TimeInterval) -> Double {
        let x = min(1, max(0, (time.truncatingRemainder(dividingBy: length) - start) / (end - start)))
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    var body: some View {
        let near = Self.pointer(at: time), open = Self.panel(at: time)
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 9, topTrailingRadius: 9)
                .fill(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            UnevenRoundedRectangle(bottomLeadingRadius: 4 + 4 * open, bottomTrailingRadius: 4 + 4 * open)
                .fill(.black)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 7) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.4)).frame(width: 18, height: 12)
                        }
                    }
                    .fixedSize().padding(.bottom, 8).opacity(open * open)
                }
                .clipped()
                .frame(width: 42 + 54 * open, height: 9 + 25 * open)
            Image(systemName: "cursorarrow").font(.system(size: 14, weight: .medium))
                .shadow(color: .black.opacity(0.5), radius: 1, y: 0.5)
                .offset(x: 62 - 56 * near, y: 52 - 46 * near)
        }
        .frame(width: 190, height: 76, alignment: .top)
        .accessibilityHidden(true)
    }
}
