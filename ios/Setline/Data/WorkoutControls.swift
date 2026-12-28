import Foundation

/// A set logged last, so another screen can take it back.
struct WorkoutLoggedSet: Codable, Equatable {
    let exerciseID: UUID
    let setID: UUID
}

extension WorkoutSession {
    /// What logging this set would record: the typed values, then the plan, then the last time it was done.
    func proposedInput(for entry: PlannedExercise, row: WorkoutSetRow, in exercise: WorkoutExerciseLog, history: [WorkoutSession], unit: WeightUnit) -> WorkoutSetInput {
        var input = row.input ?? WorkoutSetInput(unit: unit, prescription: row.prescription)
        let measurement = entry.variant.measurement
        func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let needsAmount = measurement.hasAmount && blank(input.amount)
        let needsReps = measurement.repCounting != nil && blank(input.reps)
        guard needsAmount || needsReps else { return input }
        let done = exercise.rows.last { $0.status == .completed && $0.purpose == row.purpose }
        guard let past = done.flatMap({ done in performedSets.first { $0.id == done.id } })
                ?? previousSet(for: entry, row: row, in: exercise, history: history) else { return input }
        let last = WorkoutSetInput(result: past, unit: input.unit)
        func tidy(_ text: String) -> String { measurement.isMachineSetting ? text : WorkoutSetInput.tidy(text) }
        if needsAmount { input.amount = tidy(last.amount); input.rightAmount = last.rightAmount.map(tidy) }
        if needsReps { input.reps = last.reps; input.rightReps = last.rightReps.isEmpty ? last.reps : last.rightReps }
        if last.separateSides == true, needsAmount || needsReps { input.separateSides = true }
        return input
    }

    var lastLogged: WorkoutLoggedSet? {
        performedSets.max { $0.recordedAt < $1.recordedAt }.map { WorkoutLoggedSet(exerciseID: $0.plannedExerciseID, setID: $0.id) }
    }
}

extension WorkoutLog {
    /// Exercises that move together. A superset or circuit stays in one piece.
    static func block(_ id: UUID, groups: [RoutineGroup]) -> Set<UUID> {
        Set(groups.first { $0.exerciseIDs.contains(id) }?.exerciseIDs ?? [id])
    }

    /// Whether another exercise could go first instead.
    func canPostpone(_ id: UUID, groups: [RoutineGroup]) -> Bool {
        let block = Self.block(id, groups: groups)
        return exercises.contains { !block.contains($0.id) && !$0.queued && $0.rows.contains { $0.status == .pending } }
    }

    /// Puts an exercise after everything else, or ahead of the next one to do. Completed work stays where it is.
    mutating func send(_ id: UUID, toEnd: Bool, groups: [RoutineGroup]) {
        let block = Self.block(id, groups: groups)
        let moving = exercises.filter { block.contains($0.id) }
        let next = sequence(groups: groups).first { $0.row.status == .pending && !block.contains($0.exerciseID) }
        var others = exercises.filter { !block.contains($0.id) }
        var slot = others.count
        if !toEnd, let next {
            let neighbours = Self.block(next.exerciseID, groups: groups)
            slot = others.firstIndex { neighbours.contains($0.id) } ?? slot
        }
        others.insert(contentsOf: moving, at: slot)
        exercises = others
    }
}

extension Measurement {
    var isMachineSetting: Bool { if case .machineSetting = self { true } else { false } }
    var hasAmount: Bool { if case .bodyweight = self { false } else { true } }

    /// Whether these values can be logged as they are.
    func accepts(_ input: WorkoutSetInput) -> Bool {
        do {
            let reps = try input.repetitions(for: self)
            let right = try input.performedRightAmount(for: self, reps: reps)
            _ = try input.efforts()
            return accepts(try input.performedAmount(for: self)) && acceptsPerformed(reps: reps, rightAmount: right)
        } catch { return false }
    }
}

extension WorkoutSetInput {
    /// One step up or down on both sides at once.
    func steppedBoth(_ field: LoggerField, by direction: Double, variant: ExerciseVariant, profile: WorkoutLoadProfile?) -> Self? {
        guard let value = stepped(field, by: direction, variant: variant, profile: profile) else { return nil }
        var next = self
        next.set(field, value)
        switch field {
        case .reps:
            if isSided(variant.measurement) { next.rightReps = stepped(.rightReps, by: direction, variant: variant, profile: profile) ?? rightReps }
            else { next.rightReps = value }
        case .amount:
            if let rightAmount, !rightAmount.isEmpty { next.rightAmount = stepped(.rightAmount, by: direction, variant: variant, profile: profile) ?? rightAmount }
        case .rightAmount, .rightReps: break
        }
        return next == self ? nil : next
    }

    /// The load, time or distance in a few characters, such as "185 lb".
    func amountText(_ measurement: Measurement) -> String? {
        guard measurement.hasAmount else { return nil }
        func short(_ text: String) -> String { text.isEmpty ? "–" : measurement.isMachineSetting ? text : Self.tidy(text) }
        var value = short(amount)
        if isSided(measurement), let rightAmount, !rightAmount.isEmpty, rightAmount != amount { value += "/" + short(rightAmount) }
        return switch measurement {
        case .weightReps, .bodyweight: "\(value) \(unit.rawValue)"
        case .addedLoad: "+\(value) \(unit.rawValue)"
        case .assistance: "−\(value) \(unit.rawValue)"
        case .duration: "\(value) s"
        case .distance: "\(value) m"
        case .machineSetting: value
        }
    }

    func repsText(_ measurement: Measurement) -> String? {
        guard measurement.repCounting != nil else { return nil }
        let left = reps.isEmpty ? "–" : reps
        guard isSided(measurement) else { return "\(left) \(left == "1" ? "rep" : "reps")" }
        return "\(left)/\(rightReps.isEmpty ? "–" : rightReps) reps"
    }
}

extension TrainingRepository {
    private struct Place {
        let session: WorkoutSession
        let log: WorkoutLog
        let exercise: WorkoutExerciseLog
        let row: WorkoutSetRow
        let entry: PlannedExercise
        var profile: WorkoutLoadProfile? { log.loadProfiles?[entry.variant.loggingEquipmentKey] }
    }

    private func place(_ setID: UUID) -> Place? {
        guard let session = records.activeSession, let log = session.workoutLog,
              let exercise = log.exercises.first(where: { $0.rows.contains { $0.id == setID } }),
              let row = exercise.rows.first(where: { $0.id == setID }),
              let entry = session.plan.exercises.first(where: { $0.id == exercise.id }) else { return nil }
        return Place(session: session, log: log, exercise: exercise, row: row, entry: entry)
    }

    private func proposed(_ place: Place, unit: WeightUnit) -> WorkoutSetInput {
        place.session.proposedInput(for: place.entry, row: place.row, in: place.exercise, history: records.sessions, unit: unit)
    }

    /// The next set as the Lock Screen shows it.
    func lockScreenSet(_ id: UUID, unit: WeightUnit) -> WorkoutLockSet? {
        guard let place = place(id) else { return nil }
        let input = proposed(place, unit: unit), variant = place.entry.variant
        func canStep(_ field: LoggerField, _ direction: Double) -> Bool {
            input.steppedBoth(field, by: direction, variant: variant, profile: place.profile) != nil
        }
        let amount = input.amountText(variant.measurement), reps = input.repsText(variant.measurement)
        return WorkoutLockSet(id: id, position: place.exercise.position(of: place.row),
            amount: amount.map { WorkoutLockValue(text: $0, canLower: canStep(.amount, -1), canRaise: canStep(.amount, 1)) },
            reps: reps.map { WorkoutLockValue(text: $0, canLower: canStep(.reps, -1), canRaise: canStep(.reps, 1)) },
            canLog: variant.measurement.accepts(input),
            canPostpone: place.log.canPostpone(place.exercise.id, groups: place.session.plan.groups ?? []))
    }

    /// Applies one Lock Screen tap. Each tap names the set it was drawn for, so a second tap on an old button
    /// can't touch a different set. Returns false when the tap no longer fits the workout.
    func performLockAction(_ action: WorkoutLockAction, sessionID: UUID, targetID: UUID, unit: WeightUnit, at date: Date = Date()) throws -> Bool {
        guard let session = records.activeSession, session.id == sessionID, let log = session.workoutLog else { return false }
        let now = max(date, session.performedSets.map(\.recordedAt).max() ?? session.startedAt, session.startedAt)
        if action == .resume {
            try changeWorkout(sessionID, .resume, at: now)
            return true
        }
        guard log.clock?.pausedAt == nil else { return false }
        switch action {
        case .extendRest, .endRest:
            guard log.rest?.setID == targetID else { return action == .endRest }
            try changeWorkout(sessionID, action == .endRest ? .skipRest : .extendRest, at: now)
            return true
        case .undo:
            guard let place = place(targetID) else { return false }
            guard place.row.status == .completed else { return true }
            try changeWorkout(sessionID, .undo(place.exercise.id, targetID), at: now)
            return true
        case .log, .later, .lowerAmount, .raiseAmount, .lowerReps, .raiseReps:
            guard let place = place(targetID) else { return false }
            if place.row.status == .completed { return action == .log }
            guard place.row.status == .pending, !place.exercise.queued else { return false }
            let input = proposed(place, unit: unit)
            let change: WorkoutLogChange
            switch action {
            case .log:
                // The button stays put after logging, so an extra tap would otherwise log the next set too.
                if let last = session.performedSets.map(\.recordedAt).max(), (0..<3).contains(date.timeIntervalSince(last)) { return true }
                try changeWorkout(sessionID, .complete(place.exercise.id, targetID, unit), at: now, completionInput: input)
                return true
            case .later: change = .sendExercise(place.exercise.id, toEnd: true)
            default:
                let field: LoggerField = action == .lowerAmount || action == .raiseAmount ? .amount : .reps
                let direction: Double = action == .raiseAmount || action == .raiseReps ? 1 : -1
                guard let next = input.steppedBoth(field, by: direction, variant: place.entry.variant, profile: place.profile) else { return true }
                change = .editSet(place.exercise.id, targetID, next)
            }
            try changeWorkout(sessionID, change, at: now)
            return true
        case .resume: return true
        }
    }
}
