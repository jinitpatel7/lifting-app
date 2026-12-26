import SwiftUI

/// The last page: a body that lights up over the answers that were saved.
struct SetupSummary: View {
    let records: TrainingRecords
    let unit: WeightUnit
    let roomy: Bool
    private static let order: [MuscleGroup] = [.calves, .shins, .quads, .hamstrings, .adductors, .glutes, .core, .lowerBack, .lats, .chest, .traps, .shoulders, .triceps, .biceps, .forearms]

    var body: some View {
        let tiles = ProfileReading.all(records, unit: unit)
        VStack(spacing: 14) {
            Entrance(duration: 1.2) { progress in SetupSummaryBody(progress: progress, order: Self.order) }
                .frame(height: roomy ? 260 : tiles.count > 4 ? 150 : 230).accessibilityHidden(true)
            if !tiles.isEmpty {
                ReadingGrid {
                    ForEach(tiles) { ReadingTile(label: $0.label, value: $0.value, suffix: $0.suffix) }
                    if tiles.count % 2 == 1 { Palette.surface }
                }
            }
        }
    }
}

private struct SetupSummaryBody: View, Animatable {
    var progress: Double
    let order: [MuscleGroup]
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        HStack(spacing: 24) {
            ForEach(BodySide.allCases) { side in
                MuscleFigure(side: side) { group in
                    let level = progress * Double(order.count + 3) - Double(order.firstIndex(of: group) ?? 0)
                    return level <= 0 ? nil : Palette.level(min(3, Int(level) + 1))
                }
            }
        }
    }
}

/// One saved answer, ready to show.
struct ProfileReading: Identifiable {
    let step: SetupStep
    let label: String
    let value: String
    var suffix = ""
    var id: SetupStep { step }

    /// Every number and target that has been answered.
    static func all(_ records: TrainingRecords, unit: WeightUnit) -> [Self] {
        let profile = records.profile, goals = records.goals ?? []
        var list = body(records, unit: unit).filter { $0.value != "–" }
        if let focus = profile?.focus { list.append(Self(step: .focus, label: "Goal", value: focus.label)) }
        if let goal = goals.first(where: { $0.kind == .bodyweight }) {
            list.append(Self(step: .targetWeight, label: "Target weight", value: unit.display(goal.target, fractionDigits: 0...1), suffix: unit.rawValue))
        }
        if goals.contains(where: { $0.kind == .weekly }) { list.append(Self(step: .weekly, label: "Per week", value: "\(records.weeklyGoal)", suffix: records.weeklyGoal == 1 ? "workout" : "workouts")) }
        if let goal = goals.first(where: { $0.kind == .strength }) {
            list.append(Self(step: .lift, label: (goal.name ?? "Lift").replacingOccurrences(of: "Barbell ", with: ""), value: unit.display(goal.target, fractionDigits: 0...1), suffix: unit.rawValue))
        }
        return list
    }

    /// Age, height, weight and body fat, with a dash where there is no answer.
    static func body(_ records: TrainingRecords, unit: WeightUnit) -> [Self] {
        let profile = records.profile
        let weight = SetupDraft.latest(records).map { unit.display($0.mass.kilograms, fractionDigits: 0...1) }
        let height = profile?.heightCentimeters.map { unit.heightText(centimeters: $0).replacingOccurrences(of: " cm", with: "") }
        let fat = profile?.bodyFatPercent.map { $0.formatted(.number.precision(.fractionLength(0...1))) }
        return [Self(step: .birthDate, label: "Age", value: profile?.age(on: WorkoutDate(Date())).map(String.init) ?? "–"),
                Self(step: .height, label: "Height", value: height ?? "–", suffix: height != nil && unit == .kg ? "cm" : ""),
                Self(step: .weight, label: "Weight", value: weight ?? "–", suffix: weight == nil ? "" : unit.rawValue),
                Self(step: .bodyFat, label: "Body fat", value: fat ?? "–", suffix: fat == nil ? "" : "%")]
    }
}
