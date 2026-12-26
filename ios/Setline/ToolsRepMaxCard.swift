import SwiftUI

struct ToolsRepMaxCard: View {
    let unit: WeightUnit
    @Binding var entry: ToolsEntry

    private var estimate: Double? {
        guard let load = ToolsEntry.number(entry.load), let reps = ToolsEntry.number(entry.reps).flatMap(Int.init(exactly:)) else { return nil }
        return LiftingTools.repMax(load: load, reps: reps)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeading(title: "Rep max")
            ToolsPair {
                ToolsField(label: "Weight lifted (\(unit.rawValue))", text: $entry.load)
                ToolsField(label: "Reps", text: $entry.reps, keyboard: .numberPad)
            }
            if let estimate {
                HeroNumber(value: tenth(estimate), unit: "\(unit.rawValue) estimated 1RM")
                table(estimate)
            } else { Hint("Enter a weight and 1 to 10 reps.") }
            Hint("Epley formula, the same one History uses. It assumes a hard set, and gets less reliable as reps climb.")
        }
        .panel()
    }

    private func table(_ max: Double) -> some View {
        VStack(spacing: 0) {
            ForEach(LiftingTools.repTable(max)) { row in
                ToolsRepRow(reps: row.reps, percent: row.percent, load: "\(tenth(row.load)) \(unit.rawValue)")
            }
        }
    }

    private func tenth(_ value: Double) -> String { LiftingTools.text((value * 10).rounded() / 10) }
}

private struct ToolsRepRow: View {
    let reps: Int
    let percent: Double
    let load: String
    @ScaledMetric(relativeTo: .subheadline) private var repWidth = 56.0
    @ScaledMetric(relativeTo: .subheadline) private var loadWidth = 84.0
    @ScaledMetric(relativeTo: .footnote) private var percentWidth = 40.0
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text("\(reps) \(reps == 1 ? "rep" : "reps")").font(.subheadline).lineLimit(1).fixedSize().frame(minWidth: size.isAccessibilitySize ? nil : repWidth, alignment: .leading)
                if size.isAccessibilitySize { Spacer(minLength: 0) } else { bar }
                Text(load).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7).frame(width: size.isAccessibilitySize ? nil : loadWidth, alignment: .trailing)
                Text("\(Int(percent.rounded()))%").font(.footnote).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.7).frame(width: size.isAccessibilitySize ? nil : percentWidth, alignment: .trailing)
            }
            if size.isAccessibilitySize { bar }
        }
        .monospacedDigit().padding(.vertical, 7)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reps) \(reps == 1 ? "rep" : "reps"), \(load), \(Int(percent.rounded())) percent")
    }

    private var bar: some View {
        // Later rows take a little longer, so the table draws from the top down.
        Entrance(duration: 0.45 + Double(reps) * 0.04) { progress in
            GeometryReader { Rectangle().fill(Palette.mark).frame(width: $0.size.width * min(1, percent / 100) * progress) }
        }
        .frame(height: 8)
    }
}
