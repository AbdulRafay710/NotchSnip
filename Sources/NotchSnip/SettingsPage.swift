import SwiftUI

/// Sections are listed beside their contents, so there's never a submenu to back out of.
/// It opens on a short overview with no section picked.
struct SettingsPage: View {
    let settings: SettingsModel
    let controller: NotchController

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 4) {
                ForEach(SettingsSection.allCases, id: \.self) { section in
                    SidebarButton(section: section, isSelected: settings.section == section) {
                        withAnimation(.snappy(duration: 0.2)) { settings.section = section }
                    }
                }
            }
            .frame(width: 124)
            Rectangle().fill(.white.opacity(0.15)).frame(width: 1)
            Group {
                switch settings.section {
                case nil: overview
                case .general: general
                case .appearance: AppearanceRows(settings: settings)
                case .about: AboutSection(controller: controller)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .font(.system(size: 12))
        .foregroundStyle(.white)
        .toggleStyle(PanelSwitchStyle())
    }

    private var overview: some View {
        VStack(spacing: 6) {
            Image(systemName: "gearshape").font(.system(size: 24, weight: .light)).foregroundStyle(.white.opacity(0.55))
            Text("Settings").font(.system(size: 14, weight: .semibold))
            Text("Choose a section on the left to see its options.")
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var general: some View {
        VStack(spacing: 0) {
            SettingRow(title: "Start at login") {
                Toggle("", isOn: Binding(get: { settings.startsAtLogin }, set: { settings.setStartsAtLogin($0) }))
                    .accessibilityLabel("Start at login")
            }
            if let message = settings.message {
                Text(message).font(.system(size: 11)).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            SeparatorLine()
            SettingRow(title: "Clipboard history") {
                Toggle("", isOn: Binding(get: { controller.clipboard.isOn }, set: { controller.clipboard.setIsOn($0) }))
                    .accessibilityLabel("Clipboard history")
            }
            .help("Turning it off forgets your recent copies. Pins stay.")
            SeparatorLine()
            SettingRow(title: "Quit NotchSnip") {
                Button { NSApplication.shared.terminate(nil) } label: {
                    Text("Quit").fontWeight(.medium).padding(.horizontal, 12).frame(height: 24)
                        .background(.white.opacity(0.12), in: .capsule).contentShape(.capsule)
                }.buttonStyle(.plain)
            }
        }
    }
}

// MARK: Appearance, one line per setting

private struct AppearanceRows: View {
    @Bindable var settings: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            SettingRow(title: "Camera outline") {
                HStack(spacing: 14) {
                    Toggle("Open", isOn: $settings.outline.whenOpen)
                    Toggle("Closed", isOn: $settings.outline.whenClosed)
                }
            }
            SeparatorLine()
            SettingRow(title: "Outline style") {
                Segments(options: NotchOutlineStyle.allCases, name: \.name, selection: settings.outline.style) {
                    settings.outline.style = $0
                }
            }
            .disabled(settings.outline.isOff).opacity(settings.outline.isOff ? 0.4 : 1)
            SeparatorLine()
            SettingRow(title: "Panel style") {
                Segments(options: PanelStyle.allCases, name: \.name, selection: settings.panelStyle) {
                    settings.panelStyle = $0
                }
            }
            SeparatorLine()
            SettingRow(title: "Clipboard layout") {
                Segments(options: ClipboardLayout.allCases, name: \.name, selection: settings.clipboardLayout) {
                    settings.clipboardLayout = $0
                }
            }
        }
    }
}

// MARK: Pieces

struct SeparatorLine: View {
    var body: some View { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
}

private struct SettingRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control
    var body: some View {
        HStack { Text(title); Spacer(minLength: 8); control }.frame(height: 36)
    }
}

private struct SidebarButton: View {
    let section: SettingsSection
    let isSelected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(section.rawValue, systemImage: section.symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).frame(height: 30)
                .background(.white.opacity(isSelected ? 0.18 : 0), in: .rect(cornerRadius: 9))
                .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.75))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One track with the choice highlighted, so it reads as a single control.
struct Segments<Option: Hashable>: View {
    let options: [Option]
    let name: (Option) -> String
    let selection: Option
    let onSelect: (Option) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button { withAnimation(.snappy(duration: 0.2)) { onSelect(option) } } label: {
                    Text(name(option)).font(.system(size: 11, weight: .medium)).fixedSize()
                        .padding(.horizontal, 9).frame(height: 22)
                        .background(.white.opacity(option == selection ? 0.24 : 0), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain).foregroundStyle(.white.opacity(option == selection ? 1 : 0.7))
            }
        }
        .padding(2).background(.white.opacity(0.08), in: .capsule)
    }
}

/// The system switch turns grey in windows without focus, which is most of the time here,
/// so on and off would look alike.
struct PanelSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { configuration.isOn.toggle() } } label: {
            HStack(spacing: 6) {
                configuration.label
                Capsule().fill(configuration.isOn ? Color.blue : Color.white.opacity(0.2)).frame(width: 30, height: 17)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
            }.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}
