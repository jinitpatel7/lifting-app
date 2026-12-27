import SwiftUI

/// The bar at the top of every tab: the app on the left, the page title and small controls on the right.
struct MainHeader: View {
    let tab: MainTab
    let isSample: Bool
    /// Reduce Transparency, or the same choice in Settings.
    let solid: Bool
    let toggleSample: () -> Void
    let toggleAppearance: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            LogoMark().frame(width: 34, height: 34).accessibilityHidden(true)
            // Sample mode swaps the app's name for the way out, so the bar never grows.
            if isSample { leaveSample } else if !typeSize.isAccessibilitySize { wordmark }
            Spacer(minLength: 0)
            title
            HStack(spacing: 0) {
                if !isSample { iconButton("flask", label: "View sample data", action: toggleSample) }
                iconButton(colorScheme == .dark ? "sun.max" : "moon",
                           label: colorScheme == .dark ? "Switch to light appearance" : "Switch to dark appearance", action: toggleAppearance)
            }
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 3)
        .frame(maxWidth: 590).frame(maxWidth: .infinity)
        .background { HeaderGlass(solid: solid).ignoresSafeArea(edges: .top) }
        // Bigger than this no longer fits beside the controls; holding a finger on one shows it enlarged instead.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var wordmark: some View {
        Text("Biggz").font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Palette.ink)
    }

    private var title: some View {
        ZStack(alignment: .trailing) {
            Text(tab.rawValue).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader).accessibilityShowsLargeContentViewer()
                .id(tab)
                .transition(calm ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
        }
        .animation(calm ? nil : .easeOut(duration: 0.2), value: tab)
        .layoutPriority(1)
    }

    private var leaveSample: some View {
        Button(action: toggleSample) {
            HStack(spacing: 6) {
                Circle().fill(Palette.accent).frame(width: 6, height: 6)
                Text("Leave sample").lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .font(.caption.weight(.medium)).foregroundStyle(Palette.purple)
            .padding(.horizontal, 10).frame(minHeight: 32).background(Palette.lavender, in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Leave sample data").accessibilityShowsLargeContentViewer()
    }

    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.text)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityShowsLargeContentViewer { Label(label, systemImage: icon) }
    }
}

/// The app's logo on its tile: plates on a bar that grow like a chart. White on purple in dark mode, and the app icon's colors in light mode.
struct LogoMark: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let plate = dark ? Color.white : Color(red: 0.486, green: 0.302, blue: 1)
        Canvas { context, size in
            // Drawn on the icon's 512-point artwork.
            let scale = min(size.width, size.height) / 512
            func bar(_ x: Double, _ width: Double, _ height: Double, _ radius: Double, _ color: Color) {
                let rect = CGRect(x: x * scale, y: (256 - height / 2) * scale, width: width * scale, height: height * scale)
                context.fill(Path(roundedRect: rect, cornerRadius: radius * scale), with: .color(color))
            }
            bar(54, 56, 40, 10, .white)
            bar(122, 76, 140, 14, dark ? Color(red: 0.788, green: 0.722, blue: 1) : Color(red: 0.294, green: 0.2, blue: 0.6))
            bar(210, 76, 244, 14, plate)
            bar(298, 76, 352, 14, plate)
            bar(386, 72, 40, 10, .white)
        }
        .background(dark ? Color(red: 0.416, green: 0.239, blue: 0.941) : Color(red: 0.067, green: 0.086, blue: 0.075),
                    in: RoundedRectangle(cornerRadius: panelRadius))
    }
}

/// Frosted glass with a thin rim that warms to purple in the middle.
private struct HeaderGlass: View {
    let solid: Bool

    var body: some View {
        Rectangle().fill(Palette.background.opacity(solid ? 1 : 0.6)).background { if !solid { Rectangle().fill(.ultraThinMaterial) } }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Palette.border, Palette.accent.opacity(0.45), Palette.border], startPoint: .leading, endPoint: .trailing).frame(height: 1)
            }
    }
}
