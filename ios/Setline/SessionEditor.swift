import SwiftUI

/// Adds a missed workout or corrects a finished one.
struct SessionEditor: View {
    let model: TrainingModel
    let unit: WeightUnit
    let saved: (WorkoutDate) -> Void
    @State private var draft: HistoryEditDraft
    @State private var addingExercise = false
    @Environment(\.dismiss) private var dismiss

    init(model: TrainingModel, session: WorkoutSession? = nil, date: WorkoutDate, versionID: UUID? = nil, unit: WeightUnit,
         saved: @escaping (WorkoutDate) -> Void = { _ in }) {
        self.model = model
        self.unit = unit
        self.saved = saved
        let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date.localPickerDate) ?? date.localPickerDate
        _draft = State(initialValue: HistoryEditDraft(session: session, template: versionID.flatMap(model.records.version), day: date, start: min(morning, Date()), unit: unit))
    }

    var body: some View {
        NavigationStack {
            Form {
                Group { Section {
                    if draft.originalID == nil { details }
                    else { Hint("Correct recorded results and notes. The original routine prescription stays with the workout.") }
                    TextField("Workout notes", text: $draft.notes, axis: .vertical)
                    Toggle("Mark as incomplete", isOn: $draft.incomplete)
                }
                ForEach($draft.exercises) { $exercise in SessionEditorExercise(exercise: $exercise, unit: unit) }
                Button("Add exercise") { addingExercise = true }
                if let error = model.storageError { Text(error).foregroundStyle(Palette.red) } }.listRowBackground(Palette.surface)
            }
            .navigationTitle(draft.originalID == nil ? "Add missed workout" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.storageError = nil; dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.updateUserData({ _ = try $0.saveHistory(draft) }) {
                            if draft.originalID == nil { saved(WorkoutDate(draft.start)) }
                            dismiss()
                        }
                    }
                }
            }
            .panelForm()
            .sheet(isPresented: $addingExercise) {
                LoggingExercisePicker(model: model) { exercise, measurement, equipment in
                    guard measurement.supports(equipment) else {
                        model.storageError = "Choose compatible equipment for this measurement."
                        return false
                    }
                    draft.addExercise(exercise, equipment: equipment, measurement: measurement)
                    model.storageError = nil
                    return true
                }
            }
        }
    }

    @ViewBuilder private var details: some View {
        Picker("Routine template", selection: $draft.versionID) {
            Text("Standalone workout").tag(nil as UUID?)
            ForEach(model.records.routineVersions.reversed()) { version in
                Text("\(version.name) · v\(version.revision)").tag(Optional(version.id))
            }
        }.onChange(of: draft.versionID) { selectTemplate() }
        if draft.versionID == nil { TextField("Workout name", text: $draft.name) }
        DatePicker("Start", selection: $draft.start, in: ...Date())
        LabeledContent("Duration in minutes") {
            TextField("Optional", text: $draft.minutes).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityLabel("Duration in minutes, optional")
        }
    }

    private func selectTemplate() {
        let template = draft.versionID.flatMap(model.records.version)
        draft.exercises = HistoryEditDraft(template: template, day: WorkoutDate(draft.start), start: draft.start, unit: unit).exercises
    }
}

private struct SessionEditorExercise: View {
    @Binding var exercise: HistoryExerciseDraft
    let unit: WeightUnit

    var body: some View {
        Section {
            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, item in
                SessionEditorSet(entry: exercise.entry, order: index + 1, set: binding(item)) { exercise.sets.removeAll { $0.id == item.id } }
            }
            Button("Add set") { exercise.sets.append(HistorySetDraft(unit: unit)) }.frame(minHeight: 44)
            TextField("Exercise notes", text: $exercise.notes, axis: .vertical)
        } header: {
            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.entry.variant.exercise.name).font(.headline).foregroundStyle(Palette.ink)
                Text(exercise.entry.historyEquipmentName).font(.caption).foregroundStyle(Palette.muted)
            }.textCase(nil)
        }
    }

    /// Looks the set up by id, so removing a row never leaves a stale index behind.
    private func binding(_ item: HistorySetDraft) -> Binding<HistorySetDraft> {
        Binding(get: { exercise.sets.first { $0.id == item.id } ?? item },
                set: { value in if let index = exercise.sets.firstIndex(where: { $0.id == item.id }) { exercise.sets[index] = value } })
    }
}

private struct SessionEditorSet: View {
    let entry: PlannedExercise
    let order: Int
    @Binding var set: HistorySetDraft
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(set.row.purpose == .warmUp ? "Warm-up set \(order)" : "Set \(order)").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                    if let target = set.row.prescription { Hint("Plan \(target.sessionBrief(entry, unit: set.input.unit))") }
                }
                Spacer(minLength: 8)
                Picker("Set status", selection: $set.row.status) {
                    Text("Unfinished").tag(WorkoutSetStatus.pending)
                    Text("Performed").tag(WorkoutSetStatus.completed)
                    Text("Skipped").tag(WorkoutSetStatus.skipped)
                }.labelsHidden().frame(minHeight: 44)
            }
            if set.row.status == .completed { results }
            if set.row.prescription == nil { Button("Remove set", role: .destructive, action: remove).buttonStyle(.borderless).font(.subheadline).frame(minHeight: 44) }
        }
    }

    /// Converted loads carry long decimals. The field shows a clean number and the exact value stays until it is edited.
    private func tidy(_ value: Binding<String>) -> Binding<String> {
        func clean(_ text: String) -> String {
            guard entry.variant.measurement.isPhysicalLoad, let dot = text.lastIndex(where: { ".,".contains($0) }), text[dot...].count > 3,
                  let number = Double(text.replacingOccurrences(of: ",", with: ".")) else { return text }
            let quarter = (number * 4).rounded() / 4
            return (abs(number - quarter) < 0.03 ? quarter : number).formatted(.number.grouping(.never).precision(.fractionLength(0...(abs(number - quarter) < 0.03 ? 2 : 1))))
        }
        return Binding(get: { clean(value.wrappedValue) }, set: { if $0 != clean(value.wrappedValue) { value.wrappedValue = $0 } })
    }

    private var sided: Bool {
        let counting = entry.variant.measurement.repCounting
        return counting == .separateSides || (counting != .total && set.input.separateSides == true)
    }

    @ViewBuilder private var results: some View {
        let measurement = entry.variant.measurement
        let amount = measurement.loggingAmountLabel(set.input.unit), keys: UIKeyboardType = measurement.isMachineSetting ? .default : .decimalPad
        HStack(alignment: .bottom, spacing: 10) {
            if let amount { SessionField(title: sided ? "Left \(amount)" : amount, text: tidy($set.input.amount), keyboard: keys) }
            if let counting = measurement.repCounting {
                SessionField(title: sided ? "Left reps" : counting == .perSide ? "Reps per side" : "Reps", text: $set.input.reps, keyboard: .numberPad)
            }
        }
        if sided {
            HStack(alignment: .bottom, spacing: 10) {
                if let amount {
                    SessionField(title: "Right \(amount)", text: tidy(Binding(get: { set.input.rightAmount ?? "" }, set: { set.input.rightAmount = $0 })), keyboard: keys)
                }
                if measurement.repCounting != nil { SessionField(title: "Right reps", text: $set.input.rightReps, keyboard: .numberPad) }
            }
        }
        if measurement.repCounting == .perSide || measurement.repCounting == nil {
            Toggle("Log left and right", isOn: Binding(get: { set.input.separateSides == true }, set: { set.input.separateSides = $0 })).font(.subheadline)
        }
        DisclosureGroup("Actual effort") {
            HStack(alignment: .bottom, spacing: 10) {
                SessionField(title: "Actual RIR", text: $set.input.rir, keyboard: .numberPad)
                SessionField(title: "Actual RPE", text: $set.input.rpe, keyboard: .decimalPad)
            }
            Toggle("Reached failure", isOn: $set.input.failure)
        }.font(.subheadline)
    }
}

private struct SessionField: View {
    let title: String
    @Binding var text: String
    let keyboard: UIKeyboardType

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(Palette.muted).accessibilityHidden(true)
            TextField("", text: $text).keyboardType(keyboard).monospacedDigit().padding(.horizontal, 10).frame(minHeight: 44)
                .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border) }
                .accessibilityLabel(title)
        }
    }
}
