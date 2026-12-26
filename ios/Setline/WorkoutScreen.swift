import SwiftUI

/// The full-screen workout: the logger while a session is active, then its summary.
struct WorkoutScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    /// The workout this screen opened with. Its summary shows once it ends, here or on the Watch.
    @State private var current: UUID?

    var body: some View {
        Group {
            if model.records.activeSession != nil {
                WorkoutLogger(model: model, unit: unit)
            } else if let current, let session = model.records.sessions.first(where: { $0.id == current && $0.completedAt != nil }) {
                HistoryFinishView(model: model, session: session, sessions: model.records.sessions, unit: unit) { router.showSession(on: $0) }
            } else {
                Color.clear.onAppear { router.workoutOpen = false }
            }
        }
        .onChange(of: model.records.activeSession?.id, initial: true) { _, id in if let id { current = id } }
        #if DEBUG
        // For screenshots: -largeText YES
        .transformEnvironment(\.dynamicTypeSize) { if UserDefaults.standard.bool(forKey: "largeText") { $0 = .accessibility2 } }
        #endif
    }
}
