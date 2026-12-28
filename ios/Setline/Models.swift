import Foundation
import Observation

@MainActor
@Observable
final class TrainingModel {
    static let shared = TrainingModel(files: try? TrainingFiles.applicationSupport())

    let catalogEntries = CatalogExercise.load()
    let isSample: Bool
    private let files: TrainingFiles?
    private(set) var records = TrainingRecords() { didSet { cachedSummary = nil; cachedOverviews = [:] } }
    private var repository: TrainingRepository?
    private var userLoadError: String?
    var storageError: String?
    /// Counts sets logged, undone or moved from the Watch or Lock Screen, so the open logger can follow.
    private(set) var outsideSteps = 0
    @ObservationIgnored var workoutDidChange: (() -> Void)?
    @ObservationIgnored private var cachedSummary: (day: WorkoutDate, value: TrainingSummary)?
    @ObservationIgnored private var cachedOverviews: [OverviewKey: OverviewReport] = [:]

    init(files: TrainingFiles?, isSample: Bool = false) {
        self.files = files
        self.isSample = isSample
        guard let files else {
            userLoadError = "Biggz couldn’t find its local storage."
            storageError = userLoadError
            return
        }
        do {
            let repository = try TrainingRepository(files: files, catalog: catalog)
            self.repository = repository
            records = repository.records
        } catch {
            userLoadError = (error as? TrainingDataError)?.localizedDescription
                ?? "Biggz couldn’t read its local data. Reopen the app to try again."
            storageError = userLoadError
        }
    }

    /// The made-up lifter. It has its own folder, starts fresh each day or when the unit changes, and keeps an unfinished sample workout.
    static func sample(unit: WeightUnit, now: Date = Date()) -> TrainingModel? {
        guard let base = try? TrainingFiles.applicationSupport().directory else { return nil }
        let files = TrainingFiles(directory: base.appendingPathComponent("Sample", isDirectory: true))
        try? FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let marker = files.directory.appendingPathComponent("day.txt"), today = "\(WorkoutDate(now).key) \(unit.rawValue)"
        let model = TrainingModel(files: files, isSample: true)
        let current = (try? String(contentsOf: marker, encoding: .utf8)) == today && !model.records.sessions.isEmpty
        if current || model.records.activeSession != nil { return model }
        guard var fresh = try? SampleProfile.records(catalog: model.catalog, now: now, unit: unit) else { return nil }
        fresh.profile = TrainerProfile(sex: .male, birthDate: WorkoutDate("1994-05-12"), heightCentimeters: 180, bodyFatPercent: 16, experience: .building, focus: .strength)
        guard model.updateUserData({ try $0.commit { [fresh] in $0 = fresh } }) else { return nil }
        try? today.write(to: marker, atomically: true, encoding: .utf8)
        return model
    }

    func profile(_ id: UUID) -> ExerciseProfile? { library.first { $0.id == id }?.profile }

    /// Streak, records, lifts and weigh-ins, worked out once per change.
    func summary(on day: WorkoutDate = WorkoutDate(Date())) -> TrainingSummary {
        // Read before the cache, so a view that gets a cached answer still redraws when the records change.
        let records = records
        if let cachedSummary, cachedSummary.day == day { return cachedSummary.value }
        let profiles = Dictionary(library.map { ($0.id, $0.profile) }, uniquingKeysWith: { first, _ in first })
        let value = TrainingSummary(records, today: day, lookup: { profiles[$0] ?? nil })
        cachedSummary = (day, value)
        return value
    }

    func score(_ session: WorkoutSession?) -> WorkoutScoreAssessment {
        PrescribedWorkoutScore.assessment(session, weights: records.scoreWeights ?? WorkoutScoreWeights(),
            progress: session.flatMap { summary().progress[$0.id] })
    }

    private struct OverviewKey: Hashable {
        let range: StatRange
        let filter: HistoryFilter
        let day: WorkoutDate
    }

    /// The statistics for one range and filter, worked out once per change.
    func overview(_ range: StatRange, filter: HistoryFilter = HistoryFilter(), on day: WorkoutDate = WorkoutDate(Date())) -> OverviewReport {
        _ = records
        let key = OverviewKey(range: range, filter: filter, day: day)
        if let known = cachedOverviews[key] { return known }
        let value = OverviewReport(self, filter: filter, range: range, today: day)
        // Trying out filters shouldn't pile up reports.
        if cachedOverviews.count >= 12 { cachedOverviews = [:] }
        cachedOverviews[key] = value
        return value
    }

    /// The mean score of workouts finished in the seven days ending on a day, and how many there were.
    func weekScore(endingOn day: WorkoutDate) -> (average: Double, count: Int)? {
        let scores = records.sessions.filter { $0.completedAt != nil && $0.localDate <= day && $0.localDate.distance(to: day) < 7 }.compactMap { session -> Double? in
            guard case .available(let value) = score(session).availability else { return nil }
            return Double(value)
        }
        return scores.isEmpty ? nil : (scores.reduce(0, +) / Double(scores.count), scores.count)
    }

    func involvement(_ plans: [RoutineVersion]) -> MuscleInvolvement {
        MuscleInvolvement(plans.flatMap(\.exercises).compactMap { $0.variant.exercise.profile ?? profile($0.variant.exercise.id) })
    }

    func saveGoal(_ goal: TrainingGoal) -> Bool { updateUserData { try $0.saveGoal(goal) } }
    func removeGoal(_ id: UUID) -> Bool { updateUserData { try $0.removeGoal(id) } }

    func saveSetup(_ draft: SetupDraft, step: SetupStep, unit: WeightUnit) -> Bool {
        let best = step == .lift ? summary().lifts.first { $0.id == draft.liftID }?.points.map(\.value).max() : nil
        return updateUserData { try draft.save(step, unit: unit, today: WorkoutDate(Date()), liftStart: best, in: $0) }
    }
    func clearSetup(_ step: SetupStep) -> Bool { updateUserData { try SetupDraft.clear(step, today: WorkoutDate(Date()), in: $0) } }

    /// False when local storage could not be opened. The records are empty then, and must not be treated as the person's data.
    var isReady: Bool { repository != nil }

    var catalog: [Exercise] { catalogEntries.map(\.exercise) }
    var library: [Exercise] { catalog + records.exercises }

    func saveExercise(_ exercise: Exercise, editing: Bool) -> Bool {
        updateUserData { repository in
            if editing { try repository.editExercise(exercise) }
            else { try repository.addExercise(exercise) }
        }
    }

    func exercisePreference(_ id: UUID) -> ExercisePreference {
        records.exercisePreferences?[id.uuidString] ?? ExercisePreference()
    }

    func saveExercisePreference(_ preference: ExercisePreference, id: UUID) -> Bool {
        updateUserData { try $0.setExercisePreference(preference, for: id) }
    }

    var photoCopies: ProgressPhotoCopies? { files?.photoCopies }

    func bodyweight(on day: WorkoutDate) -> Double? { records.bodyweight(on: day)?.mass.kilograms }

    func recordBodyweight(_ kilograms: Double, on day: WorkoutDate) -> Bool {
        guard let mass = Mass(kilograms), kilograms > 0 else { return false }
        return updateUserData { try $0.saveBodyweight(mass, on: day) }
    }

    func startSession(versionID: UUID, scheduleID: UUID?) -> Bool {
        if records.activeSession != nil { return true }
        return updateUserData { _ = try $0.startSession(versionID: versionID, scheduleID: scheduleID) }
    }

    func finishSession(_ id: UUID, early: Bool = false) -> Bool {
        updateUserData { try $0.finishSession(id, early: early) }
    }

    func startEmptyWorkout() -> Bool {
        if records.activeSession != nil { return true }
        return updateUserData { _ = try $0.startEmptySession() }
    }

    func scheduleWorkout(versionID: UUID, date: Date) -> Bool {
        updateUserData { try $0.addScheduledWorkout(ScheduledWorkout(localDate: WorkoutDate(date), routineVersionID: versionID)) }
    }

    func prepareWorkoutLog(_ id: UUID) {
        _ = updateUserData { try $0.prepareWorkoutLog(id) }
    }

    func logChange(_ id: UUID, _ change: WorkoutLogChange) {
        _ = updateUserData { try $0.changeWorkout(id, change) }
    }

    func updateRoutineFromWorkout(_ id: UUID) -> Bool {
        updateUserData { _ = try $0.updateRoutineFromWorkout(id) }
    }

    func saveRoutine(id: UUID, name: String, exercises: [PlannedExercise], categoryID: UUID?, groups: [RoutineGroup],
                     expectedVersionID: UUID?) -> Bool {
        updateUserData { repository in
            _ = try repository.saveRoutine(id: id, name: name, exercises: exercises, categoryID: categoryID,
                                           groups: groups, expectedVersionID: expectedVersionID)
        }
    }

    func addRoutineCategory(_ category: RoutineCategory) -> Bool {
        updateUserData { try $0.addRoutineCategory(category) }
    }

    func addEquipment(_ equipment: Equipment) -> Bool {
        updateUserData { try $0.addEquipment(equipment) }
    }

    func addStarterPlan(_ plan: StarterPlan, weekdays: [TrainingWeekday]?) -> Bool {
        updateUserData { try $0.addStarterPlan(plan, weekdays: weekdays, today: WorkoutDate(Date())) }
    }

    func deleteRoutine(_ id: UUID) -> Bool {
        updateUserData { try $0.deleteRoutine(id, today: WorkoutDate(Date())) }
    }

    func duplicateRoutine(_ versionID: UUID) -> Bool {
        updateUserData { _ = try $0.duplicateRoutine(versionID: versionID) }
    }

    func repeatWorkout(_ id: UUID) -> Bool {
        updateUserData { _ = try $0.repeatSession(id) }
    }

    func editSessionPlan(_ id: UUID, name: String, exercises: [PlannedExercise], groups: [RoutineGroup]) -> Bool {
        updateUserData { try $0.editSessionPlan(id, name: name, exercises: exercises, groups: groups) }
    }

    func updateUserData(_ update: (TrainingRepository) throws -> Void) -> Bool {
        guard let repository else {
            storageError = userLoadError
            return false
        }
        do {
            let previous = records.activeSession
            let revision = records.companionCursor
            try update(repository)
            records = repository.records
            storageError = nil
            if previous != records.activeSession || revision != records.companionCursor { workoutDidChange?() }
            return true
        } catch {
            storageError = (error as? TrainingDataError)?.localizedDescription
                ?? "Biggz couldn’t save your change on this device. Try again."
            return false
        }
    }

    func companionState(unit: WeightUnit) throws -> WorkoutCompanionState {
        let repository = try companionRepository()
        let state = try repository.companionState(unit: unit)
        if records != repository.records { records = repository.records }
        return state
    }

    func receiveCompanionCommand(_ command: WorkoutCompanionCommand, unit: WeightUnit) throws -> WorkoutCompanionReply {
        try takingOutsideChange { try $0.receiveCompanionCommand(command, unit: unit) }
    }

    func performLockAction(_ action: WorkoutLockAction, sessionID: UUID, targetID: UUID, unit: WeightUnit) throws -> Bool {
        try takingOutsideChange { try $0.performLockAction(action, sessionID: sessionID, targetID: targetID, unit: unit) }
    }

    func lockScreenSet(_ id: UUID, unit: WeightUnit) -> WorkoutLockSet? { try? companionRepository().lockScreenSet(id, unit: unit) }

    private func takingOutsideChange<T>(_ work: (TrainingRepository) throws -> T) throws -> T {
        let repository = try companionRepository()
        let result = try work(repository)
        if records != repository.records {
            func steps(_ records: TrainingRecords) -> [String]? {
                records.activeSession?.workoutLog?.exercises.flatMap { exercise in exercise.rows.map { "\($0.id) \($0.status)" } }
            }
            let moved = steps(records) != steps(repository.records)
            records = repository.records
            if moved { outsideSteps += 1 }
            workoutDidChange?()
        }
        return result
    }

    private func companionRepository() throws -> TrainingRepository {
        if let repository { return repository }
        guard let files else { throw TrainingDataError.invalidRecord("Workout data is unavailable on this iPhone.") }
        let reopened = try TrainingRepository(files: files, catalog: catalog)
        repository = reopened
        records = reopened.records
        userLoadError = nil
        storageError = nil
        return reopened
    }


}
