import Foundation

/// The values on screen during setup, in the person's own unit. Starts from what is already saved.
struct SetupDraft: Equatable {
    var name = ""
    var sex: TrainerProfile.Sex?
    var figure: BodyFigure?
    var birthDate = WorkoutDate("2000-01-01")!
    /// Whole inches or centimeters.
    var height = 0.0
    var weight = 0.0
    var bodyFat = 20.0
    var experience: TrainerProfile.Experience?
    var focus: TrainerProfile.Focus?
    var targetWeight = 0.0
    var weekly = TrainingGoal.defaultWeekly
    private(set) var liftID: UUID?
    private(set) var liftName: String?
    var liftTarget = 0.0
    var plan: Plan?

    /// A starter plan's ID, or the person's own workouts.
    enum Plan: Equatable { case starter(String), own }

    static let weightStep = 0.5
    static func weights(_ unit: WeightUnit) -> ClosedRange<Double> { unit == .lb ? 50...800 : 25...360 }
    static func liftWeights(_ unit: WeightUnit) -> ClosedRange<Double> { unit == .lb ? 45...1200 : 20...540 }
    static func liftStep(_ unit: WeightUnit) -> Double { unit == .lb ? 5 : 2.5 }

    init(records: TrainingRecords, unit: WeightUnit) {
        let profile = records.profile
        name = profile?.name ?? ""
        sex = profile?.sex
        figure = profile?.chosenFigure
        if let birth = profile?.birthDate { birthDate = birth }
        height = Self.snap((profile?.heightCentimeters ?? 172) / unit.centimetersPerHeightUnit, 1, unit.heightChoices)
        bodyFat = Self.snap(profile?.bodyFatPercent ?? 20, 0.5, TrainerProfile.bodyFats)
        experience = profile?.experience
        focus = profile?.focus
        let current = Self.latest(records)?.mass.kilograms
        weight = current.map { Self.snap($0 / unit.kilogramsPerUnit, Self.weightStep, Self.weights(unit)) } ?? (unit == .lb ? 165 : 75)
        targetWeight = records.goals?.first { $0.kind == .bodyweight }
            .map { Self.snap($0.target / unit.kilogramsPerUnit, Self.weightStep, Self.weights(unit)) } ?? weight
        weekly = records.weeklyGoal
        liftTarget = unit == .lb ? 135 : 60
        if let goal = records.goals?.first(where: { $0.kind == .strength }), let id = goal.exerciseID, let name = goal.name {
            chooseLift(id, name: name, records: records, unit: unit)
        }
    }

    static func latest(_ records: TrainingRecords) -> BodyweightEntry? { records.bodyweightEntries.max { $0.localDate < $1.localDate } }

    /// Shows the target already saved for this lift, if there is one.
    mutating func chooseLift(_ id: UUID, name: String, records: TrainingRecords, unit: WeightUnit) {
        liftID = id
        liftName = name
        if let goal = Self.goal(for: id, in: records) {
            liftTarget = Self.snap(goal.target / unit.kilogramsPerUnit, Self.liftStep(unit), Self.liftWeights(unit))
        }
    }

    /// Whether the step has something to save.
    func answers(_ step: SetupStep) -> Bool {
        switch step {
        case .name: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .sex: sex != nil
        case .experience: experience != nil
        case .focus: focus != nil
        case .lift: liftID != nil
        case .plan: plan != nil
        default: true
        }
    }

    /// Saves one step. A saved value the person did not move keeps its exact stored amount instead of the rounded one on screen.
    @MainActor
    func save(_ step: SetupStep, unit: WeightUnit, today: WorkoutDate, liftStart: Double? = nil, in store: TrainingRepository) throws {
        let records = store.records, saved = Self(records: records, unit: unit), profile = records.profile
        switch step {
        case .units, .summary: break
        case .plan:
            guard case .starter(let id) = plan, let choice = StarterPlan.all.first(where: { $0.id == id }) else { return }
            try store.addStarterPlan(choice, weekdays: records.hasSchedule ? nil : StarterPlan.weekdays(for: choice.days), today: today)
        case .name: try store.updateProfile(on: today) { $0.name = name }
        case .sex: try store.updateProfile(on: today) { $0.sex = sex; $0.chosenFigure = sex == .unspecified ? figure : nil }
        case .birthDate: try store.updateProfile(on: today) { $0.birthDate = birthDate }
        case .height:
            if profile?.heightCentimeters == nil || height != saved.height {
                // Exact inches can land a hair outside the limits once they are centimeters.
                let limits = TrainerProfile.heights
                try store.updateProfile(on: today) { $0.heightCentimeters = min(limits.upperBound, max(limits.lowerBound, height * unit.centimetersPerHeightUnit)) }
            }
        case .bodyFat:
            if profile?.bodyFatPercent == nil || bodyFat != saved.bodyFat { try store.updateProfile(on: today) { $0.bodyFatPercent = bodyFat } }
        case .experience: try store.updateProfile(on: today) { $0.experience = experience }
        case .focus: try store.updateProfile(on: today) { $0.focus = focus }
        case .weight:
            guard Self.latest(records) == nil || weight != saved.weight, let mass = Mass(weight, unit: unit) else { return }
            try store.saveBodyweight(mass, on: today)
        case .targetWeight:
            let prior = records.goals?.first { $0.kind == .bodyweight }
            guard prior == nil || targetWeight != saved.targetWeight else { return }
            try store.saveGoal(TrainingGoal(kind: .bodyweight, target: targetWeight * unit.kilogramsPerUnit,
                                            start: prior?.start ?? Self.latest(records)?.mass.kilograms))
        case .weekly:
            if weekly != records.goals?.first(where: { $0.kind == .weekly }).map({ Int($0.target) }) {
                try store.saveGoal(TrainingGoal(kind: .weekly, target: Double(weekly)))
            }
        case .lift:
            guard let liftID else { return }
            let prior = Self.goal(for: liftID, in: records)
            var shown = saved
            shown.chooseLift(liftID, name: liftName ?? "", records: records, unit: unit)
            guard prior == nil || liftTarget != shown.liftTarget else { return }
            try store.saveGoal(TrainingGoal(kind: .strength, target: liftTarget * unit.kilogramsPerUnit,
                                            start: prior?.start ?? liftStart.flatMap { $0 > 0 ? $0 : nil }, exerciseID: liftID, name: prior?.name ?? liftName))
        }
    }

    /// Removes a profile answer. Weigh-ins and goals are removed where they are kept.
    @MainActor
    static func clear(_ step: SetupStep, today: WorkoutDate, in store: TrainingRepository) throws {
        try store.updateProfile(on: today) { profile in
            switch step {
            case .name: profile.name = nil
            case .sex: profile.sex = nil; profile.chosenFigure = nil
            case .birthDate: profile.birthDate = nil
            case .height: profile.heightCentimeters = nil
            case .bodyFat: profile.bodyFatPercent = nil
            case .experience: profile.experience = nil
            case .focus: profile.focus = nil
            case .units, .weight, .targetWeight, .weekly, .lift, .plan, .summary: break
            }
        }
    }

    private static func goal(for lift: UUID, in records: TrainingRecords) -> TrainingGoal? {
        records.goals?.first { $0.kind == .strength && $0.exerciseID == lift }
    }

    private static func snap(_ value: Double, _ step: Double, _ range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, (value / step).rounded() * step))
    }
}

/// Year, month and day columns that only ever offer allowed birth dates.
struct BirthDateParts: Equatable {
    private(set) var year: Int
    private(set) var month: Int
    private(set) var day: Int
    private let latest: [Int]

    init(_ date: WorkoutDate, today: WorkoutDate) {
        func split(_ date: WorkoutDate) -> [Int] { date.key.split(separator: "-").compactMap { Int($0) } }
        let parts = split(date)
        latest = split(TrainerProfile.birthDates(on: today).upperBound)
        year = parts[0]; month = parts[1]; day = parts[2]
        settle()
    }

    var years: ClosedRange<Int> { 1900...latest[0] }
    var months: ClosedRange<Int> { 1...(year == latest[0] ? latest[1] : 12) }
    var days: ClosedRange<Int> {
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let length = month == 2 ? (leap ? 29 : 28) : [4, 6, 9, 11].contains(month) ? 30 : 31
        return 1...(year == latest[0] && month == latest[1] ? min(length, latest[2]) : length)
    }
    var date: WorkoutDate { WorkoutDate(String(format: "%04d-%02d-%02d", year, month, day))! }

    func with(year: Int? = nil, month: Int? = nil, day: Int? = nil) -> Self {
        var next = self
        next.year = year ?? self.year; next.month = month ?? self.month; next.day = day ?? self.day
        next.settle()
        return next
    }

    private mutating func settle() {
        year = min(years.upperBound, max(years.lowerBound, year))
        month = min(months.upperBound, max(1, month))
        day = min(days.upperBound, max(1, day))
    }
}
