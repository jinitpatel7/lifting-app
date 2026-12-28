import SwiftUI

/// Training at a glance: streak and pace, the week's score, strength, volume, averages and bodyweight, then muscles and records.
struct DashboardScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    /// Redraws on return to the app, so the numbers follow the date.
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let _ = scenePhase
        let today = WorkoutDate(Date()), summary = model.summary(on: today), report = model.overview(.quarter, on: today)
        let settings = model.records.scheduleSettings
        StatGrid {
            DashboardStreakTile(streak: summary.streak, days: Set(summary.facts.map(\.date)), today: today)
            DashboardPaceTile(often: report.stats.readings[.frequency], goal: summary.streak.goal)
        }
        DashboardScoreCard(now: model.weekScore(endingOn: today), before: model.weekScore(endingOn: today.offset(-7)))
        DashboardStrengthCard(report: report, unit: unit)
        DashboardVolumeCard(facts: summary.facts, today: today, settings: settings, unit: unit)
        DashboardAverages(report: report, unit: unit)
        DashboardBodyweightCard(entries: model.records.bodyweightEntries, today: today, settings: settings, unit: unit)
        DashboardMusclesCard(pace: TrainingStats.areaPace(summary.facts, today: today, settings: settings))
        DashboardRecordsCard(records: summary.records, unit: unit)
    }
}

/// One figure in a square, with a small picture of it at the foot.
private struct DashboardSquare<Foot: View>: View {
    let title: String
    let icon: String
    let value: String
    let unit: String
    let hint: String
    let open: () -> Void
    @ViewBuilder let foot: () -> Foot
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button { Haptics.play(.select); open() } label: {
            if typeSize.isAccessibilitySize { content.surface() }
            else { Color.clear.aspectRatio(1, contentMode: .fit).overlay { content }.surface() }
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint(hint)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(title).font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                Spacer(minLength: 4)
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            .frame(minHeight: 20)
            Spacer(minLength: 8)
            Text(value).font(.panel(46, relativeTo: .largeTitle).weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.footnote).foregroundStyle(Palette.muted)
            Spacer(minLength: 8)
            foot()
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

private struct DashboardStreakTile: View {
    let streak: TrainingStreak
    let days: Set<WorkoutDate>
    let today: WorkoutDate
    @Environment(AppRouter.self) private var router

    var body: some View {
        DashboardSquare(title: "Streak", icon: "flame.fill", value: "\(streak.current)", unit: streak.current == 1 ? "day" : "days", hint: "Opens Milestones") {
            router.showHistory(.milestones)
        } foot: {
            // The last seven days, trained days filled.
            HStack(spacing: 3) {
                ForEach(0..<7, id: \.self) { Rectangle().fill(days.contains(today.offset($0 - 6)) ? Palette.mark : Palette.strong).frame(height: 10) }
            }
            .accessibilityHidden(true)
        }
    }
}

private struct DashboardPaceTile: View {
    let often: StatReading?
    let goal: Int
    @Environment(AppRouter.self) private var router

    var body: some View {
        let average = often.flatMap { $0.soFar ? nil : $0.average }
        DashboardSquare(title: "Average", icon: "calendar", value: average.map { StatMetric.frequency.number($0, unit: .kg) } ?? "––",
                        unit: average == nil ? "after your first full week" : "workouts a week", hint: "Opens the chart") {
            router.showStat(.frequency)
        } foot: {
            // How much of the weekly goal that is.
            GoalTrack(fraction: goal > 0 ? (average ?? 0) / Double(goal) : 0).frame(height: 10)
        }
    }
}

private let dashboardWeeks = 8

private struct DashboardVolumeCard: View {
    let facts: [SessionFact]
    let today: WorkoutDate
    let settings: ScheduleSettings?
    let unit: WeightUnit

    var body: some View {
        Group {
            if facts.isEmpty { DashboardEmptyCard(title: "Weekly volume", text: "Your first finished workout fills this in.") } else {
                let weeks = TrainingStats.weekly(facts, count: dashboardWeeks, today: today, settings: settings)
                let first = facts.map(\.date).min().map { TrainingStats.weekStart($0, settings: settings) } ?? today
                ColumnPlot(title: "Weekly volume", items: weeks.enumerated().map { index, week in
                    let current = index == weeks.count - 1
                    return PlotItem(id: index, label: current ? "Now" : week.start.short, value: week.volume / unit.kilogramsPerUnit,
                        tip: "\(current ? "This week" : week.start.short): \(unit.total(week.volume)) \(unit.rawValue)", missing: week.start < first, running: current)
                }, readout: weeks.last.map { "\(unit.total($0.volume)) \(unit.rawValue) this week" }, highlight: weeks.count - 1, trend: true)
            }
        }
        .panel()
    }
}

private struct DashboardBodyweightCard: View {
    let entries: [BodyweightEntry]
    let today: WorkoutDate
    let settings: ScheduleSettings?
    let unit: WeightUnit

    var body: some View {
        let weeks = TrainingStats.weeklyBodyweight(entries, count: dashboardWeeks, today: today, settings: settings).map { ($0.start, $0.average.map { $0 / unit.kilogramsPerUnit }) }
        let known = weeks.compactMap(\.1)
        Group {
            if let low = known.min(), let high = known.max(), let latest = entries.filter({ $0.localDate <= today }).max(by: { $0.localDate < $1.localDate }) {
                // From zero every column would look the same height.
                let floor = max(0, (low - max(high - low, 3)).rounded(.down))
                ColumnPlot(title: "Bodyweight", items: weeks.enumerated().map { index, week in
                    let name = index == weeks.count - 1 ? "This week" : week.0.short
                    return PlotItem(id: index, label: index == weeks.count - 1 ? "Now" : week.0.short, value: week.1 ?? floor,
                        tip: week.1.map { "\(name): \(Self.text($0)) \(unit.rawValue) average" } ?? "\(name): no weigh-in", missing: week.1 == nil)
                }, readout: "Latest \(unit.bodyText(latest.mass.kilograms))", highlight: weeks.count - 1,
                    note: "Average each week. Bars start at \(Self.text(floor)) \(unit.rawValue).", trend: true, floor: floor, figure: Self.text)
            } else { DashboardEmptyCard(title: "Bodyweight", text: "Weigh in on Today to start this chart.") }
        }
        .panel()
    }

    private static func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
}

/// The strength index over the lifts behind it.
private struct DashboardStrengthCard: View {
    let report: OverviewReport
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        Group {
            if report.lifts.isEmpty {
                DashboardEmptyCard(title: "Strength trend", text: "Log a free-weight lift for 1–10 reps to begin a trend.")
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if let reading = report.stats.readings[.strength] {
                        let running = reading.points.last.flatMap { $0.running ? $0 : nil }
                        LinePlot(title: "Strength trend", points: reading.points.filter { !$0.running }.map(mark), running: running.map(mark),
                            change: reading.change, signed: true, note: "Percent change in estimated 1RM, last 3 months.")
                    } else { CardHeading(title: "Strength trend") }
                    VStack(spacing: 0) { ForEach(report.lifts.prefix(3), content: row) }
                }
            }
        }
        .panel()
    }

    private func mark(_ point: StatPoint) -> PlotPoint {
        PlotPoint(date: point.date, value: point.value, tip: "\(point.running ? "This week" : point.date.short): \(StatMetric.strength.number(point.value, unit: unit))")
    }

    private func row(_ lift: LiftSeries) -> some View {
        Button { router.showLift(lift.id) } label: {
            HStack(spacing: 10) {
                Text(lift.name).font(.subheadline).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(unit.load(lift.points.last?.value ?? 0)).font(.headline).foregroundStyle(Palette.ink).monospacedDigit()
                    if let change = lift.change { ChangeBadge(change: change, since: "three months ago") }
                    else { Text("First result").font(.caption).foregroundStyle(Palette.muted) }
                }
            }
            .padding(.vertical, 7).frame(minHeight: 44).contentShape(Rectangle())
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Opens this lift")
    }
}

private struct DashboardMusclesCard: View {
    let pace: [(label: String, now: Double, average: Double?)]

    var body: some View {
        Group {
            if pace.isEmpty { DashboardEmptyCard(title: "Sets this week", text: "Your first finished workout fills this in.") } else {
                RowPlot(title: "Sets this week", rows: pace.map { area in
                    .init(label: area.label, value: area.now, text: "\(Int(area.now))", marker: area.average)
                }, markerLabel: pace.contains { $0.average != nil } ? "4-week average" : nil)
            }
        }
        .panel()
    }
}

private struct DashboardAverages: View {
    let report: OverviewReport
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        let tiles: [(StatMetric, String)] = [(.duration, "Workout length"), (.sessionVolume, "Volume per workout"), (.sets, "Sets"), (.repsPerSet, "Reps per set")]
        if tiles.contains(where: { report.stats.readings[$0.0] != nil }) {
            StatGrid {
                ForEach(tiles, id: \.0) { metric, title in
                    if let reading = report.stats.readings[metric] {
                        StatTile(reading, in: report.stats, unit: unit, title: title, weekly: true) { router.showStat(metric) }
                    }
                }
            }
        }
    }
}

/// The average score of the last seven days against the seven before.
private struct DashboardScoreCard: View {
    let now: (average: Double, count: Int)?
    let before: (average: Double, count: Int)?

    var body: some View {
        let value = now.map { Int($0.average.rounded()) }, prior = before.map { Int($0.average.rounded()) }
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                CardHeading(title: "Average workout score")
                Hint(now.map { "\($0.count) \($0.count == 1 ? "workout" : "workouts"), last 7 days" } ?? "No scored workouts in the last 7 days")
                if let value, let prior { ChangeBadge(change: StatChange(now: Double(value), before: Double(prior)), amount: "\(abs(value - prior)) pts", since: "the week before") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ScoreGauge(value: value, label: value.map { "Average workout score \($0) of 100" } ?? "No score yet").frame(width: 130)
        }
        .panel()
    }
}

private struct DashboardRecordsCard: View {
    let records: [PersonalRecord]
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        Group {
            if records.isEmpty { DashboardEmptyCard(title: "Latest records", text: "Beat a previous best and it shows up here.") } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        CardHeading(title: "Latest records")
                        Spacer(minLength: 8)
                        Button("See all") { router.showHistory(.milestones) }.buttonStyle(SecondaryButton()).accessibilityLabel("See all records")
                    }
                    RecordList(records: records, unit: unit, limit: 3)
                }
            }
        }
        .panel()
    }
}

private struct DashboardEmptyCard: View {
    let title: String
    let text: String

    var body: some View { VStack(alignment: .leading, spacing: 8) { CardHeading(title: title); Hint(text) } }
}
