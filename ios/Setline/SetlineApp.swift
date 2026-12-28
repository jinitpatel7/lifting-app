import SwiftUI
import UIKit

@main
@MainActor
struct SetlineApp: App {
    @StateObject private var photoAccess = ProgressPhotoAccess()
    @StateObject private var reminders = WorkoutReminderCoordinator()
    @UIApplicationDelegateAdaptor(WorkoutReminderAppDelegate.self) private var appDelegate

    init() { PanelAppearance.apply() }

    var body: some Scene {
        WindowGroup {
            SetlineRoot(reminders: reminders, appDelegate: appDelegate).environmentObject(photoAccess)
        }
    }
}

struct SetlineRoot: View {
    @ObservedObject var reminders: WorkoutReminderCoordinator
    let appDelegate: WorkoutReminderAppDelegate
    @AppStorage("appearance") private var appearance: Appearance = .dark
    @AppStorage("reduceTransparency") private var opaque = false
    @AppStorage("weightUnit") private var unit: WeightUnit = .standard
    @AppStorage("showsSample") private var showsSample = false
    @AppStorage("welcomed") private var welcomed = false
    @AppStorage("setupState") private var setup = SetupState.none
    @Environment(\.accessibilityReduceTransparency) private var systemOpaque
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = AppRouter()
    @State private var account = AccountModel(model: .shared)
    @State private var sampleModel: TrainingModel?
    @State private var loading = !UserDefaults.standard.bool(forKey: "skipIntro")

    private let personal = TrainingModel.shared
    private var model: TrainingModel { showsSample ? sampleModel ?? personal : personal }

    var body: some View {
        ZStack {
            if setupShown {
                SetupFlow(model: personal, account: account, state: $setup, unit: $unit) {
                    withAnimation(calm ? nil : .easeOut(duration: 0.3)) { welcomed = true; setup = .done }
                }
                .transition(.opacity)
            } else if welcomed || personal.records != TrainingRecords() || showsSample { app }
            else {
                LandingScreen(account: account, finish: enter, explore: { welcomed = true; setup = .ready; setSample(true) })
                    // Signing in can fill this iPhone before the landing page closes itself, so setup is lined up first.
                    .onAppear { setup = .account }
            }
            if loading { LoadingScreen { withAnimation(calm ? nil : .easeOut(duration: 0.3)) { loading = false } }.transition(.opacity).zIndex(1) }
        }
        .environment(router)
        .environment(account)
        .environment(\.introPlaying, loading)
        .environment(\.bodyFigure, personal.records.profile?.figure ?? model.records.profile?.figure ?? .male)
        .font(.body)
        .tint(Palette.accent)
        .preferredColorScheme(appearance.colorScheme)
        .onOpenURL { url in if let route = WorkoutEntryRoute(url) { open(route) } }
        .onReceive(appDelegate.$openedRoute) { route in
            guard let route else { return }
            Task { @MainActor in
                guard appDelegate.openedRoute == route else { return }
                appDelegate.openedRoute = nil
                open(route)
            }
        }
        .onChange(of: scenePhase, initial: true) {
            PhoneWorkoutDevices.shared.setForeground(scenePhase == .active)
            account.setActive(scenePhase == .active)
            if scenePhase == .background { account.enterBackground() }
            if scenePhase == .active { reminders.refresh(records: personal.records, force: true) }
        }
        // Only a workout that began or ended just now, not one that came back with the app or the sample.
        .onChange(of: model.records.activeSession?.id) { old, new in
            func recent(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSinceNow) < 3 } ?? false }
            if new != nil { if recent(model.records.activeSession?.startedAt) { Haptics.play(.start) } }
            else if recent(model.records.sessions.first(where: { $0.id == old })?.completedAt) { Haptics.play(.success) }
        }
        .onChange(of: model.storageError) { if model.storageError != nil { Haptics.play(.error) } }
        .onChange(of: unit) { PhoneWorkoutDevices.shared.requestRefresh() }
        .onChange(of: personal.records) { reminders.refresh(records: personal.records); account.recordsChanged() }
        .onChange(of: account.question?.id) { if account.question != nil, welcomed || personal.records != TrainingRecords(), !showsSample, router.sheet == nil, !router.workoutOpen { router.sheet = .account } }
        .onChange(of: account.user?.id) { if account.user != nil, setup == .ready { setup = .account } }
        .onChange(of: hasData, initial: true) { setup = setup.settled(hasData: hasData) }
        .onChange(of: reminders.preferences) { reminders.refresh(records: personal.records) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            reminders.refresh(records: personal.records, force: true)
        }
    }

    /// Anything saved, not only a profile: someone can skip every profile question and still have a plan and workouts.
    private var hasData: Bool { personal.records != TrainingRecords() }

    private var setupShown: Bool {
        personal.isReady && setup.isShown(hasData: hasData, signedIn: account.user != nil,
            synced: account.settled && account.activity == .idle && account.question == nil, isSample: showsSample,
            busy: router.sheet != nil || router.workoutOpen || personal.records.activeSession != nil)
    }

    /// Leaves the landing page. With an account, setup waits for its data in case it already has a profile.
    private func enter() {
        welcomed = true
        if account.user == nil { setup = .ready }
    }

    private var app: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    Color.clear.frame(height: 0).id("top").accessibilityHidden(true)
                    screen.id(model.isSample)
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
                .frame(maxWidth: 590).frame(maxWidth: .infinity)
            }
            .onChange(of: router.tab) { proxy.scrollTo("top", anchor: .top) }
            .onChange(of: router.history) { proxy.scrollTo("top", anchor: .top) }
            .onChange(of: router.routines) { proxy.scrollTo("top", anchor: .top) }
            .onChange(of: showsSample) { proxy.scrollTo("top", anchor: .top) }
        }
        .onChange(of: router.sampleRequested) { if router.sampleRequested { router.sampleRequested = false; setSample(true) } }
        .safeAreaInset(edge: .top, spacing: 0) {
            MainHeader(tab: router.tab, isSample: showsSample, solid: opaque || systemOpaque, toggleSample: { setSample(!showsSample) },
                       toggleAppearance: { appearance = colorScheme == .dark ? .light : .dark })
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MainTabBar(tab: $router.tab, session: model.records.activeSession,
                       due: TodayPlan(model.records, on: WorkoutDate(Date())).due > 0, solid: opaque || systemOpaque, resume: { router.workoutOpen = true })
        }
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.text)
        .sheet(item: $router.sheet) { sheet($0).environment(router).environment(account).font(.body).preferredColorScheme(appearance.colorScheme) }
        // Waits for the sample lifter: opened early, the workout would find no session and close itself.
        .fullScreenCover(isPresented: Binding(get: { router.workoutOpen && !(showsSample && sampleModel == nil) }, set: { router.workoutOpen = $0 })) {
            WorkoutScreen(model: model, unit: unit).environment(router).environment(account).font(.body).preferredColorScheme(appearance.colorScheme)
        }
        .onAppear {
            // Load the sample lifter before checking for a workout, so an open sample workout comes back too.
            if showsSample, sampleModel == nil { setSample(true) }
            else if model.records.activeSession == nil { router.workoutOpen = false }
        }
        .alert("Local storage", isPresented: Binding(
            get: { model.storageError != nil && router.sheet == nil && !router.workoutOpen },
            set: { if !$0 { model.storageError = nil } }
        )) {
            Button("OK", role: .cancel) { model.storageError = nil }
        } message: { Text(model.storageError ?? "") }
    }

    @ViewBuilder private var screen: some View {
        switch router.tab {
        case .today: TodayScreen(model: model, unit: unit)
        case .dashboard: DashboardScreen(model: model, unit: unit)
        case .routines: RoutinesScreen(model: model, unit: unit)
        case .history: HistoryScreen(model: model, unit: unit)
        case .settings: SettingsScreen(model: model, appearance: $appearance, opaque: $opaque, unit: $unit, reminders: reminders,
                                       startSetup: { setup = .step(.units) })
        }
    }

    @ViewBuilder private func sheet(_ sheet: AppSheet) -> some View {
        switch sheet {
        case .bodyweight(let day): WeightSheet(model: model, day: day, unit: unit)
        case .readiness(let day): ReadinessSheet(model: model, day: day)
        case .exerciseLibrary(let muscle): ExerciseLibraryScreen(model: model, initialMuscle: muscle)
        case .routineEditor(let version): RoutineEditor(model: model, unit: unit, original: version)
        case .routineHistory(let id): RoutineHistorySheet(versions: model.records.versions(for: id), categories: model.records.routineCategories ?? [], unit: unit)
        case .schedule(let version): ScheduleWorkoutSheet(model: model, version: version)
        case .starterPlans: StarterPlansSheet(model: model)
        case .schedulePlanner: TrainingScheduleSheet(model: model)
        case .moveScheduled(let slot): ScheduleMoveSheet(model: model, slot: slot)
        case .progression(let id): ProgressionSheet(model: model, unit: unit, routineID: id)
        // Backups, restores and accounts always act on personal records, never on the sample lifter.
        case .portability: PortabilitySheet(model: personal, appearance: $appearance, opaque: $opaque, unit: $unit)
        case .account: AccountSheet(account: account, removed: { router.sheet = nil; router.tab = .today; welcomed = false })
        case .routineShare(let id): if let version = model.records.version(id) { RoutineSharePreview(version: version, unit: unit) }
        }
    }

    private func setSample(_ on: Bool) {
        let sample = on ? TrainingModel.sample(unit: unit) : nil
        if on { sampleModel = sample }
        showsSample = sample != nil
        router.scheduleDay = nil
        router.historyDay = nil
        router.historyLift = nil
        // Read the new model directly: state set above may not be readable until the next update.
        if (sample ?? personal).records.activeSession == nil { router.workoutOpen = false }
    }

    private func open(_ route: WorkoutEntryRoute) {
        if showsSample { setSample(false) }
        router.sheet = nil
        switch route {
        case .active, .start:
            router.tab = .today
            router.workoutOpen = personal.records.activeSession != nil
        case .scheduled(let date):
            router.workoutOpen = false
            router.scheduleDay = date
            router.showRoutines(.schedule)
        }
    }
}
