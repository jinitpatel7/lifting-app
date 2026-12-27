import SwiftUI

/// Every set of the workout, grouped by exercise. Tapping a group opens it.
struct LoggerTrack: View {
    let exercises: [WorkoutExerciseLog]
    let current: UUID?
    let row: UUID?
    let name: (UUID) -> String
    let select: (UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var pulse = false

    var body: some View {
        GeometryReader { geometry in
            let gap = 7.0, total = Double(exercises.reduce(0) { $0 + max(1, $1.rows.count) })
            let width = max(1, geometry.size.width - gap * Double(max(0, exercises.count - 1)))
            HStack(spacing: gap) {
                ForEach(exercises) { exercise in
                    Button { select(exercise.id) } label: { ticks(exercise) }
                        .buttonStyle(.plain)
                        .frame(width: width * Double(max(1, exercise.rows.count)) / max(1, total))
                        .accessibilityLabel("\(name(exercise.id)), \(exercise.completed) of \(exercise.rows.count) sets done")
                        .accessibilityAddTraits(exercise.id == current ? .isSelected : [])
                }
            }
        }
        .frame(height: 44)
        .accessibilityElement(children: .contain).accessibilityLabel("Exercises")
        .onAppear { if !calm { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true } } }
    }

    private func ticks(_ exercise: WorkoutExerciseLog) -> some View {
        HStack(spacing: 2) {
            ForEach(exercise.rows) { set in
                Rectangle().fill(set.status == .completed ? Palette.mark : set.status == .skipped ? .clear : Palette.strong)
                    .overlay {
                        if set.id == row { Rectangle().strokeBorder(Palette.accent, lineWidth: 2).opacity(pulse ? 0.35 : 1) }
                        else if set.status == .skipped { Rectangle().strokeBorder(Palette.line, style: StrokeStyle(lineWidth: 1, dash: [2, 2])) }
                    }
            }
            if exercise.rows.isEmpty { Rectangle().fill(Palette.strong) }
        }
        .frame(height: 13).frame(maxWidth: .infinity, minHeight: 44)
        .overlay(alignment: .bottom) { Rectangle().fill(exercise.id == current ? Palette.accent : .clear).frame(height: 2) }
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.25), value: exercise.rows)
    }
}

/// The rest countdown. It reads the saved start time, so it stays right after the app closes.
struct LoggerRest: View {
    let session: WorkoutSession
    let log: WorkoutLog
    let rest: WorkoutRest
    let change: (WorkoutLogChange) -> Void

    private struct Countdown: Equatable { let start: Date; let extra: TimeInterval; let paused: Date? }

    var body: some View {
        let paused = log.clock?.pausedAt != nil
        HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                dial(rest.remaining(active: session.workoutTimes(at: context.date, clock: log.clock).active))
            }
            if !paused {
                Button("+15s") { change(.extendRest) }.buttonStyle(SecondaryButton(fullWidth: true)).accessibilityLabel("Add 15 seconds of rest")
                Button("Restart") { change(.restartRest) }.buttonStyle(SecondaryButton(fullWidth: true)).accessibilityLabel("Restart rest")
            }
            Button("Skip rest") { change(.skipRest) }.buttonStyle(SecondaryButton(fullWidth: true))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .task(id: Countdown(start: rest.countdownStartedAt, extra: rest.extensionSeconds, paused: log.clock?.pausedAt)) {
            let left = rest.remaining(active: session.workoutTimes(at: Date(), clock: log.clock).active)
            guard !paused, left > 0 else { return }
            // Counts the last three seconds, then calls the next set.
            let ticks = min(3, left - 1)
            guard (try? await Task.sleep(for: .seconds(left - ticks))) != nil else { return }
            for _ in 0..<ticks {
                Haptics.play(.tick)
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            }
            Haptics.play(.restOver)
        }
    }

    private func dial(_ left: Int) -> some View {
        let total = max(1, Double(rest.targetSeconds) + rest.extensionSeconds)
        return ZStack {
            Circle().stroke(Palette.strong, lineWidth: 4)
            Circle().trim(from: 0, to: min(1, Double(left) / total)).stroke(Palette.accent, lineWidth: 4).rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.5), value: left)
            Text(left == 0 ? "Ready" : workoutClockText(left)).font(.footnote.weight(.medium)).foregroundStyle(Palette.ink).monospacedDigit()
                .minimumScaleFactor(0.6).padding(6)
        }
        .frame(width: 58, height: 58).padding(2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest, \(rest.rule.lowercased())").accessibilityValue(left == 0 ? "Ready" : workoutClockText(left))
    }
}
