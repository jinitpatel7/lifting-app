import SwiftUI

extension AccountModel {
    /// One short line on where the data stands, with a colour for its lamp.
    var reading: (text: String, color: Color) {
        if question != nil { return ("Choose which data to keep", Palette.red) }
        switch activity {
        case .saving: return ("Saving…", Palette.accent)
        case .waitingForWorkout: return ("Saves after this workout", Palette.accent)
        case .offline: return ("Offline · " + (savedText ?? "not saved yet"), Palette.muted)
        case .failed(let reason): return (reason, Palette.red)
        case .idle: return (savedText ?? "Not saved yet", savedAt == nil ? Palette.muted : Palette.good)
        }
    }

    private var savedText: String? {
        guard let savedAt else { return nil }
        let day = Calendar.current.isDateInToday(savedAt) ? "" : savedAt.formatted(.dateTime.month(.abbreviated).day()) + ", "
        return "Saved " + day + savedAt.formatted(date: .omitted, time: .shortened)
    }
}

/// A lamp and its reading.
struct AccountStatusLine: View {
    let account: AccountModel
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let reading = account.reading
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Circle().fill(reading.color).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }.accessibilityHidden(true)
            Text(reading.text).font(.footnote).foregroundStyle(Palette.muted).monospacedDigit().fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
        }
        .animation(calm ? nil : .easeOut(duration: 0.2), value: reading.text)
        .accessibilityElement(children: .combine)
    }
}

/// The signed-in side of the sheet.
struct AccountDetails: View {
    let account: AccountModel
    let form: AccountForm
    let addPhone: () -> Void
    let removed: () -> Void
    @State private var signingOut = false
    @State private var unsaved = false
    @State private var deleting = false
    @State private var restoring: AccountCopy.Info?

    var body: some View {
        if let question = account.question { AccountQuestionCard(account: account, form: form, question: question) }
        status
        if account.question?.kind != .otherAccount {
            recovery
            if !account.copies.isEmpty { copies }
            leaving
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                IconTile(symbol: "person.crop.circle", size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.user?.email ?? account.user?.phone ?? "Signed in").font(.headline).foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.middle)
                    AccountStatusLine(account: account)
                }
            }
            if account.question == nil {
                Button("Save now") { form.run { await account.sync() } }.buttonStyle(SecondaryButton(fullWidth: true)).disabled(account.activity == .saving || account.workoutOpen)
            }
            Hint("Progress photos stay on this iPhone.")
        }
        .panel()
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardHeading(title: "Recovery").padding(.bottom, 6)
            row("envelope", "Email", account.user?.email ?? "None")
            Divider().overlay(Palette.border)
            HStack {
                row("phone", "Phone", account.user?.phone ?? "Not added")
                Button(account.user?.phone == nil ? "Add" : "Change", action: addPhone).buttonStyle(SecondaryButton()).accessibilityLabel(account.user?.phone == nil ? "Add recovery phone" : "Change recovery phone")
            }
        }
        .panel()
    }

    private func row(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Palette.purple).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(Palette.muted)
                Text(value).font(.subheadline).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52).accessibilityElement(children: .combine)
    }

    private var copies: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardHeading(title: "Replaced data").padding(.bottom, 6)
            ForEach(account.copies) { copy in
                if copy.id != account.copies.first?.id { Divider().overlay(Palette.border) }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(copy.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                        Text("\(copy.source == .device ? "This iPhone" : "Account") · \(copy.workouts) \(copy.workouts == 1 ? "workout" : "workouts")").font(.caption).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                    Button("Restore") { restoring = copy }.buttonStyle(SecondaryButton()).disabled(account.workoutOpen)
                }
                .frame(minHeight: 56)
            }
        }
        .panel()
        .confirmationDialog("Restore this data?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), titleVisibility: .visible, presenting: restoring) { copy in
            Button("Restore") { form.run { try account.restore(copy) } }
            Button("Delete this copy", role: .destructive) { account.removeCopy(copy) }
        } message: { _ in Text("Your current data is kept as a copy.") }
    }

    private var leaving: some View {
        VStack(spacing: 10) {
            Button("Sign out") { signingOut = true }.buttonStyle(SecondaryButton(fullWidth: true))
                .confirmationDialog("Sign out", isPresented: $signingOut, titleVisibility: .visible) {
                    Button("Keep data on this iPhone") { form.run { try await account.signOut(removingData: false) } }
                    Button("Remove data from this iPhone", role: .destructive) { remove(force: false) }
                } message: { Text("Your account keeps its saved copy.") }
            Button("Delete account", role: .destructive) { deleting = true }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.red).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                .confirmationDialog("Delete your account?", isPresented: $deleting, titleVisibility: .visible) {
                    Button("Delete account, keep data here", role: .destructive) { form.run { try await account.deleteAccount(removingData: false) } }
                    Button("Delete account and data here", role: .destructive) { form.run { try await account.deleteAccount(removingData: true); removed() } }
                } message: { Text("This can't be undone.") }
        }
        .confirmationDialog("Latest changes aren't saved", isPresented: $unsaved, titleVisibility: .visible) {
            Button("Remove anyway", role: .destructive) { remove(force: true) }
        } message: { Text("They exist only on this iPhone.") }
    }

    private func remove(force: Bool) {
        form.run {
            do { try await account.signOut(removingData: true, force: force); removed() }
            catch AccountModel.Problem.unsaved { unsaved = true }
        }
    }
}

/// Two sets of data side by side, and a choice. The one that loses is kept.
private struct AccountQuestionCard: View {
    let account: AccountModel
    let form: AccountForm
    let question: AccountQuestion

    private var other: Bool { question.kind == .otherAccount }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeading(title: other ? "This iPhone has another account's data" : "Which data do you want to keep?")
            HStack(spacing: 1) {
                side("This iPhone", "iphone", question.device)
                side(other ? "Your account" : "Account", "icloud", question.account)
            }
            .background(Palette.border).overlay { Rectangle().strokeBorder(Palette.border) }
            if other {
                Button("Use my account") { answer(.account) }.buttonStyle(PrimaryButton(fullWidth: true))
                Button("Cancel sign-in") { form.run { await account.cancelSignIn() } }.buttonStyle(SecondaryButton(fullWidth: true))
                Hint("The other account's data is set aside for its owner.")
            } else {
                Button("Keep this iPhone's data") { answer(.device) }.buttonStyle(PrimaryButton(fullWidth: true))
                Button("Keep the account's data") { answer(.account) }.buttonStyle(PrimaryButton(fullWidth: true))
                Hint("The other one is kept under Replaced data.")
            }
        }
        .disabled(account.workoutOpen).panel()
    }

    private func answer(_ source: AccountCopy.Info.Source) { form.run { await account.answer(question, keep: source) } }

    private func side(_ title: String, _ icon: String, _ summary: AccountSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(summary.workouts)").font(.title.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                Text(summary.workouts == 1 ? "workout" : "workouts").font(.caption).foregroundStyle(Palette.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            Text(summary.latest.map { "Last " + $0.short } ?? "No workouts").font(.caption).foregroundStyle(Palette.muted)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .topLeading).background(Palette.surface).accessibilityElement(children: .combine)
    }
}
