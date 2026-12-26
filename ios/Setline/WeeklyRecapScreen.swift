import SwiftUI

struct WeeklyRecapCard: View {
    let model: TrainingModel
    let unit: WeightUnit
    @State private var anchor: WorkoutDate?

    var body: some View {
        let today = WorkoutDate(Date())
        let report = WeeklyRecap.make(model.records, anchor: anchor ?? today, today: today) { model.profile($0) }
        VStack(alignment: .leading, spacing: 10) {
            heading(first: report.training.days[0], last: report.training.days[6], today: today)
            tiles(report)
            if report.energy.count > 0 {
                Hint("About \(report.energy.total.formatted(.number.precision(.fractionLength(0)))) kcal across \(count(report.energy.count, "workout"))")
            }
            VStack(spacing: 0) {
                highlights(report)
                coverage(report.training.muscles)
                next(report.next)
            }
        }
        .panel()
    }

    private func heading(first: WorkoutDate, last: WorkoutDate, today: WorkoutDate) -> some View {
        HStack(spacing: 6) {
            CardHeading(title: "Week of \(first.short) – \(last.short)")
            Spacer(minLength: 4)
            Button { anchor = (anchor ?? today).offset(-7) } label: { Image(systemName: "chevron.left").frame(minWidth: 20) }
                .accessibilityLabel("Previous recap week")
            Button {
                let day = (anchor ?? today).offset(7)
                anchor = day >= today ? nil : day
            } label: { Image(systemName: "chevron.right").frame(minWidth: 20) }
                .accessibilityLabel("Next recap week").disabled(first.offset(7) > today)
        }
        .buttonStyle(SecondaryButton())
    }

    private func tiles(_ report: WeeklyRecap) -> some View {
        let sessions = report.sessions
        let statuses = [(sessions.pending, "upcoming"), (sessions.missed, "missed"), (sessions.skipped, "skipped"), (sessions.scheduledIncomplete, "incomplete")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        let weight = report.weight.latest?.smoothedKilograms
        let deload = sessions.deload > 0 || !report.deloads.isEmpty
        return ReadingGrid {
            ReadingTile(label: "Scheduled", value: "\(sessions.scheduled)", suffix: "/\(sessions.planned)",
                note: !statuses.isEmpty ? statuses : sessions.planned > 0 ? "All done" : "Nothing scheduled")
            ReadingTile(label: "Extra workouts", value: "\(sessions.unscheduled)", note: deload ? "Deload week" : nil)
            ReadingTile(label: "Volume", value: report.training.totals[.volume].map(unit.total) ?? "––", note: unit.rawValue)
            ReadingTile(label: "Bodyweight", value: weight.map(unit.display) ?? "––", note: weightNote(report.weight))
        }
    }

    private func weightNote(_ weight: WeeklyRecap.Weight) -> String {
        guard let after = weight.latest?.smoothedKilograms, let before = weight.initial?.smoothedKilograms else { return unit.rawValue }
        return "\(after >= before ? "+" : "−")\((abs(after - before) / unit.kilogramsPerUnit).formatted(.number.precision(.fractionLength(0...1)))) \(unit.rawValue) this week"
    }

    @ViewBuilder private func highlights(_ report: WeeklyRecap) -> some View {
        let records = report.personalRecords
        let moved = report.changes.map { ($0, movement($0)) }.filter { !$0.1.isEmpty }
        let title = [records.isEmpty ? nil : count(records.count, "record"), moved.isEmpty ? nil : "\(count(moved.count, "lift")) changed"].compactMap { $0 }.joined(separator: ", ")
        if !title.isEmpty {
            RecapDisclosure(title: title) {
                VStack(spacing: 0) {
                    ForEach(records) { row($0.row, detail: $0.kind, value: value($0), record: true) }
                    ForEach(moved, id: \.0.id) { change, text in
                        row(change.row, detail: "\(change.previous.day.short) → \(change.current.day.short)", value: text, record: false)
                    }
                }
            }
        }
    }

    private func row(_ entry: PlannedExercise, detail: String, value: String, record: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.variant.exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text("\(detail) · \(entry.historyEquipmentName)").font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit().multilineTextAlignment(.trailing)
                if record { Text("Record").font(.caption).foregroundStyle(Palette.purple) }
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func coverage(_ muscles: [MuscleGroup: MuscleSetTally]) -> some View {
        let rows = muscles.filter { $0.value.direct.working > 0 }
            .sorted { ($1.value.direct.working, $0.key.label) < ($0.value.direct.working, $1.key.label) }
            .map { RowPlot.Row(label: $0.key.label, value: Double($0.value.direct.working), text: "\($0.value.direct.working)") }
        if !rows.isEmpty { RecapDisclosure(title: "Muscle coverage") { RowPlot(title: "Direct sets this week", rows: rows) } }
    }

    @ViewBuilder private func next(_ next: WeeklyRecap.Next?) -> some View {
        if let next {
            let deload = WorkoutAnalytics.context(for: next.occurrence, records: model.records).kind == .deload
            RecapDisclosure(title: "Next: \(next.plan.name), \(next.occurrence.date.short)\(deload ? " (deload)" : "")") { RecapPlan(plan: next.plan) }
        }
    }

    private func count(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }

    private func movement(_ change: RecapPerformanceChange) -> String {
        ForecastDimension.allCases.compactMap { metric in
            guard let before = change.previous.values[metric], let after = change.current.values[metric], before != after else { return nil }
            return "\(amount(metric, before)) → \(amount(metric, after))"
        }.joined(separator: "\n")
    }

    private func value(_ record: RecapPersonalRecord) -> String {
        if let effort = record.effort { return "\(unit.load(effort.load)) × \(effort.reps)" }
        return record.measurement.flatMap { metric in record.amount.map { amount(metric, $0) } } ?? ""
    }

    private func amount(_ metric: ForecastDimension, _ value: Double) -> String { metric.isMass ? unit.load(value) : metric.value(value, unit: unit) }
}

/// A hairline, a full-width title and what it hides.
private struct RecapDisclosure<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var open: Bool

    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
        #if DEBUG
        _open = State(initialValue: UserDefaults.standard.bool(forKey: "recapOpen"))
        #else
        _open = State(initialValue: false)
        #endif
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) { content().padding(.top, 2).padding(.bottom, 10) } label: {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.purple).multilineTextAlignment(.leading).frame(minHeight: 44)
        }
        .tint(Palette.purple)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// The lifts of a plan with a tick for each set.
private struct RecapPlan: View {
    let plan: RoutineVersion
    private let limit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(plan.exercises.prefix(limit)) { entry in
                let sets = entry.workingSets.reduce(0) { $0 + $1.sets }
                HStack(spacing: 10) {
                    Text(entry.variant.exercise.name).font(.footnote).foregroundStyle(Palette.text)
                    Spacer(minLength: 4)
                    HStack(spacing: 2) { ForEach(0..<min(sets, 10), id: \.self) { _ in Rectangle().fill(Palette.mark).frame(width: 4, height: 11) } }
                    Text(entry.workingSets.lazy.compactMap(\.reps).first.map { "\($0.label) reps" } ?? "").font(.footnote).foregroundStyle(Palette.muted).monospacedDigit()
                        .frame(minWidth: 72, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(entry.variant.exercise.name), \(sets) \(sets == 1 ? "set" : "sets")")
            }
            if plan.exercises.count > limit { Hint("\(plan.exercises.count - limit) more") }
        }
    }
}

struct WorkoutScoreBreakdown: View {
    let assessment: WorkoutScoreAssessment

    var body: some View {
        switch assessment.availability {
        case .unavailable(let reason): Hint(reason)
        case .available(let score):
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) { ForEach(assessment.components.filter { $0.points != nil }, content: part) }.padding(.vertical, 8)
            } label: {
                Text("Workout score \(score) / 100").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .padding(.horizontal, 14).surface().tint(Palette.purple)
        }
    }

    private func part(_ component: WorkoutScoreAssessment.Component) -> some View {
        let points = component.points ?? 0
        let text = "\(points.formatted(.number.precision(.fractionLength(0))))/\(component.maximumPoints.formatted(.number.precision(.fractionLength(0))))"
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(component.name)
                Spacer(minLength: 8)
                Text(text).fontWeight(.semibold).foregroundStyle(Palette.ink).monospacedDigit()
            }
            .font(.footnote)
            GoalTrack(fraction: component.maximumPoints > 0 ? points / component.maximumPoints : 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(component.name), \(text)").accessibilityHint(component.detail)
    }
}

struct WorkoutScoreSettings: View {
    let model: TrainingModel
    @State private var weights = WorkoutScoreWeights()
    @State private var saved = false

    var body: some View {
        DisclosureGroup("Workout score weights") {
            VStack(alignment: .leading, spacing: 10) {
                field("Prescribed work completed", value: $weights.completion)
                field("Targets met", value: $weights.targets)
                field("Effort alignment", value: $weights.effort)
                Button("Save score weights") { saved = model.updateUserData { try $0.saveScoreWeights(weights) } }
                    .buttonStyle(SecondaryButton()).disabled(!weights.valid)
                if saved { Text("Score weights saved.").font(.caption) }
            }.padding(.vertical, 8)
        }.padding(14).surface()
            .onAppear { weights = model.records.scoreWeights ?? WorkoutScoreWeights() }
            .onChange(of: weights) { saved = false }
    }

    private func field(_ label: String, value: Binding<Double>) -> some View {
        LabeledContent(label) {
            TextField(label, value: value, format: .number).keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).frame(minHeight: 44)
        }
    }
}
