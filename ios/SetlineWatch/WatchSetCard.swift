import SwiftUI
import WatchKit

private let watchPurple = Color(red: 0xBB / 255, green: 0xA7 / 255, blue: 1)
private let watchFill = Color(red: 0x2A / 255, green: 0x26 / 255, blue: 0x3A / 255)
private let watchShape = RoundedRectangle(cornerRadius: 6)

private struct WatchBar: ButtonStyle {
    var main = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(main ? .black : watchPurple)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(main ? watchPurple : watchFill, in: watchShape)
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// The running rest, with the two changes people make mid-set.
struct WatchRestCard: View {
    let timer: WorkoutCompanionTimer
    let waiting: Bool
    let submit: (WorkoutRestAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // One redraw when rest runs out. The clock ticks by itself.
            TimelineView(.explicit([.distantPast] + [timer.deadline].compactMap { $0 })) { context in
                if let deadline = timer.deadline {
                    let now = max(context.date, Date()), done = deadline <= now
                    HStack(alignment: .firstTextBaseline) {
                        Text(done ? "Rest done" : "Rest").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Spacer()
                        Text(timerInterval: done ? deadline...Date.distantFuture : now...deadline, countsDown: !done)
                            .font(.title2.weight(.semibold)).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(watchPurple)
                    }
                }
            }
            HStack(spacing: 6) {
                Button("+15 s") { submit(.extend) }.buttonStyle(WatchBar(main: false)).accessibilityLabel("Add 15 seconds to rest")
                Button("End rest") { submit(.skip) }.buttonStyle(WatchBar(main: false))
            }
            .disabled(waiting)
        }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
    }
}

/// The next set, adjusted with two steppers and logged with one tap.
struct WatchSetCard: View {
    let set: WorkoutCompanionSet
    let waiting: Bool
    let log: (WorkoutSetInput) -> Void
    @State private var input: WorkoutSetInput

    init(set: WorkoutCompanionSet, unit: WeightUnit, waiting: Bool, log: @escaping (WorkoutSetInput) -> Void) {
        self.set = set
        self.waiting = waiting
        self.log = log
        _input = State(initialValue: set.suggested ?? set.row.input ?? WorkoutSetInput(unit: unit, prescription: set.row.prescription))
    }

    static func identity(_ set: WorkoutCompanionSet) -> String {
        let input = set.suggested ?? set.row.input
        return [set.id.uuidString, input?.amount, input?.reps, input?.rightAmount, input?.rightReps, input?.unit.rawValue]
            .map { $0 ?? "" }.joined(separator: "|")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(set.position ?? "Next set").font(.caption.weight(.medium)).foregroundStyle(watchPurple)
                Text(set.exerciseName).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            }
            if let text = input.amountText(set.measurement) { stepper(text, "load", .amount) }
            if let text = input.repsText(set.measurement) { stepper(text, "reps", .reps) }
            Button("Log set", systemImage: "checkmark") { log(input) }
                .buttonStyle(WatchBar()).disabled(waiting || !set.measurement.accepts(input))
        }
        .sensoryFeedback(.selection, trigger: input)
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
    }

    private var variant: ExerciseVariant {
        ExerciseVariant(exercise: Exercise(name: set.exerciseName), equipment: nil, measurement: set.measurement)
    }

    private func stepper(_ text: String, _ name: String, _ field: LoggerField) -> some View {
        HStack(spacing: 0) {
            step("minus", "Lower \(name)", field, -1)
            Text(text).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            step("plus", "Raise \(name)", field, 1)
        }
        .frame(height: 42).background(watchFill, in: watchShape)
    }

    private func step(_ symbol: String, _ label: String, _ field: LoggerField, _ direction: Double) -> some View {
        let next = input.steppedBoth(field, by: direction, variant: variant, profile: nil)
        return Button { if let next { input = next } } label: {
            Image(systemName: symbol).font(.headline).foregroundStyle(watchPurple).frame(width: 46, height: 42).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(next == nil || waiting).opacity(next == nil ? 0.35 : 1).accessibilityLabel(label)
    }
}
