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

    // MARK: Today

    private let monday = WorkoutDate("2026-11-16")!

    /// A store with one or more routines, and nothing planned.
    @MainActor private func todayStore(_ names: [String] = ["Press"]) throws -> (TrainingRepository, [RoutineVersion]) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineToday-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let exercise = Exercise(name: "Press")
        let store = try TrainingRepository(files: TrainingFiles(directory: directory), catalog: [exercise])
        let row = PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: nil, measurement: .bodyweight(reps: .total)),
            prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5)))
        return (store, try names.map { try store.saveRoutine(name: $0, exercises: [row]) })
    }

    @MainActor private func train(_ store: TrainingRepository, minutes: Double = 30) throws {
        let session = try XCTUnwrap(store.records.activeSession)
        try store.prepareWorkoutLog(session.id)
        let exercise = try XCTUnwrap(store.records.activeSession?.workoutLog?.exercises.first)
        try store.changeWorkout(session.id, .complete(exercise.id, exercise.rows[0].id, .kg), at: session.startedAt)
        try store.finishSession(session.id, at: session.startedAt.addingTimeInterval(minutes * 60))
    }

    @MainActor func testTodayWithoutRoutinesOrPlans() throws {
        let empty = TodayPlan(TrainingRecords(), on: monday)
        XCTAssertEqual(empty.workout, .noRoutines)
        XCTAssertEqual(empty.sections, [.workout, .bodyweight, .checkIn, .muscles])
        XCTAssertEqual([empty.done, empty.total], [0, 2])

        let (store, versions) = try todayStore()
        XCTAssertEqual(TodayPlan(store.records, on: monday).workout, .unplanned)
        try store.addScheduledWorkout(ScheduledWorkout(localDate: monday.offset(1), routineVersionID: versions[0].id))
        XCTAssertEqual(TodayPlan(store.records, on: monday).workout, .rest)
        XCTAssertEqual(TodayPlan(store.records, on: monday.offset(2)).workout, .unplanned, "A past workout is not a plan.")
    }

    @MainActor func testTodayRestDayLeavesTheWorkoutOutOfTheCount() throws {
        let (store, versions) = try todayStore()
        try store.assignWeekday(WeekdayAssignment(weekday: .wednesday, versionID: versions[0].id, start: monday))
        var plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .rest)
        XCTAssertEqual(plan.status(.workout), .none)
        XCTAssertEqual([plan.done, plan.due, plan.total], [0, 2, 2])
        XCTAssertEqual(plan.sections, [.bodyweight, .checkIn, .workout, .muscles])
        try store.saveBodyweight(XCTUnwrap(Mass(80)), on: monday)
        try store.saveReadiness(on: monday, soreness: 1, sleep: 1, energy: 1, motivation: 1)
        plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual([plan.done, plan.due, plan.total], [2, 0, 2])
        XCTAssertEqual(plan.sections, [.workout, .muscles, .bodyweight, .checkIn])
        try store.endWeekday(XCTUnwrap(store.records.weekdayRules?.first?.id), today: monday)
        XCTAssertEqual(TodayPlan(store.records, on: monday).workout, .unplanned)
    }

    @MainActor func testTodayFollowsAWorkoutFromDueToFinished() throws {
        let (store, versions) = try todayStore()
        try store.addScheduledWorkout(ScheduledWorkout(localDate: monday, routineVersionID: versions[0].id))
        var plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .due)
        XCTAssertEqual(plan.version?.id, versions[0].id)
        XCTAssertEqual([plan.done, plan.total, plan.more], [0, 3, 0])
        XCTAssertEqual(plan.sections, [.workout, .bodyweight, .checkIn, .muscles])

        // Each finished item moves below on its own.
        try store.saveBodyweight(XCTUnwrap(Mass(80)), on: monday)
        plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual([plan.status(.bodyweight), plan.status(.checkIn)], [.done, .due])
        XCTAssertEqual(plan.sections, [.workout, .checkIn, .muscles, .bodyweight])

        try store.startScheduled(XCTUnwrap(plan.slot).id, on: monday, at: monday.localNoon, timeZone: .current)
        plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .inProgress)
        XCTAssertEqual(plan.status(.workout), .due)
        XCTAssertEqual(plan.more, 0)
        try train(store)
        plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .finished)
        XCTAssertEqual(plan.finished?.performedSets.count, 1)
        XCTAssertEqual([plan.done, plan.total], [2, 3])
        XCTAssertEqual(plan.sections, [.checkIn, .workout, .muscles, .bodyweight])
        XCTAssertEqual(store.records.typicalMinutes(routineID: versions[0].routineID), 30)
    }

    @MainActor func testTodayWithSeveralScheduledWorkouts() throws {
        let (store, versions) = try todayStore(["One", "Two"])
        for version in versions { try store.addScheduledWorkout(ScheduledWorkout(localDate: monday, routineVersionID: version.id)) }
        var plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.more, 1)
        XCTAssertEqual(plan.targets.count, 2)
        let first = try XCTUnwrap(plan.slot)
        try store.skipSchedule(first.id, on: monday, today: monday)
        plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .due, "One is still open.")
        XCTAssertNotEqual(plan.slot?.id, first.id)
        XCTAssertEqual(plan.more, 0)
        try store.startScheduled(XCTUnwrap(plan.slot).id, on: monday, at: monday.localNoon, timeZone: .current)
        try train(store)
        XCTAssertEqual(TodayPlan(store.records, on: monday).workout, .finished, "A skipped one does not hide the finished one.")
    }

    @MainActor func testTodaySkippedMovedAndUnscheduledWorkouts() throws {
        let (store, versions) = try todayStore()
        for _ in 0..<2 { try store.addScheduledWorkout(ScheduledWorkout(localDate: monday, routineVersionID: versions[0].id)) }
        let slots = store.records.scheduled(on: [monday], today: monday)
        try store.moveSchedule(slots[0].id, on: monday, to: monday.offset(1), today: monday)
        try store.skipSchedule(slots[1].id, on: monday, today: monday)
        var plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .skipped)
        XCTAssertEqual(plan.status(.workout), .none)
        XCTAssertEqual(plan.total, 2)
        XCTAssertEqual(plan.sections, [.bodyweight, .checkIn, .workout, .muscles])

        // An unscheduled workout counts once it has a set.
        let session = try store.startSession(versionID: versions[0].id, scheduleID: nil, at: monday.localNoon)
        XCTAssertEqual(TodayPlan(store.records, on: monday).workout, .inProgress)
        try train(store)
        plan = TodayPlan(store.records, on: monday)
        XCTAssertEqual(plan.workout, .finished)
        XCTAssertEqual(plan.finished?.id, session.id)
    }
}

private extension WorkoutDate {
    var localNoon: Date {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? .distantPast
    }
}
