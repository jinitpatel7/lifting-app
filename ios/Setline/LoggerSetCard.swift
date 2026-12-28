import SwiftUI

/// The set being logged: plan and last time, large steppers, plates and effort.
struct LoggerSetCard: View {
    let session: WorkoutSession
    let history: [WorkoutSession]
    let exercise: WorkoutExerciseLog
    let entry: PlannedExercise
    let row: WorkoutSetRow
    let unit: WeightUnit
    @Binding var expanded: Set<String>
    let typing: FocusState<Bool>.Binding
    let change: (WorkoutLogChange) -> Void
    let editGear: () -> Void
    let delete: () -> Void

    private var measurement: Measurement { entry.variant.measurement }
    private var input: WorkoutSetInput { row.input ?? WorkoutSetInput(unit: unit, prescription: row.prescription) }
    private var sided: Bool { input.isSided(measurement) }
    private var profile: WorkoutLoadProfile? { session.workoutLog?.loadProfiles?[entry.variant.loggingEquipmentKey] }
    private var result: PerformedSet? { session.performedSets.first { $0.id == row.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading
            switch row.status {
            case .pending: pending
            case .completed:
                lines(session.previousSet(for: entry, row: row, in: exercise, history: history))
                completed
            case .skipped:
                Button("Restore set") { change(.setSkipped(exercise.id, row.id, false)) }.buttonStyle(SecondaryButton())
                options
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
        .overlay {
            RoundedRectangle(cornerRadius: panelRadius)
                .strokeBorder(row.status == .skipped ? Palette.line : Palette.border, style: StrokeStyle(lineWidth: 1, dash: row.status == .skipped ? [4, 3] : []))
                .allowsHitTesting(false)
        }
    }

    private var heading: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { title; Spacer(minLength: 8); status }
            VStack(alignment: .leading, spacing: 2) { title; status }
        }
    }

    private var title: some View {
        Text(exercise.name(of: row)).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var status: some View {
        if row.status == .completed, let result {
            Label(LoggerText.result(result, unit: unit), systemImage: "checkmark").font(.subheadline.weight(.medium)).foregroundStyle(Palette.good)
        } else {
            Text(row.status == .skipped ? "Skipped" : row.input == nil ? "Planned" : "Edited").font(.caption.weight(.medium))
                .foregroundStyle(row.input != nil && row.status == .pending ? Palette.purple : Palette.muted)
        }
    }

    // MARK: Logging

    @ViewBuilder private var pending: some View {
        let previous = session.previousSet(for: entry, row: row, in: exercise, history: history)
        lines(previous)
        VStack(spacing: 8) {
            if let label = measurement.loggingAmountLabel(input.unit) {
                stepper(sided ? "Left · \(label)" : label, .amount)
                if sided { stepper("Right · \(label)" + (measurement.repCounting == nil ? "" : " (optional)"), .rightAmount) }
            }
            if let counting = measurement.repCounting {
                stepper(sided ? "Left reps" : counting == .perSide ? "Reps per side" : "Reps", .reps)
                if sided { stepper("Right reps", .rightReps) }
            }
        }
        if let warning = input.typoWarning(prescription: row.prescription, previous: previous, measurement: measurement, sided: sided) {
            Label(warning, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(Palette.muted)
        }
        if entry.variant.usesPlateCalculator, let load = WorkoutSetInput.number(input.amount) {
            LoggerPlates(load: load, unit: input.unit, profile: profile, gear: LiftingGear.latest(history, unit: input.unit), edit: editGear)
        }
        if measurement.repCounting == nil || measurement.repCounting == .perSide || (measurement.isPhysicalLoad && !entry.variant.usesPlateCalculator) {
            setup
        }
        VStack(spacing: 0) {
            LoggerDisclosure(title: effortTitle, open: disclosure("effort")) { effort }
            options
        }
    }

    private var setup: some View {
        FlowLayout(spacing: 8) {
            if measurement.repCounting == nil || measurement.repCounting == .perSide {
                Button(sided ? "Use a single result" : "Log left and right", action: toggleSides).buttonStyle(SecondaryButton())
            }
            if measurement.isPhysicalLoad, !entry.variant.usesPlateCalculator {
                Button("Equipment increment", action: editGear).buttonStyle(SecondaryButton())
            }
        }
    }

    @ViewBuilder private func lines(_ previous: PerformedSet?) -> some View {
        let plan = row.status == .completed ? "" : row.prescription.map { LoggerText.plan($0, measurement, unit: unit) } ?? ""
        if !plan.isEmpty || previous != nil {
            FlowLayout(spacing: 12) {
                if !plan.isEmpty { fact("Plan", plan) }
                if let previous {
                    fact("Last", LoggerText.result(previous, unit: unit))
                    if row.status == .completed, let result, let moved = TrainingStats.setChange(result, since: previous) { ChangeBadge(moved, unit: unit) }
                }
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        (Text(label + " ").foregroundStyle(Palette.muted) + Text(value).foregroundStyle(Palette.text)).font(.footnote).monospacedDigit()
    }

    private func stepper(_ label: String, _ field: LoggerField) -> some View {
        let isAmount = field == .amount || field == .rightAmount
        let text = isAmount && measurement.isMachineSetting
        return LoggerStepper(label: label, value: input.text(field), keyboard: text ? .default : isAmount ? .decimalPad : .numberPad, steps: !text, typing: typing,
            low: text ? nil : input.stepped(field, by: -1, variant: entry.variant, profile: profile),
            high: text ? nil : input.stepped(field, by: 1, variant: entry.variant, profile: profile)) { value in edit { $0.set(field, value) } }
    }

    private var effortTitle: String {
        let parts = [input.rir.isEmpty ? nil : "RIR \(input.rir)", input.rpe.isEmpty ? nil : "RPE \(input.rpe)", input.failure ? "to failure" : nil].compactMap { $0 }
        return (["Actual effort"] + parts).joined(separator: " · ")
    }

    private var effort: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LoggerInput(label: "Actual RIR", value: input.rir, keyboard: .numberPad, typing: typing) { value in edit { $0.rir = value } }
                LoggerInput(label: "Actual RPE", value: input.rpe, typing: typing) { value in edit { $0.rpe = value } }
            }
            Toggle("Reached failure", isOn: Binding(get: { input.failure }, set: { value in edit { $0.failure = value } })).font(.subheadline).frame(minHeight: 44)
        }
    }

    private func toggleSides() {
        edit {
            $0.separateSides = !sided
            if !sided { $0.rightReps = $0.reps }
        }
    }

    private func edit(_ update: (inout WorkoutSetInput) -> Void) {
        var edited = input
        update(&edited)
        change(.editSet(exercise.id, row.id, edited))
    }

    // MARK: Finished sets

    private var completed: some View {
        let rest = result?.restSummary.map { " · " + $0 } ?? ""
        return LoggerDisclosure(title: "Edit" + rest, open: disclosure("rest-\(row.id)")) {
            VStack(alignment: .leading, spacing: 10) {
                Button("Undo completion") { change(.undo(exercise.id, row.id)) }.buttonStyle(SecondaryButton())
                LoggerInput(label: "Edited rest (seconds)", value: result?.actualRest?.editedSeconds.map(String.init) ?? "", keyboard: .numberPad, typing: typing) {
                    change(.editRest(row.id, $0))
                }
                options
            }
        }
    }

    private var options: some View {
        let index = exercise.rows.firstIndex { $0.id == row.id } ?? 0
        return LoggerDisclosure(title: "Set options", open: disclosure("set")) {
            FlowLayout(spacing: 8) {
                if row.status == .pending { Button("Skip set") { change(.setSkipped(exercise.id, row.id, true)) }.buttonStyle(SecondaryButton()) }
                if index > 0 { Button("Move set up") { change(.moveSet(exercise.id, row.id, -1)) }.buttonStyle(SecondaryButton()) }
                if index + 1 < exercise.rows.count { Button("Move set down") { change(.moveSet(exercise.id, row.id, 1)) }.buttonStyle(SecondaryButton()) }
                Button("Delete set", role: .destructive, action: delete).buttonStyle(SecondaryButton())
            }
        }
    }

    private func disclosure(_ key: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(key) }, set: { if $0 { expanded.insert(key) } else { expanded.remove(key) } })
    }
}

/// Minus, a large number that can be typed over, plus.
struct LoggerStepper: View {
    let label: String
    let value: String
    let keyboard: UIKeyboardType
    let steps: Bool
    let typing: FocusState<Bool>.Binding
    let low: String?
    let high: String?
    let set: (String) -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if steps { button("minus", "Decrease", low) }
            LoggerInput(label: label, value: value, keyboard: keyboard, large: true, typing: typing, commit: set)
            if steps { button("plus", "Increase", high) }
        }
    }

    private func button(_ symbol: String, _ verb: String, _ next: String?) -> some View {
        Button { if let next, next != value { Haptics.play(.select); set(next) } } label: {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.purple)
                .frame(width: 58, height: 54).background(Palette.lavender, in: RoundedRectangle(cornerRadius: panelRadius)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(next == nil).opacity(next == nil ? 0.4 : 1)
        .accessibilityLabel("\(verb) \(label.lowercased())")
    }
}

/// The loaded bar. Tapping it opens the bar and plates in use.
struct LoggerPlates: View {
    let load: Double
    let unit: WeightUnit
    let profile: WorkoutLoadProfile?
    let gear: LiftingGear
    let edit: () -> Void

    var body: some View {
        let used = profile ?? LiftingGear.profile(gear, unit: unit)
        let target = load * unit.kilogramsPerUnit / used.unit.kilogramsPerUnit
        let options = try? used.options(for: (target * 100).rounded() / 100)
        Button(action: edit) {
            VStack(spacing: 4) {
                if let plates = options?.plates { BarbellView(plates: plates, bar: used.bar ?? 0, unit: used.unit).frame(maxWidth: 300) }
                HStack(spacing: 6) {
                    Text(text(options, bar: used.bar ?? 0, unit: used.unit)).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "slider.horizontal.3")
                }
                .font(.footnote).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Edit bar and plates")
    }

    private func text(_ options: WorkoutLoadProfile.Options?, bar: Double, unit: WeightUnit) -> String {
        guard let options else { return "Plate calculator" }
        if let plates = options.plates {
            return plates.isEmpty ? "Empty bar" : "Per side \(plates.map(LiftingTools.text).joined(separator: " + ")) \(unit.rawValue)"
        }
        let near = [options.lower, options.upper].compactMap { $0 }.map { "\(LiftingTools.text($0)) \(unit.rawValue)" }
        return near.isEmpty ? "No reachable load" : "Closest \(near.joined(separator: " or "))"
    }
}

extension LiftingGear {
    fileprivate static func profile(_ gear: LiftingGear, unit: WeightUnit) -> WorkoutLoadProfile {
        WorkoutLoadProfile(unit: unit, bar: WorkoutSetInput.number(gear.bar), plates: (try? WorkoutLoadProfile.parsePlates(gear.plates)) ?? [])
    }
}
