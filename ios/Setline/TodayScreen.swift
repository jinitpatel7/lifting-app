import SwiftUI
import UIKit

struct TodayScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var today = Self.currentDay
    /// The order on screen. It trails the plan so a finished card is seen done before it moves.
    @State private var order: [TodayPlan.Section] = []
    @State private var typing = false

    var body: some View {
        let plan = TodayPlan(model.records, on: today)
        Group {
            PageHeading(title: today.long).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
            TodayStrip(model: model, plan: plan, today: today)
            ForEach(order.isEmpty ? plan.sections : order, id: \.self) { section($0, plan) }
            TodayWeekCard(streak: model.summary(on: today).streak)
        }
        .task(id: Arrangement(sections: plan.sections, typing: typing)) { await arrange(plan.sections) }
        .onChange(of: scenePhase) { refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshDay() }
        #if DEBUG
        .onAppear { stage(plan) }
        .dynamicTypeSize(UserDefaults.standard.bool(forKey: "todayLargeText") ? .accessibility2 : typeSize)
        #endif
    }

    @ViewBuilder private func section(_ section: TodayPlan.Section, _ plan: TodayPlan) -> some View {
        switch section {
        case .workout: TodayWorkoutCard(model: model, plan: plan, today: today, unit: unit)
        case .bodyweight: TodayBodyweightCard(model: model, today: today, unit: unit, typing: $typing)
        case .checkIn: TodayCheckInCard(model: model, today: today)
        case .muscles: TodayMuscleMap(targets: model.involvement(plan.targets), recent: recent)
        }
    }

    private struct Arrangement: Equatable { let sections: [TodayPlan.Section], typing: Bool }

    /// Nothing moves while a weight is being typed.
    private func arrange(_ sections: [TodayPlan.Section]) async {
        guard !typing, order != sections else { return }
        if order.isEmpty { order = sections; return }
        do { try await Task.sleep(for: .seconds(0.6)) } catch { return }
        withAnimation(calm ? nil : .spring(response: 0.5, dampingFraction: 0.86)) { order = sections }
    }

    private func refreshDay() { if today != Self.currentDay { today = Self.currentDay } }

    /// Catalog lifts are passed along so plans saved without a profile still light up their muscles.
    private var recent: [MuscleGroup: MuscleTrainingDate] {
        var data = model.records
        data.exercises = model.library
        return data.recentMuscles(asOf: today)
    }

    private static var currentDay: WorkoutDate {
        #if DEBUG
        // Launch argument for screenshots: -todayOffset 1 shows tomorrow.
        return WorkoutDate(Date()).offset(UserDefaults.standard.integer(forKey: "todayOffset"))
        #else
        return WorkoutDate(Date())
        #endif
    }

    #if DEBUG
    /// Launch argument for screenshots: -todayState open, active, finished or skipped. Open clears the sample lifter's day.
    private func stage(_ plan: TodayPlan) {
        guard model.isSample, let state = UserDefaults.standard.string(forKey: "todayState") else { return }
        _ = model.updateUserData { repository in
            if state == "open" {
                return try repository.commit { data in
                    let ids = Set(data.sessions.filter { $0.localDate == today || $0.completedAt == nil }.compactMap(\.scheduleID))
                    data.sessions.removeAll { $0.localDate == today || $0.completedAt == nil }
                    data.schedule.removeAll { ids.contains($0.id) || $0.skippedOn == today }
                    data.bodyweightEntries.removeAll { $0.localDate == today }
                    data.readiness.removeAll { $0.localDate == today }
                }
            }
            guard plan.workout == .due, let slot = plan.slot else { return }
            if state == "skipped" { return try repository.skipSchedule(slot.id, on: slot.date, today: slot.date) }
            let session = try repository.startScheduled(slot.id, on: slot.date, at: Date().addingTimeInterval(-1450))
            try repository.prepareWorkoutLog(session.id)
            let rows = repository.records.activeSession?.workoutLog?.exercises.flatMap { lift in lift.rows.map { (lift.id, $0.id) } } ?? []
            for (lift, row) in state == "finished" ? rows[...] : rows.prefix(6) { try repository.changeWorkout(session.id, .complete(lift, row, unit)) }
            if state == "finished" { try repository.finishSession(session.id, early: true) }
        }
    }
    #endif
}
