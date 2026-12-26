import SwiftUI

struct RoutinePlanRows: View {
    let version: RoutineVersion
    let unit: WeightUnit

    var body: some View {
        ForEach(version.exercises) { entry in
            if let group = version.groups?.first(where: { $0.exerciseIDs.first == entry.id }) {
                Text(group.summary).font(.caption.weight(.semibold)).foregroundStyle(Palette.purple)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.variant.exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                if let variation = entry.variant.exercise.profile?.variation, !variation.isEmpty {
                    Text(variation).font(.caption).foregroundStyle(Palette.muted)
                }
                if let equipment = entry.variant.equipment { Text(equipment.name).font(.caption).foregroundStyle(Palette.muted) }
                if let warm = entry.warmUps {
                    ForEach(warm.indices, id: \.self) { index in
                        Text("Warm-up · \(entry.summary(warm[index], unit: unit))").font(.caption).foregroundStyle(Palette.muted)
                    }
                }
                ForEach(entry.workingSets.indices, id: \.self) { index in
                    Text("Working · \(entry.summary(entry.workingSets[index], unit: unit))").font(.caption).foregroundStyle(Palette.muted)
                }
            }
        }
    }
}

struct RoutineHistorySheet: View {
    let versions: [RoutineVersion]
    let categories: [RoutineCategory]
    let unit: WeightUnit
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Version history") {
                ForEach(versions) { version in RoutineVersionCard(version: version, category: category(version), unit: unit, open: version.id == versions.first?.id) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private func category(_ version: RoutineVersion) -> String? { categories.first { $0.id == version.categoryID }?.name }
}

private struct RoutineVersionCard: View {
    let version: RoutineVersion
    let category: String?
    let unit: WeightUnit
    @State var open: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 10) { RoutineRule(); RoutinePlanRows(version: version, unit: unit) }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("Version \(version.revision) · \(version.name)").font(.headline).foregroundStyle(Palette.ink)
                Text([version.createdAt.formatted(date: .abbreviated, time: .shortened), category].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .panel()
    }
}

struct PersonalStatus<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IconTile(symbol: symbol, size: 32)
                CardHeading(title: title)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).surface()
    }
}

extension PlannedExercise {
    func summary(_ prescription: SetPrescription, unit: WeightUnit, fractionDigits: ClosedRange<Int> = 0...1) -> String {
        let measurement = variant.measurement
        let sets = if let reps = prescription.reps, let counting = measurement.repCounting {
            "\(prescription.sets) × \(reps.label) \(counting.label)"
        } else {
            "\(prescription.sets) sets"
        }
        let amount = prescription.target?.summary(unit: unit, measurement: measurement, fractionDigits: fractionDigits)
        let effort: String? = switch prescription.effort {
        case .rpe(let value): "RPE \(value.formatted())"
        case .failure: "To failure"
        case nil: prescription.repsInReserve.map { "RIR \($0)" }
        }
        return [sets, amount, prescription.restSeconds.map { "\($0)s rest" }, effort,
                prescription.structure?.rawValue, prescription.amrap == true ? "AMRAP" : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

extension PerformedSet {
    var restSummary: String? {
        let measured = actualRest?.measuredSeconds.map { "Measured rest \($0)s" }
        let edited = actualRest?.editedSeconds.map { "Edited rest \($0)s" }
        let values = [measured, edited].compactMap { $0 }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }

    func summary(unit: WeightUnit, measurement: Measurement, fractionDigits: ClosedRange<Int> = 0...1) -> String {
        var load = amount?.summary(unit: unit, measurement: measurement, fractionDigits: fractionDigits)
        if let left = load, let right = rightAmount?.summary(unit: unit, measurement: measurement, fractionDigits: fractionDigits) { load = "\(left) left / \(right) right" }
        let reps: String? = switch repetitions {
        case .total(let count): "\(count) reps total"
        case .perSide(let count): "\(count) reps per side"
        case .separateSides(let left, let right): "\(left) left / \(right) right"
        case nil: nil
        }
        return [load, reps, actualRIR.map { "RIR \($0)" }, actualRPE.map { "RPE \($0.formatted())" },
                effortOutcome == .failure ? "To failure" : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

func workoutClockText(_ seconds: Int) -> String {
    let remainder = seconds % 60
    return "\(seconds / 60):\(remainder < 10 ? "0" : "")\(remainder)"
}

extension WorkoutSession {
    func workoutTimeSummary(at date: Date) -> String {
        let time = workoutTimes(at: date, clock: workoutLog?.clock)
        return "Elapsed \(workoutClockText(Int(time.elapsed))) · Active \(workoutClockText(Int(time.active))) · Paused \(workoutClockText(Int(time.paused)))"
    }
}

private extension SetAmount {
    func summary(unit: WeightUnit, measurement: Measurement, fractionDigits: ClosedRange<Int>) -> String {
        switch self {
        case .weight(let mass): "\(unit.display(mass.kilograms, fractionDigits: fractionDigits)) \(unit.rawValue) \(measurement.loadLabel)"
        case .addedLoad(let mass): "\(unit.display(mass.kilograms, fractionDigits: fractionDigits)) \(unit.rawValue) added"
        case .assistance(let mass): "\(unit.display(mass.kilograms, fractionDigits: fractionDigits)) \(unit.rawValue) assistance"
        case .durationSeconds(let seconds): "\(seconds.formatted()) s"
        case .distanceMeters(let meters): "\(meters.formatted()) m"
        case .machineSetting(let setting): "Setting \(setting)"
        }
    }
}

private extension RepCounting {
    var label: String {
        switch self {
        case .total: "reps total"
        case .perSide: "reps per side"
        case .separateSides: "reps per side (logged separately)"
        }
    }
}

private extension Measurement {
    var loadLabel: String {
        if case .weightReps(.perDumbbell, _) = self { return "per dumbbell" }
        return "total"
    }
}
