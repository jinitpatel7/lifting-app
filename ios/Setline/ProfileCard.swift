import SwiftUI

/// The answers from setup, on Settings. Each one opens its own question again.
struct ProfileCard: View {
    let model: TrainingModel
    @Binding var unit: WeightUnit
    /// Opens the full setup. Nil in the sample.
    let start: (() -> Void)?
    @State private var editing: SetupStep? = ProfileCard.opened
    @AppStorage(BackupOptions.profileKey) private var inBackups = false

    private static var opened: SetupStep? {
        #if DEBUG
        // Launch argument for screenshots: -editProfile height
        return UserDefaults.standard.string(forKey: "editProfile").flatMap(SetupStep.init)
        #else
        return nil
        #endif
    }

    var body: some View {
        let profile = model.records.profile
        VStack(alignment: .leading, spacing: 12) {
            SettingsHeading(title: "Profile", icon: "person.text.rectangle")
            if let profile { answers(profile) }
            else if let start { Button("Set up profile", action: start).buttonStyle(SecondaryButton(fullWidth: true)) }
        }
        .panel()
        .sheet(item: $editing) { ProfileEditor(model: model, step: $0, unit: $unit) }
    }

    @ViewBuilder private func answers(_ profile: TrainerProfile) -> some View {
        ReadingGrid {
            ForEach(ProfileReading.body(model.records, unit: unit)) { reading in
                Button { editing = reading.step } label: { ReadingTile(label: reading.label, value: reading.value, suffix: reading.suffix).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityHint("Edit")
            }
        }
        VStack(spacing: 0) {
            row(.name, "First name", profile.name)
            row(.sex, "Sex", profile.sex?.label)
            row(.experience, "Lifting", profile.experience?.label)
            row(.focus, "Main goal", profile.focus?.label)
        }
        if start != nil { SettingsToggle(title: "Include in backups", note: "Backup files are not locked.", isOn: $inBackups) }
    }

    private func row(_ step: SetupStep, _ label: String, _ value: String?) -> some View {
        Button { editing = step } label: {
            HStack(spacing: 8) {
                Text(label).foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
                Text(value ?? "Add").fontWeight(.semibold).foregroundStyle(value == nil ? Palette.purple : Palette.ink).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted).accessibilityHidden(true)
            }
            .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Edit")
        .overlay(alignment: .bottom) { SettingsRule() }
    }
}

/// One question on its own.
private struct ProfileEditor: View {
    let model: TrainingModel
    let step: SetupStep
    @Binding var unit: WeightUnit
    @State private var draft: SetupDraft
    @Environment(\.dismiss) private var dismiss

    init(model: TrainingModel, step: SetupStep, unit: Binding<WeightUnit>) {
        self.model = model
        self.step = step
        _unit = unit
        _draft = State(initialValue: SetupDraft(records: model.records, unit: unit.wrappedValue))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    SetupQuestion(step: step, draft: $draft, model: model, unit: $unit)
                    if let problem = model.storageError { Text(problem).font(.footnote).foregroundStyle(Palette.red) }
                    VStack(spacing: 10) {
                        Button("Save") { if model.saveSetup(draft, step: step, unit: unit) { dismiss() } }
                            .buttonStyle(PrimaryButton(fullWidth: true)).disabled(!draft.answers(step))
                        if canClear { Button("Remove answer") { if model.clearSetup(step) { dismiss() } }.buttonStyle(SecondaryButton(fullWidth: true)) }
                    }
                }
                .padding(20).frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(step.question).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .foregroundStyle(Palette.text).tint(Palette.accent).font(.body)
        .onDisappear { model.storageError = nil }
    }

    private var canClear: Bool {
        guard let profile = model.records.profile else { return false }
        return switch step {
        case .name: profile.name != nil
        case .sex: profile.sex != nil
        case .birthDate: profile.birthDate != nil
        case .height: profile.heightCentimeters != nil
        case .bodyFat: profile.bodyFatPercent != nil
        case .experience: profile.experience != nil
        case .focus: profile.focus != nil
        default: false
        }
    }
}
