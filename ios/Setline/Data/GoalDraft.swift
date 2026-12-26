import Foundation

/// The goal form's text turned into a saved goal. One goal exists per lift, one for bodyweight and one for weekly workouts.
struct GoalDraft {
    let editing: TrainingGoal?
    let unit: WeightUnit
    var kind: TrainingGoal.Kind
    var exerciseID: UUID?
    var name: String?
    var text: String
    private let original: String

    init(editing: TrainingGoal? = nil, unit: WeightUnit) {
        self.editing = editing
        self.unit = unit
        kind = editing?.kind ?? .strength
        exerciseID = editing?.exerciseID
        name = editing?.name
        let shown = editing.map { goal in
            (goal.kind == .weekly ? goal.target : goal.target / unit.kilogramsPerUnit)
                .formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        }
        original = shown ?? ""
        text = original
    }

    /// Keeps the exact stored target when the text was not touched, so opening a goal in another unit never shifts it.
    func goal(goals: [TrainingGoal], summary: TrainingSummary) throws -> TrainingGoal {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let entered = (try? Double(trimmed, format: .number, lenient: false)) ?? .nan
        let target = editing.flatMap { text == original ? $0.target : nil } ?? entered * (kind == .weekly ? 1 : unit.kilogramsPerUnit)
        let subject = kind == .strength ? exerciseID : nil
        let prior = editing ?? goals.first { $0.kind == kind && $0.exerciseID == subject }
        var goal = TrainingGoal(id: prior?.id ?? UUID(), kind: kind, target: target)
        if kind == .strength {
            goal.exerciseID = subject
            goal.name = prior?.name ?? name
        }
        if kind != .weekly {
            let latest = kind == .strength ? summary.lifts.first { $0.id == subject }?.points.map(\.value).max() : summary.weights.last?.value
            goal.start = prior?.start ?? latest.flatMap { $0 > 0 ? $0 : nil }
        }
        try TrainingGoal.validate([goal])
        return goal
    }
}
