import SwiftUI

struct AnatomyReference: Decodable {
    struct Region: Decodable {
        let name: String
        let muscles: [String]
    }

    struct Part: Decodable {
        let points: [[Double]]
        let group: MuscleGroup?
        let mirror: Bool?
    }

    let regions: [String: Region]
    let neutral: [Part]
    let front: [Part]
    let back: [Part]

    static let bundled: Self? = {
        guard let url = Bundle.main.url(forResource: "MuscleRegions", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }()
}

private struct MuscleShape: Shape {
    let part: AnatomyReference.Part

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let points = part.points.filter { $0.count == 2 }
        func addPolygon(mirrored: Bool) {
            for (index, point) in points.enumerated() {
                let x = mirrored ? 120 - point[0] : point[0]
                let position = CGPoint(x: rect.minX + CGFloat(x / 120) * rect.width,
                                       y: rect.minY + CGFloat(point[1] / 236) * rect.height)
                if index == 0 { path.move(to: position) }
                else { path.addLine(to: position) }
            }
            path.closeSubpath()
        }
        addPolygon(mirrored: false)
        if part.mirror == true { addPolygon(mirrored: true) }
        return path
    }
}

enum BodySide: String, CaseIterable, Identifiable {
    case front = "Front", back = "Back"
    var id: Self { self }
}

/// One side of the body, colored by the caller. Regions are tappable when `select` is set.
struct MuscleFigure: View {
    let side: BodySide
    var selection: MuscleGroup? = nil
    var select: ((MuscleGroup) -> Void)? = nil
    let color: (MuscleGroup) -> Color?

    var body: some View {
        if let anatomy = AnatomyReference.bundled {
            let parts = side == .front ? anatomy.front : anatomy.back
            ZStack {
                ForEach(anatomy.neutral.indices, id: \.self) { MuscleShape(part: anatomy.neutral[$0]).fill(Palette.mapIdle).allowsHitTesting(false) }
                ForEach(parts.indices, id: \.self) { index in
                    if let group = parts[index].group {
                        let shape = MuscleShape(part: parts[index]), selected = selection == group
                        shape.fill(color(group) ?? Palette.mapIdle)
                            .overlay { shape.stroke(selected ? Palette.ink : color(group) == nil ? Palette.line : Palette.accent, lineWidth: selected ? 2 : 0.8) }
                            .contentShape(shape)
                            .onTapGesture { select?(group) }
                            .allowsHitTesting(select != nil)
                            .zIndex(selected ? 1 : 0)
                    }
                }
            }
            .aspectRatio(120.0 / 236.0, contentMode: .fit)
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
