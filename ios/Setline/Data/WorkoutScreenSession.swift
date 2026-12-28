import Foundation

/// Decides when the Watch runs the workout session that keeps Biggz on screen with the wrist down.
struct WorkoutScreenSession: Equatable {
    enum Permission: Equatable { case unasked, asking, allowed, denied }
    enum Phase: Equatable { case starting, running, paused, ending }
    enum Step: Equatable { case none, askPermission, start(UUID), pause, resume, end }

    struct Target: Equatable {
        let id: UUID
        let paused: Bool
        /// Without news from the iPhone by this time, the workout is treated as abandoned.
        let expires: Date
    }

    struct Running: Equatable {
        let workoutID: UUID?
        var phase: Phase
    }

    /// Long enough for any rest or pause, short enough that a lost iPhone can't drain the Watch.
    static let silenceLimit: TimeInterval = 2 * 60 * 60
    /// How long a launch from the iPhone may wait for the workout to arrive.
    static let launchWindow: TimeInterval = 60

    var permission = Permission.unasked
    var current: Running?
    /// A session left by a crash is being looked up, so nothing may start yet.
    var recovering = false
    /// The session for this workout failed or another app took over. Don't fight for it.
    var heldWorkout: UUID?
    var foreground = false
    var launchedAt: Date?

    /// The workout that should hold the screen, or nil once it ended, was finished here, or went silent.
    static func target(_ outbox: WorkoutCompanionOutbox, lastHeard: Date?, now: Date) -> Target? {
        guard let workout = outbox.state?.workout else { return nil }
        if let pending = outbox.pending, pending.sessionID == workout.id, case .finish = pending.action { return nil }
        let expires = max(workout.startedAt, lastHeard ?? .distantPast).addingTimeInterval(silenceLimit)
        guard now < expires else { return nil }
        return Target(id: workout.id, paused: workout.paused, expires: expires)
    }

    func step(for target: Target?, now: Date) -> Step {
        guard !recovering else { return .none }
        if let current {
            if current.phase == .ending { return .none }
            guard let target, target.id == current.workoutID else { return .end }
            switch current.phase {
            case .running: return target.paused ? .pause : .none
            case .paused: return target.paused ? .none : .resume
            case .starting, .ending: return .none
            }
        }
        guard let target, heldWorkout != target.id else { return .none }
        // watchOS only starts a session on screen, or when the iPhone launched the app for a workout.
        let launched = launchedAt.map { now.timeIntervalSince($0) < Self.launchWindow } ?? false
        switch permission {
        case .unasked: return foreground ? .askPermission : .none
        case .allowed: return foreground || launched ? .start(target.id) : .none
        case .asking, .denied: return .none
        }
    }
}

/// What the dimmed Watch face shows in large type.
enum WorkoutGlance: Equatable {
    case paused(restSeconds: Int?)
    case rest(until: Date)
    case restDone(since: Date)
    case working(since: Date)

    init(_ workout: WorkoutCompanionWorkout, now: Date) {
        if workout.paused { self = .paused(restSeconds: workout.timer?.pausedSecondsRemaining) }
        else if let deadline = workout.timer?.deadline { self = deadline > now ? .rest(until: deadline) : .restDone(since: deadline) }
        else { self = .working(since: workout.activeSince ?? workout.startedAt) }
    }
}

extension WorkoutCompanionSet {
    /// The planned set in a few characters, such as "185 lb × 6–8".
    func targetText(unit: WeightUnit) -> String? {
        func short(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
        func load(_ mass: Mass) -> String { "\(short(mass.kilograms / unit.kilogramsPerUnit)) \(unit.rawValue)" }
        let amount: String? = switch row.prescription?.target {
        case .weight(let mass): load(mass)
        case .addedLoad(let mass): "+\(load(mass))"
        case .assistance(let mass): "−\(load(mass))"
        case .durationSeconds(let seconds): "\(short(seconds)) s"
        case .distanceMeters(let meters): "\(short(meters)) m"
        case .machineSetting(let setting): "Setting \(setting)"
        case nil: nil
        }
        let reps = row.prescription?.reps?.label ?? (row.prescription?.amrap == true ? "AMRAP" : nil)
        guard let reps else { return amount }
        guard let amount else { return reps == "AMRAP" ? reps : "\(reps) reps" }
        return "\(amount) × \(reps)"
    }
}
