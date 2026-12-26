import SwiftUI

struct HistoryScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @State private var filter = HistoryFilter()

    var body: some View {
        @Bindable var router = router
        PageHeading(title: "History")
        SelectionControl(label: "History view", selection: $router.history, options: HistoryTab.allCases, title: \.rawValue)
        switch router.history {
        case .overview: HistoryOverview(model: model, unit: unit, filter: $filter)
        case .milestones: HistoryMilestones(model: model, unit: unit)
        case .lifts: HistoryLifts(model: model, unit: unit)
        case .body: HistoryBody(model: model, unit: unit)
        case .sessions: HistorySessions(model: model, unit: unit, filter: $filter)
        }
    }
}

struct HistoryFilters: View {
    let model: TrainingModel
    @Binding var filter: HistoryFilter

    var body: some View {
        let all = WorkoutHistory.filtered(model.records.sessions)
        let routines = all.filter { $0.routineSnapshot.revision > 0 }.map { ($0.routineSnapshot.routineID, $0.routineSnapshot.name) }
        let exercises = all.flatMap { $0.plan.exercises }
        let options = Dictionary(exercises.map { ($0.variant.exercise.id, $0.variant.exercise.name) }, uniquingKeysWith: { first, _ in first })
        let gear = Dictionary(exercises.map { ($0.historyEquipmentKey, $0.historyEquipmentName) }, uniquingKeysWith: { first, _ in first })
        return DisclosureGroup("Filters") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Routine", selection: $filter.routineID) {
                    Text("All routines").tag(nil as UUID?)
                    let names = Dictionary(routines, uniquingKeysWith: { first, _ in first })
                    ForEach(names.keys.sorted { (names[$0] ?? "") < (names[$1] ?? "") }, id: \.self) { id in
                        Text(names[id] ?? "").tag(Optional(id))
                    }
                }
                Picker("Exercise", selection: $filter.exerciseID) {
                    Text("All exercises").tag(nil as UUID?)
                    ForEach(options.keys.sorted { (options[$0] ?? "") < (options[$1] ?? "") }, id: \.self) { id in
                        Text(options[id] ?? "").tag(Optional(id))
                    }
                }
                Picker("Equipment", selection: $filter.equipment) {
                    Text("All equipment").tag("")
                    ForEach(gear.keys.sorted { (gear[$0] ?? "") < (gear[$1] ?? "") }, id: \.self) { id in
                        Text(gear[id] ?? "").tag(id)
                    }
                }
                filterDate("From date", day: $filter.from)
                filterDate("Through date", day: $filter.to)
                Button("Clear filters") { filter = HistoryFilter() }.buttonStyle(SecondaryButton())
            }
        }.padding(14).surface()
    }

    @ViewBuilder private func filterDate(_ title: String, day: Binding<WorkoutDate?>) -> some View {
        Toggle(title, isOn: Binding(get: { day.wrappedValue != nil }, set: { day.wrappedValue = $0 ? WorkoutDate(Date()) : nil }))
        if let value = day.wrappedValue {
            DatePicker(title, selection: Binding(get: { value.localPickerDate }, set: { day.wrappedValue = WorkoutDate($0) }),
                displayedComponents: .date)
        }
    }
}
