import Observation
import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case routines = "Routines", dashboard = "Dashboard", today = "Today", history = "Analytics", settings = "Settings"

    var id: Self { self }
    var icon: String {
        switch self {
        case .today: "figure.stand"
        case .dashboard: "gauge.with.needle"
        case .routines: "square.stack"
        case .history: "chart.xyaxis.line"
        case .settings: "gearshape"
        }
    }
}

enum HistoryTab: String, CaseIterable, Identifiable {
    case overview = "Overview", milestones = "Milestones", lifts = "Lifts", body = "Body", sessions = "Sessions"
    var id: Self { self }
}

enum RoutinesTab: String, CaseIterable, Identifiable {
    case schedule = "Schedule", routines = "Workouts"
    var id: Self { self }
}

enum AppSheet: Identifiable {
    case bodyweight(WorkoutDate), readiness(WorkoutDate), exerciseLibrary(MuscleGroup?)
    case routineEditor(RoutineVersion?), routineHistory(UUID), schedule(RoutineVersion), routineShare(UUID)
    case starterPlans, schedulePlanner, moveScheduled(ScheduleOccurrence), progression(UUID?)
    case portability, account

    var id: String {
        switch self {
        case .bodyweight(let day): "weight-\(day.key)"
        case .readiness(let day): "readiness-\(day.key)"
        case .exerciseLibrary(let group): "exercises-\(group?.rawValue ?? "all")"
        case .routineEditor(let version): "routine-\(version?.id.uuidString ?? "new")"
        case .routineHistory(let id): "versions-\(id.uuidString)"
        case .schedule(let version): "schedule-\(version.id.uuidString)"
        case .routineShare(let id): "share-\(id.uuidString)"
        case .starterPlans: "starter-plans"
        case .schedulePlanner: "schedule-planner"
        case .moveScheduled(let slot): "move-\(slot.id)"
        case .progression(let id): "progression-\(id?.uuidString ?? "all")"
        case .portability: "portability"
        case .account: "account"
        }
    }
}

/// Where the app is. Screens read it from the environment and change it to navigate.
@MainActor @Observable
final class AppRouter {
    var tab: MainTab = .today
    var history: HistoryTab = .overview
    var routines: RoutinesTab = .schedule
    /// Set to open Analytics, Sessions on a date. The screen clears it.
    var historyDay: WorkoutDate?
    /// Set to open Analytics, Lifts on an exercise. The screen clears it.
    var historyLift: UUID?
    /// Set to open Analytics, Overview on a statistic. The screen clears it.
    var historyStat: StatMetric?
    /// The day selected on Schedule. Nil means today.
    var scheduleDay: WorkoutDate?
    var sheet: AppSheet?
    /// Set to open the sample lifter. The shell clears it.
    var sampleRequested = false
    /// Whether the full-screen workout is showing. Saved so a workout reopens, or stays minimized, after the app closes.
    var workoutOpen = UserDefaults.standard.bool(forKey: "workoutOpen") { didSet { UserDefaults.standard.set(workoutOpen, forKey: "workoutOpen") } }

    init() {
        #if DEBUG
        // Launch arguments for screenshots, for example: -openTab Analytics -openSection Milestones. The old tab name, History, still works.
        let defaults = UserDefaults.standard
        tab = defaults.string(forKey: "openTab").flatMap { $0 == "History" ? .history : MainTab(rawValue: $0) } ?? .today
        history = defaults.string(forKey: "openSection").flatMap(HistoryTab.init) ?? .overview
        routines = defaults.string(forKey: "openSection").flatMap(RoutinesTab.init) ?? .schedule
        switch defaults.string(forKey: "openSheet") {
        case "account": sheet = .account
        case "portability": sheet = .portability
        case "library": sheet = .exerciseLibrary(nil)
        case "routine": sheet = .routineEditor(nil)
        case "plans": sheet = .starterPlans
        case "planner": sheet = .schedulePlanner
        case "readiness": sheet = .readiness(WorkoutDate(Date()))
        case "weight": sheet = .bodyweight(WorkoutDate(Date()))
        default: break
        }
        #endif
    }

    func showSession(on day: WorkoutDate) { sheet = nil; workoutOpen = false; historyDay = day; history = .sessions; tab = .history }
    func showLift(_ id: UUID) { sheet = nil; historyLift = id; history = .lifts; tab = .history }
    func showStat(_ metric: StatMetric) { historyStat = metric; history = .overview; tab = .history }
    func showHistory(_ section: HistoryTab) { history = section; tab = .history }
    func showRoutines(_ section: RoutinesTab) { routines = section; tab = .routines }

    func start(_ model: TrainingModel, versionID: UUID) { if model.startSession(versionID: versionID, scheduleID: nil) { workoutOpen = true } }
    func startEmpty(_ model: TrainingModel) { if model.startEmptyWorkout() { workoutOpen = true } }
    func startAgain(_ model: TrainingModel, sessionID: UUID) { if model.repeatWorkout(sessionID) { workoutOpen = true } }
    func start(_ model: TrainingModel, slot: ScheduleOccurrence) {
        if model.records.activeSession != nil || model.updateUserData({ _ = try $0.startScheduled(slot.id, on: slot.date) }) { workoutOpen = true }
    }
}
