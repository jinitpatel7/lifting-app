import Foundation

/// A ready-made set of workouts. Adding one makes ordinary routines, so everything in it can be edited or deleted.
struct StarterPlan: Identifiable, Equatable {
    struct Lift: Equatable {
        let name: String
        let sets: Int
        /// Reps, seconds or meters, depending on how the exercise is logged.
        let low: Int
        let high: Int
        let rest: Int

        init(_ name: String, _ sets: Int, _ low: Int, _ high: Int, rest: Int) { self.name = name; self.sets = sets; self.low = low; self.high = high; self.rest = rest }
    }

    struct Workout: Equatable, Identifiable {
        let name: String
        let lifts: [Lift]
        var id: String { name }
        init(_ name: String, _ lifts: [Lift]) { self.name = name; self.lifts = lifts }
    }

    enum Gear: String { case gym = "Full gym", machines = "Machines and cables", dumbbells = "Dumbbells and a bench", bodyweight = "Pull-up bar and a bench" }

    let id: String
    let name: String
    let gear: Gear
    let focus: Set<TrainerProfile.Focus>
    let levels: Set<TrainerProfile.Experience>
    let workouts: [Workout]
    var days: Int { workouts.count }

    /// Weekdays that leave rest between hard sessions.
    static func weekdays(for days: Int) -> [TrainingWeekday] {
        switch days {
        case ...1: [.monday]
        case 2: [.monday, .thursday]
        case 3: [.monday, .wednesday, .friday]
        case 4: [.monday, .tuesday, .thursday, .friday]
        case 5: [.monday, .tuesday, .wednesday, .friday, .saturday]
        default: Array([TrainingWeekday.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday].prefix(days))
        }
    }

    /// Every plan, closest first. Days per week count most, then the goal, then experience.
    static func ranked(days: Int, focus: TrainerProfile.Focus?, experience: TrainerProfile.Experience?) -> [Self] {
        func distance(_ plan: Self) -> Int {
            abs(plan.days - days) * 3 + (focus.map(plan.focus.contains) ?? true ? 0 : 2) + (experience.map(plan.levels.contains) ?? true ? 0 : 2)
        }
        return all.enumerated().sorted { (distance($0.element), $0.offset) < (distance($1.element), $1.offset) }.map(\.element)
    }

    static func ranked(for records: TrainingRecords) -> [Self] {
        ranked(days: records.weeklyGoal, focus: records.profile?.focus, experience: records.profile?.experience)
    }

    /// The plan's workouts as routines. A lift missing from the catalog fails the whole plan instead of leaving a gap.
    func versions(catalog: [Exercise], dumbbells: Equipment, at date: Date = Date()) throws -> [RoutineVersion] {
        let known = Dictionary(catalog.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        return try workouts.map { workout in
            let rows = try workout.lifts.map { lift -> PlannedExercise in
                guard let exercise = known[lift.name] else { throw TrainingDataError.unknownRecord("\(lift.name) is missing from the exercise library.") }
                let variant = exercise.usualVariant(equipment: [dumbbells])
                var target: SetAmount?
                switch variant.measurement {
                case .duration: target = .durationSeconds(Double(lift.low))
                case .distance: target = .distanceMeters(Double(lift.low))
                default: break
                }
                let reps = variant.measurement.repCounting == nil ? nil : RepRange(minimum: lift.low, maximum: lift.high)
                return PlannedExercise(variant: variant, prescription: SetPrescription(sets: lift.sets, reps: reps, target: target, restSeconds: lift.rest))
            }
            return RoutineVersion(routineID: UUID(), revision: 1, createdAt: date, name: workout.name, exercises: rows)
        }
    }

    static let all: [Self] = [
        Self(id: "full-body-3", name: "Full body", gear: .gym, focus: [.muscle, .fitness, .loseFat], levels: [.new, .building], workouts: [
            Workout("Full Body A", [Lift("Barbell Back Squat", 3, 6, 8, rest: 150), Lift("Barbell Bench Press", 3, 6, 8, rest: 150), Lift("Seated Cable Row", 3, 8, 12, rest: 120),
                Lift("Dumbbell Lateral Raise", 2, 12, 15, rest: 60), Lift("Plank", 3, 30, 30, rest: 60)]),
            Workout("Full Body B", [Lift("Barbell Romanian Deadlift", 3, 6, 8, rest: 150), Lift("Dumbbell Shoulder Press", 3, 8, 10, rest: 120), Lift("Cable Lat Pulldown", 3, 8, 12, rest: 120),
                Lift("Leg Press", 3, 10, 12, rest: 120), Lift("Cable Crunch", 3, 10, 15, rest: 60)]),
            Workout("Full Body C", [Lift("Leg Press", 3, 8, 10, rest: 150), Lift("Incline Dumbbell Bench Press", 3, 8, 10, rest: 120), Lift("One-Arm Dumbbell Row", 3, 8, 10, rest: 90),
                Lift("Seated Leg Curl", 3, 10, 15, rest: 90), Lift("Dumbbell Curl", 2, 10, 15, rest: 60), Lift("Cable Triceps Pushdown", 2, 10, 15, rest: 60)])]),
        Self(id: "full-body-2", name: "Full body", gear: .gym, focus: [.fitness, .loseFat, .muscle], levels: [.new, .building], workouts: [
            Workout("Full Body A", [Lift("Barbell Back Squat", 3, 6, 10, rest: 150), Lift("Barbell Bench Press", 3, 6, 10, rest: 150), Lift("Cable Lat Pulldown", 3, 8, 12, rest: 120),
                Lift("Seated Leg Curl", 3, 10, 15, rest: 90), Lift("Dumbbell Lateral Raise", 2, 12, 15, rest: 60), Lift("Plank", 3, 30, 30, rest: 60)]),
            Workout("Full Body B", [Lift("Barbell Romanian Deadlift", 3, 6, 10, rest: 150), Lift("Dumbbell Shoulder Press", 3, 8, 12, rest: 120), Lift("Seated Cable Row", 3, 8, 12, rest: 120),
                Lift("Leg Press", 3, 10, 15, rest: 120), Lift("Dumbbell Curl", 2, 10, 15, rest: 60), Lift("Cable Triceps Pushdown", 2, 10, 15, rest: 60)])]),
        Self(id: "machines-3", name: "Machine circuit", gear: .machines, focus: [.fitness, .loseFat], levels: [.new], workouts: [
            Workout("Machines A", [Lift("Leg Press", 3, 10, 12, rest: 90), Lift("Machine Chest Press", 3, 10, 12, rest: 90), Lift("Machine Row", 3, 10, 12, rest: 90),
                Lift("Machine Shoulder Press", 2, 10, 12, rest: 90), Lift("Machine Crunch", 2, 12, 15, rest: 60)]),
            Workout("Machines B", [Lift("Leg Extension", 3, 12, 15, rest: 60), Lift("Seated Leg Curl", 3, 12, 15, rest: 60), Lift("Machine Pulldown", 3, 10, 12, rest: 90),
                Lift("Machine Chest Fly", 3, 12, 15, rest: 60), Lift("Stationary Bike", 1, 600, 600, rest: 60)]),
            Workout("Machines C", [Lift("Hack Squat", 3, 10, 12, rest: 120), Lift("Incline Machine Press", 3, 10, 12, rest: 90), Lift("Seated Cable Row", 3, 10, 12, rest: 90),
                Lift("Machine Hip Thrust", 3, 10, 12, rest: 90), Lift("Seated Calf Raise", 2, 12, 15, rest: 60)])]),
        Self(id: "dumbbells-3", name: "Dumbbells at home", gear: .dumbbells, focus: [.muscle, .fitness, .loseFat], levels: [.new, .building], workouts: [
            Workout("Dumbbells A", [Lift("Dumbbell Goblet Squat", 3, 8, 12, rest: 120), Lift("Dumbbell Bench Press", 3, 8, 12, rest: 120), Lift("One-Arm Dumbbell Row", 3, 8, 12, rest: 90),
                Lift("Dumbbell Lateral Raise", 3, 12, 15, rest: 60), Lift("Plank", 3, 30, 30, rest: 60)]),
            Workout("Dumbbells B", [Lift("Dumbbell Romanian Deadlift", 3, 8, 12, rest: 120), Lift("Dumbbell Shoulder Press", 3, 8, 12, rest: 120), Lift("Chest-Supported Dumbbell Row", 3, 8, 12, rest: 90),
                Lift("Dumbbell Reverse Lunge", 3, 8, 12, rest: 90), Lift("Dumbbell Curl", 3, 10, 15, rest: 60)]),
            Workout("Dumbbells C", [Lift("Bulgarian Split Squat", 3, 8, 12, rest: 120), Lift("Incline Dumbbell Bench Press", 3, 8, 12, rest: 120), Lift("Dumbbell Row", 3, 8, 12, rest: 90),
                Lift("Dumbbell Hip Thrust", 3, 10, 15, rest: 90), Lift("Overhead Dumbbell Triceps Extension", 3, 10, 15, rest: 60)])]),
        Self(id: "bodyweight-3", name: "Bodyweight", gear: .bodyweight, focus: [.fitness, .loseFat], levels: [.new, .building], workouts: [
            Workout("Bodyweight A", [Lift("Push-Up", 3, 6, 15, rest: 90), Lift("Bodyweight Squat", 3, 12, 20, rest: 60), Lift("Inverted Row", 3, 6, 12, rest: 90),
                Lift("Glute Bridge", 3, 12, 20, rest: 60), Lift("Plank", 3, 30, 30, rest: 60)]),
            Workout("Bodyweight B", [Lift("Negative Pull-Up", 3, 3, 6, rest: 120), Lift("Bodyweight Lunge", 3, 8, 12, rest: 90), Lift("Pike Push-Up", 3, 5, 10, rest: 90),
                Lift("Single-Leg Calf Raise", 3, 10, 15, rest: 60), Lift("Dead Bug", 3, 8, 12, rest: 60)]),
            Workout("Bodyweight C", [Lift("Bodyweight Bulgarian Split Squat", 3, 8, 12, rest: 90), Lift("Incline Push-Up", 3, 10, 20, rest: 60), Lift("Chin-Up", 3, 3, 8, rest: 120),
                Lift("Single-Leg Glute Bridge", 3, 8, 12, rest: 60), Lift("Side Plank", 3, 20, 20, rest: 60)])]),
        Self(id: "strength-3", name: "Strength basics", gear: .gym, focus: [.strength], levels: [.new, .building], workouts: [
            Workout("Strength A", [Lift("Barbell Back Squat", 3, 5, 5, rest: 180), Lift("Barbell Bench Press", 3, 5, 5, rest: 180), Lift("Barbell Row", 3, 5, 8, rest: 150), Lift("Plank", 3, 40, 40, rest: 60)]),
            Workout("Strength B", [Lift("Conventional Deadlift", 2, 5, 5, rest: 180), Lift("Barbell Overhead Press", 3, 5, 5, rest: 180), Lift("Cable Lat Pulldown", 3, 6, 10, rest: 120), Lift("Bulgarian Split Squat", 2, 8, 10, rest: 90)]),
            Workout("Strength C", [Lift("Barbell Back Squat", 3, 6, 8, rest: 180), Lift("Close-Grip Bench Press", 3, 6, 8, rest: 150), Lift("Seated Cable Row", 3, 6, 10, rest: 120), Lift("Back Extension", 3, 10, 15, rest: 60)])]),
        Self(id: "push-pull-legs-3", name: "Push, pull, legs", gear: .gym, focus: [.muscle], levels: [.building, .experienced], workouts: [
            Workout("Push", [Lift("Barbell Bench Press", 4, 6, 8, rest: 150), Lift("Dumbbell Shoulder Press", 3, 8, 10, rest: 120), Lift("Incline Dumbbell Bench Press", 3, 8, 12, rest: 120),
                Lift("Dumbbell Lateral Raise", 3, 12, 15, rest: 60), Lift("Cable Triceps Pushdown", 3, 10, 15, rest: 60)]),
            Workout("Pull", [Lift("Pull-Up", 4, 5, 10, rest: 150), Lift("Barbell Row", 3, 6, 10, rest: 120), Lift("Seated Cable Row", 3, 8, 12, rest: 90),
                Lift("Face Pull", 3, 12, 15, rest: 60), Lift("EZ-Bar Curl", 3, 8, 12, rest: 60)]),
            Workout("Legs", [Lift("Barbell Back Squat", 4, 6, 8, rest: 180), Lift("Barbell Romanian Deadlift", 3, 8, 10, rest: 150), Lift("Leg Press", 3, 10, 12, rest: 120),
                Lift("Seated Leg Curl", 3, 10, 15, rest: 90), Lift("Standing Calf Raise", 4, 10, 15, rest: 60)])]),
        Self(id: "upper-lower-4", name: "Upper and lower", gear: .gym, focus: [.muscle, .loseFat, .fitness], levels: [.building, .experienced], workouts: [
            Workout("Upper A", [Lift("Barbell Bench Press", 4, 6, 8, rest: 150), Lift("Barbell Row", 4, 6, 8, rest: 150), Lift("Dumbbell Shoulder Press", 3, 8, 10, rest: 120),
                Lift("Cable Lat Pulldown", 3, 8, 12, rest: 90), Lift("Cable Triceps Pushdown", 3, 10, 15, rest: 60), Lift("Dumbbell Curl", 3, 10, 15, rest: 60)]),
            Workout("Lower A", [Lift("Barbell Back Squat", 4, 6, 8, rest: 180), Lift("Barbell Romanian Deadlift", 3, 8, 10, rest: 150), Lift("Leg Press", 3, 10, 12, rest: 120),
                Lift("Seated Leg Curl", 3, 10, 15, rest: 90), Lift("Standing Calf Raise", 3, 10, 15, rest: 60)]),
            Workout("Upper B", [Lift("Incline Dumbbell Bench Press", 4, 8, 12, rest: 120), Lift("Pull-Up", 4, 5, 10, rest: 150), Lift("Cable Fly", 3, 12, 15, rest: 60),
                Lift("Seated Cable Row", 3, 8, 12, rest: 90), Lift("Dumbbell Lateral Raise", 3, 12, 15, rest: 60), Lift("Face Pull", 3, 12, 15, rest: 60)]),
            Workout("Lower B", [Lift("Conventional Deadlift", 3, 5, 6, rest: 180), Lift("Bulgarian Split Squat", 3, 8, 12, rest: 120), Lift("Leg Extension", 3, 12, 15, rest: 60),
                Lift("Lying Leg Curl", 3, 10, 15, rest: 60), Lift("Cable Crunch", 3, 10, 15, rest: 60)])]),
        Self(id: "strength-4", name: "Four-day strength", gear: .gym, focus: [.strength], levels: [.building, .experienced], workouts: [
            Workout("Squat Day", [Lift("Barbell Back Squat", 5, 3, 5, rest: 210), Lift("Barbell Front Squat", 3, 6, 8, rest: 150), Lift("Seated Leg Curl", 3, 8, 12, rest: 90), Lift("Hanging Leg Raise", 3, 8, 15, rest: 60)]),
            Workout("Bench Day", [Lift("Barbell Bench Press", 5, 3, 5, rest: 210), Lift("Incline Dumbbell Bench Press", 3, 6, 10, rest: 120), Lift("Barbell Row", 4, 6, 8, rest: 120), Lift("Cable Triceps Pushdown", 3, 10, 15, rest: 60)]),
            Workout("Deadlift Day", [Lift("Conventional Deadlift", 4, 3, 5, rest: 210), Lift("Barbell Romanian Deadlift", 3, 6, 8, rest: 150), Lift("Leg Press", 3, 8, 10, rest: 120), Lift("Back Extension", 3, 10, 15, rest: 60)]),
            Workout("Press Day", [Lift("Barbell Overhead Press", 5, 3, 5, rest: 180), Lift("Close-Grip Bench Press", 3, 6, 8, rest: 150), Lift("Pull-Up", 4, 4, 8, rest: 120), Lift("Face Pull", 3, 12, 15, rest: 60)])]),
        Self(id: "five-day", name: "Five-day split", gear: .gym, focus: [.muscle, .strength], levels: [.building, .experienced], workouts: [
            Workout("Upper", [Lift("Barbell Bench Press", 4, 5, 8, rest: 150), Lift("Barbell Row", 4, 6, 8, rest: 150), Lift("Barbell Overhead Press", 3, 6, 8, rest: 120), Lift("Cable Lat Pulldown", 3, 8, 12, rest: 90)]),
            Workout("Lower", [Lift("Barbell Back Squat", 4, 5, 8, rest: 180), Lift("Barbell Romanian Deadlift", 3, 6, 10, rest: 150), Lift("Seated Leg Curl", 3, 10, 15, rest: 60), Lift("Standing Calf Raise", 4, 10, 15, rest: 60)]),
            Workout("Push", [Lift("Incline Dumbbell Bench Press", 4, 8, 12, rest: 120), Lift("Dumbbell Shoulder Press", 3, 8, 12, rest: 120), Lift("Cable Fly", 3, 12, 15, rest: 60), Lift("Dumbbell Lateral Raise", 4, 12, 15, rest: 60), Lift("Overhead Cable Triceps Extension", 3, 10, 15, rest: 60)]),
            Workout("Pull", [Lift("Pull-Up", 4, 5, 10, rest: 150), Lift("Seated Cable Row", 3, 8, 12, rest: 90), Lift("Machine Rear Delt Fly", 3, 12, 15, rest: 60), Lift("Incline Dumbbell Curl", 3, 8, 12, rest: 60), Lift("Hammer Curl", 2, 10, 15, rest: 60)]),
            Workout("Legs", [Lift("Leg Press", 4, 8, 12, rest: 150), Lift("Bulgarian Split Squat", 3, 8, 12, rest: 120), Lift("Leg Extension", 3, 12, 15, rest: 60), Lift("Lying Leg Curl", 3, 10, 15, rest: 60), Lift("Seated Calf Raise", 4, 12, 15, rest: 60)])]),
        Self(id: "push-pull-legs-6", name: "Push, pull, legs twice", gear: .gym, focus: [.muscle], levels: [.experienced], workouts: [
            Workout("Push A", [Lift("Barbell Bench Press", 4, 5, 8, rest: 150), Lift("Dumbbell Shoulder Press", 3, 8, 10, rest: 120), Lift("Cable Fly", 3, 12, 15, rest: 60), Lift("Dumbbell Lateral Raise", 3, 12, 15, rest: 60), Lift("Cable Triceps Pushdown", 3, 10, 15, rest: 60)]),
            Workout("Pull A", [Lift("Barbell Row", 4, 6, 8, rest: 150), Lift("Cable Lat Pulldown", 3, 8, 12, rest: 90), Lift("Face Pull", 3, 12, 15, rest: 60), Lift("EZ-Bar Curl", 3, 8, 12, rest: 60)]),
            Workout("Legs A", [Lift("Barbell Back Squat", 4, 5, 8, rest: 180), Lift("Leg Press", 3, 10, 12, rest: 120), Lift("Seated Leg Curl", 3, 10, 15, rest: 60), Lift("Standing Calf Raise", 4, 10, 15, rest: 60)]),
            Workout("Push B", [Lift("Barbell Overhead Press", 4, 5, 8, rest: 150), Lift("Incline Dumbbell Bench Press", 3, 8, 12, rest: 120), Lift("Machine Chest Fly", 3, 12, 15, rest: 60), Lift("Cable Lateral Raise", 3, 12, 15, rest: 60), Lift("Overhead Cable Triceps Extension", 3, 10, 15, rest: 60)]),
            Workout("Pull B", [Lift("Pull-Up", 4, 5, 10, rest: 150), Lift("Seated Cable Row", 3, 8, 12, rest: 90), Lift("Machine Rear Delt Fly", 3, 12, 15, rest: 60), Lift("Hammer Curl", 3, 10, 15, rest: 60)]),
            Workout("Legs B", [Lift("Barbell Romanian Deadlift", 4, 6, 8, rest: 180), Lift("Bulgarian Split Squat", 3, 8, 12, rest: 120), Lift("Leg Extension", 3, 12, 15, rest: 60), Lift("Lying Leg Curl", 3, 10, 15, rest: 60), Lift("Seated Calf Raise", 4, 12, 15, rest: 60)])])
    ]
}

extension TrainingRecords {
    /// Whether weekdays or a rotation are set for today onward.
    var hasSchedule: Bool { (weekdayRules ?? []).contains { $0.endBefore == nil } || (rotations ?? []).contains { $0.endBefore == nil } }
}

extension TrainingRepository {
    /// Saves every workout in the plan at once. With weekdays, it also becomes the schedule from today, replacing the weekdays or rotation in place.
    func addStarterPlan(_ plan: StarterPlan, weekdays: [TrainingWeekday]?, today: WorkoutDate, at date: Date = Date()) throws {
        let saved = records.equipment.first { $0.kind == .dumbbell }
        let dumbbells = saved ?? Equipment(name: "Dumbbells", kind: .dumbbell, createdAt: date)
        let versions = try plan.versions(catalog: catalog, dumbbells: dumbbells, at: date)
        if let weekdays, weekdays.count != versions.count || Set(weekdays).count != weekdays.count {
            throw TrainingDataError.invalidRecord("Choose \(versions.count) days for this plan.")
        }
        let usesDumbbells = versions.contains { $0.exercises.contains { $0.variant.equipment != nil } }
        try commit { next in
            if saved == nil, usesDumbbells { next.equipment.append(dumbbells) }
            next.routines += versions.map { RoutineRecord(id: $0.routineID, createdAt: date, currentVersionID: $0.id) }
            next.routineVersions += versions
            guard let weekdays else { return }
            next.endSchedule(today: today) { _ in true }
            next.weekdayRules = (next.weekdayRules ?? []) + zip(weekdays, versions).map { WeekdayAssignment(weekday: $0, versionID: $1.id, start: today) }
        }
    }

    /// Takes a routine off the list and off upcoming days. Finished workouts keep their own copy.
    func deleteRoutine(_ id: UUID, today: WorkoutDate, at date: Date = Date()) throws {
        guard let index = records.routines.firstIndex(where: { $0.id == id && $0.deletedAt == nil }) else { throw TrainingDataError.unknownRecord("This routine could not be found.") }
        let versions = Set(records.versions(for: id).map(\.id))
        try commit { next in
            next.routines[index].deletedAt = date
            next.endSchedule(today: today, where: versions.contains)
            let started = Set(next.sessions.compactMap(\.scheduleID))
            next.schedule.removeAll { versions.contains($0.routineVersionID) && $0.localDate >= today && $0.skippedOn == nil && !started.contains($0.id) }
        }
    }
}

private extension TrainingRecords {
    /// Ends weekdays and rotation steps for matching routines. Past days keep what was planned.
    mutating func endSchedule(today: WorkoutDate, where matches: (UUID) -> Bool) {
        weekdayRules = weekdayRules?.compactMap { rule in
            guard rule.endBefore == nil, matches(rule.versionID) else { return rule }
            var ended = rule
            ended.endBefore = today
            return rule.start >= today ? nil : ended
        }
        rotations = rotations?.flatMap { rotation -> [RoutineRotation] in
            guard rotation.endBefore == nil, rotation.versionIDs.contains(where: matches) else { return [rotation] }
            var ended = rotation
            ended.endBefore = today
            let left = rotation.versionIDs.filter { !matches($0) }
            return [ended] + (left.isEmpty ? [] : [RoutineRotation(start: max(today, rotation.start), interval: rotation.interval, versionIDs: left)])
        }
    }
}
