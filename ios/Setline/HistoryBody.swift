import SwiftUI

struct HistoryBody: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        BodyweightProgressCard(model: model, unit: unit) { router.sheet = .bodyweight($0) }
    }
}
