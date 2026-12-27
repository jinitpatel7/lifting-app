import SwiftUI

struct RoutineEditor: View {
    let model: TrainingModel
    let unit: WeightUnit
    let original: RoutineVersion?
    let sessionID: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var routineID: UUID
    @State private var name: String
    @State private var categoryID: UUID?
    @State private var rows: [ExercisePlanDraft]
    @State private var groups: [RoutineGroup]
    @State private var expanded: Set<UUID>
    @State private var picking = false
    @State private var dropTarget: UUID?
    @State private var categoryName = ""
    @State private var error: String?
    private let focused: UUID?

    init(model: TrainingModel, unit: WeightUnit, original: RoutineVersion? = nil, sessionID: UUID? = nil, focusedExerciseID: UUID? = nil) {
        self.model = model
        self.unit = unit
        self.original = original
        self.sessionID = sessionID
        var focused = focusedExerciseID
        #if DEBUG
        if focused == nil, UserDefaults.standard.bool(forKey: "routineExpanded") { focused = original?.exercises.first?.id }
        #endif
        self.focused = focused
        _routineID = State(initialValue: original?.routineID ?? UUID())
        _name = State(initialValue: original?.name ?? "")
        _categoryID = State(initialValue: original?.categoryID)
        _rows = State(initialValue: original?.exercises.map { ExercisePlanDraft($0, unit: unit) } ?? [])
        _groups = State(initialValue: original?.groups ?? [])
        _expanded = State(initialValue: focused.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                RoutinePage(title: sessionID != nil ? "Edit this workout" : original == nil ? "New routine" : "Edit routine") {
                    details
                    HStack(alignment: .firstTextBaseline) {
                        CardHeading(title: "Exercises")
                        Spacer(minLength: 8)
                        Text("\(rows.count) planned").font(.footnote).foregroundStyle(Palette.muted)
                    }
                    .padding(.top, 4)
                    ForEach(rows) { row in card(row).id(row.id) }
                    Button { picking = true } label: { Label("Add exercise", systemImage: "plus") }.buttonStyle(SecondaryButton(fullWidth: true))
                    advanced
                }
                .onAppear { if let focused, rows.first?.id != focused { proxy.scrollTo(focused, anchor: .top) } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(isPresented: $picking) {
                RoutineExercisePicker(model: model) { exercise in
                    let row = ExercisePlanDraft(exercise: exercise, equipment: model.records.equipment)
                    rows.append(row)
                    expanded.insert(row.id)
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    RoutineField(label: "Routine name", text: $name)
                    if sessionID == nil {
                        RoutineChoice(label: "Category", selection: $categoryID,
                                      options: [(nil, "Uncategorized")] + (model.records.routineCategories ?? []).map { (Optional($0.id), $0.name) })
                    }
                }
                if !rows.isEmpty { MiniMuscleMap(involvement: involvement, height: sessionID == nil ? 130 : 92) }
            }
            if sessionID != nil { Hint("Changes apply to this workout only.") }
            else if original != nil { Hint("Saving creates a routine version for future workouts.") }
        }
        .panel()
    }

    private var involvement: MuscleInvolvement { MuscleInvolvement(rows.compactMap { $0.exercise.profile ?? model.profile($0.exercise.id) }) }

    private func card(_ row: ExercisePlanDraft) -> some View {
        let index = rows.firstIndex { $0.id == row.id } ?? 0
        return RoutineExerciseCard(model: model, unit: unit, row: $rows.routineElement(row), isExpanded: Binding(get: { expanded.contains(row.id) }, set: { open in
            if open { expanded.insert(row.id) } else { expanded.remove(row.id) }
        }), first: index == 0, last: index + 1 == rows.count, shift: { move(row.id, to: index + $0) }, remove: { remove(row.id) })
        .overlay { if dropTarget == row.id { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.accent, lineWidth: 2).allowsHitTesting(false) } }
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)), rows.contains(where: { $0.id == id }) else { return false }
            move(id, to: index)
            return true
        } isTargeted: { over in
            if over { dropTarget = row.id } else if dropTarget == row.id { dropTarget = nil }
        }
    }

    private var advanced: some View {
        DisclosureGroup("Advanced routine options") {
            VStack(alignment: .leading, spacing: 12) {
                if sessionID == nil {
                    RoutineField(label: "New category", text: $categoryName)
                    Button("Create category", action: createCategory).buttonStyle(SecondaryButton()).disabled(categoryName.trimmed.isEmpty)
                }
                ForEach(groups) { group in
                    RoutineGroupCard(group: $groups.routineElement(group), rows: rows, otherGroups: groups.filter { $0.id != group.id }) {
                        groups.removeAll { $0.id == group.id }
                    }
                }
                FlowLayout {
                    Button("Add superset") { addGroup(.superset) }.buttonStyle(SecondaryButton())
                    Button("Add circuit") { addGroup(.circuit) }.buttonStyle(SecondaryButton())
                }
            }
        }
        .panel()
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            RoutineProblem(text: error).frame(maxWidth: .infinity, alignment: .leading)
            Button(sessionID == nil ? "Save routine" : "Save this workout", action: save)
                .buttonStyle(PrimaryButton(fullWidth: true)).disabled(name.trimmed.isEmpty || rows.isEmpty)
        }
        .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 590).frame(maxWidth: .infinity)
        .background(Palette.background.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { RoutineRule() }
    }

    @Environment(\.accessibilityReduceMotion) private var calm

    private func move(_ id: UUID, to target: Int) {
        guard let from = rows.firstIndex(where: { $0.id == id }), rows.indices.contains(target), from != target else { return }
        withAnimation(calm ? nil : .easeOut(duration: 0.2)) { rows.insert(rows.remove(at: from), at: target) }
    }

    private func remove(_ id: UUID) {
        rows.removeAll { $0.id == id }
        expanded.remove(id)
        for index in groups.indices { groups[index].exerciseIDs.removeAll { $0 == id } }
        groups.removeAll { $0.exerciseIDs.count < 2 }
    }

    private func addGroup(_ kind: RoutineGroup.Kind) {
        groups.append(RoutineGroup(kind: kind, exerciseIDs: [], rounds: 3))
    }

    private func createCategory() {
        let category = RoutineCategory(name: categoryName.trimmed)
        error = model.routineProblem(unless: model.addRoutineCategory(category))
        if error == nil {
            categoryID = category.id
            categoryName = ""
        }
    }

    private func save() {
        do {
            let exercises = try rows.map { try $0.planned(unit: unit, allowsUntargetedReps: sessionID != nil) }
            let saved = if let sessionID {
                model.editSessionPlan(sessionID, name: name.trimmed, exercises: exercises, groups: groups)
            } else {
                model.saveRoutine(id: routineID, name: name.trimmed, exercises: exercises, categoryID: categoryID,
                                  groups: groups, expectedVersionID: original?.id)
            }
            error = model.routineProblem(unless: saved)
            if saved { Haptics.play(.success); dismiss() }
        } catch { self.error = error.localizedDescription }
    }
}

private struct RoutineExercisePicker: View {
    let model: TrainingModel
    let pick: (Exercise) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ExerciseLibraryQuery()

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Add exercise") {
                RoutineColumns {
                    RoutineField(label: "Search by name", text: $query.name, prompt: "Bench press")
                    RoutineChoice(label: "Muscle group", selection: $query.muscle, options: [(nil, "All muscles")] + MuscleGroup.allCases.map { (Optional($0), $0.label) })
                    RoutineChoice(label: "Equipment", selection: $query.equipment, options: [(nil, "All equipment")] + LibraryEquipment.choices.map { (Optional($0), $0.label) })
                    RoutineChoice(label: "Collection", selection: $query.collection, options: [ExerciseCollection.all, .favorites, .custom].map { ($0, $0.rawValue) })
                }
                .panel()
                let results = query.results(catalog: model.catalog, custom: model.records.exercises, preferences: model.records.exercisePreferences ?? [:])
                if results.isEmpty { VStack { CardHeading(title: "No matching exercises") }.panel() }
                LazyVStack(spacing: 8) {
                    ForEach(results) { exercise in
                        Button {
                            pick(exercise)
                            dismiss()
                        } label: { RoutineExerciseRow(exercise: exercise, preference: model.exercisePreference(exercise.id), symbol: "plus") }
                        .buttonStyle(.plain)
                    }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct RoutineGroupCard: View {
    @Binding var group: RoutineGroup
    let rows: [ExercisePlanDraft]
    let otherGroups: [RoutineGroup]
    let remove: () -> Void
    @State private var open = true

    var body: some View {
        DisclosureGroup("\(group.kind.rawValue) · \(group.exerciseIDs.count) exercises", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 10) {
                RoutineStepper(label: "Rounds", value: $group.rounds, range: 1...99)
                RoutineColumns {
                    RoutineField(label: "Rest between exercises (s)", text: seconds($group.restBetweenExercises), keyboard: .numberPad)
                    RoutineField(label: "Rest between rounds (s)", text: seconds($group.restBetweenRounds), keyboard: .numberPad)
                }
                Text("Consecutive exercises").font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
                FlowLayout {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        let on = group.exerciseIDs.contains(row.id)
                        let taken = otherGroups.contains { $0.exerciseIDs.contains(row.id) }
                        RoutineChip(label: "\(index + 1). \(row.exercise.name)", on: on) {
                            if on { group.exerciseIDs.removeAll { $0 == row.id } } else { group.exerciseIDs.append(row.id) }
                        }
                        .disabled(taken).opacity(taken ? 0.45 : 1)
                    }
                }
                Button("Remove group", action: remove).buttonStyle(RoutineQuietButton())
            }
        }
        .padding(10).overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border).allowsHitTesting(false) }
    }

    private func seconds(_ value: Binding<Int>) -> Binding<String> {
        Binding(get: { String(value.wrappedValue) }, set: { value.wrappedValue = Int($0.filter(\.isNumber)) ?? 0 })
    }
}

enum MeasurementChoice: String, CaseIterable, Identifiable, Hashable {
    case weight = "Weight and reps", bodyweight = "Bodyweight", added = "Added load", assistance = "Assistance"
    case duration = "Duration", distance = "Distance", setting = "Machine setting"
    var id: Self { self }
    var hasReps: Bool { self != .duration && self != .distance }

    init(_ measurement: Measurement) {
        switch measurement {
        case .weightReps: self = .weight
        case .bodyweight: self = .bodyweight
        case .addedLoad: self = .added
        case .assistance: self = .assistance
        case .duration: self = .duration
        case .distance: self = .distance
        case .machineSetting: self = .setting
        }
    }

    func measurement(basis: LoadBasis, reps: RepCounting) -> Measurement {
        switch self {
        case .weight: .weightReps(basis: basis, reps: reps)
        case .bodyweight: .bodyweight(reps: reps)
        case .added: .addedLoad(reps: reps)
        case .assistance: .assistance(reps: reps)
        case .duration: .duration
        case .distance: .distance
        case .setting: .machineSetting(reps: reps)
        }
    }

    func targetLabel(_ unit: WeightUnit) -> String {
        switch self {
        case .duration: "Duration (seconds)"
        case .distance: "Distance (meters)"
        case .setting: "Machine setting"
        default: "Target load (\(unit.rawValue))"
        }
    }

    func amount(_ input: String, unit: WeightUnit) throws -> SetAmount? {
        guard self != .bodyweight, !input.trimmed.isEmpty else { return nil }
        if self == .setting { return .machineSetting(input.trimmed) }
        guard let value = try? Double(input.trimmed, format: .number, lenient: false), value.isFinite,
              let mass = Mass(value, unit: unit) else {
            throw TrainingDataError.invalidRecord("Enter a valid nonnegative number for \(targetLabel(unit).lowercased()).")
        }
        switch self {
        case .duration: return .durationSeconds(value)
        case .distance: return .distanceMeters(value)
        case .added: return .addedLoad(mass)
        case .assistance: return .assistance(mass)
        default: return .weight(mass)
        }
    }
}

private struct ExercisePlanDraft: Identifiable {
    var id = UUID()
    let exercise: Exercise
    var equipment: Equipment?
    var choice: MeasurementChoice
    var basis: LoadBasis = .total
    var counting: RepCounting = .total
    var warmUps: [SetPlanDraft] = []
    var work: [SetPlanDraft] = [SetPlanDraft()]

    var label: String { "\(work.count) working \(work.count == 1 ? "block" : "blocks")" + (warmUps.isEmpty ? "" : " · \(warmUps.count) warm-up") }

    init(exercise: Exercise, equipment: [Equipment]) {
        let usual = exercise.usualVariant(equipment: equipment)
        self.exercise = exercise
        self.equipment = usual.equipment
        choice = MeasurementChoice(usual.measurement)
        if case .weightReps(let loadBasis, _) = usual.measurement { basis = loadBasis }
        counting = usual.measurement.repCounting ?? .total
    }

    init(_ entry: PlannedExercise, unit: WeightUnit) {
        id = entry.id
        exercise = entry.variant.exercise
        equipment = entry.variant.equipment
        choice = MeasurementChoice(entry.variant.measurement)
        if case .weightReps(let loadBasis, _) = entry.variant.measurement { basis = loadBasis }
        counting = entry.variant.measurement.repCounting ?? .total
        warmUps = (entry.warmUps ?? []).map { SetPlanDraft($0, unit: unit) }
        work = entry.workingSets.map { SetPlanDraft($0, unit: unit) }
    }

    func planned(unit: WeightUnit, allowsUntargetedReps: Bool) throws -> PlannedExercise {
        let measurement = choice.measurement(basis: basis, reps: counting)
        guard measurement.supports(equipment) else {
            throw TrainingDataError.invalidRecord("Choose compatible equipment for \(exercise.name).")
        }
        let working = try work.map {
            try $0.prescription(choice: choice, measurement: measurement, unit: unit, allowsUntargetedReps: allowsUntargetedReps)
        }
        guard let first = working.first else { throw TrainingDataError.invalidRecord("Add a working set block for \(exercise.name).") }
        let warm = try warmUps.map {
            try $0.prescription(choice: choice, measurement: measurement, unit: unit, allowsUntargetedReps: allowsUntargetedReps)
        }
        return PlannedExercise(id: id, variant: ExerciseVariant(exercise: exercise, equipment: equipment, measurement: measurement),
                               prescription: first, warmUps: warm.isEmpty ? nil : warm,
                               additionalWorkingSets: working.count > 1 ? Array(working.dropFirst()) : nil)
    }
}

private enum EffortChoice: String, CaseIterable, Identifiable, Hashable {
    case none = "None", rir = "RIR", rpe = "RPE", failure = "To failure"
    var id: Self { self }
}

private struct SetPlanDraft: Identifiable {
    var id = UUID()
    var count = "1"
    var minReps = ""
    var maxReps = ""
    var amount = ""
    var rest = ""
    var effortChoice: EffortChoice = .none
    var effortValue = ""
    var structure: SetStructure = .straight
    var amrap = false
    private var originalTarget: SetAmount?
    private var originalAmount = ""
    private var progressionFloor: Int?

    init() {}

    init(_ prescription: SetPrescription, unit: WeightUnit) {
        count = String(prescription.sets)
        minReps = prescription.reps.map { String($0.minimum) } ?? ""
        maxReps = prescription.reps.map { String($0.maximum) } ?? ""
        rest = prescription.restSeconds.map { String($0) } ?? ""
        structure = prescription.structure ?? .straight
        amrap = prescription.amrap == true
        if let rir = prescription.repsInReserve { effortChoice = .rir; effortValue = String(rir) }
        if case .rpe(let rpe) = prescription.effort { effortChoice = .rpe; effortValue = rpe.formatted(.number.grouping(.never)) }
        if prescription.effort == .failure { effortChoice = .failure }
        switch prescription.target {
        case .weight(let mass), .assistance(let mass), .addedLoad(let mass):
            amount = mass.value(in: unit).formatted(.number.grouping(.never).precision(.fractionLength(0...6)))
        case .durationSeconds(let value), .distanceMeters(let value): amount = value.formatted(.number.grouping(.never))
        case .machineSetting(let label): amount = label
        case nil: break
        }
        originalTarget = prescription.target
        originalAmount = amount
        progressionFloor = prescription.progressionFloor
    }

    mutating func clearTarget() {
        amount = ""
        originalTarget = nil
        originalAmount = ""
    }

    func prescription(choice: MeasurementChoice, measurement: Measurement, unit: WeightUnit, allowsUntargetedReps: Bool) throws -> SetPrescription {
        guard let sets = Int(count.trimmed), sets > 0 else { throw TrainingDataError.invalidRecord("Each set block needs a positive set count.") }
        var reps: RepRange?
        if choice.hasReps, (!amrap && !allowsUntargetedReps) || !minReps.trimmed.isEmpty || !maxReps.trimmed.isEmpty {
            guard let minimum = Int(minReps.trimmed), let maximum = Int(maxReps.trimmed.isEmpty ? minReps.trimmed : maxReps.trimmed) else {
                throw TrainingDataError.invalidRecord("Enter a rep range or enable AMRAP.")
            }
            reps = RepRange(minimum: minimum, maximum: maximum)
        }
        var restSeconds: Int?
        if !rest.trimmed.isEmpty {
            guard let seconds = Int(rest.trimmed) else { throw TrainingDataError.invalidRecord("Enter rest in whole seconds.") }
            restSeconds = seconds
        }
        var rir: Int?
        var effort: EffortTarget?
        switch effortChoice {
        case .none: break
        case .failure: effort = .failure
        case .rir:
            guard let value = Int(effortValue.trimmed) else { throw TrainingDataError.invalidRecord("Enter target RIR as a whole number.") }
            rir = value
        case .rpe:
            guard let value = try? Double(effortValue.trimmed, format: .number, lenient: false) else {
                throw TrainingDataError.invalidRecord("Enter target RPE from 1 to 10.")
            }
            effort = .rpe(value)
        }
        let target = amount == originalAmount && originalTarget != nil ? originalTarget : try choice.amount(amount, unit: unit)
        let floor = reps.flatMap { range in progressionFloor.map { min($0, range.minimum) } }
        let result = SetPrescription(sets: sets, reps: reps, target: target, repsInReserve: rir, restSeconds: restSeconds,
                                     structure: structure == .straight ? nil : structure, amrap: choice.hasReps && amrap ? true : nil,
                                     effort: effort, progressionFloor: floor)
        guard result.isValid(for: measurement, allowsUntargetedReps: allowsUntargetedReps) else {
            throw TrainingDataError.invalidRecord("Check the rep range, target, rest, and effort for each set block.")
        }
        return result
    }
}

struct ProgressionTargetEditor: View {
    let model: TrainingModel
    let unit: WeightUnit
    let version: RoutineVersion
    let row: PlannedExercise
    let suggestion: ProgressionSuggestion
    let accepted: (ProgressionScope) -> Void
    @State private var draft: ExercisePlanDraft
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(model: TrainingModel, unit: WeightUnit, version: RoutineVersion, row: PlannedExercise,
         suggestion: ProgressionSuggestion, accepted: @escaping (ProgressionScope) -> Void) {
        self.model = model
        self.unit = unit
        self.version = version
        self.row = row
        self.suggestion = suggestion
        self.accepted = accepted
        _draft = State(initialValue: ExercisePlanDraft(row.replacingWorkingSets(suggestion.workingSets(for: row)), unit: unit))
    }

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Edit recommendation") {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeading(title: "Suggested working targets")
                    ForEach(Array(draft.work.enumerated()), id: \.element.id) { index, block in
                        RoutineSetBlock(block: $draft.work.routineElement(block), title: "Working block \(index + 1)", choice: draft.choice, unit: unit)
                    }
                }
                .panel()
                RoutineProblem(text: error)
                Button("Apply edited targets once") { save(.once) }.buttonStyle(PrimaryButton(fullWidth: true))
                if model.records.currentRoutines.contains(where: { $0.id == version.id }) {
                    Button("Update routine with edits") { save(.routine) }.buttonStyle(SecondaryButton(fullWidth: true))
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func save(_ scope: ProgressionScope) {
        do {
            let edited = try draft.planned(unit: unit, allowsUntargetedReps: false)
            error = model.routineProblem(unless: model.updateUserData {
                try $0.acceptProgression(suggestion, versionID: version.id, rowID: row.id, scope: scope, edited: edited)
            })
            if error == nil {
                accepted(scope)
                dismiss()
            }
        } catch { self.error = error.localizedDescription }
    }
}

/// One exercise in the plan. Drag the handle or use the arrows to reorder.
private struct RoutineExerciseCard: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Binding var row: ExercisePlanDraft
    @Binding var isExpanded: Bool
    let first: Bool
    let last: Bool
    let shift: (Int) -> Void
    let remove: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Image(systemName: "line.3.horizontal").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.muted)
                    .frame(width: 38, height: 44).contentShape(Rectangle())
                    .draggable(row.id.uuidString) { Text(row.exercise.name).font(.headline).padding(12).background(Palette.lavender) }
                    .accessibilityHidden(true)
                Button { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { isExpanded.toggle() } } label: { title }
                    .buttonStyle(.plain).accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                arrow("arrow.up", "Move \(row.exercise.name) up", by: -1).disabled(first).opacity(first ? 0.3 : 1)
                arrow("arrow.down", "Move \(row.exercise.name) down", by: 1).disabled(last).opacity(last ? 0.3 : 1)
            }
            if isExpanded { fields.padding(.horizontal, 14).padding(.bottom, 6) }
        }
        .padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).surface()
    }

    private var title: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.exercise.name).font(.headline).foregroundStyle(Palette.ink)
                Text(row.label).font(.caption).foregroundStyle(Palette.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                .rotationEffect(.degrees(isExpanded ? 180 : 0)).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
    }

    private func arrow(_ symbol: String, _ label: String, by offset: Int) -> some View {
        Button { shift(offset) } label: { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless).tint(Palette.purple).accessibilityLabel(label)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoutineChoice(label: "Track by", selection: $row.choice, options: MeasurementChoice.allCases.map { ($0, $0.rawValue) })
                .onChange(of: row.choice) { clearTargets() }
            RoutineEquipmentFields(model: model, row: $row, clearTargets: clearTargets)
            ForEach(Array(row.work.enumerated()), id: \.element.id) { index, block in
                RoutineSetBlock(block: $row.work.routineElement(block), title: "Working block \(index + 1)", choice: row.choice, unit: unit,
                                remove: row.work.count > 1 ? { row.work.removeAll { $0.id == block.id } } : nil)
            }
            Button("Add working set block") { row.work.append(SetPlanDraft()) }.buttonStyle(SecondaryButton())
            DisclosureGroup("Warm-up sets") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(row.warmUps.enumerated()), id: \.element.id) { index, block in
                        RoutineSetBlock(block: $row.warmUps.routineElement(block), title: "Warm-up block \(index + 1)", choice: row.choice, unit: unit,
                                        remove: { row.warmUps.removeAll { $0.id == block.id } })
                    }
                    Button("Add warm-up set block") { row.warmUps.append(SetPlanDraft()) }.buttonStyle(SecondaryButton())
                }
            }
            Button("Remove exercise", action: remove).buttonStyle(RoutineQuietButton())
        }
    }

    private func clearTargets() {
        for index in row.work.indices { row.work[index].clearTarget() }
        for index in row.warmUps.indices { row.warmUps[index].clearTarget() }
    }
}

private struct RoutineEquipmentFields: View {
    let model: TrainingModel
    @Binding var row: ExercisePlanDraft
    let clearTargets: () -> Void
    @State private var name = ""
    @State private var kind: EquipmentKind = .machine
    @State private var problem: String?

    var body: some View {
        DisclosureGroup("Equipment and rep convention") {
            VStack(alignment: .leading, spacing: 10) {
                RoutineChoice(label: "Equipment", selection: Binding(get: { row.equipment?.id }, set: { id in
                    row.equipment = model.records.equipment.first { $0.id == id }
                    if row.choice == .setting { clearTargets() }
                }), options: [(nil, "Unspecified")] + model.records.equipment.map { (Optional($0.id), $0.name) })
                RoutineColumns {
                    if row.choice == .weight {
                        RoutineChoice(label: "Load convention", selection: $row.basis, options: [(.total, "Total load"), (.perDumbbell, "Per dumbbell")])
                            .onChange(of: row.basis) { clearTargets() }
                    }
                    if row.choice.hasReps {
                        RoutineChoice(label: "Rep counting", selection: $row.counting, options: [(.total, "Total reps"), (.perSide, "Per side"), (.separateSides, "Separate sides")])
                    }
                }
                RoutineRule()
                RoutineColumns {
                    RoutineField(label: "New equipment name", text: $name)
                    RoutineChoice(label: "Equipment type", selection: $kind, options: EquipmentKind.allCases.map { ($0, $0.rawValue.capitalized) })
                }
                Button("Add equipment", action: add).buttonStyle(SecondaryButton()).disabled(name.trimmed.isEmpty)
                RoutineProblem(text: problem)
            }
        }
    }

    private func add() {
        let equipment = Equipment(name: name.trimmed, kind: kind)
        problem = model.routineProblem(unless: model.addEquipment(equipment))
        guard problem == nil else { return }
        row.equipment = equipment
        name = ""
        if row.choice == .setting { clearTargets() }
    }
}

private struct RoutineSetBlock: View {
    @Binding var block: SetPlanDraft
    let title: String
    let choice: MeasurementChoice
    let unit: WeightUnit
    var remove: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.purple)
                Spacer(minLength: 8)
                if let remove { Button("Remove", action: remove).buttonStyle(RoutineQuietButton()).accessibilityLabel("Remove \(title.lowercased())") }
            }
            RoutineColumns(count: 3) {
                RoutineField(label: "Sets", text: $block.count, keyboard: .numberPad)
                if choice.hasReps {
                    RoutineField(label: "Min reps", text: $block.minReps, spoken: "Minimum reps", keyboard: .numberPad)
                    RoutineField(label: "Max reps", text: $block.maxReps, spoken: "Maximum reps", keyboard: .numberPad)
                }
            }
            RoutineColumns {
                if choice != .bodyweight {
                    RoutineField(label: choice.targetLabel(unit), text: $block.amount, prompt: "Optional", keyboard: choice == .setting ? .default : .decimalPad)
                }
                RoutineField(label: "Rest (seconds)", text: $block.rest, prompt: "Optional", keyboard: .numberPad)
            }
            DisclosureGroup("Set structure and effort") {
                VStack(alignment: .leading, spacing: 10) {
                    RoutineColumns {
                        RoutineChoice(label: "Set structure", selection: $block.structure, options: SetStructure.allCases.map { ($0, $0.rawValue) })
                        RoutineChoice(label: "Target effort", selection: $block.effortChoice, options: EffortChoice.allCases.map { ($0, $0.rawValue) })
                    }
                    if block.effortChoice == .rir || block.effortChoice == .rpe {
                        RoutineField(label: block.effortChoice.rawValue, text: $block.effortValue, spoken: "Target \(block.effortChoice.rawValue)", keyboard: .decimalPad)
                    }
                    if choice.hasReps { Toggle("AMRAP", isOn: $block.amrap).font(.subheadline).frame(minHeight: 44).accessibilityLabel("As many reps as possible") }
                }
            }
        }
        .padding(10).overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border).allowsHitTesting(false) }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
