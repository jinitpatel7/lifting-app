import SwiftUI

/// The past year, one square a day. Tap a day to read it, then open its workout.
struct MilestoneHeatMap: View {
    let days: [ActivityDay]
    let open: (WorkoutDate) -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var selected: WorkoutDate?
    @State private var shown = false

    private let cell: CGFloat = 15
    private let gap: CGFloat = 3
    private let monthHeight: CGFloat = 20

    var body: some View {
        let chosen = days.first { $0.date == selected }
        let trained = days.filter(\.trained)
        VStack(alignment: .leading, spacing: 8) {
            PlotHeading(title: "Training year", readout: chosen.map(reading) ?? "\(plural(trained.count, "training day")) in the past year")
            ScrollView(.horizontal, showsIndicators: false) { grid.padding(.bottom, 2) }
                .defaultScrollAnchor(.trailing)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Training year, \(plural(trained.count, "training day"))")
                .accessibilityValue(chosen.map(reading) ?? "")
                .accessibilityAdjustableAction { step($0, through: trained.map(\.date)) }
                .accessibilityAction(named: "View workout") { if let chosen, chosen.trained { open(chosen.date) } }
            ViewThatFits(in: .horizontal) {
                HStack { key; Spacer(minLength: 8); link(chosen) }
                VStack(alignment: .leading, spacing: 4) { key; link(chosen) }
            }
            .frame(minHeight: 44).padding(.bottom, -6)
        }
        .onAppear {
            shown = true
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "heatDay") { selected = days.last { $0.trained }?.date }
            #endif
        }
    }

    private var key: some View { HeatKey(low: "Fewer sets", high: "More sets").fixedSize() }

    @ViewBuilder private func link(_ day: ActivityDay?) -> some View {
        if let day, day.trained { Button("View workout") { open(day.date) }.buttonStyle(SecondaryButton()) }
    }

    private var grid: some View {
        let weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
        return HStack(alignment: .top, spacing: gap) {
            ForEach(weeks.indices, id: \.self) { index in
                let starts = index > 0 && weeks[index][0].date.key.prefix(7) != weeks[index - 1][0].date.key.prefix(7)
                VStack(spacing: gap) {
                    Color.clear.frame(width: cell, height: monthHeight - gap).overlay(alignment: .leading) {
                        if starts { Text(weeks[index][0].date.formatted(.dateTime.month(.abbreviated))).font(.caption2).foregroundStyle(Palette.muted).fixedSize() }
                    }
                    ForEach(weeks[index]) { day in
                        Rectangle().fill(day.future ? .clear : Palette.level(day.level)).frame(width: cell, height: cell)
                            .overlay { if day.date == selected { Rectangle().strokeBorder(Palette.ink, lineWidth: 2) } }
                    }
                }
                .opacity(shown || calm ? 1 : 0)
                .animation(calm ? nil : .easeOut(duration: 0.25).delay(Double(index) * 0.012), value: shown)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(Rectangle())
        // One gesture for the whole grid, so the gaps between squares count too.
        .gesture(SpatialTapGesture().onEnded { tap in
            let week = Int(tap.location.x / (cell + gap)), row = Int((tap.location.y - monthHeight) / (cell + gap))
            let index = week * 7 + row
            guard tap.location.y >= monthHeight, (0..<7).contains(row), days.indices.contains(index), !days[index].future else { return }
            selected = days[index].date == selected ? nil : days[index].date
        })
    }

    private func reading(_ day: ActivityDay) -> String {
        "\(day.date.dated): \(day.trained ? plural(day.sets, "working set") : "no training")"
    }

    private func step(_ direction: AccessibilityAdjustmentDirection, through dates: [WorkoutDate]) {
        guard let last = dates.last else { return }
        guard let selected else { self.selected = last; return }
        self.selected = direction == .increment ? dates.first { $0 > selected } ?? last : dates.last { $0 < selected } ?? dates[0]
    }

    private func plural(_ count: Int, _ word: String) -> String { "\(count.formatted()) \(word)\(count == 1 ? "" : "s")" }
}

private extension WorkoutDate {
    var dated: String { formatted(.dateTime.month(.abbreviated).day().year()) }
}
