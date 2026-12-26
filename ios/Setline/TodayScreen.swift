import SwiftUI
import UIKit

struct TodayScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var today = Self.currentDay

    var body: some View {
        let summary = model.summary(on: today)
        let workout = TodayWorkout(model.records, on: today)
        Group {
            PageHeading(title: today.long).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
            TodayMuscleMap(targets: model.involvement(workout.targets), recent: recent)
            TodayWorkoutCard(model: model, workout: workout)
            TodayVolumeCard(facts: summary.facts, settings: model.records.scheduleSettings, today: today, unit: unit)
            TodayDials(streak: summary.streak, records: model.records)
            TodayTrendCard(lift: summary.lifts.first, unit: unit)
            TodayRecordsCard(records: summary.records, unit: unit)
            TodayCheckInCard(model: model, weights: summary.weights, today: today, unit: unit)
        }
        .onChange(of: scenePhase) { refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshDay() }
        #if DEBUG
        .onAppear { arrange(workout) }
        .dynamicTypeSize(UserDefaults.standard.bool(forKey: "todayLargeText") ? .accessibility2 : typeSize)
        #endif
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
    /// Launch argument for screenshots: -todayState active, finished or skipped.
    private func arrange(_ workout: TodayWorkout) {
        guard let state = UserDefaults.standard.string(forKey: "todayState"), let slot = workout.slot else { return }
        _ = model.updateUserData { repository in
            if state == "skipped" { return try repository.skipSchedule(slot.id, on: slot.date, today: slot.date) }
            let session = try repository.startScheduled(slot.id, on: slot.date)
            try repository.prepareWorkoutLog(session.id)
            if state == "finished" { try repository.finishSession(session.id, early: true) }
        }
    }
    #endif
}

/// What today asks for: the session underway, or the first open slot on the schedule.
struct TodayWorkout {
    let session: WorkoutSession?
    let slot: ScheduleOccurrence?
    let version: RoutineVersion?
    /// The plans the muscle map colors.
    let targets: [RoutineVersion]
    /// Open slots beyond the one shown.
    let more: Int

    init(_ records: TrainingRecords, on day: WorkoutDate) {
        let slots = records.scheduled(on: [day], today: day).filter { $0.status != .moved && records.version($0.versionID) != nil }
        let open = slots.filter { $0.status == .planned || $0.status == .rescheduled }
        session = records.activeSession
        slot = open.first ?? slots.first
        version = slot.flatMap { records.version($0.versionID) }
        targets = session.map { [$0.plan] } ?? slots.compactMap { records.version($0.versionID) }
        more = max(0, open.count - 1)
    }
}
