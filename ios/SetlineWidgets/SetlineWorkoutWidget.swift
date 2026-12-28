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
                    // The island's round corners cut into anything drawn right at its edges.
                    WorkoutHeading(state: context.state, stale: context.isStale).padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutActivityTimer(state: context.state, stale: context.isStale).padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        WorkoutControls(state: context.state)
                    }
                    .padding(.horizontal, 12).padding(.bottom, 4)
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
    static let panelFill = Color(red: 0x2A / 255, green: 0x26 / 255, blue: 0x3A / 255)
    static let panelDim = Color(red: 0xA8 / 255, green: 0xB2 / 255, blue: 0xAC / 255)
}

/// Reads at arm's length and fits the Lock Screen's 160 point limit with every control showing.
/// On the Always On display it drops the controls and keeps thin, dim text on black.
private struct LockScreenWorkout: View {
    let state: WorkoutLockScreenState
    let stale: Bool
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                WorkoutHeading(state: state, stale: stale, dimmed: dimmed)
                WorkoutActivityTimer(state: state, stale: stale, large: true)
            }
            if !dimmed { WorkoutControls(state: state) }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .foregroundStyle(dimmed ? Color.panelDim : .white)
    }
}

private struct WorkoutHeading: View {
    let state: WorkoutLockScreenState
    let stale: Bool
    var dimmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(status, systemImage: state.paused ? "pause.fill" : "dumbbell.fill")
                .font(.caption.weight(.semibold)).lineLimit(1)
                .foregroundStyle(dimmed ? Color.panelMuted : .panelPurple)
            if let name = state.nextExerciseName ?? state.routineName {
                Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.75).privacySensitive()
            }
            // The steppers show the target when the screen is awake.
            if dimmed, let set = state.nextSet {
                Text([set.position, set.amount?.text, set.reps?.text].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).lineLimit(1).monospacedDigit().foregroundStyle(Color.panelMuted).privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var status: String {
        let phase = state.paused ? "Paused" : state.timer == nil ? nil : state.restIsDone(stale: stale) ? "Rest done" : "Rest"
        let position = dimmed ? nil : state.nextSet?.position
        let parts = [phase, position].compactMap { $0 }
        return parts.isEmpty ? "Workout" : parts.joined(separator: " · ")
    }
}

/// Adjust the next set and log it. Logging stays available during rest, because iOS may not redraw the activity
/// when the timer runs out.
private struct WorkoutControls: View {
    let state: WorkoutLockScreenState

    var body: some View {
        if state.paused {
            HStack(spacing: 6) { main("Resume", "play.fill", .resume, state.sessionID) }
        } else {
            if let set = state.nextSet, set.amount != nil || set.reps != nil {
                HStack(spacing: 6) {
                    if let amount = set.amount { stepper(amount, "load", .lowerAmount, .raiseAmount, set.id) }
                    if let reps = set.reps { stepper(reps, "reps", .lowerReps, .raiseReps, set.id) }
                }
                .privacySensitive()
            }
            HStack(spacing: 6) {
                if let undo = state.undoID { icon("arrow.uturn.backward", "Undo last set", .undo, undo) }
                if let set = state.nextSet, set.canPostpone { icon("arrow.down.to.line", "Do this exercise later", .later, set.id) }
                if state.canControlRest, let rest = state.restID {
                    side("+15", "Add 15 seconds to rest", .extendRest, rest)
                    side("End", "End rest", .endRest, rest)
                }
                if let set = state.nextSet {
                    if set.canLog { main("Log set", "checkmark", .log, set.id) }
                    else { open("Enter set") }
                } else {
                    open("Open workout")
                }
            }
        }
    }

    private func tap(_ action: WorkoutLockAction, _ target: UUID, @ViewBuilder label: () -> some View) -> some View {
        Button(intent: WorkoutControlIntent(action, workout: state.sessionID, target: target), label: label).buttonStyle(.plain)
    }

    private func stepper(_ value: WorkoutLockValue, _ name: String, _ lower: WorkoutLockAction, _ raise: WorkoutLockAction, _ set: UUID) -> some View {
        HStack(spacing: 0) {
            tap(lower, set) { step("minus") }.disabled(!value.canLower).opacity(value.canLower ? 1 : 0.35).accessibilityLabel("Lower \(name)")
            Text(value.text).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
            tap(raise, set) { step("plus") }.disabled(!value.canRaise).opacity(value.canRaise ? 1 : 0.35).accessibilityLabel("Raise \(name)")
        }
        .frame(height: controlHeight)
        .background(Color.panelFill, in: shape)
    }

    private func step(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Color.panelPurple)
            .frame(width: 40, height: controlHeight).contentShape(Rectangle())
    }

    private func icon(_ symbol: String, _ label: String, _ action: WorkoutLockAction, _ target: UUID) -> some View {
        tap(action, target) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Color.panelPurple)
                .frame(width: 40, height: controlHeight).background(Color.panelFill, in: shape).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func side(_ title: String, _ label: String, _ action: WorkoutLockAction, _ target: UUID) -> some View {
        tap(action, target) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.panelPurple)
                .frame(width: 48, height: controlHeight).background(Color.panelFill, in: shape).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func main(_ title: String, _ symbol: String, _ action: WorkoutLockAction, _ target: UUID) -> some View {
        tap(action, target) { bar(title, symbol) }
    }

    private func open(_ title: String) -> some View { Link(destination: state.openURL) { bar(title, "arrow.up.right") } }

    private func bar(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.bold)).lineLimit(1).foregroundStyle(.black)
            .frame(maxWidth: .infinity).frame(height: controlHeight).background(Color.panelPurple, in: shape).contentShape(Rectangle())
    }

    private var controlHeight: CGFloat { 38 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 4) }
}

private struct WorkoutActivityTimer: View {
    let state: WorkoutLockScreenState
    var stale = false
    var large = false

    private var font: Font { large ? .system(size: 34, weight: .semibold) : .caption.weight(.semibold) }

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
