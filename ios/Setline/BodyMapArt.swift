import SwiftUI

/// The parsed shapes of one side of one figure, 800 units tall and centred on x = 0.
final class BodyMapArt {
    static let size = CGSize(width: 440, height: 830)

    let outline: Path, head: Path, hair: Path
    /// Every shape of a group in one path.
    let groups: [(group: MuscleGroup, path: Path)]
    let neutral: Path

    /// Read and parsed once, the first time a figure appears.
    @MainActor private static let all: [String: BodyMapArt] = {
        guard let url = Bundle.main.url(forResource: "BodyMapAtlas", withExtension: "json"), let data = try? Data(contentsOf: url),
              let sources = try? JSONDecoder().decode([String: Source].self, from: data) else { return [:] }
        return sources.mapValues(BodyMapArt.init)
    }()

    @MainActor static func load(_ figure: BodyFigure, _ side: BodySide) -> BodyMapArt? { all[figure.rawValue + side.rawValue] }

    private struct Source: Decodable {
        struct Part: Decodable { let group: MuscleGroup?, d: String }
        let outline: String, head: String, hair: String
        let parts: [Part]
    }

    private init(_ source: Source) {
        outline = Self.path(source.outline)
        head = Self.path(source.head)
        hair = Self.path(source.hair)
        let parts = source.parts.map { (group: $0.group, path: Self.path($0.d)) }
        func joined(_ group: MuscleGroup?) -> Path {
            var all = Path()
            for part in parts where part.group == group { all.addPath(part.path) }
            return all
        }
        let present = Set(parts.compactMap(\.group))
        groups = MuscleGroup.allCases.filter(present.contains).map { ($0, joined($0)) }
        neutral = joined(nil)
    }

    /// The muscle at a point, or the closest one within reach.
    func group(at point: CGPoint, reach: CGFloat) -> MuscleGroup? {
        if let hit = groups.first(where: { $0.path.contains(point) }) { return hit.group }
        for radius in [reach * 0.4, reach] {
            for step in 0..<12 {
                let angle = Double(step) * .pi / 6, near = CGPoint(x: point.x + cos(angle) * radius, y: point.y + sin(angle) * radius)
                if let hit = groups.first(where: { $0.path.contains(near) }) { return hit.group }
            }
        }
        return nil
    }

    /// Reads absolute M, L, C, Q and Z commands: all that the bundled files contain.
    private static func path(_ text: String) -> Path {
        var path = Path(), values: [CGFloat] = [], command: UInt8 = 0
        values.reserveCapacity(6)
        func flush() {
            func p(_ i: Int) -> CGPoint { CGPoint(x: values[i], y: values[i + 1]) }
            switch (command, values.count) {
            case (UInt8(ascii: "M"), 2): path.move(to: p(0))
            case (UInt8(ascii: "L"), 2): path.addLine(to: p(0))
            case (UInt8(ascii: "Q"), 4): path.addQuadCurve(to: p(2), control: p(0))
            case (UInt8(ascii: "C"), 6): path.addCurve(to: p(4), control1: p(0), control2: p(2))
            case (UInt8(ascii: "Z"), _): path.closeSubpath()
            default: break
            }
            values.removeAll(keepingCapacity: true)
        }
        var sign: CGFloat = 1, whole: CGFloat = 0, scale: CGFloat = 0, reading = false
        func end() {
            if reading { values.append(sign * whole / max(scale, 1)) }
            sign = 1; whole = 0; scale = 0; reading = false
        }
        for byte in text.utf8 {
            switch byte {
            case 48...57:
                whole = whole * 10 + CGFloat(byte - 48); reading = true
                if scale > 0 { scale *= 10 }
            case UInt8(ascii: "."): scale = 1
            case UInt8(ascii: "-"): end(); sign = -1
            case UInt8(ascii: " "): end()
            default: end(); flush(); command = byte
            }
        }
        end(); flush()
        return path
    }
}
