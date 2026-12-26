import SwiftUI

/// First launch, before there is any training data.
struct LandingScreen: View {
    let account: SetlineAccountClient
    /// Start using the app without an account.
    let finish: () -> Void
    /// Open the sample lifter.
    let explore: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            PageHeading(title: "Setline")
            Button("Continue without an account", action: finish).buttonStyle(PrimaryButton(fullWidth: true))
            Button("Explore with sample data", action: explore).buttonStyle(SecondaryButton(fullWidth: true))
        }
        .padding(20).background(Palette.background.ignoresSafeArea())
    }
}
