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
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceTransparency) private var systemOpaque

    var body: some View {
        PageHeading(title: "Settings")
        AccountCard()
        VStack(alignment: .leading, spacing: 12) {
            title("Appearance", icon: "sun.max")
            SelectionControl(label: "Appearance", selection: $appearance, options: Appearance.allCases, title: \.rawValue)
            Divider()
            Toggle(isOn: $opaque) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reduce transparency").font(.subheadline.weight(.semibold))
                    Text(systemOpaque ? "Solid navigation is enabled by your iPhone settings." : "Use a solid background for navigation.")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }
            .frame(minHeight: 44)
            .tint(Palette.action)
        }
        .padding(14).surface()
        VStack(alignment: .leading, spacing: 12) {
            title("Weight units", icon: "scalemass")
            SelectionControl(label: "Weight units", selection: $unit, options: WeightUnit.allCases, title: \.name)
        }
        .padding(14).surface()
        VStack(alignment: .leading, spacing: 10) {
            title("Local data", icon: "info.circle")
            Text("Your training data is stored on this iPhone. Sample data has its own preview and storage.")
                .font(.subheadline).foregroundStyle(Palette.muted)
            Button("Data portability", action: { router.sheet = .portability }).buttonStyle(SecondaryButton())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).surface()
        WorkoutConvenienceSettings(reminders: reminders)
        WorkoutScoreSettings(model: model)
    }

    private func title(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            IconTile(symbol: icon, size: 32)
            CardHeading(title: title)
        }
    }
}
