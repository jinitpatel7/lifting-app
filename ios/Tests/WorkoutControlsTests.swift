import Foundation
import XCTest
@testable import SetlineData

final class WorkoutControlsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @MainActor private func store(_ folder: URL, _ names: [String]) throws -> TrainingRepository {
        try TrainingRepository(files: TrainingFiles(directory: folder), catalog: names.map { Exercise(name: $0) })
    }

    @MainActor private func entry(_ exercise: Exercise, sets: Int = 2, load: Double? = 100) throws -> PlannedExercise {
        PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: nil, measurement: .weightReps(basis: .total, reps: .total)),
            prescription: SetPrescription(sets: sets, reps: RepRange(minimum: 8, maximum: 10), target: load.flatMap { Mass($0, unit: .lb) }.map(SetAmount.weight), restSeconds: 90))
    }

    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("SetlineControls-\(UUID())") }

    @MainActor private func next(_ store: TrainingRepository) throws -> WorkoutCompanionSet {
        try XCTUnwrap(store.companionState(at: now, unit: .lb).workout?.nextSet)
    }

    func testAdjustLogRestAndUndoFromTheLockScreen() async throws {
        try await MainActor.run {
            let folder = folder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = try store(folder, ["Press"])
            let session = try store.startSession(versionID: store.saveRoutine(name: "A", exercises: [entry(store.catalog[0])]).id, at: now)
            let first = try next(store)
            @MainActor func tap(_ action: WorkoutLockAction, _ target: UUID, after: TimeInterval = 1) throws -> Bool {
                try store.performLockAction(action, sessionID: session.id, targetID: target, unit: .lb, at: now.addingTimeInterval(after))
            }
            let card = try XCTUnwrap(store.lockScreenSet(first.id, unit: .lb))
            XCTAssertEqual([card.position, card.amount?.text, card.reps?.text], ["Set 1 of 2", "100 lb", "8 reps"])
            XCTAssertTrue(card.canLog)
            XCTAssertFalse(card.canPostpone)

            // Quick taps from one drawn state all count.
            XCTAssertTrue(try tap(.raiseAmount, first.id))
            XCTAssertTrue(try tap(.raiseAmount, first.id))
            XCTAssertTrue(try tap(.raiseReps, first.id))
            XCTAssertEqual(store.lockScreenSet(first.id, unit: .lb)?.amount?.text, "110 lb")
            XCTAssertTrue(try tap(.log, first.id, after: 5))
            // A double tap on the old button must not log the next set.
            XCTAssertTrue(try tap(.log, first.id, after: 6))
            // Nor can a third one, once the button names the next set.
            XCTAssertTrue(try tap(.log, next(store).id, after: 7))
            let done = try XCTUnwrap(store.records.activeSession?.performedSets)
            XCTAssertEqual(done.count, 1)
            XCTAssertEqual(done[0].repetitions, .total(9))
            guard case .weight(let mass) = done[0].amount else { return XCTFail("No load") }
            XCTAssertEqual(mass.value(in: .lb), 110, accuracy: 0.001)

            let resting = try store.companionState(at: now.addingTimeInterval(6), unit: .lb)
            XCTAssertEqual(resting.workout?.restID, first.id)
            XCTAssertTrue(try tap(.extendRest, first.id, after: 7))
            XCTAssertEqual(store.records.activeSession?.workoutLog?.rest?.extensionSeconds, 15)
            XCTAssertFalse(try tap(.extendRest, UUID(), after: 7))
            XCTAssertTrue(try tap(.endRest, first.id, after: 8))
            XCTAssertNil(store.records.activeSession?.workoutLog?.rest)
            XCTAssertTrue(try tap(.endRest, first.id, after: 9))

            XCTAssertTrue(try tap(.undo, first.id, after: 10))
            XCTAssertEqual(store.records.activeSession?.performedSets.count, 0)
            XCTAssertEqual(try next(store).id, first.id)

            try store.changeWorkout(session.id, .pause, at: now.addingTimeInterval(11))
            XCTAssertFalse(try tap(.log, first.id, after: 12))
            XCTAssertTrue(try tap(.resume, session.id, after: 13))
            XCTAssertNil(store.records.activeSession?.workoutLog?.clock?.pausedAt)
            XCTAssertFalse(try store.performLockAction(.log, sessionID: UUID(), targetID: first.id, unit: .lb, at: now))
        }
    }

    func testBlankLoadsStartFromTheLastSet() async throws {
        try await MainActor.run {
            let folder = folder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = try store(folder, ["Press"])
            let version = try store.saveRoutine(name: "A", exercises: [entry(store.catalog[0], load: nil)])
            let session = try store.startSession(versionID: version.id, at: now)
            let first = try next(store)
            XCTAssertEqual(store.lockScreenSet(first.id, unit: .lb)?.canLog, false)
            XCTAssertEqual(store.lockScreenSet(first.id, unit: .lb)?.amount?.text, "– lb")
            var input = WorkoutSetInput(unit: .lb, prescription: first.row.prescription)
            input.amount = "135"
            try store.changeWorkout(session.id, .complete(first.exerciseID, first.id, .lb), at: now, completionInput: input)
            let second = try next(store)
            XCTAssertEqual(second.suggested?.amount, "135")
            XCTAssertEqual(store.lockScreenSet(second.id, unit: .lb)?.amount?.text, "135 lb")
            XCTAssertTrue(try store.performLockAction(.log, sessionID: session.id, targetID: second.id, unit: .lb, at: now.addingTimeInterval(60)))
            try store.finishSession(session.id, at: now.addingTimeInterval(90))
            _ = try store.startSession(versionID: version.id, at: now.addingTimeInterval(1000))
            XCTAssertEqual(store.lockScreenSet(try next(store).id, unit: .lb)?.amount?.text, "135 lb")
        }
    }

    func testMovingExercisesCyclesAndKeepsSupersetsTogether() async throws {
        try await MainActor.run {
            let folder = folder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = try store(folder, ["A", "B", "C", "D"])
            let rows = try store.catalog.map { try entry($0) }
            let group = RoutineGroup(kind: .superset, exerciseIDs: [rows[1].id, rows[2].id], rounds: 2, restBetweenExercises: 0, restBetweenRounds: 60)
            let session = try store.startSession(versionID: store.saveRoutine(name: "A", exercises: rows, groups: [group]).id, at: now)
            @MainActor func order() -> String { store.records.activeSession?.plan.exercises.map(\.variant.exercise.name).joined() ?? "" }
            @MainActor func later() throws { XCTAssertTrue(try store.performLockAction(.later, sessionID: session.id, targetID: next(store).id, unit: .lb, at: now)) }
            XCTAssertEqual(store.lockScreenSet(try next(store).id, unit: .lb)?.canPostpone, true)
            try later(); XCTAssertEqual(order(), "BCDA")
            try later(); XCTAssertEqual(order(), "DABC")
            try later(); XCTAssertEqual(order(), "ABCD")
            XCTAssertEqual(store.records.activeSession?.plan.groups?.first?.exerciseIDs, group.exerciseIDs)

            // The Watch can pull one forward, and take back its last set.
            var state = try store.companionState(at: now, unit: .lb)
            let pull = WorkoutCompanionCommand(sessionID: session.id, cursor: state.cursor, action: .moveExercise(rows[2].id, toEnd: false))
            state = try store.receiveCompanionCommand(pull, at: now, unit: .lb).state
            XCTAssertEqual(order(), "BCAD")
            let set = try XCTUnwrap(state.workout?.nextSet)
            XCTAssertEqual(set.exerciseName, "B")
            state = try store.receiveCompanionCommand(WorkoutCompanionCommand(sessionID: session.id, cursor: state.cursor,
                action: .completeSet(exerciseID: set.exerciseID, setID: set.id, input: WorkoutSetInput(unit: .lb, prescription: set.row.prescription))), at: now, unit: .lb).state
            let last = try XCTUnwrap(state.workout?.lastLogged)
            XCTAssertEqual(last.setID, set.id)
            let undo = WorkoutCompanionCommand(sessionID: session.id, cursor: state.cursor, action: .undoSet(last))
            XCTAssertEqual(try store.receiveCompanionCommand(undo, at: now, unit: .lb).outcome, .applied)
            XCTAssertEqual(store.records.activeSession?.performedSets.count, 0)

            let card = store.lockScreenSet(set.id, unit: .lb)
            let lock = try XCTUnwrap(WorkoutLockScreenState(state: state, showsDetails: true, nextSet: card))
            XCTAssertLessThan(try JSONEncoder().encode(lock).count, 4096)
            XCTAssertNil(WorkoutLockScreenState(state: state, showsDetails: false, nextSet: card)?.nextSet)
        }
    }
}
