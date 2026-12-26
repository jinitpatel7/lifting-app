import SwiftUI

/// Plates slide onto a barbell on a cold launch. A tap skips it.
struct LoadingScreen: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var shaft = 0.0
    @State private var loaded = 0
    @State private var fill = 0.0

    var body: some View {
        VStack(spacing: 20) {
            GeometryReader { geometry in
                let scale = geometry.size.width / 320
                ZStack {
                    Rectangle().fill(Palette.line).frame(width: 312 * scale * shaft, height: 5 * scale)
                    ForEach([111.0, 209], id: \.self) { Rectangle().fill(Palette.muted).frame(width: 5 * scale, height: 18 * scale).position(x: $0 * scale, y: 42 * scale).opacity(shaft) }
                    plate(0, width: 14, height: 70, offset: 67, scale: scale)
                    plate(1, width: 12, height: 58, offset: 83, scale: scale)
                    plate(2, width: 10, height: 42, offset: 97, scale: scale)
                }
                .frame(width: geometry.size.width, height: 84 * scale)
            }
            .aspectRatio(320 / 84, contentMode: .fit).frame(maxWidth: 330)
            Text("Setline").font(.largeTitle.weight(.bold)).foregroundStyle(Palette.ink)
            Rectangle().fill(Palette.strong).frame(width: 190, height: 6).overlay(alignment: .leading) { Rectangle().fill(Palette.mark).frame(width: 190 * fill) }
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea()).contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .accessibilityElement(children: .ignore).accessibilityLabel("Setline is loading").accessibilityAddTraits(.isButton)
        .task {
            if calm { shaft = 1; loaded = 3; fill = 1; try? await Task.sleep(for: .milliseconds(350)); finish(); return }
            withAnimation(.easeOut(duration: 0.4)) { shaft = 1 }
            withAnimation(.easeInOut(duration: 1.15)) { fill = 1 }
            try? await Task.sleep(for: .milliseconds(320))
            for count in 1...3 {
                withAnimation(.spring(duration: 0.34, bounce: 0.18)) { loaded = count }
                try? await Task.sleep(for: .milliseconds(170))
            }
            try? await Task.sleep(for: .milliseconds(420))
            if !Task.isCancelled { finish() }
        }
    }

    private func plate(_ index: Int, width: Double, height: Double, offset: Double, scale: Double) -> some View {
        ForEach([-1.0, 1], id: \.self) { side in
            RoundedRectangle(cornerRadius: 2 * scale).fill(Palette.mark).frame(width: width * scale, height: height * scale)
                .position(x: (160 + side * (offset + (loaded > index ? 0 : 90))) * scale, y: 42 * scale).opacity(loaded > index ? 1 : 0)
        }
    }
}
