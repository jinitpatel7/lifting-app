import Foundation

enum WorkoutWatchWire {
    static let state = "setline.workout.state"
    static let command = "setline.workout.command"
    static let reply = "setline.workout.reply"
    static let refresh = "setline.workout.refresh"
    static let commandID = "setline.workout.commandID"
    static let retry = "setline.workout.retry"

    // Leave room for the property-list envelope and WatchConnectivity metadata.
    static let maximumPayload = 16_000
    static let rowWindow = 12

    static func encode<T: Encodable>(_ value: T) -> Data? {
        guard let data = try? JSONEncoder().encode(value), data.count <= maximumPayload else { return nil }
        return data
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data, data.count <= maximumPayload else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func statePayload(_ source: WorkoutCompanionState, unit: WeightUnit) -> Data? {
        var state = source
        state.displayUnit = unit
        for count in [rowWindow, 4, 1, 0] {
            if let data = encode(state.limitedForWatch(to: count)) { return data }
        }
        return nil
    }

    static func replyPayload(_ source: WorkoutCompanionReply, unit: WeightUnit) -> Data? {
        var state = source.state
        state.displayUnit = unit
        for count in [rowWindow, 4, 1, 0] {
            let reply = WorkoutCompanionReply(commandID: source.commandID, outcome: source.outcome, state: state.limitedForWatch(to: count))
            if let data = encode(reply) { return data }
        }
        return nil
    }
}
