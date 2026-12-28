import SwiftUI

/// The past year as small month calendars, newest at the right. Tap a day to read it, then open its workout.
struct MilestoneHeatMap: View {
    let facts: [SessionFact]
    let today: WorkoutDate
    let settings: ScheduleSettings?
    let open: (WorkoutDate) -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: WorkoutDate?
    @State private var shown = false

    /// Fewer, larger months at large text sizes.
    private var visible: Int { typeSize.isAccessibilitySize ? 1 : typeSize > .xLarge ? 2 : 3 }

    var body: some View {
        // Enough weeks to fill the oldest month.
        let days = Dictionary(uniqueKeysWithValues: TrainingStats.activity(facts, today: today, settings: settings, weeks: 58).map { ($0.date, $0) })
        let chosen = selected.flatMap { days[$0] }
        let trained = days.values.filter { $0.trained && $0.date > today.offset(-365) && !$0.future }.count
        VStack(alignment: .leading, spacing: 10) {
            PlotHeading(title: "Training year", readout: chosen.map(reading) ?? "\(plural(trained, "training day")) in the past year")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(months.enumerated()), id: \.element) { index, month in
                        MilestoneMonth(month: month, today: today, weekStart: settings?.weekStart ?? .monday, days: days,
                                       numbers: [17, 11, 8.5][visible - 1], selected: $selected, reading: reading, open: open)
                            .containerRelativeFrame(.horizontal, count: visible, spacing: 12)
                            .opacity(shown || calm ? 1 : 0)
                            .animation(calm ? nil : .easeOut(duration: 0.3).delay(Double(months.count - 1 - index) * 0.08), value: shown)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .defaultScrollAnchor(.trailing)
            ViewThatFits(in: .horizontal) {
                HStack { key; Spacer(minLength: 8); link(chosen) }
                VStack(alignment: .leading, spacing: 4) { key; link(chosen) }
            }
            .frame(minHeight: 44).padding(.bottom, -6)
        }
        .onAppear {
            shown = true
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "heatDay") { selected = facts.last?.date }
            #endif
        }
    }

    /// This month and the twelve before it, oldest first.
    private var months: [WorkoutDate] {
        var result: [WorkoutDate] = [], day = today
        for _ in 0..<13 {
            guard let first = WorkoutDate(day.key.prefix(7) + "-01") else { break }
            result.insert(first, at: 0)
            day = first.offset(-1)
        }
        return result
    }

    private var key: some View { HeatKey(low: "Fewer sets", high: "More sets").fixedSize() }

    @ViewBuilder private func link(_ day: ActivityDay?) -> some View {
        if let day, day.trained { Button("View workout") { open(day.date) }.buttonStyle(SecondaryButton()) }
    }

    private func reading(_ day: ActivityDay) -> String {
        "\(day.date.formatted(.dateTime.month(.abbreviated).day().year())): \(day.trained ? plural(day.sets, "working set") : "no training")"
    }

    private func plural(_ count: Int, _ word: String) -> String { "\(count.formatted()) \(word)\(count == 1 ? "" : "s")" }
}

/// One month: weekdays across, weeks down. VoiceOver reads it as one item and steps through its training days.
private struct MilestoneMonth: View {
    let month: WorkoutDate
    let today: WorkoutDate
    let weekStart: TrainingWeekday
    let days: [WorkoutDate: ActivityDay]
    let numbers: CGFloat
    @Binding var selected: WorkoutDate?
    let reading: (ActivityDay) -> String
    let open: (WorkoutDate) -> Void

    var body: some View {
        let cells = TrainingStats.monthGrid(month, start: weekStart)
        let trained = cells.compactMap { $0.flatMap { days[$0] } }.filter { $0.trained && !$0.future }.map(\.date)
        let chosen = selected.flatMap { cells.contains($0) ? days[$0] : nil }
        VStack(alignment: .leading, spacing: 4) {
            Text(month.formatted(month.key.prefix(4) == today.key.prefix(4) ? .dateTime.month(.abbreviated) : .dateTime.month(.abbreviated).year()))
                .font(.footnote.weight(.medium)).foregroundStyle(Palette.text).lineLimit(1).padding(.leading, 1)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(Calendar.current.veryShortStandaloneWeekdaySymbols[(index + weekStart.rawValue - 1) % 7])
                            .font(.custom("Outfit", fixedSize: numbers + 0.5)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 2)
                // Always six weeks, so every month is the same height.
                ForEach(0..<6, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(week * 7..<week * 7 + 7, id: \.self) { index in square(cells.indices.contains(index) ? cells[index] : nil) }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(month.formatted(.dateTime.month(.wide).year())), \(trained.count) training \(trained.count == 1 ? "day" : "days")")
        .accessibilityValue(chosen.map(reading) ?? "")
        .accessibilityAdjustableAction { step($0, through: trained) }
        .accessibilityAction(named: "View workout") { if let chosen, chosen.trained { open(chosen.date) } }
    }

    /// The gap is inside each square's tap area, so there are no dead spots between days.
    private func square(_ date: WorkoutDate?) -> some View {
        let future = date.map { $0 > today } ?? true, level = future ? 0 : date.flatMap { days[$0]?.level } ?? 0
        return Color.clear.aspectRatio(1, contentMode: .fit).overlay {
            if let date {
                let ink = level == 0 ? Palette.muted : Palette.onLevel(level)
                Rectangle().fill(future ? .clear : Palette.level(level))
                    .overlay { Text(date.formatted(.dateTime.day())).font(.custom("Outfit", fixedSize: numbers)).fontWeight(date == today ? .bold : .medium).monospacedDigit().foregroundStyle(ink).fixedSize() }
                    .overlay(alignment: .bottom) { if date == today { Rectangle().fill(level == 0 ? Palette.accent : ink).frame(height: 2) } }
                    .overlay { if date == selected { Rectangle().strokeBorder(Palette.ink, lineWidth: 2) } }
                    .padding(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if let date, !future { selected = date == selected ? nil : date } }
    }

    private func step(_ direction: AccessibilityAdjustmentDirection, through dates: [WorkoutDate]) {
        guard let last = dates.last else { return }
        guard let selected, selected.key.prefix(7) == month.key.prefix(7) else { self.selected = last; return }
        self.selected = direction == .increment ? dates.first { $0 > selected } ?? last : dates.last { $0 < selected } ?? dates[0]
    }
}
