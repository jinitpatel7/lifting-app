import SwiftUI

struct WorkoutForecastPreview: View {
    let plan: RoutineVersion
    let records: TrainingRecords
    let unit: WeightUnit
    let day: WorkoutDate
    let deload: Bool
    let now: Date
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Forecast", isExpanded: $expanded) {
            if expanded {
                ForEach(plan.exercises) { row in
                    let forecast = ExerciseForecasts.make(for: row, in: plan, records: records, at: now, day: day, deload: deload)
                    ForecastDetails(forecast: forecast, unit: unit, label: row.variant.exercise.name, saved: false)
                }
            }
        }.tint(Palette.purple)
    }
}

/// The ranges saved before each exercise was logged.
struct WorkoutForecastArchive: View {
    let session: WorkoutSession
    let unit: WeightUnit

    var body: some View {
        if let forecasts = session.performanceForecasts, !forecasts.isEmpty {
            DisclosureGroup("Saved forecasts") {
                ForEach(forecasts) { forecast in
                    ForecastDetails(forecast: forecast, unit: unit, label: forecast.name + (forecast.revision > 1 ? ", revision \(forecast.revision)" : ""), saved: true)
                }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted).tint(Palette.purple)
        }
    }
}

/// One line per exercise. Tap for the typical result and last time.
struct ForecastDetails: View {
    let forecast: PerformanceForecast
    let unit: WeightUnit
    let label: String
    let saved: Bool

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ForecastDimension.allCases.filter { forecast.ranges[$0] != nil }, id: \.self) { metric in
                    if let range = forecast.ranges[metric] {
                        HStack(alignment: .firstTextBaseline) {
                            Text(metric.title).foregroundStyle(Palette.muted)
                            Spacer(minLength: 8)
                            Text(details(metric, range)).foregroundStyle(Palette.text).monospacedDigit().multilineTextAlignment(.trailing)
                        }
                    }
                }
                Hint(footnote)
                if forecast.status != .ready { ForEach(forecast.notes.indices, id: \.self) { Hint(forecast.notes[$0]) } }
            }
            .font(.footnote).padding(.vertical, 5)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).font(.subheadline).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Text(brief).font(.subheadline.weight(.semibold)).foregroundStyle(forecast.status == .ready ? Palette.ink : Palette.muted).multilineTextAlignment(.trailing)
            }.frame(minHeight: 44)
        }.tint(Palette.purple)
    }

    private var brief: String {
        switch forecast.status {
        case .learning: "Learning"
        case .paused: "Unavailable"
        case .ready: ForecastDimension.allCases.compactMap { metric in forecast.ranges[metric].map { rangeText($0, metric: metric) } }.joined(separator: " × ")
        }
    }

    private var footnote: String {
        [forecast.status == .ready ? forecast.confidence ?? "Limited confidence" : nil,
         forecast.sources.isEmpty ? nil : "\(forecast.sources.count) sessions used",
         saved ? "saved \(forecast.issuedAt.formatted(date: .abbreviated, time: .shortened))" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    private func details(_ metric: ForecastDimension, _ range: ForecastRange) -> String {
        "Typical \(metric.value(range.center, unit: unit))" + (forecast.previous?.values[metric].map { ", last \(metric.value($0, unit: unit))" } ?? "")
    }

    private func rangeText(_ range: ForecastRange, metric: ForecastDimension) -> String {
        let low = metric.value(range.low, unit: unit, includeUnit: false), high = metric.value(range.high, unit: unit)
        return metric.value(range.high, unit: unit, includeUnit: false) == low ? high : "\(low)–\(high)"
    }
}

/// How often the first set of a lift landed inside its saved range.
struct ForecastHitRate: View {
    let records: TrainingRecords
    let name: String

    var body: some View {
        let scores = ExerciseForecasts.scores(records).filter { $0.name == name }
        let rows = ForecastDimension.allCases.compactMap { dimension -> RowPlot.Row? in
            let matching = scores.filter { $0.metrics[dimension] != nil }
            let count = matching.reduce(0) { $0 + $1.count }, inside = matching.reduce(0) { $0 + ($1.metrics[dimension]?.inside ?? 0) }
            guard count > 0 else { return nil }
            return RowPlot.Row(label: dimension.title, value: Double(inside) / Double(count), text: "\(inside) of \(count)")
        }
        if !rows.isEmpty {
            RowPlot(title: "Forecast hit rate", rows: rows, note: "Workouts where your first set landed inside the predicted range.").panel()
        }
    }
}

extension ForecastDimension {
    var title: String {
        switch self {
        case .weight: "Load"
        case .added: "Added load"
        case .assistance: "Assistance"
        case .reps: "Reps"
        case .duration: "Time"
        case .distance: "Distance"
        }
    }

    func value(_ amount: Double, unit: WeightUnit, includeUnit: Bool = true) -> String {
        let number = isMass ? unit.liftNumber(amount) : amount.formatted(.number.precision(.fractionLength(0)))
        guard includeUnit else { return number }
        let suffix = switch self {
        case .reps: "reps"
        case .duration: "s"
        case .distance: "m"
        default: unit.rawValue
        }
        return number + " " + suffix
    }
}
