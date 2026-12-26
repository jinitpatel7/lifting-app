import SwiftUI

private struct RecentLift: Identifiable {
    let id: UUID
    let name: String
    let load: String

    /// Heaviest set of each barbell lift, from the last workout that had it.
    static func latest(_ sessions: [WorkoutSession], unit: WeightUnit) -> [RecentLift] {
        var lifts: [RecentLift] = [], seen = Set<UUID>()
        let done = sessions.filter { $0.completedAt != nil }.sorted { ($0.localDate, $0.startedAt) > ($1.localDate, $1.startedAt) }
        for session in done {
            for entry in session.plan.exercises where entry.variant.usesPlateCalculator && !seen.contains(entry.variant.exercise.id) {
                let loads = session.performedSets.compactMap { set -> Double? in
                    guard set.plannedExerciseID == entry.id, set.purpose != .warmUp, case .weight(let mass) = set.amount else { return nil }
                    return mass.kilograms
                }
                guard let top = loads.max() else { continue }
                let exercise = entry.variant.exercise
                seen.insert(exercise.id)
                lifts.append(RecentLift(id: exercise.id, name: exercise.name, load: LiftingTools.text((top / unit.kilogramsPerUnit * 10).rounded() / 10)))
                if lifts.count == 12 { return lifts }
            }
        }
        return lifts
    }
}

struct ToolsBarCard: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Binding var entry: ToolsEntry
    @State private var lifts: [RecentLift] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeading(title: "Load the bar")
            if !lifts.isEmpty { liftMenu }
            ToolsPair {
                ToolsField(label: "Working weight (\(unit.rawValue))", text: $entry.working)
                ToolsField(label: "Bar weight (\(unit.rawValue))", text: $entry.gear.bar)
            }
            ToolsField(label: "Plates you have, weight × pairs", text: $entry.gear.plates, keyboard: .numbersAndPunctuation)
            Hint(entry.gear.saved ? "Using the bar and plates saved in your workout log." : "Using a standard plate set. Edit it to match your gym.")
            ToolsBarResult(working: ToolsEntry.number(entry.working), bar: ToolsEntry.number(entry.gear.bar), plates: entry.gear.plates, unit: unit)
        }
        .panel()
        .onAppear {
            lifts = RecentLift.latest(model.records.sessions, unit: unit)
            #if DEBUG
            // Launch argument for screenshots: -toolsFirstLift YES
            if UserDefaults.standard.bool(forKey: "toolsFirstLift"), let lift = lifts.first { entry.lift = lift.id; entry.working = lift.load }
            #endif
        }
    }

    private var liftMenu: some View {
        let chosen = lifts.first { $0.id == entry.lift && $0.load == entry.working }
        return VStack(alignment: .leading, spacing: 4) {
            Text("Fill from a lift").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            Menu {
                ForEach(lifts) { lift in
                    Button("\(lift.name), \(lift.load) \(unit.rawValue)") { entry.lift = lift.id; entry.working = lift.load }
                }
            } label: {
                HStack {
                    Text(chosen.map { "\($0.name), \($0.load) \(unit.rawValue)" } ?? "Choose a recent lift").multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
                }
                .foregroundStyle(chosen == nil ? Palette.muted : Palette.text)
                .padding(.horizontal, 10).padding(.vertical, 8).frame(minHeight: 44)
                .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border) }
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain)
            .accessibilityLabel("Fill from a lift").accessibilityValue(chosen?.name ?? "None chosen")
        }
    }
}

/// The loaded bar and the ramp up to it. Takes plain values so it only works them out again when one changes.
private struct ToolsBarResult: View {
    let working: Double?
    let bar: Double?
    let plates: String
    let unit: WeightUnit

    private enum Reading {
        case hint(String), problem(String)
        case ready(WorkoutLoadProfile.Options, [WarmUpStep])
    }

    var body: some View {
        switch reading {
        case .hint(let text): Hint(text)
        case .problem(let text): Text(text).font(.footnote).foregroundStyle(Palette.red).fixedSize(horizontal: false, vertical: true)
        case .ready(let options, let steps):
            if let loaded = options.plates { loadedBar(loaded) } else { Hint(closest(options)) }
            ramp(steps)
        }
    }

    private var reading: Reading {
        guard let working, let bar, working > 0, bar >= 0 else { return .hint("Enter a working weight and bar weight.") }
        do {
            let owned = try WorkoutLoadProfile.parsePlates(plates)
            guard let options = try WorkoutLoadProfile(unit: unit, bar: bar, plates: owned).options(for: working) else { return .hint("Enter a smaller weight.") }
            return .ready(options, try LiftingTools.warmUp(working: working, bar: bar, plates: owned))
        } catch { return .problem((error as? TrainingDataError)?.localizedDescription ?? "Check the plates you entered.") }
    }

    private func loadedBar(_ loaded: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // A new identity slides the plates on again when they change.
            BarbellView(plates: loaded, bar: bar ?? 0, unit: unit).id(loaded).frame(maxWidth: 512).frame(maxWidth: .infinity)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { total; Spacer(minLength: 12); sides(loaded) }
                VStack(alignment: .leading, spacing: 2) { total; sides(loaded) }
            }
        }
    }

    private var total: some View {
        Text("\(LiftingTools.text(working ?? 0)) \(unit.rawValue)").font(.title2.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
    }

    private func sides(_ loaded: [Double]) -> some View {
        Text(loaded.isEmpty ? "Empty bar" : "Load \(loaded.map(LiftingTools.text).joined(separator: " + ")) on each side").font(.subheadline)
    }

    private func closest(_ options: WorkoutLoadProfile.Options) -> String {
        let near = [options.lower, options.upper].compactMap { $0 }.map { "\(LiftingTools.text($0)) \(unit.rawValue)" }
        return "These plates can’t make \(LiftingTools.text(working ?? 0)) \(unit.rawValue). Closest: \(near.isEmpty ? "none" : near.joined(separator: " or "))."
    }

    private func ramp(_ steps: [WarmUpStep]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Warm-up").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader).padding(.bottom, 6)
            if steps.isEmpty { Hint("This weight is light enough to start without a ramp.") }
            else {
                ForEach(steps) { ToolsRampRow(step: $0, bar: bar ?? 0, unit: unit) }
                Hint("Ramps from the bar through about 40, 55, 70 and 85% of your working weight, rounded to plates you have.").padding(.top, 6)
            }
        }
        .padding(.top, 4)
    }
}

private struct ToolsRampRow: View {
    let step: WarmUpStep
    let bar: Double
    let unit: WeightUnit
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text("\(LiftingTools.text(step.load)) \(unit.rawValue) × \(step.reps)").font(.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                .monospacedDigit().fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("\(LiftingTools.text(step.load)) \(unit.rawValue), \(step.reps) reps")
            BarbellView(plates: step.plates, bar: bar, unit: unit).id(step.plates).frame(maxWidth: 224)
        }
        .padding(.vertical, 3)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}
