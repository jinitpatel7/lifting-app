import SwiftUI

private enum HistorySheet: Identifiable {
    case add(WorkoutDate, UUID?), edit(UUID), compare(UUID), photos(WorkoutDate, UUID?), comparePhotos(WorkoutDate), energy(UUID), share(UUID)

    var id: String {
        switch self {
        case .add(let day, let version): "add-\(day.key)-\(version?.uuidString ?? "")"
        case .edit(let id): "edit-\(id.uuidString)"
        case .compare(let id): "compare-\(id.uuidString)"
        case .photos(let day, let session): "photos-\(day.key)-\(session?.uuidString ?? "date")"
        case .comparePhotos(let day): "compare-photos-\(day.key)"
        case .energy(let id): "energy-\(id.uuidString)"
        case .share(let id): "share-\(id.uuidString)"
        }
    }
}

struct HistorySessions: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Binding var filter: HistoryFilter
    @Environment(AppRouter.self) private var router
    @State private var day = WorkoutDate(Date())
    @State private var month = WorkoutDate(Date())
    @State private var opened = false
    @State private var presented: HistorySheet?
    @State private var deleted: DeletedSession?
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let entries = WorkoutHistory.filtered(model.records.sessions, by: filter)
        let missed = SessionMissed.list(model.records, month: month, today: WorkoutDate(Date()))
        VStack(spacing: 12) {
            if !model.records.sessions.isEmpty { HistoryFilters(model: model, filter: $filter) }
            SessionCalendar(month: $month, selected: $day, weekStart: model.records.scheduleSettings?.weekStart ?? .monday, sessions: entries, photoDates: Set(model.records.progressPhotoDates),
                weightDates: Set(model.records.bodyweightEntries.map(\.localDate)), missed: Set(missed.map(\.date)))
            dayCard(entries.filter { $0.localDate == day }, missed: missed.filter { $0.date == day })
            if let deleted, deleted.canRestore(in: model.records) { undoBar(deleted) }
            ForEach(entries.filter { $0.localDate == day }) { session in
                SessionCard(model: model, session: session, unit: unit) { act($0, session) }
            }
        }
        .onAppear(perform: open)
        .onChange(of: router.historyDay) { focus(router.historyDay) }
        .sheet(item: $presented) { sheet($0) }
    }

    /// Opens on the latest workout instead of an empty day.
    private func open() {
        if router.historyDay != nil { focus(router.historyDay) }
        else if !opened, !model.records.sessions.contains(where: { $0.localDate == day }),
                let latest = model.records.sessions.filter({ $0.completedAt != nil }).map(\.localDate).max() { show(latest) }
        opened = true
        #if DEBUG
        // Screenshots: -historyDay 2026-01-31
        if let key = UserDefaults.standard.string(forKey: "historyDay").flatMap({ WorkoutDate($0) }) { show(key) }
        #endif
    }

    private func focus(_ target: WorkoutDate?) {
        guard let target else { return }
        show(target)
        filter = HistoryFilter()
        router.historyDay = nil
    }

    private func show(_ target: WorkoutDate) { month = target; day = target }

    private func dayCard(_ sessions: [WorkoutSession], missed: [SessionMissed]) -> some View {
        let past = day <= WorkoutDate(Date())
        return VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            ForEach(missed) { entry in
                HStack(spacing: 8) {
                    Rectangle().strokeBorder(Palette.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: 13, height: 13).accessibilityHidden(true)
                    (Text("Missed ").foregroundStyle(Palette.muted) + Text(entry.version.name).foregroundStyle(Palette.ink).fontWeight(.medium)).font(.subheadline)
                    Spacer(minLength: 6)
                    Button("Log it") { presented = .add(day, entry.version.id) }.buttonStyle(SecondaryButton()).accessibilityLabel("Log \(entry.version.name)")
                }
            }
            if sessions.isEmpty && missed.isEmpty { Hint(filtering ? "No matching workouts on this date." : "No workout on this date.") }
            if past {
                if sessions.isEmpty { Button("Add missed workout") { presented = .add(day, nil) }.buttonStyle(PrimaryButton(fullWidth: true)) }
                else { Button("Add missed workout") { presented = .add(day, nil) }.buttonStyle(SecondaryButton(fullWidth: true)) }
            }
            LiftDisclosure(title: "Bodyweight and photos") { dayExtras(past: past) }
        }
        .panel()
    }

    private var filtering: Bool {
        filter.routineID != nil || filter.exerciseID != nil || !filter.equipment.isEmpty || filter.from != nil || filter.to != nil
    }

    private func dayExtras(past: Bool) -> some View {
        let weight = model.bodyweight(on: day)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(weight.map { "Bodyweight \(unit.bodyText($0))" } ?? "No bodyweight reading").font(.subheadline)
                Spacer(minLength: 8)
                if past { Button(weight == nil ? "Log" : "Edit") { router.sheet = .bodyweight(day) }.buttonStyle(SecondaryButton()).accessibilityLabel(weight == nil ? "Log bodyweight" : "Edit bodyweight") }
            }
            ProgressPhotoCollection(model: model, photos: model.records.progressPhotos(on: day).filter { $0.subject == nil })
            FlowLayout {
                if past { Button("Link date photos") { presented = .photos(day, nil) }.buttonStyle(SecondaryButton()) }
                if model.records.progressPhotoDates.count > 1 { Button("Compare photos") { presented = .comparePhotos(day) }.buttonStyle(SecondaryButton()) }
            }
        }
    }

    private func undoBar(_ item: DeletedSession) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "trash").foregroundStyle(Palette.muted).accessibilityHidden(true)
            Text("\(item.session.plan.name) deleted").font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Button("Undo") {
                withAnimation(calm ? nil : .easeOut(duration: 0.2)) {
                    if model.updateUserData({ try $0.restoreSession(item) }) { show(item.session.localDate) }
                    deleted = nil
                }
            }.buttonStyle(SecondaryButton()).accessibilityLabel("Undo deleting \(item.session.plan.name)")
        }
        .panel()
        .transition(.opacity)
        .task(id: item.session.id) {
            try? await Task.sleep(for: .seconds(voiceOver ? 30 : 8))
            if !Task.isCancelled { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { deleted = nil } }
        }
    }

    private func delete(_ session: WorkoutSession) {
        withAnimation(calm ? nil : .easeOut(duration: 0.2)) {
            _ = model.updateUserData { deleted = try $0.deleteSession(session.id, today: WorkoutDate(Date())) }
        }
    }

    private func act(_ action: SessionAction, _ session: WorkoutSession) {
        switch action {
        case .edit: presented = .edit(session.id)
        case .compare: presented = .compare(session.id)
        case .repeat: router.startAgain(model, sessionID: session.id)
        case .resume: router.workoutOpen = true
        case .energy: presented = .energy(session.id)
        case .photos: presented = .photos(session.localDate, session.id)
        case .share: presented = .share(session.id)
        case .delete: delete(session)
        }
    }

    @ViewBuilder private func sheet(_ sheet: HistorySheet) -> some View {
        switch sheet {
        case .add(let date, let version):
            SessionEditor(model: model, date: date, versionID: version, unit: unit) { show($0) }
        case .edit(let id):
            if let session = find(id) { SessionEditor(model: model, session: session, date: session.localDate, unit: unit) }
        case .compare(let id):
            if let session = find(id) { SessionComparison(session: session, sessions: model.records.sessions, unit: unit) }
        case .photos(let date, let session): ProgressPhotosSheet(model: model, day: date, sessionID: session)
        case .comparePhotos(let date): ProgressPhotoComparisonSheet(model: model, selected: date)
        case .energy(let id):
            if let session = find(id) { WorkoutEnergyEditor(model: model, session: session) }
        case .share(let id):
            if let session = find(id), session.completedAt != nil { WorkoutSharePreview(session: session, records: model.records, unit: unit) }
        }
    }

    private func find(_ id: UUID) -> WorkoutSession? { model.records.sessions.first { $0.id == id } }
}

/// A scheduled day that passed with nothing logged for that routine.
struct SessionMissed: Identifiable {
    let id: String
    let date: WorkoutDate
    let version: RoutineVersion

    static func list(_ records: TrainingRecords, month: WorkoutDate, today: WorkoutDate) -> [SessionMissed] {
        let days = SessionCalendar.days(in: month).filter { $0 < today }
        guard !days.isEmpty else { return [] }
        let done = Set(records.sessions.map { $0.localDate.key + $0.routineSnapshot.routineID.uuidString })
        return records.scheduled(on: days, today: today).compactMap { slot in
            guard slot.status == .missed, let version = records.version(slot.versionID),
                  !done.contains(slot.date.key + version.routineID.uuidString) else { return nil }
            return SessionMissed(id: slot.id + slot.date.key, date: slot.date, version: version)
        }
    }
}

struct HistoryMetricsRows: View {
    let metrics: HistoryMetrics
    let unit: WeightUnit
    var showDuration = true

    var body: some View {
        LabeledContent("Completed sets", value: String(metrics.sets))
        if showDuration { LabeledContent("Duration", value: metrics.duration.map { workoutClockText(Int($0)) } ?? "Unrecorded") }
        if let volume = metrics.volume { LabeledContent("Volume", value: "\(unit.total(volume)) \(unit.rawValue)") }
    }
}

/// This session's readings, each with its change against an earlier one.
struct HistoryChanges: View {
    let comparison: HistoryComparison
    let unit: WeightUnit
    let wholeWorkout: Bool

    var body: some View {
        let tiles = tiles
        VStack(alignment: .leading, spacing: 10) {
            ReadingGrid {
                ForEach(tiles.indices, id: \.self) { tiles[$0] }
                if tiles.count % 2 == 1 { Palette.surface.accessibilityHidden(true) }
            }
            if !flags.isEmpty { Text(flags.joined(separator: ". ") + ".").font(.footnote.weight(.medium)).foregroundStyle(Palette.accent) }
        }
    }

    private var tiles: [ReadingTile] {
        let since = "the other session", sets = StatChange(now: Double(comparison.current.sets), before: Double(comparison.previous.sets))
        var result = [ReadingTile(label: "Sets", value: "\(comparison.current.sets)",
            change: ChangeBadge(change: sets, amount: abs(sets.difference).formatted(), since: since))]
        if let reps = comparison.reps {
            result.append(ReadingTile(label: "Reps", value: reps.now.formatted(),
                note: comparison.partialReps ? "Matching lifts only" : nil, change: ChangeBadge(.reps, now: reps.now, before: reps.before, unit: unit, since: since)))
        }
        if let volume = comparison.volume {
            result.append(ReadingTile(label: "Volume", value: unit.total(volume.now), suffix: unit.rawValue,
                note: comparison.partialVolume ? "Matching lifts only" : nil, change: ChangeBadge(volume: volume, unit: unit, since: since)))
        }
        if wholeWorkout, let current = comparison.current.duration, let previous = comparison.previous.duration {
            let time = StatChange(now: current.rounded(.down), before: previous.rounded(.down))
            result.append(ReadingTile(label: "Time", value: workoutClockText(Int(current)),
                change: ChangeBadge(change: time, amount: workoutClockText(Int(abs(time.difference))), since: since)))
        }
        return result
    }

    private var flags: [String] {
        [comparison.oneEndedEarly ? "One workout ended early" : nil, comparison.orderChanged ? "Exercise order differed" : nil, comparison.equipmentChanged ? "Equipment differed" : nil,
         comparison.exercisesChanged ? "Exercise selection differed" : nil].compactMap { $0 }
    }
}
