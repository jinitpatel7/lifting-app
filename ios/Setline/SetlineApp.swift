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
        .onChange(of: unit) { PhoneWorkoutDevices.shared.requestRefresh() }
        .onChange(of: personal.records) { reminders.refresh(records: personal.records); account.recordsChanged() }
        .onChange(of: account.question?.id) { if account.question != nil, welcomed || personal.records != TrainingRecords(), !showsSample, router.sheet == nil, !router.workoutOpen { router.sheet = .account } }
        .onChange(of: account.user?.id) { if account.user != nil, setup == .ready { setup = .account } }
        .onChange(of: personal.records.profile != nil, initial: true) { setup = setup.settled(hasProfile: personal.records.profile != nil) }
        .onChange(of: reminders.preferences) { reminders.refresh(records: personal.records) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            reminders.refresh(records: personal.records, force: true)
        }
    }

    private var setupShown: Bool {
        personal.isReady && setup.isShown(hasProfile: personal.records.profile != nil, signedIn: account.user != nil,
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
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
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
        case .active:
            router.tab = .today
            router.workoutOpen = personal.records.activeSession != nil
        case .scheduled(let date):
            router.workoutOpen = false
            router.scheduleDay = date
            router.showRoutines(.schedule)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "dumbbell.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Palette.action, in: RoundedRectangle(cornerRadius: panelRadius)).accessibilityHidden(true)
            Text("Setline").font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
            Button { setSample(!showsSample) } label: {
                HStack(spacing: 6) {
                    Circle().fill(showsSample ? Palette.accent : Palette.line).frame(width: 6, height: 6)
                    Text(showsSample ? "Leave sample" : "Sample data").lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .font(.caption.weight(.medium)).foregroundStyle(Palette.purple)
                .padding(.horizontal, 10).frame(minHeight: 32).background(Palette.lavender, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(showsSample ? "Leave sample data" : "View sample data")
            Button { appearance = colorScheme == .dark ? .light : .dark } label: {
                Image(systemName: colorScheme == .dark ? "sun.max" : "moon").font(.system(size: 16, weight: .medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(colorScheme == .dark ? "Switch to light appearance" : "Switch to dark appearance")
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 3)
        .frame(maxWidth: 590).frame(maxWidth: .infinity)
        .background { bar.ignoresSafeArea(edges: .top) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private var bar: some View {
        Rectangle().fill(Palette.background.opacity(opaque || systemOpaque ? 1 : 0.75)).background { if !(opaque || systemOpaque) { Rectangle().fill(.ultraThinMaterial) } }
    }

    private var dock: some View {
        VStack(spacing: 0) {
            if let session = model.records.activeSession { ActiveWorkoutBar(session: session) { router.workoutOpen = true } }
            HStack(spacing: 0) {
                ForEach(MainTab.allCases) { tab in
                    let selected = tab == router.tab
                    Button { router.tab = tab } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon).font(.system(size: 18, weight: .medium)).frame(height: 22).accessibilityHidden(true)
                            Text(tab.rawValue).font(.caption2.weight(selected ? .medium : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(selected ? Palette.purple : Palette.muted)
                        .overlay(alignment: .top) { Rectangle().fill(selected ? Palette.accent : .clear).frame(height: 2) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: 590)
            .accessibilityElement(children: .contain).accessibilityLabel("Main navigation")
        }
        .frame(maxWidth: .infinity)
        .background { bar.ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// The minimized workout above the tabs.
private struct ActiveWorkoutBar: View {
    let session: WorkoutSession
    let resume: () -> Void

    var body: some View {
        let rows = session.workoutLog?.exercises.flatMap(\.rows) ?? []
        let done = rows.filter { $0.status == .completed }.count
        Button(action: resume) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.plan.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(status(at: context.date, done: done, total: rows.count)).font(.caption).monospacedDigit().opacity(0.85)
                    }
                }
                Spacer(minLength: 6)
                Label("Resume", systemImage: "chevron.up").font(.footnote.weight(.medium))
            }
            .padding(.horizontal, 16).frame(maxWidth: 590, minHeight: 52).frame(maxWidth: .infinity)
            .foregroundStyle(.white).background(Palette.action)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { Rectangle().fill(.white.opacity(0.85)).frame(width: rows.isEmpty ? 0 : $0.size.width * Double(done) / Double(rows.count)) }.frame(height: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Resume workout")
    }

    private func status(at date: Date, done: Int, total: Int) -> String {
        let log = session.workoutLog, times = session.workoutTimes(at: date, clock: log?.clock)
        let sets = "\(done) of \(total) sets"
        if log?.clock?.pausedAt != nil { return "Paused · \(sets)" }
        if let rest = log?.rest {
            let left = rest.remaining(active: times.active)
            return (left == 0 ? "Rest done" : "Rest \(workoutClockText(left))") + " · \(sets)"
        }
        return "\(workoutClockText(Int(times.active))) · \(sets)"
    }
}
