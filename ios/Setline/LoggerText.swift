import SwiftUI

/// Short set descriptions for the logger and the finish summary, such as "225 lb × 6 · RIR 2".
enum LoggerText {
    static func amount(_ value: SetAmount?, unit: WeightUnit) -> String? {
        switch value {
        case .weight(let mass): unit.load(mass.kilograms)
        case .addedLoad(let mass): unit.load(mass.kilograms) + " added"
        case .assistance(let mass): unit.load(mass.kilograms) + " assistance"
        case .durationSeconds(let seconds): "\(LiftingTools.text(seconds)) s"
        case .distanceMeters(let meters): "\(LiftingTools.text(meters)) m"
        case .machineSetting(let setting): "Setting \(setting)"
        case nil: nil
        }
    }

    private static func pair(_ load: String?, _ reps: String?) -> String? {
        if let load, let reps { return "\(load) × \(reps)" }
        return load ?? reps.map { "\($0) reps" }
    }

    static func plan(_ block: SetPrescription, _ measurement: Measurement, unit: WeightUnit, details: Bool = true) -> String {
        let reps = block.reps.map { $0.label + (measurement.repCounting == .total ? "" : " a side") }
        var parts = [pair(amount(block.target, unit: unit), reps)]
        if details {
            if let structure = block.structure, structure != .straight { parts.append(structure.rawValue.lowercased()) }
            if block.amrap == true { parts.append("AMRAP") }
            switch block.effort {
            case .failure: parts.append("to failure")
            case .rpe(let value): parts.append("RPE \(value.formatted())")
            case nil: parts.append(block.repsInReserve.map { "RIR \($0)" })
            }
        }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    static func result(_ set: PerformedSet, unit: WeightUnit, effort: Bool = true) -> String {
        var load = amount(set.amount, unit: unit)
        if let left = load, let right = amount(set.rightAmount, unit: unit) { load = "\(left) / \(right)" }
        let reps: String? = switch set.repetitions {
        case .total(let count), .perSide(let count): String(count)
        case .separateSides(let left, let right): "\(left)/\(right)"
        case nil: nil
        }
        let felt = set.effortOutcome == .failure ? "to failure" : set.actualRIR.map { "RIR \($0)" } ?? set.actualRPE.map { "RPE \($0.formatted())" }
        return [pair(load, reps), effort ? felt : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A section that opens in place. The logger keeps it open from one set to the next.
struct LoggerDisclosure<Content: View>: View {
    let title: String
    @Binding var open: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0))
                    Text(title).font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Palette.purple).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { content().padding(.bottom, 8) }
        }
    }
}

/// A labelled box for text. It keeps what is typed and follows changes made elsewhere, such as a step, undo or the Watch.
struct LoggerInput: View {
    let label: String
    let value: String
    var keyboard: UIKeyboardType = .decimalPad
    var large = false
    var multiline = false
    let typing: FocusState<Bool>.Binding
    let commit: (String) -> Void
    @State private var text = ""
    @State private var sent: String?

    var body: some View {
        VStack(alignment: large ? .center : .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(Palette.muted).accessibilityHidden(true)
            TextField("", text: $text, axis: multiline ? .vertical : .horizontal)
                .font(large ? .panel(30, relativeTo: .title).weight(.semibold) : .body)
                .foregroundStyle(Palette.ink).monospacedDigit()
                .multilineTextAlignment(large ? .center : .leading)
                .keyboardType(keyboard).autocorrectionDisabled(!multiline)
                .focused(typing)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: large ? 54 : 44)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.line, lineWidth: 1).allowsHitTesting(false) }
                .accessibilityLabel(label)
        }
        .onAppear { text = multiline ? value : WorkoutSetInput.tidy(value) }
        .onChange(of: value) { if value != sent { text = multiline ? value : WorkoutSetInput.tidy(value) }; sent = nil }
        .onChange(of: text) {
            guard text != (multiline ? value : WorkoutSetInput.tidy(value)), text != value else { return }
            sent = text
            commit(text)
        }
    }
}
