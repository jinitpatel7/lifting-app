import SwiftUI

struct HistoryBody: View {
    let model: TrainingModel
    let unit: WeightUnit
    @Environment(AppRouter.self) private var router

    var body: some View {
        BodyweightProgressCard(model: model, unit: unit) { router.sheet = .bodyweight($0) }
        BodyPhotosCard(model: model)
    }
}

private struct BodyPhotosCard: View {
    let model: TrainingModel
    @State private var comparing = false
    @State private var adding = false

    var body: some View {
        let today = WorkoutDate(Date()), latest = model.records.progressPhotoDates.last
        VStack(alignment: .leading, spacing: 12) {
            PlotHeading(title: "Progress photos", readout: latest.map { "Latest: \($0.short)" })
            Hint("Put two dates side by side. Photos stay on this device.")
            if let latest { ProgressPhotoCollection(model: model, photos: model.records.progressPhotos(on: latest)) }
            FlowLayout {
                Button("Compare progress photos") { comparing = true }.buttonStyle(SecondaryButton())
                Button("Add photos") { adding = true }.buttonStyle(SecondaryButton())
            }
        }
        .panel()
        .sheet(isPresented: $comparing) { ProgressPhotoComparisonSheet(model: model, selected: latest ?? today) }
        .sheet(isPresented: $adding) { ProgressPhotosSheet(model: model, day: today) }
    }
}
