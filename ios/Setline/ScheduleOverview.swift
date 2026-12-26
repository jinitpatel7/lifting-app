import SwiftUI

/// The week, the selected day's sessions, and any program under way.
struct ScheduleOverview: View {
    let model: TrainingModel
    @Environment(AppRouter.self) private var router
    /// The day the visible week is built around. Nil follows today.
    @State private var anchor: WorkoutDate?
    @State private var program: ScheduleProgramRoute?

    var body: some View {
        let today = WorkoutDate(Date()), day = router.scheduleDay ?? today
        let week = (model.records.scheduleSettings ?? ScheduleSettings()).dates(around: anchor ?? today)
        ScheduleWeekCard(model: model, week: week, selected: day, today: today, move: move) { router.scheduleDay = $0 }
            .onAppear { reveal(router.scheduleDay) }
            .onChange(of: router.scheduleDay) { reveal(router.scheduleDay) }
            .sheet(item: $program) { route in
                NavigationStack {
                    ScheduleProgramScreen(model: model, blockID: route.id)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { program = nil } } }
                }
            }
        ViewThatFits(in: .horizontal) {
            HStack { dayTitle(day); Spacer(minLength: 8); editButton }
            VStack(alignment: .leading, spacing: 8) { dayTitle(day); editButton }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 4)
        let slots = model.records.scheduled(on: [day], today: today).filter { model.records.version($0.versionID) != nil }
        ForEach(slots) { slot in
            if let version = model.records.version(slot.versionID) { ScheduleCard(model: model, slot: slot, version: version, today: today) }
        }
        if slots.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardHeading(title: "Nothing scheduled")
                if model.records.currentRoutines.isEmpty { RoutineStartingPoints() }
                else { Hint("Assign routines to weekdays, set a rotation, or build a program block in Edit schedule.") }
            }
            .panel()
        }
        ForEach(model.records.programBlocks.filter { $0.lastDay >= today }) { block in
            ScheduleBlockCard(block: block, today: today) { program = ScheduleProgramRoute(id: block.id) }
        }
    }

    private func dayTitle(_ day: WorkoutDate) -> some View {
        Text(day.long).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
    }

    private var editButton: some View { Button("Edit schedule") { router.sheet = .schedulePlanner }.buttonStyle(SecondaryButton()) }

    private func move(_ days: Int?) {
        let target = days.map { (anchor ?? WorkoutDate(Date())).offset($0) }
        anchor = target
        router.scheduleDay = target
    }

    /// Brings a day chosen elsewhere, such as from a reminder, into the visible week.
    private func reveal(_ day: WorkoutDate?) {
        guard let day else { anchor = nil; return }
        let settings = model.records.scheduleSettings ?? ScheduleSettings()
        if !settings.dates(around: anchor ?? WorkoutDate(Date())).contains(day) { anchor = day }
    }
}

private struct ScheduleProgramRoute: Identifiable { let id: UUID }

private struct ScheduleWeekCard: View {
    let model: TrainingModel
    let week: [WorkoutDate]
    let selected: WorkoutDate
    let today: WorkoutDate
    let move: (Int?) -> Void
    let select: (WorkoutDate) -> Void

    var body: some View {
        let slots = Dictionary(grouping: model.records.scheduled(on: week, today: today), by: \.date)
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(range).font(.headline).foregroundStyle(Palette.ink).lineLimit(2).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                step("chevron.left", "Previous week", -7)
                Button("Today") { move(nil) }.buttonStyle(SecondaryButton())
                step("chevron.right", "Next week", 7)
            }
            .padding(.horizontal, 12).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            HStack(spacing: 0) {
                ForEach(week, id: \.self) { day in cell(day, slots: slots[day] ?? []) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 10).frame(maxWidth: .infinity).surface()
    }

    /// "Nov 2 – Nov 8, 2026", with both years on two lines when the week crosses New Year.
    private var range: String {
        func year(_ day: WorkoutDate) -> String { day.formatted(.dateTime.year()) }
        let first = week[0], last = week[6]
        return year(first) == year(last) ? "\(first.short) – \(last.short), \(year(last))" : "\(first.short), \(year(first)) –\n\(last.short), \(year(last))"
    }

    private func step(_ symbol: String, _ label: String, _ days: Int) -> some View {
        Button { move(days) } label: { Image(systemName: symbol) }.buttonStyle(SecondaryButton()).accessibilityLabel(label)
    }

    private func cell(_ day: WorkoutDate, slots: [ScheduleOccurrence]) -> some View {
        let on = day == selected, now = day == today
        return Button { select(day) } label: {
            VStack(spacing: 4) {
                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption).foregroundStyle(Palette.muted)
                Text(day.formatted(.dateTime.day())).font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(now ? Palette.purple : Palette.ink).underline(now)
                HStack(spacing: 3) { ForEach(slots.prefix(2)) { SchedulePip(status: $0.status) } }.frame(height: 10)
            }
            .lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.vertical, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(on ? Palette.lavender : .clear)
            .overlay(alignment: .top) { Rectangle().fill(on ? Palette.accent : Palette.border).frame(height: 2) }
            .overlay(alignment: .leading) { if day != week.first { Rectangle().fill(Palette.border).frame(width: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.long + ", " + (slots.isEmpty ? "no workout scheduled" :
            slots.map { "\($0.status.rawValue) \(model.records.version($0.versionID)?.name ?? "Workout")" }.joined(separator: ", ")))
        .accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(now ? "Today" : "")
    }
}

/// Filled when done or under way, outlined when still to do, gray when it didn't happen.
struct SchedulePip: View {
    let status: ScheduleStatus

    var body: some View {
        let filled = status == .completed || status == .active, quiet = [.skipped, .missed, .moved].contains(status)
        Rectangle().fill(filled ? Palette.accent : .clear).frame(width: 9, height: 9)
            .overlay { Rectangle().strokeBorder(quiet ? Palette.muted : Palette.accent, lineWidth: 1.5) }
            .accessibilityHidden(true)
    }
}

private struct ScheduleCard: View {
    let model: TrainingModel
    let slot: ScheduleOccurrence
    let version: RoutineVersion
    let today: WorkoutDate
    @Environment(AppRouter.self) private var router
    @State private var skipping = false

    var body: some View {
        let live = slot.canChange || slot.status == .active, involvement = model.involvement([version])
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                if live { RoutineFigure(involvement: involvement) } else { MiniMuscleMap(involvement: involvement) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: slot.status.symbol).font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                        Text(stateLine).font(.footnote.weight(.medium))
                    }
                    .foregroundStyle(slot.status.tint)
                    Text(version.name).font(.title2.weight(.bold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    if let program { Hint(program) }
                    if live { RoutineLiftList(version: version).padding(.top, 8) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if live { actions }
        }
        .panel()
        .alert("Skip scheduled session?", isPresented: $skipping) {
            Button("Skip session", role: .destructive) { _ = model.updateUserData { try $0.skipSchedule(slot.id, on: slot.date, today: today) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text(slot.rotationID == nil ? "This marks the planned session as skipped." : "This advances the rotation by one step.") }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if slot.status == .active || slot.rotationID == nil || slot.date == today {
                Button(model.records.activeSession == nil ? "Start workout" : "Resume workout") { router.start(model, slot: slot) }
                    .buttonStyle(PrimaryButton(fullWidth: true))
            }
            if slot.canChange {
                HStack(spacing: 8) {
                    Button("Move session") { router.sheet = .moveScheduled(slot) }.buttonStyle(SecondaryButton(fullWidth: true))
                    Button("Skip session") { skipping = true }.buttonStyle(SecondaryButton(fullWidth: true))
                }
            }
        }
    }

    private var stateLine: String {
        guard let detail else { return slot.status.rawValue }
        return [.moved, .rescheduled].contains(slot.status) ? detail : "\(slot.status.rawValue), \(detail)"
    }

    private var detail: String? {
        if slot.status == .moved, let day = slot.record?.localDate { return "Moved to \(day.short)" }
        if let day = slot.record?.movedFrom?.last { return "Moved from \(day.short)" }
        return slot.rotationID == nil ? nil : "Rotating sequence"
    }

    private var program: String? {
        guard let record = slot.record, let block = model.records.programBlocks.first(where: { $0.id == record.programBlockID }) else { return nil }
        let index = block.weekIndex(for: record.movedFrom?.first ?? record.localDate), week = block.weeks?[index] ?? ProgramWeek()
        return "\(block.name), week \(index + 1), \(week.kind.rawValue)" + (week.notes.isEmpty ? "" : ". \(week.notes)")
    }
}

/// Each week of a program, with this one marked.
private struct ScheduleBlockCard: View {
    let block: ProgramBlock
    let today: WorkoutDate
    let open: () -> Void

    var body: some View {
        let now = block.firstDay > today ? -1 : block.weekIndex(for: today)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardHeading(title: block.name)
                Spacer(minLength: 8)
                Button("Open program", action: open).buttonStyle(SecondaryButton())
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 2)], spacing: 2) {
                ForEach(0..<block.weekCount, id: \.self) { index in week(index, now: now) }
            }
        }
        .panel()
    }

    private func week(_ index: Int, now: Int) -> some View {
        let kind = block.weeks?[index]?.kind ?? .training
        return VStack(alignment: .leading, spacing: 1) {
            Text("\(index + 1)").font(.headline).foregroundStyle(Palette.ink).monospacedDigit()
            Text(kind.rawValue).font(.caption).foregroundStyle(index == now ? Palette.text : Palette.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
        .background(index == now ? Palette.lavender : .clear)
        .overlay(alignment: .top) { Rectangle().fill(kind == .progression ? Palette.mark : kind == .deload ? Palette.line : Palette.markSoft).frame(height: 4) }
        .opacity(index < now ? 0.75 : 1)
        .accessibilityElement(children: .ignore).accessibilityLabel("Week \(index + 1), \(kind.rawValue)\(index == now ? ", this week" : "")")
    }
}
