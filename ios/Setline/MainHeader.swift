import SwiftUI

/// The bar at the top of every tab.
struct MainHeader: View {
    let tab: MainTab
    let isSample: Bool
    /// Reduce Transparency, or the same choice in Settings.
    let solid: Bool
    let toggleSample: () -> Void
    let toggleAppearance: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "dumbbell.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Palette.action, in: RoundedRectangle(cornerRadius: panelRadius)).accessibilityHidden(true)
            Text("Setline").font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
            Button { toggleSample() } label: {
                HStack(spacing: 6) {
                    Circle().fill(isSample ? Palette.accent : Palette.line).frame(width: 6, height: 6)
                    Text(isSample ? "Leave sample" : "Sample data").lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .font(.caption.weight(.medium)).foregroundStyle(Palette.purple)
                .padding(.horizontal, 10).frame(minHeight: 32).background(Palette.lavender, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(isSample ? "Leave sample data" : "View sample data")
            Button { toggleAppearance() } label: {
                Image(systemName: colorScheme == .dark ? "sun.max" : "moon").font(.system(size: 16, weight: .medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(colorScheme == .dark ? "Switch to light appearance" : "Switch to dark appearance")
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 3)
        .frame(maxWidth: 590).frame(maxWidth: .infinity)
        .background { BarBackground(solid: solid).ignoresSafeArea(edges: .top) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

struct BarBackground: View {
    let solid: Bool

    var body: some View {
        Rectangle().fill(Palette.background.opacity(solid ? 1 : 0.75)).background { if !solid { Rectangle().fill(.ultraThinMaterial) } }
    }
}
