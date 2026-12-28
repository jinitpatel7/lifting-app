import SwiftUI

/// The muscles behind each region, for the details under the map.
struct AnatomyReference: Decodable {
    struct Region: Decodable {
        let name: String
        let muscles: [String]
    }

    let regions: [String: Region]

    static let bundled: Self? = {
        guard let url = Bundle.main.url(forResource: "MuscleRegions", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }()
}

enum BodySide: String, CaseIterable, Identifiable {
    case front = "Front", back = "Back"
    var id: Self { self }
}

private struct IntroPlayingKey: EnvironmentKey { static let defaultValue = false }
private struct BodyFigureKey: EnvironmentKey { static let defaultValue = BodyFigure.male }

extension EnvironmentValues {
    /// Whether the launch screen still covers the app.
    var introPlaying: Bool {
        get { self[IntroPlayingKey.self] }
        set { self[IntroPlayingKey.self] = newValue }
    }
    /// The body every muscle map draws, from the profile.
    var bodyFigure: BodyFigure {
        get { self[BodyFigureKey.self] }
        set { self[BodyFigureKey.self] = newValue }
    }
}

/// One side of the body, colored by the caller. Muscles are tappable when `select` is set.
struct MuscleFigure: View {
    let side: BodySide
    var selection: MuscleGroup? = nil
    var select: ((MuscleGroup) -> Void)? = nil
    let color: (MuscleGroup) -> Color?
    @Environment(\.bodyFigure) private var figure
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let art = BodyMapArt.load(figure, side) {
            GeometryReader { geometry in
                Canvas { context, size in
                    let scale = Self.scale(size)
                    context.translateBy(x: size.width / 2, y: Self.top(size))
                    context.scaleBy(x: scale, y: scale)
                    draw(art, point: 1 / scale, in: context)
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    let scale = Self.scale(geometry.size)
                    let point = CGPoint(x: (location.x - geometry.size.width / 2) / scale, y: (location.y - Self.top(geometry.size)) / scale)
                    if let group = art.group(at: point, reach: 14 / scale) { Haptics.play(.select); select?(group) }
                }
                .allowsHitTesting(select != nil)
            }
            .aspectRatio(BodyMapArt.size.width / BodyMapArt.size.height, contentMode: .fit)
        }
    }

    private static func scale(_ size: CGSize) -> CGFloat { min(size.width / BodyMapArt.size.width, size.height / BodyMapArt.size.height) }

    /// Where the drawing's y = 0 lands, leaving a little room above the head for outlines.
    private static func top(_ size: CGSize) -> CGFloat { (size.height - BodyMapArt.size.height * scale(size)) / 2 + 18 * scale(size) }

    /// `point` is one screen point in drawing units.
    private func draw(_ art: BodyMapArt, point: CGFloat, in context: GraphicsContext) {
        // Shading and fine outlines blur together below about 200 points.
        let small = point > 4, dark = scheme == .dark
        context.fill(art.outline, with: .color(Palette.soft))
        context.stroke(art.outline, with: .color(Palette.line.opacity(small ? 0.55 : 0.7)), lineWidth: (small ? 0.5 : 0.8) * point)
        context.fill(art.head, with: .color(Palette.mapIdle))
        context.fill(art.hair, with: .color(Palette.line.opacity(0.5)))
        context.fill(art.neutral, with: .color(Palette.mapIdle.opacity(0.75)))
        let light = GraphicsContext.Shading.linearGradient(Gradient(colors: [.white.opacity(dark ? 0.12 : 0.2), .white.opacity(dark ? 0.04 : 0), .black.opacity(0.1)]),
                                                           startPoint: CGPoint(x: -120, y: 100), endPoint: CGPoint(x: 120, y: 700))
        for (group, path) in art.groups {
            let tint = color(group)
            context.fill(path, with: .color(tint ?? Palette.mapIdle))
            guard !small else { continue }
            context.fill(path, with: light)
            context.stroke(path, with: .color(tint == nil ? Palette.line.opacity(dark ? 0.85 : 0.5) : .white.opacity(dark ? 0.28 : 0.45)), lineWidth: 0.6 * point)
        }
        if let path = art.groups.first(where: { $0.group == selection })?.path {
            context.stroke(path, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 1.5 * point, lineJoin: .round))
        }
    }
}

/// Front and back at a glance: purple for primary muscles, soft purple for secondary.
struct MiniMuscleMap: View {
    let involvement: MuscleInvolvement
    var height: CGFloat = 92

    var body: some View {
        HStack(spacing: 4) {
            ForEach(BodySide.allCases) { side in
                MuscleFigure(side: side) { involvement.primary.contains($0) ? Palette.mark : involvement.secondary.contains($0) ? Palette.markSoft : nil }
            }
        }
        .frame(height: height).fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Primary: \(names(involvement.primary)). Secondary: \(names(involvement.secondary))")
    }

    private func names(_ groups: Set<MuscleGroup>) -> String {
        groups.isEmpty ? "none" : MuscleGroup.allCases.filter(groups.contains).map(\.label).joined(separator: ", ")
    }
}
