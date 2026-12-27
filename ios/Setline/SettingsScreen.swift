import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"

    var id: Self { self }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsScreen: View {
    let model: TrainingModel
    @Binding var appearance: Appearance
    @Binding var opaque: Bool
    @Binding var unit: WeightUnit
    let reminders: WorkoutReminderCoordinator
    @AppStorage(Haptics.key) private var haptics = true
    var startSetup: () -> Void = {}
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceTransparency) private var systemOpaque

    var body: some View {
        AccountCard()
        ProfileCard(model: model, unit: $unit, start: model.isSample ? nil : startSetup)
        VStack(alignment: .leading, spacing: 12) {
            SettingsHeading(title: "Appearance", icon: "sun.max")
            SelectionControl(label: "Appearance", selection: $appearance, options: Appearance.allCases, title: \.rawValue)
            SettingsRule()
            SettingsToggle(title: "Reduce transparency",
                note: systemOpaque ? "Already on in your iPhone settings." : "Use a solid background for navigation.", isOn: $opaque)
            SettingsRule()
            SettingsToggle(title: "Vibration", note: "Feel logged sets, the end of rest and taps.", isOn: $haptics)
        }
        .panel()
        VStack(alignment: .leading, spacing: 12) {
            SettingsHeading(title: "Weight units", icon: "scalemass")
            SelectionControl(label: "Weight units", selection: $unit, options: WeightUnit.allCases, title: \.name)
        }
        .panel()
        SettingsGoalCard(model: model)
        SettingsWeightGoalCard(model: model, unit: unit)
        WorkoutConvenienceSettings(reminders: reminders)
        SettingsScoreCard(model: model)
        VStack(alignment: .leading, spacing: 12) {
            SettingsHeading(title: "Your data", icon: "square.and.arrow.up")
            Hint("Your training is saved on this iPhone. Sample data is kept apart.")
            Button("Export or restore") { router.sheet = .portability }.buttonStyle(SecondaryButton())
        }
        .panel()
    }
}
