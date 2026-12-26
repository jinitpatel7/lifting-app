import SwiftUI

struct HistoryLifts: View {
    let model: TrainingModel
    let unit: WeightUnit

    var body: some View {
        AnalyticsProgress(model: model, filter: HistoryFilter(), unit: unit)
    }
}
