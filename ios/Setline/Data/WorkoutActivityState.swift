import Foundation

struct WorkoutCompanionCursor: Codable, Hashable, Sendable {
    var streamID = UUID()
    var revision: UInt64 = 0

    func advanced() -> Self {
        guard revision < UInt64.max else { return Self() }
        return Self(streamID: streamID, revision: revision + 1)
    }
}

struct WorkoutCompanionTimer: Codable, Hashable, Sendable {
    let deadline: Date?
    let pausedSecondsRemaining: Int?
}

enum WorkoutRestAction: String, Codable, CaseIterable, Sendable {
    case extend, skip, restart
}

/// Everything a tap on the Lock Screen or Dynamic Island can do.
enum WorkoutLockAction: String, Codable, CaseIterable, Sendable {
    case log, later, undo, lowerAmount, raiseAmount, lowerReps, raiseReps, extendRest, endRest, resume
}

struct WorkoutLockValue: Codable, Hashable, Sendable {
    let text: String
    let canLower: Bool
    let canRaise: Bool
}

/// The next set, ready to adjust and log.
struct WorkoutLockSet: Codable, Hashable, Sendable {
    let id: UUID
    let position: String
    let amount: WorkoutLockValue?
    let reps: WorkoutLockValue?
    let canLog: Bool
    let canPostpone: Bool
}

struct WorkoutLockScreenState: Codable, Hashable, Sendable {
    static let activeWorkoutURL = URL(string: "setline://workout/active")!

    let sessionID: UUID
    let cursor: WorkoutCompanionCursor
    let paused: Bool
    let timer: WorkoutCompanionTimer?
    let routineName: String?
    let nextExerciseName: String?
    let completedSets: Int?
    /// The set that started this rest.
    var restID: UUID? = nil
    var nextSet: WorkoutLockSet? = nil
    var undoID: UUID? = nil

    var openURL: URL { Self.activeWorkoutURL }
    var canControlRest: Bool { !paused && timer != nil && restID != nil }

    /// The activity is marked stale at the rest deadline, which redraws it without an update from the app.
    func restIsDone(stale: Bool, now: Date = Date()) -> Bool {
        guard !paused, let deadline = timer?.deadline else { return false }
        return stale || deadline <= now
    }
}
