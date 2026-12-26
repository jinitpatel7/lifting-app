import SwiftUI

/// The five tabs, with the open workout above them.
struct MainTabBar: View {
    @Binding var tab: MainTab
    let session: WorkoutSession?
    /// Reduce Transparency, or the same choice in Settings.
    let solid: Bool
    let resume: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let session { ActiveWorkoutBar(session: session) { resume() } }
            HStack(spacing: 0) {
                ForEach(MainTab.allCases) { item in
                    let selected = item == tab
                    Button { tab = item } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.icon).font(.system(size: 18, weight: .medium)).frame(height: 22).accessibilityHidden(true)
                            Text(item.rawValue).font(.caption2.weight(selected ? .medium : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(selected ? Palette.purple : Palette.muted)
                        .overlay(alignment: .top) { Rectangle().fill(selected ? Palette.accent : .clear).frame(height: 2) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: 590)
            .accessibilityElement(children: .contain).accessibilityLabel("Main navigation")
        }
        .frame(maxWidth: .infinity)
        .background { BarBackground(solid: solid).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// The minimized workout above the tabs.
private struct ActiveWorkoutBar: View {
    let session: WorkoutSession
    let resume: () -> Void

    var body: some View {
        let rows = session.workoutLog?.exercises.flatMap(\.rows) ?? []
        let done = rows.filter { $0.status == .completed }.count
        Button(action: resume) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.plan.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(status(at: context.date, done: done, total: rows.count)).font(.caption).monospacedDigit().opacity(0.85)
                    }
                }
                Spacer(minLength: 6)
                Label("Resume", systemImage: "chevron.up").font(.footnote.weight(.medium))
            }
            .padding(.horizontal, 16).frame(maxWidth: 590, minHeight: 52).frame(maxWidth: .infinity)
            .foregroundStyle(.white).background(Palette.action)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { Rectangle().fill(.white.opacity(0.85)).frame(width: rows.isEmpty ? 0 : $0.size.width * Double(done) / Double(rows.count)) }.frame(height: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Resume workout")
    }

    private func status(at date: Date, done: Int, total: Int) -> String {
        let log = session.workoutLog, times = session.workoutTimes(at: date, clock: log?.clock)
        let sets = "\(done) of \(total) sets"
        if log?.clock?.pausedAt != nil { return "Paused · \(sets)" }
        if let rest = log?.rest {
            let left = rest.remaining(active: times.active)
            return (left == 0 ? "Rest done" : "Rest \(workoutClockText(left))") + " · \(sets)"
        }
        return "\(workoutClockText(Int(times.active))) · \(sets)"
    }
}
