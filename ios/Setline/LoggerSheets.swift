import SwiftUI

extension Measurement {
    var isMachineSetting: Bool { if case .machineSetting = self { true } else { false } }
    var isPhysicalLoad: Bool {
        switch self {
        case .weightReps, .addedLoad, .assistance: true
        default: false
        }
    }

    func loggingAmountLabel(_ unit: WeightUnit) -> String? {
        switch self {
        case .weightReps(.perDumbbell, _): "\(unit.rawValue) per dumbbell"
        case .weightReps: "Weight (\(unit.rawValue))"
        case .addedLoad: "Added load (\(unit.rawValue))"
        case .assistance: "Assistance (\(unit.rawValue))"
        case .duration: "Duration (seconds)"
        case .distance: "Distance (meters)"
        case .machineSetting: "Machine setting"
        case .bodyweight: nil
        }
    }
}

extension WorkoutSetInput {
    func typoWarning(prescription: SetPrescription?, previous: PerformedSet?, measurement: Measurement, sided: Bool) -> String? {
        let expected = WorkoutSetInput(unit: unit, prescription: prescription)
        var reference = previous.map(WorkoutSetInput.init(result:)) ?? WorkoutSetInput(unit: unit)
        if measurement.isPhysicalLoad && reference.unit != unit {
            if let value = WorkoutSetInput.number(reference.amount) { reference.amount = WorkoutSetInput.text(value * reference.unit.kilogramsPerUnit / unit.kilogramsPerUnit) }
            if let value = reference.rightAmount.flatMap(WorkoutSetInput.number) { reference.rightAmount = WorkoutSetInput.text(value * reference.unit.kilogramsPerUnit / unit.kilogramsPerUnit) }
        }
        func unusual(_ text: String?, _ baseline: String?, gap: Double) -> Bool {
            guard let value = text.flatMap(WorkoutSetInput.number), let typical = baseline.flatMap(WorkoutSetInput.number), value > 0, typical > 0 else { return false }
            return (value >= typical * 2 && value - typical >= gap) || (value <= typical / 2 && typical - value >= gap)
        }
        let typicalAmount = expected.amount.isEmpty ? reference.amount : expected.amount
        let typicalReps = expected.reps.isEmpty ? reference.reps : expected.reps
        func unusualReps(_ text: String, typical: String) -> Bool {
            if let count = Int(text), let range = prescription?.reps, (range.minimum...range.maximum).contains(count) { return false }
            return unusual(text, typical, gap: 4)
        }
        var fields: [String] = []
        if measurement.isPhysicalLoad || measurement == .duration {
            let gap: Double = measurement == .duration ? 15 : 2
            if unusual(amount, typicalAmount, gap: gap) || (sided && unusual(rightAmount, reference.rightAmount ?? typicalAmount, gap: gap)) {
                fields.append(measurement == .duration ? "duration" : "load")
            }
        }
        if measurement.repCounting != nil, unusualReps(reps, typical: typicalReps) || (sided && unusualReps(rightReps, typical: reference.rightReps.isEmpty ? typicalReps : reference.rightReps)) {
            fields.append("reps")
        }
        return fields.isEmpty ? nil : "Double-check " + fields.joined(separator: " and ") + ". You can still log this set."
    }
}

struct WorkoutGearSheet: View {
    let entry: PlannedExercise
    let load: Double?
    let unit: WeightUnit
    let save: (WorkoutLoadProfile) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var bar: String
    @State private var plates: String
    @State private var increment: String
    @State private var error: String?

    init(entry: PlannedExercise, load: Double?, profile: WorkoutLoadProfile?, gear: LiftingGear, unit: WeightUnit, save: @escaping (WorkoutLoadProfile) -> Void) {
        self.entry = entry
        // The load is in the unit of the set. The sheet works in the unit of the saved gear.
        self.load = load.map { $0 * unit.kilogramsPerUnit / (profile?.unit ?? unit).kilogramsPerUnit }
        self.unit = profile?.unit ?? unit
        self.save = save
        _bar = State(initialValue: profile?.bar.map(WorkoutSetInput.text) ?? gear.bar)
        _plates = State(initialValue: profile?.plates.map { "\(WorkoutSetInput.text($0.weight))x\($0.count)" }.joined(separator: ", ") ?? gear.plates)
        _increment = State(initialValue: profile?.increment.map(WorkoutSetInput.text) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if entry.variant.usesPlateCalculator {
                    if let load, let value = WorkoutSetInput.number(bar), let sizes = try? WorkoutLoadProfile.parsePlates(plates) {
                        LoggerPlates(load: load, unit: unit, profile: WorkoutLoadProfile(unit: unit, bar: value, plates: sizes), gear: .standard(unit), edit: {}).allowsHitTesting(false)
                    }
                    LabeledContent("Bar weight (\(unit.rawValue))") { TextField("Bar weight", text: $bar).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Available plates, weight × pairs").font(.footnote).foregroundStyle(Palette.muted)
                        TextField("Available plates", text: $plates, prompt: Text("20x2, 5x1"), axis: .vertical).frame(minHeight: 44)
                    }
                } else {
                    LabeledContent("Load step (\(unit.rawValue))") {
                        TextField("Load step", text: $increment, prompt: Text(unit == .lb ? "5" : "2.5")).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                }
                if let error { Text(error).foregroundStyle(Palette.red) }
            }
            .panelForm()
            .navigationTitle(entry.variant.usesPlateCalculator ? "Plate calculator" : "Equipment increment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { saveGear() } }
            }
        }
    }

    private func saveGear() {
        do {
            var profile = WorkoutLoadProfile(unit: unit)
            if entry.variant.usesPlateCalculator {
                guard let weight = WorkoutSetInput.number(bar), (0...1_000_000).contains(weight) else {
                    throw TrainingDataError.invalidRecord("Enter a valid bar weight.")
                }
                profile.bar = weight
                profile.plates = try WorkoutLoadProfile.parsePlates(plates)
                _ = try profile.options(for: weight)
            } else if !increment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let value = WorkoutSetInput.number(increment), (0.001...1_000_000).contains(value) else {
                    throw TrainingDataError.invalidRecord("Enter a valid equipment increment.")
                }
                profile.increment = value
            }
            save(profile)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct LoggingExercisePicker: View {
    let model: TrainingModel
    var title = "Add exercise"
    var button = "Add to workout"
    let add: (Exercise, Measurement, Equipment?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(ExerciseLibraryQuery(name: search).results(catalog: model.catalog, custom: model.records.exercises,
                    preferences: model.records.exercisePreferences ?? [:])) { exercise in
                    NavigationLink {
                        LoggingExerciseSetup(model: model, exercise: exercise, button: button, add: add, close: { dismiss() })
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(exercise.name)
                            if let muscles = exercise.profile?.primary, !muscles.isEmpty {
                                Text(muscles.map(\.label).joined(separator: ", ")).font(.caption).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search exercises")
            .panelForm()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct LoggingExerciseSetup: View {
    let model: TrainingModel
    let exercise: Exercise
    let button: String
    let add: (Exercise, Measurement, Equipment?) -> Bool
    let close: () -> Void
    @State private var choice = MeasurementChoice.weight
    @State private var counting = RepCounting.total
    @State private var basis = LoadBasis.total
    @State private var equipmentID: UUID?

    var body: some View {
        Form {
            Picker("Track by", selection: $choice) { ForEach(MeasurementChoice.allCases) { Text($0.rawValue).tag($0) } }
            if choice.hasReps {
                Picker("Rep counting", selection: $counting) {
                    Text("Total reps").tag(RepCounting.total)
                    Text("Per side").tag(RepCounting.perSide)
                    Text("Separate sides").tag(RepCounting.separateSides)
                }
            }
            if choice == .weight {
                Picker("Load convention", selection: $basis) {
                    Text("Total load").tag(LoadBasis.total)
                    Text("Per dumbbell").tag(LoadBasis.perDumbbell)
                }
            }
            Picker("Equipment", selection: $equipmentID) {
                Text("Unspecified").tag(nil as UUID?)
                ForEach(model.records.equipment) { Text($0.name).tag(Optional($0.id)) }
            }
            Button(button) {
                let measurement = choice.measurement(basis: basis, reps: counting)
                if add(exercise, measurement, model.records.equipment.first { $0.id == equipmentID }) { close() }
            }
            if let error = model.storageError { Text(error).foregroundStyle(Palette.red) }
        }
        .panelForm()
        .navigationTitle(exercise.name)
        .onAppear {
            let usual = exercise.usualVariant(equipment: model.records.equipment)
            choice = MeasurementChoice(usual.measurement)
            if case .weightReps(let loadBasis, _) = usual.measurement { basis = loadBasis }
            counting = usual.measurement.repCounting ?? .total
            equipmentID = usual.equipment?.id
        }
    }
}
