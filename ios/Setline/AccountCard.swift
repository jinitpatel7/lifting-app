import SwiftUI

/// The account summary on Settings.
struct AccountCard: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeading(title: "Account")
            Button("Account storage") { router.sheet = .account }.buttonStyle(SecondaryButton())
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14).surface()
    }
}
