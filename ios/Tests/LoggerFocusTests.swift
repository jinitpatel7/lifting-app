import Foundation
import XCTest
@testable import SetlineData

final class LoggerFocusTests: XCTestCase {
    private let weight = Measurement.weightReps(basis: .total, reps: .total)

    private func entry(_ name: String, sets: Int = 3) -> PlannedExercise {
        PlannedExercise(variant: ExerciseVariant(exercise: Exercise(name: name), equipment: nil, measurement: weight),
            prescription: SetPrescription(sets: sets, reps: RepRange(minimum: 6, maximum: 8), target: Mass(80).map(SetAmount.weight), restSeconds: 120))
    }

    private func session(_ entries: [PlannedExercise], groups: [RoutineGroup]? = nil) throws -> WorkoutSession {
        let plan = RoutineVersion(routineID: UUID(), revision: 1, createdAt: Date(), name: "Upper", exercises: entries, groups: groups)
        var session = WorkoutSession(localDate: WorkoutDate(Date()), timeZoneIdentifier: "GMT", startedAt: Date(), scheduleID: nil, routineSnapshot: plan)
        session.workoutLog = try WorkoutLog(session: session)
        return session
    }

    func testFocusFollowsThePlanUntilAnotherSetIsPicked() throws {
        let press = entry("Press"), row = entry("Row")
        var workout = try session([press, row])
        workout.workoutLog?.exercises[0].rows[0].status = .completed
        let log = try XCTUnwrap(workout.workoutLog)
        let following = LoggerFocus(log: log, plan: workout.plan)
        XCTAssertEqual(following.exercise?.id, press.id)
        XCTAssertEqual(following.row?.id, log.exercises[0].rows[1].id)
        let place = LoggerPlace(sessionID: workout.id, exerciseID: row.id, setID: log.exercises[1].rows[2].id)
        let restored = try JSONDecoder().decode(LoggerPlace.self, from: JSONEncoder().encode(place))
        let picked = LoggerFocus(log: log, plan: workout.plan, place: restored)
        XCTAssertEqual(picked.exercise?.id, row.id)
        XCTAssertEqual(picked.row?.id, log.exercises[1].rows[2].id)
        var queued = log
        queued.exercises[1].queued = true
        XCTAssertEqual(LoggerFocus(log: queued, plan: workout.plan, place: place).exercise?.id, press.id)
    }

    func testStepsUseFiveOrSavedGear() throws {
        let press = entry("Press").variant
        var input = WorkoutSetInput(unit: .lb)
        input.amount = "175"; input.reps = "6"
        XCTAssertEqual(input.stepped(.amount, by: 1, variant: press, profile: nil), "180")
        XCTAssertEqual(input.stepped(.reps, by: -1, variant: press, profile: nil), "5")
        input.unit = .kg
        XCTAssertEqual(input.stepped(.amount, by: -1, variant: press, profile: nil), "172.5")
        XCTAssertEqual(input.stepped(.amount, by: 1, variant: press, profile: WorkoutLoadProfile(unit: .kg, increment: 1)), "176")
        input.amount = "1"
        XCTAssertEqual(input.stepped(.amount, by: -1, variant: press, profile: nil), "0")
        let hold = ExerciseVariant(exercise: Exercise(name: "Plank"), equipment: nil, measurement: .duration)
        XCTAssertEqual(input.stepped(.amount, by: 1, variant: hold, profile: nil), "6")
        let bar = ExerciseVariant(exercise: Exercise(name: "Squat"), equipment: Equipment(name: "Bar", kind: .barbell), measurement: weight)
        let gear = WorkoutLoadProfile(unit: .kg, bar: 20, plates: [.init(weight: 20, count: 1), .init(weight: 5, count: 1)])
        input.amount = "60"
        XCTAssertEqual(input.stepped(.amount, by: 1, variant: bar, profile: gear), "70")
        input.amount = "70"
        XCTAssertNil(input.stepped(.amount, by: 1, variant: bar, profile: gear))
    }

    func testTidyKeepsTypedTextAndCleansConvertedLoads() {
        XCTAssertEqual(WorkoutSetInput.tidy("174.99999999"), "175")
        XCTAssertEqual(WorkoutSetInput.tidy("80.0"), "80")
        XCTAssertEqual(WorkoutSetInput.tidy("170.858"), "170.9")
        XCTAssertEqual(WorkoutSetInput.tidy("82."), "82.")
        XCTAssertEqual(WorkoutSetInput.tidy("82.5"), "82.5")
    }

    func testSwapKeepsLoggedWorkWithTheOldExercise() throws {
        let press = entry("Press"), row = entry("Row"), curl = entry("Curl")
        let group = RoutineGroup(kind: .superset, exerciseIDs: [press.id, row.id], rounds: 3)
        var workout = try session([press, row, curl], groups: [group])
        let dips = ExerciseVariant(exercise: Exercise(name: "Dip"), equipment: nil, measurement: .bodyweight(reps: .total))
        let clean = try XCTUnwrap(workout.swapping(press.id, for: dips))
        XCTAssertEqual(clean.added, press.id)
        XCTAssertFalse(clean.skipsOld)
        XCTAssertNil(clean.exercises[0].prescription.target)
        XCTAssertEqual(clean.exercises[0].prescription.sets, 3)
        let done = try XCTUnwrap(workout.workoutLog?.exercises[0].rows[0].id)
        workout.workoutLog?.exercises[0].rows[0].status = .completed
        workout.performedSets = [PerformedSet(id: done, plannedExerciseID: press.id, order: 1)]
        let split = try XCTUnwrap(workout.swapping(press.id, for: dips))
        XCTAssertTrue(split.skipsOld)
        XCTAssertEqual(split.exercises.map(\.id), [press.id, row.id, split.added, curl.id])
        XCTAssertEqual(split.exercises[2].prescription.sets, 2)
    }

    func testSuggestionFillsOnlySetsStillToDo() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineFocusTests-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let press = entry("Press"), start = Date(timeIntervalSince1970: 1_800_000_000)
            let store = try TrainingRepository(files: TrainingFiles(directory: directory), catalog: [press.variant.exercise])
            let version = try store.saveRoutine(name: "Upper", exercises: [press], at: start)
            for day in 0..<2 {
                let date = start.addingTimeInterval(Double(day + 1) * 86_400)
                let past = try store.startSession(versionID: version.id, scheduleID: nil, at: date, timeZone: .gmt)
                try store.prepareWorkoutLog(past.id)
                for row in store.records.activeSession?.workoutLog?.exercises[0].rows ?? [] { try store.changeWorkout(past.id, .complete(press.id, row.id, .kg), at: date.addingTimeInterval(60)) }
                try store.finishSession(past.id, at: date.addingTimeInterval(120))
            }
            let now = start.addingTimeInterval(4 * 86_400)
            let live = try store.startSession(versionID: version.id, scheduleID: nil, at: now, timeZone: .gmt)
            try store.prepareWorkoutLog(live.id)
            let row = try XCTUnwrap(version.exercises.first)
            let advice = try XCTUnwrap(LoggerSuggestion(row, in: version, records: store.records))
            XCTAssertEqual(advice.suggestion.action, .advance)
            XCTAssertEqual(advice.headline?.reps?.minimum, 7)
            XCTAssertEqual(advice.onlySet, 1)
            let first = try XCTUnwrap(store.records.activeSession?.workoutLog?.exercises.first)
            XCTAssertFalse(advice.isApplied(to: first, unit: .lb))
            try store.changeWorkout(live.id, .complete(first.id, first.rows[2].id, .lb), at: now.addingTimeInterval(60))
            for edit in advice.fill(try XCTUnwrap(store.records.activeSession?.workoutLog?.exercises.first), unit: .lb) { try store.changeWorkout(live.id, edit, at: now.addingTimeInterval(61)) }
            let filled = try XCTUnwrap(store.records.activeSession?.workoutLog?.exercises.first)
            XCTAssertTrue(advice.isApplied(to: filled, unit: .lb))
            XCTAssertEqual(filled.rows[0].input?.reps, "7")
            XCTAssertEqual(filled.rows[1].input?.reps, "6")
            XCTAssertEqual(filled.rows[2].status, .completed)
        }
    }
}
