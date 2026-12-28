import SwiftUI

struct BodyweightProgressCard: View {
    let model: TrainingModel
    let unit: WeightUnit
    let edit: (WorkoutDate) -> Void
    @SceneStorage("bodyRange") private var range = LiftRange.quarter
    @State private var selectedDate = Date()
    @State private var targetOpen = false

    var body: some View {
        let readings = BodyweightTrend.points(model.records.bodyweightEntries, through: WorkoutDate(Date()))
        VStack(alignment: .leading, spacing: 14) {
            if let latest = readings.last {
                let start = range.start(before: latest.entry.localDate)
                let shown = readings.filter { point in start.map { point.entry.localDate > $0 } ?? true }
                BodyweightHistoryChart(points: shown, unit: unit).id(range)
                ProgressBadges(points: BodyweightTrend.averages(readings), spans: [.week, .month, .year], first: BodyweightTrend.averages(shown).first) {
                    ChangeBadge(bodyweight: $0, before: $1, unit: unit, since: $2)
                }
                SelectionControl(label: "Time range", selection: $range, options: LiftRange.allCases, title: \.title)
            } else {
                CardHeading(title: "Bodyweight")
                Hint("No readings yet. Log one and the trend starts here.")
            }
            entry
            target
            if !readings.isEmpty { LiftDisclosure(title: "Raw readings") { rawReadings(readings) } }
        }
        .panel()
        .sheet(isPresented: $targetOpen) { BodyweightTargetSheet(model: model, unit: unit) }
    }

    private var entry: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { date; Spacer(minLength: 0); log }
            VStack(alignment: .leading, spacing: 10) { date; log }
        }
    }

    private var date: some View {
        DatePicker("Reading date", selection: $selectedDate, in: ...Date(), displayedComponents: .date).labelsHidden().frame(minHeight: 44)
    }

    private var log: some View {
        let day = WorkoutDate(selectedDate)
        return Button(model.bodyweight(on: day) == nil ? "Log reading" : "Edit reading") { edit(day) }.buttonStyle(PrimaryButton())
    }

    private var target: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Target rate").font(.footnote).foregroundStyle(Palette.muted)
                if let rate = model.records.bodyweightTargetKgPerWeek {
                    Text("\(rate > 0 ? "+" : "")\(unit.display(rate, fractionDigits: 0...3)) \(unit.rawValue) per week").font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                } else { Text("Not set").font(.subheadline) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(model.records.bodyweightTargetKgPerWeek == nil ? "Set" : "Edit") { targetOpen = true }.buttonStyle(SecondaryButton()).accessibilityLabel("Edit target rate")
        }
        .padding(.top, 12).overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func rawReadings(_ readings: [BodyweightTrendPoint]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(readings.reversed()) { point in
                Button { edit(point.entry.localDate) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(point.entry.localDate.formatted(.dateTime.month(.abbreviated).day().year())).font(.subheadline)
                        Spacer(minLength: 6)
                        if let smoothed = point.smoothedKilograms { Text("Average \(unit.bodyText(smoothed))").font(.caption).foregroundStyle(Palette.muted) }
                        Text(unit.bodyText(point.entry.mass.kilograms)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).monospacedDigit()
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Edit this reading")
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
            }
        }
    }
}

extension WeightUnit {
    /// A scale reading: always one decimal.
    func bodyText(_ kilograms: Double) -> String { "\(display(kilograms, fractionDigits: 1...1)) \(rawValue)" }
}

/// Single readings as dots, the trailing 7-day average as the line.
private struct BodyweightHistoryChart: View {
    let points: [BodyweightTrendPoint]
    let unit: WeightUnit

    var body: some View {
        let smoothed = points.filter { $0.smoothedKilograms != nil }
        let raw = points.map { mark($0, $0.entry.mass.kilograms) }
        LinePlot(title: "Bodyweight", points: smoothed.isEmpty ? raw : smoothed.map { mark($0, $0.smoothedKilograms ?? 0) },
            readout: points.last.map { "Latest: \(unit.bodyText($0.entry.mass.kilograms))" }, raw: smoothed.isEmpty ? [] : raw,
            note: smoothed.isEmpty ? "The 7-day average appears after two readings within seven days." : "Purple: 7-day average. Dots: single readings.", height: 240)
    }

    private func mark(_ point: BodyweightTrendPoint, _ value: Double) -> PlotPoint {
        PlotPoint(date: point.entry.localDate, value: value / unit.kilogramsPerUnit,
            tip: "\(point.entry.localDate.short): \(unit.bodyText(point.entry.mass.kilograms))" + (point.smoothedKilograms.map { ", average \(unit.bodyText($0))" } ?? ""))
    }
}

private struct BodyweightTargetSheet: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var invalid = false
    let originalText: String

    init(model: TrainingModel, unit: WeightUnit) {
        self.model = model
        self.unit = unit
        originalText = model.records.bodyweightTargetKgPerWeek.map { unit.display($0, fractionDigits: 0...6) } ?? ""
        _input = State(initialValue: originalText)
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                TextField("Target \(unit.rawValue) per week", text: $input).keyboardType(.numbersAndPunctuation)
                Text("Use a negative number for loss, a positive number for gain, or zero for maintenance. Leave it blank to remove the target.")
                    .font(.caption).foregroundStyle(Palette.muted)
                if invalid { Text("Enter a valid weekly rate of change.").foregroundStyle(Palette.red) }
                if let error = model.storageError { Text(error).foregroundStyle(Palette.red) }
            }.listRowBackground(Palette.surface) }
            .navigationTitle("Bodyweight target").navigationBarTitleDisplayMode(.inline).panelForm()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
    }

    private func save() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let kilograms: Double?
        if text == originalText { kilograms = model.records.bodyweightTargetKgPerWeek }
        else if text.isEmpty { kilograms = nil }
        else if let value = try? Double(text, format: .number, lenient: false), value.isFinite {
            kilograms = value * unit.kilogramsPerUnit
        } else { invalid = true; return }
        if model.updateUserData({ try $0.saveBodyweightTarget(kilograms) }) { dismiss() }
    }
}
