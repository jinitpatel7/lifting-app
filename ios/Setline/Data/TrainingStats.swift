import Foundation

enum MovementGroup: String, CaseIterable, Identifiable {
    case push = "Push", pull = "Pull", legs = "Legs", other = "Core and other"
    var id: Self { self }

    init(_ pattern: MovementPattern?) {
        switch pattern {
        case .horizontalPush, .verticalPush, .elbowExtension, .chestFly, .shoulderRaise: self = .push
        case .horizontalPull, .verticalPull, .elbowFlexion, .shrug: self = .pull
        case .squat, .hinge, .lunge, .kneeFlexion, .kneeExtension, .ankleExtension, .hipSide: self = .legs
        default: self = .other
        }
    }
}

struct SetFact {
    let exerciseID: UUID
    let name: String
    let primary: Set<MuscleGroup>
    let secondary: Set<MuscleGroup>
    let group: MovementGroup
    /// A compound lift, the kind the strength index follows.
    let main: Bool
    /// One side of per-side work.
    let reps: Int?
    /// Both sides of per-side work.
    let allReps: Double?
    let rir: Double?
    let volume: Double?
    let estimate: Double?
}

/// One finished workout, reduced to its working sets. Volume is in kilograms.
struct SessionFact: Identifiable {
    let id: UUID
    let date: WorkoutDate
    let name: String
    let minutes: Double?
    let sets: [SetFact]
    let volume: Double
}

struct WeekFact: Identifiable {
    let start: WorkoutDate
    var workouts = 0
    var sets = 0
    var volume = 0.0
    var id: WorkoutDate { start }
}

/// `current` and `longest` are in calendar days, rest days included.
struct TrainingStreak {
    var current = 0
    var longest = 0
    var thisWeek = 0
    let goal: Int
    /// The last day a workout still keeps the current streak.
    var due: WorkoutDate?
}

struct ActivityDay: Identifiable {
    let date: WorkoutDate
    let sets: Int
    let trained: Bool
    let future: Bool
    var id: WorkoutDate { date }
    var level: Int { trained ? TrainingStats.dayLevel(sets) : 0 }
}

struct MuscleSetCount: Identifiable {
    let muscle: MuscleGroup
    var direct = 0
    var indirect = 0
    var id: MuscleGroup { muscle }
}

struct StatBand: Identifiable {
    let label: String
    let count: Int
    var id: String { label }
}

struct DatedValue: Identifiable, Equatable {
    let date: WorkoutDate
    let value: Double
    var id: WorkoutDate { date }
}

struct LiftSeries: Identifiable {
    let id: UUID
    let name: String
    var points: [DatedValue]
}

struct PersonalRecord: Identifiable {
    let date: WorkoutDate
    let exerciseID: UUID
    let name: String
    let equipment: String
    let metric: AnalyticsMetric
    let value: Double
    let previous: Double
    var id: String { "\(date.key)\(exerciseID)\(equipment)\(metric.rawValue)\(value)" }
}

struct AreaBalance: Identifiable {
    let label: String
    let value: Double
    var id: String { label }
}

struct MuscleWeek: Identifiable {
    let start: WorkoutDate
    var sets: [MuscleGroup: Double] = [:]
    var id: WorkoutDate { start }
}

struct SetPair: Identifiable {
    let load: Double
    let reps: Int
    var count: Int
    var last: WorkoutDate
    var id: String { "\(load)x\(reps)" }
}

struct LiftChange: Identifiable {
    let row: PlannedExercise
    let best: PerformedSet
    let previous: PerformedSet?
    let previousDate: WorkoutDate?
    var id: UUID { row.id }
}

struct GoalProgress {
    var current: Double?
    var start: Double?
    var fraction = 0.0
    var done = false
    var projected: WorkoutDate?
}

/// Everything Today and Milestones read, worked out once per change.
struct TrainingSummary {
    let facts: [SessionFact]
    let streak: TrainingStreak
    let records: [PersonalRecord]
    let lifts: [LiftSeries]
    let weights: [DatedValue]
    let progress: [UUID: WorkoutProgress]

    init(_ data: TrainingRecords, today: WorkoutDate, lookup: (UUID) -> ExerciseProfile?) {
        facts = TrainingStats.facts(data, lookup: lookup)
        streak = TrainingStats.streak(facts, goal: data.weeklyGoal, today: today, settings: data.scheduleSettings)
        records = TrainingStats.recordTimeline(data)
        lifts = TrainingStats.strength(data)
        progress = WorkoutProgress.all(data.sessions)
        weights = BodyweightTrend.points(data.bodyweightEntries, through: today).map {
            DatedValue(date: $0.entry.localDate, value: $0.smoothedKilograms ?? $0.entry.mass.kilograms)
        }
    }
}

enum TrainingStats {
    static let areas: [(String, Set<MuscleGroup>)] = [("Chest", [.chest]), ("Back", [.lats, .traps, .lowerBack]), ("Shoulders", [.shoulders]),
        ("Arms", [.biceps, .triceps, .forearms]), ("Legs", [.quads, .hamstrings, .glutes, .calves, .shins, .adductors]), ("Core", [.core])]

    private static let mainPatterns: Set<MovementPattern> = [.horizontalPush, .verticalPush, .horizontalPull, .verticalPull, .squat, .hinge, .lunge]

    static func dayLevel(_ sets: Int) -> Int { sets < 8 ? 1 : sets < 14 ? 2 : sets < 20 ? 3 : 4 }
    static func muscleLevel(_ sets: Double) -> Int { sets <= 0 ? 0 : sets < 5 ? 1 : sets < 10 ? 2 : sets < 15 ? 3 : 4 }

    static func weekStart(_ day: WorkoutDate, settings: ScheduleSettings?) -> WorkoutDate {
        ScheduleSettings(weekStart: settings?.weekStart ?? .monday).dates(around: day)[0]
    }

    static func facts(_ data: TrainingRecords, filter: HistoryFilter = HistoryFilter(), lookup: (UUID) -> ExerciseProfile? = { _ in nil }) -> [SessionFact] {
        let finished = data.sessions.filter { $0.completedAt != nil && !$0.performedSets.isEmpty }
        return WorkoutHistory.filtered(finished, by: filter).reversed().map { session in
            let results = Dictionary(grouping: session.performedSets, by: \.plannedExerciseID)
            var sets: [SetFact] = []
            for row in session.plan.exercises where WorkoutAnalytics.matches(row, filter: filter) {
                let exercise = row.variant.exercise
                let profile = exercise.profile ?? lookup(exercise.id)
                let primary = Set(profile?.primary ?? [])
                let secondary = Set(profile?.secondary ?? []).subtracting(primary)
                for set in results[row.id] ?? [] where WorkoutAnalytics.loggedPurpose(set, row: row, session: session) == .working {
                    sets.append(SetFact(exerciseID: exercise.id, name: exercise.name, primary: primary, secondary: secondary,
                        group: MovementGroup(profile?.pattern), main: (profile?.pattern).map(mainPatterns.contains) ?? false,
                        reps: reps(set), allReps: WorkoutHistory.totalReps(set.repetitions), rir: reserve(set),
                        volume: row.isStation ? nil : WorkoutHistory.volume(set, exercise: row),
                        estimate: WorkoutAnalytics.estimatedMax(set, row: row, purpose: .working)))
                }
            }
            let end = session.completedAt ?? session.startedAt
            let minutes = session.manualDurationKnown == false ? nil : session.workoutTimes(at: end, clock: session.workoutLog?.clock).active / 60
            return SessionFact(id: session.id, date: session.localDate, name: session.plan.name, minutes: minutes, sets: sets,
                volume: sets.reduce(0) { $0 + ($1.volume ?? 0) })
        }
    }

    private static func reps(_ set: PerformedSet) -> Int? {
        switch set.repetitions {
        case .total(let count), .perSide(let count): count
        case .separateSides(let left, let right): max(left, right)
        case nil: nil
        }
    }

    private static func reserve(_ set: PerformedSet) -> Double? {
        if set.effortOutcome == .failure { return 0 }
        return set.actualRIR.map(Double.init) ?? set.actualRPE.map { 10 - $0 }
    }

    static func weekly(_ facts: [SessionFact], count: Int, today: WorkoutDate, settings: ScheduleSettings?) -> [WeekFact] {
        let last = weekStart(today, settings: settings)
        var weeks = (0..<max(1, count)).map { WeekFact(start: last.offset(($0 - max(1, count) + 1) * 7)) }
        for session in facts where session.date >= weeks[0].start {
            let index = weeks[0].start.distance(to: session.date) / 7
            guard weeks.indices.contains(index) else { continue }
            weeks[index].workouts += 1
            weeks[index].sets += session.sets.count
            weeks[index].volume += session.volume
        }
        return weeks
    }

    /// The average weigh-in of each of the latest weeks, nil where there was none.
    static func weeklyBodyweight(_ entries: [BodyweightEntry], count: Int, today: WorkoutDate, settings: ScheduleSettings?) -> [(start: WorkoutDate, average: Double?)] {
        let weeks = Dictionary(grouping: entries.filter { $0.localDate <= today }) { weekStart($0.localDate, settings: settings) }
        let last = weekStart(today, settings: settings)
        return (0..<max(1, count)).map { index in
            let start = last.offset((index - max(1, count) + 1) * 7)
            return (start, weeks[start].map { $0.reduce(0) { $0 + $1.mass.kilograms } / Double($0.count) })
        }
    }

    /// Days in a run of workouts. A run survives the longest gap a fixed weekly routine at the goal can have:
    /// three workouts a week may leave five days from one to the next.
    static func streak(_ facts: [SessionFact], goal: Int, today: WorkoutDate, settings: ScheduleSettings?) -> TrainingStreak {
        var result = TrainingStreak(thisWeek: weekly(facts, count: 1, today: today, settings: settings)[0].workouts, goal: goal)
        let days = Set(facts.map(\.date)).filter { $0 <= today }.sorted()
        guard var start = days.first, var last = days.first else { return result }
        let gap = max(1, 8 - goal)
        for day in days {
            if last.distance(to: day) > gap { start = day }
            last = day
            result.longest = max(result.longest, start.distance(to: day) + 1)
        }
        if last.distance(to: today) <= gap {
            result.current = start.distance(to: today) + 1
            result.longest = max(result.longest, result.current)
            result.due = last.offset(gap)
        }
        return result
    }

    /// The month's days in order, after a nil for each weekday before the 1st. Chunks of seven are its weeks.
    static func monthGrid(_ day: WorkoutDate, start: TrainingWeekday = .monday) -> [WorkoutDate?] {
        let month = day.key.prefix(7)
        guard let first = WorkoutDate(month + "-01") else { return [] }
        return Array(repeating: nil, count: (first.weekday.rawValue - start.rawValue + 7) % 7)
            + (0..<31).map { first.offset($0) }.filter { $0.key.hasPrefix(month) }
    }

    static func activity(_ facts: [SessionFact], today: WorkoutDate, settings: ScheduleSettings?, weeks: Int = 53) -> [ActivityDay] {
        let first = weekStart(today, settings: settings).offset((1 - weeks) * 7)
        let counts = Dictionary(facts.map { ($0.date, $0.sets.count) }, uniquingKeysWith: +)
        return (0..<weeks * 7).map { index in
            let date = first.offset(index)
            return ActivityDay(date: date, sets: counts[date] ?? 0, trained: counts[date] != nil, future: date > today)
        }
    }

    static func muscles(_ facts: [SessionFact]) -> [MuscleSetCount] {
        var result: [MuscleGroup: MuscleSetCount] = [:]
        for set in facts.flatMap(\.sets) {
            for muscle in set.primary { result[muscle, default: MuscleSetCount(muscle: muscle)].direct += 1 }
            for muscle in set.secondary { result[muscle, default: MuscleSetCount(muscle: muscle)].indirect += 1 }
        }
        return result.values.sorted { ($1.direct, $1.indirect, $0.muscle.label) < ($0.direct, $0.indirect, $1.muscle.label) }
    }

    static func movement(_ facts: [SessionFact]) -> [MovementGroup: Int] {
        facts.flatMap(\.sets).reduce(into: [:]) { $0[$1.group, default: 0] += 1 }
    }

    static func repBands(_ facts: [SessionFact]) -> [StatBand] {
        let values = facts.flatMap(\.sets).compactMap(\.reps)
        let bands: [(String, ClosedRange<Int>)] = [("1–3", 1...3), ("4–6", 4...6), ("7–9", 7...9), ("10–12", 10...12), ("13–15", 13...15), ("16+", 16...Int.max)]
        return bands.map { band in StatBand(label: band.0, count: values.filter(band.1.contains).count) }
    }

    static func effortBands(_ facts: [SessionFact]) -> [StatBand] {
        let values = facts.flatMap(\.sets).compactMap(\.rir).map { min(4, max(0, Int($0))) }
        return (0...4).map { band in StatBand(label: band == 4 ? "4+" : "\(band)", count: values.filter { $0 == band }.count) }
    }

    static func weekdays(_ facts: [SessionFact], start: TrainingWeekday = .monday) -> [(weekday: TrainingWeekday, count: Int)] {
        let counts = facts.reduce(into: [TrainingWeekday: Int]()) { $0[$1.date.weekday, default: 0] += 1 }
        return (0..<7).compactMap { TrainingWeekday(rawValue: (start.rawValue - 1 + $0) % 7 + 1) }.map { ($0, counts[$0] ?? 0) }
    }

    private static func series(_ data: TrainingRecords, filter: HistoryFilter) -> [ExerciseAnalytics] {
        WorkoutAnalytics.exercises(data, filter: filter, purpose: .working, settings: data.analyticsSettings ?? AnalyticsSettings())
    }

    /// Best values by exercise setup. The first observation is a baseline, not a record. Newest first.
    static func recordTimeline(_ data: TrainingRecords, filter: HistoryFilter = HistoryFilter()) -> [PersonalRecord] {
        var records: [PersonalRecord] = []
        for lift in series(data, filter: filter) {
            if case .assistance = lift.row.variant.measurement { continue }
            let order: [AnalyticsMetric] = [.estimate, .load, .duration, .distance, .reps]
            guard let metric = order.first(where: { metric in lift.points.contains { $0.values[metric] != nil } }) else { continue }
            var best: Double?
            for point in lift.points {
                guard let value = point.values[metric] else { continue }
                if let best, value > best + 1e-6 {
                    records.append(PersonalRecord(date: point.date, exerciseID: lift.row.variant.exercise.id, name: lift.row.variant.exercise.name,
                        equipment: lift.row.historyEquipmentName, metric: metric, value: value, previous: best))
                }
                best = max(best ?? value, value)
            }
        }
        return records.sorted { $0.date == $1.date ? $0.name < $1.name : $0.date > $1.date }
    }

    /// Estimated 1RM by exercise, best of each day, most-logged lift first.
    static func strength(_ data: TrainingRecords, filter: HistoryFilter = HistoryFilter()) -> [LiftSeries] {
        var names: [UUID: String] = [:]
        var daily: [UUID: [WorkoutDate: Double]] = [:]
        for lift in series(data, filter: filter) {
            let exercise = lift.row.variant.exercise
            for point in lift.points {
                guard let value = point.values[.estimate] else { continue }
                names[exercise.id] = exercise.name
                daily[exercise.id, default: [:]][point.date] = max(daily[exercise.id]?[point.date] ?? value, value)
            }
        }
        return daily.map { id, values in
            LiftSeries(id: id, name: names[id] ?? "", points: values.map { DatedValue(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date })
        }.sorted { $0.points.count == $1.points.count ? $0.name < $1.name : $0.points.count > $1.points.count }
    }

    /// Direct sets a week by body area. A set counts once per area even when it lists two muscles there.
    static func areaBalance(_ facts: [SessionFact], weeks: Double) -> [AreaBalance] {
        let sets = facts.flatMap(\.sets)
        return areas.map { label, muscles in
            AreaBalance(label: label, value: Double(sets.filter { !$0.primary.isDisjoint(with: muscles) }.count) / max(1, weeks))
        }
    }

    /// Direct sets by body area this week, beside the average of up to four full weeks before it. The average is nil in a first week.
    static func areaPace(_ facts: [SessionFact], today: WorkoutDate, settings: ScheduleSettings?) -> [(label: String, now: Double, average: Double?)] {
        guard let first = facts.first else { return [] }
        let start = weekStart(today, settings: settings)
        let weeks = min(4, weekStart(first.date, settings: settings).distance(to: start) / 7), before = start.offset(-28)
        let now = areaBalance(facts.filter { $0.date >= start && $0.date <= today }, weeks: 1)
        let usual = areaBalance(facts.filter { $0.date >= before && $0.date < start }, weeks: Double(weeks))
        return zip(now, usual).map { ($0.label, $0.value, weeks > 0 ? $1.value : nil) }
    }

    /// Weekly sets per muscle, secondary work at half weight, for the body replay.
    static func muscleWeeks(_ facts: [SessionFact], count: Int, today: WorkoutDate, settings: ScheduleSettings?) -> [MuscleWeek] {
        var weeks = weekly([], count: count, today: today, settings: settings).map { MuscleWeek(start: $0.start) }
        for session in facts where session.date >= weeks[0].start {
            let index = weeks[0].start.distance(to: session.date) / 7
            guard weeks.indices.contains(index) else { continue }
            for set in session.sets {
                for muscle in set.primary { weeks[index].sets[muscle, default: 0] += 1 }
                for muscle in set.secondary { weeks[index].sets[muscle, default: 0] += 0.5 }
            }
        }
        return weeks
    }

    /// Load and rep pairs for one exercise setup, with how often each happened.
    static func setPairs(_ data: TrainingRecords, key: HistoryVariantKey, from: WorkoutDate? = nil) -> [SetPair] {
        var pairs: [String: SetPair] = [:]
        for session in data.sessions where session.completedAt != nil && (from.map { session.localDate >= $0 } ?? true) {
            for row in session.plan.exercises where row.comparableKey(in: session.id) == key {
                for set in session.performedSets where set.plannedExerciseID == row.id
                    && WorkoutAnalytics.loggedPurpose(set, row: row, session: session) == .working {
                    guard let load = WorkoutHistory.externalLoad(set.amount), let count = reps(set), count > 0 else { continue }
                    let rounded = (load * 100).rounded() / 100
                    var pair = pairs["\(rounded)x\(count)"] ?? SetPair(load: rounded, reps: count, count: 0, last: session.localDate)
                    pair.count += 1
                    pair.last = max(pair.last, session.localDate)
                    pairs[pair.id] = pair
                }
            }
        }
        return pairs.values.sorted { ($0.load, $0.reps) < ($1.load, $1.reps) }
    }

    private static func top(_ sets: [PerformedSet]) -> PerformedSet? {
        sets.max { left, right in
            let a = WorkoutHistory.externalLoad(left.amount) ?? 0, b = WorkoutHistory.externalLoad(right.amount) ?? 0
            return abs(a - b) < 1e-6 ? (reps(left) ?? 0) < (reps(right) ?? 0) : a < b
        }
    }

    /// The heaviest working set of each lift beside the same lift last time.
    static func liftChanges(_ session: WorkoutSession, in sessions: [WorkoutSession]) -> [LiftChange] {
        func working(_ item: WorkoutSession, _ row: PlannedExercise) -> [PerformedSet] {
            item.performedSets.filter { $0.plannedExerciseID == row.id && WorkoutAnalytics.loggedPurpose($0, row: row, session: item) == .working }
        }
        let older = sessions.filter { $0.completedAt != nil && $0.id != session.id && $0.startedAt < session.startedAt }.sorted { $0.startedAt > $1.startedAt }
        return session.plan.exercises.compactMap { row in
            guard let best = top(working(session, row)) else { return nil }
            let key = row.comparableKey(in: session.id)
            for item in older {
                for match in item.plan.exercises where match.comparableKey(in: item.id) == key {
                    if let previous = top(working(item, match)) {
                        return LiftChange(row: row, best: best, previous: previous, previousDate: item.localDate)
                    }
                }
            }
            return LiftChange(row: row, best: best, previous: nil, previousDate: nil)
        }
    }

    /// Straight-line trend over the latest 90 days. It stays silent when evidence is short, flat, or moving away.
    static func projectDate(_ points: [DatedValue], target: Double, today: WorkoutDate) -> WorkoutDate? {
        let recent = points.filter { $0.date <= today && $0.date.distance(to: today) <= 90 }
        guard recent.count >= 4, let first = recent.first, let last = recent.last, first.date.distance(to: last.date) >= 21 else { return nil }
        let xs = recent.map { Double(today.distance(to: $0.date)) }
        let mx = xs.reduce(0, +) / Double(xs.count), my = recent.reduce(0) { $0 + $1.value } / Double(recent.count)
        var covariance = 0.0, variance = 0.0
        for (x, point) in zip(xs, recent) {
            covariance += (x - mx) * (point.value - my)
            variance += (x - mx) * (x - mx)
        }
        let slope = covariance / variance
        let days = (target - (my - slope * mx)) / slope
        return days.isFinite && days > 0 && days <= 365 ? today.offset(Int(days.rounded(.up))) : nil
    }

    static func progress(_ goal: TrainingGoal, summary: TrainingSummary, today: WorkoutDate) -> GoalProgress {
        if goal.kind == .weekly {
            let done = Double(summary.streak.thisWeek)
            return GoalProgress(current: done, fraction: min(1, done / goal.target), done: done >= goal.target)
        }
        let points = goal.kind == .strength ? summary.lifts.first { $0.id == goal.exerciseID }?.points ?? [] : summary.weights
        guard let first = points.first, let last = points.last else { return GoalProgress() }
        let current = goal.kind == .strength ? points.map(\.value).max() ?? last.value : last.value
        let start = goal.start ?? first.value
        let done = goal.target >= start ? current >= goal.target - 1e-6 : current <= goal.target + 1e-6
        let span = goal.target - start
        return GoalProgress(current: current, start: start, fraction: done ? 1 : span == 0 ? 0 : max(0, min(1, (current - start) / span)),
            done: done, projected: done ? nil : projectDate(points, target: goal.target, today: today))
    }
}

/// A smooth line of best fit through uneven readings (LOESS: nearby readings count most).
enum TrendLine {
    struct Point: Equatable { let x: Double; let y: Double }

    /// Needs four readings at three different times. Fewer would only trace the readings themselves.
    /// The line stops at zero, like the counts and weights it follows, unless the readings are `signed`, such as a change in percent.
    static func fit(_ readings: [Point], samples: Int = 32, signed: Bool = false) -> [Point] {
        let points = readings.filter { $0.x.isFinite && $0.y.isFinite }.sorted { $0.x < $1.x }
        guard points.count >= 4, Set(points.map(\.x)).count >= 3, let first = points.first?.x, let last = points.last?.x, samples > 1 else { return [] }
        let floor = signed || points.contains { $0.y < 0 } ? -Double.infinity : 0
        let near = max(4, Int((Double(points.count) * 0.7).rounded(.up)))
        return (0..<samples).map { index in
            let x = first + (last - first) * Double(index) / Double(samples - 1)
            let distances = points.map { abs($0.x - x) }
            // A little past the furthest neighbour, so it still counts for something.
            let reach = max(distances.sorted()[near - 1] * 1.1, (last - first) * 1e-6)
            var total = 0.0, sumX = 0.0, sumY = 0.0
            let weights = distances.map { distance -> Double in
                let share = min(1, distance / reach), cube = 1 - share * share * share
                return cube * cube * cube
            }
            for (point, weight) in zip(points, weights) { total += weight; sumX += weight * point.x; sumY += weight * point.y }
            let meanX = sumX / total, meanY = sumY / total
            var spread = 0.0, together = 0.0
            for (point, weight) in zip(points, weights) {
                spread += weight * (point.x - meanX) * (point.x - meanX)
                together += weight * (point.x - meanX) * (point.y - meanY)
            }
            let slope = spread > (last - first) * (last - first) * 1e-9 ? together / spread : 0
            return Point(x: x, y: max(floor, meanY + slope * (x - meanX)))
        }
    }

    /// Which way a fitted line runs from end to end. Under 2% counts as level.
    static func direction(_ line: [Point]) -> StatChange.Direction? {
        guard let first = line.first?.y, let last = line.last?.y else { return nil }
        return abs(last - first) <= max(abs(first), abs(last)) * 0.02 ? .same : last > first ? .up : .down
    }
}

/// What the latest reading is measured against.
enum ProgressSpan: String, CaseIterable, Identifiable {
    case workout = "Last workout", week = "Week ago", month = "Month ago", year = "Year ago"
    var id: Self { self }

    /// The day to look back to, and how many days before it a reading may still stand in for it.
    func target(from day: WorkoutDate) -> (day: WorkoutDate, grace: Int) {
        switch self {
        case .workout: (day.offset(-1), .max)
        case .week: (day.offset(-7), 6)
        case .month: (day.earlier(.month), 14)
        case .year: (day.earlier(.year), 45)
        }
    }

    /// The reading for this span, from readings in date order. Nil when nothing was logged near enough to that day.
    func baseline(in points: [DatedValue]) -> DatedValue? {
        guard let latest = points.last else { return nil }
        let target = target(from: latest.date)
        guard let found = points.last(where: { $0.date <= target.day }), found.date.distance(to: target.day) <= target.grace else { return nil }
        return found
    }
}

private extension WorkoutDate {
    func earlier(_ unit: Calendar.Component) -> WorkoutDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(byAdding: unit, value: -1, to: calendarDate).map { WorkoutDate($0, timeZone: .gmt) } ?? self
    }
}

extension TrainingStats {
    /// The load, time or distance when it moved, otherwise the reps. Nil when the two sets cannot be compared.
    static func setChange(_ now: PerformedSet, since before: PerformedSet) -> SetChange? {
        let amount: SetChange?
        switch (now.amount, before.amount) {
        case (.weight(let a), .weight(let b)): amount = SetChange(measure: .weight, now: a.kilograms, before: b.kilograms)
        case (.addedLoad(let a), .addedLoad(let b)): amount = SetChange(measure: .added, now: a.kilograms, before: b.kilograms)
        case (.assistance(let a), .assistance(let b)): amount = SetChange(measure: .assistance, now: a.kilograms, before: b.kilograms)
        case (.durationSeconds(let a), .durationSeconds(let b)): amount = SetChange(measure: .duration, now: a, before: b)
        case (.distanceMeters(let a), .distanceMeters(let b)): amount = SetChange(measure: .distance, now: a, before: b)
        case (.machineSetting(let a), .machineSetting(let b)) where a == b: amount = nil
        case (nil, nil): amount = nil
        default: return nil
        }
        // A hundredth of a kilogram is conversion noise, not progress.
        if let amount, abs(amount.now - amount.before) > 0.01 { return amount }
        if let a = reps(now), let b = reps(before) { return SetChange(measure: .reps, now: Double(a), before: Double(b)) }
        return amount
    }
}

extension BodyweightTrend {
    /// The 7-day averages, so one heavy morning never reads as a change.
    static func averages(_ points: [BodyweightTrendPoint]) -> [DatedValue] {
        points.compactMap { point in point.smoothedKilograms.map { DatedValue(date: point.entry.localDate, value: $0) } }
    }
}

/// How far back Overview looks. The raw values are the ones saved before there was an "All".
enum StatRange: Int, CaseIterable, Identifiable {
    case month = 4, quarter = 12, half = 26, year = 52, all = 0
    var id: Self { self }
    var title: String {
        switch self { case .month: "1M"; case .quarter: "3M"; case .half: "6M"; case .year: "1Y"; case .all: "All" }
    }
    /// Full weeks or months before the current one. Nil goes back to the first workout.
    fileprivate var weeks: Int? { switch self { case .month: 4; case .quarter: 13; case .half: 26; case .year: 52; case .all: nil } }
    fileprivate var months: Int? { self == .year ? 12 : nil }
}

enum StatMetric: String, CaseIterable, Identifiable {
    case frequency, strength, records, duration, sets, reps, volume, sessionVolume, setsPerWorkout, repsPerSet, reserve, density
    var id: Self { self }
    /// Adds up over time, so it is charted and headed by its total.
    var isTotal: Bool { [.sets, .reps, .volume, .records].contains(self) }
    var needsTime: Bool { self == .duration || self == .density }
}

/// Running sums for a stretch of training. Volume is in kilograms.
struct StatTally {
    var weeks = 0.0
    var workouts = 0.0, sets = 0.0, records = 0.0
    /// Reps over both sides, and over one side for reps per set.
    var reps = 0.0, sideReps = 0.0, countedSets = 0.0
    var volume = 0.0, loadedWorkouts = 0.0
    var minutes = 0.0, timedWorkouts = 0.0, timedSets = 0.0
    var reserve = 0.0, ratedSets = 0.0

    mutating func add(_ fact: SessionFact) {
        workouts += 1
        sets += Double(fact.sets.count)
        for set in fact.sets {
            reps += set.allReps ?? 0
            if let count = set.reps { sideReps += Double(count); countedSets += 1 }
            if let rir = set.rir { reserve += rir; ratedSets += 1 }
        }
        if fact.volume > 0 { volume += fact.volume; loadedWorkouts += 1 }
        if let time = fact.minutes, time > 0 { minutes += time; timedWorkouts += 1; timedSets += Double(fact.sets.count) }
    }

    static func + (a: Self, b: Self) -> Self {
        var sum = a
        for path in [\Self.weeks, \.workouts, \.sets, \.records, \.reps, \.sideReps, \.countedSets, \.volume, \.loadedWorkouts,
                     \.minutes, \.timedWorkouts, \.timedSets, \.reserve, \.ratedSets] { sum[keyPath: path] += b[keyPath: path] }
        return sum
    }

    /// Totals become a weekly average, records a monthly one. Nil when nothing in the stretch can answer.
    func average(_ metric: StatMetric) -> Double? {
        func share(_ value: Double, _ count: Double) -> Double? { count > 0 ? value / count : nil }
        switch metric {
        case .frequency: return share(workouts, weeks)
        case .sets: return share(sets, weeks)
        case .reps: return share(reps, weeks)
        case .volume: return share(volume, weeks)
        case .records: return weeks > 0 ? records / max(1, weeks * 7 / 30.4375) : nil
        case .duration: return share(minutes, timedWorkouts)
        case .density: return share(timedSets * 60, minutes)
        case .sessionVolume: return share(volume, loadedWorkouts)
        case .setsPerWorkout: return share(sets, workouts)
        case .repsPerSet: return share(sideReps, countedSets)
        // A few rated sets say little about the rest.
        case .reserve: return ratedSets * 2 >= sets ? share(reserve, ratedSets) : nil
        case .strength: return nil
        }
    }

    func total(_ metric: StatMetric) -> Double? {
        switch metric { case .sets: sets; case .reps: reps; case .volume: volume; case .records: records; default: nil }
    }
}

struct StatPoint: Equatable {
    /// Position on the time axis: one step per week or month.
    let index: Int
    let date: WorkoutDate
    let value: Double
    /// The week or month still under way.
    let running: Bool
}

struct StatReading {
    let metric: StatMetric
    let points: [StatPoint]
    let fit: [TrendLine.Point]
    /// Position of the newest week or month, whether or not it has a point.
    let last: Int
    /// Everything in the range, for metrics that add up.
    let total: Double?
    /// Over full weeks or months only, unless there are none yet.
    let average: Double?
    /// True while the current week or month is all there is.
    let soFar: Bool
    let change: StatChange?
}

/// One range of training in weekly or monthly steps, beside the equal stretch before it.
struct StatReport {
    let monthly: Bool
    let start: WorkoutDate
    let end: WorkoutDate
    /// Workouts in the range, and the ones in its full weeks or months.
    let facts: [SessionFact]
    let settled: [SessionFact]
    let prior: [SessionFact]
    let weeks: Double
    let priorWeeks: Double
    let readings: [StatMetric: StatReading]

    /// `all` runs oldest first and ignores the dates in `from` and `to`, so a chart cut short still knows when training began.
    /// `trimmed` means an exercise or equipment filter removed sets, so workout time no longer matches them.
    init(_ all: [SessionFact], records: [PersonalRecord], range: StatRange, today: WorkoutDate, settings: ScheduleSettings?,
         from: WorkoutDate? = nil, to: WorkoutDate? = nil, trimmed: Bool = false) {
        let end = min(today, to ?? today)
        let known = all.filter { fact in fact.date <= end && (from.map { fact.date >= $0 } ?? true) }
        guard let first = all.first, !known.isEmpty else {
            monthly = false; start = end; self.end = end; facts = []; settled = []; prior = []; weeks = 0; priorWeeks = 0; readings = [:]
            return
        }
        // Dates become day numbers once, so nothing below parses text.
        func day(_ date: WorkoutDate) -> Int { Int((date.calendarDate.timeIntervalSinceReferenceDate / 86400).rounded()) }
        func month(_ date: WorkoutDate) -> Int {
            let parts = date.key.split(separator: "-").compactMap { Int($0) }
            return parts[0] * 12 + parts[1] - 1
        }
        let origin = max(first.date, from ?? first.date)
        let endDay = day(end), originWeek = day(TrainingStats.weekStart(origin, settings: settings))
        let monthly = (range == .year || range == .all) && endDay - day(origin) > 183
        let thisWeek = day(TrainingStats.weekStart(end, settings: settings)), thisMonth = month(end)
        // Slot 0 holds the last day of the range and earlier ones are negative.
        func slot(_ date: WorkoutDate) -> Int { monthly ? month(date) - thisMonth : Int((Double(day(date) - thisWeek) / 7).rounded(.down)) }
        func opening(_ slot: Int) -> WorkoutDate {
            guard monthly else { return WorkoutDate(Date(timeIntervalSinceReferenceDate: Double(thisWeek + slot * 7) * 86400), timeZone: .gmt) }
            let value = thisMonth + slot
            return WorkoutDate(String(format: "%04d-%02d-01", value / 12, value % 12 + 1)) ?? end
        }
        func length(_ slot: Int) -> Double {
            guard monthly else { return 1 }
            return max(1, Double(min(day(opening(slot + 1)) - 1, endDay) - max(day(opening(slot)), originWeek) + 1) / 7)
        }
        let closed = end < today && day(opening(1)) == endDay + 1
        let oldest = slot(origin), limit = (monthly ? range.months : range.weeks) ?? -oldest + 1
        let low = max(oldest, closed ? 1 - limit : -limit)
        // Half of the earlier stretch is enough to compare, because everything compared is a rate.
        let priorLow = max(oldest, low - limit), compares = (low - priorLow) * 2 >= limit && low > priorLow

        var tallies = (low...0).map { StatTally(weeks: length($0)) }
        var before = StatTally(weeks: compares ? (priorLow..<low).reduce(0) { $0 + length($1) } : 0)
        var facts: [SessionFact] = [], settled: [SessionFact] = [], prior: [SessionFact] = []
        var bests: [UUID: [Int: Double]] = [:], days: [UUID: Int] = [:], mains: Set<UUID> = []
        for fact in known {
            let place = slot(fact.date)
            if place < low {
                if compares, place >= priorLow { before.add(fact); prior.append(fact) }
                continue
            }
            let index = place - low
            tallies[index].add(fact)
            facts.append(fact)
            if closed || place < 0 { settled.append(fact) }
            var lifted: Set<UUID> = []
            for set in fact.sets {
                guard let estimate = set.estimate else { continue }
                bests[set.exerciseID, default: [:]][index] = max(bests[set.exerciseID]?[index] ?? 0, estimate)
                if set.main { mains.insert(set.exerciseID) }
                if lifted.insert(set.exerciseID).inserted { days[set.exerciseID, default: 0] += 1 }
            }
        }
        for record in records where record.date <= end && record.date >= origin {
            let place = slot(record.date)
            if place >= low { tallies[place - low].records += 1 } else if compares, place >= priorLow { before.records += 1 }
        }

        let done = closed ? tallies[...] : tallies.dropLast()
        let full = done.reduce(StatTally(), +), whole = tallies.reduce(StatTally(), +)
        let fresh = full.workouts == 0
        let dates = tallies.indices.map { opening($0 + low) }
        func isRunning(_ index: Int) -> Bool { !closed && index == tallies.count - 1 }
        func points(_ value: (Int) -> Double?) -> [StatPoint] {
            tallies.indices.compactMap { index in value(index).map { StatPoint(index: index, date: dates[index], value: $0, running: isRunning(index)) } }
        }
        let last = tallies.count - 1
        func fit(_ points: [StatPoint], signed: Bool = false) -> [TrendLine.Point] {
            TrendLine.fit(points.filter { !$0.running }.map { TrendLine.Point(x: Double($0.index), y: $0.value) }, signed: signed)
        }
        var readings: [StatMetric: StatReading] = [:]
        for metric in StatMetric.allCases where metric != .strength && !(trimmed && metric.needsTime) {
            switch metric {
            case .volume where whole.loadedWorkouts == 0, .reps where whole.countedSets == 0, .records where records.isEmpty: continue
            default: break
            }
            let marks = points { metric.isTotal ? tallies[$0].total(metric) : tallies[$0].average(metric) }
            guard !marks.isEmpty, let average = fresh ? whole.average(metric) : full.average(metric) ?? marks.last?.value else { continue }
            let change = fresh || before.workouts == 0 ? nil : full.average(metric).flatMap { now in before.average(metric).map { StatChange(now: now, before: $0) } }
            readings[metric] = StatReading(metric: metric, points: marks, fit: fit(marks), last: last, total: whole.total(metric), average: average, soFar: fresh, change: change)
        }
        let index = points(Self.strength(bests, days: days, mains: mains, count: tallies.count))
        let steady = index.filter { !$0.running }
        if index.count > 1, let latest = (steady.count > 1 ? steady : index).last?.value {
            readings[.strength] = StatReading(metric: .strength, points: index, fit: fit(index, signed: true), last: last, total: nil, average: latest,
                soFar: steady.count < 2, change: StatChange(now: 100 + latest, before: 100))
        }
        self.monthly = monthly; self.start = dates[0]; self.end = end
        self.facts = facts; self.settled = fresh ? facts : settled; self.prior = prior
        self.weeks = fresh ? whole.weeks : full.weeks; self.priorWeeks = before.weeks; self.readings = readings
    }

    /// Median change in estimated 1RM, in percent, over the five most-trained main lifts, each against its own first step in the range.
    /// A lift skipped for a step keeps its last value, so the mix of lifts doesn't move the line.
    private static func strength(_ bests: [UUID: [Int: Double]], days: [UUID: Int], mains: Set<UUID>, count: Int) -> (Int) -> Double? {
        let repeated = bests.filter { $0.value.count > 1 }, main = repeated.filter { mains.contains($0.key) }
        let lifts = main.isEmpty ? repeated : main
        // A lift picked up late would enter at zero and drag the figure down.
        let early = lifts.filter { ($0.value.keys.min() ?? 0) * 2 <= count }
        let chosen = (early.isEmpty ? lifts : early).sorted {
            (days[$0.key] ?? 0, $1.key.uuidString) > (days[$1.key] ?? 0, $0.key.uuidString)
        }.prefix(5).map(\.value)
        var values = [Double?](repeating: nil, count: count)
        var baselines = [Double?](repeating: nil, count: chosen.count), latest = baselines
        for step in 0..<count {
            var trained = false
            for (place, lift) in chosen.enumerated() {
                guard let best = lift[step] else { continue }
                trained = true
                baselines[place] = baselines[place] ?? best
                latest[place] = best
            }
            let changes = zip(latest, baselines).compactMap { now, base in now.flatMap { now in base.map { 100 * (now / $0 - 1) } } }.sorted()
            if trained { values[step] = (changes[(changes.count - 1) / 2] + changes[changes.count / 2]) / 2 }
        }
        return { values[$0] }
    }
}
