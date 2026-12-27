import SwiftUI

/// Creates a goal or changes the target of an existing one.
struct GoalForm: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GoalDraft
    @State private var problem: String?
    @FocusState private var typing: Bool

    /// The only kind of goal to offer. Nil lets the person choose.
    private let only: TrainingGoal.Kind?

    init(model: TrainingModel, unit: WeightUnit, goal: TrainingGoal?, only: TrainingGoal.Kind? = nil) {
        self.model = model
        self.unit = unit
        self.only = only
        var draft = GoalDraft(editing: goal, unit: unit)
        if goal == nil, let only { draft.kind = only }
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                if draft.editing == nil, only == nil { choices.listRowBackground(Palette.surface) }
                Section {
                    HStack(spacing: 12) {
                        Text(draft.kind == .weekly ? "Workouts per week" : "Target (\(unit.rawValue))").layoutPriority(1).accessibilityHidden(true)
                        TextField("0", text: $draft.text)
                            .keyboardType(draft.kind == .weekly ? .numberPad : .decimalPad)
                            .multilineTextAlignment(.trailing).font(.title3.weight(.semibold)).monospacedDigit()
                            .focused($typing).frame(minHeight: 44).accessibilityLabel(draft.kind == .weekly ? "Workouts per week" : "Target in \(unit.name.lowercased())")
                    }
                } header: {
                    if let title = draft.editing?.title ?? only?.label { Text(title) }
                } footer: {
                    if let problem { Text(problem).font(.footnote).foregroundStyle(Palette.red) }
                }
                .listRowBackground(Palette.surface)
                Section {
                    Button("Save goal", action: save).buttonStyle(PrimaryButton(fullWidth: true))
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            .navigationTitle(draft.editing == nil ? "New goal" : "Edit goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .panelForm()
        }
        .onAppear {
            if draft.editing == nil, draft.exerciseID == nil { choose(GoalLifts.trained(model).first ?? GoalLifts.all(model).first) }
            typing = true
        }
        .onChange(of: draft.kind) { problem = nil }
        .onChange(of: draft.text) { problem = nil }
    }

    private var choices: some View {
        Section {
            Picker("Goal type", selection: $draft.kind) {
                Text("Lift (estimated 1RM)").tag(TrainingGoal.Kind.strength)
                Text("Bodyweight").tag(TrainingGoal.Kind.bodyweight)
                Text("Workouts per week").tag(TrainingGoal.Kind.weekly)
            }
            .frame(minHeight: 44)
            if draft.kind == .strength {
                NavigationLink {
                    GoalLiftPicker(model: model, selection: draft.exerciseID, choose: choose)
                } label: {
                    LabeledContent("Lift", value: draft.name ?? "Choose").frame(minHeight: 44)
                }
            }
        }
    }

    private func choose(_ exercise: Exercise?) {
        draft.exerciseID = exercise?.id
        draft.name = exercise?.name
        problem = nil
    }

    private func save() {
        do {
            let goal = try draft.goal(goals: model.records.goals ?? [], summary: model.summary())
            if model.saveGoal(goal) { Haptics.play(.success); return dismiss() }
            // Shown here, so the app's own storage alert does not repeat it.
            problem = model.storageError
            model.storageError = nil
        } catch {
            problem = (error as? TrainingDataError)?.localizedDescription ?? "Check this goal and try again."
        }
    }
}

extension TrainingGoal {
    var title: String { kind == .strength ? name ?? kind.label : kind.label }
}

/// Free-weight lifts, the ones an estimated 1RM can be worked out for.
@MainActor
private enum GoalLifts {
    static func all(_ model: TrainingModel) -> [Exercise] {
        let kinds: Set<EquipmentKind> = [.barbell, .dumbbell, .kettlebell]
        return model.library.filter { $0.profile?.equipmentKind.map(kinds.contains) ?? false }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func trained(_ model: TrainingModel) -> [Exercise] {
        let done = Set(model.records.sessions.flatMap { $0.plan.exercises.map(\.variant.exercise.id) })
        return all(model).filter { done.contains($0.id) }
    }
}

private struct GoalLiftPicker: View {
    let model: TrainingModel
    let selection: UUID?
    let choose: (Exercise) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let trained = GoalLifts.trained(model).filter(matches)
        let known = Set(trained.map(\.id))
        let rest = GoalLifts.all(model).filter { !known.contains($0.id) && matches($0) }
        List {
            if !trained.isEmpty { Section("Trained") { ForEach(trained, content: row) } }
            if !rest.isEmpty { Section("Library") { ForEach(rest, content: row) } }
            if trained.isEmpty, rest.isEmpty { Text("No matching lifts").foregroundStyle(Palette.muted).listRowBackground(Palette.surface) }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search lifts")
        .navigationTitle("Lift").navigationBarTitleDisplayMode(.inline)
        .panelForm()
    }

    private func matches(_ exercise: Exercise) -> Bool {
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty || exercise.name.localizedStandardContains(words)
    }

    private func row(_ exercise: Exercise) -> some View {
        Button { choose(exercise); dismiss() } label: {
            HStack {
                Text(exercise.name).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                if exercise.id == selection { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).listRowBackground(Palette.surface)
        .accessibilityAddTraits(exercise.id == selection ? .isSelected : [])
    }
}
