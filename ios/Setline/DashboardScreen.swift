import SwiftUI

/// Training at a glance: volume, streak, last score, strength trend and records.
struct DashboardScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    /// Redraws on return to the app, so the numbers follow the date.
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let _ = scenePhase
        let today = WorkoutDate(Date()), summary = model.summary(on: today)
        PageHeading(title: "Dashboard")
        DashboardVolumeCard(facts: summary.facts, settings: model.records.scheduleSettings, today: today, unit: unit)
        DashboardDials(streak: summary.streak, records: model.records)
        DashboardTrendCard(lift: summary.lifts.first, unit: unit)
        DashboardRecordsCard(records: summary.records, unit: unit)
    }
}

private struct DashboardVolumeCard: View {
    let facts: [SessionFact]
    let settings: ScheduleSettings?
    let today: WorkoutDate
    let unit: WeightUnit

    var body: some View {
        Group {
            if facts.isEmpty { DashboardEmptyCard(title: "Weekly volume", text: "Your first finished workout starts this chart.") } else {
                let weeks = TrainingStats.weekly(facts, count: 8, today: today, settings: settings)
                ColumnPlot(title: "Weekly volume", items: weeks.enumerated().map { index, week in
                    PlotItem(id: index, label: week.start.short, value: week.volume / unit.kilogramsPerUnit,
                             tip: "Week of \(week.start.short): \(unit.total(week.volume)) \(unit.rawValue)")
                }, readout: "This week: \(unit.total(weeks.last?.volume ?? 0)) \(unit.rawValue)", highlight: weeks.count - 1)
            }
        }
        .panel()
    }
}

/// Streak and last score, side by side until the text gets too large for it.
private struct DashboardDials: View {
    let streak: TrainingStreak
    let records: TrainingRecords
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            streakCard.panel()
            scoreCard.panel()
        } else {
            HStack(spacing: 12) {
                streakCard.frame(maxHeight: .infinity, alignment: .top).panel()
                scoreCard.frame(maxHeight: .infinity, alignment: .top).panel()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeading(title: "Streak")
            Spacer(minLength: 0)
            Entrance { HeroNumber(value: $0 < 1 ? "0" : "\(streak.current)", unit: streak.current == 1 ? "week" : "weeks") }
            Spacer(minLength: 0)
            GoalPips(done: streak.thisWeek, total: streak.goal)
            Hint("\(streak.thisWeek) of \(streak.goal) workouts this week")
        }
    }

    private var scoreCard: some View {
        let last = WorkoutHistory.filtered(records.sessions).first { $0.completedAt != nil }
        let score = PrescribedWorkoutScore.assessment(last, weights: records.scoreWeights ?? WorkoutScoreWeights())
        var value: Int?, note = ""
        switch score.availability {
        case .available(let points):
            value = points
            note = last.map { "\($0.plan.name), \($0.localDate.short)" } ?? ""
        case .unavailable(let reason): note = reason
        }
        return VStack(alignment: .leading, spacing: 8) {
            CardHeading(title: "Last workout score")
            Spacer(minLength: 0)
            ScoreGauge(value: value, label: value.map { "Workout score \($0) / 100" } ?? "No score yet").frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            Hint(note)
        }
    }
}

private struct DashboardTrendCard: View {
    let lift: LiftSeries?
    let unit: WeightUnit

    var body: some View {
        Group {
            if let lift, let last = lift.points.last {
                let points = Array(lift.points.suffix(16)), change = last.value - points[0].value
                LinePlot(title: lift.name, points: points.map {
                    PlotPoint(date: $0.date, value: $0.value / unit.kilogramsPerUnit, tip: "\($0.date.short): \(unit.load($0.value))")
                }, readout: unit.load(last.value) + (points.count > 1 ? " (\(change < 0 ? "−" : "+")\(unit.load(abs(change))))" : ""),
                note: "Estimated 1RM for your most-trained lift.")
            } else {
                DashboardEmptyCard(title: "Strength trend", text: "Log a free-weight lift for 1–10 reps to begin a trend.")
            }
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
