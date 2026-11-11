import AppKit
import Foundation

@testable import Awaaz

/// What a hand does with the push-to-talk key, as the journeys write it. A tap is a press and
/// its release; a double tap is two taps, whose second press locks the take.
enum KeyStep: Sendable {
    case press
    case release
    case tap
    case doubleTap
    case escape
    /// An ordinary key while the hotkey's modifiers are held, as for Command C.
    case otherKey
}

/// The preview pill as the person reads it.
struct Pill: Equatable {
    let caption: String
    let hint: String
    let showsLockBadge: Bool
}

extension AppSession {
    /// The gap between two keys of a burst: well inside a tap and a lock window, as a quick
    /// hand makes them.
    static let keyGap: TimeInterval = 0.05

    /// When the next key may go down: a burst's keys are timed ahead of now, and the next burst
    /// starts after them, as the decoder reads the times in order.
    private static var nextKeyTime: TimeInterval = 0

    /// Posts `steps` to this launch's hotkey as one burst, a key every `keyGap` from now on the
    /// uptime clock, so they reach the app's key reader together and in order, ahead of the
    /// app, as a burst of real keys reaches the tap. Only the E2E app listens; nothing reaches
    /// the keyboard, the event stream or another app.
    func keys(_ steps: KeyStep...) {
        let keys = steps.flatMap { step -> [PostedKeys.Key] in
            switch step {
            case .press: [.press]
            case .release: [.release]
            case .tap: [.press, .release]
            case .doubleTap: [.press, .release, .press, .release]
            case .escape: [.escape]
            case .otherKey: [.otherKey]
            }
        }
        let start = max(ProcessInfo.processInfo.systemUptime, Self.nextKeyTime)
        let burst = PostedKeys(
            keys.enumerated().map { index, key in
                PostedKeys.Stroke(key: key, time: start + Double(index) * Self.keyGap)
            })
        Self.nextKeyTime = start + Double(keys.count) * Self.keyGap
        DistributedNotificationCenter.default().postNotificationName(
            PostedKeys.name, object: nil, userInfo: burst.userInfo, deliverImmediately: true)
    }

    /// The pill's window while it is on screen.
    var pillWindow: AXElement? {
        windows.first { $0.identifier == PreviewPanel.identifier.rawValue }
    }

    /// The pill now, nil while it is off screen.
    var pill: Pill? {
        guard let window = pillWindow, let caption = window.first(.id("pill.caption")) else {
            return nil
        }
        return Pill(
            caption: caption.snapshot.text ?? "",
            hint: window.first(.id("pill.hint"))?.snapshot.text ?? "",
            showsLockBadge: window.first(.id("pill.lockBadge")) != nil)
    }

    /// Waits until the pill shows a locked take: on screen with its lock badge.
    func waitForLock(timeout: Duration = .seconds(10)) async throws {
        try await Wait.until("the pill's lock badge", timeout: timeout) {
            self.pill?.showsLockBadge == true
        }
    }

    /// Waits until the pill has left the screen.
    func waitForPillGone(timeout: Duration = .seconds(10)) async throws {
        try await Wait.until("the pill to go", timeout: timeout) { self.pillWindow == nil }
    }

    /// What this launch's takes pasted, oldest first, one per take that landed.
    var landings: [String] {
        LandingLog.lines(in: E2EMode.landingLog(in: root))
    }
}
