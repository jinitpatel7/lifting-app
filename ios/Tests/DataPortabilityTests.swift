import Foundation
import XCTest
@testable import SetlineData

final class DataPortabilityTests: XCTestCase {
    func testFullRestoreKeepsRelationshipsAndSampleDataSeparate() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineBackup-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let exercise = Exercise(name: "Dumbbell press", profile: ExerciseProfile(equipmentKind: .dumbbell, setup: "Private setup"))
            let store = try TrainingRepository(files: files, catalog: [exercise])
            let gym = Equipment(name: "Dumbbells", kind: .dumbbell)
            try store.addEquipment(gym)
            let target = try XCTUnwrap(Mass(50, unit: .lb))
            let row = PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: gym,
                measurement: .weightReps(basis: .perDumbbell, reps: .separateSides)),
                prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 7), target: .weight(target)))
            let routine = try store.saveRoutine(name: "Push", exercises: [row])
            let day = try XCTUnwrap(WorkoutDate("2026-11-20"))
            let start = day.calendarDate.addingTimeInterval(12 * 3600)
            let schedule = ScheduledWorkout(localDate: day, routineVersionID: routine.id)
            try store.addScheduledWorkout(schedule)
            let active = try store.startSession(versionID: routine.id, scheduleID: schedule.id, at: start, timeZone: .gmt)
            try store.prepareWorkoutLog(active.id)
            try store.changeWorkout(active.id, .sessionNotes("=Private note"), at: start)
            let set = try XCTUnwrap(store.records.activeSession?.workoutLog?.exercises.first?.rows.first)
            try store.saveSet(PerformedSet(id: set.id, plannedExerciseID: row.id, order: 1, repetitions: .separateSides(left: 6, right: 5),
                amount: .weight(try XCTUnwrap(Mass(22.5))), recordedAt: start.addingTimeInterval(60),
                rightAmount: .weight(try XCTUnwrap(Mass(20)))), in: active.id)
            try store.finishSession(active.id, at: start.addingTimeInterval(90))
            try store.saveBodyweight(try XCTUnwrap(Mass(175, unit: .lb)), on: day)
            try store.linkProgressPhotos(["asset/local"], on: day, sessionID: active.id)
            try files.saveSamplePreview(SamplePreviewState(bodyweightByDay: [day.key: 100], activeRoutineID: "sample"))

            let settings = BackupDisplaySettings(appearance: "dark", opaque: true, unit: .lb)
            let defaultFile = try SetlineBackup.make(store.records, settings: settings, options: BackupOptions())
            XCTAssertTrue(defaultFile.payload.records.photos.isEmpty)
            var included = BackupOptions()
            included.photos = true
            let original = store.records
            let decoded = try SetlineBackup.read(try SetlineBackup.make(original, settings: settings, options: included).data)
            try store.restoreBackup(decoded)
            try store.restoreBackup(decoded)
            let reopened = try TrainingRepository(files: files, catalog: [exercise])
            XCTAssertEqual(reopened.records, original)
            XCTAssertEqual(decoded.payload.settings, settings)
            XCTAssertEqual(reopened.records.sessions.first?.scheduleID, schedule.id)
            XCTAssertEqual(reopened.records.bodyweight(on: day)?.mass.value(in: .lb), 175)
            XCTAssertEqual(try files.loadSamplePreview().activeRoutineID, "sample")
            XCTAssertTrue(TrainingCSV.workouts(original, options: ShareOptions(notes: true)).contains("'=Private note"))
            XCTAssertFalse(TrainingCSV.workouts(original, options: ShareOptions()).contains("Private note"))

            let redacted = try SetlineBackup.make(original, settings: settings,
                options: BackupOptions(notes: false, bodyweight: false, readiness: false, forecasts: false, photos: false))
            XCTAssertFalse(String(decoding: try redacted.data, as: UTF8.self).contains("Private"))
            XCTAssertTrue(redacted.payload.records.bodyweightEntries.isEmpty)
            XCTAssertNil(redacted.payload.records.sessions.first?.performanceForecasts)
            var duplicate = original
            duplicate.sessions += original.sessions
            XCTAssertThrowsError(try SetlineBackup.validate(duplicate))
            XCTAssertThrowsError(try SetlineBackup.read(Data("{broken".utf8)))
        }
    }

    @MainActor func testSpreadsheetForOtherApps() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineCSV-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TrainingRepository(files: TrainingFiles(directory: directory), catalog: shippedCatalog.map(\.exercise))
        let gear = Equipment(name: "Dumbbells", kind: .dumbbell)
        try store.addEquipment(gear)
        func row(_ name: String, _ prescription: SetPrescription, warmUps: [SetPrescription]? = nil) -> PlannedExercise {
            PlannedExercise(variant: store.catalog.first { $0.name == name }!.usualVariant(equipment: [gear]), prescription: prescription, warmUps: warmUps)
        }
        let reps = SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 8))
        let rows = [row("Barbell Bench Press", SetPrescription(sets: 2, reps: RepRange(minimum: 5, maximum: 8)), warmUps: [reps]), row("One-Arm Dumbbell Row", reps), row("Pull-Up", reps),
                    row("Assisted Pull-Up", reps), row("Plank", SetPrescription(sets: 1)), row("Rowing Machine", SetPrescription(sets: 1))]
        let version = try store.saveRoutine(name: "Push, \"heavy\"", exercises: rows)
        let start = try Date("2026-11-20T18:30:00Z", strategy: .iso8601)
        let session = try store.startSession(versionID: version.id, at: start, timeZone: .gmt)
        try store.prepareWorkoutLog(session.id)
        let log = try XCTUnwrap(store.records.activeSession?.workoutLog)
        func save(_ exercise: Int, _ set: Int, _ repetitions: Repetitions?, _ amount: SetAmount?, rir: Int? = nil) throws {
            let logged = log.exercises[exercise].rows[set]
            try store.saveSet(PerformedSet(id: logged.id, plannedExerciseID: rows[exercise].id, order: set + 1, repetitions: repetitions, amount: amount,
                recordedAt: start.addingTimeInterval(60), purpose: logged.purpose, actualRIR: rir), in: session.id)
        }
        try save(0, 0, .total(8), .weight(Mass(45, unit: .lb)!))
        try save(0, 1, .total(6), .weight(Mass(185, unit: .lb)!), rir: 2)
        try save(1, 0, .perSide(8), .weight(Mass(60, unit: .lb)!))
        try save(2, 0, .total(7), nil)
        try save(3, 0, .total(5), .assistance(Mass(40, unit: .lb)!))
        try save(4, 0, nil, .durationSeconds(45))
        try save(5, 0, nil, .distanceMeters(1609.344))
        try store.finishSession(session.id, early: true, at: start.addingTimeInterval(65 * 60))
        _ = try store.startSession(versionID: version.id, at: start.addingTimeInterval(86400), timeZone: .gmt)

        let lines = TrainingCSV.portable(store.records, unit: .lb, options: ShareOptions(effort: true), warmUps: false).components(separatedBy: "\r\n").filter { !$0.isEmpty }
        let head = "\"2026-11-20 18:30:00\",\"Push, \"\"heavy\"\"\",\"1h 5m\","
        XCTAssertEqual(lines, ["\"Date\",\"Workout Name\",\"Duration\",\"Exercise Name\",\"Set Order\",\"Weight\",\"Reps\",\"Distance\",\"Seconds\",\"Notes\",\"Workout Notes\",\"RPE\"",
            head + "\"Barbell Bench Press\",\"1\",\"185\",\"6\",\"\",\"\",\"\",\"\",\"8\"",
            head + "\"One-Arm Dumbbell Row\",\"1\",\"60\",\"8\",\"\",\"\",\"Each side\",\"\",\"\"",
            head + "\"Pull-Up\",\"1\",\"0\",\"7\",\"\",\"\",\"\",\"\",\"\"",
            head + "\"Assisted Pull-Up\",\"1\",\"\",\"5\",\"\",\"\",\"Assisted 40 lb\",\"\",\"\"",
            head + "\"Plank\",\"1\",\"\",\"\",\"\",\"45\",\"\",\"\",\"\"",
            head + "\"Rowing Machine\",\"1\",\"\",\"\",\"1\",\"\",\"\",\"\",\"\""])
        let metric = TrainingCSV.portable(store.records, unit: .kg, options: ShareOptions(), warmUps: true)
        XCTAssertTrue(metric.contains("\"W\",\"20.41\",\"8\"")); XCTAssertTrue(metric.contains("\"83.91\"")); XCTAssertTrue(metric.contains("\"1.61\""))
        try store.saveBodyweight(try XCTUnwrap(Mass(175.5, unit: .lb)), on: try XCTUnwrap(WorkoutDate("2026-11-20")))
        XCTAssertEqual(TrainingCSV.weighIns(store.records, unit: .lb), "\"Date\",\"Weight (lb)\"\r\n\"2026-11-20\",\"175.5\"\r\n")
    }

    func testPortableRoutineKeepsTypedTargetsAndRejectsAnEquivalentSecondImport() throws {
        let exercise = Exercise(name: "Press", profile: ExerciseProfile(equipmentKind: .dumbbell, setup: "Private setup"))
        let equipment = Equipment(name: "Dumbbell rack", kind: .dumbbell)
        let amount = try XCTUnwrap(Mass(50, unit: .lb))
        let row = PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: equipment,
            measurement: .weightReps(basis: .perDumbbell, reps: .perSide)), prescription: SetPrescription(sets: 3,
                reps: RepRange(minimum: 5, maximum: 7), target: .weight(amount), repsInReserve: 2))
        let version = RoutineVersion(routineID: UUID(), revision: 1, createdAt: Date(), name: "Strength", exercises: [row])
        let data = try RoutineExchange(version, notes: false).data
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Private setup"))
        let file = try RoutineExchange.read(data)
        var contents = TrainingRecords()
        XCTAssertTrue(try file.insert(into: &contents, catalog: []))
        XCTAssertFalse(try file.insert(into: &contents, catalog: []))
        let imported = try XCTUnwrap(contents.currentRoutines.first?.exercises.first)
        XCTAssertNotEqual(imported.id, row.id)
        XCTAssertEqual(imported.prescription.target, .weight(amount))
        XCTAssertEqual(imported.variant.measurement, row.variant.measurement)
        XCTAssertEqual(imported.prescription.repsInReserve, 2)
    }
}
