import SwiftUI

/// How long to wait before a screenshot. Raw values are saved in the user's settings.
enum CaptureTimer: Int, CaseIterable {
    case off = 0, three = 3, five = 5, ten = 10

    var name: String { self == .off ? "Off" : "\(rawValue) s" }
}

/// Counts down beside the notch before a timed screenshot. It has its own window, no larger than
/// what you see, so the menus on either side still work while the user sets things up.
@MainActor @Observable
final class Countdown {
    private(set) var ends: Date?
    private(set) var length: TimeInterval = 1
    var isHovered = false

    @ObservationIgnored private var window: NotchPanel?
    @ObservationIgnored private var task: Task<Void, Never>?

    var isRunning: Bool { ends != nil }

    /// `isShown` is false in tests, so nothing appears on the real screen.
    func start(_ length: TimeInterval, geometry: NotchGeometry, isShown: Bool, then action: @escaping () -> Void) {
        cancel()
        self.length = length
        ends = Date(timeIntervalSinceNow: length)
        if isShown {
            let window = NotchPanel(frame: geometry.countdownFrame)
            window.contentView = NSHostingView(
                rootView: CountdownView(countdown: self, notchHeight: geometry.notch.height))
            window.orderFrontRegardless()
            self.window = window
        }
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(length))
            guard !Task.isCancelled, let self else { return }
            cancel()
            action()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        window?.orderOut(nil)  // Also gives the keyboard back, if a click took it.
        window = nil
        ends = nil
        isHovered = false
    }

    /// From 1 down to 0.
    func timeLeft(at date: Date) -> Double {
        guard let ends else { return 0 }
        return min(1, max(0, ends.timeIntervalSince(date) / length))
    }

    func secondsLeft(at date: Date) -> Int { Int((timeLeft(at: date) * length).rounded(.up)) }
}

/// The notch grown a little to the right, with the seconds in it and a line around it that shrinks.
struct CountdownView: View {
    let countdown: Countdown
    let notchHeight: CGFloat

    private let lineWidth: CGFloat = 2
    private let radius: CGFloat = 11

    var body: some View {
        Button { countdown.cancel() } label: {
            TimelineView(.animation) { time in
                ZStack {
                    UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius).fill(.black)
                    UOutline(radius: radius).stroke(.white.opacity(0.22), lineWidth: lineWidth)
                        .padding([.horizontal, .bottom], lineWidth / 2)
                    UOutline(radius: radius).trim(from: 0, to: countdown.timeLeft(at: time.date))
                        .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .padding([.horizontal, .bottom], lineWidth / 2)
                }
                .overlay(alignment: .topTrailing) {
                    Group {
                        if countdown.isHovered {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                        } else {
                            Text("\(countdown.secondsLeft(at: time.date))")
                                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: NotchGeometry.countdownWidth, height: notchHeight)
                    .padding(.trailing, NotchGeometry.countdownMargin)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { countdown.isHovered = $0 }
        .help("Cancel the screenshot")
        .accessibilityLabel("Cancel the screenshot")
        .ignoresSafeArea()
    }
}
