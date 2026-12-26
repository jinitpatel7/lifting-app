import SwiftUI

/// Full-screen questions after the landing page. Each answer is saved as soon as the person continues, so closing the app loses nothing.
struct SetupFlow: View {
    let model: TrainingModel
    let account: AccountModel
    @Binding var state: SetupState
    @Binding var unit: WeightUnit
    let finish: () -> Void
    @State private var draft: SetupDraft
    @State private var backward = false
    @State private var saved = 0
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var calm

    init(model: TrainingModel, account: AccountModel, state: Binding<SetupState>, unit: Binding<WeightUnit>, finish: @escaping () -> Void) {
        self.model = model
        self.account = account
        _state = state
        _unit = unit
        self.finish = finish
        _draft = State(initialValue: SetupDraft(records: model.records, unit: unit.wrappedValue))
    }

    private var step: SetupStep { if case .step(let step) = state { step } else { .units } }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                ZStack { page(height: geometry.size.height).id(step).transition(slide) }
            }
            .clipped()
            footer
        }
        .frame(maxWidth: 520).frame(maxWidth: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.text)
        .sensoryFeedback(.success, trigger: saved)
        .onAppear { if state != .step(step) { state = .step(step) } }
        .onChange(of: unit) { draft = SetupDraft(records: model.records, unit: unit) }
    }

    private func page(height: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.title.weight(.bold)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 16)
                SetupQuestion(step: step, draft: $draft, model: model, unit: $unit, roomy: height > 560).frame(maxWidth: .infinity)
                if let problem = model.storageError { Text(problem).font(.footnote).foregroundStyle(Palette.red).padding(.top, 10) }
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 20).padding(.top, 14).frame(minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
    }

    private var title: String {
        if step == .summary, let name = model.records.profile?.name { return "You’re set, \(name)" }
        return step.question
    }

    private var slide: AnyTransition {
        calm ? .identity : .asymmetric(insertion: .move(edge: backward ? .leading : .trailing).combined(with: .opacity),
                                       removal: .move(edge: backward ? .trailing : .leading).combined(with: .opacity))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { if let previous = step.previous(focus: focus, hasRoutines: hasRoutines) { go(previous, backward: true) } } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Palette.purple).accessibilityLabel("Back")
            .opacity(step == .units ? 0 : 1).disabled(step == .units).accessibilityHidden(step == .units)
            SetupTrack(steps: SetupStep.path(focus: focus, hasRoutines: hasRoutines), step: step)
            Button("Skip all", action: done).font(.subheadline.weight(.medium)).foregroundStyle(Palette.purple).buttonStyle(.plain)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge).fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                .opacity(step == .summary ? 0 : 1).disabled(step == .summary).accessibilityHidden(step == .summary)
        }
        .padding(.leading, 6).padding(.trailing, 16)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Label(account.user == nil ? "Stays on this iPhone unless you use an account" : "On this iPhone and in your account", systemImage: "lock.fill")
                .font(.footnote).foregroundStyle(Palette.muted).lineLimit(2).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if step != .summary { Button("Skip", action: advance).buttonStyle(SecondaryButton(fullWidth: true)).frame(maxWidth: 120) }
                Button(step == .summary ? "Start" : "Continue", action: next).buttonStyle(PrimaryButton(fullWidth: true)).disabled(!draft.answers(step))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    /// The saved goal, so a choice that was skipped or not confirmed does not change the path.
    private var focus: TrainerProfile.Focus? { model.records.profile?.focus }
    private var hasRoutines: Bool { !model.records.currentRoutines.isEmpty }

    private func next() {
        if step == .summary { saved += 1; return done() }
        guard model.saveSetup(draft, step: step, unit: unit) else { return }
        if step == .plan, draft.plan == .own { router.showRoutines(.routines) }
        advance()
    }

    private func advance() {
        model.storageError = nil
        // What was on screen but not saved goes back to the saved answer.
        draft = SetupDraft(records: model.records, unit: unit)
        if let next = step.next(focus: focus, hasRoutines: hasRoutines) { go(next) } else { done() }
    }

    private func go(_ next: SetupStep, backward: Bool = false) {
        self.backward = backward
        // The direction must be in place before the page that is leaving picks its exit.
        Task { @MainActor in withAnimation(calm ? nil : .easeInOut(duration: 0.3)) { state = .step(next) } }
    }

    private func done() {
        model.storageError = nil
        finish()
    }
}
