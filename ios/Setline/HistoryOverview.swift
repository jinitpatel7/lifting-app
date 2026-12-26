import SwiftUI

private enum OverviewRange: Int, CaseIterable, Identifiable {
    case month = 4, quarter = 12, half = 26, year = 52
    var id: Self { self }
    var title: String {
        switch self {
        case .month: "4 weeks"
        case .quarter: "12 weeks"
        case .half: "6 months"
        case .year: "1 year"
        }
    }
}

struct HistoryOverview: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Binding var filter: HistoryFilter
    @Environment(AppRouter.self) private var router
    @AppStorage("overviewWeeks") private var range: OverviewRange = .quarter

    var body: some View {
        if !model.records.sessions.isEmpty { HistoryFilters(model: model, filter: $filter) }
        if model.summary().facts.isEmpty { empty } else {
            SelectionControl(label: "Time range", selection: $range, options: OverviewRange.allCases, title: \.title)
            let report = OverviewReport(model, filter: filter, weeks: range.rawValue, today: WorkoutDate(Date()))
            if report.facts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    CardHeading(title: "No workouts in this range")
                    Hint("Pick a longer range or clear the filters.")
                }
                .panel()
            } else {
                // Lazy, so each chart draws in as it scrolls into view.
                LazyVStack(spacing: 12) {
                    OverviewReadings(report: report, unit: unit)
                    OverviewWork(report: report, unit: unit)
                    OverviewLifts(report: report, unit: unit)
                    OverviewHabits(report: report)
                }
                .id(range)
            }
        }
        if !model.records.sessions.isEmpty { WeeklyRecapCard(model: model, unit: unit) }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            ScoreGauge(value: nil, label: "No data yet")
            CardHeading(title: "Nothing logged yet")
            Text("Finish a workout and this page fills in by itself.").font(.subheadline).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            Button("Go to routines") { router.showRoutines(.routines) }.buttonStyle(PrimaryButton()).padding(.top, 6)
            if !model.isSample { Button("Explore with sample data") { router.sampleRequested = true }.buttonStyle(SecondaryButton()) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26).panel()
    }
}

/// Everything Overview draws for one range and filter, beside the period before it.
private struct OverviewReport {
    let weeks: Int
    let facts: [SessionFact]
    let prior: [SessionFact]
    let series: [WeekFact]
    let replay: [MuscleWeek]
    let muscles: [MuscleSetCount]
    let movement: [MovementGroup: Int]
    let areas: [RadarPlot.Axis]
    let reps: [StatBand]
    let effort: [StatBand]
    let days: [(weekday: TrainingWeekday, count: Int)]
    let lifts: [LiftSeries]
    let scores: [DatedValue]
    let lengths: [DatedValue]

    @MainActor
    init(_ model: TrainingModel, filter: HistoryFilter, weeks: Int, today: WorkoutDate) {
        let data = model.records, settings = data.scheduleSettings
        let first = TrainingStats.weekStart(today, settings: settings).offset((1 - weeks) * 7)
        let before = first.offset(-weeks * 7)
        let profiles = Dictionary(model.library.map { ($0.id, $0.profile) }, uniquingKeysWith: { first, _ in first })
        let all = TrainingStats.facts(data, filter: filter) { profiles[$0] ?? nil }
        let facts = all.filter { $0.date >= first && $0.date <= today }
        let prior = all.filter { $0.date >= before && $0.date < first }
        self.weeks = weeks
        self.facts = facts
        self.prior = prior
        series = TrainingStats.weekly(facts, count: weeks, today: today, settings: settings)
        replay = TrainingStats.muscleWeeks(facts, count: min(weeks, 26), today: today, settings: settings)
        muscles = TrainingStats.muscles(facts)
        movement = TrainingStats.movement(facts)
        areas = zip(TrainingStats.areaBalance(facts, weeks: weeks), TrainingStats.areaBalance(prior, weeks: weeks)).map {
            RadarPlot.Axis(label: $0.label, value: $0.value, previous: $1.value)
        }
        reps = TrainingStats.repBands(facts)
        effort = TrainingStats.effortBands(facts)
        days = TrainingStats.weekdays(facts, start: settings?.weekStart ?? .monday)
        lengths = facts.compactMap { fact in fact.minutes.map { DatedValue(date: fact.date, value: $0) } }
        guard !facts.isEmpty else { lifts = []; scores = []; return }
        lifts = Array(TrainingStats.strength(data, filter: filter).map { lift in
            LiftSeries(id: lift.id, name: lift.name, points: lift.points.filter { $0.date >= first })
        }.filter { $0.points.count > 1 }.prefix(6))
        let sessions = Dictionary(data.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let weights = data.scoreWeights ?? WorkoutScoreWeights()
        scores = facts.compactMap { fact in
            guard case .available(let score) = PrescribedWorkoutScore.assessment(sessions[fact.id], weights: weights).availability else { return nil }
            return DatedValue(date: fact.date, value: Double(score))
        }
    }
}

private func whole(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
private func plural(_ count: Int, _ word: String) -> String { "\(count.formatted()) \(word)\(count == 1 ? "" : "s")" }

private struct OverviewReadings: View {
    let report: OverviewReport
    let unit: WeightUnit

    var body: some View {
        ReadingGrid {
            tile("Workouts", { _ in 1 }, whole)
            tile("Working sets", { Double($0.sets.count) }, whole)
            tile("Volume (\(unit.rawValue))", { $0.volume / unit.kilogramsPerUnit }) {
                $0 >= 10_000 ? $0.formatted(.number.notation(.compactName).precision(.fractionLength(0...1))) : whole($0)
            }
            tile("Active time", { ($0.minutes ?? 0) / 60 }) { $0.formatted(.number.precision(.fractionLength(0...1))) + " h" }
        }
    }

    private func tile(_ label: String, _ pick: (SessionFact) -> Double, _ format: (Double) -> String) -> some View {
        let value = report.facts.reduce(0) { $0 + pick($1) }, old = report.prior.reduce(0) { $0 + pick($1) }
        let change = old > 0 ? Int((100 * (value - old) / old).rounded()) : nil
        let note = change.map { $0 == 0 ? "Same as previous period" : "\($0 > 0 ? "Up" : "Down") \(abs($0))% on previous period" }
        return ReadingTile(label: label, value: format(value), note: note ?? "No earlier period to compare")
    }
}

private struct OverviewWork: View {
    let report: OverviewReport
    let unit: WeightUnit

    var body: some View {
        volume.panel()
        if report.replay.count > 1 { OverviewReplay(weeks: report.replay).panel() }
        RadarPlot(title: "Muscle balance", axes: report.areas, note: "Direct sets a week.").panel()
        sets.panel()
        movement.panel()
        RowPlot(title: "Sets by muscle", rows: report.muscles.map {
            .init(label: $0.muscle.label, value: Double($0.direct), extra: Double($0.indirect), text: "\($0.direct) + \($0.indirect)")
        }, legend: ("Primary", "Secondary")).panel()
    }

    private var volume: some View {
        let items = report.series.enumerated().map { index, week in
            PlotItem(id: index, label: week.start.short, value: week.volume / unit.kilogramsPerUnit, tip: "Week of \(week.start.short): \(unit.total(week.volume)) \(unit.rawValue)")
        }
        return ColumnPlot(title: "Weekly volume", items: items, readout: "This week: \(unit.total(report.series.last?.volume ?? 0)) \(unit.rawValue)",
            highlight: items.count - 1, note: "Weight times reps. Machine and cable sets are left out because stations differ.")
    }

    private var sets: some View {
        let items = report.series.enumerated().map { index, week in
            PlotItem(id: index, label: week.start.short, value: Double(week.sets), tip: "Week of \(week.start.short): \(plural(week.sets, "set"))")
        }
        let average = Double(report.movement.values.reduce(0, +)) / Double(report.weeks)
        return ColumnPlot(title: "Weekly working sets", items: items, readout: "\(average.formatted(.number.precision(.fractionLength(0...1)))) a week on average",
            highlight: items.count - 1)
    }

    private var movement: some View {
        let total = max(1, report.movement.values.reduce(0, +))
        let groups = MovementGroup.allCases.filter { $0 != .other || report.movement[$0] != nil }
        return RowPlot(title: "Push, pull and legs", rows: groups.map { group in
            let count = report.movement[group] ?? 0
            return .init(label: group.rawValue, value: Double(count), text: "\(Int((100 * Double(count) / Double(total)).rounded()))%")
        })
    }
}

private struct OverviewLifts: View {
    let report: OverviewReport
    let unit: WeightUnit

    var body: some View {
        if !report.lifts.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                CardHeading(title: "Estimated 1RM by lift")
                ForEach(report.lifts, content: chart)
            }
            .panel()
        }
        if report.scores.count > 1 {
            let average = report.scores.reduce(0) { $0 + $1.value } / Double(report.scores.count)
            LinePlot(title: "Workout score", points: report.scores.map {
                PlotPoint(date: $0.date, value: $0.value, tip: "\($0.date.short): \(whole($0.value)) of 100")
            }, readout: "\(whole(average)) on average").panel()
        }
    }

    private func chart(_ lift: LiftSeries) -> some View {
        let first = lift.points.first?.value ?? 0, latest = lift.points.last?.value ?? 0, change = latest - first
        return LinePlot(title: lift.name, points: lift.points.map {
            PlotPoint(date: $0.date, value: $0.value / unit.kilogramsPerUnit, tip: "\($0.date.short): \(unit.load($0.value))")
        }, readout: "\(unit.load(latest)) (\(change < 0 ? "−" : "+")\(unit.load(abs(change))))", height: 112)
    }
}

private struct OverviewHabits: View {
    let report: OverviewReport

    var body: some View {
        reps.panel()
        effort.panel()
        days.panel()
        lengths.panel()
    }

    private var reps: some View {
        let common = report.reps.max { $0.count < $1.count }
        return ColumnPlot(title: "Rep ranges", items: bands(report.reps) { "\($0.label) reps: \(plural($0.count, "set"))" },
            readout: common.map { "Most sets: \($0.label) reps" })
    }

    @ViewBuilder private var effort: some View {
        let rated = report.effort.reduce(0) { $0 + $1.count }
        if rated > 0 {
            ColumnPlot(title: "Reps in reserve", items: bands(report.effort) { "\($0.label) in reserve: \(plural($0.count, "set"))" }, readout: plural(rated, "rated set"))
        } else {
            bare("Reps in reserve", "Record RIR or RPE on a set to see how hard you train.")
        }
    }

    private var days: some View {
        let busiest = report.days.max { $0.count < $1.count }
        let items = report.days.enumerated().map { index, day in
            PlotItem(id: index, label: String(day.weekday.label.prefix(3)), value: Double(day.count), tip: "\(day.weekday.label): \(plural(day.count, "workout"))")
        }
        return ColumnPlot(title: "Training days", items: items, readout: busiest.map { "Most often \($0.weekday.label)" })
    }

    @ViewBuilder private var lengths: some View {
        if report.lengths.isEmpty {
            bare("Session length", "Workouts with a recorded duration appear here.")
        } else {
            let average = report.lengths.reduce(0) { $0 + $1.value } / Double(report.lengths.count)
            LinePlot(title: "Session length", points: report.lengths.map {
                PlotPoint(date: $0.date, value: $0.value, tip: "\($0.date.short): \(whole($0.value)) min")
            }, readout: "\(whole(average)) min on average")
        }
    }

    private func bands(_ bands: [StatBand], tip: (StatBand) -> String) -> [PlotItem] {
        bands.enumerated().map { PlotItem(id: $0.offset, label: $0.element.label, value: Double($0.element.count), tip: tip($0.element)) }
    }

    private func bare(_ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { CardHeading(title: title); Hint(hint) }
    }
}
