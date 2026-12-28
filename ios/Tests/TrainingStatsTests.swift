import Foundation
import XCTest
@testable import SetlineData

final class TrainingStatsTests: XCTestCase {
    private func catalog() throws -> [Exercise] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Setline/Resources/ExerciseCatalog.json")
        return try JSONDecoder().decode([CatalogExercise].self, from: Data(contentsOf: url)).map(\.exercise)
    }

    private func sample(_ day: String = "2026-11-18") throws -> (TrainingRecords, WorkoutDate) {
        let today = try XCTUnwrap(WorkoutDate(day))
        let now = today.calendarDate.addingTimeInterval(12 * 3600)
        return (try SampleProfile.records(catalog: try catalog(), now: now, timeZone: .gmt), today)
    }

    func testSampleProfileIsAValidBackup() async throws {
        let (data, today) = try sample()
        XCTAssertEqual(data.sessions.count, 26 * 4 - 6)
        XCTAssertTrue(data.sessions.allSatisfy { $0.localDate < today })
        let settings = BackupDisplaySettings(appearance: "dark", opaque: false, unit: .kg)
        let backup = try SetlineBackup.make(data, settings: settings, options: BackupOptions(photos: true))
        XCTAssertEqual(try SetlineBackup.read(try backup.data).payload.records.goals, data.goals)
        let session = try XCTUnwrap(data.sessions.last)
        if case .available(let score) = PrescribedWorkoutScore.assessment(session, progress: nil).availability { XCTAssertGreaterThan(score, 50) }
        else { XCTFail("The sample workout has no score") }
    }

    func testStreakCountsWeeksThatMetTheGoal() async throws {
        let monday = try XCTUnwrap(WorkoutDate("2026-11-16"))
        func fact(_ offset: Int) -> SessionFact { SessionFact(id: UUID(), date: monday.offset(offset), name: "", minutes: nil, sets: [], volume: 0) }
        let facts = [-28, -27, -21, -14, -13, -7, -6, 0].map(fact)
        let open = TrainingStats.streak(facts, goal: 2, today: monday.offset(2), settings: nil)
        XCTAssertEqual([open.current, open.longest, open.thisWeek], [2, 2, 1])
        let met = TrainingStats.streak(facts + [fact(1)], goal: 2, today: monday.offset(2), settings: nil)
        XCTAssertEqual([met.current, met.longest, met.thisWeek], [3, 3, 2])
        XCTAssertEqual(TrainingStats.streak([], goal: 3, today: monday, settings: nil).current, 0)
    }

    func testSummariesAgreeWithTheLog() async throws {
        let (data, today) = try sample()
        let summary = TrainingSummary(data, today: today, lookup: { _ in nil })
        XCTAssertEqual(summary.facts.count, data.sessions.count)
        XCTAssertEqual(summary.facts.reduce(0) { $0 + $1.sets.count }, data.sessions.reduce(0) { $0 + $1.performedSets.count })
        XCTAssertEqual(TrainingStats.activity(summary.facts, today: today, settings: nil).filter(\.trained).count, data.sessions.count)
        XCTAssertEqual(TrainingStats.repBands(summary.facts).reduce(0) { $0 + $1.count }, summary.facts.reduce(0) { $0 + $1.sets.count })
        XCTAssertEqual(TrainingStats.weekdays(summary.facts).count, 7)
        XCTAssertTrue(summary.records.allSatisfy { $0.value > $0.previous })
        XCTAssertEqual(TrainingStats.weekly(summary.facts, count: 12, today: today, settings: nil).last?.start.weekday, .monday)
        let last = try XCTUnwrap(data.sessions.last)
        XCTAssertEqual(TrainingStats.liftChanges(last, in: data.sessions).count, last.plan.exercises.count)
        XCTAssertTrue(TrainingStats.liftChanges(last, in: data.sessions).allSatisfy { $0.previous != nil })
        let squat = try XCTUnwrap(last.plan.exercises.first)
        let pairs = TrainingStats.setPairs(data, key: squat.comparableKey(in: last.id))
        XCTAssertEqual(pairs.reduce(0) { $0 + $1.count }, data.sessions.reduce(0) { total, session in
            let ids = session.plan.exercises.filter { $0.variant.exercise.id == squat.variant.exercise.id }.map(\.id)
            return total + session.performedSets.filter { ids.contains($0.plannedExerciseID) }.count
        })
    }

    func testGoalsReplaceProjectAndValidate() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineGoals-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try TrainingRepository(files: TrainingFiles(directory: directory), catalog: [])
            XCTAssertEqual(store.records.weeklyGoal, 3)
            try store.saveGoal(TrainingGoal(kind: .weekly, target: 4))
            try store.saveGoal(TrainingGoal(kind: .weekly, target: 5))
            XCTAssertEqual(store.records.goals?.count, 1)
            XCTAssertEqual(store.records.weeklyGoal, 5)
            XCTAssertThrowsError(try store.saveGoal(TrainingGoal(kind: .weekly, target: 2.5)))
            XCTAssertThrowsError(try store.saveGoal(TrainingGoal(kind: .strength, target: 100)))
            XCTAssertEqual(try TrainingRepository(files: TrainingFiles(directory: directory), catalog: []).records.weeklyGoal, 5)
        }
        let today = try XCTUnwrap(WorkoutDate("2026-11-18"))
        let rising = (0..<6).map { DatedValue(date: today.offset($0 * 7 - 35), value: 100 + Double($0)) }
        XCTAssertEqual(TrainingStats.projectDate(rising, target: 107, today: today), today.offset(14))
        XCTAssertNil(TrainingStats.projectDate(rising, target: 90, today: today))
        XCTAssertNil(TrainingStats.projectDate(Array(rising.suffix(3)), target: 107, today: today))
    }

    func testTrendLineFollowsReadingsAndNeedsEnoughOfThem() {
        let line = TrendLine.fit((0..<10).map { TrendLine.Point(x: Double($0), y: 3 + 2 * Double($0)) })
        XCTAssertEqual(line.count, 32)
        for point in line { XCTAssertEqual(point.y, 3 + 2 * point.x, accuracy: 1e-6) }
        // One spike pulls the line without reaching it.
        let bumpy = TrendLine.fit((0..<11).map { TrendLine.Point(x: Double($0), y: $0 == 5 ? 100 : 10) })
        XCTAssertLessThan(bumpy.map(\.y).max() ?? 100, 50)
        XCTAssertTrue(TrendLine.fit((0..<3).map { TrendLine.Point(x: Double($0), y: 1) }).isEmpty)
        XCTAssertTrue(TrendLine.fit((0..<6).map { TrendLine.Point(x: 1, y: Double($0)) }).isEmpty)
        XCTAssertTrue(TrendLine.fit([0, 0, 0, 0, 0, 1, 9].map { TrendLine.Point(x: $0, y: 5) }).allSatisfy { abs($0.y - 5) < 1e-9 })
    }

    func testChangesCarryDirectionAndPercent() {
        XCTAssertEqual(StatChange(now: 110, before: 100).direction, .up)
        XCTAssertEqual(StatChange(now: 110, before: 100).percentText, "10%")
        XCTAssertEqual(StatChange(now: 95.5, before: 100).direction, .down)
        XCTAssertEqual(StatChange(now: 95.5, before: 100).percentText, "4.5%")
        XCTAssertNil(StatChange(now: 5, before: 0).percentText)
        XCTAssertEqual(StatChange(now: 0.1 + 0.2, before: 0.3).direction, .same)
    }
}
