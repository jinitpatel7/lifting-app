import ActivityKit
import AppIntents
import Foundation

struct SetlineWorkoutAttributes: ActivityAttributes {
    typealias ContentState = WorkoutLockScreenState
    let sessionID: UUID
}

extension WorkoutRestAction: AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Rest action")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .extend: "Add 15 seconds", .skip: "Skip rest", .restart: "Restart rest"
    ]
}

struct WorkoutRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Control workout rest"
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Action") var action: WorkoutRestAction
    @Parameter(title: "Workout ID") var workoutID: String
    @Parameter(title: "Workout stream") var stream: String
    @Parameter(title: "Workout revision") var revision: String

    init() {}

    init(_ action: WorkoutRestAction, state: WorkoutLockScreenState) {
        self.action = action
        workoutID = state.sessionID.uuidString
        stream = state.cursor.streamID.uuidString
        revision = String(state.cursor.revision)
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
        throw WorkoutRestIntentError.openSetline
        #else
        guard let id = UUID(uuidString: workoutID), let streamID = UUID(uuidString: stream),
              let value = UInt64(revision) else { throw WorkoutRestIntentError.openSetline }
        let cursor = WorkoutCompanionCursor(streamID: streamID, revision: value)
        try await PhoneWorkoutDevices.shared.performRest(action, sessionID: id, cursor: cursor)
        #endif
    }
}

enum WorkoutRestIntentError: LocalizedError {
    case openSetline

    var errorDescription: String? { "Open Setline to control the current rest timer." }
}
