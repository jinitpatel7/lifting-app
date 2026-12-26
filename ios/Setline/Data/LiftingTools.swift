import Foundation

struct LiftingGear: Equatable {
    var bar: String
    var plates: String
    var saved = false

    static func standard(_ unit: WeightUnit) -> Self {
        unit == .kg ? Self(bar: "20", plates: "25x4, 20x2, 15x2, 10x2, 5x2, 2.5x2, 1.25x2") : Self(bar: "45", plates: "45x4, 35x2, 25x2, 10x2, 5x2, 2.5x2")
    }

    /// The most recent bar and plates saved in the workout logger, for the unit in use.
    static func latest(_ sessions: [WorkoutSession], unit: WeightUnit) -> Self {
        for session in sessions.sorted(by: { $0.startedAt > $1.startedAt }) {
            let profiles = (session.workoutLog?.loadProfiles ?? [:]).sorted { $0.key < $1.key }.map(\.value)
            if let profile = profiles.first(where: { $0.unit == unit && !$0.plates.isEmpty && $0.bar != nil }), let bar = profile.bar {
                return Self(bar: LiftingTools.text(bar), plates: profile.plates.map { "\(LiftingTools.text($0.weight))x\($0.count)" }.joined(separator: ", "), saved: true)
            }
        }
        return standard(unit)
    }
}

enum LiftingTools {
    static func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US"))) }
}
