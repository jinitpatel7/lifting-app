import SwiftUI

/// Shared formatting for lift, body and session screens.
extension WeightUnit {
    /// The load as it was logged: whole, half and quarter steps stay exact, converted loads round to one decimal.
    func liftNumber(_ kilograms: Double) -> String {
        let value = kilograms / kilogramsPerUnit, quarter = (value * 4).rounded() / 4
        let exact = abs(value - quarter) < 0.03
        return (exact ? quarter : value).formatted(.number.precision(.fractionLength(0...(exact ? 2 : 1))))
    }
    func liftLoad(_ kilograms: Double) -> String { "\(liftNumber(kilograms)) \(rawValue)" }
}

extension AnalyticsMetric {
    func liftText(_ value: Double, unit: WeightUnit) -> String {
        switch self {
        case .load, .estimate: unit.liftLoad(value)
        case .volume: "\(unit.total(value)) \(unit.rawValue)"
        case .duration, .distance, .reps: "\(value.formatted(.number.precision(.fractionLength(0)))) \(liftSuffix(unit))"
        }
    }

    func liftSuffix(_ unit: WeightUnit) -> String {
        switch self {
        case .load, .estimate, .volume: unit.rawValue
        case .duration: "s"
        case .distance: "m"
        case .reps: "reps"
        }
    }

    func plotted(_ value: Double, unit: WeightUnit) -> Double {
        [.load, .estimate, .volume].contains(self) ? value / unit.kilogramsPerUnit : value
    }
}

enum LiftRange: Int, CaseIterable, Identifiable {
    case quarter = 90, half = 180, year = 365, all = 0
    var id: Self { self }
    var title: String {
        switch self {
        case .quarter: "3 months"
        case .half: "6 months"
        case .year: "1 year"
        case .all: "All"
        }
    }
    func start(before day: WorkoutDate) -> WorkoutDate? { self == .all ? nil : day.offset(-rawValue) }
}

/// A muted, full-width disclosure row with a 44 pt target.
struct LiftDisclosure<Content: View>: View {
    let title: String
    @State private var open = liftDetailsOpen
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                HStack {
                    Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
                }
                .foregroundStyle(Palette.muted).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { content() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
/// Screenshots: -openDetails YES shows every disclosure expanded.
let liftDetailsOpen = UserDefaults.standard.bool(forKey: "openDetails")
#else
let liftDetailsOpen = false
#endif
