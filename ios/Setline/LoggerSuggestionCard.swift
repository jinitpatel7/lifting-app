import SwiftUI

/// One line above the sets: what to aim for, the recent trend, and a button that fills it in.
struct LoggerSuggestionCard: View {
    let model: TrainingModel
    let session: WorkoutSession
    let version: RoutineVersion
    let entry: PlannedExercise
    let exercise: WorkoutExerciseLog
    let unit: WeightUnit
    @Binding var why: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var advice: LoggerSuggestion?
    @State private var trend: [Double] = []
    @State private var reviewing = false

    var body: some View {
        VStack(spacing: 0) {
            if let advice, let headline = advice.headline { card(advice, headline: headline) }
        }
        // Worked out once per exercise. Finished workouts and rules do not change while logging, except through the sheet below.
        .onChange(of: entry.id, initial: true) { refresh() }
        .sheet(isPresented: $reviewing, onDismiss: refresh) { ProgressionSheet(model: model, unit: unit, routineID: version.routineID) }
    }

    private func refresh() {
        guard let planned = version.exercises.first(where: { $0.id == entry.id && $0.variant.key == entry.variant.key }) else { advice = nil; return }
        advice = LoggerSuggestion(planned, in: version, records: model.records)
        trend = TrainingStats.strength(model.records, filter: HistoryFilter(exerciseID: entry.variant.exercise.id)).first?.points.suffix(8).map(\.value) ?? []
    }

    private func card(_ advice: LoggerSuggestion, headline: SetPrescription) -> some View {
        let advancing = advice.suggestion.action == .advance
        let brief = LoggerText.plan(headline, entry.variant.measurement, unit: unit, details: false)
        let target = advice.extraSets != 0 ? "\(advice.targets.count) sets of \(brief)" : brief
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(mark(advice.suggestion.action).0).font(.headline).foregroundStyle(advancing ? .white : Palette.ink)
                    .frame(width: 34, height: 34).background(advancing ? Palette.action : Palette.strong).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(mark(advice.suggestion.action).1 + (advice.onlySet.map { " on set \($0)" } ?? "")).font(.caption).foregroundStyle(Palette.muted)
                    Text(target).font(.headline).foregroundStyle(Palette.ink).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if !offers(advice), !typeSize.isAccessibilitySize { Sparkline(values: trend, label: "Estimated 1RM, last \(trend.count) workouts") }
                action(advice, target: target)
                Button { withAnimation(.easeOut(duration: 0.2)) { why.toggle() } } label: {
                    Image(systemName: why ? "chevron.up" : "info.circle").font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.purple)
                        .frame(width: 36, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Why").accessibilityValue(why ? "Expanded" : "Collapsed")
            }
            if why { reason(advice) }
        }
        .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 6)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: panelRadius))
        .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(advancing ? Palette.mark : Palette.border).allowsHitTesting(false) }
    }

    /// The trend gives way to the button on a phone.
    private func offers(_ advice: LoggerSuggestion) -> Bool {
        advice.hasChanges && exercise.rows.contains { $0.status == .pending && $0.purpose == .working }
    }

    @ViewBuilder private func action(_ advice: LoggerSuggestion, target: String) -> some View {
        if offers(advice) {
            if advice.isApplied(to: exercise, unit: unit) { Text("In use").font(.caption).foregroundStyle(Palette.muted) }
            else {
                Button("Use") { apply(advice) }.buttonStyle(SecondaryButton())
                    .accessibilityLabel("Use \(target) for \(entry.variant.exercise.name)")
            }
        }
    }

    private func reason(_ advice: LoggerSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Hint([advice.suggestion.reason, advice.suggestion.warning, usual.map { "Your usual first set: \($0)." }].compactMap { $0 }.joined(separator: " "))
            Button(advice.hasChanges ? "Save to routine or change rule" : "Progression rule") { reviewing = true }.buttonStyle(SecondaryButton())
        }
        .padding(.top, 6).padding(.trailing, 6).padding(.bottom, 4)
    }

    private var usual: String? {
        guard let forecast = session.performanceForecasts?.last(where: { $0.slotID == entry.id && $0.variant == entry.variant.key }), forecast.status == .ready else { return nil }
        return ForecastDimension.allCases.compactMap { metric in
            forecast.ranges[metric].map { range in
                let low = metric.value(range.low, unit: unit, includeUnit: false), high = metric.value(range.high, unit: unit, includeUnit: false)
                return low == high ? metric.value(range.low, unit: unit) : "\(low)–\(metric.value(range.high, unit: unit))"
            }
        }.joined(separator: " × ")
    }

    private func mark(_ action: ProgressionSuggestion.Action) -> (String, String) {
        switch action {
        case .advance: ("↑", "Step up")
        case .adjust: ("↓", "Ease off")
        case .hold: ("=", "Repeat")
        case .learning, .off: ("○", "Finding your baseline")
        }
    }

    private func apply(_ advice: LoggerSuggestion) {
        func current() -> WorkoutExerciseLog? { model.records.activeSession?.workoutLog?.exercises.first { $0.id == exercise.id } }
        let working = exercise.rows.filter { $0.purpose == .working }
        if working.count == advice.planned.count {
            if advice.extraSets > 0 { model.logChange(session.id, .addSet(exercise.id, .working)) }
            if advice.extraSets < 0, let last = working.last, last.status == .pending { model.logChange(session.id, .removeSet(exercise.id, last.id)) }
        }
        if let now = current() { for edit in advice.fill(now, unit: unit) { model.logChange(session.id, edit) } }
    }
}
