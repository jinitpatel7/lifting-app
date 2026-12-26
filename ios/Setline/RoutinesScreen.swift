import SwiftUI

struct RoutinesScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @State private var category: UUID?

    private var records: TrainingRecords { model.records }

    var body: some View {
        PageHeading(title: "Routines")
        LibraryEntryButton(open: { router.sheet = .exerciseLibrary(nil) })
        Button { router.sheet = .routineEditor(nil) } label: { Label("New routine", systemImage: "plus") }.buttonStyle(PrimaryButton())
            .frame(maxWidth: .infinity, alignment: .leading)
        if let categories = records.routineCategories, !categories.isEmpty {
            Picker("Filter by category", selection: $category) {
                Text("All categories").tag(nil as UUID?)
                ForEach(categories) { Text($0.name).tag(Optional($0.id)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if records.currentRoutines.isEmpty {
            PersonalStatus(title: "No saved routines", symbol: "square.stack") {
                Text("Your routines will appear here.").font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        ForEach(records.currentRoutines.filter { category == nil || $0.categoryID == category }) { version in
            let category = records.routineCategories?.first { $0.id == version.categoryID }
            let subtitle = ["Version \(version.revision)", category?.name].compactMap { $0 }.joined(separator: " · ")
            VStack(alignment: .leading, spacing: 5) {
                PersonalRoutineCard(version: version, records: records, unit: unit, subtitle: subtitle, active: records.activeSession != nil) {
                    router.start(model, versionID: version.id)
                }
                Menu {
                    Button("Edit routine") { router.sheet = .routineEditor(version) }
                    Button("Duplicate routine") { _ = model.duplicateRoutine(version.id) }
                    Button("Version history") { router.sheet = .routineHistory(version.routineID) }
                    Button("Schedule workout") { router.sheet = .schedule(version) }
                    Button("Review progression") { router.sheet = .progression(version.routineID) }
                    Button("Share routine") { router.sheet = .routineShare(version.id) }
                } label: {
                    Label("Routine options", systemImage: "ellipsis.circle").frame(minHeight: 44)
                }
                .accessibilityLabel("Options for \(version.name)")
            }
        }
    }
}

struct PersonalRoutineCard: View {
    let version: RoutineVersion
    let records: TrainingRecords
    let unit: WeightUnit
    let subtitle: String
    let active: Bool
    let start: () -> Void

    var body: some View {
        PersonalStatus(title: version.name, symbol: "dumbbell") {
            Text(subtitle).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
            RoutinePlanRows(version: version, unit: unit)
            let now = Date()
            let day = WorkoutDate(now)
            WorkoutForecastPreview(plan: version, records: records, unit: unit, day: day,
                deload: WorkoutAnalytics.context(on: day, entry: nil, records: records).kind == .deload, now: now)
            Button(action: start) {
                Label(active ? "Resume Workout" : "Log Workout", systemImage: active ? "chevron.right" : "play.fill")
            }
            .buttonStyle(PrimaryButton())
        }
    }
}
