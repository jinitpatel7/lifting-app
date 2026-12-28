import SwiftUI

extension Palette {
    /// Text on a filled `level` square.
    static func onLevel(_ level: Int) -> Color { level < 3 ? ink : level == 3 ? .white : background }
}

/// A month of training. Darker days had more sets.
struct SessionCalendar: View {
    @Binding var month: WorkoutDate
    @Binding var selected: WorkoutDate
    let weekStart: TrainingWeekday
    let sessions: [WorkoutSession]
    let photoDates: Set<WorkoutDate>
    let weightDates: Set<WorkoutDate>
    let missed: Set<WorkoutDate>

    private static let calendar: Calendar = {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = .gmt
        return result
    }()

    static func days(in month: WorkoutDate) -> [WorkoutDate] {
        TrainingStats.monthGrid(month).compactMap { $0 }
    }

    var body: some View {
        let days = TrainingStats.monthGrid(month, start: weekStart), logged = Dictionary(grouping: sessions, by: \.localDate)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                CardHeading(title: month.formatted(.dateTime.year().month(.wide)))
                Spacer(minLength: 8)
                arrow(-1, "chevron.left", "Previous month")
                arrow(1, "chevron.right", "Next month")
            }
            Entrance(duration: 0.6) { progress in
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(Self.calendar.shortWeekdaySymbols[(index + weekStart.rawValue - 1) % 7]).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.6).accessibilityHidden(true)
                    }
                    ForEach(0..<days.prefix { $0 == nil }.count, id: \.self) { Color.clear.frame(height: 1).id("blank\($0)").accessibilityHidden(true) }
                    ForEach(days.compactMap { $0 }, id: \.self) { day in SessionDay(day: day, sessions: logged[day] ?? [], missed: missed.contains(day), photo: photoDates.contains(day),
                        weight: weightDates.contains(day), selected: day == selected, progress: progress) { selected = day } }
                }
            }
            .id(month.key.prefix(7))
            key
        }
        .panel()
    }

    private func arrow(_ step: Int, _ symbol: String, _ label: String) -> some View {
        Button { shift(step) } label: { Image(systemName: symbol).frame(minWidth: 20) }.buttonStyle(SecondaryButton()).accessibilityLabel(label)
    }

    private var key: some View {
        FlowLayout(spacing: 12) {
            HeatKey(low: "Fewer sets", high: "More", from: 1)
            HStack(spacing: 5) { Rectangle().strokeBorder(Palette.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: 10, height: 10); Text("Missed") }
            HStack(spacing: 5) { Circle().strokeBorder(Palette.text).frame(width: 7, height: 7); Text("Weigh-in") }
            if !photoDates.isEmpty { HStack(spacing: 5) { Circle().fill(Palette.red).frame(width: 6, height: 6); Text("Photos") } }
        }
        .font(.caption2).foregroundStyle(Palette.muted).accessibilityHidden(true)
    }

    private func shift(_ number: Int) {
        guard let first = Self.days(in: month).first, let date = Self.calendar.date(byAdding: .month, value: number, to: first.calendarDate) else { return }
        month = WorkoutDate(date, timeZone: .gmt)
        selected = month
    }
}

private struct SessionDay: View {
    let day: WorkoutDate
    let sessions: [WorkoutSession]
    let missed: Bool
    let photo: Bool
    let weight: Bool
    let selected: Bool
    let progress: Double
    let select: () -> Void

    var body: some View {
        let level = sessions.isEmpty ? 0 : TrainingStats.dayLevel(sessions.reduce(0) { $0 + $1.performedSets.count })
        let shape = RoundedRectangle(cornerRadius: panelRadius)
        let ink = level == 0 ? Palette.text : Palette.onLevel(level)
        Button(action: select) {
            VStack(spacing: 4) {
                Text(day.formatted(.dateTime.day())).font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .underline(day == WorkoutDate(Date()))
                HStack(spacing: 3) {
                    if incomplete > 0 { Rectangle().fill(ink).frame(width: 5, height: 5) }
                    if photo { Circle().fill(level > 2 ? ink : Palette.red).frame(width: 5, height: 5) }
                    if weight { Circle().strokeBorder(ink).frame(width: 6, height: 6) }
                }.frame(height: 6)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background { shape.fill(level == 0 ? Palette.soft : Palette.level(level)).opacity(level == 0 ? 1 : progress) }
            .overlay {
                if selected { shape.strokeBorder(Palette.ink, lineWidth: 2) }
                else if missed && level == 0 { shape.strokeBorder(Palette.muted, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var incomplete: Int { sessions.filter { $0.historyStatus != .completed }.count }

    private var label: String {
        let completed = sessions.count - incomplete
        let workouts = sessions.isEmpty ? [missed ? "missed workout" : "no workouts"] :
            [completed > 0 ? "\(completed) completed" : nil, incomplete > 0 ? "\(incomplete) incomplete" : nil].compactMap { $0 }
        return ([day.long] + workouts + (photo ? ["progress photos"] : []) + (weight ? ["bodyweight reading"] : [])).joined(separator: ", ")
    }
}
