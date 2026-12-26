import SwiftUI

struct WeightSheet: View {
    let model: TrainingModel
    let day: WorkoutDate
    let unit: WeightUnit
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Bodyweight (\(unit.rawValue))", text: $entry)
                        .keyboardType(.decimalPad).focused($focused)
                        .accessibilityLabel("Bodyweight in \(unit.name.lowercased())")
                        .frame(minHeight: 44)
                    Button {
                        let existing = model.bodyweight(on: day)
                        let kilograms = existing.flatMap { unit.display($0, fractionDigits: 1...1) == entry ? $0 : nil }
                            ?? unit.kilograms(for: entry)
                        if let kilograms, model.recordBodyweight(kilograms, on: day) {
                            model.storageError = nil
                            dismiss()
                        }
                    } label: {
                        Label("Save entry", systemImage: "checkmark").frame(minHeight: 44)
                    }
                    .disabled(unit.kilograms(for: entry) == nil)
                } header: {
                    Text(day.long)
                } footer: {
                    if let error = model.storageError { Text(error).foregroundStyle(Palette.red) }
                }
            }
            .navigationTitle("Log bodyweight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .panelForm()
            .onAppear {
                if let kilograms = model.bodyweight(on: day) {
                    entry = unit.display(kilograms, fractionDigits: 1...1)
                }
                focused = true
            }
        }
    }
}
