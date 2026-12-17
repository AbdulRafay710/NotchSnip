import SwiftUI

/// Raw values are saved in the user's settings, so don't rename them.
enum ClipboardLayout: String, CaseIterable {
    case list, cards

    var name: String {
        switch self {
        case .list: "List"
        case .cards: "Cards"
        }
    }

    var panelHeight: CGFloat {
        switch self {
        case .list: 372
        case .cards: 254
        }
    }
}

private extension Clip {
    /// Its own name among the pins. With the same one in both groups, a clip that was just pinned kept its old look.
    var pinID: String { "pin \(id)" }
}

struct ClipboardPage: View {
    @Bindable var model: ClipboardModel
    let layout: ClipboardLayout
    let controller: NotchController
    @FocusState private var isSearching: Bool

    var body: some View {
        Group {
            if model.status == .off && model.history.isEmpty {
                turnOnNotice
            } else {
                VStack(spacing: 10) {
                    toolbar
                    switch model.status {
                    case .off: offNotice
                    case .needsAlwaysAllow: permissionNotice
                    case .recording: EmptyView()
                    }
                    if let message = model.message {
                        Text(message).font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    clips.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.white)
        .onChange(of: controller.searchRequests, initial: true) {
            if controller.state.isHeldOpen { isSearching = true }
        }
        .onChange(of: model.search) { if !model.search.isEmpty { controller.holdOpen() } }
    }

    // MARK: Notices

    private var turnOnNotice: some View {
        VStack(spacing: 10) {
            Text("Keep your last 30 copies here").font(.system(size: 13, weight: .medium))
            Text("macOS will ask for permission. Copies stay on this Mac, and only pins are saved.")
                .foregroundStyle(.white.opacity(0.65))
            PanelButton(title: "Turn on") { model.turnOn() }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Screenshots and pins still show while the history is off.
    private var offNotice: some View {
        HStack(spacing: 10) {
            Text("Only screenshots are being kept. Turn on history to keep your other copies.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            PanelButton(title: "Turn on") { model.turnOn() }
        }
        .font(.system(size: 11))
    }

    private var permissionNotice: some View {
        HStack(spacing: 10) {
            Text("New copies aren't being saved. Choose Always Allow for NotchSnip.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            PanelButton(title: "Open Settings") { controller.openClipboardPermission() }
        }
        .font(.system(size: 11))
    }

    // MARK: Search and clear

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.55))
                TextField("Search", text: $model.search, prompt: Text("Search").foregroundStyle(.white.opacity(0.5)))
                    .textFieldStyle(.plain)
                    .focused($isSearching)
                    .onSubmit { if let first = (model.pinned + model.recent).first { controller.pick(first) } }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(0.10), in: .capsule)
            PanelButton(title: "Clear") { withAnimation(.snappy) { model.clear() } }
                .help("Removes everything except pinned clips")
                .disabled(model.history.recent.isEmpty)
        }
    }

    // MARK: Layouts

    @ViewBuilder private var clips: some View {
        if model.pinned.isEmpty && model.recent.isEmpty {
            Text(model.search.isEmpty ? "Nothing copied yet" : "No clips match “\(model.search)”")
                .foregroundStyle(.white.opacity(0.65))
        } else {
            switch layout {
            case .list: list
            case .cards: cards
            }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if !model.pinned.isEmpty {
                    heading("Pinned")
                    ForEach(model.pinned, id: \.pinID) { row($0, isPinned: true) }
                }
                if !model.recent.isEmpty {
                    heading("Recent")
                    ForEach(model.recent) { row($0, isPinned: false) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .clipShape(.rect(cornerRadius: 10))
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
            .padding(.leading, 10)
            .padding(.top, 2)
    }

    private func row(_ clip: Clip, isPinned: Bool) -> some View {
        clipButton(clip, isPinned: isPinned, radius: 9, buttons: .trailing) { isHovered in
            HStack(spacing: 10) {
                switch clip.content {
                case .text(let text, _, _):
                    Text(preview(text).replacingOccurrences(of: "\n", with: " ")).lineLimit(2)
                case .image:
                    thumbnail(clip).frame(width: 62, height: 34).clipShape(.rect(cornerRadius: 5))
                    Text("Image").foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 12)
                Text(clip.age())
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .opacity(isHovered ? 0 : 1)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10)
            .frame(height: 42)
        }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(model.pinned, id: \.pinID) { card($0, isPinned: true) }
                if !model.pinned.isEmpty && !model.recent.isEmpty {
                    Rectangle().fill(.white.opacity(0.18)).frame(width: 1).padding(.vertical, 16)
                }
                ForEach(model.recent) { card($0, isPinned: false) }
            }
        }
        .scrollIndicators(.hidden)
        .clipShape(.rect(cornerRadius: 12))
    }

    private func card(_ clip: Clip, isPinned: Bool) -> some View {
        clipButton(clip, isPinned: isPinned, radius: 12, buttons: .bottomTrailing) { _ in
            VStack(alignment: .leading, spacing: 4) {
                switch clip.content {
                case .text(let text, _, _):
                    Text(preview(text))
                        .font(.system(size: 11))
                        .lineLimit(5)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                case .image:
                    wholePicture(clip)
                }
                HStack(spacing: 4) {
                    if isPinned { Image(systemName: "pin.fill").font(.system(size: 9)) }
                    Text(clip.age()).font(.system(size: 10))
                }
                .foregroundStyle(.white.opacity(0.55))
            }
            .padding(9)
            .frame(width: 136)
            .frame(maxHeight: 116)  // Less while a notice is above the cards, or they'd be cut off.
        }
    }

    // MARK: Shared pieces

    /// Laying out a very long text just to show its first lines would be slow.
    private func preview(_ text: String) -> String {
        String(text.prefix(400)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// All of it, whatever its shape. Only the list's tiny ones are filled, because there's little to see anyway.
    private func wholePicture(_ clip: Clip) -> some View {
        Color.clear.overlay {
            if let image = model.thumbnails[clip.id] {
                Image(nsImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 6))
            }
        }
    }

    private func thumbnail(_ clip: Clip) -> some View {
        Color.white.opacity(0.06).overlay {
            if let image = model.thumbnails[clip.id] {
                Image(nsImage: image).resizable().scaledToFill()
            }
        }
    }

    private func clipButton(
        _ clip: Clip, isPinned: Bool, radius: CGFloat, buttons: Alignment, @ViewBuilder label: @escaping (Bool) -> some View
    ) -> some View {
        ClipButton(
            clip: clip, isPinned: isPinned, radius: radius, buttons: buttons, model: model, controller: controller, label: label)
    }
}

/// Click to copy, hover for pin and delete. A view of its own, so hovering redraws the clips and not the whole page.
private struct ClipButton<Label: View>: View {
    let clip: Clip
    let isPinned: Bool
    let radius: CGFloat
    let buttons: Alignment
    let model: ClipboardModel
    let controller: NotchController
    /// Gets whether the pointer is on it.
    @ViewBuilder let label: (Bool) -> Label

    var body: some View {
        let isHovered = model.hovered == clip.id
        let togglePin = { withAnimation(.snappy) { model.togglePin(clip) } }
        let delete = { withAnimation(.snappy) { model.delete(clip) } }

        Button { controller.pick(clip) } label: {
            label(isHovered)
                .background(.white.opacity(isHovered ? 0.18 : 0.08), in: .rect(cornerRadius: radius))
                .contentShape(.rect(cornerRadius: radius))
        }
        .buttonStyle(.plain)
        .overlay(alignment: buttons) {
            if isHovered {
                HStack(spacing: 4) {
                    RoundButton(icon: isPinned ? "pin.slash.fill" : "pin.fill", title: isPinned ? "Unpin" : "Pin", action: togglePin)
                    RoundButton(icon: "xmark", title: "Delete", action: delete)
                }
                .padding(6)
            }
        }
        .onQuickHover { inside in
            if inside { model.hovered = clip.id } else if model.hovered == clip.id { model.hovered = nil }
        }
        .accessibilityAction(named: isPinned ? "Unpin" : "Pin", togglePin)
        .accessibilityAction(named: "Delete", delete)
    }
}

struct PanelButton: View {
    let title: String
    var height: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: height < 28 ? 11 : 12, weight: .medium))
                .fixedSize()
                .padding(.horizontal, height < 28 ? 7 : 12)
                .frame(height: height)
                .background(.white.opacity(0.10), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

private struct RoundButton: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(Color(white: 0.28), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}
