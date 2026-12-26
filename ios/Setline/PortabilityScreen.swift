import SwiftUI
import UniformTypeIdentifiers
import CoreTransferable

struct PortabilityFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .plainText] }
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct ShareableRoutine: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("setline-routine.json")
    }
}

/// A spreadsheet that is only written once the person picks where it goes.
private struct TrainingSpreadsheet: Transferable {
    enum Kind: String { case workouts = "setline-workouts", bodyweight = "setline-bodyweight", detail = "setline-all-sets" }
    let kind: Kind
    let records: TrainingRecords
    let unit: WeightUnit
    let options: ShareOptions
    let warmUps: Bool

    private var data: Data {
        let text = switch kind {
        case .workouts: TrainingCSV.portable(records, unit: unit, options: options, warmUps: warmUps)
        case .bodyweight: TrainingCSV.weighIns(records, unit: unit)
        case .detail: TrainingCSV.workouts(records, options: options)
        }
        return Data(text.utf8)
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { $0.data }.suggestedFileName { "\($0.kind.rawValue).csv" }
    }
}

struct PortabilitySheet: View {
    private enum Review {
        case backup(SetlineBackup), routine(RoutineExchange)
    }
    let model: TrainingModel
    @Binding var appearance: Appearance
    @Binding var opaque: Bool
    @Binding var unit: WeightUnit
    @Environment(\.dismiss) private var dismiss
    @State private var options = BackupOptions()
    @State private var csvOptions = ShareOptions(notes: true, effort: true)
    @State private var csvUnit: WeightUnit = .standard
    @State private var warmUps = false
    @State private var review: Review?
    @State private var importing = false
    @State private var exporting = false
    @State private var output: PortabilityFile?
    @State private var contentType: UTType = .json
    @State private var filename = "setline-backup"
    @State private var status: String?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                if let review { reviewContent(review) }
                else { files }
                if let status { Text(status).font(.subheadline).foregroundStyle(failed ? Palette.red : Palette.muted) }
            }
            .panelForm()
            .navigationTitle("Your data")
            .onAppear { csvUnit = unit }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Label("Close", systemImage: "xmark") } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in safely { try prepareFile(result.get()) } }
            .fileExporter(isPresented: $exporting, document: output, contentType: contentType, defaultFilename: filename) { result in
                output = nil
                if case .failure(let error) = result { message(error.localizedDescription, error: true) }
            }
        }
    }

    private var files: some View {
        Group {
            Section("Use in another app") {
                Picker("Weights in", selection: $csvUnit) { ForEach(WeightUnit.allCases) { Text($0.name).tag($0) } }
                Toggle("Include notes", isOn: $csvOptions.notes)
                Toggle("Include effort", isOn: $csvOptions.effort)
                Toggle("Include warm-up sets", isOn: $warmUps)
                spreadsheet(.workouts, "Export workouts", icon: "dumbbell").disabled(!model.records.sessions.contains { $0.completedAt != nil })
                spreadsheet(.bodyweight, "Export bodyweight", icon: "scalemass").disabled(model.records.bodyweightEntries.isEmpty)
                Text("CSV files for spreadsheets and other training apps.").font(.caption)
            }
            Section("Full backup") {
                DisclosureGroup("What to include") { privacyOptions }
                Button("Export full backup") { safely { export(try backup().data, type: .json, name: "setline-backup") } }
            }
            Section("Every recorded detail") {
                spreadsheet(.detail, "Export all set data", icon: "tablecells")
                Text("Includes skipped sets, each side, and machine settings, in kilograms, seconds and meters.").font(.caption)
            }
            Section("Restore") { Button("Choose backup or routine file") { importing = true } }
        }
    }

    private func spreadsheet(_ kind: TrainingSpreadsheet.Kind, _ title: String, icon: String) -> some View {
        ShareLink(item: TrainingSpreadsheet(kind: kind, records: model.records, unit: csvUnit, options: csvOptions, warmUps: warmUps),
                  preview: SharePreview("\(kind.rawValue).csv", icon: Image(systemName: icon))) { Label(title, systemImage: icon) }
    }

    private var privacyOptions: some View {
        Group {
            Toggle("Include personal notes and setup details", isOn: $options.notes)
            Toggle("Include bodyweight and its target", isOn: $options.bodyweight)
            Toggle("Include profile", isOn: $options.profile)
            Toggle("Include readiness check-ins", isOn: $options.readiness)
            Toggle("Include saved forecasts", isOn: $options.forecasts)
            Toggle("Include device photo references", isOn: $options.photos)
            Text("Photo files are excluded. Device photo references may be unavailable on another iPhone, or when access to the original changes.").font(.caption)
        }
    }

    @ViewBuilder private func reviewContent(_ review: Review) -> some View {
        switch review {
        case .backup(let backup):
            Section("Review backup restore") {
                Text(counts(backup))
                Text("Created \(backup.createdAt)").font(.caption)
                Text("Restore replaces your local records and settings, including \(model.records.sessions.count) workouts currently on this iPhone.")
                if model.records.activeSession != nil { Text("An active local workout will be replaced.").bold() }
                if !backup.payload.records.photos.isEmpty { Text("Photo references may require relinking on another device.").font(.caption) }
                Button("Replace local data", role: .destructive) { restore(backup) }
            }
        case .routine(let file):
            Section("Review routine import") {
                Text(file.name).font(.headline)
                ForEach(file.exercises, id: \.id) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.exercise.name).font(.subheadline.weight(.medium))
                        if !row.equipmentLabel.isEmpty { Text(row.equipmentLabel).font(.caption) }
                        ForEach(row.warm, id: \.id) { block in Text("Warm-up · " + prescription(block)).font(.caption) }
                        ForEach(row.work, id: \.id) { block in Text("Working · " + prescription(block)).font(.caption) }
                    }
                }
                ForEach(file.groups, id: \.id) { group in Text("\(group.kind.rawValue) · \(group.rounds) rounds").font(.caption) }
                Button("Import routine") {
                    var added = false
                    if model.updateUserData({ added = try $0.importRoutine(file) }) {
                        self.review = nil
                        message(added ? "Routine imported." : "An identical routine is already saved.")
                    } else { message(model.storageError ?? "The routine could not be imported.", error: true) }
                }
            }
        }
        Button("Back") { self.review = nil; status = nil }
    }

    private func counts(_ backup: SetlineBackup) -> String {
        let records = backup.payload.records
        return "\(records.currentRoutines.count) routines · \(records.sessions.count) workouts · \(records.bodyweightEntries.count) weigh-ins · \(records.photos.count) photo references"
    }
    private func prescription(_ block: RoutineExchange.Block) -> String {
        var text = "\(block.sets) sets"
        if let reps = block.reps { text += " · \(reps.label) reps" }
        if let target = block.target {
            if let value = target.value.number {
                let suffix = switch target.kind { case "duration": "s"; case "distance": "m"; default: "kg" }
                text += " · \(value.formatted(.number.precision(.fractionLength(0...4)))) \(suffix)"
            } else if let setting = target.value.setting { text += " · Setting \(setting)" }
        }
        if block.amrap == true { text += " · AMRAP" }
        return text
    }
    private func backup() throws -> SetlineBackup {
        try SetlineBackup.make(model.records, settings: BackupDisplaySettings(appearance: appearance.rawValue.lowercased(), opaque: opaque, unit: unit), options: options)
    }
    private func restore(_ backup: SetlineBackup) {
        if model.updateUserData({ try $0.restoreBackup(backup) }) {
            let settings = backup.payload.settings
            appearance = Appearance.allCases.first { $0.rawValue.lowercased() == settings.appearance } ?? .system
            opaque = settings.opaque; unit = settings.unit
            review = nil
            message("Backup restored.")
        } else { message(model.storageError ?? "The backup could not be restored.", error: true) }
    }
    private func prepareFile(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= SetlineBackup.sizeLimit else {
            throw TrainingDataError.invalidRecord("Choose a file up to 20 MB.")
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        struct Header: Decodable { let format: String }
        let header = try? JSONDecoder().decode(Header.self, from: data)
        if header?.format == "setline-routine" { review = .routine(try RoutineExchange.read(data)) }
        else { review = .backup(try SetlineBackup.read(data)) }
    }
    private func export(_ data: Data, type: UTType, name: String) {
        output = PortabilityFile(data); contentType = type; filename = name; exporting = true
    }
    private func safely(_ operation: () throws -> Void) {
        status = nil
        do { try operation() } catch { message(error.localizedDescription, error: true) }
    }
    private func message(_ value: String, error: Bool = false) { status = value; failed = error }
}

struct RoutineSharePreview: View {
    let version: RoutineVersion
    let unit: WeightUnit
    @Environment(\.dismiss) private var dismiss
    @State private var notes = false
    @State private var exporting = false
    @State private var output: PortabilityFile?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Include exercise setup and technique notes", isOn: $notes)
                    Text("The routine file contains prescriptions. Workout history, bodyweight, and photos are excluded.").font(.caption)
                }
                Section(version.name) {
                    RoutinePlanRows(version: version, unit: unit)
                    if notes {
                        ForEach(version.exercises) { row in
                            if let profile = row.variant.exercise.profile {
                                Text(([profile.setup, profile.cues] + profile.machineSetup.fields.map { "\($0.0) · \($0.1)" }).filter { !$0.isEmpty }.joined(separator: "\n"))
                            }
                        }
                    }
                }
                Button("Export routine file") {
                    do { output = PortabilityFile(try RoutineExchange(version, notes: notes).data); exporting = true }
                    catch { self.error = error.localizedDescription }
                }
                if let bytes = try? RoutineExchange(version, notes: notes).data {
                    ShareLink(item: ShareableRoutine(data: bytes), preview: SharePreview(Text(version.name), icon: Image(systemName: "doc"))) {
                        Label("Share routine file", systemImage: "square.and.arrow.up")
                    }
                }
                if let error { Text(error).foregroundStyle(Palette.red) }
            }
            .navigationTitle("Share routine")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .fileExporter(isPresented: $exporting, document: output, contentType: .json, defaultFilename: "setline-routine") { result in
                if case .failure(let error) = result { self.error = error.localizedDescription }
                output = nil
            }
        }
    }
}

struct WorkoutSharePreview: View {
    let session: WorkoutSession
    let records: TrainingRecords
    let unit: WeightUnit
    @State private var options = ShareOptions()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Included details") {
                    Toggle("Include performed sets", isOn: $options.sets)
                    Toggle("Include personal notes", isOn: $options.notes)
                    Toggle("Include same-day bodyweight", isOn: $options.bodyweight)
                    Toggle("Include actual effort", isOn: $options.effort)
                }
                Section("Preview") {
                    Text(summary).textSelection(.enabled)
                    Text("Photo files and photo references are excluded.").font(.caption)
                    ShareLink(item: summary) { Label("Share summary", systemImage: "square.and.arrow.up") }
                }
            }
            .navigationTitle("Share workout summary")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private var summary: String {
        let totals = WorkoutHistory.metrics(session)
        var lines = ["\(session.plan.name) · \(session.localDate.key)", "\(session.historyStatus.rawValue) · \(totals.sets) performed sets"]
        if let duration = totals.duration { lines.append("Duration · \((duration / 60).formatted(.number.precision(.fractionLength(0)))) min") }
        if let volume = totals.volume { lines.append("Logged volume · \(unit.display(volume, fractionDigits: 0...2)) \(unit.rawValue)·reps") }
        if options.bodyweight, let value = records.bodyweight(on: session.localDate)?.mass.kilograms {
            lines.append("Bodyweight · \(unit.display(value, fractionDigits: 0...2)) \(unit.rawValue)")
        }
        if options.notes, let notes = session.workoutLog?.notes, !notes.isEmpty { lines.append("Workout notes · " + notes) }
        for row in session.plan.exercises {
            let results = session.performedSets.filter { $0.plannedExerciseID == row.id }
            let notes = options.notes ? session.workoutLog?.exercises.first(where: { $0.id == row.id })?.notes : nil
            guard options.sets && !results.isEmpty || notes?.isEmpty == false else { continue }
            lines += ["", row.variant.exercise.name]
            if options.sets {
                for var result in results {
                    if !options.effort { result.actualRIR = nil; result.actualRPE = nil; result.effortOutcome = nil }
                    lines.append("\(result.purpose == .warmUp ? "Warm-up" : "Set") \(result.order) · \(result.summary(unit: unit, measurement: row.variant.measurement))")
                }
            }
            if let notes, !notes.isEmpty { lines.append("Exercise notes · " + notes) }
        }
        return lines.joined(separator: "\n")
    }
}
