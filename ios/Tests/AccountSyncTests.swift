import Foundation
import XCTest
@testable import SetlineData

/// The account service's snapshot table, with the same revision rule as the migration.
private final class FakeAccount: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [String: (revision: Int, payload: Any)] = [:]
    var offline = false
    var beforeSave: (() -> Void)?

    func put(_ backup: SetlineBackup, user: UUID, revision: Int) throws {
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(backup))
        lock.withLock { rows[user.uuidString.lowercased()] = (revision, payload) }
    }
    func revision(_ user: UUID) -> Int? { lock.withLock { rows[user.uuidString.lowercased()]?.revision } }
    func backup(_ user: UUID) throws -> SetlineBackup {
        let payload = try XCTUnwrap(lock.withLock { rows[user.uuidString.lowercased()]?.payload })
        return try SetlineBackup.read(JSONSerialization.data(withJSONObject: payload))
    }

    func reply(_ call: StubNetwork.Call, signedIn user: UUID) -> StubNetwork.Reply {
        if offline { return .offline }
        let date = "2026-03-01T10:00:00.5+00:00", key = user.uuidString.lowercased()
        if call.path.hasSuffix("save_training_snapshot") {
            let action = beforeSave; beforeSave = nil; action?()
            let expected = call.body["expected_revision"] as? Int ?? -1
            return lock.withLock {
                guard (rows[key]?.revision ?? 0) == expected else { return .json(409, "{\"code\":\"PT409\",\"message\":\"stale_revision\"}") }
                rows[key] = (expected + 1, call.body["new_payload"]!)
                return .json(200, "{\"revision\":\(expected + 1),\"updated_at\":\"\(date)\"}")
            }
        }
        XCTAssertEqual(call.query["user_id"], "eq." + key)
        guard let row = lock.withLock({ rows[key] }) else { return .json(200, "[]") }
        var value: [String: Any] = ["revision": row.revision, "updated_at": date]
        if call.query["select"]?.contains("payload") == true { value["payload"] = row.payload }
        return .json(200, String(decoding: try! JSONSerialization.data(withJSONObject: [value]), as: UTF8.self))
    }
}

@MainActor
private final class Phone: AccountLocalData {
    let repository: TrainingRepository
    let directory: URL
    var unit = WeightUnit.lb
    var broken = false
    let engine: () -> AccountSyncEngine
    private final class Box { weak var phone: Phone? }

    init(user: UUID, account: FakeAccount) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("setline-account-\(UUID())")
        self.directory = directory
        repository = try TrainingRepository(files: TrainingFiles(directory: directory))
        let box = Box()
        engine = {
            let client = SupabaseClient(config: stubConfig, vault: MemoryVault(storedSession(user: user)), network: StubNetwork.configuration)
            return AccountSyncEngine(client: client, folder: AccountFolder(directory: directory.appendingPathComponent("Account")), local: box.phone!)
        }
        box.phone = self
        StubNetwork.start { account.reply($0, signedIn: user) }
    }

    var accountRecords: TrainingRecords? { broken ? nil : repository.records }
    var accountSettings: BackupDisplaySettings { BackupDisplaySettings(appearance: "dark", opaque: false, unit: unit) }
    func replaceAccountRecords(_ backup: SetlineBackup, settings: BackupDisplaySettings?) throws {
        try repository.restoreBackup(backup)
        if let settings { unit = settings.unit }
    }

    func weigh(_ kilograms: Double, _ day: String) throws { try repository.saveBodyweight(Mass(kilograms)!, on: WorkoutDate(day)!) }
    var weights: [Double] { repository.records.bodyweightEntries.map(\.mass.kilograms).sorted() }
    func sync(_ user: UUID = stubUser) async throws -> AccountSyncResult {
        let engine = engine(); _ = try await engine.restoreSession()
        return try await engine.sync(user: user)
    }
    func answer(_ question: AccountQuestion, _ source: AccountCopy.Info.Source, _ user: UUID = stubUser) async throws -> AccountSyncResult {
        let engine = engine(); _ = try await engine.restoreSession()
        return try await engine.resolve(question, keep: source, user: user)
    }
    func link() throws -> AccountLink? { try engine().folder.link() }
    func copies(_ owner: UUID? = stubUser) -> [AccountCopy.Info] { engine().folder.copies(for: owner) }
}

private func makeBackup(_ weights: [(Double, String)], unit: WeightUnit = .kg) throws -> SetlineBackup {
    var records = TrainingRecords()
    records.bodyweightEntries = weights.map { BodyweightEntry(localDate: WorkoutDate($0.1)!, createdAt: Date(timeIntervalSince1970: 0.1), updatedAt: Date(timeIntervalSince1970: 0.1), mass: Mass($0.0)!) }
    return try SetlineBackup.make(records, settings: BackupDisplaySettings(appearance: "dark", opaque: false, unit: unit), options: BackupOptions())
}

final class AccountSyncTests: XCTestCase {
    @MainActor private func phone(_ account: FakeAccount, user: UUID = stubUser) throws -> Phone {
        let phone = try Phone(user: user, account: account)
        addTeardownBlock { try? FileManager.default.removeItem(at: phone.directory) }
        return phone
    }

    @MainActor private func question(_ result: AccountSyncResult, line: UInt = #line) throws -> AccountQuestion {
        guard case .ask(let question) = result else { XCTFail("Expected a question, got \(result)", line: line); throw CocoaError(.featureUnsupported) }
        return question
    }

    @MainActor private func expect(_ kind: AccountQuestion.Kind, _ result: AccountSyncResult, line: UInt = #line) throws {
        XCTAssertEqual(try question(result, line: line).kind, kind, line: line)
    }

    @MainActor func testFirstSignInUploadsThenSavesOnlyChanges() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80.1, "2026-01-01")
        _ = try await phone.sync()
        XCTAssertEqual(account.revision(stubUser), 1)
        _ = try await phone.sync()
        XCTAssertEqual(account.revision(stubUser), 1)
        try phone.weigh(81.3, "2026-01-02")
        _ = try await phone.sync()
        XCTAssertEqual(account.revision(stubUser), 2)
        XCTAssertEqual(try account.backup(stubUser).payload.records.bodyweightEntries.count, 2)
        XCTAssertEqual(try phone.link()?.revision, 2)
    }

    @MainActor func testProfileTravelsWithTheAccount() async throws {
        let account = FakeAccount(), first = try phone(account)
        let profile = TrainerProfile(sex: .female, birthDate: WorkoutDate("1990-06-15"), heightCentimeters: 170)
        try first.repository.updateProfile { $0 = profile }
        // A profile alone is worth saving, and is never replaced without asking.
        XCTAssertFalse(AccountSync.isBlank(first.repository.records))
        _ = try await first.sync()
        XCTAssertEqual(try account.backup(stubUser).payload.records.profile, profile)
        let second = try phone(account)
        guard case .pulled = try await second.sync() else { return XCTFail("Expected the account's data") }
        XCTAssertEqual(second.repository.records.profile, profile)
        let third = try phone(account)
        try third.repository.updateProfile { $0.sex = .male }
        let asked = try question(try await third.sync())
        XCTAssertEqual(asked.kind, .bothChanged)
        _ = try await third.answer(asked, .account)
        XCTAssertEqual(third.repository.records.profile, profile)
        let copy = try XCTUnwrap(third.copies().first)
        XCTAssertEqual(try third.engine().folder.copy(copy.id).backup.payload.records.profile?.sex, .male)
    }

    @MainActor func testEmptyPhoneTakesTheAccountAndItsUnits() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try account.put(makeBackup([(70, "2026-01-01")], unit: .kg), user: stubUser, revision: 4)
        guard case .pulled = try await phone.sync() else { return XCTFail("Expected the account's data") }
        XCTAssertEqual(phone.weights, [70]); XCTAssertEqual(phone.unit, .kg); XCTAssertTrue(phone.copies().isEmpty)
        // A later pull brings data but leaves this phone's display settings alone.
        phone.unit = .lb
        try account.put(makeBackup([(70, "2026-01-01"), (71, "2026-01-02")], unit: .kg), user: stubUser, revision: 5)
        _ = try await phone.sync()
        XCTAssertEqual(phone.weights, [70, 71]); XCTAssertEqual(phone.unit, .lb)
    }

    @MainActor func testBothChangedAsksAndKeepsTheLosingSide() async throws {
        for source in [AccountCopy.Info.Source.device, .account] {
            let account = FakeAccount(), phone = try phone(account)
            try phone.weigh(80, "2026-01-01")
            _ = try await phone.sync()
            try phone.weigh(81, "2026-01-02")
            try account.put(makeBackup([(80, "2026-01-01"), (99, "2026-01-03")]), user: stubUser, revision: 2)
            let question = try question(await phone.sync())
            XCTAssertEqual(question.kind, .bothChanged)
            XCTAssertEqual(phone.weights, [80, 81]); XCTAssertEqual(account.revision(stubUser), 2)
            _ = try await phone.answer(question, source)
            let kept: [Double] = source == .device ? [80, 81] : [80, 99], lost: [Double] = source == .device ? [80, 99] : [80, 81]
            XCTAssertEqual(phone.weights, kept)
            let copy = try XCTUnwrap(phone.copies().first)
            XCTAssertEqual(copy.source, source == .device ? .account : .device)
            XCTAssertEqual(try phone.engine().folder.copy(copy.id).backup.payload.records.bodyweightEntries.map(\.mass.kilograms).sorted(), lost)
            guard case .upToDate = try await phone.sync() else { return XCTFail("Should be settled") }
            XCTAssertEqual(try account.backup(stubUser).payload.records.bodyweightEntries.map(\.mass.kilograms).sorted(), kept)
            // The copy can be put back, and what it replaces is copied too.
            try phone.engine().restore(copy.id, user: stubUser)
            XCTAssertEqual(phone.weights, lost); XCTAssertEqual(phone.copies().count, 2)
        }
    }

    @MainActor func testFirstSignInWithDataOnBothSidesAsks() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        try account.put(makeBackup([(70, "2026-01-01")]), user: stubUser, revision: 3)
        try expect(.bothChanged, await phone.sync())
        XCTAssertEqual(phone.weights, [80]); XCTAssertEqual(account.revision(stubUser), 3); XCTAssertNil(try phone.link())
    }

    @MainActor func testASaveThatLosesTheRaceAsksInsteadOfOverwriting() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        _ = try await phone.sync()
        try phone.weigh(81, "2026-01-02")
        account.beforeSave = { try? account.put(makeBackup([(60, "2026-01-05")]), user: stubUser, revision: 2) }
        try expect(.bothChanged, await phone.sync())
        XCTAssertEqual(try account.backup(stubUser).payload.records.bodyweightEntries.map(\.mass.kilograms), [60])
    }

    @MainActor func testAnotherAccountNeverMixesData() async throws {
        let account = FakeAccount(), first = try phone(account)
        try first.weigh(80, "2026-01-01")
        _ = try await first.sync()
        try first.weigh(81, "2026-01-02")
        StubNetwork.start { account.reply($0, signedIn: otherUser) }
        let engine = AccountSyncEngine(client: SupabaseClient(config: stubConfig, vault: MemoryVault(storedSession(user: otherUser)), network: StubNetwork.configuration),
                                       folder: AccountFolder(directory: first.directory.appendingPathComponent("Account")), local: first)
        _ = try await engine.restoreSession()
        let question = try question(await engine.sync(user: otherUser))
        XCTAssertEqual(question.kind, .otherAccount)
        XCTAssertNil(account.revision(otherUser)); XCTAssertEqual(first.weights, [80, 81])
        // Asking to keep the device's data cannot upload it to the wrong person.
        try expect(.otherAccount, await engine.resolve(question, keep: .device, user: otherUser))
        XCTAssertNil(account.revision(otherUser))
        _ = try await engine.resolve(question, keep: .account, user: otherUser)
        XCTAssertTrue(first.weights.isEmpty); XCTAssertNil(account.revision(otherUser))
        XCTAssertEqual(try account.backup(stubUser).payload.records.bodyweightEntries.count, 1)
        // The first person's unsaved change is kept, and only they can see it.
        XCTAssertTrue(engine.folder.copies(for: otherUser).isEmpty)
        XCTAssertEqual(engine.folder.copies(for: stubUser).count, 1)
    }

    @MainActor func testOfflineKeepsEverythingAndCatchesUp() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        _ = try await phone.sync()
        try phone.weigh(81, "2026-01-02")
        account.offline = true
        await expectError(.offline) { _ = try await phone.sync() }
        XCTAssertEqual(phone.weights, [80, 81]); XCTAssertTrue(try phone.engine().hasUnsavedChanges(user: stubUser))
        account.offline = false
        _ = try await phone.sync()
        XCTAssertEqual(account.revision(stubUser), 2); XCTAssertFalse(try phone.engine().hasUnsavedChanges(user: stubUser))
    }

    @MainActor func testAnOpenWorkoutIsNeverTouched() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        _ = try await phone.sync()
        try account.put(makeBackup([(70, "2026-01-01")]), user: stubUser, revision: 2)
        let session = try phone.repository.startEmptySession()
        let before = phone.repository.records
        let waiting = try await phone.sync()
        XCTAssertEqual(waiting, .waitingForWorkout)
        XCTAssertEqual(phone.repository.records, before); XCTAssertEqual(phone.repository.records.activeSession?.id, session.id)
        XCTAssertThrowsError(try phone.engine().removeDeviceData(user: stubUser))
    }

    @MainActor func testLostOrUnreadableDataNeverEmptiesTheAccount() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        _ = try await phone.sync()
        phone.broken = true
        do { _ = try await phone.sync(); XCTFail("Unreadable storage must not sync") } catch { XCTAssertTrue(error is AccountSyncEngine.Failure) }
        phone.broken = false
        try phone.replaceAccountRecords(makeBackup([]), settings: nil)
        try expect(.bothChanged, await phone.sync())
        XCTAssertEqual(try account.backup(stubUser).payload.records.bodyweightEntries.count, 1)
        // An account emptied elsewhere does not silently empty this phone either.
        let second = try self.phone(account)
        try second.weigh(80, "2026-01-01")
        try account.put(makeBackup([]), user: stubUser, revision: 1)
        _ = try await second.sync()
        XCTAssertEqual(account.revision(stubUser), 2)
        try account.put(makeBackup([]), user: stubUser, revision: 3)
        try expect(.bothChanged, await second.sync())
        XCTAssertEqual(second.weights, [80])
    }

    @MainActor func testPhotosStayOnThePhone() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        let entry = try XCTUnwrap(phone.repository.records.bodyweightEntries.first)
        let kept = DevicePhotoReference(location: .photoLibrary(localIdentifier: "kept"), subject: nil), gone = DevicePhotoReference(location: .photoLibrary(localIdentifier: "gone"), subject: .bodyweight(entry.id))
        try phone.repository.commit { $0.photos = [kept, gone] }
        _ = try await phone.sync()
        XCTAssertTrue(try account.backup(stubUser).payload.records.photos.isEmpty)
        try account.put(makeBackup([(70, "2026-01-02")]), user: stubUser, revision: 2)
        _ = try await phone.sync()
        XCTAssertEqual(phone.repository.records.photos, [kept])
        _ = try await phone.sync()
        XCTAssertEqual(account.revision(stubUser), 2)
    }

    @MainActor func testADeletedWorkoutLeavesTheAccountAndStaysDeleted() async throws {
        let account = FakeAccount(), phone = try phone(account), other = try self.phone(account), today = WorkoutDate(Date())
        try phone.weigh(80, "2026-01-01")
        let sessions = try (0..<2).map { _ in
            let session = try phone.repository.startEmptySession()
            try phone.repository.finishSession(session.id)
            return session.id
        }
        _ = try await phone.sync()
        _ = try await other.sync()
        try other.repository.linkProgressPhotos(["photo"], on: today, sessionID: sessions[0])
        let deleted = try phone.repository.deleteSession(sessions[0], today: today)
        _ = try await phone.sync()
        _ = try await phone.sync()
        XCTAssertEqual(phone.repository.records.sessions.map(\.id), [sessions[1]])
        XCTAssertEqual(try account.backup(stubUser).payload.records.sessions.map(\.id), [sessions[1]])
        XCTAssertTrue(deleted.canRestore(in: phone.repository.records), "Saving to the account must not take Undo away")
        // Another phone loses the workout too, and keeps its photo on the day.
        guard case .pulled = try await other.sync() else { return XCTFail("The other phone must load the deletion") }
        XCTAssertEqual(other.repository.records.sessions.map(\.id), [sessions[1]])
        XCTAssertEqual(other.repository.records.photos.map(\.subject), [nil])
        XCTAssertEqual(other.repository.records.progressPhotos(on: today).count, 1)
        try phone.repository.restoreSession(deleted)
        _ = try await phone.sync()
        XCTAssertEqual(try account.backup(stubUser).payload.records.sessions.count, 2)
    }

    @MainActor func testDeletingTheOnlyRecordAsksBeforeEmptyingTheAccount() async throws {
        let account = FakeAccount(), phone = try phone(account)
        let session = try phone.repository.startEmptySession()
        try phone.repository.finishSession(session.id)
        _ = try await phone.sync()
        try phone.repository.deleteSession(session.id, today: WorkoutDate(Date()))
        let asked = try question(try await phone.sync())
        XCTAssertTrue(phone.repository.records.sessions.isEmpty)
        _ = try await phone.answer(asked, .device)
        XCTAssertTrue(try account.backup(stubUser).payload.records.sessions.isEmpty)
    }

    @MainActor func testNewerFormatIsLeftAlone() async throws {
        let account = FakeAccount(), phone = try phone(account)
        StubNetwork.start { _ in .json(200, "[{\"revision\":1,\"updated_at\":\"2026-01-01T00:00:00Z\",\"payload\":{\"format\":\"setline-backup\",\"version\":2,\"platform\":\"ios\"}}]") }
        await expectError(.unsupportedBackup) { _ = try await phone.sync() }
        XCTAssertNil(try phone.link())
    }

    @MainActor func testRemovingAndReleasingDeviceData() async throws {
        let account = FakeAccount(), phone = try phone(account)
        try phone.weigh(80, "2026-01-01")
        _ = try await phone.sync()
        try phone.engine().removeDeviceData(user: stubUser)
        XCTAssertTrue(phone.weights.isEmpty); XCTAssertNil(try phone.link())
        _ = try await phone.sync()
        XCTAssertEqual(phone.weights, [80])
        try phone.engine().release(user: stubUser)
        XCTAssertEqual(phone.weights, [80]); XCTAssertNil(try phone.link())
    }

    @MainActor func testSampleHistorySurvivesTheRoundTrip() async throws {
        let account = FakeAccount(), phone = try phone(account)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Setline/Resources/ExerciseCatalog.json")
        let catalog = try JSONDecoder().decode([CatalogExercise].self, from: Data(contentsOf: url)).map(\.exercise)
        let records = try SampleProfile.records(catalog: catalog, now: Date(), unit: .lb)
        try phone.repository.commit { $0 = records }
        _ = try await phone.sync()
        XCTAssertEqual(account.revision(stubUser), 1)
        for _ in 0..<2 { _ = try await phone.sync() }
        XCTAssertEqual(account.revision(stubUser), 1, "A reload must not look like a change")
        let second = try self.phone(account)
        _ = try await second.sync()
        XCTAssertEqual(AccountSync.shared(second.repository.records), AccountSync.shared(phone.repository.records))
        _ = try await second.sync()
        XCTAssertEqual(account.revision(stubUser), 1)
    }

    /// Fails when a kind of record is added to the app without being covered here.
    @MainActor func testEveryKindOfRecordLoadsOnANewPhone() async throws {
        let account = FakeAccount(), old = try phone(account), records = try Self.everything()
        for child in Mirror(reflecting: records).children where child.label != "companionCursor" {
            let value = Mirror(reflecting: child.value), inner = value.displayStyle == .optional ? value.children.first.map { Mirror(reflecting: $0.value) } : value
            let filled = try XCTUnwrap(inner, "\(child.label ?? "") is not covered")
            if filled.displayStyle == .collection || filled.displayStyle == .dictionary { XCTAssertFalse(filled.children.isEmpty, "\(child.label ?? "") is not covered") }
        }
        try old.repository.commit { $0 = records }
        // Adding workouts drops earlier predictions, so they go in afterwards.
        try old.repository.commit { $0.predictions = records.predictions }
        XCTAssertEqual(old.repository.records, records)
        old.unit = .kg
        _ = try await old.sync()
        XCTAssertEqual(account.revision(stubUser), 1)

        let new = try phone(account)
        guard case .pulled = try await new.sync() else { return XCTFail("A new phone must load the account without asking") }
        var expected = records
        expected.photos = []
        XCTAssertEqual(new.repository.records, expected)
        XCTAssertEqual(new.unit, .kg)
        // What was loaded is on disk, not only on screen.
        XCTAssertEqual(try TrainingFiles(directory: new.directory).loadUserData(), expected)
        // Loading is not a change, and training goes on from where it was.
        _ = try await new.sync()
        XCTAssertEqual(account.revision(stubUser), 1)
        let session = try new.repository.startSession(versionID: try XCTUnwrap(new.repository.records.currentRoutines.first).id)
        try new.repository.finishSession(session.id, early: true)
        _ = try await new.sync()
        guard case .pulled = try await old.sync() else { return XCTFail("The first phone must load the new workout") }
        XCTAssertEqual(old.repository.records.sessions.count, records.sessions.count + 1)
        // The first phone still has its own photo links.
        XCTAssertEqual(old.repository.records.photos, records.photos)
    }

    private static func everything() throws -> TrainingRecords {
        let catalog = shippedCatalog.map(\.exercise), today = WorkoutDate(Date())
        var records = try SampleProfile.records(catalog: catalog, now: Date(timeIntervalSince1970: 1_798_000_000), unit: .lb)
        let custom = Exercise(name: "Gym A press", profile: ExerciseProfile(equipmentKind: .machine, primary: [.chest], machineSetup: MachineSetup(seat: "4")))
        let category = RoutineCategory(name: "Home")
        let index = records.routineVersions.count - 1, last = records.routineVersions[index]
        records.routineVersions[index] = RoutineVersion(id: last.id, routineID: last.routineID, revision: 1, createdAt: last.createdAt, name: last.name, exercises: last.exercises, categoryID: category.id)
        let version = records.routineVersions[0], row = version.exercises[0], session = records.sessions[0]
        records.routines[1].deletedAt = Date(timeIntervalSince1970: 1_798_000_100)
        records.exercises = [custom]
        records.routineCategories = [category]
        records.exercisePreferences = [custom.id.uuidString: ExercisePreference(favorite: true)]
        records.scheduleSettings = ScheduleSettings(weekStart: .sunday, mode: .rolling)
        records.rotations = [RoutineRotation(start: today, interval: 2, versionIDs: records.routineVersions.map(\.id))]
        records.photos = [DevicePhotoReference(location: .photoLibrary(localIdentifier: "photo"), subject: .session(session.id))]
        records.predictions = [FuturePrediction(variant: row.variant.key, sourceSessionIDs: [session.id], reps: RepRange(minimum: 5, maximum: 6))]
        records.analyticsSettings = AnalyticsSettings()
        records.bodyweightTargetKgPerWeek = 0.2
        records.progressionRules = [ExerciseProgressionRule(variant: row.variant.key, rule: ProgressionRule(mode: .load))]
        records.disabledProgression = [version.exercises[1].variant.key]
        records.progressionDecisions = [ProgressionDecision(versionID: version.id, rowID: row.id, fingerprint: "seen", working: nil)]
        records.scoreWeights = WorkoutScoreWeights(completion: 50, targets: 30, effort: 20)
        records.profile = TrainerProfile(name: "Sam", sex: .unspecified, chosenFigure: .female, birthDate: WorkoutDate("1990-06-15"), heightCentimeters: 170, bodyFatPercent: 20, experience: .building, focus: .strength)
        return records
    }

    @MainActor func testOldCopiesArePruned() throws {
        let phone = try phone(FakeAccount()), folder = phone.engine().folder
        for index in 0..<(AccountFolder.copyLimit + 3) {
            try folder.keep(AccountCopy(info: .init(id: UUID(), owner: stubUser, source: .device, date: Date(timeIntervalSince1970: Double(index)), workouts: index), backup: makeBackup([])))
        }
        XCTAssertEqual(folder.copies(for: stubUser).count, AccountFolder.copyLimit)
        XCTAssertEqual(folder.copies(for: stubUser).first?.workouts, AccountFolder.copyLimit + 2)
    }
}
