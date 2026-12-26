import SwiftUI

/// Icon and title at the top of a settings card.
struct SettingsHeading: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 8) {
            IconTile(symbol: icon, size: 32)
            CardHeading(title: title)
        }
    }
}

struct SettingsRule: View {
    var body: some View { Rectangle().fill(Palette.border).frame(height: 1).accessibilityHidden(true) }
}

struct SettingsToggle: View {
    let title: String
    var note: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                if let note { Hint(note) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).tint(Palette.action).frame(minHeight: 44)
    }
}

struct SettingsGoalCard: View {
    let model: TrainingModel

    var body: some View {
        let goal = model.records.weeklyGoal
        let done = model.summary().streak.thisWeek
        VStack(alignment: .leading, spacing: 12) {
            SettingsHeading(title: "Weekly goal", icon: "target")
            HStack(spacing: 8) {
                HeroNumber(value: "\(goal)", unit: goal == 1 ? "workout per week" : "workouts per week")
                Spacer(minLength: 4)
                step("minus", label: "Fewer workouts per week", to: goal - 1)
                step("plus", label: "More workouts per week", to: goal + 1)
            }
            GoalPips(done: done, total: goal)
        }
        .panel()
    }

    private func step(_ symbol: String, label: String, to value: Int) -> some View {
        Button { _ = model.saveGoal(TrainingGoal(kind: .weekly, target: Double(value))) } label: {
            Image(systemName: symbol).frame(width: 20, height: 20)
        }
        .buttonStyle(SecondaryButton()).disabled(!(1...14).contains(value)).accessibilityLabel(label)
    }
}

struct SettingsScoreCard: View {
    let model: TrainingModel
    @State private var completion = ""
    @State private var targets = ""
    @State private var effort = ""
    @State private var message = ""
    @State private var open = SettingsScoreCard.startsOpen

    private var weights: WorkoutScoreWeights? {
        guard let completion = ToolsEntry.number(completion), let targets = ToolsEntry.number(targets), let effort = ToolsEntry.number(effort) else { return nil }
        let value = WorkoutScoreWeights(completion: completion, targets: targets, effort: effort)
        return value.valid ? value : nil
    }

    private static var startsOpen: Bool {
        #if DEBUG
        // Launch argument for screenshots: -openScoreWeights YES
        return UserDefaults.standard.bool(forKey: "openScoreWeights")
        #else
        return false
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                HStack {
                    SettingsHeading(title: "Workout score weights", icon: "gauge.with.needle")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted).rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { form }
        }
        .panel()
        .onAppear(perform: load)
        .onChange(of: model.records.scoreWeights) { load() }
    }

    @ViewBuilder private var form: some View {
        if let weights { share(weights) }
        ToolsField(label: "Prescribed work completed", text: edited($completion))
        ToolsField(label: "Targets met", text: edited($targets))
        ToolsField(label: "Effort alignment", text: edited($effort))
        Button("Save score weights") {
            guard let weights else { message = "Use weights from 0 to 100, with at least one above 0."; return }
            if model.updateUserData({ try $0.saveScoreWeights(weights) }) { message = "Score weights saved." }
        }
        .buttonStyle(SecondaryButton())
        if !message.isEmpty { Hint(message) }
    }

    /// How the three parts split the score, in the order of the fields.
    private func share(_ weights: WorkoutScoreWeights) -> some View {
        let parts = [(weights.completion, Palette.mark), (weights.targets, Palette.level(4)), (weights.effort, Palette.markSoft)]
        let total = parts.reduce(0) { $0 + $1.0 }
        return GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(parts.indices, id: \.self) { Rectangle().fill(parts[$0].1).frame(width: geometry.size.width * parts[$0].0 / total) }
            }
        }
        .frame(height: 10).accessibilityHidden(true)
    }

    private func edited(_ text: Binding<String>) -> Binding<String> {
        Binding { text.wrappedValue } set: { if $0 != text.wrappedValue { message = "" }; text.wrappedValue = $0 }
    }

    private func load() {
        let saved = model.records.scoreWeights ?? WorkoutScoreWeights()
        completion = LiftingTools.text(saved.completion)
        targets = LiftingTools.text(saved.targets)
        effort = LiftingTools.text(saved.effort)
    }
}
