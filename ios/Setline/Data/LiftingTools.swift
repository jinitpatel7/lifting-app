import Foundation

struct RepLoad: Identifiable {
    let reps: Int
    let load: Double
    let percent: Double
    var id: Int { reps }
}

struct WarmUpStep: Identifiable {
    let load: Double
    let reps: Int
    let plates: [Double]
    var id: Double { load }
}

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

    /// Epley, matching the estimate used in History. A single is its own maximum.
    static func repMax(load: Double, reps: Int) -> Double? {
        guard load.isFinite, load > 0, (1...10).contains(reps) else { return nil }
        return reps == 1 ? load : load * (1 + Double(reps) / 30)
    }

    static func repTable(_ max: Double) -> [RepLoad] {
        (1...10).map { reps in
            let load = reps == 1 ? max : max / (1 + Double(reps) / 30)
            return RepLoad(reps: reps, load: load, percent: 100 * load / max)
        }
    }

    static func warmUp(working: Double, bar: Double, plates: [WorkoutLoadProfile.Plate]) throws -> [WarmUpStep] {
        guard working > 0, bar >= 0 else { return [] }
        let profile = WorkoutLoadProfile(unit: .kg, bar: bar, plates: plates)
        var steps = bar > 0 && bar < working ? [WarmUpStep(load: bar, reps: 10, plates: [])] : []
        for (share, reps) in [(0.4, 8), (0.55, 5), (0.7, 3), (0.85, 2)] {
            let wanted = (working * share * 100).rounded() / 100
            guard let options = try profile.options(for: wanted) else { return [] }
            let near = [options.lower, options.upper].compactMap { $0 }.min { abs($0 - wanted) < abs($1 - wanted) }
            guard let load = options.plates == nil ? near : wanted, (load < working), (load > (steps.last?.load ?? 0)) else { continue }
            steps.append(WarmUpStep(load: load, reps: reps, plates: try profile.options(for: load)?.plates ?? []))
        }
        return steps
    }
}
