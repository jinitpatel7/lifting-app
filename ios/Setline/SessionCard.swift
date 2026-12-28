import SwiftUI

enum SessionAction { case edit, compare, `repeat`, resume, energy, photos, share, delete }

struct SessionTile {
    let label: String
    let value: String
    let suffix: String
    init(_ label: String, _ value: String, suffix: String = "") { self.label = label; self.value = value; self.suffix = suffix }
}

/// Compact readings with hairlines, for use inside a card.
struct SessionTiles: View {
    let items: [SessionTile]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let columns = size.isAccessibilitySize ? 1 : items.count == 3 ? 3 : min(2, items.count)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: max(1, columns)), spacing: 1) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label).font(.caption).foregroundStyle(Palette.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(item.value).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                        if !item.suffix.isEmpty { Text(item.suffix).font(.footnote).foregroundStyle(Palette.muted) }
                    }.lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, 12).padding(.vertical, 9).background(Palette.surface)
                .accessibilityElement(children: .combine)
            }
        }
        .background(Palette.border).surface()
    }
}

/// One workout on the selected day.
struct SessionCard: View {
    let model: TrainingModel
    let session: WorkoutSession
    let unit: WeightUnit
    let act: (SessionAction) -> Void

    var body: some View {
        let status = session.historyStatus
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                CardHeading(title: session.plan.name)
                Spacer(minLength: 8)
                Text(status.rawValue).font(.footnote.weight(.medium)).foregroundStyle(status == .completed ? Palette.muted : Palette.accent)
            }
            SessionTiles(items: tiles)
            if let notes = session.workoutLog?.notes, !notes.isEmpty { SessionNote(notes) }
            VStack(spacing: 0) {
                ForEach(session.plan.exercises) { SessionExercise(session: session, row: $0, unit: unit) }
            }
            actions
            if session.completedAt != nil { LiftDisclosure(title: "More") { SessionMore(model: model, session: session, unit: unit, act: act) } }
        }
        .panel()
    }

    private var tiles: [SessionTile] {
        let metrics = WorkoutHistory.metrics(session), planned = WorkoutAnalytics.plannedCounts(session.routineSnapshot).working
        var result = [SessionTile("Working sets", "\(WorkoutAnalytics.completedCounts(session).working)", suffix: planned > 0 ? "/\(planned)" : ""),
            SessionTile("Time", metrics.duration.map { workoutClockText(Int($0)) } ?? "––"),
            SessionTile("Volume", metrics.volume.map { unit.total($0) } ?? "––", suffix: metrics.volume == nil ? "" : unit.rawValue)]
        if session.completedAt != nil, case .available(let score) = assessment.availability { result.append(SessionTile("Score", "\(score)", suffix: "/100")) }
        return result
    }

    private var assessment: WorkoutScoreAssessment { PrescribedWorkoutScore.assessment(session, weights: model.records.scoreWeights ?? WorkoutScoreWeights()) }

    private var actions: some View {
        FlowLayout {
            if session.completedAt != nil {
                Button("Edit workout") { act(.edit) }.buttonStyle(SecondaryButton())
                Button("Compare sessions") { act(.compare) }.buttonStyle(SecondaryButton())
                if model.records.activeSession == nil { Button("Repeat workout") { act(.repeat) }.buttonStyle(SecondaryButton()) }
            } else {
                Button("Resume workout") { act(.resume) }.buttonStyle(PrimaryButton())
            }
        }
    }
}

struct SessionNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Palette.text).padding(.leading, 11)
            .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 2) }
    }
}

/// Each set is one chip. A dashed outline means the set was skipped or fell short of the planned reps. Tap for the plan and rest.
struct SessionExercise: View {
    let session: WorkoutSession
    let row: PlannedExercise
    let unit: WeightUnit
    @State private var open = liftDetailsOpen

    var body: some View {
        let sets = session.historyRows(for: row)
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(row.variant.exercise.name).font(.callout.weight(.medium)).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    if sets.contains(where: { $0.result != nil }) { FlowLayout(spacing: 5) { ForEach(sets) { SessionChip(set: $0, unit: unit) } } }
                    else { Hint("No sets logged") }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel(([row.variant.exercise.name] + sets.map { detail($0) }).joined(separator: ". "))
            .accessibilityHint(open ? "Hides set details" : "Shows set details")
            if open { details(sets) }
            if let notes = session.workoutLog?.exercises.first(where: { $0.id == row.id })?.notes, !notes.isEmpty { SessionNote(notes) }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    /// Only what the chips leave out: the plan, the effort and the rest.
    private func details(_ sets: [HistorySet]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.historyEquipmentName).foregroundStyle(Palette.muted)
            ForEach(sets) { set in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(set.purpose == .warmUp ? "Warm-up" : "Set \(set.order)").foregroundStyle(Palette.muted)
                    Text(set.prescription.map { "Plan " + $0.sessionBrief(row, unit: unit) } ?? "No plan")
                    Spacer(minLength: 6)
                    Text(extras(set)).foregroundStyle(Palette.ink).multilineTextAlignment(.trailing)
                }
            }
        }
        .font(.footnote).monospacedDigit().foregroundStyle(Palette.text).accessibilityHidden(true)
    }

    private func extras(_ set: HistorySet) -> String {
        guard let result = set.result else { return set.status == .skipped ? "Skipped" : "Not done" }
        let effort = result.effortOutcome == .failure ? "To failure" : result.actualRIR.map { "Did RIR \($0)" } ?? result.actualRPE.map { "Did RPE \($0.formatted())" }
        return [effort, result.restSummary].compactMap { $0 }.joined(separator: " · ")
    }

    private func detail(_ set: HistorySet) -> String {
        let name = set.purpose == .warmUp ? "Warm-up" : "Set \(set.order)"
        let result = set.result.map { $0.summary(unit: unit, measurement: row.variant.measurement, fractionDigits: 0...1) } ?? (set.status == .skipped ? "skipped" : "not done")
        return [name, result, set.prescription.map { "planned " + $0.sessionBrief(row, unit: unit) }, set.result?.restSummary].compactMap { $0 }.joined(separator: ", ")
    }
}

private struct SessionChip: View {
    let set: HistorySet
    let unit: WeightUnit

    var body: some View {
        let hollow = set.result == nil || short, shape = RoundedRectangle(cornerRadius: 2)
        Text(set.result.map { $0.sessionBrief(unit: unit) } ?? (set.status == .skipped ? "Skipped" : "Not done"))
            .font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(hollow || set.purpose == .warmUp ? Palette.text : Palette.ink)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(hollow ? .clear : set.purpose == .warmUp ? Palette.strong : Palette.lavender, in: shape)
            .overlay { if hollow { shape.strokeBorder(Palette.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 2])) } }
    }

    private var short: Bool {
        guard let minimum = set.prescription?.reps?.minimum else { return false }
        switch set.result?.repetitions {
        case .total(let count), .perSide(let count): return count < minimum
        case .separateSides(let left, let right): return min(left, right) < minimum
        case nil: return false
        }
    }
}

extension SetAmount {
    func sessionBrief(unit: WeightUnit) -> String {
        switch self {
        case .weight(let mass): unit.liftLoad(mass.kilograms)
        case .addedLoad(let mass): "\(unit.liftLoad(mass.kilograms)) added"
        case .assistance(let mass): "\(unit.liftLoad(mass.kilograms)) assistance"
        case .durationSeconds(let seconds): "\(seconds.formatted())s"
        case .distanceMeters(let meters): "\(meters.formatted()) m"
        case .machineSetting(let setting): "Setting \(setting)"
        }
    }
}

extension PerformedSet {
    /// A finished set on one short line, such as "225 lb × 6".
    func sessionBrief(unit: WeightUnit) -> String {
        let load = [amount, rightAmount].compactMap { $0?.sessionBrief(unit: unit) }.joined(separator: " / ")
        let reps: String? = switch repetitions {
        case .total(let count), .perSide(let count): "\(count)"
        case .separateSides(let left, let right): "\(left)/\(right)"
        case nil: nil
        }
        guard let reps else { return load }
        return load.isEmpty ? "\(reps) reps" : "\(load) × \(reps)"
    }
}

extension SetPrescription {
    /// One set on one short line, such as "225 lb × 5–6".
    func sessionBrief(_ row: PlannedExercise, unit: WeightUnit) -> String {
        let side = (row.variant.measurement.repCounting ?? .total) == .total ? "" : " a side"
        let load = target?.sessionBrief(unit: unit), count = reps.map { $0.label + side }
        let work = load.flatMap { load in count.map { "\(load) × \($0)" } } ?? load ?? count.map { $0 + " reps" }
        let aim: String? = switch effort {
        case .rpe(let value): "RPE \(value.formatted())"
        case .failure: "to failure"
        case nil: repsInReserve.map { "RIR \($0)" }
        }
        return [work, structure == .straight ? nil : structure?.rawValue.lowercased(), amrap == true ? "AMRAP" : nil, aim].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct SessionMore: View {
    let model: TrainingModel
    let session: WorkoutSession
    let unit: WeightUnit
    let act: (SessionAction) -> Void
    @State private var deleting = false

    var body: some View {
        let photos = model.records.photos.filter { $0.subject == .session(session.id) }
        VStack(alignment: .leading, spacing: 14) {
            SessionScore(assessment: PrescribedWorkoutScore.assessment(session, weights: model.records.scoreWeights ?? WorkoutScoreWeights()))
            if let ended = session.completedAt, session.manualDurationKnown != false, session.workoutLog != nil {
                let time = session.workoutTimes(at: ended, clock: session.workoutLog?.clock)
                Hint("Active \(workoutClockText(Int(time.active)))" + (time.paused >= 1 ? ", paused \(workoutClockText(Int(time.paused)))" : ""))
            }
            WorkoutEnergySummary(session: session, records: model.records) { act(.energy) }
            VStack(alignment: .leading, spacing: 8) {
                Text("Progress photos").font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                ProgressPhotoCollection(model: model, photos: photos)
                Button("Link workout photos") { act(.photos) }.buttonStyle(SecondaryButton())
            }
            if session.routineSnapshot.revision > 0 {
                LiftDisclosure(title: "Original plan, version \(session.routineSnapshot.revision)") {
                    VStack(alignment: .leading, spacing: 10) { RoutinePlanRows(version: session.routineSnapshot, unit: unit) }
                }
            }
            WorkoutForecastArchive(session: session, unit: unit)
            Button { act(.share) } label: { Label("Share workout summary", systemImage: "square.and.arrow.up") }.buttonStyle(SecondaryButton())
            Button(role: .destructive) { deleting = true } label: {
                Label("Delete workout", systemImage: "trash").font(.subheadline.weight(.medium)).foregroundStyle(Palette.red)
                    .padding(.horizontal, 12).frame(minHeight: 44).background(Palette.redSoft, in: RoundedRectangle(cornerRadius: panelRadius)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .confirmationDialog("Delete \(session.plan.name) from \(session.localDate.formatted(.dateTime.month(.abbreviated).day().year()))?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) { act(.delete) }
            } message: { if !photos.isEmpty { Text("Its photos stay linked to the day.") } }
        }
    }
}

/// Where the score came from, one bar per part.
private struct SessionScore: View {
    let assessment: WorkoutScoreAssessment

    var body: some View {
        switch assessment.availability {
        case .unavailable(let reason): Hint(reason)
        case .available(let score):
            VStack(alignment: .leading, spacing: 10) {
                Text("Workout score \(score) / 100").font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                ForEach(assessment.components.filter { $0.points != nil }) { part in
                    let points = part.points ?? 0
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(part.name).foregroundStyle(Palette.text)
                            Spacer(minLength: 8)
                            Text("\(points.formatted(.number.precision(.fractionLength(0))))/\(part.maximumPoints.formatted(.number.precision(.fractionLength(0))))").foregroundStyle(Palette.muted).monospacedDigit()
                        }.font(.footnote)
                        GoalTrack(fraction: part.maximumPoints > 0 ? points / part.maximumPoints : 0)
                    }
                    .accessibilityElement(children: .combine).accessibilityHint(part.detail)
                }
            }
        }
    }
}
