import SwiftUI

struct TodayWorkoutCard: View {
    let model: TrainingModel
    let workout: TodayWorkout
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let session = workout.session { live(session) }
            else if let slot = workout.slot, let version = workout.version { scheduled(slot, version) }
            else { rest }
        }
        .panel()
        .overlay {
            if workout.session != nil { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.mark, lineWidth: 1).allowsHitTesting(false) }
        }
    }

    @ViewBuilder private func live(_ session: WorkoutSession) -> some View {
        let rows = session.workoutLog?.exercises.flatMap(\.rows) ?? []
        let done = rows.filter { $0.status == .completed }.count
        state("In progress", live: true)
        title(session.plan.name)
        Hint("\(done) of \(rows.count) sets done")
        GoalTrack(fraction: rows.isEmpty ? 0 : Double(done) / Double(rows.count))
        Button("Resume workout") { router.workoutOpen = true }.buttonStyle(PrimaryButton(fullWidth: true))
    }

    @ViewBuilder private var rest: some View {
        state("Nothing scheduled today")
        title("Train anyway?")
        Hint("Pick a routine, or start empty and add lifts as you go.")
        Button("Choose a routine") { router.showRoutines(.routines) }.buttonStyle(PrimaryButton(fullWidth: true))
        startEmpty
    }

    @ViewBuilder private func scheduled(_ slot: ScheduleOccurrence, _ version: RoutineVersion) -> some View {
        state(slot.status == .completed ? "Finished today" : slot.status == .skipped ? "Skipped today" : "Today’s workout")
        title(version.name)
        TodayLiftList(plan: version)
        if slot.status == .planned || slot.status == .rescheduled {
            Button("Start workout") { router.start(model, slot: slot) }.buttonStyle(PrimaryButton(fullWidth: true))
        } else {
            startEmpty
        }
        if workout.more > 0 { Hint("\(workout.more) more scheduled today. See Routines, Schedule.") }
    }

    private var startEmpty: some View {
        Button("Start empty workout") { router.startEmpty(model) }.buttonStyle(SecondaryButton(fullWidth: true))
    }

    private func state(_ text: String, live: Bool = false) -> some View {
        HStack(spacing: 6) {
            if live { Circle().fill(Palette.accent).frame(width: 6, height: 6).accessibilityHidden(true) }
            Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.purple)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.title.weight(.semibold)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

/// Lifts with one tick per working set.
private struct TodayLiftList: View {
    let plan: RoutineVersion
    private let limit = 6

    var body: some View {
        VStack(spacing: 0) {
            ForEach(plan.exercises.prefix(limit)) { row in
                line(row).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
                    .accessibilityElement(children: .combine)
            }
            if plan.exercises.count > limit {
                Hint("\(plan.exercises.count - limit) more").padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
            }
        }
    }

    private func line(_ row: PlannedExercise) -> some View {
        let name = Text(row.variant.exercise.name).font(.subheadline).foregroundStyle(Palette.text)
        let sets = row.workingSets.reduce(0) { $0 + $1.sets }
        let reps = row.workingSets.lazy.compactMap(\.reps).first.map { "\($0.label) reps" } ?? ""
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                name.lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                ticks(sets)
                Text(reps).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1).fixedSize().frame(minWidth: 68, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 5) {
                name.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) { ticks(sets); Text(reps).font(.footnote).foregroundStyle(Palette.muted) }
            }
        }
    }

    private func ticks(_ sets: Int) -> some View {
        Entrance(duration: 0.5) { progress in
            HStack(spacing: 3) { ForEach(0..<min(sets, 10), id: \.self) { _ in Rectangle().fill(Palette.mark).frame(width: 5, height: 15) } }
                .scaleEffect(x: progress, anchor: .leading).opacity(progress)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(sets == 1 ? "1 set" : "\(sets) sets")
    }
}

struct TodayVolumeCard: View {
    let facts: [SessionFact]
    let settings: ScheduleSettings?
    let today: WorkoutDate
    let unit: WeightUnit

    var body: some View {
        Group {
            if facts.isEmpty { TodayEmptyCard(title: "Weekly volume", text: "Your first finished workout starts this chart.") } else {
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
struct TodayDials: View {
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

struct TodayTrendCard: View {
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
                TodayEmptyCard(title: "Strength trend", text: "Log a free-weight lift for 1–10 reps to begin a trend.")
            }
        }
        .panel()
    }
}

struct TodayRecordsCard: View {
    let records: [PersonalRecord]
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        Group {
            if records.isEmpty { TodayEmptyCard(title: "Latest records", text: "Beat a previous best and it shows up here.") } else {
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

struct TodayCheckInCard: View {
    let model: TrainingModel
    let weights: [DatedValue]
    let today: WorkoutDate
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            bodyweight
            Rectangle().fill(Palette.border).frame(height: 1)
            readiness
        }
        .panel()
    }

    private var bodyweight: some View {
        let weight = model.bodyweight(on: today)
        let previous = weights.last { $0.date < today }
        let note = weight != nil ? "Logged today" : previous.map { "Average on \($0.date.short): \(unit.display($0.value)) \(unit.rawValue)" } ?? "No readings yet"
        return VStack(alignment: .leading, spacing: 8) {
            CardHeading(title: "Bodyweight")
            HeroNumber(value: weight.map { unit.display($0, fractionDigits: 0...1) } ?? "––", unit: unit.rawValue)
            Hint(note)
            Button(weight == nil ? "Log weight" : "Edit") { router.sheet = .bodyweight(today) }.buttonStyle(SecondaryButton())
                .accessibilityLabel(weight == nil ? "Log weight" : "Edit bodyweight")
        }
    }

    private var readiness: some View {
        let entry = model.records.readiness.last { $0.localDate == today }
        return VStack(alignment: .leading, spacing: 8) {
            CardHeading(title: "Readiness")
            if let entry {
                level("Soreness", entry.soreness)
                level("Sleep quality", entry.sleepQuality)
                level("Energy", entry.energy)
                level("Motivation", entry.motivation)
            } else {
                Hint("Rate soreness, sleep, energy and motivation in a few seconds.")
            }
            Button(entry == nil ? "Check in" : "Edit check-in") { router.sheet = .readiness(today) }.buttonStyle(SecondaryButton())
        }
    }

    @ViewBuilder private func level(_ name: String, _ value: Int?) -> some View {
        if let value {
            HStack(spacing: 8) {
                Text(name).font(.footnote).foregroundStyle(Palette.text)
                Spacer(minLength: 0)
                HStack(spacing: 2) { ForEach(1...5, id: \.self) { Rectangle().fill($0 <= value ? Palette.mark : Palette.strong).frame(width: 18, height: 8) } }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("\(name), \(value) of 5")
        }
    }
}

private struct TodayEmptyCard: View {
    let title: String
    let text: String

    var body: some View { VStack(alignment: .leading, spacing: 8) { CardHeading(title: title); Hint(text) } }
}
