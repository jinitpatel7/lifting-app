import ActivityKit
import AppIntents
import Foundation

struct SetlineWorkoutAttributes: ActivityAttributes {
    typealias ContentState = WorkoutLockScreenState
    let sessionID: UUID
}

extension WorkoutLockAction: AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Workout action")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .log: "Log set", .later: "Do exercise later", .undo: "Undo last set",
        .lowerAmount: "Lower load", .raiseAmount: "Raise load", .lowerReps: "Fewer reps", .raiseReps: "More reps",
        .extendRest: "Add 15 seconds", .endRest: "End rest", .resume: "Resume workout"
    ]
}

/// One tap on the Lock Screen or Dynamic Island. It runs in the app, and works without unlocking the iPhone.
struct WorkoutControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Control workout"
    static let openAppWhenRun = false
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Action") var action: WorkoutLockAction
    @Parameter(title: "Workout ID") var workoutID: String
    @Parameter(title: "Set ID") var targetID: String

    init() {}

    init(_ action: WorkoutLockAction, workout: UUID, target: UUID) {
        self.action = action
        workoutID = workout.uuidString
        targetID = target.uuidString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await dispatch()
        return .result()
    }

    @MainActor
    private func dispatch() async throws {
        #if SETLINE_WIDGET
        // LiveActivityIntent dispatches perform() to the containing app.
        throw WorkoutControlError.openBiggz
        #else
        guard let workout = UUID(uuidString: workoutID), let target = UUID(uuidString: targetID) else { throw WorkoutControlError.openBiggz }
        try await PhoneWorkoutDevices.shared.perform(action, sessionID: workout, targetID: target)
        #endif
    }
}

enum WorkoutControlError: LocalizedError {
    case openBiggz

    var errorDescription: String? { "The workout changed. Open Biggz to see it." }
}
