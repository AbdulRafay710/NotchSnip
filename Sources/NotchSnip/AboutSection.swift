import SwiftUI

/// Pages on the web. They open in the browser, so the app itself never goes online.
enum AppLink: CaseIterable {
    case website, guide, privacy, updates

    var url: URL {
        let site = "https://abdulrafay710.github.io/notchsnip/"
        return switch self {
        case .website: URL(string: site)!
        case .guide: URL(string: site + "guide.html")!
        case .privacy: URL(string: site + "privacy.html")!
        case .updates: URL(string: "https://github.com/AbdulRafay710/notchsnip/releases")!
        }
    }
}

/// The app's own icon, without the empty space around it.
struct AppIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .frame(width: size * 1024 / 824, height: size * 1024 / 824)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Settings → About.
struct AboutSection: View {
    let controller: NotchController

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                AppIcon(size: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text("NotchSnip").font(.system(size: 15, weight: .semibold))
                    Text("Version \(version)").foregroundStyle(.white.opacity(0.65))
                }
                Spacer(minLength: 8)
                Button { controller.open(.updates) } label: {
                    HStack(spacing: 6) {
                        Text("Check for Updates").fontWeight(.medium)
                        LeavesAppArrow()
                    }
                    .padding(.horizontal, 12).frame(height: 24)
                    .background(.white.opacity(0.12), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    LinkButton(title: "User Guide", symbol: "book") { controller.open(.guide) }
                    LinkButton(title: "Privacy", symbol: "hand.raised") { controller.open(.privacy) }
                }
                GridRow {
                    LinkButton(title: "Website", symbol: "globe") { controller.open(.website) }
                    LinkButton(title: "Show Welcome", symbol: "arrow.clockwise", leavesApp: false) { controller.showWelcome() }
                }
            }
        }
        .padding(.top, 4)
    }
}

private struct LeavesAppArrow: View {
    var body: some View {
        Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.55))
    }
}

private struct LinkButton: View {
    let title: String
    let symbol: String
    var leavesApp = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 16)
                Text(title)
                Spacer(minLength: 0)
                if leavesApp { LeavesAppArrow() }
            }
            .fontWeight(.medium)
            .padding(.horizontal, 10).frame(height: 30)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 9)).contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}
