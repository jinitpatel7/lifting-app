import SwiftUI

extension ScheduleStatus {
    var symbol: String {
        switch self {
        case .planned: "calendar"
        case .completed: "checkmark.circle.fill"
        case .active: "play.circle.fill"
        case .skipped: "forward.circle"
        case .missed: "clock.badge.exclamationmark"
        case .rescheduled, .moved: "arrow.turn.down.right"
        }
    }

    var tint: Color {
        switch self {
        case .completed: Palette.good
        case .skipped, .missed: Palette.muted
        case .rescheduled, .moved: Palette.red
        default: Palette.purple
        }
    }
}

extension WorkoutDate {
    var localPickerDate: Date {
        var format = Self.format
        format.timeZone = .current
        return (try? format.parse(key)) ?? Date()
    }
}

private struct ScheduleVersionPicker: View {
    let records: TrainingRecords
    @Binding var selection: UUID?

    var body: some View {
        RoutineChoice(label: "Routine version", selection: $selection, options: [(nil, "Choose")]
            + records.availableVersions.map { (Optional($0.id), "\($0.name) · v\($0.revision)") })
    }
}

struct TrainingScheduleSheet: View {
    let model: TrainingModel
    @Environment(\.dismiss) private var dismiss
    @State private var settings: ScheduleSettings
    @State private var problem: String?

    init(model: TrainingModel) {
        self.model = model
        _settings = State(initialValue: model.records.scheduleSettings ?? ScheduleSettings())
    }

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Training schedule") {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeading(title: "Calendar view")
                    RoutineColumns {
                        RoutineChoice(label: "Week starts on", selection: $settings.weekStart, options: TrainingWeekday.allCases.map { ($0, $0.label) })
                        RoutineChoice(label: "Show", selection: $settings.mode, options: ScheduleSettings.ViewMode.allCases.map { ($0, $0.rawValue) })
                    }
                    Button("Save calendar view") {
                        problem = model.routineProblem(unless: model.updateUserData { try $0.saveScheduleSettings(settings) })
                        if problem == nil { dismiss() }
                    }
                    .buttonStyle(SecondaryButton())
                    RoutineProblem(text: problem)
                }
                .panel()
                ScheduleWeekdayCard(model: model)
                ScheduleRotationCard(model: model)
                ScheduleProgramsCard(model: model)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

private struct ScheduleWeekdayCard: View {
    let model: TrainingModel
    @State private var open = true
    @State private var weekday = WorkoutDate(Date()).weekday
    @State private var start = Date()
    @State private var versionID: UUID?
    @State private var problem: String?

    var body: some View {
        let first = (model.records.scheduleSettings ?? ScheduleSettings()).weekStart.rawValue
        let rules = (model.records.weekdayRules ?? []).filter { $0.endBefore == nil }
            .sorted { ($0.weekday.rawValue - first + 7) % 7 < ($1.weekday.rawValue - first + 7) % 7 }
        DisclosureGroup("Weekday assignments", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) { ForEach(rules) { rule in row(rule); RoutineRule() } }
                RoutineColumns {
                    RoutineChoice(label: "Weekday", selection: $weekday, options: TrainingWeekday.allCases.map { ($0, $0.label) })
                    ScheduleVersionPicker(records: model.records, selection: $versionID)
                }
                RoutineDateField(label: "Start date", date: $start)
                Button("Assign weekday", action: assign).buttonStyle(SecondaryButton()).disabled(versionID == nil)
                RoutineProblem(text: problem)
            }
        }
        .panel()
    }

    private func row(_ rule: WeekdayAssignment) -> some View {
        HStack(spacing: 10) {
            Text(rule.weekday.label.prefix(3)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.purple).frame(minWidth: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.records.version(rule.versionID)?.name ?? "Routine").font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                Text("From \(rule.start.short)").font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 4)
            Button("End") { problem = model.routineProblem(unless: model.updateUserData { try $0.endWeekday(rule.id, today: WorkoutDate(Date())) }) }
                .buttonStyle(RoutineQuietButton()).accessibilityLabel("End \(rule.weekday.label) assignment")
        }
        .padding(.vertical, 4)
    }

    private func assign() {
        guard let versionID else { return }
        let rule = WeekdayAssignment(weekday: weekday, versionID: versionID, start: WorkoutDate(start))
        problem = model.routineProblem(unless: model.updateUserData { try $0.assignWeekday(rule) })
        if problem == nil { self.versionID = nil }
    }
}

private struct ScheduleRotationCard: View {
    private struct Step: Identifiable { let id = UUID(); let versionID: UUID }

    let model: TrainingModel
    @State private var start = Date()
    @State private var interval: Int
    @State private var versionID: UUID?
    @State private var steps: [Step]
    @State private var problem: String?

    init(model: TrainingModel) {
        self.model = model
        let current = model.records.rotations?.first { $0.endBefore == nil }
        _interval = State(initialValue: current?.interval ?? 1)
        _steps = State(initialValue: (current?.versionIDs ?? []).map { Step(versionID: $0) })
    }

    var body: some View {
        let current = model.records.rotations?.first { $0.endBefore == nil }
        DisclosureGroup("Rotating sequence") {
            VStack(alignment: .leading, spacing: 10) {
                Hint("Finishing or skipping a session moves to the next step. A missed day holds your place.")
                if let current { summary(current) }
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in row(step, at: index); RoutineRule() }
                }
                ScheduleVersionPicker(records: model.records, selection: $versionID)
                Button("Add to sequence") { if let versionID { steps.append(Step(versionID: versionID)); self.versionID = nil } }
                    .buttonStyle(SecondaryButton()).disabled(versionID == nil)
                RoutineDateField(label: "Start date", date: $start)
                RoutineStepper(label: "Days between slots", value: $interval, range: 1...30)
                Button(current == nil ? "Save rotation" : "Replace rotation", action: save).buttonStyle(SecondaryButton()).disabled(steps.isEmpty)
                RoutineProblem(text: problem)
            }
        }
        .panel()
    }

    private func summary(_ rotation: RoutineRotation) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(rotation.versionIDs.compactMap { model.records.version($0)?.name }.joined(separator: " → ")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                Text("\(rotation.interval == 1 ? "Every day" : "Every \(rotation.interval) days") from \(rotation.start.short)").font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 4)
            Button("End") {
                problem = model.routineProblem(unless: model.updateUserData { try $0.endRotation(rotation.id, today: WorkoutDate(Date())) })
                if problem == nil { steps = [] }
            }
            .buttonStyle(RoutineQuietButton()).accessibilityLabel("End rotation")
        }
        .padding(10).background(Palette.lavender, in: RoundedRectangle(cornerRadius: panelRadius))
    }

    private func row(_ step: Step, at index: Int) -> some View {
        let name = model.records.version(step.versionID)?.name ?? "Routine"
        return HStack(spacing: 0) {
            Text("\(index + 1)").font(.subheadline.weight(.medium)).foregroundStyle(Palette.purple).frame(minWidth: 24, alignment: .leading)
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
            Spacer(minLength: 4)
            icon("arrow.up", "Move \(name) up") { steps.swapAt(index, index - 1) }.disabled(index == 0).opacity(index == 0 ? 0.3 : 1)
            icon("arrow.down", "Move \(name) down") { steps.swapAt(index, index + 1) }.disabled(index + 1 == steps.count).opacity(index + 1 == steps.count ? 0.3 : 1)
            icon("xmark", "Remove \(name)") { steps.removeAll { $0.id == step.id } }
        }
    }

    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless).foregroundStyle(Palette.purple).accessibilityLabel(label)
    }

    private func save() {
        let rotation = RoutineRotation(start: WorkoutDate(start), interval: interval, versionIDs: steps.map(\.versionID))
        problem = model.routineProblem(unless: model.updateUserData { try $0.saveRotation(rotation, today: WorkoutDate(Date())) })
    }
}

private struct ScheduleProgramsCard: View {
    let model: TrainingModel
    @State private var name = ""
    @State private var start = Date()
    @State private var count = 4
    @State private var problem: String?

    var body: some View {
        DisclosureGroup("Program blocks") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    ForEach(model.records.programBlocks) { block in
                        NavigationLink { ScheduleProgramScreen(model: model, blockID: block.id) } label: { row(block) }.buttonStyle(.plain)
                        RoutineRule()
                    }
                }
                RoutineField(label: "Program name", text: $name)
                RoutineDateField(label: "Start date", date: $start)
                RoutineStepper(label: "Weeks", value: $count, range: 2...52)
                Button("Create program block", action: create).buttonStyle(SecondaryButton())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                RoutineProblem(text: problem)
            }
        }
        .panel()
    }

    private func row(_ block: ProgramBlock) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(block.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                Text("\(block.firstDay.short) – \(block.lastDay.short)").font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.purple).accessibilityHidden(true)
        }
        .padding(.vertical, 6).frame(minHeight: 44).contentShape(Rectangle())
    }

    private func create() {
        let first = WorkoutDate(start)
        let block = ProgramBlock(name: name.trimmingCharacters(in: .whitespacesAndNewlines), firstDay: first, lastDay: first.offset(count * 7 - 1))
        problem = model.routineProblem(unless: model.updateUserData { try $0.addProgramBlock(block) })
        if problem == nil { name = "" }
    }
}

struct ScheduleProgramScreen: View {
    let model: TrainingModel
    let blockID: UUID
    @State private var week = -1
    @State private var draft = ProgramWeek()
    @State private var workoutDate = Date()
    @State private var versionID: UUID?
    @State private var problem: String?

    var body: some View {
        if let block = model.records.programBlocks.first(where: { $0.id == blockID }) {
            let index = max(0, week), first = block.firstDay.offset(index * 7), last = min(first.offset(6), block.lastDay)
            RoutinePage(title: block.name) {
                weekCard(block, index: index, first: first, last: last)
                sessionsCard(block, index: index, first: first, last: last)
                RoutineProblem(text: problem)
            }
            .onAppear { if week < 0 { select(min(block.weekCount - 1, block.weekIndex(for: WorkoutDate(Date()))), in: block) } }
        }
    }

    private func weekCard(_ block: ProgramBlock, index: Int, first: WorkoutDate, last: WorkoutDate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            RoutineChoice(label: "Program week", selection: Binding(get: { index }, set: { select($0, in: block) }),
                options: (0..<block.weekCount).map { ($0, "Week \($0 + 1) · \((block.weeks?[$0]?.kind ?? .training).rawValue)") })
            Hint("\(first.short) – \(last.short)")
            SelectionControl(label: "Week type", selection: $draft.kind, options: ProgramWeekKind.allCases, title: \.rawValue)
            RoutineField(label: "Notes", text: $draft.notes, spoken: "Progression or deload notes", multiline: true)
            Button("Save week") {
                problem = model.routineProblem(unless: model.updateUserData { try $0.setProgramWeek(blockID: block.id, index: index, week: draft) })
            }
            .buttonStyle(SecondaryButton()).disabled(draft == block.weeks?[index] ?? ProgramWeek())
        }
        .panel()
    }

    private func sessionsCard(_ block: ProgramBlock, index: Int, first: WorkoutDate, last: WorkoutDate) -> some View {
        let entries = model.records.schedule.filter { $0.programBlockID == blockID && block.weekIndex(for: $0.movedFrom?.first ?? $0.localDate) == index }
            .sorted { $0.localDate < $1.localDate }
        let slots = model.records.scheduled(on: entries.map(\.localDate), today: WorkoutDate(Date()))
        return VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: "Scheduled sessions")
            if entries.isEmpty { Hint("No sessions assigned to this week.") }
            ForEach(entries) { entry in
                if let version = model.records.version(entry.routineVersionID) {
                    row(entry, version: version, status: slots.first { $0.id == entry.id.uuidString }?.status ?? .planned)
                }
            }
            RoutineRule()
            RoutineDateField(label: "Session date", date: $workoutDate, range: first.localPickerDate...last.localPickerDate)
            ScheduleVersionPicker(records: model.records, selection: $versionID)
            Button("Add program session") { add(to: block, within: first...last) }.buttonStyle(SecondaryButton()).disabled(versionID == nil)
        }
        .panel()
    }

    private func row(_ entry: ScheduledWorkout, version: RoutineVersion, status: ScheduleStatus) -> some View {
        HStack(spacing: 10) {
            Image(systemName: status.symbol).foregroundStyle(status.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(version.name) · v\(version.revision)").font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                Text("\(entry.localDate.short) · \(status.rawValue)").font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func add(to block: ProgramBlock, within days: ClosedRange<WorkoutDate>) {
        guard let versionID else { return }
        let day = WorkoutDate(workoutDate)
        problem = model.routineProblem(unless: model.updateUserData { store in
            guard days.contains(day) else { throw TrainingDataError.invalidRecord("Choose a date within this program week.") }
            try store.addScheduledWorkout(ScheduledWorkout(localDate: day, routineVersionID: versionID, programBlockID: block.id))
        })
        if problem == nil { self.versionID = nil }
    }

    private func select(_ index: Int, in block: ProgramBlock) {
        week = index
        draft = block.weeks?[index] ?? ProgramWeek()
        workoutDate = block.firstDay.offset(index * 7).localPickerDate
        problem = nil
    }
}

/// Picks one day on a calendar, then saves.
private struct ScheduleDatePage: View {
    let title: String
    let label: String
    let button: String
    var from: Date? = nil
    @Binding var date: Date
    let save: () -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            RoutinePage(title: title) {
                Group {
                    if let from { DatePicker(label, selection: $date, in: from..., displayedComponents: .date) }
                    else { DatePicker(label, selection: $date, displayedComponents: .date) }
                }
                .datePickerStyle(.graphical).labelsHidden().panel(10)
                RoutineProblem(text: problem)
                Button("\(button) \(WorkoutDate(date).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))") {
                    problem = save()
                    if problem == nil { Haptics.play(.success); dismiss() }
                }
                .buttonStyle(PrimaryButton(fullWidth: true))
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct ScheduleMoveSheet: View {
    let model: TrainingModel
    let slot: ScheduleOccurrence
    @State private var destination: Date

    init(model: TrainingModel, slot: ScheduleOccurrence) {
        self.model = model
        self.slot = slot
        let today = WorkoutDate(Date())
        _destination = State(initialValue: (today == slot.date ? today.offset(1) : today).localPickerDate)
    }

    var body: some View {
        ScheduleDatePage(title: "Move \(model.records.version(slot.versionID)?.name ?? "session")", label: "New workout date", button: "Move to",
                         from: WorkoutDate(Date()).localPickerDate, date: $destination) {
            model.routineProblem(unless: model.updateUserData {
                try $0.moveSchedule(slot.id, on: slot.date, to: WorkoutDate(destination), today: WorkoutDate(Date()))
            })
        }
    }
}

struct ScheduleWorkoutSheet: View {
    let model: TrainingModel
    let version: RoutineVersion
    @State private var date = Date()

    var body: some View {
        ScheduleDatePage(title: "Schedule \(version.name)", label: "Workout date", button: "Schedule for", date: $date) {
            model.routineProblem(unless: model.scheduleWorkout(versionID: version.id, date: date))
        }
    }
}

struct ReadinessSheet: View {
    let model: TrainingModel
    let day: WorkoutDate
    @Environment(\.dismiss) private var dismiss
    @State private var soreness: Int
    @State private var sleep: Int
    @State private var energy: Int
    @State private var motivation: Int
    @State private var problem: String?

    init(model: TrainingModel, day: WorkoutDate) {
        self.model = model
        self.day = day
        let entry = model.records.readiness.last { $0.localDate == day }
        _soreness = State(initialValue: entry?.soreness ?? 0)
        _sleep = State(initialValue: entry?.sleepQuality ?? 0)
        _energy = State(initialValue: entry?.energy ?? 0)
        _motivation = State(initialValue: entry?.motivation ?? 0)
    }

    var body: some View {
        NavigationStack {
            RoutinePage(title: "Readiness, \(day.short)") {
                VStack(spacing: 16) {
                    ReadinessScale(title: "Soreness", low: "None", high: "High", value: $soreness)
                    RoutineRule()
                    ReadinessScale(title: "Sleep quality", low: "Low", high: "High", value: $sleep)
                    RoutineRule()
                    ReadinessScale(title: "Energy", low: "Low", high: "High", value: $energy)
                    RoutineRule()
                    ReadinessScale(title: "Motivation", low: "Low", high: "High", value: $motivation)
                }
                .panel()
                RoutineProblem(text: problem)
                Button("Save check-in") {
                    problem = model.routineProblem(unless: model.updateUserData {
                        try $0.saveReadiness(on: day, soreness: soreness, sleep: sleep, energy: energy, motivation: motivation)
                    })
                    if problem == nil { dismiss() }
                }
                .buttonStyle(PrimaryButton(fullWidth: true)).disabled([soreness, sleep, energy, motivation].contains(0))
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// Five blocks that fill up to the chosen rating.
private struct ReadinessScale: View {
    let title: String
    let low: String
    let high: String
    @Binding var value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                CardHeading(title: title)
                Spacer(minLength: 8)
                Text(value == 0 ? "–" : "\(value)").font(.title2.weight(.semibold)).foregroundStyle(value == 0 ? Palette.muted : Palette.ink)
                    .monospacedDigit().contentTransition(.numericText())
            }
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { step in
                    Button { value = step } label: {
                        Rectangle().fill(step <= value ? Palette.mark : Palette.strong).frame(height: 26).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack { Text(low); Spacer(); Text(high) }.font(.caption).foregroundStyle(Palette.muted)
        }
        .animation(.easeOut(duration: 0.15), value: value)
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(value == 0 ? "Not rated" : "\(value) of 5").accessibilityHint("1 is \(low.lowercased()), 5 is \(high.lowercased())")
        .accessibilityAdjustableAction { direction in value = min(5, max(1, value + (direction == .increment ? 1 : -1))) }
    }
}
