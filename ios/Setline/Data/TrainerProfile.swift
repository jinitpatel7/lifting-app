import Foundation

/// Which body the muscle map draws.
enum BodyFigure: String, Codable, CaseIterable, Identifiable {
    case male, female
    var id: Self { self }
    var label: String { self == .male ? "Male" : "Female" }
}

/// What a person told Setline about themselves. Every answer is optional.
/// Bodyweight stays in `bodyweightEntries` and targets stay in `goals`, so nothing here repeats them.
struct TrainerProfile: Codable, Equatable {
    enum Sex: String, Codable, CaseIterable, Identifiable {
        case male, female, unspecified
        var id: Self { self }
        var label: String {
            switch self {
            case .male: "Male"
            case .female: "Female"
            case .unspecified: "Prefer not to say"
            }
        }
    }

    enum Experience: String, Codable, CaseIterable, Identifiable {
        case new, building, experienced
        var id: Self { self }
        var label: String {
            switch self {
            case .new: "Under 1 year"
            case .building: "1–3 years"
            case .experienced: "Over 3 years"
            }
        }
    }

    enum Focus: String, Codable, CaseIterable, Identifiable {
        case muscle, strength, loseFat, fitness
        var id: Self { self }
        var label: String {
            switch self {
            case .muscle: "Build muscle"
            case .strength: "Get stronger"
            case .loseFat: "Lose fat"
            case .fitness: "Stay fit"
            }
        }
    }

    static let nameLimit = 40
    static let minimumAge = 13
    static let heights = 90.0...250.0
    static let bodyFats = 2.0...70.0

    var name: String? = nil
    var sex: Sex? = nil
    /// The body picked by someone who did not give a sex.
    var chosenFigure: BodyFigure? = nil
    var birthDate: WorkoutDate? = nil
    var heightCentimeters: Double? = nil
    var bodyFatPercent: Double? = nil
    var experience: Experience? = nil
    var focus: Focus? = nil

    /// The body for the muscle map. Nil means no answer, so the map keeps its usual figure.
    var figure: BodyFigure? {
        switch sex {
        case .male: .male
        case .female: .female
        case .unspecified, nil: chosenFigure
        }
    }

    var isEmpty: Bool { self == TrainerProfile() }

    /// The birth dates a person can pick.
    static func birthDates(on today: WorkoutDate) -> ClosedRange<WorkoutDate> {
        WorkoutDate("1900-01-01")!...today.yearsEarlier(minimumAge)
    }

    /// Full years on a day.
    func age(on today: WorkoutDate) -> Int? {
        guard let birthDate, birthDate <= today else { return nil }
        let born = birthDate.key.split(separator: "-").compactMap { Int($0) }, now = today.key.split(separator: "-").compactMap { Int($0) }
        guard born.count == 3, now.count == 3 else { return nil }
        return now[0] - born[0] - ((now[1], now[2]) < (born[1], born[2]) ? 1 : 0)
    }

    func validate(on today: WorkoutDate = WorkoutDate(Date())) throws {
        func require(_ condition: Bool, _ message: String) throws {
            guard condition else { throw TrainingDataError.invalidRecord(message) }
        }
        try require(name.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= Self.nameLimit } ?? true,
                    "Use a name of up to \(Self.nameLimit) characters.")
        try require(birthDate.map(Self.birthDates(on: today).contains) ?? true, "Choose a valid birth date.")
        try require(heightCentimeters.map(Self.heights.contains) ?? true, "Choose a valid height.")
        try require(bodyFatPercent.map(Self.bodyFats.contains) ?? true, "Choose a valid body fat percentage.")
    }
}

private extension WorkoutDate {
    func yearsEarlier(_ years: Int) -> WorkoutDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(byAdding: .year, value: -years, to: calendarDate).map { WorkoutDate($0, timeZone: .gmt) } ?? self
    }
}

extension TrainingRepository {
    /// Changes some answers and keeps the rest. A profile with no answers left is removed.
    func updateProfile(on today: WorkoutDate = WorkoutDate(Date()), _ change: (inout TrainerProfile) -> Void) throws {
        var next = records.profile ?? TrainerProfile()
        change(&next)
        next.name = next.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.name?.isEmpty == true { next.name = nil }
        try next.validate(on: today)
        let saved = next.isEmpty ? nil : next
        if saved != records.profile { try commit { $0.profile = saved } }
    }
}

/// Height follows the weight unit: inches with pounds, centimeters with kilograms.
extension WeightUnit {
    var centimetersPerHeightUnit: Double { self == .kg ? 1 : 2.54 }

    /// The whole inches or centimeters that fit inside the allowed heights.
    var heightChoices: ClosedRange<Double> {
        (TrainerProfile.heights.lowerBound / centimetersPerHeightUnit).rounded(.up)...(TrainerProfile.heights.upperBound / centimetersPerHeightUnit).rounded(.down)
    }

    /// "5′ 11″" or "180 cm", from whole inches or centimeters.
    func heightText(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return self == .kg ? "\(whole) cm" : "\(whole / 12)′ \(whole % 12)″"
    }

    func heightText(centimeters: Double) -> String { heightText(centimeters / centimetersPerHeightUnit) }

    func spokenHeight(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return self == .kg ? "\(whole) centimeters" : "\(whole / 12) feet \(whole % 12) inches"
    }
}
