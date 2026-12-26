import SwiftUI

/// Plays weekly training over the body, one week at a time.
struct OverviewReplay: View {
    let weeks: [MuscleWeek]
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var index: Int
    @State private var playing = false

    init(weeks: [MuscleWeek]) {
        self.weeks = weeks
        var start = weeks.count - 1
        #if DEBUG
        if let week = UserDefaults.standard.object(forKey: "replayWeek") { start = min(start, max(0, Int("\(week)") ?? start)) }
        #endif
        _index = State(initialValue: start)
    }

    var body: some View {
        let last = weeks.count - 1, week = weeks[min(index, last)], label = "Week of \(week.start.short)"
        VStack(alignment: .leading, spacing: 10) {
            PlotHeading(title: "Body replay", readout: label)
            HStack(spacing: 24) {
                ForEach(BodySide.allCases) { side in
                    MuscleFigure(side: side) { group in
                        let level = TrainingStats.muscleLevel(week.sets[group] ?? 0)
                        return level == 0 ? nil : Palette.level(level)
                    }
                }
            }
            .frame(height: 220).frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore).accessibilityLabel(summary(week))
            HStack(spacing: 14) {
                Button { toggle(last) } label: {
                    Label(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill").frame(minWidth: 72)
                }
                .buttonStyle(SecondaryButton())
                Slider(value: Binding(get: { Double(index) }, set: { playing = false; show(Int($0.rounded())) }), in: 0...Double(last), step: 1)
                    .tint(Palette.mark).frame(minHeight: 44)
                    .accessibilityLabel("Week").accessibilityValue(label)
            }
            HeatKey(low: "Sets a week: 0", high: "15+")
        }
        .task(id: playing) {
            while playing, index < last {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, playing else { return }
                show(index + 1)
            }
            playing = false
        }
        .onDisappear { playing = false }
    }

    private func toggle(_ last: Int) {
        if !playing, index >= last { show(0) }
        playing.toggle()
    }

    private func show(_ week: Int) {
        guard week != index else { return }
        withAnimation(calm ? nil : .easeInOut(duration: 0.35)) { index = week }
    }

    private func summary(_ week: MuscleWeek) -> String {
        let trained = week.sets.filter { $0.value > 0 }.sorted { ($1.value, $0.key.label) < ($0.value, $1.key.label) }
        guard !trained.isEmpty else { return "No sets this week" }
        return "Sets this week: " + trained.map { "\($0.key.label) \($0.value.formatted())" }.joined(separator: ", ")
    }
}
