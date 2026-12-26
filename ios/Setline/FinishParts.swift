import SwiftUI

/// New records with a burst behind the heading.
struct FinishRecords: View {
    let records: [PersonalRecord]
    let unit: WeightUnit
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var landed = false
    @State private var burst = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(records.count == 1 ? "New record" : "\(records.count) new records", systemImage: "trophy.fill")
                .font(.title2.weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            RecordList(records: records, unit: unit, limit: 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background {
            ZStack {
                Palette.lavender
                if !calm {
                    ForEach(0..<14, id: \.self) { index in
                        let angle = Double(index) / 14 * 2 * .pi
                        Rectangle().fill(Palette.mark).frame(width: 7, height: 15)
                            .rotationEffect(.radians(angle + (burst ? 1.6 : 0)))
                            .offset(x: burst ? cos(angle) * 170 : 0, y: burst ? sin(angle) * 130 : 0)
                            .opacity(burst ? 0 : landed ? 1 : 0)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: panelRadius))
        .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.mark).allowsHitTesting(false) }
        .scaleEffect(landed || calm ? 1 : 0.9)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { landed = true }
            withAnimation(.easeOut(duration: 0.9).delay(0.2)) { burst = true }
        }
        .sensoryFeedback(.success, trigger: landed)
    }
}

struct FinishTiles: View {
    let session: WorkoutSession
    let unit: WeightUnit
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let metrics = WorkoutHistory.metrics(session)
        let planned = WorkoutAnalytics.plannedCounts(session.routineSnapshot, filter: HistoryFilter()).working
        let done = WorkoutAnalytics.completedCounts(session, filter: HistoryFilter()).working
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
        layout {
            ReadingTile(label: "Working sets", value: "\(done)", suffix: planned > 0 ? "/\(planned)" : "")
            ReadingTile(label: "Time", value: metrics.duration.map { workoutClockText(Int($0)) } ?? "––")
            ReadingTile(label: "Volume", value: metrics.volume.map(unit.total) ?? "––", suffix: metrics.volume == nil ? "" : unit.rawValue)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Palette.border).surface()
    }
}

/// Points earned for each part of the score.
struct FinishScoreParts: View {
    let parts: [WorkoutScoreAssessment.Component]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(parts.filter { $0.points != nil }) { part in
                let points = part.points ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(part.name)
                        Spacer(minLength: 8)
                        Text("\(points.formatted(.number.precision(.fractionLength(0))))/\(part.maximumPoints.formatted(.number.precision(.fractionLength(0))))")
                            .foregroundStyle(Palette.ink).fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.footnote)
                    GoalTrack(fraction: part.maximumPoints > 0 ? points / part.maximumPoints : 0)
                }
                .accessibilityElement(children: .combine).accessibilityHint(part.detail)
            }
        }
    }
}

/// One lift's top set and its change since last time.
struct FinishMoveRow: View {
    let change: LiftChange
    let unit: WeightUnit
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var shown = false

    private enum Move { case up, down, same, new }

    var body: some View {
        let (move, text) = outcome
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) { name.lineLimit(1).fixedSize(); Spacer(minLength: 0); best; delta(move, text).frame(width: 84, alignment: .trailing) }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) { name; best }
                Spacer(minLength: 0)
                delta(move, text)
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .opacity(shown || calm ? 1 : 0).offset(x: shown || calm ? 0 : 14)
        .onAppear { withAnimation(.easeOut(duration: 0.35).delay(0.25 + Double(index) * 0.07)) { shown = true } }
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(change.row.variant.exercise.name).font(.subheadline).foregroundStyle(Palette.text) }
    private var best: some View { Text(LoggerText.result(change.best, unit: unit, effort: false)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit() }

    private func delta(_ move: Move, _ text: String) -> some View {
        let symbol = switch move { case .up: "arrow.up"; case .down: "arrow.down"; case .same: "equal"; case .new: "circle" }
        return HStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 10, weight: .bold)).accessibilityHidden(true); Text(text).monospacedDigit() }
            .font(.footnote.weight(move == .up ? .semibold : .regular)).foregroundStyle(move == .up ? Palette.good : Palette.muted)
    }

    private var outcome: (Move, String) {
        guard let previous = change.previous else { return (.new, "First time") }
        let load = value(change.best.amount) - value(previous.amount), count = reps(change.best) - reps(previous)
        if abs(load) > 1e-6 {
            let sign = load > 0 ? "+" : "−", size = abs(load)
            let text: String
            var better = load > 0
            switch change.best.amount {
            case .durationSeconds: text = "\(sign)\(Int(size.rounded())) s"
            case .distanceMeters: text = "\(sign)\(Int(size.rounded())) m"
            case .assistance: better = load < 0; text = sign + unit.load(size)
            default: text = sign + unit.load(size)
            }
            return (better ? .up : .down, text)
        }
        guard count != 0 else { return (.same, "Same") }
        return (count > 0 ? .up : .down, "\(count > 0 ? "+" : "−")\(abs(count)) \(abs(count) == 1 ? "rep" : "reps")")
    }

    private func value(_ amount: SetAmount?) -> Double {
        switch amount {
        case .weight(let mass), .addedLoad(let mass), .assistance(let mass): mass.kilograms
        case .durationSeconds(let value), .distanceMeters(let value): value
        default: 0
        }
    }

    private func reps(_ set: PerformedSet) -> Int {
        switch set.repetitions {
        case .total(let count), .perSide(let count): count
        case .separateSides(let left, _): left
        case nil: 0
        }
    }
}

/// This workout beside the last comparable one.
struct FinishComparison: View {
    let previous: WorkoutSession
    let scope: HistoryScope
    let comparison: HistoryComparison
    let unit: WeightUnit

    private struct Pair: Identifiable { let id: String; let now: Double; let before: Double; let text: String; let change: String }

    private var pairs: [Pair] {
        let now = comparison.current, before = comparison.previous
        var result = [Pair(id: "Sets", now: Double(now.sets), before: Double(before.sets), text: "\(now.sets)", change: signed(Double(now.sets - before.sets)) { "\(Int($0))" })]
        if let a = now.volume, let b = before.volume, let change = comparison.volumeChange {
            result.append(Pair(id: "Volume", now: a, before: b, text: "\(unit.total(a)) \(unit.rawValue)", change: signed(change, unit.total)))
        }
        if scope.exerciseID == nil, let a = now.duration, let b = before.duration {
            result.append(Pair(id: "Time", now: a, before: b, text: workoutClockText(Int(a)), change: signed(a - b) { workoutClockText(Int($0)) }))
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: scope.exerciseID == nil ? "Against last time" : "\(scope.label) against last time")
            HStack { Text("\(previous.plan.name), \(previous.localDate.short)").font(.caption).foregroundStyle(Palette.muted); Spacer(minLength: 8); PlotLegend(first: "Now", second: "Last") }
            Entrance { progress in
                VStack(spacing: 12) { ForEach(pairs) { row($0, progress: progress) } }
            }
            if !notes.isEmpty {
                FlowLayout(spacing: 12) { ForEach(notes, id: \.0) { Label($0.0, systemImage: $0.1).font(.caption).foregroundStyle(Palette.muted) } }
            }
        }
        .panel()
    }

    private var notes: [(String, String)] {
        [comparison.repsChange.flatMap { $0 == 0 ? nil : (signed($0) { "\(Int($0))" } + " comparable reps", "number") },
         comparison.orderChanged ? ("Order differed", "arrow.up.arrow.down") : nil,
         comparison.equipmentChanged ? ("Equipment differed", "dumbbell") : nil,
         comparison.exercisesChanged ? ("Exercises differed", "list.bullet") : nil].compactMap { $0 }
    }

    private func row(_ pair: Pair, progress: Double) -> some View {
        let top = max(pair.now, pair.before, 1)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(pair.id).foregroundStyle(Palette.muted)
                Text(pair.text).foregroundStyle(Palette.ink).fontWeight(.semibold)
                Spacer(minLength: 8)
                Text(pair.change).foregroundStyle(Palette.text)
            }
            .font(.footnote).monospacedDigit()
            GeometryReader { geometry in
                VStack(alignment: .leading, spacing: 2) {
                    Rectangle().fill(Palette.mark).frame(width: geometry.size.width * pair.now / top * progress, height: 9)
                    Rectangle().fill(Palette.markSoft).frame(width: geometry.size.width * pair.before / top * progress, height: 5)
                }
            }
            .frame(height: 16)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(pair.id) \(pair.text), \(pair.change) since last time")
    }

    private func signed(_ value: Double, _ text: (Double) -> String) -> String { value == 0 ? "Same" : (value > 0 ? "+" : "−") + text(abs(value)) }
}
