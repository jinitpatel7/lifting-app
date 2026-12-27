import Foundation
import XCTest
@testable import SetlineData

final class SchedulePlanningTests: XCTestCase {
    func testTrainingWeekUsesLocalCalendarDays() throws {
        let date = try XCTUnwrap(WorkoutDate("2026-11-01"))
        let week = ScheduleSettings(weekStart: .thursday, mode: .week).dates(around: date)
        XCTAssertEqual(week.map(\.key), ["2026-10-29", "2026-10-30", "2026-10-31", "2026-11-01", "2026-11-02", "2026-11-03", "2026-11-04"])
        XCTAssertEqual(ScheduleSettings(mode: .rolling).dates(around: date).first, date)
        XCTAssertEqual(date.distance(to: date.offset(2)), 2)
    }

    func testRotationMovesWithoutAdvancingUntilActualCompletion() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineSchedule-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let anchor = try XCTUnwrap(WorkoutDate("2026-11-18"))
            let upper = Exercise(name: "Press", profile: ExerciseProfile(primary: [.chest]))
            let lower = Exercise(name: "Squat", profile: ExerciseProfile(primary: [.quads], secondary: [.core]))
            let store = try TrainingRepository(files: files, catalog: [upper, lower])
            @MainActor func routine(_ exercise: Exercise) throws -> RoutineVersion {
                let row = PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: nil, measurement: .bodyweight(reps: .total)),
                    prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5)))
                return try store.saveRoutine(name: exercise.name, exercises: [row])
            }
            let first = try routine(upper)
            let second = try routine(lower)
            try store.saveRotation(RoutineRotation(start: anchor, interval: 1, versionIDs: [first.id, second.id]), today: anchor)
            let tomorrow = anchor.offset(1)
            let visible = store.records.scheduled(on: [anchor, tomorrow, tomorrow.offset(1)], today: tomorrow)
            XCTAssertEqual(visible.map(\.status), [.missed, .planned])
            XCTAssertEqual(visible.map(\.versionID), [first.id, first.id])
            XCTAssertThrowsError(try store.skipSchedule(visible[0].id, on: anchor, today: tomorrow))
            try store.skipSchedule(visible[1].id, on: tomorrow, today: tomorrow)
            let projected = try XCTUnwrap(store.records.scheduled(on: [tomorrow.offset(1)], today: tomorrow).first)
            XCTAssertEqual(projected.versionID, second.id)
            let movedDate = anchor.offset(4)
            try store.moveSchedule(projected.id, on: projected.date, to: movedDate, today: tomorrow)
            let reopened = try TrainingRepository(files: files, catalog: [upper, lower])
            let moved = try XCTUnwrap(reopened.records.scheduled(on: [movedDate], today: movedDate).first)
            XCTAssertEqual(moved.status, .rescheduled)
            let start = movedDate.calendarDate.addingTimeInterval(12 * 3600)
            let session = try reopened.startScheduled(moved.id, on: movedDate, at: start, timeZone: .gmt)
            XCTAssertTrue(reopened.records.recentMuscles(asOf: movedDate).isEmpty)
            try reopened.prepareWorkoutLog(session.id)
            let exercise = try XCTUnwrap(reopened.records.activeSession?.workoutLog?.exercises.first)
            try reopened.changeWorkout(session.id, .complete(exercise.id, exercise.rows[0].id, .kg), at: start)
            try reopened.finishSession(session.id, early: true, at: start.addingTimeInterval(1))
            XCTAssertEqual(reopened.records.scheduled(on: [movedDate, movedDate.offset(1)], today: movedDate).map(\.versionID), [second.id, first.id])
            XCTAssertEqual(reopened.records.recentMuscles(asOf: movedDate.offset(1))[.quads]?.days, 1)
            XCTAssertNil(reopened.records.recentMuscles(asOf: movedDate)[.chest])
        }
    }

    func testDeloadAndReadinessPersistWithPinnedPrescription() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineProgram-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-19T03:30:00Z"))
            let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
            let day = WorkoutDate(date, timeZone: zone)
            XCTAssertEqual(day.key, "2026-11-18")
            let exercise = Exercise(name: "Press")
            let store = try TrainingRepository(files: files, catalog: [exercise])
            let row = PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: nil, measurement: .bodyweight(reps: .total)),
                prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 3, maximum: 3)))
            let version = try store.saveRoutine(name: "Deload", exercises: [row])
            let block = ProgramBlock(name: "Strength", firstDay: day.offset(-7), lastDay: day.offset(6))
            try store.addProgramBlock(block)
            try store.setProgramWeek(blockID: block.id, index: 1, week: ProgramWeek(kind: .deload, notes: "Reduce reps"))
            try store.addScheduledWorkout(ScheduledWorkout(localDate: day, routineVersionID: version.id, programBlockID: block.id))
            try store.saveReadiness(on: day, soreness: 4, sleep: 2, energy: 1, motivation: 3, at: date, timeZone: zone)
            let reopened = try TrainingRepository(files: files, catalog: [exercise])
            XCTAssertEqual(reopened.records.programBlocks[0].weeks?[1]?.kind, .deload)
            XCTAssertEqual(reopened.records.readiness[0].sleepQuality, 2)
            let entry = try XCTUnwrap(reopened.records.scheduled(on: [day], today: day).first)
            let session = try reopened.startScheduled(entry.id, on: day, at: date, timeZone: zone)
            XCTAssertEqual(session.routineSnapshot.id, version.id)
            XCTAssertEqual(session.plan.exercises[0].prescription.reps?.minimum, 3)
        }
    }

    func testEditingARoutineMovesUpcomingDaysToTheNewVersion() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineEdit-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let exercise = Exercise(name: "Press")
            let store = try TrainingRepository(files: files, catalog: [exercise])
            let start = try XCTUnwrap(WorkoutDate("2026-11-16")), today = start.offset(7)
            func noon(_ day: WorkoutDate) -> Date { day.localNoon }
            @MainActor func save(_ id: UUID, _ name: String, reps: Int, on day: WorkoutDate) throws -> RoutineVersion {
                let row = PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: nil, measurement: .bodyweight(reps: .total)),
                    prescription: SetPrescription(sets: 1, reps: RepRange(minimum: reps, maximum: reps)))
                return try store.saveRoutine(id: id, name: name, exercises: [row], at: noon(day))
            }
            let pressID = UUID(), otherID = UUID()
            let original = try save(pressID, "Press", reps: 5, on: start)
            let other = try save(otherID, "Other", reps: 5, on: start)
            try store.assignWeekday(WeekdayAssignment(weekday: start.weekday, versionID: original.id, start: start))
            try store.saveRotation(RoutineRotation(start: start, interval: 1, versionIDs: [other.id, original.id]), today: start)
            let block = ProgramBlock(name: "Block", firstDay: start, lastDay: start.offset(27))
            try store.addProgramBlock(block)
            let program = ScheduledWorkout(localDate: today.offset(2), routineVersionID: original.id, programBlockID: block.id)
            let single = ScheduledWorkout(localDate: today.offset(2), routineVersionID: original.id)
            let missed = ScheduledWorkout(localDate: today.offset(-2), routineVersionID: original.id)
            for entry in [program, single, missed] { try store.addScheduledWorkout(entry) }

            // Finish today's weekday workout and skip a rotation step, then edit.
            @MainActor func slots(_ day: WorkoutDate, _ prefix: String) -> [ScheduleOccurrence] {
                store.records.scheduled(on: [day], today: today).filter { ($0.record?.sourceKey ?? $0.id).hasPrefix(prefix) }
            }
            let due = try XCTUnwrap(slots(today, "weekday").first)
            let session = try store.startScheduled(due.id, on: today, at: noon(today))
            try store.finishSession(session.id, early: true, at: noon(today).addingTimeInterval(60))
            let step = try XCTUnwrap(slots(today, "rotation").first)
            XCTAssertEqual(step.versionID, other.id)
            try store.skipSchedule(step.id, on: today, today: today)

            let edited = try save(pressID, "Press", reps: 8, on: today)
            XCTAssertEqual(slots(today, "weekday").map(\.status), [.completed], "A finished day is not due again.")
            XCTAssertEqual(slots(today, "weekday").map(\.versionID), [original.id])
            XCTAssertEqual(slots(start, "weekday").map(\.versionID), [original.id])
            XCTAssertEqual(slots(today.offset(7), "weekday").map(\.versionID), [edited.id])
            XCTAssertEqual(slots(today.offset(1), "rotation").map(\.versionID), [edited.id], "The rotation keeps its place.")
            @MainActor func version(_ entry: ScheduledWorkout) -> UUID? { store.records.schedule.first { $0.id == entry.id }?.routineVersionID }
            XCTAssertEqual(version(single), edited.id)
            XCTAssertEqual(version(program), original.id)
            XCTAssertEqual(version(missed), original.id)

            // A second edit the same day and one a week later keep each day's own plan.
            let again = try save(pressID, "Press", reps: 10, on: today)
            let later = try save(pressID, "Press", reps: 12, on: today.offset(8))
            let rule = try XCTUnwrap(store.records.weekdayRules?.first)
            XCTAssertEqual([start, today.offset(7), today.offset(14)].map(rule.versionID(on:)), [original.id, again.id, later.id])

            // An older version picked on purpose stays put.
            try store.assignWeekday(WeekdayAssignment(weekday: today.offset(3).weekday, versionID: original.id, start: today))
            _ = try save(pressID, "Press", reps: 15, on: today.offset(9))
            XCTAssertEqual(store.records.weekdayRules?.last?.versionID, original.id)
            try SetlineBackup.validate(TrainingRepository(files: files, catalog: [exercise]).records)
        }
    }
}

private extension WorkoutDate {
    var localNoon: Date {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? .distantPast
    }
}
