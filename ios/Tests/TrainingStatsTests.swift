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

    private func streak(_ days: [String], goal: Int = 3, today: String, settings: ScheduleSettings? = nil) throws -> TrainingStreak {
        let facts = try days.map { SessionFact(id: UUID(), date: try XCTUnwrap(WorkoutDate($0)), name: "", minutes: nil, sets: [], volume: 0) }
        return TrainingStats.streak(facts, goal: goal, today: try XCTUnwrap(WorkoutDate(today)), settings: settings)
    }

    func testStreakCountsDaysThroughRestDays() async throws {
        // Monday, Tuesday, Wednesday, then the next Monday: the longest gap three fixed days can leave.
        let routine = ["2026-11-16", "2026-11-17", "2026-11-18", "2026-11-23"]
        let resting = try streak(Array(routine.prefix(3)), today: "2026-11-22")
        XCTAssertEqual([resting.current, resting.longest, resting.thisWeek, resting.goal], [7, 7, 3, 3])
        XCTAssertEqual(resting.due?.key, "2026-11-23")
        // The day it is due, before the workout, it still stands.
        XCTAssertEqual(try streak(Array(routine.prefix(3)), today: "2026-11-23").current, 8)
        let trained = try streak(routine, today: "2026-11-23")
        XCTAssertEqual([trained.current, trained.longest, trained.thisWeek], [8, 8, 1])
        XCTAssertEqual(trained.due?.key, "2026-11-28")
        XCTAssertEqual(try streak(["2026-11-23"], today: "2026-11-23").current, 1)
    }

    func testStreakBreaksAfterTheAllowedGap() async throws {
        let ended = try streak(["2026-11-16", "2026-11-18"], today: "2026-11-24")
        XCTAssertEqual([ended.current, ended.longest], [0, 3])
        XCTAssertNil(ended.due)
        let restarted = try streak(["2026-11-02", "2026-11-06", "2026-11-10", "2026-11-16", "2026-11-17"], today: "2026-11-18")
        XCTAssertEqual([restarted.current, restarted.longest], [3, 9])
        let none = try streak([], today: "2026-11-18")
        XCTAssertEqual([none.current, none.longest, none.thisWeek], [0, 0, 0])
    }

    func testStreakCrossesMonthsAndCountsADayOnce() async throws {
        XCTAssertEqual(try streak(["2026-12-28", "2026-12-31", "2027-01-02"], today: "2027-01-03").current, 7)
        XCTAssertEqual(try streak(["2028-02-28", "2028-03-01"], today: "2028-03-01").current, 3)
        let double = try streak(["2026-11-17", "2026-11-17", "2026-11-18"], today: "2026-11-18")
        XCTAssertEqual([double.current, double.longest, double.thisWeek], [2, 2, 3])
        // A log dated ahead, such as after travel, does not extend it.
        XCTAssertEqual(try streak(["2026-11-17", "2026-11-19"], today: "2026-11-18").current, 2)
    }

    func testStreakGapFollowsTheGoal() async throws {
        XCTAssertEqual(try streak(["2026-11-16", "2026-11-17"], goal: 7, today: "2026-11-18").current, 3)
        XCTAssertEqual(try streak(["2026-11-16", "2026-11-17"], goal: 7, today: "2026-11-19").current, 0)
        XCTAssertEqual(try streak(["2026-11-16", "2026-11-18"], goal: 7, today: "2026-11-18").current, 1)
        XCTAssertEqual(try streak(["2026-11-16"], goal: 1, today: "2026-11-23").current, 8)
        XCTAssertEqual(try streak(["2026-11-16"], goal: 1, today: "2026-11-24").current, 0)
        XCTAssertEqual(try streak(["2026-11-16"], goal: 0, today: "2026-11-24").current, 9)
        XCTAssertEqual(try streak(["2026-11-16"], goal: 0, today: "2026-11-25").current, 0)
        let sunday = ScheduleSettings(weekStart: .sunday)
        XCTAssertEqual(try streak(["2026-11-15"], today: "2026-11-16", settings: sunday).thisWeek, 1)
        XCTAssertEqual(try streak(["2026-11-15"], today: "2026-11-16").thisWeek, 0)
    }

    func testMonthGridFollowsTheWeekStart() async throws {
        func grid(_ day: String, _ start: TrainingWeekday) throws -> (blanks: Int, days: [WorkoutDate]) {
            let cells = TrainingStats.monthGrid(try XCTUnwrap(WorkoutDate(day)), start: start)
            return (cells.prefix { $0 == nil }.count, cells.compactMap { $0 })
        }
        // 1 November 2026 is a Sunday.
        XCTAssertEqual(try grid("2026-11-18", .sunday).blanks, 0)
        XCTAssertEqual(try grid("2026-11-18", .monday).blanks, 6)
        XCTAssertEqual(try grid("2026-11-18", .saturday).blanks, 1)
        let leap = try grid("2028-02-10", .monday)
        XCTAssertEqual([leap.blanks, leap.days.count], [1, 29])
        XCTAssertEqual([leap.days.first?.key, leap.days.last?.key], ["2028-02-01", "2028-02-29"])
        XCTAssertEqual(try grid("2026-12-31", .monday).days.count, 31)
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
