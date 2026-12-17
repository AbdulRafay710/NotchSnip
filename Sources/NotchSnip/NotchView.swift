import SwiftUI

struct NotchView: View {
    let controller: NotchController

    private var state: PanelState { controller.state }

    var body: some View {
        ZStack(alignment: .top) {
            panel
            if controller.geometry.hasNotch, controller.settings.outline.isVisible(for: state) {
                NotchOutline(
                    style: controller.settings.outline.style, size: controller.geometry.outlineSize)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private var panel: some View {
        let size = controller.geometry.visibleSize(for: state, layout: controller.settings.clipboardLayout)
        let radius: CGFloat = state.isOpen ? 22 : 10

        return PanelBackground(
            style: controller.settings.panelStyle, radius: radius, notchHeight: controller.geometry.notch.height
        )
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .top) { content }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
        .offset(x: controller.geometry.offset(for: state))
        .opacity(state.isHidden ? 0 : 1)
    }

    /// Each part has its final size from the start. The panel grows over it, so nothing inside moves or wraps on the way.
    private var content: some View {
        let open = controller.geometry.openSize(for: state, layout: controller.settings.clipboardLayout)
        return ZStack(alignment: .top) {
            if state.isExpanded {
                expandedContent.frame(width: open.width, height: open.height).transition(Self.swap)
            } else if let step = state.welcome {
                WelcomePage(step: step, controller: controller).transition(Self.swap)
            } else if state.showsPreview, let shot = controller.screenshots.last {
                ScreenshotPreview(shot: shot, controller: controller)
                    .padding(.top, controller.geometry.notch.height + 10)
                    .frame(width: NotchGeometry.previewSize.width, height: NotchGeometry.previewSize.height, alignment: .top)
                    .transition(Self.swap)
            } else if state.isCollapsed {
                DrawTab(model: controller.drawing)
                    .frame(height: controller.geometry.notch.height)
                    .frame(width: controller.geometry.notch.width + NotchGeometry.drawTabWidth, alignment: .trailing)
                    .transition(Self.swap)
            }
        }
    }

    /// The old contents are nearly gone before the new ones appear, so two texts never show on top of each other.
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.07)),
        removal: .opacity.animation(.easeOut(duration: 0.1)))

    private var expandedContent: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(PanelTab.allCases, id: \.self) { tab in
                    TabButton(
                        tab: tab,
                        isSelected: state.tab == tab,
                        isActive: state.dottedTab == tab
                    ) { controller.select(tab) }
                }
            }
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, controller.geometry.notch.height + 8)
        .padding([.horizontal, .bottom], 16)
    }

    @ViewBuilder private var page: some View {
        switch state.tab {
        case .capture: CapturePage(model: controller.screenshots, controller: controller)
        case .clipboard:
            ClipboardPage(
                model: controller.clipboard, layout: controller.settings.clipboardLayout, controller: controller)
        case .draw: DrawToolbar(model: controller.drawing, controller: controller)
        case .settings: SettingsPage(settings: controller.settings, controller: controller)
        }
    }

}

private struct TabButton: View {
    let tab: PanelTab
    let isSelected: Bool
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(tab.title)
            } icon: {
                if let symbol = tab.symbol {
                    Image(systemName: symbol)
                } else {
                    OwnIcon.draw.frame(height: 12)  // Keeps the tab as tall as the others.
                }
            }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white.opacity(isSelected ? 0.18 : 0), in: .capsule)
                .overlay(alignment: .topTrailing) {
                    if isActive { Circle().fill(.green).frame(width: 6, height: 6) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.65))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension PanelTab {
    var title: String {
        switch self {
        case .capture: "Capture"
        case .draw: "Draw"
        case .clipboard: "Clipboard"
        case .settings: "Settings"
        }
    }

    /// Apple's symbol for it. Draw has none, because `OwnIcon` draws it.
    var symbol: String? {
        switch self {
        case .capture: "camera.viewfinder"
        case .draw: nil
        case .clipboard: "doc.on.clipboard"
        case .settings: "gearshape"
        }
    }
}
