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
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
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

struct SettingsWeightGoalCard: View {
    let model: TrainingModel
    let unit: WeightUnit
    @State private var editing = false

    var body: some View {
        let goal = model.records.goals?.first { $0.kind == .bodyweight }
        VStack(alignment: .leading, spacing: 12) {
            SettingsHeading(title: "Bodyweight goal", icon: "figure.stand")
            if let goal {
                let target = goal.target / unit.kilogramsPerUnit
                let size = unit == .lb ? 1.0 : 0.5
                HStack(spacing: 8) {
                    Button { editing = true } label: { HeroNumber(value: unit.display(goal.target, fractionDigits: 0...1), unit: unit.rawValue).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityHint("Edit the target")
                    Spacer(minLength: 4)
                    // Steps land on whole marks, so a converted target does not keep its odd decimals.
                    step("minus", label: "Lower target weight", goal, to: (target / size - 0.01).rounded(.up) * size - size)
                    step("plus", label: "Higher target weight", goal, to: (target / size + 0.01).rounded(.down) * size + size)
                }
                let progress = TrainingStats.progress(goal, summary: model.summary(), today: WorkoutDate(Date()))
                GoalTrack(fraction: progress.fraction)
                HStack {
                    if let current = progress.current { Hint("Now \(unit.display(current, fractionDigits: 0...1)) \(unit.rawValue)") }
                    Spacer(minLength: 8)
                    Button("Edit") { editing = true }.buttonStyle(SecondaryButton()).accessibilityLabel("Edit bodyweight goal")
                }
            } else {
                Button("Set goal") { editing = true }.buttonStyle(SecondaryButton()).accessibilityLabel("Set bodyweight goal")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).panel()
        .sheet(isPresented: $editing) { GoalForm(model: model, unit: unit, goal: goal, only: .bodyweight) }
    }

    private func step(_ symbol: String, label: String, _ goal: TrainingGoal, to value: Double) -> some View {
        Button {
            var next = goal
            next.target = value * unit.kilogramsPerUnit
            _ = model.saveGoal(next)
        } label: { Image(systemName: symbol).frame(width: 20, height: 20) }
        .buttonStyle(SecondaryButton()).disabled(value <= 0 || value * unit.kilogramsPerUnit > 2000).accessibilityLabel(label)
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
        guard let completion = Self.number(completion), let targets = Self.number(targets), let effort = Self.number(effort) else { return nil }
        let value = WorkoutScoreWeights(completion: completion, targets: targets, effort: effort)
        return value.valid ? value : nil
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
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
        Hint("These share 80 points. The other 20 come from beating last time and new records.")
        SettingsField(label: "Prescribed work completed", text: edited($completion))
        SettingsField(label: "Targets met", text: edited($targets))
        SettingsField(label: "Effort alignment", text: edited($effort))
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

/// A labelled entry box.
private struct SettingsField: View {
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .decimalPad
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote.weight(.medium)).accessibilityHidden(true)
            TextField("", text: $text)
                .keyboardType(keyboard).autocorrectionDisabled().textInputAutocapitalization(.never)
                .focused($focused).submitLabel(.done)
                .padding(.horizontal, 10).frame(minHeight: 44)
                .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(focused ? Palette.accent : Palette.border).allowsHitTesting(false) }
                .accessibilityLabel(label)
                .toolbar {
                    if focused { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { focused = false } } }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
