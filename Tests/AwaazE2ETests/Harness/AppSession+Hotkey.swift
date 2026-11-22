import AppKit
import Foundation

@testable import Awaaz

// ADR 0004 D45
enum KeyStep: Sendable {
    case press
    case release
    case tap
    case doubleTap
    case escape
    case otherKey
}

struct Pill: Equatable {
    let caption: String
    let hint: String
    let showsLockBadge: Bool
}

extension AppSession {
    // ADR 0013 D129
    static let keyGap: TimeInterval = 0.05

    // ADR 0013 D130
    private static var nextKeyTime: TimeInterval = 0

    // ADR 0013 D131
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

    var pillWindow: AXElement? {
        windows.first { $0.identifier == PreviewPanel.identifier.rawValue }
    }

    var pill: Pill? {
        guard let window = pillWindow, let caption = window.first(.id("pill.caption")) else {
            return nil
        }
        return Pill(
            caption: caption.snapshot.text ?? "",
            hint: window.first(.id("pill.hint"))?.snapshot.text ?? "",
            showsLockBadge: window.first(.id("pill.lockBadge")) != nil)
    }

    func waitForLock(timeout: Duration = .seconds(10)) async throws {
        try await Wait.until("the pill's lock badge", timeout: timeout) {
            self.pill?.showsLockBadge == true
        }
    }

    func waitForPillGone(timeout: Duration = .seconds(10)) async throws {
        try await Wait.until("the pill to go", timeout: timeout) { self.pillWindow == nil }
    }

    var landings: [String] {
        LandingLog.lines(in: E2EMode.landingLog(in: root))
    }
}
