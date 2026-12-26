import AVKit
import SwiftUI
import UIKit

struct ExerciseLibraryScreen: View {
    let model: TrainingModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ExerciseLibraryQuery()
    @State private var creating = false
    @State private var path: [UUID] = []

    init(model: TrainingModel, initialMuscle: MuscleGroup? = nil) {
        self.model = model
        _query = State(initialValue: ExerciseLibraryQuery(muscle: initialMuscle))
        #if DEBUG
        // -libraryExercise "Barbell Back Squat" or -libraryMuscle chest, for screenshots.
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "libraryExercise"), let match = model.library.first(where: { $0.name == name }) { _path = State(initialValue: [match.id]) }
        if let muscle = defaults.string(forKey: "libraryMuscle").flatMap(MuscleGroup.init) { _query = State(initialValue: ExerciseLibraryQuery(muscle: muscle)) }
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            RoutinePage(title: "Exercise library") {
                RoutineLibraryFilters(query: $query)
                results
            }
            .navigationDestination(for: UUID.self) { ExerciseDetails(model: model, id: $0) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = true } label: { Label("Add custom exercise", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $creating) { ExerciseEditor(model: model) }
        }
    }

    @ViewBuilder private var results: some View {
        let found = query.results(catalog: model.catalog, custom: model.records.exercises, preferences: model.records.exercisePreferences ?? [:])
        if found.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardHeading(title: emptyTitle)
                if searching { Hint("Try a different name or change your filters.") }
                else if model.library.isEmpty || query.collection == .custom { Button("Add custom exercise") { creating = true }.buttonStyle(SecondaryButton()) }
            }
            .panel()
        }
        else { Text("\(found.count) \(found.count == 1 ? "exercise" : "exercises")").font(.footnote).foregroundStyle(Palette.muted).contentTransition(.numericText()) }
        LazyVStack(spacing: 8) {
            ForEach(found) { exercise in
                NavigationLink(value: exercise.id) { RoutineExerciseRow(exercise: exercise, preference: model.exercisePreference(exercise.id)) }.buttonStyle(.plain)
            }
        }
    }

    private var searching: Bool {
        !query.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || query.muscle != nil || query.equipment != nil || query.pattern != nil
    }

    private var emptyTitle: String {
        if model.library.isEmpty { return "Your exercise library is empty" }
        if searching { return "No matching exercises" }
        switch query.collection {
        case .custom: return "No custom exercises yet"
        case .favorites: return "No favorites yet"
        case .excluded: return "No excluded exercises"
        case .all: return "No matching exercises"
        }
    }
}

/// Search, collections, and a body to tap for muscles.
private struct RoutineLibraryFilters: View {
    @Binding var query: ExerciseLibraryQuery

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoutineField(label: "Search by name", text: $query.name, prompt: "Bench press")
            SelectionControl(label: "Collection", selection: $query.collection, options: ExerciseCollection.allCases, title: \.rawValue)
            // Typing needs the room for results above the keyboard.
            if query.name.isEmpty {
                HStack(alignment: .center, spacing: 14) {
                    HStack(spacing: 6) {
                        ForEach(BodySide.allCases) { side in
                            MuscleFigure(side: side, selection: query.muscle, select: { query.muscle = query.muscle == $0 ? nil : $0 }) { $0 == query.muscle ? Palette.mark : nil }
                        }
                    }
                    .frame(height: 150).fixedSize().accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 10) {
                        RoutineChoice(label: "Muscle group", selection: $query.muscle, options: [(nil, "All muscles")] + MuscleGroup.allCases.map { (Optional($0), $0.label) })
                        if query.muscle != nil { Button("Show all") { query.muscle = nil }.buttonStyle(SecondaryButton()).accessibilityLabel("Show all muscles") }
                    }
                }
                RoutineColumns {
                    RoutineChoice(label: "Equipment", selection: $query.equipment, options: [(nil, "All equipment")] + LibraryEquipment.choices.map { (Optional($0), $0.label) })
                    RoutineChoice(label: "Movement pattern", selection: $query.pattern, options: [(nil, "All patterns")] + MovementPattern.allCases.map { (Optional($0), $0.label) })
                }
            }
        }
        .panel()
    }
}

struct RoutineExerciseRow: View {
    let exercise: Exercise
    let preference: ExercisePreference
    var symbol = "chevron.right"
    /// Muscles shared with the exercise being replaced.
    var shared: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            MiniMuscleMap(involvement: MuscleInvolvement([exercise.profile].compactMap { $0 }), height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                if let facts = exercise.libraryFacts { Text(facts).font(.caption).foregroundStyle(Palette.muted) }
                if let shared { Text(shared).font(.caption).foregroundStyle(Palette.purple) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Group {
                if preference.favorite { Image(systemName: "star.fill").accessibilityLabel("Favorite") }
                if preference.excluded { Image(systemName: "eye.slash").accessibilityLabel("Excluded") }
                Image(systemName: symbol).accessibilityHidden(true)
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.purple)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 60).surface().contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private extension Exercise {
    var libraryFacts: String? {
        profile.map { [LibraryEquipment($0.equipmentKind).label, $0.pattern.label, $0.variation].filter { !$0.isEmpty }.joined(separator: " · ") }
    }
}

private struct ExerciseDetails: View {
    let model: TrainingModel
    let id: UUID
    @AppStorage("weightUnit") private var unit: WeightUnit = .standard
    @State private var editing = false
    @State private var duplicating = false
    @State private var problem: String?

    var body: some View {
        if let exercise = model.library.first(where: { $0.id == id }) {
            let profile = exercise.profile ?? ExerciseProfile()
            RoutinePage(title: exercise.name) {
                PageHeading(title: exercise.name, subtitle: exercise.libraryFacts)
                face(profile)
                actions(exercise)
                NavigationLink("Browse substitutions") { SubstitutionScreen(model: model, source: exercise) }.buttonStyle(PrimaryButton(fullWidth: true))
                RoutineProblem(text: problem)
                facts("Setup and technique", [("Setup", profile.setup.isEmpty ? "No setup instructions yet" : profile.setup),
                                              ("Technique cues", profile.cues.isEmpty ? "No technique cues yet" : profile.cues)])
                facts("Muscles", [("Primary", muscleList(profile.primary)), ("Secondary", muscleList(profile.secondary))])
                if !profile.machineSetup.fields.isEmpty { facts("Equipment setup", profile.machineSetup.fields) }
                VStack(alignment: .leading, spacing: 10) {
                    CardHeading(title: "Demonstration")
                    ExerciseMedia(demonstration: profile.demonstration)
                }
                .panel()
            }
            .sheet(isPresented: $editing) { ExerciseEditor(model: model, source: exercise, editing: true) }
            .sheet(isPresented: $duplicating) { ExerciseEditor(model: model, source: exercise) }
        }
    }

    private func face(_ profile: ExerciseProfile) -> some View {
        VStack(spacing: 16) {
            MiniMuscleMap(involvement: MuscleInvolvement([profile]), height: 200)
            if let lift = model.summary().lifts.first(where: { $0.id == id }), let first = lift.points.first, let last = lift.points.last {
                LinePlot(title: "Your estimated 1RM", points: lift.points.map { point in
                    PlotPoint(date: point.date, value: point.value / unit.kilogramsPerUnit, tip: "\(point.date.short): \(unit.load(point.value))")
                }, readout: unit.load(last.value) + (lift.points.count > 1 ? " (\(last.value < first.value ? "−" : "+")\(unit.load(abs(last.value - first.value))))" : ""))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    CardHeading(title: "Your progress")
                    Hint("Log this lift with free weights for 1–10 reps to see a trend.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity).panel()
    }

    private func actions(_ exercise: Exercise) -> some View {
        let preference = model.exercisePreference(id)
        return FlowLayout {
            RoutineChip(label: preference.favorite ? "★ Favorite" : "☆ Favorite", on: preference.favorite) { change { $0.favorite.toggle() } }.accessibilityLabel("Favorite")
            RoutineChip(label: "Exclude from browsing", on: preference.excluded) { change { $0.excluded.toggle() } }
            if model.records.exercises.contains(where: { $0.id == id }) { Button("Edit custom exercise") { editing = true }.buttonStyle(SecondaryButton()) }
            Button("Create a variation") { duplicating = true }.buttonStyle(SecondaryButton())
        }
    }

    private func change(_ edit: (inout ExercisePreference) -> Void) {
        var preference = model.exercisePreference(id)
        edit(&preference)
        problem = model.routineProblem(unless: model.saveExercisePreference(preference, id: id))
    }

    private func facts(_ title: String, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(title: title)
            ForEach(rows.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 2) {
                    Text(rows[index].0).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
                    Text(rows[index].1).font(.subheadline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .panel()
    }

    private func muscleList(_ groups: [MuscleGroup]) -> String {
        groups.isEmpty ? "None listed" : groups.map(\.label).joined(separator: ", ")
    }
}

private struct ExerciseMedia: View {
    let demonstration: ExerciseDemonstration?

    var body: some View {
        if let demonstration, demonstration.isBundleResource,
           let file = Bundle.main.url(forResource: demonstration.resource, withExtension: nil) {
            switch demonstration.kind {
            case .image:
                if let image = UIImage(contentsOfFile: file.path) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        .accessibilityLabel("Exercise demonstration image")
                } else {
                    placeholder
                }
            case .video: DemonstrationVideo(file: file)
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Label("No demonstration media available", systemImage: "play.rectangle").foregroundStyle(Palette.muted)
    }
}

private struct DemonstrationVideo: View {
    @State private var player: AVPlayer

    init(file: URL) { _player = State(initialValue: AVPlayer(url: file)) }

    var body: some View {
        VideoPlayer(player: player).frame(height: 210).onDisappear { player.pause() }
    }
}

private struct ExerciseEditor: View {
    let model: TrainingModel
    let editing: Bool
    let identityLocked: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var exercise: Exercise
    @State private var profile: ExerciseProfile
    @State private var problem: String?

    init(model: TrainingModel, source: Exercise? = nil, editing: Bool = false) {
        self.model = model
        self.editing = editing
        identityLocked = editing && source?.profile != nil
        _exercise = State(initialValue: editing ? source ?? Exercise(name: "")
                          : Exercise(name: source.map { "\($0.name) variation" } ?? ""))
        _profile = State(initialValue: source?.profile ?? ExerciseProfile())
    }

    var body: some View {
        NavigationStack {
            RoutinePage(title: editing ? "Edit exercise" : "New custom exercise") {
                VStack(alignment: .leading, spacing: 12) {
                    RoutineField(label: "Name", text: $exercise.name)
                    RoutineColumns {
                        RoutineChoice(label: "Equipment", selection: $profile.equipmentKind, options: LibraryEquipment.choices.map { ($0.kind, $0.label) })
                            .disabled(identityLocked).opacity(identityLocked ? 0.5 : 1)
                        RoutineChoice(label: "Movement pattern", selection: $profile.pattern, options: MovementPattern.allCases.map { ($0, $0.label) })
                    }
                    RoutineField(label: "Variation or machine name", text: $profile.variation).disabled(identityLocked).opacity(identityLocked ? 0.5 : 1)
                }
                .panel()
                muscles
                VStack(alignment: .leading, spacing: 12) {
                    RoutineField(label: "Setup instructions", text: $profile.setup, multiline: true)
                    RoutineField(label: "Technique cues", text: $profile.cues, multiline: true)
                }
                .panel()
                VStack(alignment: .leading, spacing: 12) {
                    CardHeading(title: "Machine or equipment setup")
                    RoutineColumns {
                        RoutineField(label: "Seat position", text: $profile.machineSetup.seat)
                        RoutineField(label: "Attachment", text: $profile.machineSetup.attachment)
                        RoutineField(label: "Incline", text: $profile.machineSetup.incline)
                        RoutineField(label: "Handle", text: $profile.machineSetup.handle)
                    }
                }
                .panel()
                RoutineProblem(text: problem)
                Button("Save exercise", action: save).buttonStyle(PrimaryButton(fullWidth: true))
                    .disabled(exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .interactiveDismissDisabled()
    }

    private var muscles: some View {
        VStack(alignment: .leading, spacing: 12) {
            MiniMuscleMap(involvement: MuscleInvolvement([profile]), height: 150).frame(maxWidth: .infinity)
            DisclosureGroup("Primary muscles · \(profile.primary.count)") { options(primary: true) }
            DisclosureGroup("Secondary muscles · \(profile.secondary.count)") { options(primary: false) }
        }
        .panel()
    }

    private func options(primary: Bool) -> some View {
        FlowLayout {
            ForEach(MuscleGroup.allCases) { muscle in
                let on = (primary ? profile.primary : profile.secondary).contains(muscle)
                RoutineChip(label: muscle.label, on: on, tint: primary ? Palette.action : Color(hex: 0xB04A62)) {
                    profile.primary.removeAll { $0 == muscle }
                    profile.secondary.removeAll { $0 == muscle }
                    if !on { if primary { profile.primary.append(muscle) } else { profile.secondary.append(muscle) } }
                }
            }
        }
    }

    private func save() {
        exercise.name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        exercise.profile = profile
        problem = model.routineProblem(unless: model.saveExercise(exercise, editing: editing))
        if problem == nil { dismiss() }
    }
}

private struct SubstitutionScreen: View {
    let model: TrainingModel
    let source: Exercise
    @State private var available: Set<LibraryEquipment> = []

    var body: some View {
        RoutinePage(title: "Substitutions") {
            PageHeading(title: "Substitutions", subtitle: source.name)
            VStack(alignment: .leading, spacing: 10) {
                CardHeading(title: "Available equipment")
                FlowLayout {
                    ForEach(LibraryEquipment.choices) { equipment in
                        let on = available.contains(equipment)
                        RoutineChip(label: equipment.label, on: on) { if on { available.remove(equipment) } else { available.insert(equipment) } }
                    }
                }
            }
            .panel()
            let candidates = ExerciseLibraryQuery.substitutions(for: source, in: model.library, available: available,
                                                                 preferences: model.records.exercisePreferences ?? [:])
            if candidates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    CardHeading(title: available.isEmpty ? "Select available equipment" : "No matching substitutions")
                    if !available.isEmpty { Hint("Try another equipment option.") }
                }
                .panel()
            }
            LazyVStack(spacing: 8) {
                ForEach(candidates) { exercise in
                    NavigationLink { ExerciseDetails(model: model, id: exercise.id) } label: {
                        RoutineExerciseRow(exercise: exercise, preference: model.exercisePreference(exercise.id), shared: overlap(exercise))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func overlap(_ exercise: Exercise) -> String? {
        guard let original = source.profile, let candidate = exercise.profile else { return nil }
        return MuscleGroup.allCases.filter { original.muscles.contains($0) && candidate.muscles.contains($0) }.map(\.label).joined(separator: " · ")
    }
}
