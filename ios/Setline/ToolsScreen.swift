import SwiftUI

struct ToolsScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @State private var memory = ToolsMemory.shared

    var body: some View {
        PageHeading(title: "Tools")
        ToolsBarCard(model: model, unit: unit, entry: entry)
        ToolsRepMaxCard(unit: unit, entry: entry)
        ToolsTimerCard(timer: ToolsTimer.shared)
    }

    private var entry: Binding<ToolsEntry> {
        let key = "\(unit.rawValue)-\(model.isSample)"
        return Binding {
            memory.entries[key] ?? ToolsEntry(gear: .latest(model.records.sessions, unit: unit), unit: unit)
        } set: { memory.entries = [key: $0] }
    }
}

/// What was typed into the tools. Kept while the app runs, and started over when the unit changes.
struct ToolsEntry: Equatable {
    var load: String
    var reps = "5"
    var working: String
    var gear: LiftingGear
    var lift: UUID?

    init(gear: LiftingGear, unit: WeightUnit) {
        load = unit == .lb ? "225" : "100"
        working = load
        self.gear = gear
        #if DEBUG
        // Launch arguments for screenshots, for example: -toolsWorking 227 -toolsPlates "45x2, 10x1"
        let defaults = UserDefaults.standard
        if let text = defaults.string(forKey: "toolsWorking") { working = text }
        if let text = defaults.string(forKey: "toolsLoad") { load = text }
        if let text = defaults.string(forKey: "toolsPlates") { self.gear.plates = text }
        #endif
    }

    static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
    }
}

@MainActor @Observable
final class ToolsMemory {
    static let shared = ToolsMemory()
    var entries: [String: ToolsEntry] = [:]
}

/// A labelled entry box.
struct ToolsField: View {
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .decimalPad
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote.weight(.semibold)).accessibilityHidden(true)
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

/// Two fields side by side, or stacked at the largest text sizes.
struct ToolsPair<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
        layout { content() }
    }
}
