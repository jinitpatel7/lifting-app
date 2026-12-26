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
            Image(systemName: "dumbbell.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Palette.action, in: RoundedRectangle(cornerRadius: panelRadius)).accessibilityHidden(true)
            // Sample mode swaps the app's name for the way out, so the bar never grows.
            if isSample { leaveSample } else if !typeSize.isAccessibilitySize || tab == .today { wordmark }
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
        Text("Setline").font(.headline).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Palette.muted)
    }

    /// Today has no title here: its date already heads the page.
    private var title: some View {
        ZStack(alignment: .trailing) {
            if tab != .today {
                Text(tab.rawValue).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityShowsLargeContentViewer()
                    .id(tab)
                    .transition(calm ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
            }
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

struct BarBackground: View {
    let solid: Bool

    var body: some View {
        Rectangle().fill(Palette.background.opacity(solid ? 1 : 0.75)).background { if !solid { Rectangle().fill(.ultraThinMaterial) } }
    }
}
