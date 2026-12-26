import Foundation
import XCTest
@testable import SetlineData

let shippedCatalog: [CatalogExercise] = {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Setline/Resources/ExerciseCatalog.json")
    return try! JSONDecoder().decode([CatalogExercise].self, from: Data(contentsOf: url))
}()

@MainActor
final class StarterPlanTests: XCTestCase {
    private let catalog = shippedCatalog.map(\.exercise)
    private let today = WorkoutDate("2026-12-23")!

    private func store() throws -> TrainingRepository {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlinePlans-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return try TrainingRepository(files: TrainingFiles(directory: directory), catalog: catalog)
    }

    func testCatalogIsCompleteAndUnambiguous() {
        XCTAssertGreaterThan(catalog.count, 150)
        XCTAssertEqual(Set(catalog.map(\.id)).count, catalog.count)
        XCTAssertEqual(Set(catalog.map { $0.name.lowercased() }).count, catalog.count)
        XCTAssertEqual(shippedCatalog.first?.id.uuidString, "10000000-0000-4000-8000-000000000001")
        for exercise in catalog {
            let profile = exercise.profile!
            XCTAssertFalse(profile.primary.isEmpty, exercise.name)
            XCTAssertTrue(Set(profile.primary).isDisjoint(with: profile.secondary), exercise.name)
            XCTAssertFalse(profile.setup.isEmpty || profile.cues.isEmpty, exercise.name)
            XCTAssertTrue(exercise.usualVariant(equipment: []).measurement.supports(nil), exercise.name)
        }
        // Every muscle, movement and kind of equipment on the filters finds something.
        for muscle in MuscleGroup.allCases { XCTAssertTrue(catalog.contains { $0.profile!.primary.contains(muscle) }, muscle.label) }
        for pattern in MovementPattern.allCases { XCTAssertTrue(catalog.contains { $0.profile!.pattern == pattern }, pattern.label) }
        for kind in EquipmentKind.allCases { XCTAssertTrue(catalog.contains { $0.profile!.equipmentKind == kind }, kind.rawValue) }
    }

    func testSearchMatchesWordsInAnyOrder() {
        func names(_ text: String) -> [String] { ExerciseLibraryQuery(name: text).results(catalog: catalog, custom: [], preferences: [:]).map(\.name) }
        XCTAssertTrue(names("bench dumbbell").contains("Dumbbell Bench Press"))
        XCTAssertTrue(names("machine pulldown").contains("Machine Pulldown"))
        XCTAssertEqual(names("  "), names(""))
        XCTAssertTrue(names("zzz").isEmpty)
    }

    func testUsualLogging() {
        let named = Dictionary(uniqueKeysWithValues: catalog.map { ($0.name, $0) }), gear = Equipment(name: "Dumbbells", kind: .dumbbell)
        func usual(_ name: String) -> SetlineData.Measurement { named[name]!.usualVariant(equipment: [gear]).measurement }
        XCTAssertEqual(usual("Plank"), .duration)
        XCTAssertEqual(usual("Farmer's Carry"), .distance)
        XCTAssertEqual(usual("Assisted Pull-Up"), .assistance(reps: .total))
        XCTAssertEqual(usual("Pull-Up"), .bodyweight(reps: .total))
        XCTAssertEqual(usual("Barbell Back Squat"), .weightReps(basis: .total, reps: .total))
        XCTAssertEqual(usual("Bulgarian Split Squat"), .weightReps(basis: .perDumbbell, reps: .perSide))
        XCTAssertEqual(named["Dumbbell Curl"]!.usualVariant(equipment: []).measurement, .weightReps(basis: .total, reps: .total))
    }

    func testEveryPlanCanBeAddedScheduledAndStarted() throws {
        XCTAssertEqual(Set(StarterPlan.all.map(\.id)).count, StarterPlan.all.count)
        for plan in StarterPlan.all {
            let store = try store(), days = StarterPlan.weekdays(for: plan.days)
            XCTAssertEqual(days.count, plan.days)
            try store.addStarterPlan(plan, weekdays: days, today: today)
            XCTAssertEqual(store.records.currentRoutines.map(\.name), plan.workouts.map(\.name), plan.id)
            XCTAssertLessThanOrEqual(store.records.equipment.count, 1)
            try SetlineBackup.validate(store.records)
            let week = store.records.scheduled(on: (0..<7).map(today.offset), today: today)
            XCTAssertEqual(week.count, plan.days, plan.id)
            for version in store.records.currentRoutines {
                let session = try store.startSession(versionID: version.id)
                try store.prepareWorkoutLog(session.id)
                try store.finishSession(session.id, early: true)
            }
        }
    }

    func testPlansFitTheAnswers() {
        func first(_ days: Int, _ focus: TrainerProfile.Focus?, _ level: TrainerProfile.Experience?) -> String { StarterPlan.ranked(days: days, focus: focus, experience: level)[0].id }
        XCTAssertEqual(first(3, .strength, .experienced), "strength-3")
        XCTAssertEqual(first(4, .muscle, .building), "upper-lower-4")
        XCTAssertEqual(first(4, .strength, .building), "strength-4")
        XCTAssertEqual(first(6, .muscle, .experienced), "push-pull-legs-6")
        XCTAssertEqual(first(3, nil, nil), "full-body-3")
        XCTAssertEqual(StarterPlan.ranked(days: 1, focus: .fitness, experience: .new).count, StarterPlan.all.count)
    }

    func testAPlanReplacesTheScheduleAndReusesDumbbells() throws {
        let store = try store(), plans = StarterPlan.all
        try store.addStarterPlan(plans[0], weekdays: nil, today: today)
        XCTAssertFalse(store.records.hasSchedule)
        try store.addStarterPlan(plans[0], weekdays: [.monday, .wednesday, .friday], today: today)
        try store.addStarterPlan(plans[1], weekdays: [.tuesday, .saturday], today: today.offset(7))
        XCTAssertEqual(store.records.equipment.count, 1)
        let next = store.records.scheduled(on: (7..<14).map(today.offset), today: today.offset(7))
        XCTAssertEqual(next.map(\.date.weekday).sorted { $0.rawValue < $1.rawValue }, [.tuesday, .saturday])
        // The days before the change still show the first plan.
        XCTAssertEqual(store.records.scheduled(on: (0..<7).map(today.offset), today: today).count, 3)
        XCTAssertThrowsError(try store.addStarterPlan(plans[0], weekdays: [.monday], today: today))
        try SetlineBackup.validate(store.records)
    }

    func testDeletingARoutineClearsTheScheduleAndKeepsHistory() throws {
        let store = try store()
        try store.addStarterPlan(StarterPlan.all[0], weekdays: [.monday, .wednesday, .friday], today: today)
        let routines = store.records.currentRoutines, gone = routines[1], kept = routines[0]
        let session = try store.startSession(versionID: gone.id)
        try store.finishSession(session.id, early: true)
        try store.addScheduledWorkout(ScheduledWorkout(localDate: today.offset(2), routineVersionID: gone.id))
        try store.saveRotation(RoutineRotation(start: today, interval: 2, versionIDs: [gone.id, kept.id]), today: today)
        try store.deleteRoutine(gone.routineID, today: today)
        XCTAssertEqual(store.records.currentRoutines.map(\.id), [kept.id, routines[2].id])
        XCTAssertFalse(store.records.availableVersions.contains { $0.routineID == gone.routineID })
        XCTAssertFalse(store.records.scheduled(on: (0..<21).map(today.offset), today: today).contains { $0.versionID == gone.id })
        XCTAssertEqual(store.records.rotations?.last?.versionIDs, [kept.id])
        XCTAssertEqual(store.records.sessions.first?.plan.name, gone.name)
        try SetlineBackup.validate(store.records)
        XCTAssertThrowsError(try store.deleteRoutine(gone.routineID, today: today))
    }
}
