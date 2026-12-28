import ActivityKit
import Combine
import HealthKit
import UIKit
import WatchConnectivity

@MainActor
final class PhoneWorkoutDevices: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneWorkoutDevices()

    @Published private(set) var watchStatus = "Checking Apple Watch"
    @Published private(set) var liveActivitiesAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
    @Published private(set) var showsLiveActivity = UserDefaults.standard.object(forKey: "workoutLiveActivities") as? Bool ?? true
    @Published private(set) var showsWorkoutDetails = UserDefaults.standard.object(forKey: "workoutLiveActivityDetails") as? Bool ?? true
    @Published private(set) var activityError: String?

    private let model = TrainingModel.shared
    private let watch: WCSession? = WCSession.isSupported() ? .default : nil
    private let lastActivityKey = "setline.lastWorkoutActivity"
    private let lastWatchLaunchKey = "setline.lastWatchLaunch"
    private let health = HKHealthStore()
    private var started = false
    private var inForeground = false
    private var refreshRequested = false
    private var refreshTask: Task<Void, Never>?

    func activate() {
        guard !started else { return }
        started = true
        model.workoutDidChange = { [weak self] in self?.requestRefresh() }
        watch?.delegate = self
        watch?.activate()
        updateWatchStatus()
        Task { [weak self] in
            for await allowed in ActivityAuthorizationInfo().activityEnablementUpdates {
                guard let self else { return }
                if allowed && !self.liveActivitiesAllowed { UserDefaults.standard.removeObject(forKey: self.lastActivityKey) }
                self.liveActivitiesAllowed = allowed
                self.requestRefresh()
            }
        }
    }

    func setForeground(_ foreground: Bool) {
        inForeground = foreground
        if foreground {
            activate()
            let allowed = ActivityAuthorizationInfo().areActivitiesEnabled
            if allowed && !liveActivitiesAllowed { UserDefaults.standard.removeObject(forKey: lastActivityKey) }
            liveActivitiesAllowed = allowed
            updateWatchStatus()
            requestRefresh()
        }
    }

    func setLiveActivity(_ enabled: Bool) {
        showsLiveActivity = enabled
        UserDefaults.standard.set(enabled, forKey: "workoutLiveActivities")
        if enabled { UserDefaults.standard.removeObject(forKey: lastActivityKey) }
        requestRefresh()
    }

    func setDetails(_ enabled: Bool) {
        showsWorkoutDetails = enabled
        UserDefaults.standard.set(enabled, forKey: "workoutLiveActivityDetails")
        requestRefresh()
    }

    func requestRefresh() {
        refreshRequested = true
        guard refreshTask == nil else { return }
        refreshTask = Task {
            while refreshRequested {
                refreshRequested = false
                await refresh()
            }
            refreshTask = nil
        }
    }

    /// Runs a Lock Screen tap, then waits for the new state to reach the screen.
    func perform(_ action: WorkoutLockAction, sessionID: UUID, targetID: UUID) async throws {
        activate()
        let steps = model.outsideSteps
        let fits = try model.performLockAction(action, sessionID: sessionID, targetID: targetID, unit: unit)
        if model.outsideSteps != steps { LoggerStore.save(nil) }
        requestRefresh()
        await refreshTask?.value
        guard fits else { throw WorkoutControlError.openBiggz }
    }

    private var usableWatch: WCSession? {
        guard let watch, watch.activationState == .activated, watch.isPaired, watch.isWatchAppInstalled else { return nil }
        return watch
    }

    private var unit: WeightUnit {
        UserDefaults.standard.string(forKey: "weightUnit").flatMap(WeightUnit.init(rawValue:)) ?? .standard
    }

    private func updateWatchStatus() {
        guard let watch else { watchStatus = "Apple Watch is unavailable on this device"; return }
        guard watch.activationState == .activated else { watchStatus = "Connecting to Apple Watch"; return }
        if !watch.isPaired { watchStatus = "Pair an Apple Watch in the Watch app" }
        else if !watch.isWatchAppInstalled { watchStatus = "Install Biggz from the Watch app" }
        else { watchStatus = watch.isReachable ? "Apple Watch reachable" : "Biggz installed on Apple Watch" }
    }

    private func refresh() async {
        let activities = Activity<SetlineWorkoutAttributes>.activities
        guard usableWatch != nil || !activities.isEmpty || (showsLiveActivity && inForeground && model.records.activeSession != nil) else {
            return
        }
        guard let state = try? model.companionState(unit: unit) else {
            // If local protection prevents reading the workout, clear any sensitive activity that survived a relaunch.
            if !showsWorkoutDetails || !showsLiveActivity {
                for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        if let watch = usableWatch, let data = WorkoutWatchWire.statePayload(state, unit: unit) {
            do { try watch.updateApplicationContext([WorkoutWatchWire.state: data]) }
            catch { updateWatchStatus() }
            openWatchApp(for: state.workout)
        }
        let nextSet = state.workout?.nextSet.flatMap { model.lockScreenSet($0.id, unit: unit) }
        let projection = showsLiveActivity && liveActivitiesAllowed ? WorkoutLockScreenState(state: state, showsDetails: showsWorkoutDetails, nextSet: nextSet) : nil
        var active: Activity<SetlineWorkoutAttributes>?
        for activity in activities {
            if activity.attributes.sessionID == projection?.sessionID,
               activity.activityState == .active || activity.activityState == .stale, active == nil {
                active = activity
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard let projection else { activityError = nil; return }
        let content = ActivityContent(state: projection, staleDate: projection.timer?.deadline)
        if let active {
            if active.content.state != projection { await active.update(content) }
            activityError = nil
        } else if inForeground && UserDefaults.standard.string(forKey: lastActivityKey) != projection.sessionID.uuidString {
            do {
                _ = try Activity.request(attributes: SetlineWorkoutAttributes(sessionID: projection.sessionID), content: content, pushType: nil)
                UserDefaults.standard.set(projection.sessionID.uuidString, forKey: lastActivityKey)
                activityError = nil
            } catch {
                activityError = "Biggz could not start the Lock Screen activity."
            }
        }
    }

    /// Opens Biggz on the Watch once per workout. Without it, opening the Watch app by hand works the same.
    private func openWatchApp(for workout: WorkoutCompanionWorkout?) {
        guard let workout, !workout.paused, inForeground, HKHealthStore.isHealthDataAvailable(),
              UserDefaults.standard.string(forKey: lastWatchLaunchKey) != workout.id.uuidString else { return }
        UserDefaults.standard.set(workout.id.uuidString, forKey: lastWatchLaunchKey)
        // An older workout is already under way, so leave the Watch as the user has it.
        guard Date().timeIntervalSince(workout.startedAt) < 60 else { return }
        health.startWatchApp(with: .biggzStrength) { _, _ in }
    }

    private func wiredCommand(_ bytes: Data) -> (UUID, [String: Any])? {
        guard let command = WorkoutWatchWire.decode(WorkoutCompanionCommand.self, from: bytes) else { return nil }
        do {
            let steps = model.outsideSteps
            let result = try model.receiveCompanionCommand(command, unit: unit)
            if model.outsideSteps != steps { LoggerStore.save(nil) }
            if let payload = WorkoutWatchWire.replyPayload(result, unit: unit) {
                requestRefresh()
                return (command.id, [WorkoutWatchWire.reply: payload, WorkoutWatchWire.commandID: command.id.uuidString])
            }
        } catch {
            // The Watch retains its outbox on a storage failure and can retry the same command ID.
        }
        return (command.id, [WorkoutWatchWire.retry: command.id.uuidString, WorkoutWatchWire.commandID: command.id.uuidString])
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.updateWatchStatus()
            self.requestRefresh()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in self.updateWatchStatus() }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.updateWatchStatus()
            self.requestRefresh()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.updateWatchStatus() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let bytes = message[WorkoutWatchWire.command] as? Data
        let refresh = message[WorkoutWatchWire.refresh] as? Bool == true
        Task { @MainActor in
            if let bytes {
                replyHandler(self.wiredCommand(bytes)?.1 ?? [:])
            } else if refresh, let state = try? self.model.companionState(unit: self.unit),
                      let data = WorkoutWatchWire.statePayload(state, unit: self.unit) {
                replyHandler([WorkoutWatchWire.state: data])
            } else {
                replyHandler([:])
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let bytes = userInfo[WorkoutWatchWire.command] as? Data else { return }
        Task { @MainActor in
            guard let (id, response) = self.wiredCommand(bytes), let watch = self.usableWatch,
                  !watch.outstandingUserInfoTransfers.contains(where: {
                      $0.userInfo[WorkoutWatchWire.commandID] as? String == id.uuidString &&
                          ($0.userInfo[WorkoutWatchWire.reply] != nil) == (response[WorkoutWatchWire.reply] != nil)
                  }) else { return }
            watch.transferUserInfo(response)
        }
    }
}

private extension HKWorkoutConfiguration {
    static var biggzStrength: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }
}
