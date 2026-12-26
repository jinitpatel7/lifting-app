import SwiftUI

/// A large number over a scale that slides under a fixed needle. Drag, flick, step or use VoiceOver's adjust gesture.
struct SetupRuler: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    /// Ticks between the tall, labelled ones.
    var group = 10
    /// Bends the scale like a bathroom scale's dial.
    var curved = false
    /// A second mark on the scale, such as the current weight.
    var mark: Double? = nil
    let name: String
    let readout: (Double) -> String
    var suffix = ""
    var note: String? = nil
    let tick: (Double) -> String
    let spoken: (Double) -> String
    @State private var position: Double?
    @State private var grabbed: Double?
    @Environment(\.accessibilityReduceMotion) private var calm

    private static let spacing: CGFloat = 11

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                nudge("minus", by: -1)
                number.frame(maxWidth: .infinity)
                nudge("plus", by: 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name).accessibilityValue(spoken(value))
            .accessibilityAdjustableAction { move(by: $0 == .increment ? 1 : -1) }
            face
        }
        .sensoryFeedback(.selection, trigger: value)
        .onChange(of: value) { if grabbed == nil, position != value { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { position = value } } }
    }

    private var number: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(readout(value)).font(.panel(60, relativeTo: .largeTitle).weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                if !suffix.isEmpty { Text(suffix).font(.title3).foregroundStyle(Palette.muted) }
            }
            .lineLimit(1).minimumScaleFactor(0.4).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            if let note { Text(note).font(.subheadline).foregroundStyle(Palette.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) }
        }
        // Keeps the number large when the page is tight; the page scrolls instead.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var face: some View {
        SetupRulerFace(position: position ?? value, range: range, step: step, group: group, curved: curved, mark: mark, spacing: Self.spacing, tick: tick)
            .frame(height: curved ? 130 : 78).contentShape(Rectangle())
            .highPriorityGesture(drag)
            .accessibilityHidden(true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { change in
                let start = grabbed ?? position ?? value
                grabbed = start
                let next = clamp(start - change.translation.width / Self.spacing * step)
                position = next
                value = snap(next)
            }
            .onEnded { change in
                let end = snap(clamp((grabbed ?? value) - change.predictedEndTranslation.width / Self.spacing * step))
                withAnimation(calm ? nil : .easeOut(duration: 0.45)) { position = end }
                value = end
                grabbed = nil
            }
    }

    private func nudge(_ symbol: String, by steps: Double) -> some View {
        Button { move(by: steps) } label: { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 24, height: 28) }
            .buttonStyle(SecondaryButton()).buttonRepeatBehavior(.enabled)
            .disabled(steps < 0 ? value <= range.lowerBound : value >= range.upperBound)
    }

    private func move(by steps: Double) { value = snap(clamp(value + steps * step)) }
    private func clamp(_ value: Double) -> Double { min(range.upperBound, max(range.lowerBound, value)) }
    private func snap(_ value: Double) -> Double { (value / step).rounded() * step }
}

/// Animatable, so a flick glides instead of jumping.
private struct SetupRulerFace: View, Animatable {
    var position: Double
    let range: ClosedRange<Double>
    let step: Double
    let group: Int
    let curved: Bool
    let mark: Double?
    let spacing: CGFloat
    let tick: (Double) -> String

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Entrance(duration: 0.6) { arrive in
            Canvas { context, size in draw(context, size, arrive) }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: panelRadius))
        .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border).allowsHitTesting(false) }
        .clipShape(RoundedRectangle(cornerRadius: panelRadius))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ arrive: Double) {
        let middle = size.width / 2, top: CGFloat = curved ? 14 : 0
        // The center of the dial sits well below the card, so the scale only bends gently.
        let radius: CGFloat = 300
        func place(_ offset: CGFloat, _ depth: CGFloat) -> CGPoint {
            guard curved else { return CGPoint(x: middle + offset, y: top + depth) }
            let angle = offset / radius
            return CGPoint(x: middle + sin(angle) * (radius - depth), y: top + radius - cos(angle) * (radius - depth))
        }
        let reach = Int(middle / spacing) + 3, center = Int((position / step).rounded())
        for index in (center - reach)...(center + reach) {
            let value = Double(index) * step
            guard value >= range.lowerBound - step / 2, value <= range.upperBound + step / 2 else { continue }
            let offset = CGFloat(value / step - position / step) * spacing
            let share = max(0, 1 - abs(offset) / middle)
            guard share > 1 - arrive * 1.05 else { continue }
            let tall = index % group == 0, half = group % 2 == 0 && index % (group / 2) == 0
            var path = Path()
            path.move(to: place(offset, 0)); path.addLine(to: place(offset, tall ? 34 : half ? 25 : 17))
            context.stroke(path, with: .color((tall ? Palette.text : Palette.line).opacity(0.25 + 0.75 * share)), lineWidth: tall ? 2 : 1.2)
            let label = place(offset, 50)
            if tall, label.y < size.height - 9 {
                var text = context
                text.opacity = 0.2 + 0.8 * share
                text.draw(Text(tick(value)).font(.custom("Outfit", fixedSize: 14)).fontWeight(.medium).foregroundStyle(Palette.muted), at: label)
            }
        }
        if let mark {
            // Waits at the edge when it is off the scale.
            let offset = min(middle - 8, max(8 - middle, CGFloat((mark - position) / step) * spacing))
            var flag = Path()
            flag.move(to: place(offset, 0)); flag.addLine(to: place(offset, 34))
            context.stroke(flag, with: .color(Palette.good), lineWidth: 3)
        }
        var needle = Path()
        needle.move(to: CGPoint(x: middle, y: 0)); needle.addLine(to: CGPoint(x: middle, y: top + 40))
        context.stroke(needle, with: .color(Palette.accent.opacity(arrive)), lineWidth: 3)
    }
}

/// One column of a date, snapping to a row. Used in place of the system wheel so it matches the panel.
struct SetupWheel: View {
    static let row: CGFloat = 44
    let name: String
    let values: ClosedRange<Int>
    let value: Int
    let label: (Int) -> String
    let choose: (Int) -> Void
    @State private var centered: Int?
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(values, id: \.self) { item in
                    Text(label(item)).font(.custom("Chakra Petch", fixedSize: 24)).fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(item == value ? Palette.ink : Palette.muted)
                        .frame(maxWidth: .infinity).frame(height: Self.row).contentShape(Rectangle())
                        .onTapGesture { withAnimation(calm ? nil : .easeOut(duration: 0.25)) { centered = item } }
                        .scrollTransition(.interactive, axis: .vertical) { view, phase in view.opacity(1 - abs(phase.value) * 0.7) }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.vertical, Self.row * 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned).scrollPosition(id: $centered, anchor: .center)
        .frame(height: Self.row * 5)
        .onAppear { centered = value }
        .onChange(of: centered) { if let centered, centered != value, values.contains(centered) { choose(centered) } }
        .onChange(of: value) { if centered != value { centered = value } }
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(label(value))
        .accessibilityAdjustableAction { choose(min(values.upperBound, max(values.lowerBound, value + ($0 == .increment ? 1 : -1)))) }
    }
}

/// A large tappable answer.
struct SetupTile<Art: View>: View {
    let title: String
    var note: String? = nil
    let selected: Bool
    var horizontal = false
    let choose: () -> Void
    @ViewBuilder let art: () -> Art
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        Button { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { choose() } } label: {
            layout {
                art().accessibilityHidden(true)
                VStack(alignment: horizontal ? .leading : .center, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(selected ? Palette.ink : Palette.text)
                    if let note { Text(note).font(.footnote).foregroundStyle(Palette.muted) }
                }
                .multilineTextAlignment(horizontal ? .leading : .center).fixedSize(horizontal: false, vertical: true)
                if horizontal { Spacer(minLength: 0) }
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: horizontal ? nil : .infinity).frame(minHeight: 60)
            .background(selected ? Palette.lavender : Palette.surface, in: RoundedRectangle(cornerRadius: panelRadius))
            .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(selected ? Palette.accent : Palette.border, lineWidth: selected ? 2 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: selected)
    }

    private var layout: AnyLayout { horizontal ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 10)) }
}

/// The front of a figure, cropped so `size` is head to foot.
struct SetupBody: View {
    let figure: BodyFigure
    let selected: Bool
    var size: CGFloat = 120

    var body: some View {
        let unit = size / 800
        MuscleFigure(side: .front) { _ in selected ? Palette.mark : Palette.mapOlder }
            .environment(\.bodyFigure, figure)
            .frame(height: BodyMapArt.size.height * unit)
            .padding(.top, -18 * unit).padding(.bottom, -12 * unit)
    }
}

/// A plate seen from the side of the bar.
struct SetupPlate: View {
    let text: String
    let selected: Bool

    var body: some View {
        ZStack {
            Circle().fill(selected ? Palette.mark : Palette.strong)
            Circle().strokeBorder(selected ? Palette.markSoft : Palette.line, lineWidth: 2).padding(7)
            Circle().fill(Palette.background).frame(width: 18, height: 18)
            Text(text).font(.custom("Chakra Petch", fixedSize: 20)).fontWeight(.bold).foregroundStyle(selected ? .white : Palette.text).offset(y: -30)
        }
        .frame(width: 112, height: 112)
    }
}

/// How far through setup someone is.
struct SetupTrack: View {
    let steps: [SetupStep]
    let step: SetupStep
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let index = steps.firstIndex(of: step) ?? 0
        HStack(spacing: 3) {
            ForEach(steps) { item in
                Rectangle().fill(Palette.strong)
                    .overlay(alignment: .leading) { Rectangle().fill(Palette.mark).scaleEffect(x: (steps.firstIndex(of: item) ?? 0) <= index ? 1 : 0, anchor: .leading) }
                    .frame(height: 6)
            }
        }
        .animation(calm ? nil : .easeOut(duration: 0.35), value: index)
        .accessibilityElement(children: .ignore).accessibilityLabel("Step \(index + 1) of \(steps.count)")
    }
}
