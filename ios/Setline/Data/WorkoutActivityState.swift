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

struct WorkoutLockScreenState: Codable, Hashable, Sendable {
    static let activeWorkoutURL = URL(string: "setline://workout/active")!

    let sessionID: UUID
    let cursor: WorkoutCompanionCursor
    let paused: Bool
    let timer: WorkoutCompanionTimer?
    let routineName: String?
    let nextExerciseName: String?
    let completedSets: Int?

    var openURL: URL { Self.activeWorkoutURL }
    var canControlRest: Bool { !paused && timer != nil }

    /// The activity is marked stale at the rest deadline, which redraws it without an update from the app.
    func restIsDone(stale: Bool, now: Date = Date()) -> Bool {
        guard !paused, let deadline = timer?.deadline else { return false }
        return stale || deadline <= now
    }
}
