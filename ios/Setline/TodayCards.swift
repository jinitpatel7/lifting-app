import SwiftUI

/// Today at a glance: what is still to do, what is done, and a way into each.
struct TodayStrip: View {
    let model: TrainingModel
    let plan: TodayPlan
    let today: WorkoutDate
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let layout = typeSize >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))
        VStack(alignment: .leading, spacing: 8) {
            progress
            layout {
                item("Workout", workoutIcon, .workout, workoutNote, action: openWorkout)
                item("Weight", "scalemass.fill", .bodyweight, spoken: "Bodyweight") { router.sheet = .bodyweight(today) }
                item("Check-in", "heart.text.square.fill", .checkIn) { router.sheet = .readiness(today) }
            }
        }
        .panel(10)
        .animation(calm ? nil : .easeOut(duration: 0.3), value: plan.done)
    }

    private var progress: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(0..<plan.total, id: \.self) { Rectangle().fill($0 < plan.done ? Palette.good : Palette.strong).frame(height: 5) }
            }
            Text(plan.due == 0 ? "All done" : "\(plan.done) of \(plan.total)").font(.footnote.weight(.semibold)).monospacedDigit()
                .foregroundStyle(plan.due == 0 ? Palette.good : Palette.text).contentTransition(.numericText())
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(plan.due == 0 ? "All done today" : "\(plan.done) of \(plan.total) done today")
    }

    /// To do is an open purple ring, done a filled green disc with a check, and not needed a bare gray icon.
    private func item(_ title: String, _ icon: String, _ item: TodayPlan.Item, _ note: String? = nil, spoken: String? = nil,
                      action: @escaping () -> Void) -> some View {
        let status = plan.status(item), note = note ?? (status == .done ? "Done" : "To do")
        return Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: status == .done ? "checkmark" : icon).font(.system(size: 13, weight: .bold))
                    .foregroundStyle(status == .done ? Palette.surface : status == .due ? Palette.purple : Palette.muted)
                    .frame(width: 30, height: 30)
                    .background {
                        switch status {
                        case .done: Circle().fill(Palette.good)
                        case .due: Circle().fill(Palette.lavender).overlay { Circle().strokeBorder(Palette.accent, lineWidth: 2) }
                        case .none: Circle().fill(Palette.soft)
                        }
                    }
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.footnote.weight(.semibold)).foregroundStyle(status == .due ? Palette.ink : Palette.muted)
                    Text(note).font(.caption2.weight(status == .due ? .semibold : .regular))
                        .foregroundStyle(status == .done ? Palette.good : status == .due ? Palette.purple : Palette.muted)
                }
                .lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spoken ?? title), \(note.lowercased())")
    }

    private var workoutIcon: String { plan.workout == .rest ? "moon.fill" : plan.workout == .skipped ? "forward.end.fill" : "dumbbell.fill" }

    private var workoutNote: String {
        switch plan.workout {
        case .inProgress: "In progress"
        case .due: "To do"
        case .finished: "Done"
        case .skipped: "Skipped"
        case .rest: "Rest day"
        case .unplanned, .noRoutines: "No plan"
        }
    }

    private func openWorkout() {
        switch plan.workout {
        case .inProgress: router.workoutOpen = true
        case .due: if let slot = plan.slot { router.start(model, slot: slot) }
        case .finished: router.showSession(on: today)
        case .noRoutines: router.sheet = .starterPlans
        case .skipped, .rest, .unplanned: router.showRoutines(.schedule)
        }
    }
}

/// Today's workout. Due or underway it is the loudest thing on the page; otherwise it stays quiet.
struct TodayWorkoutCard: View {
    let model: TrainingModel
    let plan: TodayPlan
    let today: WorkoutDate
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var listed = false

    var body: some View {
        let loud = plan.status(.workout) == .due
        VStack(alignment: .leading, spacing: 12) {
            switch plan.workout {
            case .inProgress: if let session = plan.session { live(session) }
            case .due: if let slot = plan.slot, let version = plan.version { due(slot, version) }
            case .finished: finished
            case .skipped:
                state("Skipped", icon: "forward.end.fill")
                if let version = plan.version { title(version.name) }
                startEmpty
            case .rest, .unplanned:
                state(plan.workout == .rest ? "Rest day" : "Nothing planned", icon: plan.workout == .rest ? "moon.fill" : "calendar")
                pair { Button("Choose a routine") { router.showRoutines(.routines) }.buttonStyle(SecondaryButton(fullWidth: true)) }
            case .noRoutines:
                title("Pick a starting point")
                RoutineStartingPoints()
                startEmpty
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(loud ? 16 : 14)
        .background {
            if loud { LinearGradient(colors: [Palette.lavender, Palette.lavender.opacity(0)], startPoint: .topTrailing, endPoint: .bottomLeading) }
        }
        .surface()
        .overlay { if loud { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.mark, lineWidth: 1.5).allowsHitTesting(false) } }
    }

    // MARK: Due

    @ViewBuilder private func due(_ slot: ScheduleOccurrence, _ version: RoutineVersion) -> some View {
        hero(version) {
            state("Today’s workout", icon: "calendar")
            title(version.name)
            Button { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { listed.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(facts(version)).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(listed ? 180 : 0)).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(listed ? "Hides the lifts" : "Shows the lifts")
        }
        if listed { TodayLiftList(plan: version) }
        Button { router.start(model, slot: slot) } label: { Label("Start workout", systemImage: "play.fill") }.buttonStyle(TodayHeroButton())
        if plan.more > 0 {
            Button("\(plan.more) more today") { router.showRoutines(.schedule) }
                .font(.footnote.weight(.medium)).foregroundStyle(Palette.purple).frame(minHeight: 44).buttonStyle(.plain)
        }
    }

    private func facts(_ version: RoutineVersion) -> String {
        let lifts = version.exercises.count, sets = WorkoutAnalytics.plannedCounts(version).working
        return ["\(lifts) \(lifts == 1 ? "lift" : "lifts")", "\(sets) \(sets == 1 ? "set" : "sets")",
                model.records.typicalMinutes(routineID: version.routineID).map { "~\($0) min" }].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: In progress

    @ViewBuilder private func live(_ session: WorkoutSession) -> some View {
        let rows = session.workoutLog?.exercises.flatMap(\.rows) ?? []
        let done = rows.filter { $0.status == .completed }.count, paused = session.workoutLog?.clock?.pausedAt != nil
        hero(session.plan) {
            state(paused ? "Paused" : "In progress", icon: paused ? "pause.fill" : "circle.fill")
            title(session.plan.name)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HeroNumber(value: workoutClockText(Int(session.workoutTimes(at: context.date, clock: session.workoutLog?.clock).active)))
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Workout time")
        }
        HStack(spacing: 10) {
            GoalTrack(fraction: rows.isEmpty ? 0 : Double(done) / Double(rows.count))
            Text("\(done) of \(rows.count) sets").font(.footnote.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
        }
        Button { router.workoutOpen = true } label: { Label("Resume workout", systemImage: "play.fill") }.buttonStyle(TodayHeroButton())
    }

    /// The text beside a small figure of the muscles it trains.
    private func hero(_ version: RoutineVersion, @ViewBuilder text: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 4, content: text).frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize, !version.exercises.isEmpty {
                let muscles = model.involvement([version])
                HStack(spacing: 2) {
                    ForEach(BodySide.allCases) { side in
                        MuscleFigure(side: side) { muscles.primary.contains($0) ? Palette.mark : muscles.secondary.contains($0) ? Palette.markSoft : nil }
                    }
                }
                .frame(height: 112).fixedSize().accessibilityHidden(true)
            }
        }
    }

    // MARK: Quiet

    @ViewBuilder private var finished: some View {
        state("Finished", icon: "checkmark.circle.fill", tint: Palette.good)
        if let session = plan.finished {
            let metrics = WorkoutHistory.metrics(session)
            title(session.plan.name)
            Text(["\(metrics.sets) \(metrics.sets == 1 ? "set" : "sets")", metrics.duration.map { "\(max(1, Int(($0 / 60).rounded()))) min" },
                  metrics.volume.map { "\(unit.total($0)) \(unit.rawValue)" }].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).monospacedDigit()
            pair { Button("View workout") { router.showSession(on: today) }.buttonStyle(SecondaryButton(fullWidth: true)) }
        } else { startEmpty }
    }

    /// Two quiet buttons side by side, or stacked when the words need the room.
    private func pair(@ViewBuilder first: () -> some View) -> some View {
        let first = first()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { first.lineLimit(1); startEmpty.lineLimit(1) }
            VStack(spacing: 8) { first; startEmpty }
        }
    }

    private var startEmpty: some View {
        Button("Start empty") { router.startEmpty(model) }.buttonStyle(SecondaryButton(fullWidth: true)).accessibilityLabel("Start empty workout")
    }

    private func state(_ text: String, icon: String, tint: Color = Palette.purple) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(tint)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.title.weight(.semibold)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

/// The one big button on Today.
private struct TodayHeroButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.title3.weight(.bold)).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 60)
            .background(Palette.action.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: panelRadius))
            .shadow(color: Palette.action.opacity(0.45), radius: 12, y: 4)
            .contentShape(Rectangle())
    }
}

/// Lifts with one tick per working set.
private struct TodayLiftList: View {
    let plan: RoutineVersion
    private let limit = 6

    var body: some View {
        VStack(spacing: 0) {
            ForEach(plan.exercises.prefix(limit)) { row in
                line(row).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
                    .accessibilityElement(children: .combine)
            }
            if plan.exercises.count > limit {
                Hint("\(plan.exercises.count - limit) more").padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
            }
        }
    }

    private func line(_ row: PlannedExercise) -> some View {
        let name = Text(row.variant.exercise.name).font(.subheadline).foregroundStyle(Palette.text)
        let sets = row.workingSets.reduce(0) { $0 + $1.sets }
        let reps = row.amountLabel ?? ""
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                name.lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                ticks(sets)
                Text(reps).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1).fixedSize().frame(minWidth: 68, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 5) {
                name.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) { ticks(sets); Text(reps).font(.footnote).foregroundStyle(Palette.muted) }
            }
        }
    }

    private func ticks(_ sets: Int) -> some View {
        Entrance(duration: 0.5) { progress in
            HStack(spacing: 3) { ForEach(0..<min(sets, 10), id: \.self) { _ in Rectangle().fill(Palette.mark).frame(width: 5, height: 15) } }
                .scaleEffect(x: progress, anchor: .leading).opacity(progress)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(sets == 1 ? "1 set" : "\(sets) sets")
    }
}

/// The heading of a finished entry, with a way to change it.
private struct TodayDoneHeading: View {
    let title: String
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.good).accessibilityLabel("Done")
            CardHeading(title: title)
            Spacer(minLength: 0)
            Button("Edit", action: edit).buttonStyle(SecondaryButton()).accessibilityLabel("Edit \(title.lowercased())")
        }
    }
}

/// Type a weight, or nudge the last one, and log it. Afterwards, the reading.
struct TodayBodyweightCard: View {
    let model: TrainingModel
    let today: WorkoutDate
    let unit: WeightUnit
    @Binding var typing: Bool
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var entry = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The field stays until typing ends, even if a reading arrives from elsewhere.
            if let weight = model.bodyweight(on: today), !focused {
                TodayDoneHeading(title: "Bodyweight") { router.sheet = .bodyweight(today) }
                HStack {
                    HeroNumber(value: unit.display(weight, fractionDigits: 0...1), unit: unit.rawValue)
                    Spacer(minLength: 8)
                    Sparkline(values: recent.suffix(14).map(\.mass.kilograms), label: "Recent bodyweight")
                }
            } else { form }
        }
        .panel()
        .onChange(of: focused) { typing = focused }
        .onDisappear { typing = false }
        .onChange(of: today) { entry = "" }
        .onChange(of: unit) { entry = "" }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: "Bodyweight").frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) {
                    // The number pad has no key that closes it.
                    if focused {
                        Button { focused = false } label: {
                            Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.muted)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Close keyboard")
                    }
                }
            let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            row {
                HStack(spacing: 0) {
                    nudge("minus", -1)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        TextField("", text: $entry, prompt: Text(last.map(shown) ?? "0").foregroundStyle(Palette.muted))
                            .font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center).keyboardType(.decimalPad).focused($focused).frame(minHeight: 48)
                            .accessibilityLabel("Bodyweight in \(unit.name.lowercased())")
                        Text(unit.rawValue).font(.footnote).foregroundStyle(Palette.muted).accessibilityHidden(true)
                    }
                    nudge("plus", 1)
                }
                .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(focused ? Palette.accent : Palette.border).allowsHitTesting(false) }
                Button("Log", action: save).buttonStyle(PrimaryButton(fullWidth: typeSize.isAccessibilitySize)).disabled(kilograms == nil)
                    .accessibilityLabel("Log weight")
            }
        }
    }

    private func nudge(_ icon: String, _ direction: Double) -> some View {
        Button {
            guard let start = kilograms ?? last else { return }
            // Steps land on the tenths shown, so what is logged is what was read.
            let value = (start / unit.kilogramsPerUnit * 10).rounded() / 10 + direction * (unit == .kg ? 0.1 : 0.2)
            if value > 0 { entry = value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }
        } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.purple)
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(kilograms == nil && last == nil)
        .accessibilityLabel(direction < 0 ? "Lower" : "Higher")
    }

    private var recent: [BodyweightEntry] { model.records.bodyweightEntries.filter { $0.localDate <= today }.sorted { $0.localDate < $1.localDate } }
    private var last: Double? { recent.last?.mass.kilograms }
    /// What Log would save: the typed weight. The gray one is only a starting point.
    private var kilograms: Double? { unit.kilograms(for: entry) }
    private func shown(_ kilograms: Double) -> String { unit.display(kilograms, fractionDigits: 0...1) }

    private func save() {
        guard let kilograms, model.recordBodyweight(kilograms, on: today) else { return }
        Haptics.play(.success)
        focused = false
        entry = ""
    }
}

/// Four ratings, one tap each. The last one saves the check-in.
struct TodayCheckInCard: View {
    let model: TrainingModel
    let today: WorkoutDate
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ratings = [0, 0, 0, 0]
    private static let names = ["Soreness", "Sleep quality", "Energy", "Motivation"]

    var body: some View {
        let entry = model.records.readiness.last { $0.localDate == today }
        VStack(alignment: .leading, spacing: entry == nil ? 4 : 8) {
            if let entry {
                TodayDoneHeading(title: "Check-in") { router.sheet = .readiness(today) }
                let values = [entry.soreness, entry.sleepQuality, entry.energy, entry.motivation]
                ForEach(0..<4, id: \.self) { index in if let value = values[index] { level(Self.names[index], value) } }
            } else {
                CardHeading(title: "Check-in")
                ForEach(0..<4, id: \.self, content: scale)
            }
        }
        .panel()
        .onChange(of: today) { ratings = [0, 0, 0, 0] }
        .onChange(of: entry?.id) { ratings = [0, 0, 0, 0] }
    }

    private func scale(_ index: Int) -> some View {
        let name = Self.names[index]
        let row = typeSize >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        return row {
            Text(name).font(.subheadline).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { step in
                    Button { rate(index, step) } label: {
                        Rectangle().fill(step <= ratings[index] ? Palette.mark : Palette.strong).frame(height: 22).padding(.horizontal, 1.5)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(name), \(step) of 5")
                    .accessibilityAddTraits(step == ratings[index] ? .isSelected : [])
                }
            }
        }
    }

    private func rate(_ index: Int, _ step: Int) {
        ratings[index] = step
        guard !ratings.contains(0) else { return Haptics.play(.select) }
        let rated = ratings
        if model.updateUserData({ try $0.saveReadiness(on: today, soreness: rated[0], sleep: rated[1], energy: rated[2], motivation: rated[3]) }) { Haptics.play(.success) }
    }

    private func level(_ name: String, _ value: Int) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.footnote).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            HStack(spacing: 2) { ForEach(1...5, id: \.self) { Rectangle().fill($0 <= value ? Palette.mark : Palette.strong).frame(width: 18, height: 8) } }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(name), \(value) of 5")
    }
}

/// Workouts this week against the goal, at the foot of Today.
struct TodayWeekCard: View {
    let streak: TrainingStreak

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeading(title: "This week")
            HeroNumber(value: "\(streak.thisWeek)", unit: streak.goal > 0 ? "of \(streak.goal) workouts" : "workouts")
            GoalPips(done: streak.thisWeek, total: streak.goal)
        }
        .panel()
    }
}
