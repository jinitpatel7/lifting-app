import SwiftUI

/// Chart settings for the Lifts page.
struct AnalyticsSettingsSheet: View {
    let model: TrainingModel
    @State var settings: AnalyticsSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Charts to show") {
                    ForEach(AnalyticsMetric.allCases) { metric in
                        Toggle(metric.rawValue, isOn: Binding(get: { settings.visible.contains(metric) }, set: {
                            if $0 { settings.visible.insert(metric) } else { settings.visible.remove(metric) }
                        }))
                    }
                }
                plateau
                Section {
                    DisclosureGroup("How estimated 1RM works") {
                        Text(WorkoutAnalytics.formulaHelp).font(.subheadline)
                        if let study = WorkoutAnalytics.study { Link("Validation study", destination: study) }
                    }
                }
            }.listRowBackground(Palette.surface) }
            .navigationTitle("Chart settings").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.storageError = nil; dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if model.updateUserData({ try $0.saveAnalytics(settings) }) { dismiss() } }
                }
            }
            .panelForm()
        }
    }

    private var plateau: some View {
        Section {
            Toggle("Show possible plateau flags", isOn: $settings.plateauEnabled)
            Picker("Plateau metric", selection: $settings.plateauMetric) {
                ForEach(AnalyticsMetric.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("Comparable sessions: \(settings.plateauSessions)", value: $settings.plateauSessions, in: 3...12)
            LabeledContent("Minimum improvement (%)") {
                TextField("Minimum improvement (%)", value: $settings.plateauPercent, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
            Stepper("Training break: \(settings.breakDays) days", value: $settings.breakDays, in: 7...90)
        } header: { Text("Plateau flags") } footer: {
            if let error = model.storageError { Text(error).font(.footnote).foregroundStyle(Palette.red) }
            else { Text("Flags a lift that improves less than this across the window. Deloads and breaks start a new window.").font(.footnote).foregroundStyle(Palette.muted) }
        }
    }
}
