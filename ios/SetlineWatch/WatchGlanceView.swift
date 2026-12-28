import SwiftUI

/// The Always On face of a workout: thin, dim text on pure black, with nothing to tap.
struct WatchGlanceView: View {
    let workout: WorkoutCompanionWorkout
    let unit: WeightUnit

    // Dark Palette values from the iPhone app, which the Watch doesn't compile.
    private static let purple = Color(red: 0xA6 / 255, green: 0x8C / 255, blue: 1)
    private static let text = Color(red: 0xD5 / 255, green: 0xDD / 255, blue: 0xD6 / 255)
    private static let muted = Color(red: 0x93 / 255, green: 0xA1 / 255, blue: 0x99 / 255)
    private static let track = Color(red: 0x2B / 255, green: 0x37 / 255, blue: 0x30 / 255)

    var body: some View {
        // One redraw when rest runs out. The clocks below are system timers, which tick by themselves when dimmed.
        TimelineView(.explicit([.distantPast] + [workout.timer?.deadline].compactMap { $0 })) { context in
            content(WorkoutGlance(workout, now: max(context.date, Date())))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }

    private func content(_ glance: WorkoutGlance) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            status(glance)
            Spacer(minLength: 4)
            if let next = workout.nextSet {
                Text(next.exerciseName).font(.headline).foregroundStyle(Self.text).lineLimit(2).minimumScaleFactor(0.8)
                if let target = next.targetText(unit: unit) {
                    Text(target).font(.subheadline).foregroundStyle(Self.muted).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 6)
            sets
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .transaction { $0.animation = nil }
    }

    @ViewBuilder private func status(_ glance: WorkoutGlance) -> some View {
        switch glance {
        case .rest(let deadline):
            label("Rest", "timer")
            clock(Text(timerInterval: Date()...max(Date(), deadline), countsDown: true))
        case .restDone(let deadline):
            label("Rest done", "checkmark")
            clock(Text(timerInterval: deadline...Date.distantFuture, countsDown: false))
        case .working(let start):
            label("Workout", "dumbbell.fill")
            clock(Text(timerInterval: start...Date.distantFuture, countsDown: false))
        case .paused(let seconds):
            label("Paused", "pause.fill")
            if let seconds { clock(Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond))) }
        }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.caption.weight(.medium)).foregroundStyle(Self.muted)
    }

    private func clock(_ text: Text) -> some View {
        text.font(.system(size: 46, weight: .medium)).foregroundStyle(Self.purple)
            .lineLimit(1).minimumScaleFactor(0.5)
    }

    private var sets: some View {
        let total = workout.completedSets + workout.pendingSets
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Self.track)
                    Rectangle().fill(Self.purple.opacity(0.7))
                        .frame(width: total > 0 ? space.size.width * CGFloat(workout.completedSets) / CGFloat(total) : 0)
                }
            }
            .frame(height: 3)
            HStack {
                Text("\(workout.completedSets) done")
                Spacer()
                Text("\(workout.pendingSets) left")
            }
            .font(.caption2).foregroundStyle(Self.muted)
        }
        .accessibilityElement(children: .combine)
    }
}
