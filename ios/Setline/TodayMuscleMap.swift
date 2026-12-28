import SwiftUI

/// The centrepiece of Today: both sides of the body, colored by recovery or by today's plan.
struct TodayMuscleMap: View {
    let targets: MuscleInvolvement
    let recent: [MuscleGroup: MuscleTrainingDate]
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.bodyFigure) private var figure
    @State private var mode = Mode.today
    @State private var selected: MuscleGroup?
    /// Set once the figures are on screen, so the scan is seen rather than played behind the intro or below the fold.
    @State private var scanned = false
    @Environment(\.introPlaying) private var introPlaying

    enum Mode: String, CaseIterable, Identifiable {
        case today = "Today", recovery = "Recovery"
        var id: Self { self }
    }

    init(targets: MuscleInvolvement, recent: [MuscleGroup: MuscleTrainingDate]) {
        self.targets = targets
        self.recent = recent
        #if DEBUG
        // Launch arguments for screenshots: -todayMap Today -todayMuscle chest
        _mode = State(initialValue: UserDefaults.standard.string(forKey: "todayMap").flatMap(Mode.init) ?? .today)
        _selected = State(initialValue: UserDefaults.standard.string(forKey: "todayMuscle").flatMap(MuscleGroup.init))
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading
            if BodyMapArt.load(figure, .front) == nil { Hint("Muscle diagram unavailable") } else {
                stage
                detail
                key
            }
        }
        .panel()
        .animation(calm ? nil : .easeOut(duration: 0.2), value: mode)
        .animation(calm ? nil : .easeOut(duration: 0.2), value: selected)
    }

    // MARK: Parts

    private var heading: some View {
        let title = CardHeading(title: mode == .recovery ? "Days since trained" : "Today’s targets")
        let control = SelectionControl(label: "Muscle map view", selection: $mode, options: Mode.allCases, title: \.rawValue)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { title.fixedSize(); Spacer(minLength: 0); control.fixedSize() }
            VStack(alignment: .leading, spacing: 8) { title; control }
        }
    }

    private var stage: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(BodySide.allCases) { side in
                VStack(spacing: 4) {
                    TodayFigureEntrance(shown: scanned) {
                        MuscleFigure(side: side) { _ in nil }
                    } colored: {
                        MuscleFigure(side: side, selection: selected, select: toggle) { band($0).fill }
                    }
                    .frame(maxHeight: 330)
                    Text(side.rawValue).font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity)
                .accessibilityRepresentation { regions(side) }
            }
        }
        .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 6)
        .background { TodayGrid().stroke(Palette.soft, lineWidth: 1) }
        .overlay { TodayScanLine(travelled: scanned) }
        .clipped()
        .background {
            GeometryReader { geometry in
                let ready = !introPlaying && Self.inView(geometry)
                Color.clear.onChange(of: ready, initial: true) { if ready { scanned = true } }
            }
        }
    }

    /// The upper part of the figures is clear of the header and the tab bar.
    private static func inView(_ geometry: GeometryProxy) -> Bool {
        guard let window = geometry.bounds(of: .scrollView) else { return true }
        let height = geometry.size.height
        return height > 0 && window.maxY - 110 > height * 0.4 && window.minY < height * 0.6
    }

    /// VoiceOver reads each side as a list of muscles instead of overlapping shapes.
    private func regions(_ side: BodySide) -> some View {
        VStack {
            ForEach(BodyMapArt.load(figure, side)?.groups.map(\.group) ?? []) { group in
                Button("\(side.rawValue): \(group.label)\(status(group).map { ", " + $0 } ?? "")") { toggle(group) }
                    .accessibilityAddTraits(selected == group ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let selected { selection(selected) } else {
            let rows = listed
            if rows.isEmpty {
                Hint(mode == .recovery ? "Finish a workout and the muscles you trained light up here." : "No planned muscles today.")
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 18), count: typeSize.isAccessibilitySize ? 1 : 2)
                LazyVGrid(columns: columns, spacing: 0) { ForEach(rows.prefix(6), id: \.self, content: row) }
            }
        }
    }

    private func row(_ group: MuscleGroup) -> some View {
        Button { toggle(group) } label: {
            HStack(spacing: 8) {
                TodaySwatch(band: band(group))
                Text(group.label).font(.footnote.weight(.medium)).foregroundStyle(Palette.text)
                Spacer(minLength: 4)
                Text(note(group)).font(.caption2).foregroundStyle(Palette.muted).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }

    private func selection(_ group: MuscleGroup) -> some View {
        let region = AnatomyReference.bundled?.regions[group.rawValue]
        let text = status(group) ?? "not targeted today"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) { TodaySwatch(band: band(group)); CardHeading(title: group.label) }
            if let region { Hint(region.muscles.joined(separator: ", ")) }
            Text(text.prefix(1).uppercased() + text.dropFirst()).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
            Button("Browse \(group.label.lowercased()) exercises") { router.sheet = .exerciseLibrary(group) }.buttonStyle(SecondaryButton(fullWidth: true))
            Button("Show all muscles") { selected = nil }.buttonStyle(SecondaryButton(fullWidth: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
    }

    private var key: some View {
        FlowLayout(spacing: 14) {
            ForEach(mode == .recovery ? [TodayBand.recent, .earlier, .older, .idle] : [.recent, .earlier], id: \.self) { band in
                HStack(spacing: 6) { TodaySwatch(band: band); Text(mode == .recovery ? band.days : band.role) }
            }
        }
        .font(.caption2).foregroundStyle(Palette.muted).accessibilityHidden(true)
    }

    // MARK: Values

    private func toggle(_ group: MuscleGroup) { selected = selected == group ? nil : group }

    private var listed: [MuscleGroup] {
        switch mode {
        case .recovery:
            // Freshest first. The offset keeps muscles trained the same day in a steady order.
            return MuscleGroup.allCases.enumerated().compactMap { index, group in recent[group].map { (group, $0.days, index) } }
                .sorted { ($0.1, $0.2) < ($1.1, $1.2) }.map(\.0)
        case .today:
            return MuscleGroup.allCases.filter(targets.primary.contains) + MuscleGroup.allCases.filter(targets.secondary.contains)
        }
    }

    private func band(_ group: MuscleGroup) -> TodayBand {
        guard mode == .recovery else { return targets.primary.contains(group) ? .recent : targets.secondary.contains(group) ? .earlier : .idle }
        guard let days = recent[group]?.days else { return .idle }
        return days <= 2 ? .recent : days <= 6 ? .earlier : .older
    }

    private func note(_ group: MuscleGroup) -> String {
        guard mode == .recovery else { return band(group).role }
        let days = recent[group]?.days ?? 0
        return days == 0 ? "Today" : days == 1 ? "1 day" : "\(days) days"
    }

    /// Nil when today's plan leaves the muscle out.
    private func status(_ group: MuscleGroup) -> String? {
        guard mode == .recovery else { return band(group) == .idle ? nil : band(group).role.lowercased() }
        guard let days = recent[group]?.days else { return "no logged sets" }
        return days == 0 ? "trained today" : "trained \(note(group)) ago"
    }
}

private enum TodayBand {
    case recent, earlier, older, idle

    var fill: Color? {
        switch self {
        case .recent: Palette.mark
        case .earlier: Palette.markSoft
        case .older: Palette.mapOlder
        case .idle: nil
        }
    }
    var days: String {
        switch self {
        case .recent: "0–2 days"
        case .earlier: "3–6 days"
        case .older: "7+ days"
        case .idle: "Not trained"
        }
    }
    var role: String { self == .recent ? "Primary" : "Secondary" }
}

private struct TodaySwatch: View {
    let band: TodayBand

    var body: some View {
        Rectangle().fill(band.fill ?? Palette.mapIdle)
            .overlay { Rectangle().strokeBorder(band == .recent || band == .earlier ? Palette.accent : Palette.line, lineWidth: 1) }
            .frame(width: 10, height: 10).accessibilityHidden(true)
    }
}

private struct TodayGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX, through: rect.maxX, by: 20) { path.move(to: CGPoint(x: x, y: rect.minY)); path.addLine(to: CGPoint(x: x, y: rect.maxY)) }
        for y in stride(from: rect.minY, through: rect.maxY, by: 20) { path.move(to: CGPoint(x: rect.minX, y: y)); path.addLine(to: CGPoint(x: rect.maxX, y: y)) }
        return path
    }
}

private let todayScan = 1.1

/// The colors appear from head to foot, behind the scan line.
private struct TodayFigureEntrance<Idle: View, Colored: View>: View {
    let shown: Bool
    @ViewBuilder let idle: () -> Idle
    @ViewBuilder let colored: () -> Colored
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        idle().opacity(shown || calm ? 0 : 1)
            .animation(.linear(duration: 0.1).delay(todayScan), value: shown)
            .overlay {
                colored().mask(alignment: .top) {
                    // The extra room keeps the outline of a selected muscle at the edge.
                    GeometryReader { Rectangle().frame(height: shown || calm ? $0.size.height + 8 : 0) }.padding(-4)
                }
                .animation(.easeInOut(duration: todayScan), value: shown)
            }
    }
}

private struct TodayScanLine: View {
    let travelled: Bool
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        GeometryReader { geometry in
            Rectangle().fill(Palette.accent).frame(height: 2)
                .offset(y: travelled ? geometry.size.height : 0)
                .animation(.easeInOut(duration: todayScan), value: travelled)
                .opacity(travelled || calm ? 0 : 1)
                .animation(.linear(duration: 0.12).delay(todayScan - 0.12), value: travelled)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
