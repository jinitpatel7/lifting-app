import SwiftUI

/// A stand-alone countdown for resting outside a logged workout. It runs on wall-clock time, so leaving the tab or the app never stops it.
@MainActor @Observable
final class ToolsTimer {
    static let shared = ToolsTimer()
    static let presets = [60, 90, 120, 180, 300]

    private(set) var length: Int
    private(set) var endsAt: Date?
    /// What was left when paused.
    private(set) var held: Double?
    private let defaults = UserDefaults.standard

    private init() {
        let saved = defaults.integer(forKey: "toolsRestSeconds")
        length = (15...3600).contains(saved) ? saved : 90
        #if DEBUG
        // Launch argument for screenshots: -toolsTimerLeft 40
        if let left = defaults.object(forKey: "toolsTimerLeft").flatMap({ Double("\($0)") }) { endsAt = Date(timeIntervalSinceNow: left) }
        #endif
    }

    func left(at date: Date) -> Double { held ?? endsAt.map { max(0, $0.timeIntervalSince(date)) } ?? Double(length) }

    func choose(_ seconds: Int) {
        length = seconds
        defaults.set(seconds, forKey: "toolsRestSeconds")
        reset()
    }
    func start() { endsAt = Date(timeIntervalSinceNow: held ?? Double(length)); held = nil }
    func pause() { held = left(at: Date()); endsAt = nil }
    func reset() { endsAt = nil; held = nil }
    func extend(_ seconds: Double) {
        if let held { self.held = held + seconds } else { endsAt = Date(timeIntervalSinceNow: left(at: Date()) + seconds) }
    }
}

struct ToolsTimerCard: View {
    let timer: ToolsTimer
    @State private var completions = 0

    var body: some View {
        // Read here so a change made while paused redraws the timeline too.
        let _ = (timer.held, timer.length)
        TimelineView(.periodic(from: .now, by: timer.endsAt == nil ? 3600 : 0.25)) { context in
            let left = timer.left(at: max(context.date, Date()))
            VStack(alignment: .leading, spacing: 12) {
                CardHeading(title: "Rest timer")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { reading(left); Spacer(minLength: 8); controls(left) }
                    VStack(alignment: .leading, spacing: 10) { reading(left); controls(left) }
                }
                track(left)
                presets
            }
        }
        .panel()
        .sensoryFeedback(.success, trigger: completions)
        .task(id: timer.endsAt) {
            guard let end = timer.endsAt, end > Date() else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            // Only when it ran out in front of the user, not long ago in the background.
            guard !Task.isCancelled, Date().timeIntervalSince(end) < 2 else { return }
            completions += 1
            UIAccessibility.post(notification: .announcement, argument: "Rest done")
        }
    }

    private func reading(_ left: Double) -> some View {
        HeroNumber(value: workoutClockText(Int(left.rounded(.up))), unit: left == 0 ? "rest done" : timer.held == nil ? "" : "paused")
    }

    @ViewBuilder private func controls(_ left: Double) -> some View {
        HStack(spacing: 8) {
            if timer.endsAt == nil && timer.held == nil {
                Button("Start") { timer.start() }.buttonStyle(PrimaryButton()).accessibilityLabel("Start rest timer")
            } else {
                Button { timer.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(SecondaryButton()).accessibilityLabel("Reset rest timer")
                Button("+30s") { timer.extend(30) }.buttonStyle(SecondaryButton()).accessibilityLabel("Add 30 seconds")
                if left > 0 {
                    Button { timer.held == nil ? timer.pause() : timer.start() } label: { Image(systemName: timer.held == nil ? "pause.fill" : "play.fill") }
                        .buttonStyle(PrimaryButton()).accessibilityLabel(timer.held == nil ? "Pause rest timer" : "Resume rest timer")
                }
            }
        }
        .fixedSize()
    }

    private func track(_ left: Double) -> some View {
        GeometryReader { geometry in
            Rectangle().fill(Palette.strong).overlay(alignment: .leading) {
                Rectangle().fill(Palette.mark).frame(width: geometry.size.width * min(1, left / Double(timer.length)))
            }
        }
        .frame(height: 8).accessibilityHidden(true)
    }

    private var presets: some View {
        FlowLayout(spacing: 6) {
            ForEach(ToolsTimer.presets, id: \.self) { seconds in
                let selected = timer.length == seconds
                Button { timer.choose(seconds) } label: {
                    Text(workoutClockText(seconds)).font(.subheadline.weight(.semibold)).monospacedDigit().padding(.horizontal, 12)
                        .frame(minWidth: 58, minHeight: 44)
                        .foregroundStyle(selected ? Palette.ink : Palette.muted)
                        .background(selected ? Palette.lavender : Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                        .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(selected ? Palette.accent : Palette.border) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(seconds) second rest").accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
