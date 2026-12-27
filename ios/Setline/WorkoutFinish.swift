import SwiftUI

/// The summary after a workout: records, score, muscles worked and how it compares with last time.
struct HistoryFinishView: View {
    let model: TrainingModel
    let session: WorkoutSession
    let sessions: [WorkoutSession]
    let unit: WeightUnit
    let viewHistory: (WorkoutDate) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: FinishSheet?
    @State private var scoring = false
    @State private var more = false

    private enum FinishSheet: String, Identifiable { case share, photos, energy, progression; var id: Self { self } }

    private var trained: [PlannedExercise] {
        let done = Set(session.performedSets.map(\.plannedExerciseID))
        return session.plan.exercises.filter { done.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.plan.name).font(.footnote).foregroundStyle(Palette.muted)
                    Text("Workout summary").font(.title2.weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 8)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Close")
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6)
            .frame(maxWidth: 590).frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
            ScrollView {
                VStack(spacing: 12) {
                    records
                    overview
                    FinishTiles(session: session, unit: unit)
                    moves
                    comparison
                    energy
                    actions
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: 590).frame(maxWidth: .infinity)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.text).tint(Palette.accent)
        .sheet(item: $sheet) { present($0).font(.body) }
    }

    @ViewBuilder private var records: some View {
        let ids = Set(trained.map(\.variant.exercise.id))
        let new = model.summary().records.filter { $0.date == session.localDate && ids.contains($0.exerciseID) }
        if !new.isEmpty { FinishRecords(records: new, unit: unit) }
    }

    @ViewBuilder private var overview: some View {
        let assessment = PrescribedWorkoutScore.assessment(session, weights: model.records.scoreWeights ?? WorkoutScoreWeights())
        let muscles = model.involvement([RoutineVersion(routineID: UUID(), revision: 0, createdAt: session.startedAt, name: "", exercises: trained)])
        let score: Int? = if case .available(let value) = assessment.availability { value } else { nil }
        if score != nil || !muscles.isEmpty {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            VStack(spacing: 4) {
                layout {
                    if let score {
                        VStack(spacing: 2) {
                            ScoreGauge(value: score, label: "Workout score \(score) of 100")
                            Text("Workout score").font(.caption).foregroundStyle(Palette.muted).accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if !muscles.isEmpty { MiniMuscleMap(involvement: muscles, height: 124).frame(maxWidth: score == nil ? .infinity : nil) }
                }
                if score != nil {
                    LoggerDisclosure(title: "Score details", open: $scoring) { FinishScoreParts(parts: assessment.components) }
                }
            }
            .panel()
        }
    }

    @ViewBuilder private var moves: some View {
        let changes = TrainingStats.liftChanges(session, in: sessions)
        if !changes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardHeading(title: "Top sets against last time")
                VStack(spacing: 0) { ForEach(Array(changes.enumerated()), id: \.element.id) { FinishMoveRow(change: $1, unit: unit, index: $0) } }
            }.panel()
        }
    }

    @ViewBuilder private var comparison: some View {
        if let (previous, scope) = WorkoutHistory.prior(to: session, in: sessions) {
            FinishComparison(previous: previous, scope: scope, comparison: WorkoutHistory.compare(session, previous, scope: scope), unit: unit)
        }
    }

    @ViewBuilder private var energy: some View {
        if let estimate = WorkoutEnergyEstimate.workout(session, records: model.records) {
            HStack {
                Text("About \(estimate.kilocalories.formatted(.number.precision(.fractionLength(0)))) kcal").font(.headline).foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                Button("Edit calories") { sheet = .energy }.buttonStyle(SecondaryButton())
            }
            .panel(12)
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button("View in Analytics") { viewHistory(session.localDate) }.buttonStyle(PrimaryButton(fullWidth: true))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : 150), spacing: 8)], spacing: 8) {
                Button("Share summary") { sheet = .share }.accessibilityLabel("Share workout summary")
                Button("Add photos") { sheet = .photos }.accessibilityLabel("Add progress photos")
                if !session.performedSets.isEmpty, WorkoutEnergyEstimate.workout(session, records: model.records) == nil { Button("Estimate calories") { sheet = .energy } }
                if !model.records.currentRoutines.isEmpty { Button("Review progression") { sheet = .progression } }
            }
            .buttonStyle(SecondaryButton(fullWidth: true))
            if session.performanceForecasts?.isEmpty == false {
                LoggerDisclosure(title: "More", open: $more) { WorkoutForecastArchive(session: session, unit: unit).font(.footnote) }
            }
        }
    }

    @ViewBuilder private func present(_ sheet: FinishSheet) -> some View {
        switch sheet {
        case .share: WorkoutSharePreview(session: session, records: model.records, unit: unit)
        case .photos: ProgressPhotosSheet(model: model, day: session.localDate, sessionID: session.id)
        case .energy: WorkoutEnergyEditor(model: model, session: session)
        case .progression:
            ProgressionSheet(model: model, unit: unit, routineID: model.records.currentRoutines.first { $0.routineID == session.routineSnapshot.routineID }?.routineID)
        }
    }
}
