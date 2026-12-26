import Foundation

/// The questions asked once after the landing page, in order.
enum SetupStep: String, CaseIterable, Identifiable {
    case units, name, sex, birthDate, height, weight, bodyFat, experience, focus, targetWeight, weekly, lift, plan, summary
    var id: Self { self }

    /// The lift goal is only asked of someone training for strength, and a plan is only offered to someone with no routines.
    static func path(focus: TrainerProfile.Focus?, hasRoutines: Bool = false) -> [Self] {
        allCases.filter { ($0 != .lift || focus == .strength) && ($0 != .plan || !hasRoutines) }
    }

    func next(focus: TrainerProfile.Focus?, hasRoutines: Bool = false) -> Self? {
        let path = Self.path(focus: focus, hasRoutines: hasRoutines)
        return Self.allCases.drop { $0 != self }.dropFirst().first(where: path.contains)
    }

    func previous(focus: TrainerProfile.Focus?, hasRoutines: Bool = false) -> Self? {
        let path = Self.path(focus: focus, hasRoutines: hasRoutines)
        return Self.allCases.prefix { $0 != self }.last(where: path.contains)
    }
}

/// Where someone is in setup. Kept as text on the device and never holds an answer.
enum SetupState: Equatable, RawRepresentable {
    /// Never offered. Someone who used Setline before setup existed stays here.
    case none
    /// Signed in, or about to be. Setup waits until the account's data has arrived.
    case account
    /// Offered, but not opened yet.
    case ready
    case step(SetupStep)
    case done

    init(rawValue: String) {
        switch rawValue {
        case "account": self = .account
        case "ready": self = .ready
        case "done": self = .done
        default:
            if rawValue.hasPrefix("step.") { self = SetupStep(rawValue: String(rawValue.dropFirst(5))).map(Self.step) ?? .ready }
            else { self = .none }
        }
    }

    var rawValue: String {
        switch self {
        case .none: ""
        case .account: "account"
        case .ready: "ready"
        case .step(let step): "step." + step.rawValue
        case .done: "done"
        }
    }

    /// Before the first question, a profile that is already there means there is nothing to ask.
    func settled(hasProfile: Bool) -> Self { hasProfile && (self == .account || self == .ready) ? .done : self }

    /// `synced` means the account's data has arrived. `busy` covers sheets and open workouts, which setup must not interrupt.
    func isShown(hasProfile: Bool, signedIn: Bool, synced: Bool, isSample: Bool, busy: Bool) -> Bool {
        guard !isSample else { return false }
        switch self {
        case .none, .done: return false
        case .step: return true
        case .account: return !hasProfile && !busy && signedIn && synced
        case .ready: return !hasProfile && !busy && (!signedIn || synced)
        }
    }
}
