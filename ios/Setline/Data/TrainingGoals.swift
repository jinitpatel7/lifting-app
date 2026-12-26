import Foundation

struct TrainingGoal: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case strength, bodyweight, weekly
        var id: Self { self }
        var label: String {
            switch self {
            case .strength: "Estimated 1RM"
            case .bodyweight: "Bodyweight"
            case .weekly: "Workouts per week"
            }
        }
    }

    static let defaultWeekly = 3

    var id = UUID()
    let kind: Kind
    /// Workouts for a weekly goal, kilograms otherwise.
    var target: Double
    var start: Double? = nil
    var exerciseID: UUID? = nil
    var name: String? = nil

    static func validate(_ goals: [Self]) throws {
        func require(_ condition: Bool, _ message: String) throws {
            guard condition else { throw TrainingDataError.invalidRecord(message) }
        }
        try require(goals.count <= 50 && Set(goals.map(\.id)).count == goals.count, "Goals are invalid.")
        var subjects = Set<String>()
        for goal in goals {
            if goal.kind == .weekly {
                try require((1...14).contains(goal.target) && goal.target == goal.target.rounded(), "Enter 1 to 14 workouts per week.")
            } else {
                try require(goal.target.isFinite && goal.target > 0 && goal.target <= 2000, "Enter a target weight greater than zero.")
            }
            if goal.kind == .strength {
                let name = goal.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                try require(goal.exerciseID != nil && !name.isEmpty && name.count <= 240, "Choose an exercise for this goal.")
            }
            try require(goal.start.map { $0.isFinite && $0 > 0 } ?? true, "A goal has an invalid starting value.")
            try require(subjects.insert(goal.subject).inserted, "Keep one goal for each lift, one for bodyweight, and one for weekly workouts.")
        }
    }

    fileprivate var subject: String { kind.rawValue + ":" + (exerciseID?.uuidString ?? "") }
}

extension TrainingRecords {
    var weeklyGoal: Int { goals?.first { $0.kind == .weekly }.map { Int($0.target) } ?? TrainingGoal.defaultWeekly }
}

extension TrainingRepository {
    /// Saves a goal. One goal exists per lift, one for bodyweight and one for weekly workouts, so a repeat replaces the old one.
    func saveGoal(_ goal: TrainingGoal) throws {
        var goals = records.goals ?? []
        if let index = goals.firstIndex(where: { $0.subject == goal.subject }) {
            var next = goal
            next.id = goals[index].id
            goals[index] = next
        } else { goals.append(goal) }
        try TrainingGoal.validate(goals)
        try commit { $0.goals = goals }
    }

    func removeGoal(_ id: UUID) throws { try commit { $0.goals?.removeAll { $0.id == id } } }
}
