import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct SetlineWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SetlineWorkoutAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Label(context.state.paused ? "Workout paused" : "Workout in progress", systemImage: "dumbbell.fill")
                        .font(.headline)
                    Spacer()
                    WorkoutActivityTimer(state: context.state)
                }
                workoutDetails(context.state)
                if context.state.canControlRest { restControls(context.state) }
                Link(destination: context.state.openURL) {
                    Label("Open workout", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 36)
                }
            }
            .padding(14)
            .activityBackgroundTint(Color.black)
            .activitySystemActionForegroundColor(Color.white)
            .foregroundStyle(.white)
            .widgetURL(context.state.openURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Setline", systemImage: "dumbbell.fill").font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutActivityTimer(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        workoutDetails(context.state)
                        if context.state.canControlRest { restControls(context.state) }
                    }
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").accessibilityLabel("Setline workout")
            } compactTrailing: {
                if context.state.timer != nil { WorkoutActivityTimer(state: context.state).frame(maxWidth: 52) }
                else { Image(systemName: context.state.paused ? "pause.fill" : "figure.strengthtraining.traditional") }
            } minimal: {
                Image(systemName: "dumbbell.fill").accessibilityLabel("Setline workout")
            }
            .widgetURL(context.state.openURL)
        }
    }

    @ViewBuilder private func workoutDetails(_ state: WorkoutLockScreenState) -> some View {
        if let name = state.routineName {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let exercise = state.nextExerciseName { Text("Next · \(exercise)").lineLimit(1) }
                if let sets = state.completedSets { Text("\(sets) sets logged") }
            }.font(.caption).privacySensitive()
        }
    }

    private func restControls(_ state: WorkoutLockScreenState) -> some View {
        HStack(spacing: 12) {
            Button(intent: WorkoutRestIntent(.extend, state: state)) { Text("+15 sec") }
                .accessibilityLabel("Add 15 seconds to rest")
            Button(intent: WorkoutRestIntent(.skip, state: state)) { Text("Skip") }
                .accessibilityLabel("Skip rest")
            Button(intent: WorkoutRestIntent(.restart, state: state)) { Text("Restart") }
                .accessibilityLabel("Restart rest")
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
    }
}

private struct WorkoutActivityTimer: View {
    let state: WorkoutLockScreenState

    var body: some View {
        if let deadline = state.timer?.deadline {
            let now = Date()
            Text(timerInterval: now...max(now, deadline), countsDown: true)
                .monospacedDigit().font(.caption.weight(.semibold))
        } else if let seconds = state.timer?.pausedSecondsRemaining {
            Text("\(seconds)s").monospacedDigit().font(.caption).accessibilityLabel("Paused rest, \(seconds) seconds remaining")
        } else if state.paused {
            Image(systemName: "pause.fill").accessibilityLabel("Workout paused")
        }
    }
}
