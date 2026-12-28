import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct SetlineWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SetlineWorkoutAttributes.self) { context in
            LockScreenWorkout(state: context.state, stale: context.isStale)
            .activityBackgroundTint(Color.black)
            .activitySystemActionForegroundColor(Color.white)
            .widgetURL(context.state.openURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Biggz", systemImage: "dumbbell.fill").font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutActivityTimer(state: context.state, stale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        WorkoutDetails(state: context.state)
                        if context.state.canControlRest { RestControls(state: context.state) }
                    }
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").accessibilityLabel("Biggz workout")
            } compactTrailing: {
                if context.state.timer != nil { WorkoutActivityTimer(state: context.state, stale: context.isStale).frame(maxWidth: 52) }
                else { Image(systemName: context.state.paused ? "pause.fill" : "figure.strengthtraining.traditional") }
            } minimal: {
                Image(systemName: "dumbbell.fill").accessibilityLabel("Biggz workout")
            }
            .widgetURL(context.state.openURL)
        }
    }
}

private extension Color {
    // The dark values of the app's Palette, which this extension doesn't compile.
    static let panelPurple = Color(red: 0xBB / 255, green: 0xA7 / 255, blue: 1)
    static let panelMuted = Color(red: 0x93 / 255, green: 0xA1 / 255, blue: 0x99 / 255)
    static let panelDim = Color(red: 0xA8 / 255, green: 0xB2 / 255, blue: 0xAC / 255)
}

/// Reads at arm's length and fits the Lock Screen's 160 point limit with details and controls on.
/// On the Always On display it drops the controls and keeps thin, dim text on black.
private struct LockScreenWorkout: View {
    let state: WorkoutLockScreenState
    let stale: Bool
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(state.paused ? "Paused" : state.timer == nil ? "Workout" : restDone ? "Rest done" : "Rest",
                          systemImage: state.paused ? "pause.fill" : "dumbbell.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(dimmed ? Color.panelMuted : .panelPurple)
                    WorkoutDetails(state: state)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                WorkoutActivityTimer(state: state, stale: stale, large: true)
            }
            if state.canControlRest && !dimmed { RestControls(state: state) }
        }
        .padding(14)
        .foregroundStyle(dimmed ? Color.panelDim : .white)
    }

    private var restDone: Bool { state.restIsDone(stale: stale) }
}

private struct WorkoutDetails: View {
    let state: WorkoutLockScreenState

    var body: some View {
        if let name = state.routineName {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.nextExerciseName ?? name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 4) {
                    if state.nextExerciseName != nil { Text(name).lineLimit(1) }
                    // The count matters more than the end of a long routine name.
                    if let sets = state.completedSets { Text("\(sets) logged").monospacedDigit().fixedSize().layoutPriority(1) }
                }
                .font(.caption).opacity(0.75)
            }
            .privacySensitive()
        }
    }
}

private struct RestControls: View {
    let state: WorkoutLockScreenState

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: WorkoutRestIntent(.extend, state: state)) { Text("+15 sec").frame(maxWidth: .infinity) }
                .accessibilityLabel("Add 15 seconds to rest")
            Button(intent: WorkoutRestIntent(.skip, state: state)) { Text("Skip").frame(maxWidth: .infinity) }
                .accessibilityLabel("Skip rest")
            Button(intent: WorkoutRestIntent(.restart, state: state)) { Text("Restart").frame(maxWidth: .infinity) }
                .accessibilityLabel("Restart rest")
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 4))
        .tint(Color.panelPurple)
    }
}

private struct WorkoutActivityTimer: View {
    let state: WorkoutLockScreenState
    var stale = false
    var large = false

    private var font: Font { large ? .system(size: 38, weight: .semibold) : .caption.weight(.semibold) }

    var body: some View {
        if state.restIsDone(stale: stale) {
            Image(systemName: "checkmark").font(font).accessibilityLabel("Rest done")
        } else if let deadline = state.timer?.deadline {
            let now = Date()
            Text(timerInterval: now...max(now, deadline), countsDown: true)
                .monospacedDigit().font(font).lineLimit(1).minimumScaleFactor(0.6).multilineTextAlignment(.trailing)
                // A running timer asks for all the width it can get.
                .frame(maxWidth: large ? 116 : nil, alignment: .trailing)
        } else if let seconds = state.timer?.pausedSecondsRemaining {
            Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond)).monospacedDigit().font(font)
                .accessibilityLabel("Paused rest, \(seconds) seconds remaining")
        } else if state.paused {
            Image(systemName: "pause.fill").font(font).accessibilityLabel("Workout paused")
        }
    }
}
