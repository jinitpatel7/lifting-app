import Foundation

/// Which exercise and set the logger was showing. Saved so a relaunch returns to the same place.
struct LoggerPlace: Codable, Equatable {
    var sessionID: UUID
    var exerciseID: UUID? = nil
    var setID: UUID? = nil
}

/// The exercise and set on screen. It follows the planned order until another one is picked.
struct LoggerFocus {
    let open: [WorkoutExerciseLog]
    let queued: [WorkoutExerciseLog]
    let next: WorkoutSequenceItem?
    let exercise: WorkoutExerciseLog?
    let row: WorkoutSetRow?

    init(log: WorkoutLog, plan: RoutineVersion, place: LoggerPlace? = nil) {
        let known = Set(plan.exercises.map(\.id))
        let open = log.exercises.filter { !$0.queued && known.contains($0.id) }
        let next = log.sequence(groups: plan.groups ?? []).first { $0.row.status == .pending }
        let exercise = open.first { $0.id == place?.exerciseID } ?? open.first { $0.id == next?.exerciseID } ?? open.last
        self.open = open
        self.next = next
        self.exercise = exercise
        queued = log.exercises.filter(\.queued).sorted { ($0.queuedAt ?? .distantPast) < ($1.queuedAt ?? .distantPast) }
        row = exercise?.rows.first { $0.id == place?.setID } ?? (next?.exerciseID == exercise?.id ? next?.row : nil)
            ?? exercise?.rows.first { $0.status == .pending } ?? exercise?.rows.last
    }
}

enum LoggerField { case amount, rightAmount, reps, rightReps }

extension WorkoutExerciseLog {
    /// Warm-ups and working sets count separately.
    func number(of row: WorkoutSetRow) -> Int { (rows.filter { $0.purpose == row.purpose }.firstIndex { $0.id == row.id } ?? 0) + 1 }
    func name(of row: WorkoutSetRow) -> String { (row.purpose == .warmUp ? "Warm-up " : "Set ") + String(number(of: row)) }
    /// The set's place among its kind, such as "Set 2 of 4".
    func position(of row: WorkoutSetRow) -> String { "\(name(of: row)) of \(rows.filter { $0.purpose == row.purpose }.count)" }
    var completed: Int { rows.filter { $0.status == .completed }.count }
}

extension WorkoutSetInput {
    static func number(_ text: String) -> Double? {
        let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
        return value.flatMap { $0.isFinite ? $0 : nil }
    }

    static func text(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...5)))
    }

    /// Converted loads carry long decimals. The field shows a clean number and the exact value stays until it is edited.
    static func tidy(_ text: String) -> String {
        guard let point = text.firstIndex(of: "."), let value = Double(text) else { return text }
        guard text.distance(from: point, to: text.endIndex) > 3 || text.hasSuffix(".0") else { return text }
        let quarter = (value * 4).rounded() / 4
        return Self.text(abs(value - quarter) < 0.03 ? quarter : (value * 10).rounded() / 10)
    }

    func text(_ field: LoggerField) -> String {
        switch field {
        case .amount: amount
        case .rightAmount: rightAmount ?? ""
        case .reps: reps
        case .rightReps: rightReps
        }
    }

    mutating func set(_ field: LoggerField, _ value: String) {
        switch field {
        case .amount: amount = value
        case .rightAmount: rightAmount = value
        case .reps: reps = value
        case .rightReps: rightReps = value
        }
    }

    /// Whether the left and right sides are entered separately.
    func isSided(_ measurement: Measurement) -> Bool {
        switch measurement.repCounting {
        case .separateSides: true
        case .total: false
        case .perSide, nil: separateSides == true
        }
    }

    /// The value one tap up or down. Nil when the saved plates have no load in that direction.
    func stepped(_ field: LoggerField, by direction: Double, variant: ExerciseVariant, profile: WorkoutLoadProfile?) -> String? {
        let physical: Bool
        switch variant.measurement {
        case .weightReps, .addedLoad, .assistance: physical = true
        default: physical = false
        }
        let value = Self.number(text(field)) ?? (field == .rightAmount && physical ? Self.number(amount) : nil) ?? 0
        let ratio = profile.map { unit.kilogramsPerUnit / $0.unit.kilogramsPerUnit } ?? 1
        if field == .amount || field == .rightAmount, variant.usesPlateCalculator, let profile, profile.bar != nil {
            guard let options = try? profile.options(for: value * ratio) else { return nil }
            return (direction > 0 ? options.upper : options.lower).map { Self.text($0 / ratio) }
        }
        let step: Double
        if field == .reps || field == .rightReps { step = 1 }
        else if variant.measurement == .duration || variant.measurement == .distance { step = 5 }
        else if physical { step = profile?.increment.map { $0 / ratio } ?? (unit == .lb ? 5 : 2.5) }
        else { return nil }
        return Self.text(max(0, value + step * direction))
    }
}

extension WorkoutSession {
    /// The same set from the repeated workout, or from the latest workout with this exercise setup.
    func previousSet(for entry: PlannedExercise, row: WorkoutSetRow, in exercise: WorkoutExerciseLog, history: [WorkoutSession]) -> PerformedSet? {
        let index = exercise.number(of: row) - 1
        let finished = history.filter { $0.completedAt != nil }.sorted { $0.startedAt > $1.startedAt }
        let reference = finished.first { $0.id == referenceSessionID }
        let older = finished.filter { $0.id != referenceSessionID && $0.startedAt <= startedAt }
        for prior in (reference.map { [$0] } ?? []) + older {
            let entries = prior.plan.exercises.filter { $0.variant.key == entry.variant.key }
            guard let match = entries.first(where: { $0.id == entry.id }) ?? entries.first else { continue }
            let isReference = prior.id == referenceSessionID
            if let logged = prior.workoutLog?.exercises.first(where: { $0.id == match.id }) {
                let rows = logged.rows.filter { $0.purpose == row.purpose }
                if rows.indices.contains(index), let result = prior.performedSets.first(where: { $0.id == rows[index].id }) { return result }
            } else {
                let results = prior.performedSets.filter { $0.plannedExerciseID == match.id && ($0.purpose ?? .working) == row.purpose }.sorted { $0.order < $1.order }
                if results.indices.contains(index) { return results[index] }
            }
            if isReference { return nil }
        }
        return nil
    }

    /// The plan with one exercise replaced. Logged sets stay with the old exercise, whose remaining sets are then skipped.
    func swapping(_ id: UUID, for variant: ExerciseVariant) -> (exercises: [PlannedExercise], added: UUID, skipsOld: Bool)? {
        guard let index = plan.exercises.firstIndex(where: { $0.id == id }) else { return nil }
        let old = plan.exercises[index], rows = workoutLog?.exercises.first { $0.id == id }?.rows ?? []
        let logged = performedSets.contains { $0.plannedExerciseID == id }
        func block(_ plan: SetPrescription) -> SetPrescription {
            var result = SetPrescription(sets: plan.sets, restSeconds: plan.restSeconds)
            if variant.measurement.repCounting != nil { result.reps = plan.reps }
            return result
        }
        var exercises = plan.exercises
        if !logged {
            exercises[index] = PlannedExercise(id: id, variant: variant, prescription: block(old.prescription),
                warmUps: old.warmUps?.map(block), additionalWorkingSets: old.additionalWorkingSets?.map(block))
            return (exercises, id, false)
        }
        var work = block(old.prescription)
        work.sets = max(1, rows.filter { $0.status == .pending && $0.purpose == .working }.count)
        let entry = PlannedExercise(variant: variant, prescription: work)
        // A superset stays together, so the replacement goes after its last member.
        let group = plan.groups?.first { $0.exerciseIDs.contains(id) }
        let last = exercises.lastIndex { $0.id == id || group?.exerciseIDs.contains($0.id) == true } ?? index
        exercises.insert(entry, at: last + 1)
        return (exercises, entry.id, true)
    }
}

/// Set-by-set targets for the open workout, with any suggested change applied.
struct LoggerSuggestion {
    let suggestion: ProgressionSuggestion
    let planned: [SetPrescription]
    let targets: [SetPrescription]
    /// The first set whose target differs from the plan.
    let changed: Int?

    init?(_ row: PlannedExercise, in version: RoutineVersion, records: TrainingRecords) {
        let suggestion = ExerciseProgression.suggest(row, in: version, records: records)
        guard version.revision > 0, suggestion.action != .off else { return nil }
        func single(_ blocks: [SetPrescription]) -> [SetPrescription] {
            blocks.flatMap { block -> [SetPrescription] in
                var one = block
                one.sets = 1
                return Array(repeating: one, count: min(max(0, block.sets), 10_000))
            }
        }
        self.suggestion = suggestion
        let planned = single(row.workingSets), targets = single(suggestion.workingSets(for: row))
        self.planned = planned
        self.targets = targets
        changed = targets.indices.first { !planned.indices.contains($0) || planned[$0].target != targets[$0].target || planned[$0].reps != targets[$0].reps }
    }

    var hasChanges: Bool { !suggestion.changes.isEmpty }
    var extraSets: Int { hasChanges ? targets.count - planned.count : 0 }
    var headline: SetPrescription? { extraSets != 0 ? targets.first : changed.map { targets[$0] } ?? targets.first }
    /// Set when only one of several sets changes.
    var onlySet: Int? {
        guard hasChanges, let changed, targets.filter({ $0.reps == targets[changed].reps }).count < targets.count else { return nil }
        return changed + 1
    }

    func isApplied(to exercise: WorkoutExerciseLog, unit: WeightUnit) -> Bool {
        exercise.rows.filter { $0.purpose == .working }.enumerated().allSatisfy { index, row in
            guard row.status == .pending else { return true }
            guard targets.indices.contains(index), let input = row.input else { return false }
            let aim = WorkoutSetInput(unit: unit, prescription: targets[index])
            return input.unit == unit && input.amount == aim.amount && input.reps == aim.reps
        }
    }

    /// The edits that fill the targets into the sets still to do. The routine keeps its own targets.
    func fill(_ exercise: WorkoutExerciseLog, unit: WeightUnit) -> [WorkoutLogChange] {
        exercise.rows.filter { $0.purpose == .working }.enumerated().compactMap { index, row in
            guard row.status == .pending, targets.indices.contains(index) else { return nil }
            let aim = WorkoutSetInput(unit: unit, prescription: targets[index])
            var input = row.input ?? aim
            input.unit = unit
            if !aim.amount.isEmpty { input.amount = aim.amount; input.rightAmount = nil }
            if !aim.reps.isEmpty { input.reps = aim.reps; input.rightReps = aim.reps }
            return .editSet(exercise.id, row.id, input)
        }
    }
}
