import SwiftUI

/// The full-screen workout: the logger while a session is active, then its summary.
struct WorkoutScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @State private var finished: UUID?

    var body: some View {
        Group {
            if let finished, let session = model.records.sessions.first(where: { $0.id == finished }) {
                HistoryFinishView(model: model, session: session, sessions: model.records.sessions, unit: unit) { router.showSession(on: $0) }
            } else if model.records.activeSession != nil {
                WorkoutLogger(model: model, unit: unit) { finished = $0 }
            } else {
                Color.clear.onAppear { router.workoutOpen = false }
            }
        }
        .onChange(of: model.records.activeSession?.id) { prior, _ in
            // The Watch can finish a workout too.
            if let prior, model.records.sessions.contains(where: { $0.id == prior && $0.completedAt != nil }) { finished = prior }
        }
    }
}
