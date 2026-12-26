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
    @State private var open: Bool

    init(model: TrainingModel, filter: Binding<HistoryFilter>) {
        self.model = model
        _filter = filter
        var start = filter.wrappedValue.count > 0
        #if DEBUG
        start = start || UserDefaults.standard.bool(forKey: "filtersOpen")
        #endif
        _open = State(initialValue: start)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) { fields.padding(.bottom, 12) } label: {
            HStack(spacing: 8) {
                Text("Filters").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.purple)
                if filter.count > 0 {
                    Text("\(filter.count)").font(.caption.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Palette.action, in: RoundedRectangle(cornerRadius: panelRadius))
                        .accessibilityLabel("\(filter.count) active")
                }
            }
            .frame(minHeight: 44)
        }
        .tint(Palette.purple).padding(.horizontal, 14).surface()
    }

    private var fields: some View {
        let all = WorkoutHistory.filtered(model.records.sessions)
        let rows = all.flatMap { $0.plan.exercises }
        let routines = names(all.filter { $0.routineSnapshot.revision > 0 }.map { ($0.routineSnapshot.routineID, $0.routineSnapshot.name) })
        let exercises = names(rows.map { ($0.variant.exercise.id, $0.variant.exercise.name) })
        let gear = names(rows.map { ($0.historyEquipmentKey, $0.historyEquipmentName) })
        return VStack(alignment: .leading, spacing: 0) {
            choice("Routine", all: "All routines", options: routines, selection: $filter.routineID)
            choice("Exercise", all: "All exercises", options: exercises, selection: $filter.exerciseID)
            choice("Equipment", all: "All equipment", options: gear,
                selection: Binding(get: { filter.equipment.isEmpty ? nil : filter.equipment }, set: { filter.equipment = $0 ?? "" }))
            date("From date", day: $filter.from)
            date("Through date", day: $filter.to)
            Button("Clear filters") { filter = HistoryFilter() }.buttonStyle(SecondaryButton()).disabled(filter.count == 0).padding(.top, 10)
        }
    }

    private func names<ID: Hashable>(_ pairs: [(ID, String)]) -> [(id: ID, name: String)] {
        Dictionary(pairs, uniquingKeysWith: { first, _ in first }).map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func line<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.subheadline).foregroundStyle(Palette.muted).fixedSize()
            Spacer(minLength: 0)
            control()
        }
        .frame(minHeight: 46)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func choice<ID: Hashable>(_ title: String, all: String, options: [(id: ID, name: String)], selection: Binding<ID?>) -> some View {
        line(title) {
            Menu {
                Picker(title, selection: selection) {
                    Text(all).tag(nil as ID?)
                    ForEach(options, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(options.first { $0.id == selection.wrappedValue }?.name ?? all).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Palette.purple).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(title).accessibilityValue(options.first { $0.id == selection.wrappedValue }?.name ?? all)
        }
    }

    private func date(_ title: String, day: Binding<WorkoutDate?>) -> some View {
        line(title) {
            if let value = day.wrappedValue {
                DatePicker(title, selection: Binding(get: { value.localPickerDate }, set: { day.wrappedValue = WorkoutDate($0) }), displayedComponents: .date)
                    .labelsHidden()
                Button { day.wrappedValue = nil } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Palette.purple).accessibilityLabel("Clear \(title.lowercased())")
            } else {
                Button { day.wrappedValue = WorkoutDate(Date()) } label: {
                    Text("Any").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.purple).frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(title).accessibilityValue("Any")
            }
        }
    }
}

private extension HistoryFilter {
    /// How many of the filters are in use.
    var count: Int { [routineID != nil, exerciseID != nil, !equipment.isEmpty, from != nil, to != nil].filter { $0 }.count }
}
