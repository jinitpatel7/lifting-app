import Foundation
import XCTest
@testable import SetlineData

final class TrainerProfileTests: XCTestCase {
    private let today = WorkoutDate("2026-12-26")!
    private let settings = BackupDisplaySettings(appearance: "dark", opaque: false, unit: .lb)
    private let full = TrainerProfile(name: "Sam", sex: .unspecified, chosenFigure: .female, birthDate: WorkoutDate("1990-06-15"), heightCentimeters: 180.34,
                                      bodyFatPercent: 18.5, experience: .building, focus: .strength)

    @MainActor private func store(_ files: TrainingFiles? = nil) throws -> TrainingRepository {
        if let files { return try TrainingRepository(files: files) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("setline-profile-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return try TrainingRepository(files: TrainingFiles(directory: directory))
    }

    func testRecordsFromBeforeProfilesStillDecode() throws {
        var records = TrainingRecords()
        records.profile = full
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(records)) as? [String: Any])
        XCTAssertNotNil(object.removeValue(forKey: "profile"))
        let old = try JSONDecoder().decode(TrainingRecords.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(old, TrainingRecords())
        XCTAssertNil(old.profile?.figure)
        let empty = try JSONDecoder().decode(TrainerProfile.self, from: Data("{}".utf8))
        XCTAssertTrue(empty.isEmpty)
    }

    func testBackupsLeaveTheProfileOutUnlessIncluded() throws {
        var records = TrainingRecords()
        records.profile = full
        let plain = try SetlineBackup.make(records, settings: settings, options: BackupOptions(profile: false))
        let text = String(decoding: try plain.data, as: UTF8.self)
        XCTAssertNil(plain.payload.records.profile)
        for secret in ["Sam", "1990-06-15", "180.34", "18.5"] { XCTAssertFalse(text.contains(secret), secret) }
        let included = try SetlineBackup.read(SetlineBackup.make(records, settings: settings, options: BackupOptions(notes: false, profile: true)).data)
        XCTAssertEqual(included.payload.records.profile, full)
        XCTAssertFalse(TrainingCSV.bodyweight(records).contains("Sam"))
        XCTAssertFalse(TrainingCSV.workouts(records, options: ShareOptions(notes: true, bodyweight: true, effort: true)).contains("Sam"))
    }

    func testBackupChoiceIsOffUntilTurnedOn() {
        let defaults = UserDefaults.standard, before = defaults.object(forKey: BackupOptions.profileKey)
        defer { defaults.set(before, forKey: BackupOptions.profileKey) }
        defaults.removeObject(forKey: BackupOptions.profileKey)
        XCTAssertFalse(BackupOptions().profile)
        defaults.set(true, forKey: BackupOptions.profileKey)
        XCTAssertTrue(BackupOptions().profile)
    }

    func testBackupWithAnInvalidProfileIsRejected() throws {
        var records = TrainingRecords()
        records.profile = TrainerProfile(heightCentimeters: 900)
        let data = try SetlineBackup.make(records, settings: settings, options: BackupOptions(profile: true)).data
        XCTAssertThrowsError(try SetlineBackup.read(data))
    }

    func testLimits() {
        func valid(_ profile: TrainerProfile) -> Bool { (try? profile.validate(on: today)) != nil }
        XCTAssertTrue(valid(full))
        for height in [90.0, 250] { XCTAssertTrue(valid(TrainerProfile(heightCentimeters: height))) }
        for height in [89.9, 250.1, .nan, .infinity] { XCTAssertFalse(valid(TrainerProfile(heightCentimeters: height))) }
        for fat in [2.0, 70] { XCTAssertTrue(valid(TrainerProfile(bodyFatPercent: fat))) }
        for fat in [1.9, 70.1, .nan] { XCTAssertFalse(valid(TrainerProfile(bodyFatPercent: fat))) }
        for day in ["1900-01-01", "2013-12-26"] { XCTAssertTrue(valid(TrainerProfile(birthDate: WorkoutDate(day))), day) }
        for day in ["1899-12-31", "2013-12-27", "2027-01-01"] { XCTAssertFalse(valid(TrainerProfile(birthDate: WorkoutDate(day))), day) }
        XCTAssertTrue(valid(TrainerProfile(name: String(repeating: "a", count: 40))))
        for name in ["", "  ", String(repeating: "a", count: 41)] { XCTAssertFalse(valid(TrainerProfile(name: name))) }
    }

    func testAgeCountsFullYears() {
        XCTAssertEqual(TrainerProfile(birthDate: WorkoutDate("1990-12-26")).age(on: today), 36)
        XCTAssertEqual(TrainerProfile(birthDate: WorkoutDate("1990-12-27")).age(on: today), 35)
        XCTAssertNil(TrainerProfile().age(on: today))
    }

    func testBirthDateColumnsStayInsideTheLimits() {
        var parts = BirthDateParts(WorkoutDate("2000-02-29")!, today: today)
        XCTAssertEqual(parts.days, 1...29)
        parts = parts.with(year: 2001)
        XCTAssertEqual(parts.date.key, "2001-02-28")
        parts = parts.with(month: 12, day: 31).with(year: 2013)
        XCTAssertEqual(parts.date.key, "2013-12-26")
        XCTAssertEqual(parts.days, 1...26)
        let early = BirthDateParts(WorkoutDate("2000-05-31")!, today: WorkoutDate("2026-03-10")!).with(year: 2013)
        XCTAssertEqual(early.date.key, "2013-03-10"); XCTAssertEqual(early.months, 1...3)
        XCTAssertEqual(BirthDateParts(WorkoutDate("1900-01-31")!, today: today).with(month: 2).date.key, "1900-02-28")
    }

    func testFigureFollowsTheAnswer() {
        XCTAssertNil(TrainerProfile().figure)
        XCTAssertNil(TrainerProfile(sex: .unspecified).figure)
        XCTAssertEqual(TrainerProfile(sex: .male, chosenFigure: .female).figure, .male)
        XCTAssertEqual(TrainerProfile(sex: .female).figure, .female)
        XCTAssertEqual(full.figure, .female)
    }

    func testHeightUnits() {
        XCTAssertEqual(WeightUnit.lb.heightText(centimeters: 180.34), "5′ 11″")
        XCTAssertEqual(WeightUnit.lb.heightText(centimeters: 182.8), "6′ 0″")
        XCTAssertEqual(WeightUnit.kg.heightText(centimeters: 180.34), "180 cm")
        XCTAssertEqual(WeightUnit.lb.spokenHeight(71), "5 feet 11 inches")
        for unit in WeightUnit.allCases {
            for value in [unit.heightChoices.lowerBound, unit.heightChoices.upperBound] {
                XCTAssertTrue(TrainerProfile.heights.contains(value * unit.centimetersPerHeightUnit))
            }
        }
    }

    @MainActor func testDraftSavesWhereEachAnswerBelongs() throws {
        let store = try store()
        var draft = SetupDraft(records: store.records, unit: .lb)
        XCTAssertFalse(draft.answers(.name)); XCTAssertFalse(draft.answers(.sex)); XCTAssertTrue(draft.answers(.height))
        draft.name = " Sam "; draft.height = 71; draft.weight = 180.5; draft.targetWeight = 175; draft.weekly = 4
        for step in [SetupStep.name, .height, .weight, .targetWeight, .weekly] { try draft.save(step, unit: .lb, today: today, in: store) }
        XCTAssertEqual(store.records.profile, TrainerProfile(name: "Sam", heightCentimeters: 71 * 2.54))
        XCTAssertEqual(store.records.bodyweightEntries.map(\.localDate), [today])
        XCTAssertEqual(try XCTUnwrap(store.records.bodyweight(on: today)).mass.value(in: .lb), 180.5, accuracy: 0.0001)
        let goal = try XCTUnwrap(store.records.goals?.first { $0.kind == .bodyweight })
        XCTAssertEqual(goal.target / WeightUnit.lb.kilogramsPerUnit, 175, accuracy: 0.0001)
        XCTAssertEqual(goal.start, store.records.bodyweight(on: today)?.mass.kilograms)
        XCTAssertEqual(store.records.weeklyGoal, 4)
        // Clearing the last answers removes the profile and leaves the weigh-in and goals alone.
        for step in [SetupStep.name, .height, .weight] { try SetupDraft.clear(step, today: today, in: store) }
        XCTAssertNil(store.records.profile)
        XCTAssertEqual(store.records.bodyweightEntries.count, 1)
    }

    @MainActor func testUntouchedValuesKeepTheirExactAmounts() throws {
        let store = try store(), lift = UUID()
        try store.updateProfile(on: today) { $0.birthDate = WorkoutDate("1988-02-03"); $0.heightCentimeters = 180; $0.bodyFatPercent = 18.3 }
        try store.saveBodyweight(XCTUnwrap(Mass(80.13)), on: XCTUnwrap(WorkoutDate("2026-12-01")))
        try store.saveGoal(TrainingGoal(kind: .bodyweight, target: 77.77, start: 82))
        try store.saveGoal(TrainingGoal(kind: .weekly, target: 9))
        try store.saveGoal(TrainingGoal(kind: .strength, target: 141.3, start: 100, exerciseID: lift, name: "Squat"))
        let before = store.records
        var draft = SetupDraft(records: before, unit: .lb)
        XCTAssertEqual(draft.liftID, lift)
        for step in SetupStep.allCases where draft.answers(step) { try draft.save(step, unit: .lb, today: today, in: store) }
        XCTAssertEqual(store.records, before)
        draft.liftTarget = 315
        try draft.save(.lift, unit: .lb, today: today, liftStart: 120, in: store)
        let goal = try XCTUnwrap(store.records.goals?.first { $0.kind == .strength })
        XCTAssertEqual(goal.start, 100)
        XCTAssertEqual(store.records.goals?.count, 3)
    }

    @MainActor func testInvalidProfileIsNotSaved() throws {
        let store = try store()
        XCTAssertThrowsError(try store.updateProfile(on: today) { $0.bodyFatPercent = 99 })
        XCTAssertNil(store.records.profile)
    }

    func testStepOrder() {
        XCTAssertNil(SetupStep.units.previous(focus: nil))
        XCTAssertEqual(SetupStep.weekly.next(focus: .muscle), .plan)
        XCTAssertEqual(SetupStep.weekly.next(focus: .muscle, hasRoutines: true), .summary)
        XCTAssertEqual(SetupStep.weekly.next(focus: .strength), .lift)
        XCTAssertEqual(SetupStep.summary.previous(focus: nil), .plan)
        XCTAssertEqual(SetupStep.summary.previous(focus: nil, hasRoutines: true), .weekly)
        // Adding a plan takes its own step off the path, and setup still moves on.
        XCTAssertEqual(SetupStep.plan.next(focus: nil, hasRoutines: true), .summary)
        // A lift step left over from another goal still leads on.
        XCTAssertEqual(SetupStep.lift.next(focus: nil), .plan)
        XCTAssertNil(SetupStep.summary.next(focus: .strength))
    }

    func testStateSurvivesAsText() {
        for state in [SetupState.none, .account, .ready, .done] + SetupStep.allCases.map(SetupState.step) { XCTAssertEqual(SetupState(rawValue: state.rawValue), state) }
        XCTAssertEqual(SetupState(rawValue: "step.removedLater"), .ready)
    }

    func testWhoSeesSetup() {
        func shown(_ state: SetupState, profile: Bool = false, signedIn: Bool = false, synced: Bool = false, sample: Bool = false, busy: Bool = false) -> Bool {
            state.isShown(hasProfile: profile, signedIn: signedIn, synced: synced, isSample: sample, busy: busy)
        }
        XCTAssertFalse(shown(.none), "People who used Setline before setup are not stopped")
        XCTAssertTrue(shown(.ready))
        XCTAssertFalse(shown(.ready, sample: true)); XCTAssertFalse(shown(.ready, busy: true)); XCTAssertFalse(shown(.ready, profile: true))
        XCTAssertFalse(shown(.account), "The account is not known yet")
        XCTAssertFalse(shown(.account, signedIn: true), "Its data has not arrived")
        XCTAssertTrue(shown(.account, signedIn: true, synced: true))
        XCTAssertFalse(shown(.account, profile: true, signedIn: true, synced: true))
        // Answers saved so far must not end a setup that was closed halfway.
        XCTAssertTrue(shown(.step(.height), profile: true)); XCTAssertFalse(shown(.step(.height), profile: true, sample: true))
        XCTAssertFalse(shown(.done))
        XCTAssertEqual(SetupState.account.settled(hasProfile: true), .done)
        XCTAssertEqual(SetupState.step(.height).settled(hasProfile: true), .step(.height))
        XCTAssertEqual(SetupState.none.settled(hasProfile: true), .none)
        XCTAssertEqual(SetupState.ready.settled(hasProfile: false), .ready)
    }
}
