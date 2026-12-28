import Foundation

struct WorkoutScoreWeights: Codable, Equatable {
    var completion: Double = 60
    var targets: Double = 25
    var effort: Double = 15

    var valid: Bool {
        let weights = [completion, targets, effort]
        return weights.allSatisfy { (0...100).contains($0) } && weights.contains { $0 > 0 }
    }
}

struct WorkoutScoreContext {
    let date: WorkoutDate
    let sessions: [WorkoutSession]
    let schedule: [ScheduleOccurrence]
    var weights = WorkoutScoreWeights()
    var progress: [UUID: WorkoutProgress] = [:]
}

/// How a workout's lifts did against everything logged before it.
struct WorkoutProgress: Equatable {
    var lifts = 0
    /// Lifts done before with the same setup.
    var compared = 0
    var beaten = 0
    var records = 0

    /// Improving every lift earns this in full.
    var beatenCredit: Double { compared == 0 ? 0 : Double(beaten) / Double(compared) }
    /// All-time bests on half the lifts, and at least two, earn this in full.
    var recordsNeeded: Int { max(min(2, lifts), (lifts + 1) / 2) }
    var recordCredit: Double { recordsNeeded == 0 ? 0 : min(1, Double(records) / Double(recordsNeeded)) }

    /// Every finished workout, judged only on what came before it.
    static func all(_ sessions: [WorkoutSession]) -> [UUID: Self] {
        var last: [HistoryVariantKey: Double] = [:]
        var best: [HistoryVariantKey: Double] = [:]
        var result: [UUID: Self] = [:]
        for session in sessions.filter({ $0.completedAt != nil }).sorted(by: { $0.startedAt < $1.startedAt }) {
            let sets = Dictionary(grouping: session.performedSets, by: \.plannedExerciseID)
            var top: [HistoryVariantKey: Double] = [:]
            for row in session.plan.exercises {
                let marks = (sets[row.id] ?? []).filter { WorkoutAnalytics.loggedPurpose($0, row: row, session: session) == .working }.compactMap(mark)
                guard let value = marks.max() else { continue }
                let key = row.comparableKey(in: session.id)
                top[key] = max(top[key] ?? value, value)
            }
            var progress = Self(lifts: top.count)
            for (key, value) in top {
                if let last = last[key], let best = best[key] {
                    progress.compared += 1
                    if value > last + 1e-6 { progress.beaten += 1 }
                    if value > best + 1e-6 { progress.records += 1 }
                }
                last[key] = value
                best[key] = max(best[key] ?? value, value)
            }
            result[session.id] = progress
        }
        return result
    }

    /// One number to rank sets of the same lift and setup: more load, reps, time or distance is higher.
    static func mark(_ set: PerformedSet) -> Double? {
        let reps: Int? = switch set.repetitions {
        case .total(let count), .perSide(let count): count
        case .separateSides(let left, let right): min(left, right)
        case nil: nil
        }
        // Stands in for bodyweight, so reps still count when the added load is zero.
        let body = 70.0
        func lift(_ load: Double) -> Double? {
            guard let reps, reps > 0 else { return nil }
            return reps == 1 ? load : load * (1 + Double(reps) / 30)
        }
        func amount(_ amount: SetAmount?) -> Double? {
            switch amount {
            case .weight(let mass): lift(mass.kilograms)
            case .addedLoad(let mass): lift(body + mass.kilograms)
            case .assistance(let mass): lift(max(1, 2 * body - mass.kilograms))
            case .durationSeconds(let value), .distanceMeters(let value): value
            case .machineSetting: nil
            case nil: lift(body)
            }
        }
        guard let left = amount(set.amount) else { return nil }
        guard let right = set.rightAmount else { return left }
        return amount(right).map { min(left, $0) }
    }
}

struct WorkoutScoreAssessment {
    enum Availability { case unavailable(reason: String), available(score: Int) }

    struct Component: Identifiable {
        let name: String
        let detail: String
        let points: Double?
        let maximumPoints: Double
        var id: String { name }
    }

    let availability: Availability
    var components: [Component] = []
}

protocol WorkoutScorePolicy {
    func evaluate(_ context: WorkoutScoreContext) -> WorkoutScoreAssessment
}

/// Doing everything the plan asked earns 80. The last 20 come from beating last time and setting records.
struct PrescribedWorkoutScore: WorkoutScorePolicy {
    static let planPoints = 80.0
    static let beatenPoints = 8.0
    static let recordPoints = 12.0

    func evaluate(_ context: WorkoutScoreContext) -> WorkoutScoreAssessment {
        let session = WorkoutHistory.filtered(context.sessions).first { $0.completedAt != nil }
        return Self.assessment(session, weights: context.weights, progress: session.flatMap { context.progress[$0.id] })
    }

    static func assessment(_ session: WorkoutSession?, weights: WorkoutScoreWeights = WorkoutScoreWeights(),
                           progress: WorkoutProgress?) -> WorkoutScoreAssessment {
        guard let session, session.completedAt != nil else {
            return .init(availability: .unavailable(reason: "Finish a planned workout to see its score."))
        }
        guard session.routineSnapshot.revision > 0, !session.routineSnapshot.exercises.isEmpty else {
            return .init(availability: .unavailable(reason: "This workout started without a saved routine plan."))
        }
        var prescribed = 0
        var completed = 0
        var targets: [Double] = []
        var efforts: [Double] = []
        for entry in (session.intendedPlan ?? session.routineSnapshot).exercises {
            let same = session.plan.exercises.first { $0.id == entry.id && $0.historyVariantKey == entry.historyVariantKey }
            let rows = same.map { session.historyRows(for: $0) } ?? []
            let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let ids = session.scoreSlots?[entry.id] ?? rows.filter { $0.purpose == .working && $0.prescription != nil }.map(\.id)
            var index = 0
            for plan in entry.workingSets {
                for _ in 0..<min(max(0, plan.sets), 10_000) {
                    prescribed += 1
                    defer { index += 1 }
                    guard ids.indices.contains(index), let row = byID[ids[index]], row.purpose == .working,
                          row.status == .completed, let actual = row.result else { continue }
                    completed += 1
                    if let credit = targetCredit(actual, plan: plan) { targets.append(credit) }
                    if let credit = effortCredit(actual, plan: plan) { efforts.append(credit) }
                }
            }
        }
        guard prescribed > 0 else {
            return .init(availability: .unavailable(reason: "This workout has no prescribed working sets."))
        }
        func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        let parts: [(name: String, detail: String, credit: Double?, weight: Double)] = [
            ("Prescribed work completed", "\(completed) of \(prescribed) prescribed working sets completed.",
             Double(completed) / Double(prescribed), weights.completion),
            ("Targets met", targets.isEmpty ? "No completed sets with applicable targets." : "\(targets.count) completed sets with prescribed targets.",
             mean(targets), weights.targets),
            ("Effort alignment", efforts.isEmpty ? "No matching prescribed and recorded RIR or RPE." :
                "\(efforts.count) sets with corresponding prescribed and actual RIR or RPE.", mean(efforts), weights.effort)
        ]
        let total = parts.reduce(0) { $0 + ($1.credit == nil ? 0 : $1.weight) }
        guard weights.valid, total > 0 else {
            return .init(availability: .unavailable(reason: "The enabled score components need more logged information."))
        }
        var components = parts.map { part in
            let maximum = part.credit == nil ? 0 : planPoints * part.weight / total
            return WorkoutScoreAssessment.Component(name: part.name, detail: part.detail,
                points: part.credit.map { $0 * maximum }, maximumPoints: maximum)
        }
        let progress = progress ?? WorkoutProgress()
        components.append(.init(name: "Beat last time", detail: progress.compared == 0 ? "No earlier workout to compare with." :
            "\(progress.beaten) of \(progress.compared) lifts beat the last workout.", points: beatenPoints * progress.beatenCredit, maximumPoints: beatenPoints))
        components.append(.init(name: "New records", detail: "\(progress.records) all-time bests. \(progress.recordsNeeded) earn full points.",
            points: recordPoints * progress.recordCredit, maximumPoints: recordPoints))
        let points = components.compactMap(\.points).reduce(0, +)
        // Rounding never hands out the top score.
        let score = points > 100 - 1e-6 ? 100 : min(99, Int(points.rounded()))
        return .init(availability: .available(score: score), components: components)
    }

    static func targetCredit(_ actual: PerformedSet, plan: SetPrescription) -> Double? {
        var marks: [Double] = []
        if let reps = plan.reps, reps.minimum > 0 {
            let minimum = Double(reps.minimum)
            switch actual.repetitions {
            case .total(let value), .perSide(let value): marks.append(cap(Double(value) / minimum))
            case .separateSides(let left, let right): marks.append(cap(Double(min(left, right)) / minimum))
            case nil: marks.append(0)
            }
        }
        if let target = plan.target {
            marks.append(amountCredit(actual.amount, target: target))
            if let right = actual.rightAmount { marks.append(amountCredit(right, target: target)) }
        }
        return marks.min()
    }

    private static func amountCredit(_ actual: SetAmount?, target: SetAmount) -> Double {
        func ratio(_ value: Double, _ goal: Double) -> Double { value >= goal - 1e-7 ? 1 : cap(value / goal) }
        switch (actual, target) {
        case (.weight(let value), .weight(let goal)), (.addedLoad(let value), .addedLoad(let goal)):
            return ratio(value.kilograms, goal.kilograms)
        case (.durationSeconds(let value), .durationSeconds(let goal)), (.distanceMeters(let value), .distanceMeters(let goal)):
            return ratio(value, goal)
        case (.assistance(let value), .assistance(let goal)):
            return value.kilograms <= goal.kilograms + 1e-7 ? 1 : cap(goal.kilograms / value.kilograms)
        case (.machineSetting(let value), .machineSetting(let goal)): return value == goal ? 1 : 0
        default: return 0
        }
    }

    private static func effortCredit(_ actual: PerformedSet, plan: SetPrescription) -> Double? {
        let difference: Double
        if let target = plan.repsInReserve, let rir = actual.actualRIR {
            difference = abs(Double(rir) - Double(target))
        } else if case .rpe(let target) = plan.effort, let rpe = actual.actualRPE {
            difference = abs(rpe - target)
        } else { return nil }
        return cap(1 - max(0, difference - 1) / 3)
    }

    private static func cap(_ value: Double) -> Double { max(0, min(1, value)) }
}

extension WorkoutSession {
    mutating func rememberScoreSlots(from log: WorkoutLog) {
        guard scoreSlots == nil else { return }
        scoreSlots = Dictionary(uniqueKeysWithValues: (intendedPlan ?? routineSnapshot).exercises.map { entry in
            let rows = log.exercises.first { $0.id == entry.id }?.rows ?? []
            let count = entry.workingSets.reduce(0) { $0 + min($1.sets, 10_000) }
            let ids = rows.filter { $0.purpose == .working && $0.prescription != nil }.prefix(max(0, count)).map(\.id)
            return (entry.id, ids)
        })
    }
}

enum DailyWorkoutScore {
    static func assessment(on day: WorkoutDate, records: TrainingRecords, today: WorkoutDate,
                           policy: any WorkoutScorePolicy = PrescribedWorkoutScore()) -> WorkoutScoreAssessment {
        policy.evaluate(WorkoutScoreContext(date: day, sessions: records.sessions.filter { $0.localDate == day },
            schedule: records.scheduled(on: [day], today: today), weights: records.scoreWeights ?? WorkoutScoreWeights(),
            progress: WorkoutProgress.all(records.sessions)))
    }
}
