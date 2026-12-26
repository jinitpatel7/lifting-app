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
        if model.records.currentRoutines.isEmpty {
            state("No workouts yet")
            title("Pick a starting point")
            RoutineStartingPoints()
        } else {
            state("Nothing scheduled today")
            title("Train anyway?")
            Hint("Pick a routine, or start empty and add lifts as you go.")
            Button("Choose a routine") { router.showRoutines(.routines) }.buttonStyle(PrimaryButton(fullWidth: true))
        }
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
            Text(text).font(.footnote.weight(.medium)).foregroundStyle(Palette.purple)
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
        let reps = row.amountLabel ?? ""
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
