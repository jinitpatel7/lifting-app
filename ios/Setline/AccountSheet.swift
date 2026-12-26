import SwiftUI

/// Signing in, recovering and managing an account. Opened from Settings and from the landing screen.
struct AccountSheet: View {
    enum Step: Equatable { case home, email(create: Bool), confirm(String), recover, recoverCode(RecoveryTarget), newPassword, phone, phoneCode(String) }

    let account: AccountModel
    var start: Step = .home
    /// Called after the person removes their data from this iPhone.
    var removed: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var form = AccountForm()

    private var step: Step { path.last ?? start }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    content
                    if let message = form.message {
                        Label(message, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Palette.red)
                            .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("accountMessage")
                    }
                }
                .padding(16).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background.ignoresSafeArea()).foregroundStyle(Palette.text).tint(Palette.accent).font(.body)
            .disabled(form.busy)
            .overlay { if form.busy { ProgressView().controlSize(.large).padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: panelRadius)) } }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if path.isEmpty { Button { dismiss() } label: { Label("Close", systemImage: "xmark") }.disabled(form.busy) }
                    else { Button { back() } label: { Label("Back", systemImage: "chevron.left") }.disabled(form.busy) }
                }
            }
            .interactiveDismissDisabled(form.busy)
        }
        .onAppear {
            account.refreshCopies()
            #if DEBUG
            demo()
            #endif
        }
        .onDisappear { Task { await account.client?.cancelRecovery() } }
        .onChange(of: account.user?.id) { path = [] }
        .onChange(of: step) { form.message = nil }
    }

    private var title: String {
        if account.user != nil, step == start { return "Account" }
        return switch step {
        case .home: "Account"
        case .email(let create): create ? "Create account" : "Sign in"
        case .confirm, .recoverCode, .phoneCode: "Enter code"
        case .recover: "Reset password"
        case .newPassword: "New password"
        case .phone: "Recovery phone"
        }
    }

    @ViewBuilder private var content: some View {
        if account.user != nil {
            switch step {
            case .phone: AccountPhoneStep(account: account, form: form, sent: { go(.phoneCode($0)) })
            case .phoneCode(let phone):
                AccountCodeStep(target: phone, form: form, resend: { try await account.client?.sendPhoneCode(phone) }) { code in
                    if let user = try await account.client?.confirmPhone(phone, code: code) { account.updated(user) }
                    path = []
                }
            default: AccountDetails(account: account, form: form, addPhone: { go(.phone) }, removed: { dismiss(); removed() })
            }
        } else {
            switch step {
            case .home, .phone, .phoneCode: AccountProviderButtons(account: account, form: form, email: { go(.email(create: $0)) }).panel()
            case .email(let create):
                AccountEmailStep(account: account, form: form, create: create, confirm: { go(.confirm($0)) }, recover: { go(.recover) },
                                 swap: { if path.isEmpty { path = [.email(create: !create)] } else { path[path.count - 1] = .email(create: !create) } })
            case .confirm(let email):
                AccountCodeStep(target: email, form: form, resend: { try await account.client?.resendConfirmation(email: email) }) { code in
                    if let user = try await account.client?.confirm(email: email, code: code) { await account.signedIn(user) }
                }
            case .recover: AccountRecoverStep(account: account, form: form, sent: { go(.recoverCode($0)) })
            case .recoverCode(let target):
                AccountCodeStep(target: target.label, conditional: true, form: form, resend: { try await account.client?.sendRecovery(to: target) }) { code in
                    try await account.client?.verifyRecovery(target, code: code)
                    path = [.newPassword]
                }
            case .newPassword: AccountNewPasswordStep(account: account, form: form)
            }
        }
    }

    private func go(_ step: Step) { path.append(step) }
    private func back() {
        if step == .newPassword { Task { await account.client?.cancelRecovery() } }
        if !path.isEmpty { path.removeLast() }
    }

    #if DEBUG
    private func demo() {
        switch UserDefaults.standard.string(forKey: "accountStep") {
        case "create": path = [.email(create: true)]
        case "email": path = [.email(create: false)]
        case "code": path = [.confirm("lifter@example.com")]
        case "recover": path = [.recover]
        case "recoverCode": path = [.recoverCode(.phone("+15555550123"))]
        case "password": path = [.newPassword]
        case "phone": path = [.phone]
        default: break
        }
    }
    #endif
}

/// Shared progress and error text for one sheet.
@MainActor @Observable
final class AccountForm {
    var busy = false
    var message: String?

    func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do { try await work() }
            catch SupabaseError.cancelled {}
            catch { message = error.localizedDescription; if let message { AccessibilityNotification.Announcement(message).post() } }
        }
    }
}

/// Apple, Google and email, in equal sizes. Used on the landing screen and in the sheet.
struct AccountProviderButtons: View {
    let account: AccountModel
    let form: AccountForm
    let email: (_ create: Bool) -> Void
    @State private var apple = AccountAppleFlow()
    @State private var google = AccountWebFlow()
    @State private var nudged = false

    var body: some View {
        VStack(spacing: 10) {
            AccountAppleButton {
                attempt {
                    guard let client = account.client else { return }
                    let proof = try await apple.start()
                    await account.signedIn(try await client.signIn(appleToken: proof.token, nonce: proof.nonce))
                }
            }
            AccountGoogleButton {
                attempt {
                    guard let client = account.client, let config = SupabaseConfig(bundle: .main) else { return }
                    let attempt = OAuthAttempt(config: config)
                    let callback = try await google.start(attempt)
                    await account.signedIn(try await client.finish(attempt, callback: callback))
                }
            }
            Button { attempt { email(true) } } label: { Label("Continue with email", systemImage: "envelope") }
                .buttonStyle(AccountEmailButton())
            if account.isConfigured {
                Button { email(false) } label: {
                    Text("Have an account? ").foregroundStyle(Palette.muted) + Text("Sign in").foregroundStyle(Palette.purple).fontWeight(.semibold)
                }
                .font(.subheadline).buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
            } else {
                Label("Sign-in is not set up yet", systemImage: "wrench.and.screwdriver").font(.footnote.weight(.semibold))
                    .foregroundStyle(nudged ? Palette.red : Palette.muted).frame(minHeight: 32)
            }
        }
    }

    private func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        guard account.isConfigured else {
            withAnimation(.easeOut(duration: 0.2)) { nudged = true }
            AccessibilityNotification.Announcement("Sign-in is not set up yet").post()
            return
        }
        form.run(work)
    }
}

private struct AccountEmailButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 18, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.white)
            .background(Palette.action.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: panelRadius)).contentShape(Rectangle())
    }
}

private struct AccountField: View {
    let label: String
    @Binding var text: String
    var prompt = ""
    var secure = false
    var content: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default
    var submit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(Palette.muted).accessibilityHidden(true)
            Group {
                if secure { SecureField(prompt, text: $text) } else { TextField(prompt, text: $text) }
            }
            .textContentType(content).keyboardType(keyboard).textInputAutocapitalization(.never).autocorrectionDisabled()
            .font(.body).padding(.horizontal, 12).frame(minHeight: 48)
            .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
            .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Palette.border).allowsHitTesting(false) }
            .submitLabel(.continue).onSubmit(submit).accessibilityLabel(label)
        }
    }
}

private struct AccountEmailStep: View {
    static let minimum = 8
    let account: AccountModel
    let form: AccountForm
    let create: Bool
    let confirm: (String) -> Void
    let recover: () -> Void
    let swap: () -> Void
    @State private var email = ""
    @State private var password = ""

    private var valid: Bool { RecoveryTarget.email(from: email) != nil && (create ? password.count >= Self.minimum : !password.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AccountField(label: "Email", text: $email, content: .username, keyboard: .emailAddress)
            AccountField(label: "Password", text: $password, secure: true, content: create ? .newPassword : .password, submit: submit)
            if create { Hint("At least \(Self.minimum) characters") }
            Button(create ? "Create account" : "Sign in", action: submit).buttonStyle(PrimaryButton(fullWidth: true)).disabled(!valid)
            FlowLayout(spacing: 16) {
                Button(create ? "I have an account" : "Create account", action: swap)
                Button("Forgot password?", action: recover)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.purple).buttonStyle(AccountTextButton())
        }
        .panel()
    }

    private func submit() {
        guard valid, let email = RecoveryTarget.email(from: email), let client = account.client else { return }
        form.run {
            if create {
                if let user = try await client.signUp(email: email, password: password) { await account.signedIn(user) } else { confirm(email) }
                return
            }
            do { await account.signedIn(try await client.signIn(email: email, password: password)) }
            catch SupabaseError.service("email_not_confirmed", _) {
                // The password was right, so this only tells the owner.
                try await client.resendConfirmation(email: email)
                confirm(email)
            }
        }
    }
}

private struct AccountTextButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minHeight: 44).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct AccountCodeStep: View {
    let target: String
    /// Whether the address might not have an account.
    var conditional = false
    let form: AccountForm
    let resend: @MainActor () async throws -> Void
    let submit: @MainActor (String) async throws -> Void
    @State private var code = ""
    @State private var next = Date().addingTimeInterval(60)
    @FocusState private var focused: Bool

    private var digits: String { code.filter(\.isASCII).filter(\.isNumber) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(conditional ? "If \(target) is on an account, a code is on its way." : "Code sent to \(target)")
                .font(.subheadline).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            TextField("––––––", text: $code)
                .textContentType(.oneTimeCode).keyboardType(.numberPad).focused($focused)
                .font(.panel(34, relativeTo: .largeTitle).weight(.semibold)).monospacedDigit().kerning(8).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 68).background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
                .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(focused ? Palette.accent : Palette.border).allowsHitTesting(false) }
                .accessibilityLabel("Code")
            Button("Continue") { form.run { try await submit(digits) } }.buttonStyle(PrimaryButton(fullWidth: true)).disabled(!(6...10 ~= digits.count))
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let wait = Int(next.timeIntervalSince(context.date).rounded(.up))
                Button(wait > 0 ? "Send again in \(wait) s" : "Send again") { form.run { try await resend(); next = Date().addingTimeInterval(60) } }
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(wait > 0 ? Palette.muted : Palette.purple)
                    .buttonStyle(AccountTextButton()).disabled(wait > 0)
            }
        }
        .panel().onAppear { focused = true }
    }
}

private struct AccountRecoverStep: View {
    private enum Way: String, CaseIterable, Identifiable { case email = "Email", phone = "Phone"; var id: Self { self } }
    let account: AccountModel
    let form: AccountForm
    let sent: (RecoveryTarget) -> Void
    @State private var way = Way.email
    @State private var email = ""
    @State private var phone = "+"

    private var target: RecoveryTarget? {
        way == .email ? RecoveryTarget.email(from: email).map(RecoveryTarget.email) : RecoveryTarget.phone(from: phone).map(RecoveryTarget.phone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SelectionControl(label: "Send the code by", selection: $way, options: Way.allCases, title: \.rawValue)
            if way == .email { AccountField(label: "Email", text: $email, content: .username, keyboard: .emailAddress, submit: submit) }
            else {
                AccountField(label: "Recovery phone", text: $phone, content: .telephoneNumber, keyboard: .phonePad)
                Hint("Start with + and the country code")
            }
            Button("Send code", action: submit).buttonStyle(PrimaryButton(fullWidth: true)).disabled(target == nil)
        }
        .panel()
    }

    private func submit() {
        guard let target, let client = account.client else { return }
        form.run { try await client.sendRecovery(to: target); sent(target) }
    }
}

private struct AccountNewPasswordStep: View {
    let account: AccountModel
    let form: AccountForm
    @State private var password = ""

    private var valid: Bool { password.count >= 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AccountField(label: "New password", text: $password, secure: true, content: .newPassword, submit: submit)
            Hint("At least 8 characters. Other devices will be signed out.")
            Button("Save and sign in", action: submit).buttonStyle(PrimaryButton(fullWidth: true)).disabled(!valid)
        }
        .panel()
    }

    private func submit() {
        guard valid, let client = account.client else { return }
        form.run { await account.signedIn(try await client.setRecoveredPassword(password)) }
    }
}

private struct AccountPhoneStep: View {
    let account: AccountModel
    let form: AccountForm
    let sent: (String) -> Void
    @State private var phone = "+"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AccountField(label: "Phone", text: $phone, content: .telephoneNumber, keyboard: .phonePad)
            Hint("Start with + and the country code. Only used to get back into your account.")
            Button("Text me a code") {
                guard let number = RecoveryTarget.phone(from: phone), let client = account.client else { return }
                form.run { try await client.sendPhoneCode(number); sent(number) }
            }
            .buttonStyle(PrimaryButton(fullWidth: true)).disabled(RecoveryTarget.phone(from: phone) == nil)
        }
        .panel()
    }
}
