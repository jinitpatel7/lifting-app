import SwiftUI

struct HistoryFinishView: View {
    let model: TrainingModel
    let session: WorkoutSession
    let sessions: [WorkoutSession]
    let unit: WeightUnit
    let viewHistory: (WorkoutDate) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var linking = false
    @State private var progression = false
    @State private var energyEditor = false
    @State private var sharing = false

    var body: some View {
        NavigationStack {
            List {
                Section(session.plan.name) {
                    Text(session.historyStatus.rawValue).foregroundStyle(Palette.purple)
                    HistoryMetricsRows(metrics: WorkoutHistory.metrics(session), unit: unit)
                }
                WorkoutScoreBreakdown(assessment: PrescribedWorkoutScore.assessment(session, weights: model.records.scoreWeights ?? WorkoutScoreWeights()))
                if let version = model.records.version(session.routineSnapshot.id), WorkoutAnalytics.context(session, records: model.records).kind != .deload {
                    WorkoutRecommendations(model: model, version: version, unit: unit,
                        exerciseIDs: Set(session.performedSets.map(\.plannedExerciseID)))
                }
                if let (previous, scope) = WorkoutHistory.prior(to: session, in: sessions) {
                    Section(scope.exerciseID == nil ? "Since the previous workout with this routine" : "Since the previous \(scope.label) session") {
                        Text("\(previous.plan.name) · \(previous.localDate.key)")
                        HistoryChanges(comparison: WorkoutHistory.compare(session, previous, scope: scope), unit: unit, wholeWorkout: scope.exerciseID == nil)
                    }
                } else { Text("No prior comparable session.") }
                WorkoutForecastArchive(session: session, unit: unit)
                Button("Share workout summary") { sharing = true }.sheet(isPresented: $sharing) {
                    WorkoutSharePreview(session: session, records: model.records, unit: unit)
                }
                WorkoutEnergySummary(session: session, records: model.records) { energyEditor = true }
                    .sheet(isPresented: $energyEditor) { WorkoutEnergyEditor(model: model, session: session) }
                Button("Add progress photos") { linking = true }
                    .sheet(isPresented: $linking) { ProgressPhotosSheet(model: model, day: session.localDate, sessionID: session.id) }
                if !model.records.currentRoutines.isEmpty {
                    Button("Review progression") { progression = true }.sheet(isPresented: $progression) {
                        ProgressionSheet(model: model, unit: unit,
                            routineID: model.records.currentRoutines.first { $0.routineID == session.routineSnapshot.routineID }?.routineID)
                    }
                }
                Button("View in history") { viewHistory(session.localDate) }
            }
            .navigationTitle("Workout summary")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
