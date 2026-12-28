import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchWorkoutConnection: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var outbox = WorkoutCompanionOutbox()
    @Published private(set) var reachable = false
    @Published private(set) var message: String?

    /// The last time the iPhone itself confirmed the workout, rather than a copy saved on the Watch.
    private(set) var lastHeard: Date?
    var workoutChanged: (() -> Void)?

    private let watch: WCSession? = WCSession.isSupported() ? .default : nil
    private let storageURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("SetlineWatch", isDirectory: true).appendingPathComponent("WorkoutOutbox.json")
    private var activated = false
    private var sending: UUID?
    private var refreshing = false

    override init() {
        super.init()
        if let storageURL {
            do {
                let data = try Data(contentsOf: storageURL)
                outbox = try JSONDecoder().decode(WorkoutCompanionOutbox.self, from: data)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                // A first launch has no cached workout.
            } catch {
                message = "The saved Watch workout could not be read."
            }
        }
    }

    func activate() {
        guard !activated else { return }
        activated = true
        guard let watch else { message = "Watch connection is unavailable."; return }
        watch.delegate = self
        watch.activate()
    }

    func refresh() {
        activate()
        guard let watch, watch.activationState == .activated else { return }
        reachable = watch.isReachable
        receiveState(watch.receivedApplicationContext[WorkoutWatchWire.state] as? Data)
        if reachable, !refreshing {
            refreshing = true
            watch.sendMessage([WorkoutWatchWire.refresh: true], replyHandler: { [weak self] response in
                let state = response[WorkoutWatchWire.state] as? Data
                Task { @MainActor in
                    guard let self else { return }
                    self.refreshing = false
                    self.receiveState(state, freshConnection: true, live: true)
                    self.flush()
                }
            }, errorHandler: { [weak self] _ in
                Task { @MainActor in self?.refreshing = false; self?.flush() }
            })
        } else { flush() }
    }

    func receiveInBackground() async {
        activate()
        guard let watch else { return }
        // Keep the task alive while the session activates and delivers pending delegate callbacks.
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        repeat {
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(100))
            if watch.activationState == .activated && !watch.hasContentPending { break }
        } while ContinuousClock.now < deadline
        await Task.yield()
    }

    func submit(_ action: WorkoutCompanionCommand.Action, for cursor: WorkoutCompanionCursor) {
        guard outbox.state?.cursor == cursor else {
            message = "The workout changed. Review the latest status first."
            return
        }
        var next = outbox
        guard let command = next.enqueue(action) else { return }
        guard WorkoutWatchWire.encode(command) != nil else {
            message = "This entry is too large. Log it on your iPhone."
            return
        }
        guard persist(next) else { return }
        message = nil
        flush()
    }

    private func persist(_ next: WorkoutCompanionOutbox) -> Bool {
        guard next != outbox else { return true }
        do {
            guard let storageURL else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: storageURL, options: .atomic)
            outbox = next
            workoutChanged?()
            return true
        } catch {
            message = "Biggz could not save the Watch update. Try again."
            return false
        }
    }

    private func receiveState(_ data: Data?, freshConnection: Bool = false, live: Bool = false) {
        guard let state = WorkoutWatchWire.decode(WorkoutCompanionState.self, from: data) else { return }
        // Set before saving, so the change is judged with both the new workout and its time.
        if live { lastHeard = Date() }
        var next = outbox
        next.observe(state, freshConnection: freshConnection)
        let changed = next != outbox
        if persist(next), live, !changed { workoutChanged?() }
    }

    private func receiveReply(_ data: Data?, retry: String?) {
        if retry == outbox.pending?.id.uuidString, retry != nil {
            message = "iPhone could not save yet. Retry when it’s available."
            return
        }
        guard let reply = WorkoutWatchWire.decode(WorkoutCompanionReply.self, from: data) else { return }
        lastHeard = Date()
        var next = outbox
        guard let outcome = next.acknowledge(reply), persist(next) else { return }
        switch outcome {
        case .applied, .alreadyApplied: message = "Saved on iPhone."
        case .outdated: message = "The workout changed on iPhone. Review the latest set before retrying."
        case .workoutEnded: message = "This workout has ended on iPhone."
        case .invalidAction: message = "iPhone could not apply that entry. Review the current values."
        case .unsupportedVersion: message = "Update Biggz on both devices."
        }
    }

    private func enqueueTransfer(_ command: WorkoutCompanionCommand, bytes: Data) {
        guard let watch, watch.activationState == .activated, outbox.pending?.id == command.id,
              !watch.outstandingUserInfoTransfers.contains(where: {
                  $0.userInfo[WorkoutWatchWire.commandID] as? String == command.id.uuidString
              }) else { return }
        watch.transferUserInfo([WorkoutWatchWire.command: bytes, WorkoutWatchWire.commandID: command.id.uuidString])
    }

    private func flush() {
        guard let watch, watch.activationState == .activated,
              let command = outbox.pending, let bytes = WorkoutWatchWire.encode(command) else { return }
        guard watch.isReachable else { enqueueTransfer(command, bytes: bytes); return }
        guard sending != command.id else { return }
        sending = command.id
        watch.sendMessage([WorkoutWatchWire.command: bytes], replyHandler: { [weak self] response in
            let reply = response[WorkoutWatchWire.reply] as? Data
            let retry = response[WorkoutWatchWire.retry] as? String
            Task { @MainActor in
                guard let self else { return }
                if self.sending == command.id { self.sending = nil }
                self.receiveReply(reply, retry: retry)
                if reply == nil && retry == nil { self.enqueueTransfer(command, bytes: bytes) }
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.sending == command.id { self.sending = nil }
                self.enqueueTransfer(command, bytes: bytes)
            }
        })
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if error != nil {
                self.activated = false
                self.message = "Couldn’t connect to iPhone. Try again."
            } else {
                self.refresh()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[WorkoutWatchWire.state] as? Data
        Task { @MainActor in self.receiveState(data, live: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let reply = userInfo[WorkoutWatchWire.reply] as? Data
        let retry = userInfo[WorkoutWatchWire.retry] as? String
        Task { @MainActor in self.receiveReply(reply, retry: retry) }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error != nil, let id = userInfoTransfer.userInfo[WorkoutWatchWire.commandID] as? String else { return }
        Task { @MainActor in
            if self.outbox.pending?.id.uuidString == id { self.message = "Couldn’t send the update. It’s saved on your Watch for retry." }
        }
    }
}
