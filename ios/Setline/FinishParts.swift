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
        .haptic(.record, trigger: landed)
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
                            .foregroundStyle(Palette.ink).fontWeight(.medium).monospacedDigit()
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

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) { name.lineLimit(1).fixedSize(); Spacer(minLength: 0); best.fixedSize(); delta.fixedSize().frame(minWidth: 104, alignment: .trailing) }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) { name; best }
                Spacer(minLength: 0)
                delta
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .opacity(shown || calm ? 1 : 0).offset(x: shown || calm ? 0 : 14)
        .onAppear { withAnimation(.easeOut(duration: 0.35).delay(0.25 + Double(index) * 0.07)) { shown = true } }
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(change.row.variant.exercise.name).font(.subheadline).foregroundStyle(Palette.text) }
    private var best: some View { Text(LoggerText.result(change.best, unit: unit, effort: false)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).monospacedDigit() }

    @ViewBuilder private var delta: some View {
        if let previous = change.previous {
            if let moved = TrainingStats.setChange(change.best, since: previous) { ChangeBadge(moved, unit: unit) }
        } else { Text("First time").font(.caption).foregroundStyle(Palette.muted) }
    }
}

/// This workout beside the last comparable one.
struct FinishComparison: View {
    let previous: WorkoutSession
    let scope: HistoryScope
    let comparison: HistoryComparison
    let unit: WeightUnit

    private struct Pair: Identifiable { let id: String; let text: String; let badge: ChangeBadge }

    private var pairs: [Pair] {
        let now = comparison.current, before = comparison.previous
        let sets = StatChange(now: Double(now.sets), before: Double(before.sets))
        var result = [Pair(id: "Sets", text: "\(now.sets)", badge: ChangeBadge(change: sets, amount: abs(sets.difference).formatted()))]
        if let reps = comparison.reps {
            result.append(Pair(id: comparison.partialReps ? "Matching reps" : "Reps", text: reps.now.formatted(), badge: ChangeBadge(.reps, now: reps.now, before: reps.before, unit: unit)))
        }
        if let volume = comparison.volume {
            result.append(Pair(id: comparison.partialVolume ? "Matching volume" : "Volume", text: "\(unit.total(volume.now)) \(unit.rawValue)",
                badge: ChangeBadge(volume: volume, unit: unit)))
        }
        if scope.exerciseID == nil, let a = now.duration, let b = before.duration {
            let time = StatChange(now: a.rounded(.down), before: b.rounded(.down))
            result.append(Pair(id: "Time", text: workoutClockText(Int(a)), badge: ChangeBadge(change: time, amount: workoutClockText(Int(abs(time.difference))))))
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
        [comparison.oneEndedEarly ? ("One workout ended early", "flag") : nil,
         comparison.orderChanged ? ("Order differed", "arrow.up.arrow.down") : nil,
         comparison.equipmentChanged ? ("Equipment differed", "dumbbell") : nil,
         comparison.exercisesChanged ? ("Exercises differed", "list.bullet") : nil].compactMap { $0 }
    }

    private func row(_ pair: Pair, progress: Double) -> some View {
        let now = pair.badge.change.now, before = pair.badge.change.before, top = max(now, before, 1)
        return VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { reading(pair); Spacer(minLength: 8); pair.badge }
                VStack(alignment: .leading, spacing: 2) { HStack(alignment: .firstTextBaseline, spacing: 8) { reading(pair) }; pair.badge }
            }
            .font(.footnote).monospacedDigit()
            GeometryReader { geometry in
                VStack(alignment: .leading, spacing: 2) {
                    Rectangle().fill(Palette.mark).frame(width: geometry.size.width * now / top * progress, height: 9)
                    Rectangle().fill(Palette.markSoft).frame(width: geometry.size.width * before / top * progress, height: 5)
                }
            }
            .frame(height: 16)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func reading(_ pair: Pair) -> some View {
        Text(pair.id).foregroundStyle(Palette.muted)
        Text(pair.text).foregroundStyle(Palette.ink).fontWeight(.medium)
    }
}
