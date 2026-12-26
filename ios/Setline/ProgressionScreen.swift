import SwiftUI

struct ProgressionSheet: View {
    let model: TrainingModel
    let unit: WeightUnit
    var routineID: UUID? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var path: [ProgressionRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            RoutinePage(title: "Exercise progression") {
                let versions = model.records.currentRoutines.filter { routineID == nil || $0.routineID == routineID }
                if versions.isEmpty { VStack { Hint("Save a routine to configure progression for its exercises.") }.panel() }
                ForEach(versions) { version in
                    VStack(alignment: .leading, spacing: 4) {
                        CardHeading(title: version.name).padding(.bottom, 6)
                        ForEach(version.exercises) { row in
                            RoutineRule()
                            NavigationLink(value: ProgressionRoute(routineID: version.routineID, rowID: row.id)) {
                                ProgressionRow(row: row, suggestion: ExerciseProgression.suggest(row, in: version, records: model.records))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .panel()
                }
            }
            .navigationDestination(for: ProgressionRoute.self) { ProgressionDetail(model: model, unit: unit, routineID: $0.routineID, rowID: $0.rowID) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            #if DEBUG
            .onAppear {
                if path.isEmpty, UserDefaults.standard.bool(forKey: "progressionDetail"), let version = model.records.currentRoutines.first(where: { $0.routineID == routineID }) {
                    path = [ProgressionRoute(routineID: version.routineID, rowID: version.exercises[0].id)]
                }
            }
            #endif
        }
    }
}

private struct ProgressionRoute: Hashable { let routineID: UUID; let rowID: UUID }

private struct ProgressionRow: View {
    let row: PlannedExercise
    let suggestion: ProgressionSuggestion

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.variant.exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                Text([row.historyEquipmentName, suggestion.action.rawValue, suggestion.sourceDate?.short].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.purple).accessibilityHidden(true)
        }
        .padding(.vertical, 6).frame(minHeight: 44).contentShape(Rectangle())
    }
}

private struct ProgressionDetail: View {
    let model: TrainingModel
    let unit: WeightUnit
    let routineID: UUID
    let rowID: UUID
    var pinnedVersionID: UUID? = nil
    @State private var configure = false
    @State private var editingTargets = false
    @State private var status: String?
    @State private var showCurrent = false
    @State private var problem: String?

    var body: some View {
        Group {
            let version = (!showCurrent ? pinnedVersionID.flatMap(model.records.version) : nil) ??
                model.records.currentRoutines.first(where: { $0.routineID == routineID })
            if let version,
               let row = version.exercises.first(where: { $0.id == rowID }) {
                review(version, row: row)
            } else { RoutinePage(title: "Exercise progression") { Hint("This exercise slot is no longer in the routine.") } }
        }
    }

    private func review(_ version: RoutineVersion, row: PlannedExercise) -> some View {
        let rule = model.records.progressionRule(for: row)
        let suggestion = ExerciseProgression.suggest(row, in: version, records: model.records)
        return RoutinePage(title: row.variant.exercise.name) {
            VStack(alignment: .leading, spacing: 10) {
                CardHeading(title: "\(version.name) · Version \(version.revision)")
                Hint(row.historyEquipmentName)
                if row.progressionModes.isEmpty {
                    Hint("Name the specific machine or cable station in the routine to use progression for this exercise.")
                } else {
                    Button(rule.map { "Edit rule · \($0.mode.rawValue)" } ?? "Configure progression rule") { configure = true }.buttonStyle(SecondaryButton())
                }
                if let status { Text(status).font(.footnote.weight(.semibold)).foregroundStyle(Palette.purple) }
                RoutineProblem(text: problem)
            }
            .panel()
            VStack(alignment: .leading, spacing: 8) {
                CardHeading(title: "Planned targets")
                ForEach(row.workingSets.indices, id: \.self) { index in
                    blockLine(index, row.summary(row.workingSets[index], unit: unit, fractionDigits: 0...4))
                }
            }
            .panel()
            suggestionCard(suggestion, version: version, row: row)
            if let day = suggestion.sourceDate { results(suggestion, row: row, day: day) }
        }
        .sheet(isPresented: $configure) { ProgressionRuleEditor(model: model, unit: unit, version: version, row: row, rule: rule) }
        .sheet(isPresented: $editingTargets) {
            ProgressionTargetEditor(model: model, unit: unit, version: version, row: row, suggestion: suggestion) { scope in
                showCurrent = scope == .routine
                status = scope == .routine ? "Edited targets saved as a new routine version." : "Edited targets queued for the next matching workout."
            }
        }
    }

    private func blockLine(_ index: Int, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Block \(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
            Text(text).font(.subheadline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func suggestionCard(_ suggestion: ProgressionSuggestion, version: RoutineVersion, row: PlannedExercise) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: "Suggestion · \(suggestion.action.rawValue)")
            Hint(suggestion.reason)
            ForEach(suggestion.changes.keys.sorted(), id: \.self) { index in
                if let prescription = suggestion.changes[index] {
                    let before = row.summary(row.workingSets[index], unit: unit, fractionDigits: 0...4)
                    let after = (suggestion.replacements[index] ?? [prescription]).map { row.summary($0, unit: unit, fractionDigits: 0...4) }.joined(separator: " + ")
                    blockLine(index, "\(before) → \(after.isEmpty ? "Remove block" : after)")
                }
            }
            if !suggestion.changes.isEmpty {
                if let warning = suggestion.warning { Text(warning).font(.footnote).foregroundStyle(Palette.purple) }
                FlowLayout {
                    Button("Apply once") { apply(suggestion, version: version, row: row, scope: .once) }.buttonStyle(PrimaryButton())
                    if model.records.currentRoutines.contains(where: { $0.id == version.id }) {
                        Button("Update routine") { apply(suggestion, version: version, row: row, scope: .routine) }.buttonStyle(SecondaryButton())
                    }
                    Button("Edit recommendation") { editingTargets = true }.buttonStyle(SecondaryButton())
                    Button(suggestion.warning == nil ? "Dismiss" : "Hold for now") { apply(suggestion, version: version, row: row, scope: .dismiss) }.buttonStyle(SecondaryButton())
                }
            }
        }
        .panel()
    }

    private func results(_ suggestion: ProgressionSuggestion, row: PlannedExercise, day: WorkoutDate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: "Actual results")
            Hint("\(suggestion.sourceName ?? "Workout") · \(day.short)")
            ForEach(suggestion.evidence) { item in RoutineRule(); evidence(item, row: row, assessment: suggestion.assessment[item.order]) }
            if !suggestion.excluded.isEmpty {
                DisclosureGroup("Sets outside the rule (\(suggestion.excluded.count))") {
                    VStack(alignment: .leading, spacing: 10) { ForEach(suggestion.excluded) { evidence($0, row: row) } }
                }
            }
        }
        .panel()
    }

    private func apply(_ suggestion: ProgressionSuggestion, version: RoutineVersion, row: PlannedExercise, scope: ProgressionScope) {
        problem = model.routineProblem(unless: model.updateUserData { try $0.acceptProgression(suggestion, versionID: version.id, rowID: row.id, scope: scope) })
        if problem == nil {
            switch scope {
            case .routine: showCurrent = true; status = "Recommendation saved as a new routine version."
            case .once: status = "Queued for the next matching workout."
            case .dismiss: status = "Recommendation dismissed."
            }
        }
    }

    private func evidence(_ item: HistorySet, row: PlannedExercise, assessment: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(item.purpose == .warmUp ? "Warm-up" : "Set") \(item.order)").font(.subheadline.weight(.semibold))
            if let plan = item.prescription.map(singleSet) {
                Text("Prescribed · \(row.summary(plan, unit: unit, fractionDigits: 0...4))").font(.caption).foregroundStyle(Palette.muted)
            }
            if let result = item.result {
                Text("Actual · \(result.summary(unit: unit, measurement: row.variant.measurement, fractionDigits: 0...4))").font(.subheadline)
            } else { Text(item.status == .skipped ? "Skipped" : "Unfinished").font(.subheadline) }
            if let assessment { Text(assessment).font(.caption.weight(.semibold)).foregroundStyle(Palette.purple) }
        }
    }

    private func singleSet(_ prescription: SetPrescription) -> SetPrescription {
        var result = prescription
        result.sets = 1
        return result
    }
}

private struct ProgressionRuleEditor: View {
    let model: TrainingModel
    let unit: WeightUnit
    let version: RoutineVersion
    let row: PlannedExercise
    let rule: ProgressionRule?
    @Environment(\.dismiss) private var dismiss
    @State private var mode: ProgressionMode?
    @State private var topSessions: Int
    @State private var allowExtraSet: Bool
    @State private var plateauSessions: Int
    @State private var volumeCap: Int
    @State private var effort: ProgressionRule.Effort
    @State private var step: String
    @State private var effortLimit: String
    @State private var problem: String?

    init(model: TrainingModel, unit: WeightUnit, version: RoutineVersion, row: PlannedExercise, rule: ProgressionRule?) {
        self.model = model
        self.unit = unit
        self.version = version
        self.row = row
        self.rule = rule
        _mode = State(initialValue: model.records.disabledProgression?.contains(row.variant.key) == true ? nil :
            (rule?.mode ?? row.progressionModes.first))
        _topSessions = State(initialValue: rule?.topSessions ?? 2)
        _allowExtraSet = State(initialValue: rule?.allowExtraSet ?? false)
        _plateauSessions = State(initialValue: rule?.plateauSessions ?? 3)
        _volumeCap = State(initialValue: rule?.volumeCap ?? 6)
        _effort = State(initialValue: rule?.effort ?? .none)
        _step = State(initialValue: Self.stepText(rule, unit: unit))
        _effortLimit = State(initialValue: rule?.effortLimit.map { $0.formatted() } ?? "")
    }

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Progression rule") {
                VStack(alignment: .leading, spacing: 12) {
                    RoutineChoice(label: "Progression method", selection: $mode, options: [(nil, "Off")] + row.progressionModes.map { (Optional($0), $0.rawValue) })
                    if let mode { fields(mode) }
                }
                .panel()
                RoutineProblem(text: problem)
                Button("Save rule", action: save).buttonStyle(PrimaryButton(fullWidth: true))
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    @ViewBuilder private func fields(_ mode: ProgressionMode) -> some View {
        if mode != .reps {
            RoutineField(label: "Smallest available increment (\(stepLabel(mode)))", text: $step, keyboard: .decimalPad)
            RoutineStepper(label: "Sessions required to increase", value: $topSessions, range: 2...12)
        }
        RoutineChoice(label: "Use recorded effort", selection: $effort, options: ProgressionRule.Effort.allCases.map { ($0, $0.rawValue) })
        if effort != .none { RoutineField(label: "Effort threshold", text: $effortLimit, keyboard: .decimalPad) }
        Toggle("Allow an extra working set on a plateau", isOn: $allowExtraSet).font(.subheadline).frame(minHeight: 44)
        if allowExtraSet {
            RoutineStepper(label: "Plateau sessions", value: $plateauSessions, range: 2...12)
            RoutineStepper(label: "Working set cap", value: $volumeCap, range: 1...30)
            Hint("Adding a set also needs effort in reserve or a favorable readiness check-in.")
        }
    }

    private func stepLabel(_ mode: ProgressionMode) -> String {
        if mode == .duration { return "seconds" }
        if mode == .distance { return "meters" }
        if case .weightReps(.perDumbbell, _) = row.variant.measurement { return "\(unit.rawValue) per dumbbell" }
        return unit.rawValue
    }

    private static func stepText(_ rule: ProgressionRule?, unit: WeightUnit) -> String {
        guard let rule, let step = rule.step else { return "" }
        return (step / (rule.mode.isMass ? unit.kilogramsPerUnit : 1)).formatted(.number.precision(.fractionLength(0...6)))
    }

    private func save() {
        let configuration = mode.map { mode in
            let value = try? Double(step, format: .number, lenient: false)
            let amount = rule?.mode == mode && step == Self.stepText(rule, unit: unit) ? rule?.step :
                value.map { $0 * (mode.isMass ? unit.kilogramsPerUnit : 1) }
            let limit = effort == .none ? nil : (try? Double(effortLimit, format: .number, lenient: false))
            return ProgressionRule(mode: mode, threshold: .top, miss: .stepBack, step: mode == .reps ? nil : amount,
                effort: effort, effortLimit: limit, topSessions: topSessions, allowExtraSet: allowExtraSet,
                plateauSessions: plateauSessions, volumeCap: volumeCap)
        }
        problem = model.routineProblem(unless: model.updateUserData { try $0.saveProgressionRule(configuration, versionID: version.id, rowID: row.id) })
        if problem == nil { dismiss() }
    }
}

struct WorkoutRecommendations: View {
    let model: TrainingModel
    let version: RoutineVersion
    let unit: WeightUnit
    var exerciseIDs: Set<UUID>? = nil
    @State private var selected: PlannedExercise?
    @State private var expanded = true

    var body: some View {
        if version.revision > 0 {
            let entries = version.exercises.filter { exerciseIDs?.contains($0.id) ?? true }
            if !entries.isEmpty {
                DisclosureGroup("Workout recommendations", isExpanded: $expanded) {
                    ForEach(entries) { row in
                        let suggestion = ExerciseProgression.suggest(row, in: version, records: model.records)
                        if suggestion.action != .off {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(row.variant.exercise.name) · \(suggestion.action.rawValue)").font(.subheadline.weight(.semibold))
                                Text(suggestion.reason).font(.caption)
                                if let queued = model.records.progressionDecisions?.first(where: {
                                    $0.versionID == version.id && $0.rowID == row.id
                                })?.working {
                                    let summary = queued.map { row.summary($0, unit: unit, fractionDigits: 0...4) }.joined(separator: " + ")
                                    Text("Queued targets · \(summary)").font(.caption)
                                }
                                ForEach(suggestion.changes.keys.sorted(), id: \.self) { index in
                                    if let changed = suggestion.changes[index] {
                                        let before = row.summary(row.workingSets[index], unit: unit, fractionDigits: 0...4)
                                        let after = (suggestion.replacements[index] ?? [changed]).map {
                                            row.summary($0, unit: unit, fractionDigits: 0...4)
                                        }.joined(separator: " + ")
                                        Text("\(before) → \(after.isEmpty ? "Remove block" : after)").font(.caption)
                                    }
                                }
                                if let warning = suggestion.warning { Text(warning).font(.caption).foregroundStyle(Palette.purple) }
                                Button("Review \(row.variant.exercise.name)") { selected = row }.buttonStyle(SecondaryButton())
                            }.padding(.vertical, 6)
                        }
                    }
                }
                .sheet(item: $selected) { row in
                    NavigationStack {
                        ProgressionDetail(model: model, unit: unit, routineID: version.routineID, rowID: row.id, pinnedVersionID: version.id)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { selected = nil } } }
                    }
                }
            }
        }
    }
}
