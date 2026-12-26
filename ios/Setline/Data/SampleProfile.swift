import Foundation

/// A made-up lifter for browsing the app. It lives in its own folder and never touches personal records.
enum SampleProfile {
    private typealias Lift = (name: String, sets: Int, low: Int, high: Int, load: Double, gain: Double, rest: Int)
    private static let plans: [(String, [Lift])] = [
        ("Upper A", [("Barbell Bench Press", 4, 5, 6, 77.5, 0.95, 180), ("Barbell Row", 4, 6, 8, 65, 0.7, 150), ("Barbell Overhead Press", 3, 6, 8, 42.5, 0.4, 150),
            ("Cable Lat Pulldown", 3, 8, 10, 55, 0.5, 120), ("Cable Triceps Pushdown", 3, 10, 12, 22.5, 0.25, 90)]),
        ("Lower A", [("Barbell Back Squat", 4, 5, 6, 100, 1.35, 180), ("Barbell Romanian Deadlift", 3, 6, 8, 85, 1.0, 150), ("Seated Leg Curl", 3, 10, 12, 40, 0.4, 90),
            ("Standing Calf Raise", 3, 12, 15, 50, 0.5, 90)]),
        ("Upper B", [("Barbell Overhead Press", 4, 4, 6, 45, 0.4, 180), ("One-Arm Dumbbell Row", 3, 8, 10, 28, 0.3, 120), ("Dumbbell Bench Press", 3, 8, 10, 26, 0.3, 120),
            ("Cable Lat Pulldown", 3, 10, 12, 50, 0.5, 90)]),
        ("Lower B", [("Barbell Romanian Deadlift", 4, 5, 7, 92.5, 1.0, 180), ("Barbell Back Squat", 3, 8, 10, 85, 1.1, 150), ("Seated Leg Curl", 3, 12, 15, 35, 0.4, 90),
            ("Standing Calf Raise", 3, 10, 12, 55, 0.5, 90)])
    ]
    private static let weeks = 26
    private static let offsets = [0, 1, 3, 5]
    private static let missed: Set<String> = ["5:2", "5:3", "11:1", "11:3", "16:2", "16:3"]

    static func records(catalog: [Exercise], now: Date = Date(), unit: WeightUnit = .kg, timeZone: TimeZone = .current) throws -> TrainingRecords {
        // Plates come in round numbers of the unit on screen.
        let step = unit == .lb ? 5 * WeightUnit.lb.kilogramsPerUnit : 2.5
        let today = WorkoutDate(now, timeZone: timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var seed = 7
        func random() -> Double { seed = seed * 16807 % 2_147_483_647; return Double(seed) / 2_147_483_647 }
        func mass(_ load: Double) -> Mass? { Mass(max(step, (load / step).rounded() * step)) }
        let names = Dictionary(catalog.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var data = TrainingRecords()
        var versions: [RoutineVersion] = []
        var lifts: [[Lift]] = []
        var stations: [String: Equipment] = [:]
        for (name, plan) in plans {
            let known = plan.filter { names[$0.name] != nil }
            let rows = known.compactMap { lift -> PlannedExercise? in
                guard let exercise = names[lift.name] else { return nil }
                let kind = exercise.profile?.equipmentKind
                var gear: Equipment?
                if let kind, [.machine, .cable, .dumbbell].contains(kind) {
                    let label = kind == .dumbbell ? "Dumbbells" : "Station " + (lift.name.split(separator: " ").last.map(String.init) ?? "")
                    gear = stations[label] ?? Equipment(name: label, kind: kind, createdAt: now)
                    stations[label] = gear
                }
                let counting: RepCounting = lift.name.hasPrefix("One-Arm") ? .perSide : .total
                return PlannedExercise(variant: ExerciseVariant(exercise: exercise, equipment: gear,
                        measurement: .weightReps(basis: kind == .dumbbell ? .perDumbbell : .total, reps: counting)),
                    prescription: SetPrescription(sets: lift.sets, reps: RepRange(minimum: lift.low, maximum: lift.high),
                        target: mass(lift.load + lift.gain * Double(weeks)).map(SetAmount.weight), repsInReserve: 2, restSeconds: lift.rest))
            }
            guard !rows.isEmpty else { continue }
            let version = RoutineVersion(routineID: UUID(), revision: 1, createdAt: now, name: name, exercises: rows)
            data.routines.append(RoutineRecord(id: version.routineID, createdAt: now, currentVersionID: version.id))
            data.routineVersions.append(version)
            versions.append(version)
            lifts.append(known)
        }
        guard versions.count == plans.count else { throw TrainingDataError.unknownRecord("The exercise catalog is unavailable.") }
        data.equipment = stations.values.sorted { $0.name < $1.name }
        for week in stride(from: weeks, through: 1, by: -1) {
            for (slot, offset) in offsets.enumerated() where !missed.contains("\(week):\(slot)") {
                let day = today.offset(offset - week * 7)
                let version = versions[slot]
                let parts = day.key.split(separator: "-").compactMap { Int($0) }
                let clock = slot % 2 == 1 ? (17, 30) : (7, 15)
                guard let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: clock.0, minute: clock.1)) else { continue }
                let end = start.addingTimeInterval((50 + random() * 22).rounded() * 60)
                var scheduleID: UUID?
                if week <= 2 {
                    let entry = ScheduledWorkout(localDate: day, routineVersionID: version.id, createdAt: now)
                    data.schedule.append(entry)
                    scheduleID = entry.id
                }
                var session = WorkoutSession(localDate: day, timeZoneIdentifier: timeZone.identifier, startedAt: start, scheduleID: scheduleID,
                    routineSnapshot: version, completedAt: end, manualDurationKnown: true)
                for (lift, row) in zip(lifts[slot], version.exercises) {
                    let load = lift.load + lift.gain * Double(weeks - week) * (0.9 + random() * 0.2)
                    for position in 0..<lift.sets {
                        let reps = max(lift.low, Int((Double(lift.high) - Double(position) * 0.5 - random() * 1.4).rounded()))
                        let reserve = max(0, min(4, Int((2.8 - Double(position) * 0.6 + random()).rounded())))
                        session.performedSets.append(PerformedSet(plannedExerciseID: row.id, order: position + 1,
                            repetitions: row.variant.measurement.repCounting == .perSide ? .perSide(reps) : .total(reps),
                            amount: mass(load).map(SetAmount.weight), recordedAt: end, purpose: .working, actualRIR: reserve))
                    }
                }
                let log = try WorkoutLog(session: session)
                session.workoutLog = log
                session.rememberScoreSlots(from: log)
                data.sessions.append(session)
            }
        }
        data.weekdayRules = zip(offsets, versions).map { WeekdayAssignment(weekday: today.offset($0).weekday, versionID: $1.id, start: today) }
        data.programBlocks = [ProgramBlock(name: "Strength block", firstDay: today.offset(-14), lastDay: today.offset(27), createdAt: now,
            weeks: [0: ProgramWeek(), 3: ProgramWeek(kind: .progression), 5: ProgramWeek(kind: .deload, notes: "Keep load, halve the sets.")])]
        data.readiness = [ReadinessCheckIn(localDate: today, energy: 4, soreness: 2, recordedAt: now, sleepQuality: 4, motivation: 5)]
        data.goals = [TrainingGoal(kind: .weekly, target: 4)]
            + [("Barbell Back Squat", 175.0, 116.0), ("Barbell Bench Press", 130, 92)].compactMap { name, target, start in
                names[name].map { TrainingGoal(kind: .strength, target: target, start: start, exerciseID: $0.id, name: name) }
            } + [TrainingGoal(kind: .bodyweight, target: 84, start: 79.6)]
        for back in stride(from: 120, through: 0, by: -2) {
            let kilograms = ((82.4 - Double(back) * 0.023 + (random() - 0.5) * 0.9) * 10).rounded() / 10
            if let mass = Mass(kilograms) { data.bodyweightEntries.append(BodyweightEntry(localDate: today.offset(-back), createdAt: now, updatedAt: now, mass: mass)) }
        }
        return data
    }
}
