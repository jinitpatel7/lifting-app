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

    private let monday = WorkoutDate("2026-11-16")!

    private func workout(_ day: WorkoutDate, minutes: Double? = 60, sets: Int = 3, reps: Int = 5, sides: Double = 1, rated: Int = 0, load: Double? = 100,
                         lift: UUID = UUID(), main: Bool = true) -> SessionFact {
        let facts = (0..<sets).map { index in
            SetFact(exerciseID: lift, name: "Lift", primary: [.chest], secondary: [], group: .push, main: main, reps: reps, allReps: Double(reps) * sides,
                rir: index < rated ? 2 : nil, volume: load.map { $0 * Double(reps) * sides }, estimate: load)
        }
        return SessionFact(id: UUID(), date: day, name: "", minutes: minutes, sets: facts, volume: facts.reduce(0) { $0 + ($1.volume ?? 0) })
    }

    private func report(_ facts: [SessionFact], _ range: StatRange = .quarter, today: WorkoutDate? = nil, from: WorkoutDate? = nil, to: WorkoutDate? = nil,
                        trimmed: Bool = false) -> StatReport {
        StatReport(facts, records: [], range: range, today: today ?? monday.offset(2), settings: nil, from: from, to: to, trimmed: trimmed)
    }

    func testStatsCountWeeksSinceTheFirstWorkoutAndSetTheRunningWeekApart() throws {
        // Two workouts, an empty week, one workout, then one this week.
        let stats = report([-21, -19, -7, 0].map { workout(monday.offset($0)) })
        let often = try XCTUnwrap(stats.readings[.frequency])
        XCTAssertEqual(often.points.map(\.value), [2, 0, 1, 1])
        XCTAssertEqual(often.points.map(\.running), [false, false, false, true])
        XCTAssertEqual(try XCTUnwrap(often.average), 1, accuracy: 1e-9)
        XCTAssertEqual(stats.weeks, 3)
        XCTAssertNil(often.change)
        XCTAssertTrue(often.fit.isEmpty)
        let length = try XCTUnwrap(stats.readings[.duration])
        XCTAssertEqual(length.points.map(\.index), [0, 2, 3])
        XCTAssertEqual(stats.readings[.sets]?.total, 12)
        XCTAssertEqual(stats.readings[.sets]?.average, 3)
        XCTAssertEqual([stats.facts.count, stats.settled.count], [4, 3])
        XCTAssertEqual(TrainingStats.areaBalance(stats.settled, weeks: stats.weeks).first?.value, 3)
    }

    func testStatsLeaveOutUnknownTimeAndWorkoutsWithoutVolume() throws {
        let days = [-14, -12, -7].map(monday.offset)
        let stats = report([workout(days[0], minutes: 60, sets: 10, reps: 8, sides: 2, rated: 5), workout(days[1], minutes: nil, sets: 10, load: nil),
            workout(days[2], minutes: 0, sets: 4)])
        XCTAssertEqual(stats.readings[.duration]?.average, 60)
        XCTAssertEqual(stats.readings[.density]?.average, 10)
        XCTAssertEqual(stats.readings[.reps]?.total, 160 + 50 + 20)
        XCTAssertEqual(try XCTUnwrap(stats.readings[.repsPerSet]?.average), Double(80 + 50 + 20) / 24, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(stats.readings[.sessionVolume]?.average), (16000 + 2000) / 2, accuracy: 1e-9)
        XCTAssertNil(stats.readings[.reserve])
        XCTAssertEqual(report([workout(days[0], sets: 4, rated: 2)]).readings[.reserve]?.average, 2)
        let trimmed = report([workout(days[0])], trimmed: true)
        XCTAssertNil(trimmed.readings[.duration])
        XCTAssertNil(trimmed.readings[.density])
        XCTAssertNotNil(trimmed.readings[.sets])
    }

    func testStatsCompareEqualStretchesOfFullWeeks() throws {
        // One a week for four weeks, then two a week. This week has nothing and must not matter.
        let facts = (1...8).reversed().flatMap { week in (0..<(week > 4 ? 1 : 2)).map { workout(monday.offset(-7 * week + $0), sets: 4) } }
        let change = try XCTUnwrap(report(facts, .month).readings[.frequency]?.change)
        XCTAssertEqual([change.now, change.before], [2, 1])
        XCTAssertEqual(report(facts, .month).readings[.sets]?.change?.percentText, "100%")
        XCTAssertEqual(report(facts, .month).readings[.setsPerWorkout]?.change?.direction, .same)
        XCTAssertFalse(try XCTUnwrap(report(facts, .all).readings[.frequency]).fit.isEmpty)
        XCTAssertNil(report(facts, .quarter).readings[.frequency]?.change)
        // A range ended by the filter on the last day of a week has no running week.
        let cut = report(facts, .month, to: monday.offset(-1))
        XCTAssertTrue(cut.readings[.frequency]?.points.allSatisfy { !$0.running } ?? false)
        XCTAssertEqual(cut.readings[.frequency]?.points.map(\.value), [2, 2, 2, 2])
        XCTAssertEqual(report(facts, .all, from: monday.offset(-14)).readings[.frequency]?.points.count, 3)
    }

    func testStatsUseMonthsOnlyForLongHistories() throws {
        let long = (0..<60).reversed().map { workout(monday.offset(-7 * $0)) }
        XCTAssertFalse(report(long, .half).monthly)
        let year = report(long, .year)
        XCTAssertTrue(year.monthly)
        XCTAssertEqual(year.readings[.sets]?.points.count, 13)
        XCTAssertEqual(year.start.key, "2025-11-01")
        XCTAssertEqual(try XCTUnwrap(year.readings[.frequency]?.average), 1, accuracy: 0.03)
        XCTAssertFalse(report(Array(long.suffix(10)), .all).monthly)
        XCTAssertEqual(report(long, .all).readings[.sets]?.total, 180)
    }

    func testStatsStartSmall() throws {
        XCTAssertTrue(report([]).readings.isEmpty)
        XCTAssertTrue(report([]).facts.isEmpty)
        let one = report([workout(monday.offset(1))])
        XCTAssertEqual(one.readings[.frequency]?.average, 1)
        XCTAssertEqual(one.readings[.frequency]?.soFar, true)
        XCTAssertEqual(one.settled.count, 1)
        XCTAssertNil(one.readings[.strength])
        let pace = TrainingStats.areaPace([workout(monday.offset(-14), sets: 6), workout(monday, sets: 2)], today: monday.offset(2), settings: nil)
        XCTAssertEqual(pace.first?.now, 2)
        XCTAssertEqual(pace.first?.average, 3)
        XCTAssertNil(TrainingStats.areaPace([workout(monday)], today: monday, settings: nil).first?.average)
    }

    func testStrengthIndexIsTheMedianChangeOfMainLifts() throws {
        let lifts = [UUID(), UUID(), UUID()], curl = UUID()
        var facts: [SessionFact] = []
        for week in 0..<5 {
            let day = monday.offset(-35 + week * 7)
            for (lift, gain) in zip(lifts, [1.0, 2, 10]) { facts.append(workout(day, load: 100 + gain * Double(week), lift: lift)) }
            facts.append(workout(day, load: 10 + Double(week) * 10, lift: curl, main: false))
        }
        let index = try XCTUnwrap(report(facts).readings[.strength])
        XCTAssertEqual(index.points.count, 5)
        for (point, expected) in zip(index.points, [0.0, 2, 4, 6, 8]) { XCTAssertEqual(point.value, expected, accuracy: 1e-9) }
        XCTAssertEqual(index.change?.percentText, "8%")
        XCTAssertEqual(TrendLine.direction(index.fit), .up)
    }

    func testTrendLineStaysAboveZeroForCounts() {
        let falling = [9.0, 6, 1, 0, 0, 0, 0].enumerated().map { TrendLine.Point(x: Double($0.offset), y: $0.element) }
        XCTAssertTrue(TrendLine.fit(falling).allSatisfy { $0.y >= 0 })
        XCTAssertEqual(TrendLine.direction(TrendLine.fit(falling)), .down)
        XCTAssertLessThan(TrendLine.fit(falling, signed: true).map(\.y).min() ?? 0, 0)
        XCTAssertNil(TrendLine.direction([]))
    }

    func testSampleStatsAgreeWithTheLog() throws {
        let (data, today) = try sample()
        let facts = TrainingStats.facts(data), records = TrainingStats.recordTimeline(data)
        let stats = StatReport(facts, records: records, range: .all, today: today, settings: nil)
        XCTAssertEqual(stats.facts.count, facts.count)
        XCTAssertEqual(stats.readings[.records]?.total, Double(records.count))
        XCTAssertEqual(stats.readings[.volume]?.total ?? 0, facts.reduce(0) { $0 + $1.volume }, accuracy: 1e-3)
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

    func testWeeklyBodyweightAveragesEachWeekAndLeavesGaps() throws {
        let entries = try [(-15, 82.0), (-14, 80), (0, 78), (1, 79), (3, 90)].map { offset, value in
            BodyweightEntry(localDate: monday.offset(offset), createdAt: Date(), updatedAt: Date(), mass: try XCTUnwrap(Mass(value)))
        }
        let weeks = TrainingStats.weeklyBodyweight(entries, count: 4, today: monday.offset(2), settings: nil)
        XCTAssertEqual(weeks.map(\.average), [82, 80, nil, 78.5])
        XCTAssertEqual(weeks.map(\.start), [-21, -14, -7, 0].map(monday.offset))
    }
}
