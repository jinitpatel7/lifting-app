import Observation
import SwiftUI
import UIKit

extension TrainingModel: AccountLocalData {
    var accountRecords: TrainingRecords? { isReady && !isSample ? records : nil }

    var accountSettings: BackupDisplaySettings {
        let defaults = UserDefaults.standard
        return BackupDisplaySettings(appearance: (defaults.string(forKey: "appearance") ?? Appearance.dark.rawValue).lowercased(),
                                     opaque: defaults.bool(forKey: "reduceTransparency"),
                                     unit: defaults.string(forKey: "weightUnit").flatMap(WeightUnit.init(rawValue:)) ?? .standard)
    }

    func replaceAccountRecords(_ backup: SetlineBackup, settings: BackupDisplaySettings?) throws {
        guard !isSample, updateUserData({ try $0.restoreBackup(backup) }) else {
            let reason = storageError
            storageError = nil
            throw TrainingDataError.invalidRecord(reason ?? "Setline couldn't save the account's data on this iPhone.")
        }
        guard let settings else { return }
        let defaults = UserDefaults.standard
        if let appearance = Appearance.allCases.first(where: { $0.rawValue.lowercased() == settings.appearance }) { defaults.set(appearance.rawValue, forKey: "appearance") }
        defaults.set(settings.opaque, forKey: "reduceTransparency")
        defaults.set(settings.unit.rawValue, forKey: "weightUnit")
    }
}

/// The signed-in account and its saving. Always works on personal records, never the sample lifter.
@MainActor @Observable
final class AccountModel {
    enum Activity: Equatable { case idle, saving, waitingForWorkout, offline, failed(String) }
    enum Problem: LocalizedError {
        case unsaved, workoutOpen
        var errorDescription: String? {
            switch self {
            case .unsaved: "Your latest changes aren't saved to your account."
            case .workoutOpen: "Finish your workout first."
            }
        }
    }

    private(set) var isConfigured: Bool
    private(set) var user: AccountUser?
    private(set) var activity = Activity.idle
    private(set) var savedAt: Date?
    private(set) var question: AccountQuestion?
    private(set) var copies: [AccountCopy.Info] = []
    /// The session ended without signing out here.
    private(set) var needsSignIn = false
    /// The first sync after signing in has finished, whatever its result.
    private(set) var settled = false

    @ObservationIgnored let client: SupabaseClient?
    @ObservationIgnored private let engine: AccountSyncEngine?
    @ObservationIgnored private let model: TrainingModel
    @ObservationIgnored private var restored = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var queued = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var lane: Task<Void, Never>?

    convenience init(model: TrainingModel) {
        self.init(model: model, client: SupabaseConfig(bundle: .main).map { SupabaseClient(config: $0, vault: AccountKeychain(account: $0.url.host ?? "")) })
    }

    init(model: TrainingModel, client: SupabaseClient?) {
        self.model = model
        isConfigured = client != nil
        if let client, let directory = try? TrainingFiles.applicationSupport().directory {
            self.client = client
            engine = AccountSyncEngine(client: client, folder: AccountFolder(directory: directory.appendingPathComponent("Account", isDirectory: true)), local: model)
        } else { self.client = nil; engine = nil; isConfigured = false }
        #if DEBUG
        demo()
        #endif
    }

    var workoutOpen: Bool { model.records.activeSession != nil }

    // MARK: App events

    func setActive(_ active: Bool) {
        self.active = active
        guard active, let client else { return }
        if restored { requestSync(after: 0); return }
        Task {
            // Keychain items outlive the app. A new install must not inherit the last one's session.
            if !UserDefaults.standard.bool(forKey: "accountInstalled") {
                await client.signOut()
                UserDefaults.standard.set(true, forKey: "accountInstalled")
            }
            guard let found = try? await client.restore() else { return }
            restored = true
            if user == nil { user = found }
            await sync()
        }
    }

    func enterBackground() {
        guard user != nil, question == nil, let engine else { return }
        pending?.cancel()
        guard let user, (try? engine.hasUnsavedChanges(user: user.id)) == true else { return }
        let application = UIApplication.shared
        var token = UIBackgroundTaskIdentifier.invalid
        token = application.beginBackgroundTask { application.endBackgroundTask(token); token = .invalid }
        Task {
            await sync()
            if token != .invalid { application.endBackgroundTask(token) }
        }
    }

    /// Saves a few seconds after the last change, so logging a workout or typing sends one request.
    func recordsChanged() { if user != nil, question == nil { requestSync(after: 5) } }

    private func requestSync(after seconds: Double) {
        guard user != nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            // Detached from `pending`, so the next change cannot cancel a save that has started.
            Task { await self?.sync() }
        }
    }

    // MARK: Saving

    func sync() async {
        guard user != nil, engine != nil, !queued else { return }
        queued = true
        try? await exclusive { [self] in
            queued = false
            guard let user, let engine else { return }
            await run { try await engine.sync(user: user.id) }
        }
    }

    func answer(_ question: AccountQuestion, keep source: AccountCopy.Info.Source) async {
        try? await exclusive { [self] in
            guard let user, let engine else { return }
            await run { try await engine.resolve(question, keep: source, user: user.id) }
        }
        await sync()
    }

    private func run(_ work: () async throws -> AccountSyncResult) async {
        activity = .saving
        do {
            let result = try await work()
            question = nil
            activity = .idle
            switch result {
            case .upToDate(let date), .pulled(let date): savedAt = date
            case .waitingForWorkout: activity = .waitingForWorkout
            case .ask(let asked): question = asked
            }
        } catch SupabaseError.expired, SupabaseError.signedOut {
            leave()
            needsSignIn = true
        } catch {
            let offline = error as? SupabaseError == .offline
            activity = offline ? .offline : .failed(error.localizedDescription)
            if active { requestSync(after: 60) }
        }
        settled = true
        refreshCopies()
    }

    /// Account work runs one piece at a time, in order.
    private func exclusive<T>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = lane
        let task = Task { @MainActor in await previous?.value; return try await work() }
        lane = Task { _ = try? await task.value }
        return try await task.value
    }

    // MARK: Account

    func signedIn(_ user: AccountUser) async {
        settled = false
        needsSignIn = false
        restored = true
        self.user = user
        await sync()
    }

    func updated(_ user: AccountUser) { if self.user?.id == user.id { self.user = user } }

    /// Removing data first saves it. `.unsaved` means it could not, and `force` goes ahead anyway.
    func signOut(removingData: Bool, force: Bool = false) async throws {
        if removingData {
            if workoutOpen { throw Problem.workoutOpen }
            if !force { await sync() }
        }
        try await exclusive { [self] in
            guard let user, let engine, let client else { return }
            if removingData {
                let unsaved = try question != nil || engine.hasUnsavedChanges(user: user.id)
                if unsaved, !force { throw Problem.unsaved }
                try engine.removeDeviceData(user: user.id)
            }
            await client.signOut()
            leave()
        }
    }

    /// Backs out of signing in when this iPhone holds someone else's data.
    func cancelSignIn() async {
        await client?.signOut()
        leave()
    }

    func deleteAccount(removingData: Bool) async throws {
        if removingData, workoutOpen { throw Problem.workoutOpen }
        try await exclusive { [self] in
            guard let user, let engine, let client else { return }
            do { try await client.deleteAccount() }
            catch SupabaseError.expired, SupabaseError.signedOut { leave(); needsSignIn = true; throw SupabaseError.expired }
            leave()
            if removingData, model.records.activeSession == nil { try engine.removeDeviceData(user: user.id) } else { try engine.release(user: user.id) }
        }
    }

    func restore(_ copy: AccountCopy.Info) throws {
        guard let engine else { return }
        try engine.restore(copy.id, user: user?.id ?? engine.folder.link()?.user)
        refreshCopies()
        requestSync(after: 1)
    }

    func removeCopy(_ copy: AccountCopy.Info) {
        engine?.folder.remove(copy.id)
        refreshCopies()
    }

    func refreshCopies() {
        guard let engine else { return }
        copies = engine.folder.copies(for: user?.id ?? (try? engine.folder.link())?.user)
    }

    private func leave() {
        pending?.cancel()
        user = nil
        question = nil
        savedAt = nil
        activity = .idle
        settled = false
        copies = []
    }

    #if DEBUG
    /// Launch argument for screenshots without a service: -accountDemo ready|signedIn|saving|offline|error|expired|waiting|conflict|switch
    private func demo() {
        guard engine == nil, let state = UserDefaults.standard.string(forKey: "accountDemo") else { return }
        isConfigured = true
        needsSignIn = state == "expired"
        guard !["ready", "expired"].contains(state) else { return }
        user = AccountUser(id: UUID(), email: "lifter@example.com", phone: state == "offline" ? nil : "+15555550123")
        savedAt = Date().addingTimeInterval(-420)
        settled = true
        switch state {
        case "saving": activity = .saving
        case "offline": activity = .offline
        case "error": activity = .failed("Something went wrong. Try again.")
        case "waiting": activity = .waitingForWorkout
        case "conflict", "switch":
            question = AccountQuestion(kind: state == "switch" ? .otherAccount : .bothChanged, remote: nil, device: AccountSummary(workouts: 128, latest: WorkoutDate(Date())),
                                       account: AccountSummary(workouts: 124, latest: WorkoutDate(Date().addingTimeInterval(-86_400 * 3))))
        default: copies = [.init(id: UUID(), owner: nil, source: .device, date: Date().addingTimeInterval(-90_000), workouts: 126)]
        }
    }
    #endif
}
