import SwiftUI

/// Training at a glance: this week, strength, muscles, averages, then the last score and records.
struct DashboardScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    /// Redraws on return to the app, so the numbers follow the date.
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let _ = scenePhase
        let today = WorkoutDate(Date()), summary = model.summary(on: today), report = model.overview(.quarter, on: today)
        DashboardWeekCard(streak: summary.streak, often: report.stats.readings[.frequency])
        DashboardStrengthCard(report: report, unit: unit)
        DashboardMusclesCard(pace: TrainingStats.areaPace(summary.facts, today: today, settings: model.records.scheduleSettings))
        DashboardAverages(report: report, unit: unit)
        DashboardScoreCard(records: model.records)
        DashboardRecordsCard(records: summary.records, unit: unit)
    }
}

/// Workouts against the goal, with the streak and the usual pace under it.
private struct DashboardWeekCard: View {
    let streak: TrainingStreak
    let often: StatReading?
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeading(title: "This week")
            HeroNumber(value: "\(streak.thisWeek)", unit: "of \(streak.goal) workouts")
            GoalPips(done: streak.thisWeek, total: streak.goal)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                figure("Streak", "\(streak.current)", streak.current == 1 ? "day" : "days")
                if let often, let average = often.average, !often.soFar {
                    Button { router.showStat(.frequency) } label: {
                        HStack {
                            figure("Average", StatMetric.frequency.number(average, unit: .kg), "a week")
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens the chart")
                }
            }
            .padding(.top, 12).overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        }
        .panel()
    }

    private func figure(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title2.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                Text(unit).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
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

private struct DashboardScoreCard: View {
    let records: TrainingRecords

    var body: some View {
        let last = WorkoutHistory.filtered(records.sessions).first { $0.completedAt != nil }
        let score = PrescribedWorkoutScore.assessment(last, weights: records.scoreWeights ?? WorkoutScoreWeights())
        var value: Int?, note = ""
        switch score.availability {
        case .available(let points):
            value = points
            note = last.map { "\($0.plan.name), \($0.localDate.short)" } ?? ""
        case .unavailable(let reason): note = reason
        }
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) { CardHeading(title: "Last workout score"); Hint(note) }.frame(maxWidth: .infinity, alignment: .leading)
            ScoreGauge(value: value, label: value.map { "Workout score \($0) / 100" } ?? "No score yet").frame(width: 130)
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
