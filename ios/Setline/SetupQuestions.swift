import SwiftUI

extension SetupStep {
    var question: String {
        switch self {
        case .units: "Pounds or kilos?"
        case .name: "What’s your first name?"
        case .sex: "What’s your sex?"
        case .birthDate: "When were you born?"
        case .height: "How tall are you?"
        case .weight: "What do you weigh today?"
        case .bodyFat: "Body fat, if you know it"
        case .experience: "How long have you lifted?"
        case .focus: "What’s your main goal?"
        case .targetWeight: "Target weight"
        case .weekly: "Workouts per week"
        case .lift: "A lift to aim for"
        case .plan: "Start with a plan?"
        case .summary: "You’re set"
        }
    }
}

/// The controls for one question. Used by setup and by editing in Settings.
struct SetupQuestion: View {
    let step: SetupStep
    @Binding var draft: SetupDraft
    let model: TrainingModel
    @Binding var unit: WeightUnit
    /// Larger pictures on tall phones.
    var roomy = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch step {
        case .units: units
        case .name: SetupNameField(name: $draft.name)
        case .sex: sex
        case .birthDate: SetupBirthDate(day: $draft.birthDate)
        case .height: SetupHeight(height: $draft.height, unit: unit, figure: TrainerProfile(sex: draft.sex, chosenFigure: draft.figure).figure ?? .male, roomy: roomy)
        case .weight: weight($draft.weight, name: "Weight")
        case .bodyFat: SetupBodyFat(percent: $draft.bodyFat, roomy: roomy)
        case .experience: experience
        case .focus: focus
        case .targetWeight: target
        case .weekly: SetupWeekly(count: $draft.weekly)
        case .lift: SetupLift(draft: $draft, model: model, unit: unit, roomy: roomy)
        case .plan: SetupPlan(choice: $draft.plan, model: model)
        case .summary: SetupSummary(records: model.records, unit: unit, roomy: roomy)
        }
    }

    private var pair: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    private var units: some View {
        pair {
            SetupTile(title: "Pounds\nfeet, inches", selected: unit == .lb) { unit = .lb } art: { SetupPlate(text: "45", selected: unit == .lb) }
            SetupTile(title: "Kilograms\ncentimeters", selected: unit == .kg) { unit = .kg } art: { SetupPlate(text: "20", selected: unit == .kg) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sex: some View {
        VStack(spacing: 10) {
            pair {
                SetupTile(title: "Male", selected: draft.sex == .male) { draft.sex = .male } art: { SetupBody(figure: .male, selected: draft.sex == .male, size: roomy ? 200 : 120) }
                SetupTile(title: "Female", selected: draft.sex == .female) { draft.sex = .female } art: { SetupBody(figure: .female, selected: draft.sex == .female, size: roomy ? 200 : 120) }
            }
            .fixedSize(horizontal: false, vertical: true)
            SetupTile(title: "Prefer not to say", selected: draft.sex == .unspecified) { draft.sex = .unspecified } art: { EmptyView() }
                .fixedSize(horizontal: false, vertical: true)
            if draft.sex == .unspecified { map.transition(.opacity) }
        }
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Muscle map").font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
            HStack(spacing: 10) {
                ForEach(BodyFigure.allCases) { figure in
                    SetupTile(title: figure.label, selected: draft.figure == figure, horizontal: true) { draft.figure = figure } art: {
                        SetupBody(figure: figure, selected: draft.figure == figure, size: 64)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Body shown on the muscle map")
    }

    private var experience: some View {
        VStack(spacing: 10) {
            ForEach(Array(TrainerProfile.Experience.allCases.enumerated()), id: \.element) { index, level in
                let selected = draft.experience == level
                SetupTile(title: level.label, selected: selected, horizontal: true) { draft.experience = level } art: {
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(0..<3, id: \.self) { bar in
                            Rectangle().fill(bar > index ? Palette.strong : selected ? Palette.accent : Palette.line).frame(width: 12, height: 18 + CGFloat(bar) * 13)
                        }
                    }
                    .frame(width: 54, height: 60)
                }
            }
        }
    }

    private var focus: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
            ForEach(TrainerProfile.Focus.allCases) { focus in
                SetupTile(title: focus.label, selected: draft.focus == focus) { draft.focus = focus } art: {
                    Image(systemName: focus.icon).font(.system(size: 40, weight: .medium)).foregroundStyle(draft.focus == focus ? Palette.accent : Palette.muted).frame(height: 74)
                }
            }
        }
    }

    private func weight(_ value: Binding<Double>, name: String, mark: Double? = nil, note: String? = nil) -> some View {
        SetupRuler(value: value, range: SetupDraft.weights(unit), step: SetupDraft.weightStep, group: 10, curved: true, mark: mark, name: name,
                   readout: { $0.formatted(.number.precision(.fractionLength(1))) }, suffix: unit.rawValue, note: note, tick: LiftingTools.text,
                   spoken: { "\($0.formatted()) \(unit.name.lowercased())" })
    }

    private var target: some View {
        let current = SetupDraft.latest(model.records).map { $0.mass.value(in: unit) }
        let change = current.map { draft.targetWeight - $0 }
        let note = change.map { abs($0) < 0.25 ? "Same as now" : "\($0 > 0 ? "+" : "−")\(abs($0).formatted(.number.precision(.fractionLength(0...1)))) \(unit.rawValue)" }
        return VStack(spacing: 12) {
            weight($draft.targetWeight, name: "Target weight", mark: current, note: note)
            if current != nil {
                HStack(spacing: 6) { Rectangle().fill(Palette.good).frame(width: 3, height: 14); Text("Now \((current ?? 0).formatted(.number.precision(.fractionLength(0...1)))) \(unit.rawValue)").font(.footnote).foregroundStyle(Palette.muted) }
                    .accessibilityHidden(true)
            }
        }
    }
}

extension TrainerProfile.Focus {
    var icon: String {
        switch self {
        case .muscle: "figure.strengthtraining.traditional"
        case .strength: "dumbbell.fill"
        case .loseFat: "flame"
        case .fitness: "heart"
        }
    }
}

private struct SetupNameField: View {
    @Binding var name: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $name, prompt: Text("First name").foregroundStyle(Palette.line))
            .font(.panel(34, relativeTo: .largeTitle).weight(.semibold)).foregroundStyle(Palette.ink)
            .textContentType(.givenName).textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.done)
            .focused($focused).padding(.vertical, 12).frame(minHeight: 60)
            .overlay(alignment: .bottom) { Rectangle().fill(focused ? Palette.accent : Palette.line).frame(height: 2) }
            .onChange(of: name) { if name.count > TrainerProfile.nameLimit { name = String(name.prefix(TrainerProfile.nameLimit)) } }
            .onAppear { focused = true }
            .accessibilityLabel("First name")
    }
}

private struct SetupBirthDate: View {
    @Binding var day: WorkoutDate

    private enum Column: Character { case year = "y", month = "M", day = "d" }
    /// Day, month and year in the order the person's region writes them.
    private static let columns: [Column] = {
        let format = DateFormatter.dateFormat(fromTemplate: "yMMMd", options: 0, locale: .current) ?? "MMM d, y"
        var seen: [Column] = []
        for letter in format { if let column = Column(rawValue: letter), !seen.contains(column) { seen.append(column) } }
        return seen.count == 3 ? seen : [.month, .day, .year]
    }()

    var body: some View {
        let today = WorkoutDate(Date()), parts = BirthDateParts(day, today: today)
        VStack(spacing: 14) {
            HeroNumber(value: TrainerProfile(birthDate: day).age(on: today).map(String.init) ?? "–", unit: "years old")
            HStack(spacing: 0) {
                ForEach(Self.columns, id: \.self) { column in
                    switch column {
                    case .year: SetupWheel(name: "Year", values: parts.years, value: parts.year, label: { String($0) }) { day = parts.with(year: $0).date }
                    case .month: SetupWheel(name: "Month", values: parts.months, value: parts.month, label: { Calendar.current.shortMonthSymbols[$0 - 1] }) { day = parts.with(month: $0).date }
                    case .day: SetupWheel(name: "Day", values: parts.days, value: parts.day, label: { String($0) }) { day = parts.with(day: $0).date }
                    }
                }
            }
            .background { Rectangle().fill(Palette.lavender).frame(height: SetupWheel.row).overlay(alignment: .leading) { Rectangle().fill(Palette.accent).frame(width: 3) } }
            .clipShape(RoundedRectangle(cornerRadius: panelRadius)).surface()
        }
    }
}

private struct SetupHeight: View {
    @Binding var height: Double
    let unit: WeightUnit
    let figure: BodyFigure
    let roomy: Bool
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(spacing: 14) {
            chart
            SetupRuler(value: $height, range: unit.heightChoices, group: unit == .kg ? 10 : 12, name: "Height",
                       readout: { unit == .kg ? "\(Int($0))" : unit.heightText($0) }, suffix: unit == .kg ? "cm" : "",
                       tick: { unit == .kg ? "\(Int($0))" : "\(Int($0) / 12)′" }, spoken: unit.spokenHeight)
        }
    }

    /// The figure against a wall chart that is 230 cm tall.
    private var chart: some View {
        GeometryReader { geometry in
            let full = geometry.size.height, share = min(1, height * unit.centimetersPerHeightUnit / 230)
            ZStack(alignment: .bottom) {
                Canvas { context, size in
                    for line in 0...11 {
                        let y = size.height * (1 - CGFloat(line) * 20 / 230)
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(path, with: .color(Palette.border), lineWidth: 1)
                    }
                }
                SetupBody(figure: figure, selected: true, size: full * share)
                Rectangle().fill(Palette.accent).frame(height: 2).offset(y: -full * share)
            }
            .animation(calm ? nil : .easeOut(duration: 0.2), value: share)
        }
        .frame(height: roomy ? 330 : 190).accessibilityHidden(true)
    }
}

private struct SetupBodyFat: View {
    @Binding var percent: Double
    let roomy: Bool

    var body: some View {
        VStack(spacing: 18) {
            Entrance { progress in
                ZStack {
                    Circle().stroke(Palette.strong, lineWidth: 18)
                    Circle().trim(from: 0, to: percent / 100 * progress).stroke(Palette.mark, lineWidth: 18).rotationEffect(.degrees(-90))
                }
            }
            .padding(9).frame(width: roomy ? 230 : 150, height: roomy ? 230 : 150).accessibilityHidden(true)
            SetupRuler(value: $percent, range: TrainerProfile.bodyFats, step: 0.5, name: "Body fat",
                       readout: { $0.formatted(.number.precision(.fractionLength(1))) }, suffix: "%", tick: LiftingTools.text, spoken: { "\($0.formatted()) percent" })
        }
    }
}

private struct SetupWeekly: View {
    @Binding var count: Int
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(spacing: 22) {
            Text("\(count)").font(.panel(88, relativeTo: .largeTitle).weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                .contentTransition(.numericText(value: Double(count))).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            HStack(alignment: .bottom, spacing: 5) { ForEach(1...7, id: \.self) { bar($0) } }.frame(height: 170)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Workouts per week").accessibilityValue("\(count)")
        .accessibilityAdjustableAction { count = min(7, max(1, count + ($0 == .increment ? 1 : -1))) }
        .sensoryFeedback(.selection, trigger: count)
    }

    private func bar(_ value: Int) -> some View {
        Button { withAnimation(calm ? nil : .easeOut(duration: 0.25)) { count = value } } label: {
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                Entrance(duration: 0.3 + Double(value) * 0.08) { progress in
                    RoundedRectangle(cornerRadius: panelRadius).fill(value <= count ? Palette.mark : Palette.strong)
                        .frame(height: (36 + CGFloat(value) * 14) * progress)
                }
                Text("\(value)").font(.custom("Chakra Petch", fixedSize: 16)).fontWeight(.semibold).foregroundStyle(value == count ? Palette.ink : Palette.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The closest starter plans, and building from scratch.
private struct SetupPlan: View {
    @Binding var choice: SetupDraft.Plan?
    let model: TrainingModel

    var body: some View {
        VStack(spacing: 10) {
            ForEach(StarterPlan.ranked(for: model.records).prefix(3)) { plan in
                let selected = choice == .starter(plan.id)
                SetupTile(title: plan.name, note: plan.facts, selected: selected, horizontal: true) { choice = .starter(plan.id) } art: {
                    MiniMuscleMap(involvement: plan.involvement(model), height: 74)
                }
            }
            SetupTile(title: "Build my own", note: "From the exercise library", selected: choice == .own, horizontal: true) { choice = .own } art: {
                Image(systemName: "plus").font(.system(size: 26, weight: .medium)).foregroundStyle(choice == .own ? Palette.accent : Palette.muted).frame(width: 80, height: 60)
            }
        }
    }
}

private struct SetupLift: View {
    @Binding var draft: SetupDraft
    let model: TrainingModel
    let unit: WeightUnit
    let roomy: Bool
    private static let names = ["Barbell Back Squat", "Barbell Bench Press", "Conventional Deadlift", "Barbell Overhead Press"]

    var body: some View {
        let known = model.catalog.filter { Self.names.contains($0.name) }
        // A goal for another lift can come from History, and stays selectable here.
        let lifts = Self.names.compactMap { name in known.first { $0.name == name }.map { ($0.id, $0.name) } }
            + (draft.liftID.flatMap { id in known.contains { $0.id == id } ? nil : [(id, draft.liftName ?? "")] } ?? [])
        VStack(spacing: roomy ? 20 : 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(lifts, id: \.0) { id, name in
                    SetupTile(title: name.replacingOccurrences(of: "Barbell ", with: ""), selected: draft.liftID == id) {
                        draft.chooseLift(id, name: name, records: model.records, unit: unit)
                    } art: { EmptyView() }
                }
            }
            if draft.liftID != nil {
                BarbellView(plates: plates, bar: bar, unit: unit).frame(maxWidth: roomy ? 380 : 250)
                SetupRuler(value: $draft.liftTarget, range: SetupDraft.liftWeights(unit), step: SetupDraft.liftStep(unit), name: "One-rep max goal",
                           readout: LiftingTools.text, suffix: unit.rawValue, note: "1RM goal", tick: LiftingTools.text, spoken: { "\($0.formatted()) \(unit.name.lowercased())" })
            }
        }
    }

    private var bar: Double { unit == .lb ? 45 : 20 }

    /// Enough standard plates for one side, only to draw the bar.
    private var plates: [Double] {
        var left = (draft.liftTarget - bar) / 2, result: [Double] = []
        for plate in unit == .lb ? [45, 25, 10, 5, 2.5] : [25, 20, 15, 10, 5, 2.5, 1.25] { while left >= plate, result.count < 9 { result.append(plate); left -= plate } }
        return result
    }
}
