import Foundation
import XCTest
@testable import SetlineData

final class WorkoutScreenSessionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let workout = UUID()

    private func target(_ id: UUID? = nil, paused: Bool = false) -> WorkoutScreenSession.Target {
        .init(id: id ?? workout, paused: paused, expires: now.addingTimeInterval(60))
    }

    private func rules(_ phase: WorkoutScreenSession.Phase? = nil) -> WorkoutScreenSession {
        var rules = WorkoutScreenSession()
        rules.permission = .allowed
        rules.foreground = true
        rules.current = phase.map { .init(workoutID: workout, phase: $0) }
        return rules
    }

    func testFollowsTheWorkoutFromStartToEnd() {
        XCTAssertEqual(rules().step(for: nil, now: now), .none)
        XCTAssertEqual(rules().step(for: target(), now: now), .start(workout))
        XCTAssertEqual(rules(.starting).step(for: target(), now: now), .none)
        XCTAssertEqual(rules(.running).step(for: target(), now: now), .none)
        XCTAssertEqual(rules(.running).step(for: target(paused: true), now: now), .pause)
        XCTAssertEqual(rules(.paused).step(for: target(paused: true), now: now), .none)
        XCTAssertEqual(rules(.paused).step(for: target(), now: now), .resume)
        for phase in [WorkoutScreenSession.Phase.starting, .running, .paused] {
            XCTAssertEqual(rules(phase).step(for: nil, now: now), .end)
        }
        XCTAssertEqual(rules(.ending).step(for: nil, now: now), .none)
    }

    func testAnotherWorkoutEndsTheOldSessionFirst() {
        XCTAssertEqual(rules(.running).step(for: target(UUID()), now: now), .end)
        XCTAssertEqual(rules(.ending).step(for: target(UUID()), now: now), .none)
    }

    func testEndsWithTheWristDownAndWithoutPermission() {
        var state = rules(.running)
        state.foreground = false
        state.permission = .denied
        XCTAssertEqual(state.step(for: nil, now: now), .end)
    }

    func testPermissionIsAskedOnScreenOnlyAndNeverBlocks() {
        var state = rules()
        state.permission = .unasked
        XCTAssertEqual(state.step(for: nil, now: now), .none)
        XCTAssertEqual(state.step(for: target(), now: now), .askPermission)
        state.foreground = false
        state.launchedAt = now
        XCTAssertEqual(state.step(for: target(), now: now), .none)
        state.foreground = true
        for answer in [WorkoutScreenSession.Permission.asking, .denied] {
            state.permission = answer
            XCTAssertEqual(state.step(for: target(), now: now), .none)
        }
    }

    func testBackgroundStartNeedsARecentPhoneLaunch() {
        var state = rules()
        state.foreground = false
        XCTAssertEqual(state.step(for: target(), now: now), .none)
        state.launchedAt = now.addingTimeInterval(-30)
        XCTAssertEqual(state.step(for: target(), now: now), .start(workout))
        state.launchedAt = now.addingTimeInterval(-WorkoutScreenSession.launchWindow)
        XCTAssertEqual(state.step(for: target(), now: now), .none)
    }

    func testCrashRecoveryAndFailuresDoNotStartASecondSession() {
        var state = rules()
        state.recovering = true
        XCTAssertEqual(state.step(for: target(), now: now), .none)
        state.recovering = false
        state.current = .init(workoutID: nil, phase: .running)
        XCTAssertEqual(state.step(for: target(), now: now), .end)
        state.current = nil
        state.heldWorkout = workout
        XCTAssertEqual(state.step(for: target(), now: now), .none)
        let next = UUID()
        XCTAssertEqual(state.step(for: target(next), now: now), .start(next))
    }

    func testTargetEndsOnFinishAndSilenceAndGlanceFollowsTheClock() async throws {
        try await MainActor.run {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineScreen-\(UUID())")
            defer { try? FileManager.default.removeItem(at: folder) }
            let exercise = Exercise(name: "Press")
            let store = try TrainingRepository(files: TrainingFiles(directory: folder), catalog: [exercise])
            let entry = PlannedExercise(
                variant: ExerciseVariant(exercise: exercise, equipment: nil, measurement: .weightReps(basis: .total, reps: .total)),
                prescription: SetPrescription(sets: 2, reps: RepRange(minimum: 6, maximum: 8),
                                              target: .weight(try XCTUnwrap(Mass(80))), restSeconds: 90))
            let version = try store.saveRoutine(name: "Push", exercises: [entry])
            let session = try store.startSession(versionID: version.id, at: now)

            func heard(_ state: WorkoutCompanionState) -> WorkoutCompanionOutbox {
                var outbox = WorkoutCompanionOutbox()
                outbox.observe(state)
                return outbox
            }
            let started = try store.companionState(at: now.addingTimeInterval(20))
            var outbox = heard(started)
            XCTAssertNil(WorkoutScreenSession.target(WorkoutCompanionOutbox(), lastHeard: now, now: now))
            XCTAssertEqual(WorkoutScreenSession.target(outbox, lastHeard: nil, now: now)?.id, session.id)
            XCTAssertEqual(started.workout?.nextSet?.targetText(unit: .kg), "80 kg × 6–8")
            XCTAssertEqual(WorkoutGlance(try XCTUnwrap(started.workout), now: now), .working(since: now))

            // A saved copy goes quiet after the limit. News from the iPhone extends it.
            let late = now.addingTimeInterval(WorkoutScreenSession.silenceLimit)
            XCTAssertNil(WorkoutScreenSession.target(outbox, lastHeard: nil, now: late))
            XCTAssertNotNil(WorkoutScreenSession.target(outbox, lastHeard: late.addingTimeInterval(-60), now: late))

            // Finishing on the Watch lets go of the screen before the iPhone replies.
            _ = try XCTUnwrap(outbox.enqueue(.finish(early: true)))
            XCTAssertNil(WorkoutScreenSession.target(outbox, lastHeard: now, now: now))

            let set = try XCTUnwrap(started.workout?.nextSet)
            try store.changeWorkout(session.id, .complete(set.exerciseID, set.id, .kg), at: now.addingTimeInterval(30))
            let resting = try XCTUnwrap(store.companionState(at: now.addingTimeInterval(30)).workout)
            let deadline = now.addingTimeInterval(120)
            XCTAssertEqual(WorkoutGlance(resting, now: now.addingTimeInterval(60)), .rest(until: deadline))
            XCTAssertEqual(WorkoutGlance(resting, now: deadline), .restDone(since: deadline))

            try store.changeWorkout(session.id, .pause, at: now.addingTimeInterval(40))
            let paused = try store.companionState(at: now.addingTimeInterval(70))
            XCTAssertEqual(WorkoutScreenSession.target(heard(paused), lastHeard: now, now: now)?.paused, true)
            XCTAssertNil(paused.workout?.activeSince)
            XCTAssertEqual(WorkoutGlance(try XCTUnwrap(paused.workout), now: now), .paused(restSeconds: 80))

            let lock = try XCTUnwrap(WorkoutLockScreenState(state: WorkoutCompanionState(cursor: paused.cursor, workout: resting)))
            XCTAssertFalse(lock.restIsDone(stale: false, now: now))
            XCTAssertTrue(lock.restIsDone(stale: true, now: now))
            XCTAssertTrue(lock.restIsDone(stale: false, now: deadline))
            XCTAssertFalse(try XCTUnwrap(WorkoutLockScreenState(state: paused)).restIsDone(stale: true, now: deadline))
        }
    }
}
