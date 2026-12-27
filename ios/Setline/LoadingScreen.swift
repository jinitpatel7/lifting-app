import SwiftUI

/// Plates slide onto a barbell on a cold launch, over an app that is already running. A tap skips it, and Reduce Motion leaves it out.
struct LoadingScreen: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var shaft = 0.0
    @State private var loaded = 0
    @State private var fill = 0.0

    var body: some View {
        VStack(spacing: 18) {
            barbell.frame(maxWidth: 400)
            Text("Biggz").font(.panel(32, relativeTo: .largeTitle).weight(.bold)).foregroundStyle(Palette.ink)
            Rectangle().fill(Palette.strong).frame(width: 192, height: 6)
                .overlay(alignment: .leading) { Rectangle().fill(Palette.mark).frame(width: 192 * fill) }
            Text("Loading your log").font(.callout).foregroundStyle(Palette.text)
        }
        .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { LoadingGrid().ignoresSafeArea() }
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .accessibilityElement(children: .ignore).accessibilityLabel("Biggz is loading").accessibilityHint("Skips the intro")
        .accessibilityAddTraits(.isButton).accessibilityAction { finish() }
        .task { await play() }
    }

    private func play() async {
        if calm { finish(); return }
        withAnimation(.easeOut(duration: 0.45)) { shaft = 1 }
        withAnimation(.easeInOut(duration: 1.2)) { fill = 1 }
        try? await Task.sleep(for: .milliseconds(350))
        for count in 1...3 {
            withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.4)) { loaded = count }
            Haptics.play(.tick)
            try? await Task.sleep(for: .milliseconds(170))
        }
        try? await Task.sleep(for: .milliseconds(400))
        if !Task.isCancelled { finish() }
    }

    private var barbell: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / 320
            ZStack {
                Rectangle().fill(Palette.line).frame(width: 312 * scale * shaft, height: 5 * scale)
                    .frame(width: 312 * scale, alignment: .leading).position(x: 160 * scale, y: 42 * scale)
                plate(0, width: 14, height: 70, offset: 67, scale: scale)
                plate(1, width: 12, height: 58, offset: 83, scale: scale)
                plate(2, width: 10, height: 42, offset: 97, scale: scale)
            }
            .frame(width: geometry.size.width, height: 84 * scale)
        }
        .aspectRatio(320 / 84, contentMode: .fit)
    }

    private func plate(_ index: Int, width: Double, height: Double, offset: Double, scale: Double) -> some View {
        ForEach([-1.0, 1], id: \.self) { side in
            RoundedRectangle(cornerRadius: 2 * scale).fill(Palette.mark).frame(width: width * scale, height: height * scale)
                .position(x: (160 + side * (offset + (loaded > index ? 0 : 90))) * scale, y: 42 * scale).opacity(loaded > index ? 1 : 0)
        }
    }
}

/// The faint graph paper behind the intro.
private struct LoadingGrid: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: 0, to: size.width, by: 20) { lines.addRect(CGRect(x: x, y: 0, width: 1, height: size.height)) }
            for y in stride(from: 0, to: size.height, by: 20) { lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1)) }
            context.fill(lines, with: .color(Palette.soft))
        }
        .background(Palette.background)
    }
}
