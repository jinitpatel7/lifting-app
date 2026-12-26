import SwiftUI

struct TodayScreen: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View { PageHeading(title: "Today") }
}
