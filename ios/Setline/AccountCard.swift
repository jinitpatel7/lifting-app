import SwiftUI

/// The account summary on Settings.
struct AccountCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(AccountModel.self) private var account

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                IconTile(symbol: account.user == nil ? "person.crop.circle.badge.plus" : "person.crop.circle", size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    CardHeading(title: "Account")
                    if let user = account.user {
                        Text(user.email ?? user.phone ?? "Signed in").font(.subheadline).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            if account.user != nil { AccountStatusLine(account: account) }
            else if !account.isConfigured { Hint("Sign-in is not set up yet") }
            else { Hint(account.needsSignIn ? "Sign in again to keep saving" : "Save your training and use it on a new iPhone") }
            if account.question != nil {
                Button("Choose") { router.sheet = .account }.buttonStyle(PrimaryButton(fullWidth: true))
            } else {
                Button(account.user == nil ? "Sign in or create account" : "Manage account") { router.sheet = .account }.buttonStyle(SecondaryButton(fullWidth: true))
            }
        }
        .panel()
    }
}
