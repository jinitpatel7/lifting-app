import HealthKit
import SwiftUI
import WatchKit

@main
@MainActor
struct SetlineWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchWorkoutView(connection: delegate.connection, screen: delegate.screen)
                .onChange(of: scenePhase, initial: true) {
                    if scenePhase == .active { delegate.connection.refresh() }
                    delegate.screen.setForeground(scenePhase == .active)
                }
        }
        .backgroundTask(.watchConnectivity) { await delegate.connection.receiveInBackground() }
    }
}

@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    let connection = WatchWorkoutConnection()
    private(set) lazy var screen = WatchScreenSession(connection: connection)

    func applicationDidFinishLaunching() { _ = screen }
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) { screen.launchedByPhone(workoutConfiguration) }
    func handleActiveWorkoutRecovery() { screen.recover() }
}

private struct WatchWorkoutView: View {
    @ObservedObject var connection: WatchWorkoutConnection
    @ObservedObject var screen: WatchScreenSession
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var finishing: FinishRequest?

    private struct FinishRequest {
        let cursor: WorkoutCompanionCursor
        let early: Bool
    }

    var body: some View {
        // The stack stays alive underneath, so a wrist raise returns to the same set and typed values.
        ZStack {
            workoutStack
                .opacity(glance == nil ? 1 : 0)
                .allowsHitTesting(glance == nil)
                .accessibilityHidden(glance != nil)
            if let glance { WatchGlanceView(workout: glance, unit: connection.outbox.state?.displayUnit ?? .standard) }
        }
    }

    private var glance: WorkoutCompanionWorkout? { dimmed ? connection.outbox.state?.workout : nil }

    private var workoutStack: some View {
        NavigationStack {
            List {
                if let state = connection.outbox.state, let workout = state.workout {
                    if workout.paused { Text("Workout paused on iPhone").font(.caption) }
                    else if let timer = workout.timer { WatchRestCard(timer: timer, waiting: waiting) { connection.submit(.rest($0), for: state.cursor) } }
                    if let next = workout.nextSet {
                        WatchSetCard(set: next, unit: state.displayUnit ?? .standard, waiting: waiting || workout.paused) {
                            connection.submit(.completeSet(exerciseID: next.exerciseID, setID: next.id, input: $0), for: state.cursor)
                        }
                        // New values from the iPhone replace what was stepped here.
                        .id(WatchSetCard.identity(next))
                        if workout.canPostpone == true {
                            Button("Later", systemImage: "arrow.down.to.line") {
                                connection.submit(.moveExercise(next.exerciseID, toEnd: true), for: state.cursor)
                            }.disabled(waiting || workout.paused)
                        }
                    } else if workout.pendingSets > 0 {
                        Text("Open Biggz on iPhone to review the remaining sets.").font(.caption)
                    }
                    if let last = workout.lastLogged {
                        Button("Undo last set", systemImage: "arrow.uturn.backward") { connection.submit(.undoSet(last), for: state.cursor) }
                            .disabled(waiting || workout.paused)
                    }
                    Section {
                        if let next = workout.nextSet {
                            NavigationLink("All sets") {
                                List(workout.rows) { set in setLink(set, cursor: state.cursor, current: next.exerciseID) }.navigationTitle("Sets")
                            }.disabled(waiting || workout.paused)
                        }
                        Text("\(workout.completedSets) logged · \(workout.pendingSets) left")
                            .font(.caption).foregroundStyle(.secondary)
                            .sensoryFeedback(.success, trigger: workout.completedSets)
                    }
                    if screen.rules.permission == .denied {
                        Text("To keep Biggz on screen, allow Workouts for Biggz in the Health app.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if screen.canRetry {
                        Button("Keep on screen") { screen.retry() }
                    }
                    Section {
                        Button(workout.pendingSets > 0 ? "End early" : "Finish workout") {
                            finishing = FinishRequest(cursor: state.cursor, early: workout.pendingSets > 0)
                        }.disabled(waiting)
                            .confirmationDialog("Finish this workout?", isPresented: Binding(
                                get: { finishing != nil && !dimmed }, set: { if !$0 && !dimmed { finishing = nil } }
                            ), titleVisibility: .visible, presenting: finishing) { request in
                                Button(request.early ? "End early and save" : "Finish and save", role: .destructive) {
                                    connection.submit(.finish(early: request.early), for: request.cursor)
                                }
                            } message: { request in
                                if request.early { Text("Unfinished sets will stay incomplete.") }
                            }
                    }
                } else {
                    Text(connection.outbox.state == nil ? "Open Biggz on your iPhone to sync a workout." :
                        "No active workout. Start one on your iPhone.")
                }
                Section {
                    if waiting { Label("Waiting for iPhone to save", systemImage: "arrow.triangle.2.circlepath") }
                    if !connection.reachable { Text("iPhone unavailable").font(.caption).foregroundStyle(.secondary) }
                    if let message = connection.message { Text(message).font(.caption) }
                    Button(waiting ? "Retry sync" : "Refresh") { connection.refresh() }
                }
            }
            .navigationTitle("Biggz")
        }
    }

    private var waiting: Bool { connection.outbox.pending != nil }

    private func setLink(_ set: WorkoutCompanionSet, cursor: WorkoutCompanionCursor, current: UUID) -> some View {
        NavigationLink {
            WatchSetEditor(connection: connection, set: set, cursor: cursor, canMoveUp: set.exerciseID != current)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(set.exerciseName)
                Text(set.position ?? (set.row.purpose == .warmUp ? "Warm-up" : "Working set")).font(.caption2).foregroundStyle(.secondary)
            }
        }.disabled(waiting || connection.outbox.state?.workout?.paused == true)
    }
}

private struct WatchSetEditor: View {
    @ObservedObject var connection: WatchWorkoutConnection
    let set: WorkoutCompanionSet
    let cursor: WorkoutCompanionCursor
    let canMoveUp: Bool
    @State private var input: WorkoutSetInput
    @Environment(\.dismiss) private var dismiss

    init(connection: WatchWorkoutConnection, set: WorkoutCompanionSet, cursor: WorkoutCompanionCursor, canMoveUp: Bool) {
        self.canMoveUp = canMoveUp
        self.connection = connection
        self.set = set
        self.cursor = cursor
        _input = State(initialValue: set.suggested ?? set.row.input ?? WorkoutSetInput(
            unit: connection.outbox.state?.displayUnit ?? .standard, prescription: set.row.prescription))
    }

    var body: some View {
        Form {
            if !isCurrent {
                Text("This set changed on iPhone. Go back to review it again.")
            } else {
                if canMoveUp {
                    Button("Do this next", systemImage: "arrow.up.to.line") {
                        connection.submit(.moveExercise(set.exerciseID, toEnd: false), for: cursor)
                        if connection.outbox.pending != nil { dismiss() }
                    }.disabled(connection.outbox.pending != nil)
                }
                Section("Actual result") {
                    if let amountLabel {
                        TextField(sides ? "Left \(amountLabel.lowercased())" : amountLabel, text: $input.amount)
                    }
                    if set.measurement.repCounting != nil {
                        TextField(sides ? "Left reps" : set.measurement.repCounting == .perSide ? "Reps per side" : "Reps", text: $input.reps)
                        HStack {
                            Button { adjustReps(-1) } label: { Image(systemName: "minus") }.accessibilityLabel("Decrease reps")
                            Spacer()
                            Button { adjustReps(1) } label: { Image(systemName: "plus") }.accessibilityLabel("Increase reps")
                        }.buttonStyle(.borderless)
                    }
                    if set.measurement.repCounting == .perSide || set.measurement.repCounting == nil {
                        Toggle("Log each side", isOn: Binding(get: { input.separateSides == true }, set: { split in
                            input.separateSides = split
                            if split {
                                if input.rightReps.isEmpty { input.rightReps = input.reps }
                                if input.rightAmount == nil, set.measurement.repCounting == nil { input.rightAmount = input.amount }
                            } else { input.rightAmount = nil }
                        }))
                    }
                    if sides {
                        if set.measurement.repCounting != nil { TextField("Right reps", text: $input.rightReps) }
                        if let amountLabel {
                            TextField("Right \(amountLabel.lowercased())", text: Binding(get: { input.rightAmount ?? "" },
                                set: { input.rightAmount = $0.isEmpty ? nil : $0 }))
                        }
                    }
                }
                Section("Effort") {
                    TextField("Actual RIR", text: $input.rir)
                    TextField("Actual RPE", text: $input.rpe)
                    Toggle("Reached failure", isOn: $input.failure)
                }
                Button("Log set") {
                    connection.submit(.completeSet(exerciseID: set.exerciseID, setID: set.id, input: input), for: cursor)
                    if connection.outbox.pending != nil { dismiss() }
                }.disabled(!valid || connection.outbox.pending != nil)
            }
        }.navigationTitle(set.exerciseName).sensoryFeedback(.selection, trigger: input.reps)
    }

    private var isCurrent: Bool { cursor == connection.outbox.state?.cursor }
    private var sides: Bool { self.set.measurement.repCounting == .separateSides || input.separateSides == true }

    private var amountLabel: String? {
        switch set.measurement {
        case .weightReps(let basis, _): basis == .perDumbbell ? "\(input.unit.rawValue) per dumbbell" : "Load (\(input.unit.rawValue))"
        case .addedLoad: "Added load (\(input.unit.rawValue))"
        case .assistance: "Assistance (\(input.unit.rawValue))"
        case .bodyweight: nil
        case .duration: "Seconds"
        case .distance: "Meters"
        case .machineSetting: "Machine setting"
        }
    }

    private var valid: Bool { self.set.measurement.accepts(input) }

    private func adjustReps(_ step: Int) {
        let current = min(max(0, Int(input.reps) ?? 0), 100_000)
        input.reps = String(max(0, current + step))
    }
}
