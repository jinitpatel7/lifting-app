import SwiftUI

/// Front above back, beside a list of lifts.
struct RoutineFigure: View {
    let involvement: MuscleInvolvement
    var height: CGFloat = 104

    var body: some View {
        VStack(spacing: 6) {
            ForEach(BodySide.allCases) { side in
                MuscleFigure(side: side) { involvement.primary.contains($0) ? Palette.mark : involvement.secondary.contains($0) ? Palette.mapSecondary : nil }
                    .frame(height: height)
            }
        }
        .fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(label)
    }

    private var label: String {
        func names(_ groups: Set<MuscleGroup>) -> String { groups.isEmpty ? "none" : MuscleGroup.allCases.filter(groups.contains).map(\.label).joined(separator: ", ") }
        return "Primary: \(names(involvement.primary)). Secondary: \(names(involvement.secondary))"
    }
}

/// What the workout contains: a tick for each set and the rep range.
struct RoutineLiftList: View {
    let version: RoutineVersion
    var limit = 6
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(spacing: 0) {
            ForEach(version.exercises.prefix(limit)) { row in
                RoutineRule()
                line(row).padding(.vertical, 7).accessibilityElement(children: .ignore).accessibilityLabel(spoken(row))
            }
            if version.exercises.count > limit {
                RoutineRule()
                Text("\(version.exercises.count - limit) more").font(.caption).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7)
            }
        }
    }

    @ViewBuilder private func line(_ row: PlannedExercise) -> some View {
        let name = Text(row.variant.exercise.name).font(.subheadline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
        if size >= .xLarge {
            VStack(alignment: .leading, spacing: 4) {
                name
                HStack(spacing: 10) { ticks(row); reps(row) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                name.frame(maxWidth: .infinity, alignment: .leading)
                ticks(row)
                reps(row).frame(width: 70, alignment: .trailing)
            }
        }
    }

    private func ticks(_ row: PlannedExercise) -> some View {
        Entrance(duration: 0.4) { progress in
            HStack(spacing: 3) {
                ForEach(0..<min(10, row.plannedSets), id: \.self) { _ in Rectangle().fill(Palette.mark).frame(width: 4, height: 14) }
            }
            .scaleEffect(y: progress, anchor: .bottom)
        }
    }

    @ViewBuilder private func reps(_ row: PlannedExercise) -> some View {
        if let range = row.workingSets.compactMap(\.reps).first {
            Text("\(range.label) reps").font(.caption).foregroundStyle(Palette.muted).fixedSize()
        }
    }

    private func spoken(_ row: PlannedExercise) -> String {
        let sets = row.plannedSets, reps = row.workingSets.compactMap(\.reps).first
        return "\(row.variant.exercise.name), \(sets) \(sets == 1 ? "set" : "sets")" + (reps.map { " of \($0.label) reps" } ?? "")
    }
}

extension PlannedExercise {
    var plannedSets: Int { workingSets.reduce(0) { $0 + $1.sets } }
}

/// The saved routines, newest version of each.
struct RoutineList: View {
    let model: TrainingModel
    @Environment(AppRouter.self) private var router
    @State private var category: UUID?

    var body: some View {
        let records = model.records, categories = records.routineCategories ?? []
        let plans = records.currentRoutines.filter { category == nil || $0.categoryID == category }
        Button { router.sheet = .routineEditor(nil) } label: { Label("New routine", systemImage: "plus") }
            .buttonStyle(PrimaryButton()).frame(maxWidth: .infinity, alignment: .leading)
        if !categories.isEmpty {
            RoutineChoice(label: "Filter by category", selection: $category, options: [(nil, "All categories")] + categories.map { (Optional($0.id), $0.name) })
        }
        ForEach(plans) { version in
            RoutineCard(model: model, version: version, category: categories.first { $0.id == version.categoryID }?.name)
        }
        if plans.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                CardHeading(title: category == nil ? "No saved routines" : "No routines in this category")
                Hint("Build one from the exercise library, then put it on your schedule.")
            }
            .panel()
        } else { balance(plans) }
    }

    @ViewBuilder private func balance(_ plans: [RoutineVersion]) -> some View {
        let sets = plans.flatMap(\.exercises).reduce(into: [MovementGroup: Int]()) { result, row in
            let profile = row.variant.exercise.profile ?? model.profile(row.variant.exercise.id)
            result[MovementGroup(profile?.pattern), default: 0] += row.plannedSets
        }
        let total = max(1, sets.values.reduce(0, +))
        RowPlot(title: "Planned push, pull and legs", rows: MovementGroup.allCases.filter { $0 != .other || sets[.other] != nil }.map { group in
            let count = sets[group] ?? 0
            return RowPlot.Row(label: group.rawValue, value: Double(count), text: "\(Int((100 * Double(count) / Double(total)).rounded()))%")
        })
        .panel()
    }
}

private struct RoutineCard: View {
    let model: TrainingModel
    let version: RoutineVersion
    let category: String?
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RoutineFigure(involvement: model.involvement([version]))
                VStack(alignment: .leading, spacing: 2) {
                    Text(version.name).font(.title2.weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Hint(facts)
                    RoutineLiftList(version: version).padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(model.records.activeSession == nil ? "Log workout" : "Resume workout") { router.start(model, versionID: version.id) }
                .buttonStyle(PrimaryButton(fullWidth: true))
            HStack(spacing: 8) {
                Button("Edit routine") { router.sheet = .routineEditor(version) }.buttonStyle(SecondaryButton(fullWidth: true))
                options
            }
        }
        .panel()
    }

    private var facts: String {
        let lifts = version.exercises.count, sets = version.exercises.reduce(0) { $0 + $1.plannedSets }
        return ["\(lifts) \(lifts == 1 ? "lift" : "lifts")", "\(sets) \(sets == 1 ? "set" : "sets")", category].compactMap { $0 }.joined(separator: ", ")
    }

    private var options: some View {
        Menu {
            Button("Schedule workout", systemImage: "calendar") { router.sheet = .schedule(version) }
            Button("Duplicate routine", systemImage: "plus.square.on.square") { _ = model.duplicateRoutine(version.id) }
            Button("Version history", systemImage: "clock") { router.sheet = .routineHistory(version.routineID) }
            Button("Review progression", systemImage: "chart.line.uptrend.xyaxis") { router.sheet = .progression(version.routineID) }
            Button("Share routine", systemImage: "square.and.arrow.up") { router.sheet = .routineShare(version.id) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.purple)
                .frame(width: 52, height: 44).background(Palette.lavender, in: RoundedRectangle(cornerRadius: panelRadius)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("More options for \(version.name)")
    }
}
