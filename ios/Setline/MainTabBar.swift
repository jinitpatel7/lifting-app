import SwiftUI

/// The five tabs in a floating glass capsule, with Today raised in the center and the open workout above them.
struct MainTabBar: View {
    @Binding var tab: MainTab
    let session: WorkoutSession?
    /// Whether today still has something to do, shown as a dot from the other tabs.
    let due: Bool
    /// Reduce Transparency, or the same choice in Settings.
    let solid: Bool
    let resume: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @Namespace private var space
    @State private var taps = 0
    @State private var bottomInset: CGFloat = 0

    var body: some View {
        VStack(spacing: 6) {
            if let session { ActiveWorkoutBar(session: session, solid: solid, resume: resume) }
            tabs
        }
        .frame(maxWidth: 480).padding(.horizontal, 14)
        // Sits a little into the home indicator's margin, or just off the edge on phones with a Home button.
        .padding(.bottom, bottomInset > 0 && bottomInset < 60 ? -8 : 8)
        .frame(maxWidth: .infinity)
        .background { fade }
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.safeAreaInsets.bottom, initial: true) { bottomInset = proxy.safeAreaInsets.bottom }
            }
            .allowsHitTesting(false)
        }
        .haptic(.select, trigger: taps)
        #if DEBUG
        .modifier(BarPreview())
        #endif
    }

    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(MainTab.allCases) { item in
                TabItem(item: item, selected: item == tab, due: due && item == .today && item != tab, space: space) {
                    if item != tab { taps += 1; tab = item }
                }
            }
        }
        .padding(.horizontal, 8)
        .background { marker }
        .overlay { TodayArc(selected: tab == .today) }
        .background { FloatingGlass(shape: DomedCapsule(), solid: solid) }
        .animation(calm ? nil : .spring(response: 0.36, dampingFraction: 0.8), value: tab)
        .accessibilityElement(children: .contain).accessibilityLabel("Main navigation")
    }

    /// One glow and one dot that travel to the selected tab.
    private var marker: some View {
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [Palette.accent.opacity(0.34), Palette.accent.opacity(0)], center: .center, startRadius: 0, endRadius: 27))
                .matchedGeometryEffect(id: TabSpot(tab: tab, part: .glow), in: space, isSource: false)
            Circle().fill(Palette.accent)
                .shadow(color: Palette.accent.opacity(0.8), radius: 3)
                .matchedGeometryEffect(id: TabSpot(tab: tab, part: .dot), in: space, isSource: false)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Content dims only around the capsule's lower edge, so it never reads as a strip.
    private var fade: some View {
        VStack(spacing: 0) {
            Color.clear
            LinearGradient(colors: [Palette.background.opacity(0), Palette.background.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .frame(height: 24 + bottomInset.clamped(to: 0...40))
        }
        .ignoresSafeArea(edges: .bottom).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}

private struct TabSpot: Hashable {
    enum Part { case glow, dot }
    let tab: MainTab
    let part: Part
}

private struct TabItem: View {
    let item: MainTab
    let selected: Bool
    let due: Bool
    let space: Namespace.ID
    let select: () -> Void

    private var raised: Bool { item == .today }

    var body: some View {
        Button(action: select) {
            VStack(spacing: 2) {
                Image(systemName: item.icon)
                    .font(.system(size: raised ? 31 : 20, weight: raised ? .semibold : .medium))
                    .frame(height: raised ? 37 : 25)
                    .background {
                        Color.clear.frame(width: 54, height: 54)
                            .matchedGeometryEffect(id: TabSpot(tab: item, part: .glow), in: space)
                    }
                    .overlay(alignment: .topTrailing) { if due { Circle().fill(Palette.accent).frame(width: 8, height: 8).offset(x: 6) } }
                    .accessibilityHidden(true)
                // The empty line keeps every icon level when a long label shrinks to fit.
                Text(" ").frame(maxWidth: .infinity)
                    .overlay { Text(item.rawValue).lineLimit(1).minimumScaleFactor(0.7) }
                    .font(.caption2.weight(selected || raised ? .semibold : .medium))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                Color.clear.frame(width: 4, height: 4)
                    .matchedGeometryEffect(id: TabSpot(tab: item, part: .dot), in: space)
            }
            .padding(.bottom, 7).padding(.horizontal, 1)
            .frame(maxWidth: .infinity, minHeight: DomeMetrics.row + DomeMetrics.rise, alignment: .bottom)
            .foregroundStyle(selected ? Palette.purple : raised ? Palette.ink : Palette.text)
            .contentShape(.interaction, TabTarget(raised: raised)).contentShape(.accessibility, Rectangle())
        }
        .buttonStyle(TabPress())
        .accessibilityLabel(item.rawValue).accessibilityValue(due ? "To do" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(item.rawValue, systemImage: item.icon) }
    }
}

private struct TabPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var calm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !calm ? 0.93 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(calm ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private enum DomeMetrics {
    static let row: CGFloat = 64
    /// How far Today rises above the capsule.
    static let rise: CGFloat = 15
    static let radius: CGFloat = 37
    /// The curve that joins the dome to the capsule.
    static let fillet: CGFloat = 9
}

/// A tab's touch area. Today's covers its dome, without the empty corners beside it.
private struct TabTarget: Shape {
    let raised: Bool

    func path(in rect: CGRect) -> Path {
        // Every tab is as tall as Today, so VoiceOver reads them left to right; touches stay on the visible glass.
        var path = Path(CGRect(x: rect.minX, y: rect.minY + DomeMetrics.rise, width: rect.width, height: rect.height - DomeMetrics.rise))
        if raised { path.addEllipse(in: CGRect(x: rect.midX - DomeMetrics.radius, y: rect.minY, width: DomeMetrics.radius * 2, height: DomeMetrics.radius * 2)) }
        return path
    }
}

/// A capsule whose top edge swells into a round dome at the center.
private struct DomedCapsule: InsettableShape {
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> DomedCapsule { DomedCapsule(inset: inset + amount) }

    func path(in rect: CGRect) -> Path {
        let top = rect.minY + DomeMetrics.rise + inset, bottom = rect.maxY - inset
        let left = rect.minX + inset, right = rect.maxX - inset
        let end = min((bottom - top) / 2, 34 - inset)
        let radius = DomeMetrics.radius - inset, fillet = DomeMetrics.fillet + inset
        let dome = CGPoint(x: rect.midX, y: rect.minY + DomeMetrics.radius)
        // The fillet's circle rests on the capsule's edge and touches the dome from outside.
        let drop = dome.y - (top - fillet)
        let reach = (pow(radius + fillet, 2) - drop * drop).squareRoot()
        let lean = Angle(radians: atan2(drop, reach))
        var path = Path()
        path.move(to: CGPoint(x: left + end, y: top))
        path.addArc(center: CGPoint(x: dome.x - reach, y: top - fillet), radius: fillet, startAngle: .degrees(90), endAngle: lean, clockwise: true)
        path.addArc(center: dome, radius: radius, startAngle: .degrees(180) + lean, endAngle: .degrees(360) - lean, clockwise: false)
        path.addArc(center: CGPoint(x: dome.x + reach, y: top - fillet), radius: fillet, startAngle: .degrees(180) - lean, endAngle: .degrees(90), clockwise: true)
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: bottom), radius: end)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: left, y: bottom), radius: end)
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: top), radius: end)
        path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: right, y: top), radius: end)
        path.closeSubpath()
        return path
    }
}

/// The arc over Today: a full half circle while selected, a short quiet cap otherwise.
private struct TodayArc: View {
    let selected: Bool

    var body: some View {
        let half = selected ? 0.25 : 0.105
        Circle().trim(from: 0.25 - half, to: 0.25 + half)
            .stroke(selected ? Palette.accent : Palette.mark.opacity(0.8), style: StrokeStyle(lineWidth: selected ? 2.5 : 2, lineCap: .round))
            .rotationEffect(.degrees(180))
            .shadow(color: Palette.accent.opacity(selected ? 0.7 : 0), radius: 5)
            .padding(2.5)
            .frame(width: DomeMetrics.radius * 2, height: DomeMetrics.radius * 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Frosted glass with a purple tint, a bright top rim and a soft shadow, or an opaque panel.
private struct FloatingGlass<S: InsettableShape>: View {
    let shape: S
    let solid: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            // The shadow is cut out under the glass so it does not muddy the blur.
            shape.fill(.black).shadow(color: .black.opacity(dark ? 0.55 : 0.22), radius: 14, y: 7)
                .overlay { shape.fill(.black).blendMode(.destinationOut) }
                .compositingGroup().allowsHitTesting(false)
            if solid {
                shape.fill(Palette.surface)
                shape.fill(Palette.lavender.opacity(0.45))
                shape.strokeBorder(Palette.line, lineWidth: 1)
            } else {
                shape.fill(.ultraThinMaterial)
                shape.fill(Palette.surface.opacity(dark ? 0.24 : 0.28))
                shape.fill(LinearGradient(colors: [Palette.mark.opacity(dark ? 0.26 : 0.16), Palette.mark.opacity(dark ? 0.12 : 0.07)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: dark ? [.white.opacity(0.42), .white.opacity(0.1), Palette.accent.opacity(0.28)]
                                                             : [.white, .white.opacity(0.55), Palette.mark.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The minimized workout above the tabs.
private struct ActiveWorkoutBar: View {
    let session: WorkoutSession
    let solid: Bool
    let resume: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let rows = session.workoutLog?.exercises.flatMap(\.rows) ?? []
        let done = rows.filter { $0.status == .completed }.count
        Button(action: resume) {
            HStack(spacing: 10) {
                progress(rows.isEmpty ? 0 : Double(done) / Double(rows.count))
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.plan.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(status(at: context.date, done: done, total: rows.count)).font(.caption).monospacedDigit()
                            .foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                Spacer(minLength: 6)
                resumeLabel.font(.footnote.weight(.semibold)).lineLimit(1).fixedSize()
                    .foregroundStyle(.white).padding(.horizontal, 14).frame(minHeight: 36).background(Palette.action, in: Capsule())
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.leading, 12).padding(.trailing, 9).padding(.vertical, 7).frame(maxWidth: .infinity, minHeight: 54)
            .background { FloatingGlass(shape: RoundedRectangle(cornerRadius: 27, style: .continuous), solid: solid) }
            .contentShape(RoundedRectangle(cornerRadius: 27))
        }
        .buttonStyle(TabPress()).accessibilityHint("Resume workout")
    }

    /// Only the chevron at large text sizes, which leaves the room to the workout.
    @ViewBuilder private var resumeLabel: some View {
        let label = Label("Resume", systemImage: "chevron.up")
        if size >= .xxxLarge { label.labelStyle(.iconOnly) } else { label }
    }

    /// Sets done, as a ring.
    private func progress(_ share: Double) -> some View {
        ZStack {
            Circle().stroke(Palette.accent.opacity(0.25), lineWidth: 3)
            Circle().trim(from: 0, to: share).stroke(Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            Image(systemName: "dumbbell.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.purple)
        }
        .frame(width: 31, height: 31).accessibilityHidden(true)
    }

    private func status(at date: Date, done: Int, total: Int) -> String {
        let log = session.workoutLog, times = session.workoutTimes(at: date, clock: log?.clock)
        let sets = "\(done) of \(total) sets"
        if log?.clock?.pausedAt != nil { return "Paused · \(sets)" }
        if let rest = log?.rest {
            let left = rest.remaining(active: times.active)
            return (left == 0 ? "Rest done" : "Rest \(workoutClockText(left))") + " · \(sets)"
        }
        return "\(workoutClockText(Int(times.active))) · \(sets)"
    }
}

#if DEBUG
/// Launch arguments for screenshots: -barScroll 420 (points, or 99999 for the end).
private struct BarPreview: ViewModifier {
    func body(content: Content) -> some View {
        content.task {
            let offset = UserDefaults.standard.double(forKey: "barScroll")
            guard offset > 0 else { return }
            for _ in 0..<14 {
                try? await Task.sleep(for: .seconds(0.2))
                for window in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows) {
                    guard let scroll = Self.scroll(in: window) else { continue }
                    let end = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
                    scroll.contentOffset.y = min(offset, max(end, -scroll.adjustedContentInset.top))
                }
            }
        }
    }

    private static func scroll(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
        return view.subviews.lazy.compactMap { scroll(in: $0) }.first
    }
}
#endif
