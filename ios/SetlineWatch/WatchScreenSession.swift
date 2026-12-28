import Combine
import HealthKit
import WatchKit

/// Runs a workout session while a Biggz workout is active. watchOS then keeps Biggz on the Always On display
/// and brings it back on wrist raise. It never creates a workout builder, so no workout is saved to Health.
@MainActor
final class WatchScreenSession: NSObject, ObservableObject, HKWorkoutSessionDelegate {
    @Published private(set) var rules = WorkoutScreenSession()

    private let connection: WatchWorkoutConnection
    private let store = HKHealthStore()
    private let savedWorkoutKey = "biggz.screenSessionWorkout"
    private var session: HKWorkoutSession?
    private var configuration: HKWorkoutConfiguration?
    private var takenOver = false
    /// The permission sheet was shown since launch. Closing it without an answer counts as no for now.
    private var asked = false
    private var expiry: Task<Void, Never>?
    private var restAlert: Task<Void, Never>?
    private var restDeadline: Date?

    init(connection: WatchWorkoutConnection) {
        self.connection = connection
        super.init()
        readPermission()
        connection.workoutChanged = { [weak self] in self?.update() }
        // A crash can leave a session running. Find it before starting another.
        if UserDefaults.standard.string(forKey: savedWorkoutKey) != nil { recover() }
        update()
    }

    /// The session isn't holding the screen, and a tap can fix it.
    var canRetry: Bool {
        guard let workout = connection.outbox.state?.workout else { return false }
        return rules.permission == .allowed && rules.current == nil && rules.heldWorkout == workout.id
    }

    func setForeground(_ foreground: Bool) {
        rules.foreground = foreground
        if foreground {
            readPermission()
            // Try again after a failure, but leave the screen to another workout app until asked.
            if !takenOver { rules.heldWorkout = nil }
        }
        update()
    }

    func launchedByPhone(_ configuration: HKWorkoutConfiguration) {
        self.configuration = configuration
        rules.launchedAt = Date()
        connection.refresh()
        update()
    }

    func retry() {
        takenOver = false
        rules.heldWorkout = nil
        update()
    }

    func recover() {
        guard session == nil, !rules.recovering, HKHealthStore.isHealthDataAvailable() else { return }
        rules.recovering = true
        store.recoverActiveWorkoutSession { [weak self] recovered, _ in
            Task { @MainActor in self?.finishRecovery(recovered) }
        }
    }

    private func finishRecovery(_ recovered: HKWorkoutSession?) {
        rules.recovering = false
        if let recovered, recovered.state != .ended {
            let workout = UserDefaults.standard.string(forKey: savedWorkoutKey).flatMap(UUID.init(uuidString:))
            session = recovered
            recovered.delegate = self
            rules.current = .init(workoutID: workout, phase: .starting)
            follow(recovered.state)
        } else {
            UserDefaults.standard.removeObject(forKey: savedWorkoutKey)
        }
        update()
    }

    private func update() {
        let now = Date()
        scheduleRestAlert(now: now)
        let target = WorkoutScreenSession.target(connection.outbox, lastHeard: connection.lastHeard, now: now)
        expiry?.cancel()
        expiry = target.map { target in
            Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(target.expires.timeIntervalSinceNow + 1))) != nil else { return }
                self?.update()
            }
        }
        switch rules.step(for: target, now: now) {
        case .none: break
        case .askPermission: askPermission()
        case .start(let workout): start(workout)
        case .pause: session?.pause()
        case .resume: session?.resume()
        case .end: end()
        }
    }

    private func start(_ workout: UUID) {
        let configuration = configuration ?? {
            let value = HKWorkoutConfiguration()
            value.activityType = .traditionalStrengthTraining
            value.locationType = .indoor
            return value
        }()
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            session.delegate = self
            self.session = session
            takenOver = false
            rules.launchedAt = nil
            rules.current = .init(workoutID: workout, phase: .starting)
            UserDefaults.standard.set(workout.uuidString, forKey: savedWorkoutKey)
            session.startActivity(with: Date())
        } catch {
            rules.heldWorkout = workout
        }
    }

    private func end() {
        rules.current?.phase = .ending
        session?.end()
    }

    private func follow(_ state: HKWorkoutSessionState) {
        guard rules.current != nil else { return }
        switch state {
        case .running: if rules.current?.phase != .ending { rules.current?.phase = .running }
        case .paused: if rules.current?.phase != .ending { rules.current?.phase = .paused }
        case .stopped: end()
        case .ended: clear()
        case .notStarted, .prepared: break
        @unknown default: break
        }
    }

    private func clear() {
        // The system can end a session too. Don't restart it for the same workout without a reason.
        if rules.current?.phase != .ending { rules.heldWorkout = rules.current?.workoutID }
        session = nil
        rules.current = nil
        UserDefaults.standard.removeObject(forKey: savedWorkoutKey)
    }

    private func readPermission() {
        guard rules.permission != .asking else { return }
        guard HKHealthStore.isHealthDataAvailable() else { rules.permission = .denied; return }
        switch store.authorizationStatus(for: .workoutType()) {
        case .sharingAuthorized: rules.permission = .allowed
        case .sharingDenied: rules.permission = .denied
        case .notDetermined: rules.permission = asked ? .denied : .unasked
        @unknown default: rules.permission = .denied
        }
    }

    private func askPermission() {
        rules.permission = .asking
        asked = true
        store.requestAuthorization(toShare: [.workoutType()], read: []) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.rules.permission = .denied
                self.readPermission()
                self.update()
            }
        }
    }

    /// Lives here rather than in a view so the tap still comes with the wrist down.
    private func scheduleRestAlert(now: Date) {
        let deadline = connection.outbox.state?.workout?.timer?.deadline
        guard deadline != restDeadline else { return }
        restDeadline = deadline
        restAlert?.cancel()
        guard let deadline, deadline > now else { return }
        restAlert = Task {
            guard (try? await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow))) != nil,
                  // The app may have been suspended past the deadline. A late tap would only confuse.
                  Date().timeIntervalSince(deadline) < 3 else { return }
            WKInterfaceDevice.current().play(.notification)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard workoutSession === self.session else { return }
            self.follow(toState)
            self.update()
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let another = (error as? HKError)?.code == .errorAnotherWorkoutSessionStarted
        Task { @MainActor in
            guard workoutSession === self.session else { return }
            if another { self.takenOver = true }
            // End it in case the failure left it running, then forget it.
            workoutSession.end()
            self.clear()
            self.update()
        }
    }
}
