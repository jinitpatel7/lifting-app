import Foundation

/// What this device last agreed on with an account.
struct AccountLink: Codable, Equatable {
    let user: UUID
    var revision: Int
    var savedAt: Date?
    /// The shared records at that revision. A different value now means unsaved changes.
    var records: TrainingRecords
}

/// Data that was replaced by a choice the person made, kept on this device.
struct AccountCopy: Codable, Identifiable {
    struct Info: Codable, Identifiable, Equatable {
        enum Source: String, Codable { case device, account }
        let id: UUID
        var owner: UUID?
        let source: Source
        let date: Date
        let workouts: Int
    }
    var info: Info
    let backup: SetlineBackup
    var id: UUID { info.id }
}

struct AccountSummary: Equatable {
    let workouts: Int
    let routines: Int
    let latest: WorkoutDate?

    init(_ records: TrainingRecords?) {
        workouts = records?.sessions.count ?? 0
        routines = records?.currentRoutines.count ?? 0
        latest = records?.sessions.map(\.localDate).max()
    }

    init(workouts: Int, routines: Int = 0, latest: WorkoutDate?) { self.workouts = workouts; self.routines = routines; self.latest = latest }
}

/// A choice only the person can make.
struct AccountQuestion: Equatable, Identifiable {
    enum Kind: Equatable { case bothChanged, otherAccount }
    let kind: Kind
    let remote: RemoteSnapshot?
    let device: AccountSummary
    let account: AccountSummary
    var id: String { "\(kind)-\(remote?.revision ?? 0)" }
}

enum AccountSyncStep: Equatable {
    /// The two sides already match. Remember the revision.
    case adopt(revision: Int, savedAt: Date?)
    case push(expected: Int)
    case pull(RemoteSnapshot)
    case ask(AccountQuestion.Kind, RemoteSnapshot?)
    /// The account's data is needed before deciding.
    case fetch
}

enum AccountSync {
    /// The part of the records an account holds. Photo links and Watch state only mean something on this iPhone.
    static func shared(_ records: TrainingRecords) -> TrainingRecords {
        var copy = records
        copy.clearCompanionState()
        copy.photos = []
        return copy
    }

    /// Whether there is anything a person would miss. Settings alone do not count.
    static func isBlank(_ records: TrainingRecords) -> Bool {
        let core: [Int] = [records.equipment.count, records.exercises.count, records.routines.count, records.routineVersions.count,
                           records.sessions.count, records.schedule.count, records.programBlocks.count, records.bodyweightEntries.count, records.readiness.count]
        let extra: [Int?] = [records.exercisePreferences?.count, records.routineCategories?.count, records.weekdayRules?.count,
                             records.rotations?.count, records.progressionRules?.count, records.goals?.count]
        return core.allSatisfy { $0 == 0 } && extra.allSatisfy { ($0 ?? 0) == 0 } && records.profile?.isEmpty ?? true
    }

    /// Decides what to do. `local` must already be `shared`. Nothing here overwrites unseen data on either side.
    static func step(user: UUID, link: AccountLink?, local: TrainingRecords, remote: RemoteState) -> AccountSyncStep {
        let blank = isBlank(local)
        if let link, link.user != user, !blank {
            if case .changed(let snapshot) = remote { return .ask(.otherAccount, snapshot) }
            return .ask(.otherAccount, nil)
        }
        let link = link?.user == user ? link : nil
        let edited = link.map { $0.records != local } ?? !blank
        switch remote {
        case .missing:
            return blank ? .adopt(revision: 0, savedAt: nil) : .push(expected: 0)
        case .unchanged(let revision, let savedAt):
            // Records that vanished from this iPhone must not empty the account.
            if edited, blank { return .fetch }
            return edited ? .push(expected: revision) : .adopt(revision: revision, savedAt: savedAt)
        case .changed(let snapshot):
            let theirs = shared(snapshot.backup.payload.records)
            if theirs == local { return .adopt(revision: snapshot.revision, savedAt: snapshot.savedAt) }
            // An account with nothing in it cannot lose anything, and neither can an empty phone that was never linked.
            if isBlank(theirs), !blank { return link == nil ? .push(expected: snapshot.revision) : .ask(.bothChanged, snapshot) }
            return edited ? .ask(.bothChanged, snapshot) : .pull(snapshot)
        }
    }

    /// The account's records with this iPhone's photo links kept. If a workout is gone, its photos stay on their day.
    static func merged(_ incoming: TrainingRecords, keepingPhotosFrom local: TrainingRecords) -> TrainingRecords {
        var copy = shared(incoming)
        let sessions = Set(copy.sessions.map(\.id)), weights = Set(copy.bodyweightEntries.map(\.id))
        copy.photos = local.photos.compactMap { photo in
            switch photo.subject {
            case .session(let id) where !sessions.contains(id):
                guard photo.localDate != nil else { return nil }
                var moved = photo
                moved.subject = nil
                return moved
            case .bodyweight(let id) where !weights.contains(id): return nil
            default: return photo
            }
        }
        return copy
    }
}

/// The link and replaced copies, in a folder beside the training data.
@MainActor
final class AccountFolder {
    static let copyLimit = 10
    private let directory: URL
    private var cached: AccountLink??

    init(directory: URL) { self.directory = directory }

    private var linkFile: URL { directory.appendingPathComponent("Link.json") }

    func link() throws -> AccountLink? {
        if let cached { return cached }
        let value = try read(linkFile).map { try JSONDecoder().decode(AccountLink.self, from: $0) }
        cached = .some(value)
        return value
    }

    func setLink(_ link: AccountLink?) throws {
        if let link { try write(JSONEncoder().encode(link), to: linkFile) }
        else if FileManager.default.fileExists(atPath: linkFile.path) { try FileManager.default.removeItem(at: linkFile) }
        cached = .some(link)
    }

    func keep(_ copy: AccountCopy) throws {
        try write(JSONEncoder().encode(copy), to: file(copy.id))
        for old in copies(for: copy.info.owner).dropFirst(Self.copyLimit) { remove(old.id) }
    }

    /// Newest first. Copies that belong to another account are left out.
    func copies(for owner: UUID?) -> [AccountCopy.Info] { all().filter { $0.owner == nil || $0.owner == owner }.sorted { $0.date > $1.date } }

    func copy(_ id: UUID) throws -> AccountCopy {
        guard let data = try read(file(id)) else { throw CocoaError(.fileNoSuchFile) }
        return try JSONDecoder().decode(AccountCopy.self, from: data)
    }

    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }

    /// After an account is deleted its copies belong to nobody, so they stay visible here.
    func releaseCopies(of owner: UUID) {
        for info in all() where info.owner == owner {
            guard var copy = try? copy(info.id) else { continue }
            copy.info.owner = nil
            try? write(JSONEncoder().encode(copy), to: file(info.id))
        }
    }

    private func all() -> [AccountCopy.Info] {
        struct Header: Decodable { let info: AccountCopy.Info }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("Copy-") }.compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Header.self, from: $0).info }
        }
    }

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent("Copy-\(id.uuidString).json") }

    private func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}

/// The training data on this device. The sample lifter never conforms.
@MainActor
protocol AccountLocalData: AnyObject {
    /// Nil when storage could not be read. Nothing is synced then.
    var accountRecords: TrainingRecords? { get }
    var accountSettings: BackupDisplaySettings { get }
    /// `settings` is set only when an empty device takes on an account.
    func replaceAccountRecords(_ backup: SetlineBackup, settings: BackupDisplaySettings?) throws
}

enum AccountSyncResult: Equatable {
    case upToDate(Date?)
    case pulled(Date?)
    /// An open workout is never touched. Syncing resumes when it ends.
    case waitingForWorkout
    case ask(AccountQuestion)
}

/// Runs one sync at a time. The caller must not overlap calls.
@MainActor
final class AccountSyncEngine {
    enum Failure: Error, LocalizedError {
        case storage
        var errorDescription: String? { "Biggz can't read its data on this iPhone." }
    }
    private let client: SupabaseClient
    let folder: AccountFolder
    private let local: AccountLocalData

    init(client: SupabaseClient, folder: AccountFolder, local: AccountLocalData) {
        self.client = client; self.folder = folder; self.local = local
    }

    func restoreSession() async throws -> AccountUser? { try await client.restore() }

    func sync(user: UUID) async throws -> AccountSyncResult {
        var needsPayload = false
        for _ in 0..<3 {
            guard try records().activeSession == nil else { return .waitingForWorkout }
            let link = try folder.link()
            let remote = try await client.snapshot(for: user, known: link?.user == user && !needsPayload ? link?.revision : nil)
            // The person may have kept logging while the request ran.
            let current = try records()
            guard current.activeSession == nil else { return .waitingForWorkout }
            let shared = AccountSync.shared(current)
            switch AccountSync.step(user: user, link: link, local: shared, remote: remote) {
            case .adopt(let revision, let savedAt):
                let next = AccountLink(user: user, revision: revision, savedAt: savedAt, records: shared)
                if next != link { try folder.setLink(next) }
                return .upToDate(savedAt)
            case .push(let expected):
                do { return .upToDate(try await push(shared, expected: expected, user: user)) }
                catch SupabaseError.stale { continue }
            case .fetch: needsPayload = true
            case .pull(let snapshot):
                try apply(snapshot, user: user, over: current, keepsPhotos: true)
                return .pulled(snapshot.savedAt)
            case .ask(let kind, let snapshot):
                return .ask(AccountQuestion(kind: kind, remote: snapshot, device: AccountSummary(current), account: AccountSummary(snapshot?.backup.payload.records)))
            }
        }
        throw SupabaseError.stale
    }

    /// Carries out the person's choice. Whatever loses is copied to this device first, and nothing is replaced if that copy fails.
    func resolve(_ question: AccountQuestion, keep source: AccountCopy.Info.Source, user: UUID) async throws -> AccountSyncResult {
        let current = try records()
        guard current.activeSession == nil else { return .waitingForWorkout }
        let link = try folder.link()
        switch source {
        case .device:
            guard question.kind == .bothChanged, let remote = question.remote else { return try await sync(user: user) }
            try copy(remote.backup, source: .account, owner: user)
            do { return .upToDate(try await push(AccountSync.shared(current), expected: remote.revision, user: user)) }
            catch SupabaseError.stale { return try await sync(user: user) }
        case .account:
            try copy(backup(current, photos: true), source: .device, owner: link?.user ?? (question.kind == .bothChanged ? user : nil))
            if let remote = question.remote {
                try apply(remote, user: user, over: current, keepsPhotos: question.kind == .bothChanged)
                return .pulled(remote.savedAt)
            }
            try erase()
            // Revision -1 matches nothing, so the next sync looks at the account again.
            try folder.setLink(AccountLink(user: user, revision: -1, savedAt: nil, records: TrainingRecords()))
            return try await sync(user: user)
        }
    }

    /// Puts a kept copy back. What it replaces is copied first.
    func restore(_ id: UUID, user: UUID?) throws {
        let current = try records(), saved = try folder.copy(id)
        guard current.activeSession == nil else { throw TrainingDataError.activeSessionExists }
        try SetlineBackup.validate(saved.backup.payload.records)
        if !AccountSync.isBlank(current) { try copy(backup(current, photos: true), source: .device, owner: user) }
        try local.replaceAccountRecords(saved.backup, settings: nil)
    }

    func hasUnsavedChanges(user: UUID) throws -> Bool {
        let shared = AccountSync.shared(try records())
        guard let link = try folder.link(), link.user == user else { return !AccountSync.isBlank(shared) }
        return link.records != shared
    }

    /// Removes this account's data from the device.
    func removeDeviceData(user: UUID) throws {
        guard try records().activeSession == nil else { throw TrainingDataError.activeSessionExists }
        try erase()
        for info in folder.copies(for: user) { folder.remove(info.id) }
        try folder.setLink(nil)
    }

    /// Keeps the data here after its account is gone.
    func release(user: UUID) throws {
        folder.releaseCopies(of: user)
        try folder.setLink(nil)
    }

    private func records() throws -> TrainingRecords {
        guard let records = local.accountRecords else { throw Failure.storage }
        return records
    }

    private func backup(_ records: TrainingRecords, photos: Bool) throws -> SetlineBackup {
        try SetlineBackup.make(records, settings: local.accountSettings, options: BackupOptions(photos: photos, profile: true))
    }

    private func push(_ shared: TrainingRecords, expected: Int, user: UUID) async throws -> Date {
        let saved = try await client.save(backup(shared, photos: false), expected: expected, for: user)
        try folder.setLink(AccountLink(user: user, revision: saved.revision, savedAt: saved.savedAt, records: shared))
        return saved.savedAt
    }

    private func apply(_ snapshot: RemoteSnapshot, user: UUID, over current: TrainingRecords, keepsPhotos: Bool) throws {
        let settings = snapshot.backup.payload.settings
        let merged = AccountSync.merged(snapshot.backup.payload.records, keepingPhotosFrom: keepsPhotos ? current : TrainingRecords())
        try local.replaceAccountRecords(try SetlineBackup.make(merged, settings: settings, options: BackupOptions(photos: true, profile: true)),
                                        settings: AccountSync.isBlank(current) ? settings : nil)
        try folder.setLink(AccountLink(user: user, revision: snapshot.revision, savedAt: snapshot.savedAt, records: AccountSync.shared(try records())))
    }

    private func erase() throws { try local.replaceAccountRecords(backup(TrainingRecords(), photos: false), settings: nil) }

    private func copy(_ backup: SetlineBackup, source: AccountCopy.Info.Source, owner: UUID?) throws {
        try folder.keep(AccountCopy(info: .init(id: UUID(), owner: owner, source: source, date: Date(), workouts: backup.payload.records.sessions.count), backup: backup))
    }
}
