import SwiftUI

/// One exercise. Setups of the same exercise stay separate inside it.
private struct LiftEntry: Identifiable {
    let id: UUID
    let name: String
    var series: [ExerciseAnalytics]
    var count: Int

    /// Most logged first.
    static func index(_ all: [ExerciseAnalytics]) -> [LiftEntry] {
        var lifts: [UUID: LiftEntry] = [:]
        for series in all {
            let exercise = series.row.variant.exercise
            lifts[exercise.id, default: LiftEntry(id: exercise.id, name: exercise.name, series: [], count: 0)].series.append(series)
            lifts[exercise.id]?.count += series.points.count
        }
        return lifts.values.map { lift in
            var lift = lift
            lift.series.sort { $0.points.count > $1.points.count }
            return lift
        }.sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }
}

private enum LiftSets: String, CaseIterable, Identifiable {
    case working = "Working sets", warmUp = "Warm-ups"
    var id: Self { self }
}

struct HistoryLifts: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @SceneStorage("liftChoice") private var choice = ""
    @State private var sets = LiftSets.working
    @State private var settingsOpen = false

    var body: some View {
        let settings = model.records.analyticsSettings ?? AnalyticsSettings()
        let lifts = LiftEntry.index(WorkoutAnalytics.exercises(model.records, filter: HistoryFilter(),
            purpose: sets == .working ? .working : .warmUp, settings: settings))
        VStack(spacing: 12) {
            if let lift = lifts.first(where: { $0.id.uuidString == choice }) ?? lifts.first {
                LiftPage(model: model, unit: unit, settings: settings, working: sets == .working, lifts: lifts, lift: lift, choice: $choice)
                kinds
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    CardHeading(title: sets == .working ? "No lifts logged yet" : "No warm-ups logged yet")
                    if sets == .working { Hint("Finish a workout and each lift gets its own page here.") } else { kinds }
                }.panel()
            }
            Button { settingsOpen = true } label: { Label("Chart settings", systemImage: "slider.horizontal.3") }
                .buttonStyle(SecondaryButton(fullWidth: true))
        }
        .onAppear { focus() }
        .onChange(of: router.historyLift) { focus() }
        .sheet(isPresented: $settingsOpen) { AnalyticsSettingsSheet(model: model, settings: settings) }
    }

    private var kinds: some View {
        SelectionControl(label: "Set type", selection: $sets, options: LiftSets.allCases, title: \.rawValue)
    }

    private func focus() {
        #if DEBUG
        // Screenshots: -openLift "Pull-Up"
        if let name = UserDefaults.standard.string(forKey: "openLift"), let id = model.library.first(where: { $0.name == name })?.id { choice = id.uuidString }
        #endif
        guard let id = router.historyLift else { return }
        choice = id.uuidString
        sets = .working
        router.historyLift = nil
    }
}

private struct LiftPage: View {
    let model: TrainingModel
    let unit: WeightUnit
    let settings: AnalyticsSettings
    let working: Bool
    let lifts: [LiftEntry]
    let lift: LiftEntry
    @Binding var choice: String
    @SceneStorage("liftRange") private var range = LiftRange.half
    @State private var setup: HistoryVariantKey?

    var body: some View {
        let series = lift.series.first { $0.id == setup } ?? lift.series[0]
        let reading = LiftReading(series: series, range: range, settings: settings, unit: unit, today: WorkoutDate(Date()))
        picker(series)
        Group {
            LiftHero(model: model, unit: unit, lift: lift.id, name: lift.name, reading: reading)
            LiftTiles(reading: reading, unit: unit)
            ForEach(reading.shown.filter { $0 != reading.lead }) { metric in
                LiftTrend(reading: reading, metric: metric, unit: unit).panel()
            }
            if working { LiftSetCharts(model: model, unit: unit, lift: lift.id, name: lift.name, reading: reading) }
        }
        .id("\(lift.id) \(series.id.hashValue) \(range.rawValue) \(working)")
    }

    private func picker(_ series: ExerciseAnalytics) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LiftMenu(label: "Exercise", value: lift.name) {
                Picker("Exercise", selection: Binding(get: { lift.id }, set: { pick($0) })) {
                    ForEach(lifts) { Text($0.name).tag($0.id) }
                }
            }
            if lift.series.count > 1 {
                LiftMenu(label: "Setup", value: series.row.historyEquipmentName) {
                    Picker("Setup", selection: Binding(get: { series.id }, set: { setup = $0 })) {
                        ForEach(lift.series) { Text($0.row.historyEquipmentName).tag($0.id) }
                    }
                }
            }
            SelectionControl(label: "Time range", selection: $range, options: LiftRange.allCases, title: \.title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { ForEach(lifts.prefix(6)) { chip($0) } }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("Most trained lifts")
        }
        .panel()
    }

    private func chip(_ item: LiftEntry) -> some View {
        let selected = item.id == lift.id, shape = RoundedRectangle(cornerRadius: panelRadius)
        return Button { pick(item.id) } label: {
            Text(item.name).font(.subheadline).lineLimit(1).padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(selected ? Palette.ink : Palette.text)
                .background(selected ? Palette.lavender : .clear, in: shape)
                .overlay { shape.strokeBorder(selected ? Palette.mark : Palette.border) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pick(_ id: UUID) { choice = id.uuidString; setup = nil }
}

/// A large boxed menu, for the one choice that drives a page.
private struct LiftMenu<Options: View>: View {
    let label: String
    let value: String
    @ViewBuilder let options: () -> Options

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(Palette.muted).accessibilityHidden(true)
            Menu(content: options) {
                HStack {
                    Text(value).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 48)
                .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.line) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("\(label), \(value)")
        }
    }
}

/// Everything the page shows for one setup in one time range.
struct LiftReading {
    let series: ExerciseAnalytics
    let unit: WeightUnit
    let today: WorkoutDate
    let from: WorkoutDate?
    let points: [AnalyticsPoint]
    let shown: [AnalyticsMetric]
    let lead: AnalyticsMetric?
    let latest: Double?
    /// The first reading in the range, when there is a later one to compare.
    let first: DatedValue?
    /// Every reading of the lead metric, whatever the range, so a year ago stays in reach.
    let history: [DatedValue]

    init(series: ExerciseAnalytics, range: LiftRange, settings: AnalyticsSettings, unit: WeightUnit, today: WorkoutDate) {
        self.series = series
        self.unit = unit
        self.today = today
        let start = range.start(before: today)
        from = start
        let points = series.points.filter { point in start.map { point.date >= $0 } ?? true }
        self.points = points
        let shown = AnalyticsMetric.allCases.filter { metric in settings.visible.contains(metric) && points.contains { $0.values[metric] != nil } }
        self.shown = shown
        lead = [AnalyticsMetric.estimate, .load, .duration, .distance, .reps].first(where: shown.contains)
        history = lead.map { lead in series.points.compactMap { point in point.values[lead].map { DatedValue(date: point.date, value: $0) } } } ?? []
        let ranged = history.filter { reading in start.map { reading.date >= $0 } ?? true }
        latest = ranged.last?.value
        first = ranged.count > 1 ? ranged.first : nil
    }

    func name(_ metric: AnalyticsMetric) -> String {
        switch metric {
        case .volume: return "Volume per workout"
        case .reps: return "Reps per workout"
        case .load:
            switch series.row.variant.measurement {
            case .assistance: return "Assistance"
            case .addedLoad: return "Added load"
            case .weightReps(.perDumbbell, _): return "Load per dumbbell"
            default: return "Top load"
            }
        default: return metric.rawValue
        }
    }

    /// The change across the selected range.
    var rangeChange: ChangeBadge? {
        guard let first, let lead, let latest else { return nil }
        return ChangeBadge(metric: lead, now: latest, before: first.value, unit: unit, since: first.date.short)
    }
}

private struct LiftHero: View {
    let model: TrainingModel
    let unit: WeightUnit
    let lift: UUID
    let name: String
    let reading: LiftReading
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            title
            if let lead = reading.lead {
                LiftTrend(reading: reading, metric: lead, unit: unit, leading: true,
                    target: lead == .estimate ? goal.map { PlotTarget(value: lead.plotted($0, unit: unit), label: "Goal") } : nil)
                ProgressBadges(points: reading.history) { ChangeBadge(metric: lead, now: $0, before: $1, unit: unit, since: $2) }
            } else {
                Hint(reading.points.isEmpty ? "Nothing logged in this range. Pick a longer one." : "Turn on a chart in Chart settings.")
            }
        }
        .panel()
    }

    private var goal: Double? { model.records.goals?.first { $0.kind == .strength && $0.exerciseID == lift }?.target }

    private var title: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            if let profile = reading.series.row.variant.exercise.profile ?? model.profile(lift) {
                MiniMuscleMap(involvement: MuscleInvolvement([profile]), height: 112)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(name).font(.title2.weight(.semibold)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Hint(reading.series.row.historyEquipmentName)
                notice
                Button("Progression rules") { router.sheet = .progression(nil) }.buttonStyle(SecondaryButton())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var notice: some View {
        switch reading.series.plateau {
        case .flag(_, let count): badge("Possible plateau over \(count) workouts")
        case .deload: badge("Deload week")
        case nil: EmptyView()
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Palette.accent).padding(.horizontal, 8).padding(.vertical, 5)
            .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
    }
}

/// Totals draw as columns, peaks as a line.
private struct LiftTrend: View {
    let reading: LiftReading
    let metric: AnalyticsMetric
    let unit: WeightUnit
    var leading = false
    var target: PlotTarget? = nil

    var body: some View {
        let known = reading.points.compactMap { point in point.values[metric].map { (point: point, value: $0) } }
        let best = known.map(\.value).max() ?? 0
        let title = reading.name(metric)
        let readout = leading ? metric.liftText(reading.latest ?? 0, unit: unit) : "Best: " + metric.liftText(best, unit: unit)
        if metric == .volume || metric == .reps {
            ColumnPlot(title: title, items: known.enumerated().map { index, item in
                PlotItem(id: index, label: item.point.date.short, value: metric.plotted(item.value, unit: unit), tip: tip(item.point, item.value))
            }, readout: readout, highlight: known.count - 1, height: leading ? 240 : 150, trend: true)
        } else {
            LinePlot(title: title, points: known.map { PlotPoint(date: $0.point.date, value: metric.plotted($0.value, unit: unit), tip: tip($0.point, $0.value)) },
                readout: readout, target: target, note: metric == .estimate ? "From sets of 1–10 reps." : nil, height: leading ? 240 : 150)
        }
    }

    private func tip(_ point: AnalyticsPoint, _ value: Double) -> String {
        "\(point.date.short): \(metric.liftText(value, unit: unit))" + (point.events.isEmpty ? "" : " (\(point.events.joined(separator: ", ")))")
    }
}

private struct LiftTiles: View {
    let reading: LiftReading
    let unit: WeightUnit

    var body: some View {
        let gap = reading.series.points.last.map { $0.date.distance(to: reading.today) } ?? 0
        let heaviest = reading.series.records.heaviest
        ReadingGrid {
            if let lead = reading.lead, let latest = reading.latest {
                ReadingTile(label: reading.name(lead), value: number(lead, latest), suffix: lead.liftSuffix(unit),
                    note: reading.first.map { "Since \($0.date.short)" } ?? "First result in this range", change: reading.rangeChange)
            }
            if let heaviest {
                ReadingTile(label: "Heaviest set", value: unit.liftNumber(heaviest.load), suffix: unit.rawValue, note: "\(heaviest.reps) reps on \(heaviest.date.short)")
            }
            ReadingTile(label: "Workouts", value: "\(reading.points.count)", note: "\(reading.series.points.count) all time")
            ReadingTile(label: "Last trained", value: gap <= 0 ? "Today" : "\(gap)", suffix: gap <= 0 ? "" : gap == 1 ? "day" : "days",
                note: reading.series.points.last?.date.short)
            if (reading.latest == nil) != (heaviest == nil) { Palette.surface.accessibilityHidden(true) }
        }
    }

    private func number(_ metric: AnalyticsMetric, _ value: Double) -> String {
        switch metric {
        case .load, .estimate: unit.liftNumber(value)
        case .volume: unit.total(value)
        default: value.formatted(.number.precision(.fractionLength(0)))
        }
    }
}

private struct LiftSetCharts: View {
    let model: TrainingModel
    let unit: WeightUnit
    let lift: UUID
    let name: String
    let reading: LiftReading

    var body: some View {
        let pairs = TrainingStats.setPairs(model.records, key: reading.series.id, from: reading.from)
        let best = pairs.max { ($0.load, $0.reps) < ($1.load, $1.reps) }
        let bests = Dictionary(pairs.map { ($0.reps, $0) }, uniquingKeysWith: { $0.load > $1.load ? $0 : $1 }).values.sorted { $0.reps < $1.reps }
        let records = model.summary().records.filter { $0.exerciseID == lift && $0.equipment == reading.series.row.historyEquipmentName }
        if let best, bests.count > 1 {
            ColumnPlot(title: "Best load at each rep count", items: bests.map { pair in
                PlotItem(id: pair.reps, label: "\(pair.reps)", value: pair.load / unit.kilogramsPerUnit, tip: "\(pair.reps) reps: \(unit.liftLoad(pair.load))")
            }, readout: "Heaviest: \(unit.liftLoad(best.load)) × \(best.reps)").panel()
        }
        if pairs.count > 1 {
            BubblePlot(title: "Every set", bubbles: pairs.map { pair in
                BubblePlot.Bubble(load: pair.load / unit.kilogramsPerUnit, reps: pair.reps, count: pair.count, best: pair.id == best?.id,
                    tip: "\(unit.liftLoad(pair.load)) × \(pair.reps): \(pair.count) \(pair.count == 1 ? "set" : "sets"), last \(pair.last.short)")
            }, readout: "\(pairs.reduce(0) { $0 + $1.count }) sets", note: "Load across, reps up. Bigger dots are pairs you hit more often.").panel()
        }
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardHeading(title: "Records")
                RecordList(records: records, unit: unit, limit: 5, single: true)
            }.panel()
        }
        ForecastHitRate(records: model.records, name: name)
    }
}
