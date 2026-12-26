import SwiftUI

struct HistoryOverview: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Binding var filter: HistoryFilter

    var body: some View {
        WeeklyRecapCard(model: model, unit: unit)
    }
}
