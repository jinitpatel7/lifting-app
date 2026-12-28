import SwiftUI

/// Two sessions side by side, with the change on top.
struct SessionComparison: View {
    let session: WorkoutSession
    let sessions: [WorkoutSession]
    let unit: WeightUnit
    @State private var selected: UUID? = nil
    @State private var scopeID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let prior = WorkoutHistory.prior(to: session, in: sessions)
        let candidates = WorkoutHistory.filtered(sessions).filter { $0.id != session.id && $0.completedAt != nil && !WorkoutHistory.scopes(session, $0).isEmpty }
        NavigationStack {
            ScrollView {
                if let other = candidates.first(where: { $0.id == (selected ?? prior?.0.id) }) ?? candidates.first {
                    let scopes = WorkoutHistory.scopes(session, other)
                    if let scope = scopes.first(where: { $0.id == (scopeID ?? prior?.1.id) }) ?? scopes.first {
                        comparison(other, scope: scope, scopes: scopes, candidates: candidates)
                    }
                } else {
                    Hint("No other finished sessions use this routine or any of its exercises.").padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle("Compare sessions").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .tint(Palette.accent).foregroundStyle(Palette.text).font(.body)
    }

    private func comparison(_ other: WorkoutSession, scope: HistoryScope, scopes: [HistoryScope], candidates: [WorkoutSession]) -> some View {
        let sides = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        let choice = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout())
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                choice {
                    Text("Compare with").accessibilityHidden(true)
                    if !size.isAccessibilitySize { Spacer(minLength: 8) }
                    Picker("Compare with", selection: Binding(get: { other.id }, set: { selected = $0; scopeID = "routine" })) {
                        ForEach(candidates) { Text("\($0.localDate.short), \($0.plan.name)").tag($0.id) }
                    }.labelsHidden()
                }.frame(minHeight: 44)
                choice {
                    Text("Compare by").accessibilityHidden(true)
                    if !size.isAccessibilitySize { Spacer(minLength: 8) }
                    Picker("Compare by", selection: Binding(get: { scope.id }, set: { scopeID = $0 })) {
                        ForEach(scopes) { Text($0.label).tag($0.id) }
                    }.labelsHidden()
                }.frame(minHeight: 44)
            }.font(.subheadline).panel(10)
            HistoryChanges(comparison: WorkoutHistory.compare(session, other, scope: scope), unit: unit, wholeWorkout: scope.exerciseID == nil)
            sides {
                side(session, title: "Selected", scope: scope)
                side(other, title: "Comparison", scope: scope)
            }
        }
        .padding(16).frame(maxWidth: 590).frame(maxWidth: .infinity)
    }

    private func side(_ session: WorkoutSession, title: String, scope: HistoryScope) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Hint("\(session.localDate.short), \(session.plan.name)")
            }
            VStack(spacing: 0) {
                ForEach(session.plan.exercises.filter { scope.exerciseID == nil || $0.variant.exercise.id == scope.exerciseID }) {
                    SessionExercise(session: session, row: $0, unit: unit)
                }
            }
        }
        .panel(10)
    }
}
