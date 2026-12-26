import Foundation
import XCTest
@testable import SetlineData

final class GoalDraftTests: XCTestCase {
    private let bench = UUID()
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    @MainActor private func open() throws -> TrainingRepository { try TrainingRepository(files: TrainingFiles(directory: directory), catalog: []) }

    private func summary(_ data: TrainingRecords = TrainingRecords()) throws -> TrainingSummary {
        TrainingSummary(data, today: try XCTUnwrap(WorkoutDate("2026-11-18")), lookup: { _ in nil })
    }

    private func text(_ value: Double) -> String { value.formatted(.number.grouping(.never)) }

    @MainActor func testGoalsAreCreatedEditedAndRemovedOnDisk() async throws {
        let store = try open()
        try store.saveBodyweight(try XCTUnwrap(Mass(80)), on: try XCTUnwrap(WorkoutDate("2026-11-17")))
        let summary = try summary(store.records)

        var lift = GoalDraft(unit: .lb)
        lift.exerciseID = bench
        lift.name = "Bench press"
        lift.text = text(225)
        try store.saveGoal(try lift.goal(goals: [], summary: summary))
        var weight = GoalDraft(unit: .kg)
        weight.kind = .bodyweight
        weight.text = text(77.5)
        try store.saveGoal(try weight.goal(goals: store.records.goals ?? [], summary: summary))
        var week = GoalDraft(unit: .kg)
        week.kind = .weekly
        week.text = text(4)
        try store.saveGoal(try week.goal(goals: store.records.goals ?? [], summary: summary))

        var saved = try XCTUnwrap(try open().records.goals)
        XCTAssertEqual(saved.map(\.kind), [.strength, .bodyweight, .weekly])
        XCTAssertEqual(saved[0].target, 225 * 0.45359237, accuracy: 1e-9)
        XCTAssertEqual(saved[0].name, "Bench press")
        XCTAssertNil(saved[0].start)
        XCTAssertEqual(saved[1].start, 80)
        XCTAssertNil(saved[1].exerciseID)

        // Opened in the other unit and saved untouched, the target stays exact. An edit keeps the identity and the start.
        XCTAssertEqual(try GoalDraft(editing: saved[0], unit: .kg).goal(goals: saved, summary: summary), saved[0])
        var edit = GoalDraft(editing: saved[1], unit: .kg)
        edit.text = text(76)
        try open().saveGoal(try edit.goal(goals: saved, summary: summary))
        let edited = try XCTUnwrap(try open().records.goals)
        XCTAssertEqual(edited[1].id, saved[1].id)
        XCTAssertEqual([edited[1].target, edited[1].start], [76, 80])

        try open().removeGoal(saved[0].id)
        saved = try XCTUnwrap(try open().records.goals)
        XCTAssertEqual(saved.map(\.kind), [.bodyweight, .weekly])
    }

    func testInvalidEntriesAreRefused() async throws {
        let summary = try summary()
        func attempt(_ kind: TrainingGoal.Kind, _ text: String, exercise: UUID? = nil) throws {
            var draft = GoalDraft(unit: .kg)
            draft.kind = kind
            draft.text = text
            draft.exerciseID = exercise
            _ = try draft.goal(goals: [], summary: summary)
        }
        for value in ["", "heavy", "0", "-5"] { XCTAssertThrowsError(try attempt(.bodyweight, value)) }
        for value in ["", "0", "15", text(2.5)] { XCTAssertThrowsError(try attempt(.weekly, value)) }
        XCTAssertThrowsError(try attempt(.strength, "100"))
    }
}
