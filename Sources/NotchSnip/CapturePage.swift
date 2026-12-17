import SwiftUI

/// One row per mode, with the last screenshot beside them so it stays within reach.
struct CapturePage: View {
    let model: ScreenshotModel
    let controller: NotchController

    var body: some View {
        Group {
            if model.isAllowed { modes } else { accessNotice }
        }
        .font(.system(size: 12))
        .foregroundStyle(.white)
    }

    private var modes: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(CaptureMode.allCases, id: \.self) { mode in
                    ModeRow(mode: mode, isHovered: model.hovered == mode) {
                        controller.capture(mode, timer: controller.settings.captureTimer)
                    }
                        .onQuickHover { inside in
                            if inside { model.hovered = mode } else if model.hovered == mode { model.hovered = nil }
                        }
                }
                timerRow
            }
            if model.last != nil || model.message != nil {
                Rectangle().fill(.white.opacity(0.15)).frame(width: 1)
                VStack(spacing: 8) {
                    if let shot = model.last {
                        ShotThumbnail(shot: shot) { controller.viewScreenshot() }
                            .frame(width: 197, height: model.message == nil ? 106 : 72)
                        ShotButtons(shot: shot, controller: controller, height: 25)
                    }
                    if let message = model.message {
                        Text(message).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2).help(message)
                    }
                }
                .frame(width: 197)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Only these rows use the timer. Shortcuts always take their shot at once.
    private var timerRow: some View {
        HStack {
            Text("Timer").foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 8)
            Segments(options: CaptureTimer.allCases, name: \.name, selection: controller.settings.captureTimer) {
                controller.settings.captureTimer = $0
            }
        }
        .padding(.leading, 10)
        .frame(height: 34)
        .help("Waits before taking a shot from this tab. Shortcuts don't wait.")
    }

    private var accessNotice: some View {
        VStack(spacing: 10) {
            Text("Let NotchSnip take screenshots").font(.system(size: 13, weight: .medium))
            Text("Turn it on in System Settings, under Screen & System Audio Recording.\n"
                + "macOS may ask you to quit and reopen NotchSnip.")
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            PanelButton(title: model.hasAskedForAccess ? "Open System Settings" : "Allow") {
                controller.allowScreenshots()
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The small preview that hangs from the notch after each screenshot.
struct ScreenshotPreview: View {
    let shot: Screenshot
    let controller: NotchController

    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 14) {
                ShotThumbnail(shot: shot) { controller.viewScreenshot() }.frame(width: 130, height: 75)
                VStack(alignment: .leading, spacing: 9) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    ShotButtons(shot: shot, controller: controller, height: 28)
                }
                Spacer(minLength: 0)
            }
            TimelineView(.animation(paused: controller.previewEnds == nil)) { time in
                Capsule().fill(.white.opacity(0.14))
                    .overlay(alignment: .leading) {
                        GeometryReader { bar in
                            Capsule().fill(.white.opacity(0.6))
                                .frame(width: bar.size.width * controller.previewTimeLeft(at: time.date))
                        }
                    }
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .contentShape(.rect)
        .onHover { controller.previewHovered($0) }
    }

    private var title: String {
        if controller.screenshots.message != nil { return "Couldn't save" }
        return shot.savedTo == nil ? "Copied" : "Saved to Pictures"
    }
}

private struct ModeRow: View {
    let mode: CaptureMode
    let isHovered: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: mode.icon).font(.system(size: 14)).frame(width: 20)
                Text(mode.title).fontWeight(.medium)
                Spacer(minLength: 8)
                Text(mode.shortcut.label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.62))
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(.white.opacity(isHovered ? 0.14 : 0), in: .rect(cornerRadius: 9))
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}

/// Clicking the picture opens it, like the View button.
private struct ShotThumbnail: View {
    let shot: Screenshot
    let action: () -> Void

    var body: some View {
        if let image = shot.thumbnail {
            Button(action: action) {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.22)) }
                    .contentShape(.rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("View")
            .accessibilityLabel("View screenshot")
        }
    }
}

private struct ShotButtons: View {
    let shot: Screenshot
    let controller: NotchController
    let height: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            PanelButton(title: "View", height: height) { controller.viewScreenshot() }
            if shot.savedTo == nil {
                PanelButton(title: "Save", height: height) { controller.saveScreenshot() }
            } else {
                PanelButton(title: "Show in Finder", height: height) { controller.showScreenshotInFinder() }
            }
            PanelButton(title: "Retake", height: height) { controller.retakeScreenshot() }
        }
    }
}

extension CaptureMode {
    var title: String {
        switch self {
        case .screen: "Entire screen"
        case .area: "Area"
        case .window: "Window or menu"
        }
    }

    var icon: String {
        switch self {
        case .screen: "display"
        case .area: "viewfinder"
        case .window: "macwindow"
        }
    }

    var shortcut: GlobalShortcut {
        switch self {
        case .screen: .captureScreen
        case .area: .captureArea
        case .window: .captureWindow
        }
    }
}
