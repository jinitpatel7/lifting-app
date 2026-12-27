import SwiftUI
import UIKit

/// The instrument panel look: graphite, squared corners, one purple scale.
enum Palette {
    static let background = adaptive(light: 0xE4EAE5, dark: 0x101512)
    static let surface = adaptive(light: 0xF4F7F4, dark: 0x161D19)
    static let soft = adaptive(light: 0xE9EEEA, dark: 0x1C2420)
    static let strong = adaptive(light: 0xD5DED8, dark: 0x28332D)
    static let text = adaptive(light: 0x1D2722, dark: 0xD5DDD6)
    static let ink = adaptive(light: 0x101512, dark: 0xFFFFFF)
    static let muted = adaptive(light: 0x53625A, dark: 0x93A199)
    static let border = adaptive(light: 0xC2CDC5, dark: 0x2B3730)
    static let line = adaptive(light: 0x8B9B92, dark: 0x51615A)
    static let accent = adaptive(light: 0x5B2EE0, dark: 0xA68CFF)
    static let purple = adaptive(light: 0x4B22C4, dark: 0xBBA7FF)
    static let lavender = adaptive(light: 0xE0D8FA, dark: 0x2A2347)
    static let action = adaptive(light: 0x5B2EE0, dark: 0x6A3DF0)
    static let mark = adaptive(light: 0x6A3DF0, dark: 0x7C52F4)
    static let markSoft = adaptive(light: 0xBCAAF6, dark: 0x46387E)
    static let mapIdle = adaptive(light: 0xD3DCD5, dark: 0x28332D)
    static let mapOlder = adaptive(light: 0x8FA79A, dark: 0x5C7468)
    static let good = adaptive(light: 0x2B7A55, dark: 0x5FAE87)
    static let red = adaptive(light: 0xA32A3F, dark: 0xFF9AA8)
    static let redSoft = adaptive(light: 0xF6DFE2, dark: 0x3B2226)

    /// Five steps from idle to most, shared by heat maps, the calendar and body replay.
    static func level(_ level: Int) -> Color {
        switch level {
        case ..<1: strong
        case 1: adaptive(light: 0xCFC2F8, dark: 0x3A2F66)
        case 2: adaptive(light: 0xA892F2, dark: 0x5439A6)
        case 3: adaptive(light: 0x7F5BEE, dark: 0x7C52F4)
        default: adaptive(light: 0x4B22C4, dark: 0xB9A4FF)
        }
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Chakra Petch for headings and readouts, Outfit for smaller text, at the system text sizes.
/// These shadow SwiftUI's own styles inside this app, so `.font(.headline)` already uses them.
extension Font {
    static func panel(_ size: CGFloat, relativeTo style: TextStyle = .body) -> Font { .custom("Chakra Petch", size: size, relativeTo: style) }
    static func small(_ size: CGFloat, relativeTo style: TextStyle = .body) -> Font { .custom("Outfit", size: size, relativeTo: style) }

    static var largeTitle: Font { panel(34, relativeTo: .largeTitle) }
    static var title: Font { panel(28, relativeTo: .title) }
    static var title2: Font { panel(22, relativeTo: .title2) }
    static var title3: Font { panel(20, relativeTo: .title3) }
    static var headline: Font { panel(17, relativeTo: .headline).weight(.semibold) }
    static var body: Font { small(17, relativeTo: .body) }
    static var callout: Font { small(16, relativeTo: .callout) }
    static var subheadline: Font { small(15, relativeTo: .subheadline) }
    static var footnote: Font { small(13, relativeTo: .footnote) }
    static var caption: Font { small(13, relativeTo: .caption) }
    static var caption2: Font { small(12, relativeTo: .caption2) }
}

@MainActor
enum PanelAppearance {
    static func apply() {
        func font(_ family: String, _ weight: UIFont.Weight, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            let descriptor = UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: weight]])
            return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: size))
        }
        UINavigationBar.appearance().titleTextAttributes = [.font: font("Chakra Petch", .semibold, 17, .headline)]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: font("Chakra Petch", .bold, 34, .largeTitle)]
        UISegmentedControl.appearance().setTitleTextAttributes([.font: font("Outfit", .medium, 13, .footnote)], for: .normal)
    }
}

let panelRadius: CGFloat = 4

extension View {
    func surface(radius: CGFloat = panelRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(Palette.surface, in: shape)
            .overlay { shape.strokeBorder(Palette.border, lineWidth: 1).allowsHitTesting(false) }
    }

    /// A full-width card.
    func panel(_ padding: CGFloat = 14) -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(padding).surface()
    }

    /// Shared look for sheets built from Form or List.
    func panelForm() -> some View {
        scrollContentBackground(.hidden).background(Palette.background).tint(Palette.accent).font(.body)
    }
}

struct PageHeading: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(Palette.muted) }
            Text(title).font(.largeTitle.weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CardHeading: View {
    let title: String
    var body: some View { Text(title).font(.headline).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader) }
}

/// One short muted line under a heading or control. Keep it to a sentence.
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
}

struct IconTile: View {
    let symbol: String
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(Palette.purple)
            .frame(width: size, height: size)
            .background(Palette.lavender, in: RoundedRectangle(cornerRadius: panelRadius))
            .accessibilityHidden(true)
    }
}

struct PrimaryButton: ButtonStyle {
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: fullWidth ? 48 : 44)
            .foregroundStyle(.white)
            .background(Palette.action.opacity(configuration.isPressed ? 0.8 : enabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: panelRadius))
            .contentShape(Rectangle())
    }
}

struct SecondaryButton: ButtonStyle {
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .foregroundStyle(Palette.purple)
            .background(Palette.lavender.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: panelRadius))
            .opacity(enabled ? 1 : 0.5)
            .contentShape(Rectangle())
    }
}

struct SelectionControl<Option: Identifiable & Hashable>: View {
    let label: String
    @Binding var selection: Option
    let options: [Option]
    let title: KeyPath<Option, String>

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row.padding(2).frame(maxWidth: .infinity)
            ScrollView(.horizontal, showsIndicators: false) { row.padding(2).fixedSize(horizontal: true, vertical: false) }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: panelRadius))
        .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var row: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let selected = option == selection
                Button { if option != selection { Haptics.play(.select) }; selection = option } label: {
                    Text(option[keyPath: title]).font(.subheadline.weight(.medium)).lineLimit(1).fixedSize()
                        .padding(.horizontal, options.count > 4 ? 6 : 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Palette.ink : Palette.muted)
                        .background(selected ? Palette.lavender : .clear)
                        .overlay(alignment: .bottom) { Rectangle().fill(selected ? Palette.mark : .clear).frame(height: 2) }
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Lays children left to right and wraps. Used for chips and button rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = place(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero, row: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if origin.x > 0, origin.x + size.width > width { origin = CGPoint(x: 0, y: origin.y + row + spacing); row = 0 }
            defer { origin.x += size.width + spacing; row = max(row, size.height) }
            return CGRect(origin: origin, size: size)
        }
    }
}

struct BundleImage: View {
    let file: String
    var contentMode: ContentMode = .fit

    private var image: UIImage? {
        guard let url = Bundle.main.url(forResource: file, withExtension: nil) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    var body: some View {
        if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode).accessibilityHidden(true) }
    }
}

struct GlassSurface: View {
    let opaque: Bool
    var radius: CGFloat = panelRadius

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        shape.fill(Palette.surface.opacity(opaque ? 1 : 0.72))
            .background { if !opaque { shape.fill(.ultraThinMaterial) } }
            .overlay { shape.strokeBorder(Palette.border, lineWidth: 1) }
            .allowsHitTesting(false)
    }
}
