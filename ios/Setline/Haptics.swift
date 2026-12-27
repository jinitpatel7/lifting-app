import SwiftUI
import UIKit

/// Every vibration in the app. Each moment keeps one feel, so it can be told apart without looking.
@MainActor
enum Haptics {
    enum Kind {
        /// Moving between choices, and small changes such as pausing.
        case select, tap
        /// One plate, or one second of the countdown before rest ends.
        case tick
        /// A workout begins.
        case start
        /// Two quick thuds, like a plate landing. Three when it was the exercise's last set.
        case setLogged, exerciseDone
        case restOver, record, success, error
    }

    /// The switch in Settings.
    static let key = "haptics"
    private static var last = Date.distantPast
    private static let selection = UISelectionFeedbackGenerator()
    private static let notice = UINotificationFeedbackGenerator()
    private static let impacts = [UIImpactFeedbackGenerator.FeedbackStyle.light, .medium, .heavy, .rigid].map { ($0, UIImpactFeedbackGenerator(style: $0)) }

    static func play(_ kind: Kind) {
        guard UserDefaults.standard.object(forKey: key) as? Bool ?? true else { return }
        // One tap can cause two events. The first one is enough.
        let now = Date(), minor = kind == .select || kind == .tap
        if minor, now.timeIntervalSince(last) < 0.06 { return }
        last = now
        switch kind {
        case .select: selection.selectionChanged()
        case .tap: hit(.light)
        case .tick: hit(.rigid, 0.5)
        case .start: hit(.medium)
        case .setLogged: series([(.heavy, 1, 0), (.rigid, 0.6, 90)])
        case .exerciseDone: series([(.heavy, 1, 0), (.rigid, 0.7, 90), (.heavy, 1, 150)])
        case .record: series([(.medium, 0.6, 0), (.medium, 0.8, 110), (.heavy, 1, 110), (.heavy, 1, 160)])
        case .restOver: notice.notificationOccurred(.warning)
        case .success: notice.notificationOccurred(.success)
        case .error: notice.notificationOccurred(.error)
        }
    }

    private static func hit(_ style: UIImpactFeedbackGenerator.FeedbackStyle, _ strength: CGFloat = 1) {
        impacts.first { $0.0 == style }?.1.impactOccurred(intensity: strength)
    }

    /// Each step waits its own number of milliseconds first.
    private static func series(_ steps: [(UIImpactFeedbackGenerator.FeedbackStyle, CGFloat, Int)]) {
        Task {
            for (style, strength, wait) in steps {
                if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
                hit(style, strength)
            }
        }
    }
}

extension View {
    /// Vibrates when the value changes.
    func haptic<Value: Equatable>(_ kind: Haptics.Kind, trigger: Value) -> some View {
        onChange(of: trigger) { Haptics.play(kind) }
    }
}
