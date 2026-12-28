import Foundation
import XCTest
@testable import SetlineData

final class WeeklyRecapTests: XCTestCase {
    func testRecapReflectsCorrectedHistoryAndPreservesForecastAndCalorieInputs() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineRecap-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let profile = ExerciseProfile(pattern: .horizontalPush, equipmentKind: .barbell, primary: [.chest],
                secondary: [.triceps, .chest], setup: "", cues: "")
            let lift = Exercise(name: "Bench press", profile: profile)
            let store = try TrainingRepository(files: files, catalog: [lift])
            let row = PlannedExercise(variant: ExerciseVariant(exercise: lift, equipment: nil, measurement: .weightReps(basis: .total, reps: .total)),
                prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5), target: .weight(try XCTUnwrap(Mass(80)))),
                warmUps: [SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5), target: .weight(try XCTUnwrap(Mass(30))))])
            let version = try store.saveRoutine(name: "Strength", exercises: [row])
            let day = try XCTUnwrap(WorkoutDate("2026-11-20"))
            @MainActor func finish(_ date: WorkoutDate, load: Double?, early: Bool = false) throws -> WorkoutSession {
                let when = date.calendarDate.addingTimeInterval(12 * 3600)
                let slot = ScheduledWorkout(localDate: date, routineVersionID: version.id)
                try store.addScheduledWorkout(slot)
                let active = try store.startSession(versionID: version.id, scheduleID: slot.id, at: when, timeZone: .gmt)
                try store.saveSet(PerformedSet(plannedExerciseID: row.id, order: 1, repetitions: .total(5),
                    amount: .weight(try XCTUnwrap(Mass(30))), recordedAt: when.addingTimeInterval(60), purpose: .warmUp), in: active.id)
                if let load {
                    try store.saveSet(PerformedSet(plannedExerciseID: row.id, order: 2, repetitions: .total(5),
                        amount: .weight(try XCTUnwrap(Mass(load))), recordedAt: when.addingTimeInterval(120), purpose: .working), in: active.id)
                }
                try store.finishSession(active.id, early: early, at: when.addingTimeInterval(1800))
                return try XCTUnwrap(store.records.sessions.last)
            }

            _ = try finish(day.offset(-10), load: 80)
            let current = try finish(day.offset(-3), load: 90)
            _ = try finish(day.offset(-2), load: nil, early: true)
            let block = ProgramBlock(name: "Base phase", firstDay: day, lastDay: day.offset(13), weeks: [0: ProgramWeek(kind: .deload)])
            try store.addProgramBlock(block)
            try store.addScheduledWorkout(ScheduledWorkout(localDate: day.offset(1), routineVersionID: version.id, programBlockID: block.id))
            try store.saveWorkoutEnergy(WorkoutEnergyInput(activity: .variedResistance, minutes: 30), sessionID: current.id)
            XCTAssertNil(WorkoutEnergyEstimate.workout(try XCTUnwrap(store.records.sessions.first { $0.id == current.id }), records: store.records))
            try store.saveBodyweight(try XCTUnwrap(Mass(82)), on: day.offset(-5))
            try store.saveBodyweight(try XCTUnwrap(Mass(80)), on: day.offset(-3))
            try store.saveBodyweight(try XCTUnwrap(Mass(78)), on: day)

            let before = WeeklyRecap.make(store.records, anchor: day, today: day)
            XCTAssertEqual(before.sessions.planned, 3)
            XCTAssertEqual(before.sessions.scheduled, 1)
            XCTAssertEqual(before.sessions.incomplete, 1)
            XCTAssertEqual(before.sessions.deload, 1)
            XCTAssertEqual(before.deloads, [block.name])
            XCTAssertEqual(before.training.muscles[.chest]?.direct.warmUp, 2)
            XCTAssertEqual(before.training.muscles[.chest]?.direct.working, 1)
            XCTAssertEqual(before.training.muscles[.triceps]?.indirect.working, 1)
            XCTAssertEqual(before.training.totals[.volume], 450)
            XCTAssertEqual(before.personalRecords.first?.effort?.load, 90)
            XCTAssertEqual(before.personalRecords.first?.change, SetChange(measure: .weight, now: 90, before: 80))
            XCTAssertEqual(before.weight.latest?.smoothedKilograms, 80)
            XCTAssertEqual(before.energy.total, 140)
            XCTAssertEqual(before.next?.plan.id, version.id)

            let original = try XCTUnwrap(store.records.sessions.first { $0.id == current.id })
            var correction = HistoryEditDraft(session: original, day: current.localDate, start: current.startedAt, unit: .kg)
            correction.exercises[0].sets[1].input.amount = "75"
            _ = try store.saveHistory(correction, at: day.calendarDate, timeZone: .gmt)
            let reopened = try TrainingRepository(files: files, catalog: [lift])
            XCTAssertEqual(reopened.records.sessions.first { $0.id == current.id }?.performanceForecasts, current.performanceForecasts)
            let after = WeeklyRecap.make(reopened.records, anchor: day, today: day)
            XCTAssertEqual(after.training.totals[.volume], 375)
            XCTAssertTrue(after.personalRecords.isEmpty)
            XCTAssertEqual(after.changes.first?.previous.values[.weight], 80)
            XCTAssertEqual(after.changes.first?.current.values[.weight], 75)
            XCTAssertEqual(after.energy.total, 140)
        }
    }

    func testVolumeComparesTheSameDaysOfTheWeekBefore() throws {
        let monday = try XCTUnwrap(WorkoutDate("2026-11-16"))
        let row = PlannedExercise(variant: ExerciseVariant(exercise: Exercise(name: "Bench press"), equipment: nil,
            measurement: .weightReps(basis: .total, reps: .total)), prescription: SetPrescription(sets: 1))
        let version = RoutineVersion(routineID: UUID(), revision: 1, createdAt: monday.calendarDate, name: "Push", exercises: [row])
        func session(_ offset: Int, _ load: Double, open: Bool = false) throws -> WorkoutSession {
            let day = monday.offset(offset)
            var session = WorkoutSession(localDate: day, timeZoneIdentifier: "GMT", startedAt: day.calendarDate, scheduleID: nil,
                routineSnapshot: version, completedAt: open ? nil : day.calendarDate.addingTimeInterval(60))
            session.performedSets = [PerformedSet(plannedExerciseID: row.id, order: 1, repetitions: .total(10),
                amount: .weight(try XCTUnwrap(Mass(load))), recordedAt: day.calendarDate, purpose: .working)]
            return session
        }
        func volume(_ sessions: [WorkoutSession], today: Int, anchor: Int? = nil) -> WeeklyRecap.Volume? {
            var records = TrainingRecords()
            records.sessions = sessions
            return WeeklyRecap.make(records, anchor: monday.offset(anchor ?? today), today: monday.offset(today)).volume
        }
        // Monday, Wednesday and Friday last week. Monday and Wednesday this week.
        let past = [try session(-7, 50), try session(-5, 60), try session(-3, 70)]
        let now = [try session(0, 55), try session(2, 66)]
        let midweek = try XCTUnwrap(volume(past + now, today: 2))
        XCTAssertEqual(midweek.change, StatChange(now: 1210, before: 1100))
        XCTAssertFalse(midweek.fullWeek)
        // On Friday morning last Friday stays out until today is finished.
        XCTAssertEqual(volume(past + now, today: 4)?.change, StatChange(now: 1210, before: 1100))
        XCTAssertEqual(volume(past + now + [try session(4, 77, open: true)], today: 4)?.change, StatChange(now: 1210, before: 1100))
        XCTAssertEqual(volume(past + now + [try session(4, 77)], today: 4)?.change, StatChange(now: 1980, before: 1800))
        let settled = try XCTUnwrap(volume(past + now, today: 9, anchor: 2))
        XCTAssertEqual(settled.change, StatChange(now: 1210, before: 1800))
        XCTAssertTrue(settled.fullWeek)
        XCTAssertNil(volume(past, today: 0))
        XCTAssertNil(volume(now, today: 2))
    }

    func testEnergyAndProductionScoreRequireDifferentInputs() throws {
        let input = WorkoutEnergyInput(activity: .vigorousLifting, minutes: 30)
        XCTAssertEqual(WorkoutEnergyEstimate.calculate(input: input, kilograms: 80)?.kilocalories, 240)
        XCTAssertNil(WorkoutEnergyEstimate.calculate(input: input, kilograms: nil))
        XCTAssertNil(WorkoutEnergyEstimate.calculate(input: nil, kilograms: 80))
        XCTAssertNil(WorkoutEnergyEstimate.calculate(input: WorkoutEnergyInput(activity: .vigorousLifting, minutes: 0), kilograms: 80))

        let day = try XCTUnwrap(WorkoutDate("2026-11-20"))
        let output = DailyWorkoutScore.assessment(on: day, records: TrainingRecords(), today: day)
        guard case .unavailable(let reason) = output.availability else { return XCTFail("An empty day should have no score") }
        XCTAssertTrue(reason.contains("Finish a planned workout"))
        XCTAssertTrue(output.components.isEmpty)
    }

    func testWorkoutScoreUsesPrescribedSlotsAndRecalculatesCorrections() throws {
        let day = try XCTUnwrap(WorkoutDate("2026-11-20"))
        let planned = SetPrescription(sets: 2, reps: RepRange(minimum: 5, maximum: 8),
            target: .assistance(try XCTUnwrap(Mass(20))), repsInReserve: 3)
        let entry = PlannedExercise(variant: ExerciseVariant(exercise: Exercise(name: "Pull-up"), equipment: nil,
            measurement: .assistance(reps: .perSide)), prescription: planned)
        let version = RoutineVersion(routineID: UUID(), revision: 1, createdAt: day.calendarDate, name: "Pull", exercises: [entry])
        var session = WorkoutSession(localDate: day, timeZoneIdentifier: "GMT", startedAt: day.calendarDate,
            scheduleID: nil, routineSnapshot: version, completedAt: day.calendarDate.addingTimeInterval(60))
        var log = try WorkoutLog(session: session)
        session.rememberScoreSlots(from: log)
        let first = log.exercises[0].rows[0].id
        log.exercises[0].rows[0].status = .completed
        log.exercises[0].rows[1].status = .skipped
        let extra = WorkoutSetRow(purpose: .working, prescription: planned, status: .completed)
        log.exercises[0].rows.insert(extra, at: 0)
        session.workoutLog = log
        session.performedSets = [
            PerformedSet(id: first, plannedExerciseID: entry.id, order: 2, repetitions: .perSide(7),
                amount: planned.target, actualRIR: 1),
            PerformedSet(id: extra.id, plannedExerciseID: entry.id, order: 1, repetitions: .perSide(20),
                amount: planned.target, actualRIR: 3),
        ]
        let initial = PrescribedWorkoutScore.assessment(session, progress: nil)
        guard case .available(let score) = initial.availability else { return XCTFail("Expected a score") }
        XCTAssertEqual(score, 52)
        XCTAssertTrue(initial.components[0].detail.contains("1 of 2"))
        session.performedSets[0].amount = .assistance(try XCTUnwrap(Mass(40)))
        session.performedSets[0].actualRIR = nil
        let corrected = PrescribedWorkoutScore.assessment(session, progress: nil)
        guard case .available(let updated) = corrected.availability else { return XCTFail("Expected an updated score") }
        XCTAssertEqual(updated, 40)
        XCTAssertNil(corrected.components[2].points)
    }

    /// Finishing the plan is 80. Only improving every lift with enough records reaches 100.
    func testWorkoutScoreKeepsItsTopForBeatingRecords() throws {
        let day = try XCTUnwrap(WorkoutDate("2026-11-02"))
        let entries = try ["Squat", "Bench", "Row", "Press"].map {
            PlannedExercise(variant: ExerciseVariant(exercise: Exercise(name: $0), equipment: nil, measurement: .weightReps(basis: .total, reps: .total)),
                prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 8), target: .weight(try XCTUnwrap(Mass(60)))))
        }
        let version = RoutineVersion(routineID: UUID(), revision: 1, createdAt: day.calendarDate, name: "Full", exercises: entries)
        func session(_ offset: Int, _ loads: [Double]) throws -> WorkoutSession {
            let date = day.offset(offset)
            var session = WorkoutSession(localDate: date, timeZoneIdentifier: "GMT", startedAt: date.calendarDate,
                scheduleID: nil, routineSnapshot: version, completedAt: date.calendarDate.addingTimeInterval(60))
            var log = try WorkoutLog(session: session)
            session.rememberScoreSlots(from: log)
            for index in loads.indices {
                log.exercises[index].rows[0].status = .completed
                session.performedSets.append(PerformedSet(id: log.exercises[index].rows[0].id, plannedExerciseID: entries[index].id,
                    order: 1, repetitions: .total(5), amount: .weight(try XCTUnwrap(Mass(loads[index])))))
            }
            session.workoutLog = log
            return session
        }
        let sessions = try [session(0, [60, 60, 60, 60]), session(2, [60, 60, 60, 60]), session(4, [70, 60, 60, 60]),
            session(6, [72, 62, 62, 62]), session(8, [65, 65, 60, 60])]
        let progress = WorkoutProgress.all(sessions.reversed())
        let scores = sessions.map { item -> Int? in
            guard case .available(let score) = PrescribedWorkoutScore.assessment(item, progress: progress[item.id]).availability else { return nil }
            return score
        }
        XCTAssertEqual(scores, [80, 80, 88, 100, 88])
        XCTAssertEqual(progress[sessions[4].id], WorkoutProgress(lifts: 4, compared: 4, beaten: 1, records: 1))
    }
}
