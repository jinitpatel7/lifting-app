import SwiftUI

struct HistoryMilestones: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @State private var form: GoalTicket?
    @State private var removing: TrainingGoal?

    private struct GoalTicket: Identifiable {
        let id = UUID()
        let goal: TrainingGoal?
    }

    var body: some View {
        let today = WorkoutDate(Date()), summary = model.summary(on: today)
        MilestoneHeatMap(facts: summary.facts, today: today, settings: model.records.scheduleSettings) { router.showSession(on: $0) }
            .panel()
        goals(summary, today: today)
            .sheet(item: $form) { GoalForm(model: model, unit: unit, goal: $0.goal) }
            .alert("Remove this goal?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { goal in
                Button("Remove goal", role: .destructive) { withAnimation { _ = model.removeGoal(goal.id) } }
                Button("Keep it", role: .cancel) {}
            } message: { Text("\($0.title). Your logged training stays.") }
            #if DEBUG
            .task { await openForScreenshot() }
            #endif
        MilestoneStreak(streak: summary.streak, today: today).panel()
        MilestoneRecords(records: summary.records, unit: unit) { router.showLift($0) }.panel()
    }

    private func goals(_ summary: TrainingSummary, today: WorkoutDate) -> some View {
        let goals = model.records.goals ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardHeading(title: "Goals")
                Spacer(minLength: 8)
                Button("Add goal") { form = GoalTicket(goal: nil) }.buttonStyle(PrimaryButton())
            }
            if goals.isEmpty { Hint("Set a target for a lift, your bodyweight, or workouts per week.") }
            ForEach(goals) { goal in
                MilestoneGoal(goal: goal, progress: TrainingStats.progress(goal, summary: summary, today: today), unit: unit,
                    edit: { form = GoalTicket(goal: goal) }, remove: { removing = goal })
            }
        }
        .panel()
    }

    #if DEBUG
    private func openForScreenshot() async {
        guard UserDefaults.standard.string(forKey: "openGoal") != nil else { return }
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        switch UserDefaults.standard.string(forKey: "openGoal") {
        case "new": form = GoalTicket(goal: nil)
        case "edit": form = model.records.goals?.first.map { GoalTicket(goal: $0) }
        case "remove": removing = model.records.goals?.first
        default: break
        }
    }
    #endif
}

private struct MilestoneGoal: View {
    let goal: TrainingGoal
    let progress: GoalProgress
    let unit: WeightUnit
    let edit: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 8); basis }
                    VStack(alignment: .leading, spacing: 1) { title; basis }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(progress.current.map(show) ?? "––").font(.title2.weight(.semibold)).foregroundStyle(Palette.ink).contentTransition(.numericText())
                    Text("of \(show(goal.target))").font(.subheadline).foregroundStyle(Palette.muted)
                }
                .monospacedDigit()
                MilestoneTrack(fraction: progress.fraction, done: progress.done)
                Text(status).font(.footnote).foregroundStyle(progress.done ? Palette.good : Palette.muted)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                Button("Edit", action: edit).accessibilityLabel("Edit \(goal.title) goal")
                Button("Remove", action: remove).accessibilityLabel("Remove \(goal.title) goal")
            }
            .buttonStyle(SecondaryButton())
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private var title: some View { Text(goal.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text) }
    private var basis: some View {
        Text(goal.kind == .strength ? "Estimated 1RM" : goal.kind == .weekly ? "Sets your streak" : "Seven-day average").font(.footnote).foregroundStyle(Palette.muted)
    }

    private func show(_ value: Double) -> String { goal.kind == .weekly ? value.formatted(.number.precision(.fractionLength(0))) : unit.load(value) }

    private var status: String {
        if progress.done { return goal.kind == .weekly ? "Done for this week" : "Goal reached" }
        guard let current = progress.current else { return "No results logged yet" }
        if let day = progress.projected { return "On trend for \(day.formatted(.dateTime.month(.abbreviated).day().year()))" }
        return goal.kind == .weekly ? "\(Int(goal.target - current)) to go this week" : "No clear trend toward this yet"
    }
}

/// The shared goal track, in green once the goal is reached.
private struct MilestoneTrack: View {
    let fraction: Double
    let done: Bool

    var body: some View {
        Entrance { progress in
            GeometryReader { geometry in
                Rectangle().fill(Palette.strong).overlay(alignment: .leading) {
                    Rectangle().fill(done ? Palette.good : Palette.mark).frame(width: geometry.size.width * max(0, min(1, fraction)) * progress)
                }
            }
        }
        .frame(height: 8)
        .accessibilityElement().accessibilityLabel("\(Int((fraction * 100).rounded())) percent")
    }
}

private struct MilestoneStreak: View {
    let streak: TrainingStreak
    let today: WorkoutDate

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) { current; Spacer(minLength: 16); longest }
                VStack(alignment: .leading, spacing: 8) { current; longest }
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("This week")
                    Spacer(minLength: 8)
                    Text("\(streak.thisWeek) of \(streak.goal) \(streak.goal == 1 ? "workout" : "workouts")").monospacedDigit()
                }
                .font(.footnote).foregroundStyle(Palette.muted).accessibilityHidden(true)
                GoalPips(done: streak.thisWeek, total: streak.goal)
            }
            Hint(next)
        }
    }

    private var next: String {
        guard let due = streak.due else { return "Your next workout starts a streak." }
        return due == today ? "Train today to keep it." : "Train by \(due.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) to keep it."
    }

    private var current: some View {
        VStack(alignment: .leading, spacing: 2) {
            CardHeading(title: "Streak")
            HeroNumber(value: streak.current.formatted(), unit: streak.current == 1 ? "day" : "days")
        }
    }

    private var longest: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Longest streak").font(.footnote).foregroundStyle(Palette.muted)
            Text("\(streak.longest.formatted()) \(streak.longest == 1 ? "day" : "days")").font(.title3.weight(.semibold)).foregroundStyle(Palette.ink)
        }
        .fixedSize().accessibilityElement(children: .combine)
    }
}

/// Every record, newest first. Each row opens its lift.
private struct MilestoneRecords: View {
    let records: [PersonalRecord]
    let unit: WeightUnit
    let open: (UUID) -> Void
    @State private var limit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                CardHeading(title: "Personal records")
                Spacer(minLength: 8)
                Text(records.count.formatted()).font(.footnote).foregroundStyle(Palette.muted).monospacedDigit()
            }
            if records.isEmpty { Hint("Your first result on each lift sets a baseline. Beat it and the record lands here.") }
            else { VStack(spacing: 0) { ForEach(records.prefix(limit), content: row) } }
            if records.count > limit { Button("Show more records") { withAnimation { limit += 20 } }.buttonStyle(SecondaryButton(fullWidth: true)) }
        }
    }

    private func row(_ record: PersonalRecord) -> some View {
        Button { open(record.exerciseID) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(record.date.formatted(.dateTime.month(.abbreviated).day().year())).font(.caption).foregroundStyle(Palette.muted)
                    Text(record.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(record.kind).font(.caption).foregroundStyle(Palette.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(record.text(record.value, unit: unit)).font(.headline).foregroundStyle(Palette.ink).monospacedDigit()
                    record.badge(unit)
                }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.line).accessibilityHidden(true)
            }
            .padding(.vertical, 9).frame(minHeight: 44).contentShape(Rectangle())
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Opens this lift")
    }
}
