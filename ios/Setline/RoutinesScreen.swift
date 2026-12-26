import SwiftUI

struct RoutinesScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "routineSheet") { RoutineSheetPreview(name: name, model: model, unit: unit) }
        else { screen }
        #else
        screen
        #endif
    }

    @ViewBuilder private var screen: some View {
        @Bindable var router = router
        PageHeading(title: "Routines")
        SelectionControl(label: "Routines view", selection: $router.routines, options: RoutinesTab.allCases, title: \.rawValue)
        Button { router.sheet = .exerciseLibrary(nil) } label: { Label("Exercise library", systemImage: "dumbbell") }
            .buttonStyle(SecondaryButton()).frame(maxWidth: .infinity, alignment: .leading)
        switch router.routines {
        case .schedule: ScheduleOverview(model: model)
        case .routines: RoutineList(model: model)
        }
    }
}

#if DEBUG
/// Shows a sheet's contents in place for screenshots: -openTab Routines -routineSheet edit -sheetHeight 1800
private struct RoutineSheetPreview: View {
    let name: String
    let model: TrainingModel
    let unit: WeightUnit

    var body: some View {
        let height = UserDefaults.standard.double(forKey: "sheetHeight")
        content.frame(height: height > 0 ? height : 740).padding(.horizontal, -16)
    }

    @ViewBuilder private var content: some View {
        let today = WorkoutDate(Date())
        switch name {
        case "new": RoutineEditor(model: model, unit: unit)
        case "planner": TrainingScheduleSheet(model: model)
        case "library": ExerciseLibraryScreen(model: model)
        case "readiness": ReadinessSheet(model: model, day: today)
        case "program": if let block = model.records.programBlocks.first { NavigationStack { ScheduleProgramScreen(model: model, blockID: block.id) } }
        case "move": if let slot = model.records.scheduled(on: [today], today: today).first { ScheduleMoveSheet(model: model, slot: slot) }
        default:
            if let version = model.records.currentRoutines.first {
                switch name {
                case "edit": RoutineEditor(model: model, unit: unit, original: version)
                case "history": RoutineHistorySheet(versions: model.records.versions(for: version.routineID), categories: [], unit: unit)
                case "progression": ProgressionSheet(model: model, unit: unit, routineID: version.routineID)
                default: ScheduleWorkoutSheet(model: model, version: version)
                }
            }
        }
    }
}
#endif
