import SwiftUI

/// The two ways to get a first workout.
struct RoutineStartingPoints: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(spacing: 8) {
            Button { router.sheet = .starterPlans } label: { Label("Starter plans", systemImage: "square.stack.3d.up") }.buttonStyle(PrimaryButton(fullWidth: true))
            Button { router.sheet = .routineEditor(nil) } label: { Label("Build your own", systemImage: "plus") }.buttonStyle(SecondaryButton(fullWidth: true))
        }
    }
}

struct StarterPlansSheet: View {
    let model: TrainingModel
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Starter plans") {
                Button { router.sheet = .routineEditor(nil) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.purple)
                            .frame(width: 52, height: 52).background(Palette.lavender, in: RoundedRectangle(cornerRadius: panelRadius)).accessibilityHidden(true)
                        Text("Build your own").font(.headline).foregroundStyle(Palette.ink)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.purple).accessibilityHidden(true)
                    }
                    .padding(12).surface().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(StarterPlan.ranked(for: model.records)) { plan in
                    NavigationLink { StarterPlanDetails(model: model, plan: plan, added: { dismiss() }) } label: { StarterPlanRow(model: model, plan: plan) }.buttonStyle(.plain)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

extension StarterPlan {
    var facts: String { "\(days) days a week · \(gear.rawValue)" }

    @MainActor func involvement(_ model: TrainingModel) -> MuscleInvolvement {
        let names = Set(workouts.flatMap(\.lifts).map(\.name))
        return MuscleInvolvement(model.catalog.filter { names.contains($0.name) }.compactMap(\.profile))
    }
}

private struct StarterPlanRow: View {
    let model: TrainingModel
    let plan: StarterPlan

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(plan.name).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink)
                HStack(spacing: 4) {
                    ForEach(StarterPlanDetails.week) { day in
                        Rectangle().fill(StarterPlan.weekdays(for: plan.days).contains(day) ? Palette.mark : Palette.strong).frame(width: 18, height: 8)
                    }
                }
                .accessibilityHidden(true)
                Text(plan.facts).font(.footnote).foregroundStyle(Palette.muted)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            MiniMuscleMap(involvement: plan.involvement(model), height: 72).fixedSize()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.purple).accessibilityHidden(true)
        }
        .padding(12).surface().contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

private struct StarterPlanDetails: View {
    let model: TrainingModel
    let plan: StarterPlan
    let added: () -> Void
    @Environment(AppRouter.self) private var router
    @State private var versions: [RoutineVersion] = []
    @State private var scheduling: Bool
    @State private var days: Set<TrainingWeekday>
    @State private var problem: String?

    static let week: [TrainingWeekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    private var chosen: [TrainingWeekday] { Self.week.filter(days.contains) }
    private var ready: Bool { !versions.isEmpty && (!scheduling || chosen.count == plan.days) }

    init(model: TrainingModel, plan: StarterPlan, added: @escaping () -> Void) {
        self.model = model
        self.plan = plan
        self.added = added
        _scheduling = State(initialValue: !model.records.hasSchedule)
        _days = State(initialValue: Set(StarterPlan.weekdays(for: plan.days)))
    }

    var body: some View {
        RoutinePage(title: plan.name) {
            schedule
            ForEach(Array(versions.enumerated()), id: \.element.id) { index, version in
                HStack(alignment: .top, spacing: 12) {
                    RoutineFigure(involvement: model.involvement([version]))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(version.name).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                        if scheduling, chosen.count == plan.days { Hint(chosen[index].label) }
                        RoutineLiftList(version: version, limit: 8).padding(.top, 8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .panel()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                RoutineProblem(text: problem)
                Button("Add \(plan.days) workouts", action: add).buttonStyle(PrimaryButton(fullWidth: true)).disabled(!ready)
            }
            .padding(.horizontal, 16).padding(.vertical, 10).background(Palette.background)
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        }
        .onAppear {
            guard versions.isEmpty else { return }
            do { versions = try plan.versions(catalog: model.catalog, dumbbells: Equipment(name: "Dumbbells", kind: .dumbbell)) }
            catch { problem = error.localizedDescription }
        }
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Put on my schedule", isOn: $scheduling).font(.headline).frame(minHeight: 44)
            if scheduling {
                HStack(spacing: 5) {
                    ForEach(Self.week) { day in
                        let on = days.contains(day)
                        Button { if on { days.remove(day) } else { days.insert(day) } } label: {
                            Text(day.label.prefix(1)).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : Palette.text)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Palette.action : Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(on ? .clear : Palette.border).allowsHitTesting(false) }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(day.label).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                if chosen.count != plan.days { Hint("Choose \(plan.days) days") }
                else if model.records.hasSchedule { Hint("Replaces your current schedule") }
            }
        }
        .panel()
    }

    private func add() {
        let weekdays = scheduling ? chosen : nil
        problem = model.routineProblem(unless: model.addStarterPlan(plan, weekdays: weekdays))
        guard problem == nil else { return }
        Haptics.play(.success)
        router.scheduleDay = nil
        router.showRoutines(scheduling ? .schedule : .routines)
        added()
    }
}
