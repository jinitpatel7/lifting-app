import SwiftUI

/// The live workout: one exercise and one set at a time.
struct WorkoutLogger: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var place = LoggerStore.load()
    @State private var expanded: Set<String> = []
    @State private var sheet: LoggerSheet?
    @State private var confirm: LoggerConfirm?
    @State private var notice: String?
    @FocusState private var typing: Bool

    var body: some View {
        if let session = model.records.activeSession {
            VStack(spacing: 0) {
                if let log = session.workoutLog {
                    let focus = LoggerFocus(log: log, plan: session.plan, place: place?.sessionID == session.id ? place : nil)
                    header(session, log: log, focus: focus)
                    ScrollViewReader { scroll in
                        ScrollView { stage(session, log: log, focus: focus) }
                            .scrollDismissesKeyboard(.interactively)
                            .onChange(of: focus.exercise?.id) { scroll.scrollTo("top", anchor: .top) }
                            .onChange(of: model.storageError) { if model.storageError != nil { scroll.scrollTo("top", anchor: .top) } }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) { dock(session, log: log, focus: focus) }
                } else {
                    unprepared(session)
                }
            }
            .background(Palette.background.ignoresSafeArea())
            .foregroundStyle(Palette.text).tint(Palette.accent)
            .sheet(item: $sheet) { present($0, session: session) }
            .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                titleVisibility: .visible, presenting: confirm) { item in
                Button(item.button, role: item.destructive ? .destructive : nil) { perform(item, session: session) }
            }
            .task(id: session.id) { model.prepareWorkoutLog(session.id) }
            .onChange(of: model.outsideSteps) { show(nil) }
            #if DEBUG
            .task { LoggerScript.run(model: model, unit: unit, router: router, show: { show($0, set: $1) }) { if let item = LoggerSheet(debug: $0, session: model.records.activeSession) { sheet = item } else { expanded.insert($0) } } }
            #endif
        }
    }

    // MARK: Top

    private func header(_ session: WorkoutSession, log: WorkoutLog, focus: LoggerFocus) -> some View {
        let sets = log.exercises.flatMap(\.rows).count
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(session.plan.name).font(.title2.weight(.bold)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Button("Finish") { finish(session, log: log) }.buttonStyle(SecondaryButton())
                Button { typing = false; router.workoutOpen = false } label: {
                    Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Minimize workout").padding(.trailing, -10)
            }
            HStack(alignment: .firstTextBaseline) {
                (Text("\(session.performedSets.count)").font(.headline).foregroundStyle(Palette.ink) + Text(" of \(sets) sets"))
                Spacer(minLength: 8)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let active = workoutClockText(Int(session.workoutTimes(at: context.date, clock: log.clock).active))
                    Text(active).font(.headline).foregroundStyle(Palette.ink) + Text(log.clock?.pausedAt == nil ? "" : " paused")
                }
            }
            .font(.footnote).foregroundStyle(Palette.muted).monospacedDigit()
            if !focus.open.isEmpty {
                LoggerTrack(exercises: focus.open, current: focus.exercise?.id, row: focus.row?.id, name: { name($0, in: session) }) { Haptics.play(.select); show($0) }
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)
        .frame(maxWidth: 590).frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func unprepared(_ session: WorkoutSession) -> some View {
        VStack(spacing: 12) {
            Spacer()
            if let error = model.storageError { Text(error).foregroundStyle(Palette.red).multilineTextAlignment(.center) }
            Button("Prepare set rows") { model.prepareWorkoutLog(session.id) }.buttonStyle(PrimaryButton())
            Button("Minimize workout") { router.workoutOpen = false }.buttonStyle(SecondaryButton())
            Spacer()
        }
        .padding(16).frame(maxWidth: .infinity)
    }

    // MARK: Exercise

    private func stage(_ session: WorkoutSession, log: WorkoutLog, focus: LoggerFocus) -> some View {
        VStack(spacing: 12) {
            if let error = model.storageError { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Palette.red).panel() }
            if let notice { Label(notice, systemImage: "checkmark").font(.subheadline).foregroundStyle(Palette.good).panel() }
            if let exercise = focus.exercise, let entry = session.plan.exercises.first(where: { $0.id == exercise.id }) {
                exerciseCard(session, log: log, focus: focus, exercise: exercise, entry: entry)
                    .id(exercise.id)
                    .transition(calm ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    CardHeading(title: "No exercises yet")
                    Button("Add exercise") { sheet = .add }.buttonStyle(PrimaryButton(fullWidth: true))
                }.panel()
            }
            if !focus.queued.isEmpty { queue(focus.queued, session: session) }
            workoutOptions(session, log: log)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 590).frame(maxWidth: .infinity)
        .id("top")
    }

    private func exerciseCard(_ session: WorkoutSession, log: WorkoutLog, focus: LoggerFocus, exercise: WorkoutExerciseLog, entry: PlannedExercise) -> some View {
        let position = focus.open.firstIndex { $0.id == exercise.id } ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                move("chevron.left", "Previous exercise", to: position > 0 ? focus.open[position - 1].id : nil)
                VStack(spacing: 0) {
                    Text("Exercise \(position + 1) of \(focus.open.count)").font(.caption).foregroundStyle(Palette.muted)
                    Text(entry.variant.exercise.name).font(.title3.weight(.bold)).foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity)
                move("chevron.right", "Next exercise", to: position + 1 < focus.open.count ? focus.open[position + 1].id : nil)
            }
            if let version = model.records.version(session.routineSnapshot.id), version.revision > 0,
               WorkoutAnalytics.context(session, records: model.records).kind != .deload {
                LoggerSuggestionCard(model: model, session: session, version: version, entry: entry, exercise: exercise, unit: unit, why: disclosure("why"))
            }
            if let group = session.plan.groups?.first(where: { $0.exerciseIDs.contains(exercise.id) }) {
                Label(groupText(group, except: exercise.id, in: session), systemImage: "link").font(.footnote.weight(.medium)).foregroundStyle(Palette.purple)
            }
            if !exercise.notes.isEmpty { Text(exercise.notes).font(.footnote).foregroundStyle(Palette.text) }
            tabs(session, exercise: exercise, current: focus.row?.id)
            if let row = focus.row {
                LoggerSetCard(session: session, history: model.records.sessions, exercise: exercise, entry: entry, row: row, unit: unit,
                    expanded: $expanded, typing: $typing, change: { change(session, $0) }, editGear: { sheet = .gear(entry) },
                    delete: { remove(.removeSet(exercise.id, row.id), set: true, hasResults: row.status == .completed, in: session) })
                    .id(row.id).transition(.opacity)
            } else { Hint("Add a set to start logging.") }
            exerciseOptions(session, exercise: exercise, entry: entry, position: position, count: focus.open.count)
        }
        .panel(12)
    }

    private func move(_ symbol: String, _ label: String, to id: UUID?) -> some View {
        Button { if let id { Haptics.play(.select); show(id) } } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(Palette.purple).disabled(id == nil).opacity(id == nil ? 0.3 : 1).accessibilityLabel(label)
    }

    private func groupText(_ group: RoutineGroup, except id: UUID, in session: WorkoutSession) -> String {
        "\(group.kind.rawValue), \(group.rounds) rounds, with \(group.exerciseIDs.filter { $0 != id }.map { name($0, in: session) }.joined(separator: ", "))"
    }

    private func tabs(_ session: WorkoutSession, exercise: WorkoutExerciseLog, current: UUID?) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 110 : 58), spacing: 6)], spacing: 6) {
            ForEach(exercise.rows) { row in
                let result = session.performedSets.first { $0.id == row.id }
                let detail = row.status == .skipped ? "Skipped" : result.map { LoggerText.result($0, unit: unit, effort: false).replacingOccurrences(of: " \(unit.rawValue)", with: "") } ?? ""
                Button { Haptics.play(.select); show(exercise.id, set: row.id) } label: {
                    tab((row.purpose == .warmUp ? "W" : "") + String(exercise.number(of: row)), detail: detail, status: row.status, selected: row.id == current)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(exercise.name(of: row)), \(row.status == .pending ? "to do" : row.status.rawValue) \(row.status == .completed ? detail : "")")
                .accessibilityAddTraits(row.id == current ? .isSelected : [])
            }
            Button { change(session, .addSet(exercise.id, .working)) } label: { tab("+", detail: "Set", status: .pending, selected: false) }
                .buttonStyle(.plain).accessibilityLabel("Add working set")
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Sets")
    }

    private func tab(_ title: String, detail: String, status: WorkoutSetStatus, selected: Bool) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.headline)
            if !detail.isEmpty { Text(detail).font(.caption2).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit() }
        }
        .foregroundStyle(status == .completed ? Palette.ink : status == .skipped ? Palette.muted : Palette.text)
        .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 50)
        .background(status == .completed ? Palette.lavender : Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
        .overlay {
            RoundedRectangle(cornerRadius: panelRadius)
                .strokeBorder(selected ? Palette.accent : Palette.border, style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: status == .skipped && !selected ? [4, 3] : []))
        }
        .contentShape(Rectangle())
    }

    private func exerciseOptions(_ session: WorkoutSession, exercise: WorkoutExerciseLog, entry: PlannedExercise, position: Int, count: Int) -> some View {
        LoggerDisclosure(title: "Exercise notes and options", open: disclosure("exercise")) {
            VStack(alignment: .leading, spacing: 10) {
                LoggerInput(label: "Exercise notes", value: exercise.notes, keyboard: .default, multiline: true, typing: $typing) {
                    change(session, .exerciseNotes(exercise.id, $0))
                }
                FlowLayout(spacing: 8) {
                    Button("Swap exercise") { sheet = .swap(exercise.id) }
                    Button("Add warm-up set") { change(session, .addSet(exercise.id, .warmUp)) }
                    Button("Equipment busy") { change(session, .queue(exercise.id, true)); show(nil) }
                    Button("Skip remaining sets") { change(session, .skipExercise(exercise.id)) }
                    if exercise.rows.contains(where: { $0.status == .skipped }) { Button("Restore skipped sets") { change(session, .restoreExercise(exercise.id)) } }
                    if position > 0 { Button("Move exercise earlier") { change(session, .moveExercise(exercise.id, -1)) } }
                    if position + 1 < count { Button("Move exercise later") { change(session, .moveExercise(exercise.id, 1)) } }
                    Button("Delete exercise", role: .destructive) {
                        remove(.removeExercise(exercise.id), set: false, hasResults: exercise.completed > 0, in: session)
                    }
                }
                .buttonStyle(SecondaryButton())
                if let forecast = session.performanceForecasts?.last(where: { $0.slotID == entry.id && $0.variant == entry.variant.key }) {
                    ForecastDetails(forecast: forecast, unit: unit, label: "Performance forecast", saved: true)
                }
            }
        }
    }

    // MARK: Workout

    private func queue(_ exercises: [WorkoutExerciseLog], session: WorkoutSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeading(title: "Busy equipment")
            ForEach(exercises) { exercise in
                HStack {
                    Text(name(exercise.id, in: session)).font(.subheadline)
                    Spacer(minLength: 8)
                    Button("Resume exercise") { change(session, .queue(exercise.id, false)); show(exercise.id) }.buttonStyle(SecondaryButton())
                }
            }
        }.panel()
    }

    private func workoutOptions(_ session: WorkoutSession, log: WorkoutLog) -> some View {
        LoggerDisclosure(title: "Workout options", open: disclosure("workout")) {
            VStack(alignment: .leading, spacing: 10) {
                LoggerInput(label: "Workout notes", value: log.notes, keyboard: .default, multiline: true, typing: $typing) { change(session, .sessionNotes($0)) }
                Toggle("Track actual rest", isOn: Binding(get: { log.trackRest == true }, set: { change(session, .trackRest($0)) })).font(.subheadline).frame(minHeight: 44)
                FlowLayout(spacing: 8) {
                    Button("Add exercise") { sheet = .add }
                    Button("Edit this workout") { sheet = .plan }
                    if model.records.currentRoutines.contains(where: { $0.routineID == session.plan.routineID }) { Button("Update routine") { confirm = .routine } }
                    Button("End early") { confirm = .early }
                }
                .buttonStyle(SecondaryButton())
            }
        }
        .padding(.horizontal, 12).surface()
    }

    // MARK: Dock

    private func dock(_ session: WorkoutSession, log: WorkoutLog, focus: LoggerFocus) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 8) {
            if let rest = log.rest, !typing { LoggerRest(session: session, log: log, rest: rest) { change(session, $0) }.transition(.move(edge: .bottom).combined(with: .opacity)) }
            layout {
                HStack(spacing: 8) {
                    if typing { Button("Done") { typing = false } }
                    else {
                        let paused = log.clock?.pausedAt != nil
                        Button(paused ? "Resume" : "Pause") { change(session, paused ? .resume : .pause) }
                            .accessibilityLabel(paused ? "Resume workout" : "Pause workout")
                        if let undo = log.undo { Button("Undo") { undoLast(session) }.accessibilityLabel("Undo \(undo.label)") }
                    }
                }
                .buttonStyle(SecondaryButton(fullWidth: typeSize.isAccessibilitySize))
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
                primary(session, log: log, focus: focus)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: 590).frame(maxWidth: .infinity)
        .background { Palette.background.ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .animation(calm ? nil : .easeOut(duration: 0.2), value: log.rest == nil)
    }

    @ViewBuilder private func primary(_ session: WorkoutSession, log: WorkoutLog, focus: LoggerFocus) -> some View {
        Group {
            if let exercise = focus.exercise, let row = focus.row, row.status == .pending {
                if log.clock?.pausedAt != nil { Button("Resume to log sets") { change(session, .resume) } }
                else { Button("Complete \(exercise.name(of: row).lowercased())") { complete(session, exercise: exercise, row: row) } }
            } else if let next = focus.next {
                let same = next.exerciseID == focus.exercise?.id
                Button("Next: \(same ? focus.exercise?.name(of: next.row) ?? "" : name(next.exerciseID, in: session))") { show(nil) }
            } else if focus.queued.isEmpty, !log.exercises.flatMap(\.rows).isEmpty {
                Button("Finish workout") { finish(session, log: log) }
            } else { Spacer(minLength: 0) }
        }
        .buttonStyle(PrimaryButton(fullWidth: true)).lineLimit(2).minimumScaleFactor(0.8)
    }

    // MARK: Actions

    private func name(_ id: UUID, in session: WorkoutSession) -> String { session.plan.exercises.first { $0.id == id }?.variant.exercise.name ?? "" }

    private func disclosure(_ key: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(key) }, set: { if $0 { expanded.insert(key) } else { expanded.remove(key) } })
    }

    private func change(_ session: WorkoutSession, _ action: WorkoutLogChange) {
        notice = nil
        switch action {
        // Typing stays quiet, and finishing a set has its own feel.
        case .complete, .editSet, .editRest, .sessionNotes, .exerciseNotes, .trackRest: break
        default: Haptics.play(.tap)
        }
        withAnimation(calm ? nil : .easeOut(duration: 0.2)) { model.logChange(session.id, action) }
    }

    /// Shows an exercise, or whatever the plan has next. The choice is saved at once.
    private func show(_ exercise: UUID?, set: UUID? = nil) {
        guard let session = model.records.activeSession else { return }
        typing = false
        notice = nil
        if model.storageError != nil { model.storageError = nil }
        withAnimation(calm ? nil : .easeOut(duration: 0.25)) { place = LoggerPlace(sessionID: session.id, exerciseID: exercise, setID: set) }
        LoggerStore.save(place)
    }

    private func complete(_ session: WorkoutSession, exercise: WorkoutExerciseLog, row: WorkoutSetRow) {
        change(session, .complete(exercise.id, row.id, unit))
        guard model.storageError == nil else { return }
        // Stay on this exercise while it has sets left. Supersets and finished exercises follow the plan.
        let left = model.records.activeSession?.workoutLog?.exercises.first { $0.id == exercise.id }?.rows.contains { $0.status == .pending } == true
        Haptics.play(left ? .setLogged : .exerciseDone)
        let grouped = session.plan.groups?.contains { $0.exerciseIDs.contains(exercise.id) } == true
        show(left && !grouped ? exercise.id : nil)
    }

    private func undoLast(_ session: WorkoutSession) {
        let before = Set(session.performedSets.map(\.id))
        change(session, .undoLast)
        guard let now = model.records.activeSession, let log = now.workoutLog else { return }
        let after = Set(now.performedSets.map(\.id))
        let reopened = log.exercises.first { $0.rows.contains { before.contains($0.id) && !after.contains($0.id) } }
        show(reopened?.id ?? place?.exerciseID)
    }

    private func remove(_ action: WorkoutLogChange, set: Bool, hasResults: Bool, in session: WorkoutSession) {
        if hasResults { confirm = .delete(action, set: set) } else { change(session, action) }
    }

    private func finish(_ session: WorkoutSession, log: WorkoutLog) {
        typing = false
        if log.exercises.contains(where: { $0.rows.contains { $0.status == .pending } }) { confirm = .early }
        else { end(session.id, early: false) }
    }

    private func end(_ id: UUID, early: Bool) {
        if model.finishSession(id, early: early) { LoggerStore.save(nil) }
    }

    private func perform(_ item: LoggerConfirm, session: WorkoutSession) {
        switch item {
        case .early: end(session.id, early: true)
        case .routine: if model.updateRoutineFromWorkout(session.id) { notice = "Routine saved for future workouts." }
        case .delete(let action, _): change(session, action)
        }
    }

    private func swap(_ id: UUID, for variant: ExerciseVariant, in session: WorkoutSession) -> Bool {
        guard let plan = session.swapping(id, for: variant),
              model.editSessionPlan(session.id, name: session.plan.name, exercises: plan.exercises, groups: session.plan.groups ?? []) else { return false }
        if plan.skipsOld { model.logChange(session.id, .skipExercise(id)) }
        show(plan.added)
        return true
    }

    @ViewBuilder private func present(_ sheet: LoggerSheet, session: WorkoutSession) -> some View {
        Group {
            switch sheet {
            case .add:
                LoggingExercisePicker(model: model) { exercise, measurement, equipment in
                    model.logChange(session.id, .addExercise(exercise, measurement, equipment))
                    guard model.storageError == nil else { return false }
                    show(model.records.activeSession?.workoutLog?.exercises.last?.id)
                    return true
                }
            case .swap(let id):
                LoggingExercisePicker(model: model, title: "Swap \(name(id, in: session))", button: "Swap exercise") { exercise, measurement, equipment in
                    guard measurement.supports(equipment) else {
                        model.storageError = "Choose compatible equipment for this measurement."
                        return false
                    }
                    return swap(id, for: ExerciseVariant(exercise: exercise, equipment: equipment, measurement: measurement), in: session)
                }
            case .plan: RoutineEditor(model: model, unit: unit, original: session.plan, sessionID: session.id)
            case .gear(let entry):
                let row = session.workoutLog.flatMap { LoggerFocus(log: $0, plan: session.plan, place: place?.sessionID == session.id ? place : nil).row }
                let input = row.map { $0.input ?? WorkoutSetInput(unit: unit, prescription: $0.prescription) }
                WorkoutGearSheet(entry: entry, load: input.flatMap { WorkoutSetInput.number($0.amount) }, profile: session.workoutLog?.loadProfiles?[entry.variant.loggingEquipmentKey],
                    gear: LiftingGear.latest(model.records.sessions, unit: input?.unit ?? unit), unit: input?.unit ?? unit) { profile in
                    change(session, .loadProfile(entry.variant.loggingEquipmentKey, profile))
                }
            }
        }
        .font(.body).tint(Palette.accent)
    }
}

enum LoggerSheet: Identifiable {
    case add, plan, swap(UUID), gear(PlannedExercise)

    var id: String {
        switch self {
        case .add: "add"
        case .plan: "plan"
        case .swap(let id): "swap-\(id)"
        case .gear(let entry): "gear-\(entry.id)"
        }
    }
}

private enum LoggerConfirm {
    case early, routine, delete(WorkoutLogChange, set: Bool)

    var title: String {
        switch self {
        case .early: "Save completed results and leave pending sets unfinished?"
        case .routine: "Use this exercise order, set rows and edited targets for future workouts?"
        case .delete(_, let set): set ? "Delete this completed set?" : "Delete this exercise and its completed sets?"
        }
    }

    var button: String {
        switch self {
        case .early: "End early and save"
        case .routine: "Save new routine version"
        case .delete(_, let set): set ? "Delete recorded set" : "Delete recorded exercise"
        }
    }

    var destructive: Bool { if case .routine = self { false } else { true } }
}

/// Remembers the exercise and set on screen. Values, notes and the rest timer are saved with the workout itself.
@MainActor
enum LoggerStore {
    private static let key = "workoutPlace"

    static func load() -> LoggerPlace? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(LoggerPlace.self, from: $0) } }

    static func save(_ place: LoggerPlace?) {
        if let place, let data = try? JSONEncoder().encode(place) { UserDefaults.standard.set(data, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }
}

#if DEBUG
/// Runs a few logger steps from launch arguments for screenshots, for example: -logSteps "done,done,ex:2,set:3,amount:185,rir:2"
@MainActor
enum LoggerScript {
    static func run(model: TrainingModel, unit: WeightUnit, router: AppRouter, show: (UUID?, UUID?) -> Void, open: (String) -> Void) {
        guard let text = UserDefaults.standard.string(forKey: "logSteps"), let id = model.records.activeSession?.id else { return }
        model.prepareWorkoutLog(id)
        router.workoutOpen = true
        for step in text.split(separator: ",") {
            guard let session = model.records.activeSession, let log = session.workoutLog else { return }
            let part = step.split(separator: ":", maxSplits: 1).map(String.init), value = part.count > 1 ? part[1] : ""
            let focus = LoggerFocus(log: log, plan: session.plan, place: LoggerStore.load())
            guard let exercise = focus.exercise, let row = focus.row else { return }
            func edit(_ update: (inout WorkoutSetInput) -> Void) {
                var input = row.input ?? WorkoutSetInput(unit: unit, prescription: row.prescription)
                update(&input)
                model.logChange(id, .editSet(exercise.id, row.id, input))
            }
            switch part[0] {
            case "done": model.logChange(id, .complete(exercise.id, row.id, unit)); show(exercise.rows.last?.id == row.id ? nil : exercise.id, nil)
            case "ex": if let index = Int(value), focus.open.indices.contains(index - 1) { show(focus.open[index - 1].id, nil) }
            case "set": if let index = Int(value), exercise.rows.indices.contains(index - 1) { show(exercise.id, exercise.rows[index - 1].id) }
            case "amount": edit { $0.amount = value }
            case "reps": edit { $0.reps = value }
            case "rir": edit { $0.rir = value }
            case "sides": edit { $0.separateSides = true; $0.rightReps = $0.reps }
            case "note": model.logChange(id, .exerciseNotes(exercise.id, value))
            case "skip": model.logChange(id, .setSkipped(exercise.id, row.id, true)); show(exercise.id, nil)
            case "busy": model.logChange(id, .queue(exercise.id, true)); show(nil, nil)
            case "extend": model.logChange(id, .extendRest)
            case "pause": model.logChange(id, .pause)
            case "undo": model.logChange(id, .undoLast)
            case "sheet", "expand": open(value)
            case "finish": _ = model.finishSession(id, early: true)
            default: break
            }
        }
    }
}

extension LoggerSheet {
    init?(debug: String, session: WorkoutSession?) {
        guard let session, let entry = session.plan.exercises.first else { return nil }
        switch debug {
        case "add": self = .add
        case "plan": self = .plan
        case "swap": self = .swap(entry.id)
        case "gear": self = .gear(entry)
        default: return nil
        }
    }
}
#endif
