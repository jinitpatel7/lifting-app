import SwiftUI

struct WeightSheet: View {
    let model: TrainingModel
    let day: WorkoutDate
    let unit: WeightUnit
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""
    @State private var height: CGFloat = 300
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heading
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bodyweight (\(unit.rawValue))").font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).accessibilityHidden(true)
                    field
                }
                if let error = model.storageError {
                    Text(error).font(.footnote).foregroundStyle(Palette.red).fixedSize(horizontal: false, vertical: true)
                }
                Button(action: save) { Label("Save entry", systemImage: "checkmark") }
                    .buttonStyle(PrimaryButton(fullWidth: true)).disabled(unit.kilograms(for: entry) == nil)
            }
            .padding(18).frame(maxWidth: 590).frame(maxWidth: .infinity)
            .background { GeometryReader { Color.clear.preference(key: WeightSheetHeight.self, value: $0.size.height) } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onPreferenceChange(WeightSheetHeight.self) { height = $0 }
        .background(Palette.surface.ignoresSafeArea())
        .foregroundStyle(Palette.text).tint(Palette.accent)
        .presentationDetents([.height(max(200, height)), .large])
        .onAppear {
            if let existing = model.bodyweight(on: day) { entry = shown(existing) }
            focused = true
        }
    }

    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Log bodyweight").font(.title2.weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text(day.long).font(.subheadline).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Palette.muted).accessibilityLabel("Close")
            .padding(.top, -8).padding(.trailing, -10)
        }
    }

    private var field: some View {
        TextField("", text: $entry)
            .font(.panel(34, relativeTo: .largeTitle).weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
            .keyboardType(.decimalPad).focused($focused).onSubmit(save)
            .padding(.horizontal, 12).frame(minHeight: 60)
            .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
            .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(focused ? Palette.accent : Palette.border).allowsHitTesting(false) }
            .accessibilityLabel("Bodyweight in \(unit.name.lowercased())")
    }

    private func shown(_ kilograms: Double) -> String { unit.display(kilograms, fractionDigits: 0...1) }

    private func save() {
        // An untouched reading keeps its exact stored mass instead of the rounded one on screen.
        let kept = model.bodyweight(on: day).flatMap { shown($0) == entry ? $0 : nil }
        guard let kilograms = kept ?? unit.kilograms(for: entry), model.recordBodyweight(kilograms, on: day) else { return }
        model.storageError = nil
        Haptics.play(.success)
        dismiss()
    }
}

private struct WeightSheetHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
