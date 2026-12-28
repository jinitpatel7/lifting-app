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
        if case .available(let score) = PrescribedWorkoutScore.assessment(session).availability { XCTAssertGreaterThan(score, 50) }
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

    private func readings(_ days: [String: Double]) throws -> [DatedValue] {
        try days.map { DatedValue(date: try XCTUnwrap(WorkoutDate($0.key)), value: $0.value) }.sorted { $0.date < $1.date }
    }

    func testProgressSpansLookBackAWeekMonthAndYear() throws {
        let points = try readings(["2025-11-10": 80, "2026-10-12": 90, "2026-11-08": 95, "2026-11-13": 97, "2026-11-15": 98, "2026-11-18": 100])
        func before(_ span: ProgressSpan) -> Double? { span.baseline(in: points)?.value }
        XCTAssertEqual(before(.workout), 98)
        // 11 November has no reading, so the one three days before it stands in.
        XCTAssertEqual(before(.week), 95)
        XCTAssertEqual(before(.month), 90)
        XCTAssertEqual(before(.year), 80)
        XCTAssertEqual(StatChange(now: 100, before: try XCTUnwrap(before(.year))).percentText, "25%")
        // A reading exactly on the day counts.
        XCTAssertEqual(ProgressSpan.week.baseline(in: try readings(["2026-11-11": 1, "2026-11-18": 2]))?.value, 1)
        // Months end on different days.
        let leap = try XCTUnwrap(WorkoutDate("2028-03-31"))
        XCTAssertEqual(ProgressSpan.month.target(from: leap).day.key, "2028-02-29")
        XCTAssertEqual(ProgressSpan.year.target(from: try XCTUnwrap(WorkoutDate("2028-02-29"))).day.key, "2027-02-28")
    }

    func testProgressSpansStayHiddenWithoutHistory() throws {
        XCTAssertTrue(ProgressSpan.allCases.allSatisfy { $0.baseline(in: []) == nil })
        XCTAssertTrue(ProgressSpan.allCases.allSatisfy { $0.baseline(in: [DatedValue(date: WorkoutDate("2026-11-18")!, value: 1)]) == nil })
        // After a long break only the last workout is comparable: June is neither a week nor a month ago.
        let gap = try readings(["2026-06-01": 90, "2026-11-18": 100])
        XCTAssertEqual(ProgressSpan.allCases.filter { $0.baseline(in: gap) != nil }, [.workout])
        XCTAssertNil(ProgressSpan.week.baseline(in: try readings(["2026-11-04": 1, "2026-11-18": 2])))
        XCTAssertNotNil(ProgressSpan.week.baseline(in: try readings(["2026-11-05": 1, "2026-11-18": 2])))
    }

    func testSetChangesCompareLikeWithLike() throws {
        func set(_ amount: SetAmount?, _ reps: Repetitions?) -> PerformedSet {
            PerformedSet(plannedExerciseID: UUID(), order: 1, repetitions: reps, amount: amount, recordedAt: Date(timeIntervalSince1970: 0))
        }
        func pounds(_ value: Double) throws -> SetAmount { .weight(try XCTUnwrap(Mass(value * WeightUnit.lb.kilogramsPerUnit))) }
        let load = try XCTUnwrap(TrainingStats.setChange(set(try pounds(230), .total(5)), since: set(try pounds(225), .total(8))))
        XCTAssertEqual(load.measure, .weight)
        XCTAssertEqual((load.now - load.before) / WeightUnit.lb.kilogramsPerUnit, 5, accuracy: 1e-9)
        XCTAssertEqual(StatChange(now: load.now, before: load.before).percentText, "2.2%")
        // The same load after a round trip through another unit is not a change, so the reps decide.
        let converted = set(.weight(try XCTUnwrap(Mass(102.06))), .total(7))
        XCTAssertEqual(TrainingStats.setChange(converted, since: set(try pounds(225), .total(8))), SetChange(measure: .reps, now: 7, before: 8))
        let steady = try XCTUnwrap(TrainingStats.setChange(converted, since: converted))
        XCTAssertEqual(StatChange(now: steady.now, before: steady.before).direction, .same)
        XCTAssertEqual(TrainingStats.setChange(set(.durationSeconds(45), nil), since: set(.durationSeconds(60), nil)), SetChange(measure: .duration, now: 45, before: 60))
        XCTAssertNil(TrainingStats.setChange(set(.machineSetting("4"), .total(8)), since: set(.machineSetting("3"), .total(10))))
        XCTAssertNil(TrainingStats.setChange(set(.durationSeconds(45), nil), since: set(try pounds(100), .total(5))))
    }

    func testTinyChangesCountAsTheSame() {
        XCTAssertEqual(StatChange(now: 100.01, before: 100, ignoring: 0.05).direction, .same)
        XCTAssertNil(StatChange(now: 100.01, before: 100, ignoring: 0.05).percentText)
        XCTAssertEqual(StatChange(now: 100.1, before: 100, ignoring: 0.05).direction, .up)
    }

    func testBodyweightChangesUseTheAverages() throws {
        let start = try XCTUnwrap(WorkoutDate("2026-11-01"))
        let entries = try [80.0, 82, 81].enumerated().map { index, value in
            BodyweightEntry(localDate: start.offset(index), createdAt: Date(), updatedAt: Date(), mass: try XCTUnwrap(Mass(value)))
        }
        XCTAssertEqual(BodyweightTrend.averages(BodyweightTrend.points(entries)).map(\.value), [81, 81])
    }
}
