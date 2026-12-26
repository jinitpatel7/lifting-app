import SwiftUI

/// First launch, before there is any training data.
struct LandingScreen: View {
    let account: AccountModel
    /// Start using the app without an account, or after signing in.
    let finish: () -> Void
    /// Open the sample lifter.
    let explore: () -> Void
    @State private var form = AccountForm()
    @State private var opening: Opening?
    @Environment(\.colorScheme) private var scheme

    private struct Opening: Identifiable { let id = UUID(); let step: AccountSheet.Step }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 14) {
                    LandingDial().frame(maxWidth: 360).frame(minHeight: 210, maxHeight: .infinity)
                    Text("Setline").font(.panel(44, relativeTo: .largeTitle).weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    controls
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(maxWidth: 460).frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { ZStack { Palette.background; LandingGrid() }.ignoresSafeArea() }
        .foregroundStyle(Palette.text)
        .sheet(item: $opening) { AccountSheet(account: account, start: $0.step).preferredColorScheme(scheme) }
        .onChange(of: account.user?.id) { advance() }
        .onChange(of: account.settled) { advance() }
        .onChange(of: account.question) { advance() }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            AccountProviderButtons(account: account, form: form, email: { opening = Opening(step: .email(create: $0)) })
            if let message = form.message { Text(message).font(.footnote).foregroundStyle(Palette.red).multilineTextAlignment(.center) }
            Rectangle().fill(Palette.border).frame(height: 1).padding(.vertical, 2)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { without; sample }
                VStack(spacing: 8) { without; sample }
            }
        }
        .disabled(form.busy)
        .overlay { if form.busy { ProgressView().controlSize(.large) } }
    }

    private var without: some View {
        Button(action: finish) { Text("Continue without an account").fixedSize() }.buttonStyle(LandingChoice())
    }
    private var sample: some View {
        Button(action: explore) { Text("Explore with sample data").fixedSize() }.buttonStyle(LandingChoice())
    }

    /// Enters the app once the account's data has arrived, or shows the question it raised.
    private func advance() {
        guard account.user != nil, account.settled else { return }
        if account.question == nil { opening = nil; finish() }
        else if opening == nil { opening = Opening(step: .home) }
    }
}

private struct LandingChoice: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(Palette.purple)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct LandingGrid: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: size.width / 2 - 320, through: size.width / 2 + 320, by: 32) { lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height)) }
            for y in stride(from: 0, through: size.height, by: 32) { lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)) }
            context.stroke(lines, with: .color(Palette.border.opacity(0.35)), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}

/// The body map inside a dial. A needle sweeps the scale while the muscles light up one after another.
private struct LandingDial: View {
    private static let order: [MuscleGroup] = [.quads, .adductors, .calves, .shins, .core, .chest, .shoulders, .biceps, .forearms, .traps, .lats, .triceps, .lowerBack, .glutes, .hamstrings]
    private static let period = 9.0
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var began = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { context in
            let elapsed = calm ? Self.period * 0.72 : context.date.timeIntervalSince(began)
            dial(at: elapsed)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Muscle map").accessibilityAddTraits(.isImage)
    }

    private func dial(at elapsed: Double) -> some View {
        let turn = (elapsed / Self.period).truncatingRemainder(dividingBy: 1)
        // Up for most of the turn, then quickly back.
        let sweep = turn < 0.85 ? ease(turn / 0.85) : 1 - ease((turn - 0.85) / 0.15)
        let arrive = calm ? 1 : ease(min(1, elapsed / 0.9))
        return GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                ticks(sweep: sweep, arrive: arrive)
                HStack(spacing: side * 0.05) {
                    ForEach(BodySide.allCases) { body in MuscleFigure(side: body) { color($0, at: sweep) } }
                }
                .frame(height: side * 0.65).offset(y: -side * 0.01).opacity(arrive)
                Text("\(Int((sweep * 100).rounded()))").font(.custom("Chakra Petch", fixedSize: side * 0.085)).fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(Palette.ink).offset(y: side * 0.41).opacity(arrive)
            }
            .frame(width: side, height: side).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func ease(_ value: Double) -> Double { value * value * (3 - 2 * value) }

    private func color(_ group: MuscleGroup, at sweep: Double) -> Color? {
        guard let index = Self.order.firstIndex(of: group) else { return nil }
        let level = (sweep * Double(Self.order.count) - Double(index)) * 1.4
        return level <= 0 ? nil : Palette.level(min(4, Int(level) + 1))
    }

    private func ticks(sweep: Double, arrive: Double) -> some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2, center = CGPoint(x: size.width / 2, y: size.height / 2)
            func point(_ share: Double, _ distance: Double) -> CGPoint {
                let angle = (135 + 270 * share) * .pi / 180
                return CGPoint(x: center.x + cos(angle) * radius * distance, y: center.y + sin(angle) * radius * distance)
            }
            for index in 0...90 {
                let share = Double(index) / 90
                guard share <= arrive else { break }
                var tick = Path()
                tick.move(to: point(share, 0.985))
                tick.addLine(to: point(share, index % 10 == 0 ? 0.88 : 0.93))
                context.stroke(tick, with: .color(share <= sweep ? Palette.accent : Palette.line.opacity(0.55)), lineWidth: index % 10 == 0 ? 2.5 : 1.5)
            }
            var needle = Path()
            needle.move(to: point(sweep, 1)); needle.addLine(to: point(sweep, 0.82))
            context.stroke(needle, with: .color(Palette.ink.opacity(arrive)), lineWidth: 3)
        }
    }
}
