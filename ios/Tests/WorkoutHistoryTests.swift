import Foundation
import XCTest
@testable import SetlineData

final class WorkoutHistoryTests: XCTestCase {
    func testMissedWorkoutAndCorrectionRefreshDerivedResults() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineHistory-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let press = Exercise(name: "Bench Press")
            let store = try TrainingRepository(files: files, catalog: [press])
            let entry = PlannedExercise(variant: ExerciseVariant(exercise: press, equipment: nil, measurement: .weightReps(basis: .total, reps: .total)),
                prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5), target: .weight(try XCTUnwrap(Mass(70)))))
            let version = try store.saveRoutine(name: "Press Day", exercises: [entry])
            let day = try XCTUnwrap(WorkoutDate("2026-11-08"))
            let start = day.calendarDate.addingTimeInterval(12 * 3600)
            let now = start.addingTimeInterval(24 * 3600)
            var draft = HistoryEditDraft(template: version, day: day, start: start, unit: .kg)
            draft.minutes = "40"
            draft.notes = "From notebook"
            XCTAssertThrowsError(try store.saveHistory(draft, at: now, timeZone: .gmt))
            XCTAssertTrue(draft.exercises[0].sets[0].input.amount.isEmpty)
            draft.exercises[0].sets[0].row.status = .completed
            draft.exercises[0].sets[0].input.amount = "84"
            draft.exercises[0].sets[0].input.reps = "5"
            let id = try store.saveHistory(draft, at: now, timeZone: .gmt)
            let original = try XCTUnwrap(store.records.sessions.first)
            XCTAssertEqual(original.id, id)
            XCTAssertEqual(original.historyStatus, .completed)
            XCTAssertEqual(WorkoutHistory.metrics(original).duration, 2400)
            XCTAssertEqual(WorkoutHistory.metrics(original).volume, 420)
            try store.addPrediction(FuturePrediction(variant: entry.variant.key, sourceSessionIDs: [id], amount: .weight(try XCTUnwrap(Mass(85)))))
            var edit = HistoryEditDraft(session: original, day: day, start: start, unit: .kg)
            edit.exercises[0].sets[0].input.amount = "80"
            try store.saveHistory(edit, at: now, timeZone: .gmt)
            let reopened = try TrainingRepository(files: files, catalog: [press])
            let corrected = try XCTUnwrap(reopened.records.sessions.first)
            XCTAssertEqual(corrected.routineSnapshot, version)
            XCTAssertEqual(corrected.performedSets.first?.id, original.performedSets.first?.id)
            XCTAssertEqual(corrected.localDate, day)
            XCTAssertEqual(corrected.workoutLog?.notes, "From notebook")
            XCTAssertEqual(WorkoutHistory.metrics(corrected).volume, 400)
            let trend = WorkoutAnalytics.exercises(reopened.records, filter: HistoryFilter(), purpose: .working, settings: AnalyticsSettings())
            XCTAssertEqual(trend.first?.records.heaviest?.load, 80)
            XCTAssertTrue(reopened.records.predictions.isEmpty)
            XCTAssertTrue(WorkoutHistory.filtered(reopened.records.sessions, by: HistoryFilter(from: day.offset(1))).isEmpty)
        }
    }

    func testRoutineComparisonFlagsDifferentOrderAndEquipment() throws {
        let day = try XCTUnwrap(WorkoutDate("2026-11-08"))
        let start = day.calendarDate
        let routine = UUID()
        let press = Exercise(name: "Press"), row = Exercise(name: "Row")
        let firstBar = Equipment(name: "Station A", kind: .machine), secondBar = Equipment(name: "Station B", kind: .machine)
        let measurement = Measurement.weightReps(basis: .total, reps: .total)
        let prescription = SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5))
        let first = PlannedExercise(variant: ExerciseVariant(exercise: press, equipment: firstBar, measurement: measurement), prescription: prescription)
        let second = PlannedExercise(variant: ExerciseVariant(exercise: row, equipment: nil, measurement: measurement), prescription: prescription)
        let changed = PlannedExercise(id: first.id, variant: ExerciseVariant(exercise: press, equipment: secondBar, measurement: measurement), prescription: prescription)
        func make(_ entries: [PlannedExercise], revision: Int, rowLoad: Double) throws -> WorkoutSession {
            let version = RoutineVersion(routineID: routine, revision: revision, createdAt: start, name: "Upper", exercises: entries)
            let performed = try entries.map { entry in
                PerformedSet(plannedExerciseID: entry.id, order: 1, repetitions: .total(5),
                    amount: .weight(try XCTUnwrap(Mass(entry.id == second.id ? rowLoad : 75))), recordedAt: start)
            }
            return WorkoutSession(localDate: day, timeZoneIdentifier: "GMT", startedAt: start, scheduleID: nil, routineSnapshot: version,
                completedAt: start, performedSets: performed)
        }
        let original = try make([first, second], revision: 1, rowLoad: 50)
        let updated = try make([second, changed], revision: 2, rowLoad: 55)
        let scope = try XCTUnwrap(WorkoutHistory.scopes(updated, original).first)
        let result = WorkoutHistory.compare(updated, original, scope: scope)
        XCTAssertTrue(result.orderChanged)
        XCTAssertTrue(result.equipmentChanged)
        XCTAssertEqual(result.volumeChange, 25)
        XCTAssertEqual(result.volume?.percent != nil, true)
        XCTAssertFalse(result.partialVolume)
        XCTAssertTrue(result.partialReps, "The press moved to another station")
        XCTAssertFalse(result.oneEndedEarly)
        var stopped = updated
        stopped.endedEarly = true
        XCTAssertTrue(WorkoutHistory.compare(stopped, original, scope: HistoryScope(exerciseID: nil, label: "")).oneEndedEarly)
        XCTAssertNil(WorkoutHistory.compare(updated, original, scope: HistoryScope(exerciseID: press.id, label: press.name)).volumeChange)
    }

    @MainActor private func scratch(catalog: [Exercise] = []) throws -> (TrainingRepository, TrainingFiles) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineDelete-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let files = TrainingFiles(directory: directory)
        return (try TrainingRepository(files: files, catalog: catalog), files)
    }

    private func save(_ records: TrainingRecords) throws -> Data {
        try SetlineBackup.make(records, settings: BackupDisplaySettings(appearance: "dark", opaque: false, unit: .kg), options: BackupOptions(photos: true)).data
    }

    @MainActor func testDeletingAWorkoutLeavesNothingBehindAndCanBeUndone() throws {
        let (store, files) = try scratch(catalog: shippedCatalog.map(\.exercise))
        var seed = try SampleProfile.records(catalog: store.catalog, now: Date(), unit: .kg)
        let forecasted = seed.sessions.filter { $0.completedAt != nil }.sorted { $0.startedAt < $1.startedAt }
        let last = try XCTUnwrap(forecasted.last), today = WorkoutDate(Date())
        let copy = PhotoLocation.photoLibrary(localIdentifier: "both"), only = PhotoLocation.photoLibrary(localIdentifier: "only")
        seed.photos = [DevicePhotoReference(location: only, subject: .session(last.id), localDate: last.localDate),
                       DevicePhotoReference(location: copy, subject: .session(last.id), localDate: last.localDate),
                       DevicePhotoReference(location: copy, localDate: last.localDate)]
        try store.commit { $0 = seed }
        let fingerprint = Data("{\"ids\":[\"\(last.id.uuidString)\"]}".utf8).base64EncodedString()
        let row = try XCTUnwrap(last.plan.exercises.first { entry in last.performedSets.contains { $0.plannedExerciseID == entry.id } })
        let slot = try XCTUnwrap(seed.routineVersions.first), other = ProgressionDecision(versionID: slot.id, rowID: slot.exercises[1].id, fingerprint: "other", working: nil)
        try store.commit {
            $0.progressionDecisions = [ProgressionDecision(versionID: slot.id, rowID: slot.exercises[0].id, fingerprint: fingerprint, working: nil), other]
            $0.predictions = [FuturePrediction(variant: row.variant.key, sourceSessionIDs: [last.id], reps: RepRange(minimum: 5, maximum: 6))]
        }

        // A repeat stores the workout's ID as its reference and as forecast evidence.
        let again = try store.repeatSession(last.id)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(again.performanceForecasts), as: UTF8.self).contains(last.id.uuidString))
        XCTAssertThrowsError(try store.deleteSession(again.id, today: today), "An open workout is not history.")
        XCTAssertThrowsError(try store.deleteSession(UUID(), today: today))
        let before = store.records
        let deleted = try store.deleteSession(last.id, today: today)

        XCTAssertFalse(String(decoding: try JSONEncoder().encode(store.records), as: UTF8.self).contains(last.id.uuidString))
        XCTAssertEqual(store.records.progressionDecisions, [other])
        XCTAssertTrue(store.records.predictions.isEmpty)
        XCTAssertEqual(store.records.photos.map(\.location), [only, copy])
        XCTAssertEqual(store.records.progressPhotos(on: last.localDate).count, 2)
        XCTAssertNoThrow(try SetlineBackup.read(save(store.records)))
        XCTAssertEqual(try files.loadUserData(), store.records)

        XCTAssertTrue(deleted.canRestore(in: store.records))
        try store.restoreSession(deleted)
        var restored = store.records, expected = before
        restored.companionCursor = nil; expected.companionCursor = nil
        XCTAssertEqual(restored, expected)

        let second = try store.deleteSession(last.id, today: today)
        try store.saveBodyweight(try XCTUnwrap(Mass(80)), on: today)
        XCTAssertFalse(second.canRestore(in: store.records))
        XCTAssertThrowsError(try store.restoreSession(second), "Undo must not discard newer changes.")
    }

    @MainActor func testDeletingAPlannedWorkoutKeepsTheRotationInPlace() throws {
        let press = Exercise(name: "Press"), (store, _) = try scratch(catalog: [press]), start = try XCTUnwrap(WorkoutDate("2026-03-02"))
        let names = ["A", "B", "C"]
        let plans = try names.map { name in
            try store.saveRoutine(name: name, exercises: [PlannedExercise(variant: ExerciseVariant(exercise: press, equipment: nil, measurement: .bodyweight(reps: .total)),
                prescription: SetPrescription(sets: 1, reps: RepRange(minimum: 5, maximum: 5)))], at: start.calendarDate)
        }
        try store.saveRotation(RoutineRotation(start: start, interval: 1, versionIDs: plans.map(\.id)), today: start)
        @MainActor func slot(_ day: WorkoutDate, today: WorkoutDate) throws -> ScheduleOccurrence { try XCTUnwrap(store.records.scheduled(on: [day], today: today).first) }
        @MainActor func train(_ day: WorkoutDate) throws -> UUID {
            let noon = day.calendarDate.addingTimeInterval(12 * 3600)
            let session = try store.startScheduled(slot(day, today: day).id, on: day, at: noon, timeZone: .gmt)
            try store.saveSet(PerformedSet(plannedExerciseID: session.plan.exercises[0].id, order: 1, repetitions: .total(5), recordedAt: noon), in: session.id)
            try store.finishSession(session.id, at: noon.addingTimeInterval(60))
            return session.id
        }
        let first = try train(start), second = try train(start.offset(1)), next = start.offset(2)
        XCTAssertEqual(try slot(next, today: next).versionID, plans[2].id)

        // An older workout goes, and the rotation still moves on to C.
        try store.deleteSession(first, today: next)
        XCTAssertEqual(try slot(start, today: next).status, .skipped)
        XCTAssertEqual(try slot(next, today: next).versionID, plans[2].id)
        // The latest one goes, so B is due again.
        try store.deleteSession(second, today: next)
        XCTAssertEqual(try slot(start.offset(1), today: next).status, .missed)
        XCTAssertEqual(try slot(next, today: next).versionID, plans[1].id)
        // Deleted the same day, it can be started again.
        let today = try train(next)
        try store.deleteSession(today, today: next)
        XCTAssertEqual(try slot(next, today: next).status, .planned)
        _ = try train(next)
    }
}
