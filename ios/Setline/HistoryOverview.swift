import SwiftUI

extension StatMetric {
    var title: String {
        switch self {
        case .frequency: "Workouts"
        case .strength: "Strength"
        case .records: "New records"
        case .duration: "Workout length"
        case .sets: "Total sets"
        case .reps: "Total reps"
        case .volume: "Total volume"
        case .sessionVolume: "Volume per workout"
        case .setsPerWorkout: "Sets per workout"
        case .repsPerSet: "Reps per set"
        case .reserve: "Reps in reserve"
        case .density: "Sets per hour"
        }
    }

    /// One short line for the opened chart, where the title leaves a question.
    var note: String? {
        switch self {
        case .strength: "Median change in estimated 1RM across your most-trained lifts."
        case .volume, .sessionVolume: "Weight times reps. Machine and cable sets are left out because stations differ."
        case .reps: "Both sides count for one-sided work."
        case .density: "Working sets for each hour of active time."
        case .reserve: "Average of the sets you rated."
        default: nil
        }
    }

    func plotted(_ value: Double, unit: WeightUnit) -> Double { self == .volume || self == .sessionVolume ? value / unit.kilogramsPerUnit : value }

    func number(_ value: Double, unit: WeightUnit) -> String {
        let shown = plotted(value, unit: unit)
        switch self {
        case .strength: return (value > 0 ? "+" : "") + "\(value.formatted(.number.precision(.fractionLength(0...1))))%"
        case .sets, .reps, .volume, .sessionVolume, .duration: return shown.formatted(.number.precision(.fractionLength(0)))
        default: return shown.formatted(.number.precision(.fractionLength(0...1)))
        }
    }

    /// What follows a figure. Totals and averages of the same thing read differently.
    func suffix(_ unit: WeightUnit, average: Bool = false) -> String {
        switch self {
        case .frequency: "a week"
        case .records: average ? "a month" : ""
        case .sets, .reps: average ? "a week" : ""
        case .volume, .sessionVolume: unit.rawValue
        case .duration: "min"
        default: ""
        }
    }

    func text(_ value: Double, unit: WeightUnit) -> String { [number(value, unit: unit), suffix(unit)].filter { !$0.isEmpty }.joined(separator: " ") }
}

extension StatTile {
    /// `weekly` heads a total with its weekly average, for screens that have no range control.
    init(_ reading: StatReading, in stats: StatReport, unit: WeightUnit, title: String? = nil, weekly: Bool = false, open: @escaping () -> Void) {
        let metric = reading.metric, average = weekly || !metric.isTotal
        self.init(title: title ?? metric.title, value: metric.number((average ? reading.average : reading.total ?? reading.average) ?? 0, unit: unit),
            // One unfinished week isn't a rate yet.
            suffix: reading.soFar && (metric == .frequency || metric.isTotal && metric != .volume) ? "" : metric.suffix(unit, average: average), points: reading.points, fit: reading.fit, last: reading.last,
            until: stats.end < WorkoutDate(Date()) ? stats.end.short : "Today", change: reading.change,
            leadsWithChange: metric == .strength, soFar: reading.soFar ? stats.monthly ? "This month so far" : "This week so far" : nil,
            plotted: { metric.plotted($0, unit: unit) }, open: open)
    }
}

struct HistoryOverview: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Binding var filter: HistoryFilter
    @Environment(AppRouter.self) private var router
    // The key and values predate "All", so an earlier choice carries over.
    @AppStorage("overviewWeeks") private var range: StatRange = .quarter
    @State private var opened: OpenedStat?

    private struct OpenedStat: Identifiable {
        let metric: StatMetric
        let range: StatRange
        let filter: HistoryFilter
        var id: StatMetric { metric }
    }

    private static let groups: [(String, [StatMetric])] = [("Progress", [.frequency, .strength, .duration, .records]),
        ("Work done", [.sets, .sessionVolume, .volume, .reps]), ("How you train", [.setsPerWorkout, .repsPerSet, .reserve, .density])]

    var body: some View {
        Group {
            if !model.records.sessions.isEmpty { HistoryFilters(model: model, filter: $filter) }
            if model.summary().facts.isEmpty { empty } else {
                SelectionControl(label: "Time range", selection: $range, options: StatRange.allCases, title: \.title)
                let report = model.overview(range, filter: filter)
                if report.facts.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        CardHeading(title: "No workouts in this range")
                        Hint("Pick a longer range or clear the filters.")
                    }
                    .panel()
                } else {
                    // Lazy, so each chart draws in as it scrolls into view.
                    LazyVStack(spacing: 12) {
                        ForEach(Self.groups, id: \.0) { group in tiles(group.0, group.1, report) }
                        OverviewSection(title: "Muscles")
                        OverviewWork(report: report)
                        if report.lifts.contains(where: { $0.points.count > 1 }) || report.scores.count > 1 {
                            OverviewSection(title: "Lifts")
                            OverviewLifts(report: report, unit: unit)
                        }
                        OverviewSection(title: "Habits")
                        OverviewHabits(report: report)
                    }
                    .id(range)
                }
            }
            if !model.records.sessions.isEmpty { WeeklyRecapCard(model: model, unit: unit) }
        }
        .onChange(of: router.historyStat, initial: true) {
            guard let metric = router.historyStat else { return }
            router.historyStat = nil
            // Dashboard tiles show the last three months, unfiltered.
            opened = OpenedStat(metric: metric, range: .quarter, filter: HistoryFilter())
        }
        .background {
            Color.clear.sheet(item: $opened) { StatSheet(model: model, unit: unit, metric: $0.metric, filter: $0.filter, range: $0.range) }
        }
    }

    @ViewBuilder private func tiles(_ title: String, _ metrics: [StatMetric], _ report: OverviewReport) -> some View {
        let readings = metrics.compactMap { report.stats.readings[$0] }
        if !readings.isEmpty {
            OverviewSection(title: title)
            StatGrid {
                ForEach(readings, id: \.metric) { reading in
                    StatTile(reading, in: report.stats, unit: unit) { opened = OpenedStat(metric: reading.metric, range: range, filter: filter) }
                }
            }
        }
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

private struct OverviewSection: View {
    let title: String
    var body: some View {
        Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10).accessibilityAddTraits(.isHeader)
    }
}

/// One statistic at full size: tap the chart to read it, or scroll through every step.
private struct StatSheet: View {
    let model: TrainingModel
    let unit: WeightUnit
    let metric: StatMetric
    let filter: HistoryFilter
    @State var range: StatRange
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let stats = model.overview(range, filter: filter).stats
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    SelectionControl(label: "Time range", selection: $range, options: StatRange.allCases, title: \.title)
                    if let reading = stats.readings[metric] {
                        chart(reading, monthly: stats.monthly).id(range)
                        steps(reading, monthly: stats.monthly)
                    } else {
                        VStack(alignment: .leading, spacing: 4) { CardHeading(title: "Not enough to show"); Hint("Pick a longer range.") }.panel()
                    }
                }
                .padding(16)
            }
            .background(Palette.background).foregroundStyle(Palette.text)
            .navigationTitle(metric.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Palette.accent)
    }

    private func chart(_ reading: StatReading, monthly: Bool) -> some View {
        let running = reading.points.last.flatMap { $0.running ? $0 : nil }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HeroNumber(value: metric.number((reading.total ?? reading.average) ?? 0, unit: unit), unit: reading.soFar && metric == .frequency ? "" : metric.suffix(unit))
                if metric.isTotal, let average = reading.average, !reading.soFar {
                    Text("\(metric.text(average, unit: unit)) \(metric == .records ? "a month" : "a week") on average").font(.subheadline).foregroundStyle(Palette.muted)
                }
                if reading.soFar { Hint(monthly ? "This month so far" : "This week so far") }
                else if metric != .strength, let change = reading.change {
                    HStack(spacing: 6) { ChangeBadge(change: change, since: "the period before"); Text("on the period before").font(.caption).foregroundStyle(Palette.muted).accessibilityHidden(true) }
                }
            }
            LinePlot(title: monthly ? "By month" : "By week", points: reading.points.filter { !$0.running }.map { mark($0, monthly) },
                running: running.map { mark($0, monthly) }, signed: metric == .strength, note: metric.note, height: 260)
        }
        .panel()
    }

    private func mark(_ point: StatPoint, _ monthly: Bool) -> PlotPoint {
        PlotPoint(date: point.date, value: metric.plotted(point.value, unit: unit), tip: "\(label(point, monthly)): \(metric.text(point.value, unit: unit))")
    }

    private func label(_ point: StatPoint, _ monthly: Bool) -> String {
        point.running ? monthly ? "This month so far" : "This week so far"
            : monthly ? point.date.formatted(.dateTime.month(.wide).year()) : "Week of \(point.date.short)"
    }

    private func steps(_ reading: StatReading, monthly: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(reading.points.reversed(), id: \.index) { point in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(label(point, monthly)).font(.subheadline)
                    Spacer(minLength: 6)
                    Text(metric.text(point.value, unit: unit)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).monospacedDigit()
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { if point.index != reading.points.last?.index { Rectangle().fill(Palette.border).frame(height: 1) } }
                .accessibilityElement(children: .combine)
            }
        }
        .panel()
    }
}

/// Everything Overview and Dashboard draw for one range and filter, beside the period before it.
struct OverviewReport {
    let stats: StatReport
    let replay: [MuscleWeek]
    let muscles: [MuscleSetCount]
    let movement: [MovementGroup: Int]
    let areas: [RadarPlot.Axis]
    let reps: [StatBand]
    let effort: [StatBand]
    let days: [(weekday: TrainingWeekday, count: Int)]
    /// The most-trained lifts, cut to the range.
    let lifts: [LiftSeries]
    let scores: [DatedValue]
    var facts: [SessionFact] { stats.facts }

    @MainActor
    init(_ model: TrainingModel, filter: HistoryFilter, range: StatRange, today: WorkoutDate) {
        let data = model.records, settings = data.scheduleSettings
        // The dates are applied to the steps instead, so averages still know when training began.
        var open = filter
        open.from = nil
        open.to = nil
        let trimmed = open.exerciseID != nil || !open.equipment.isEmpty
        let all: [SessionFact], records: [PersonalRecord], strength: [LiftSeries]
        if open == HistoryFilter() {
            let summary = model.summary(on: today)
            (all, records, strength) = (summary.facts, summary.records, summary.lifts)
        } else {
            let profiles = Dictionary(model.library.map { ($0.id, $0.profile) }, uniquingKeysWith: { first, _ in first })
            let found = TrainingStats.facts(data, filter: open) { profiles[$0] ?? nil }
            // A workout that planned the lift but never did it isn't a workout for that lift.
            all = trimmed ? found.filter { !$0.sets.isEmpty } : found
            records = TrainingStats.recordTimeline(data, filter: open)
            strength = TrainingStats.strength(data, filter: open)
        }
        let stats = StatReport(all, records: records, range: range, today: today, settings: settings, from: filter.from, to: filter.to, trimmed: trimmed)
        self.stats = stats
        let facts = stats.facts, start = filter.from.map { max($0, stats.start) } ?? stats.start
        let weeks = TrainingStats.weekStart(stats.start, settings: settings).distance(to: stats.end) / 7 + 1
        replay = TrainingStats.muscleWeeks(facts, count: min(weeks, 26), today: stats.end, settings: settings)
        muscles = TrainingStats.muscles(facts)
        movement = TrainingStats.movement(facts)
        areas = zip(TrainingStats.areaBalance(stats.settled, weeks: stats.weeks), TrainingStats.areaBalance(stats.prior, weeks: stats.priorWeeks)).map {
            RadarPlot.Axis(label: $0.label, value: $0.value, previous: $1.value)
        }
        reps = TrainingStats.repBands(facts)
        effort = TrainingStats.effortBands(facts)
        days = TrainingStats.weekdays(facts, start: settings?.weekStart ?? .monday)
        lifts = facts.isEmpty ? [] : Array(strength.map { lift in
            LiftSeries(id: lift.id, name: lift.name, points: lift.points.filter { $0.date >= start && $0.date <= stats.end })
        }.filter { !$0.points.isEmpty }.sorted { $0.points.count > $1.points.count }.prefix(6))
        let sessions = Dictionary(data.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let weights = data.scoreWeights ?? WorkoutScoreWeights()
        scores = facts.compactMap { fact in
            guard case .available(let score) = PrescribedWorkoutScore.assessment(sessions[fact.id], weights: weights).availability else { return nil }
            return DatedValue(date: fact.date, value: Double(score))
        }
    }
}

extension LiftSeries {
    /// Latest against first in the series. Nil for a single reading.
    var change: StatChange? { points.count > 1 ? points.first.flatMap { first in points.last.map { StatChange(now: $0.value, before: first.value) } } : nil }
}

private func whole(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
private func plural(_ count: Int, _ word: String) -> String { "\(count.formatted()) \(word)\(count == 1 ? "" : "s")" }

private struct OverviewWork: View {
    let report: OverviewReport

    var body: some View {
        RadarPlot(title: "Muscle balance", axes: report.areas, note: "Direct sets a week.").panel()
        if report.replay.count > 1 { OverviewReplay(weeks: report.replay).panel() }
        RowPlot(title: "Sets by muscle", rows: report.muscles.map {
            .init(label: $0.muscle.label, value: Double($0.direct), extra: Double($0.indirect), text: "\($0.direct) + \($0.indirect)")
        }, legend: ("Primary", "Secondary")).panel()
        movement.panel()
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
        let lifts = report.lifts.filter { $0.points.count > 1 }
        if !lifts.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                CardHeading(title: "Estimated 1RM by lift")
                ForEach(lifts, content: chart)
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
        LinePlot(title: lift.name, points: lift.points.map {
            PlotPoint(date: $0.date, value: $0.value / unit.kilogramsPerUnit, tip: "\($0.date.short): \(unit.load($0.value))")
        }, readout: unit.load(lift.points.last?.value ?? 0), change: lift.change, height: 112)
    }
}

private struct OverviewHabits: View {
    let report: OverviewReport

    var body: some View {
        reps.panel()
        effort.panel()
        days.panel()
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

    private func bands(_ bands: [StatBand], tip: (StatBand) -> String) -> [PlotItem] {
        bands.enumerated().map { PlotItem(id: $0.offset, label: $0.element.label, value: Double($0.element.count), tip: tip($0.element)) }
    }

    private func bare(_ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { CardHeading(title: title); Hint(hint) }
    }
}
