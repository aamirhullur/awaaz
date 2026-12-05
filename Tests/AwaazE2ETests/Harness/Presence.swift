import CoreGraphics
import Foundation
import Synchronization

// ADR 0013 D342
nonisolated struct Presence: Equatable {
    static let needed: TimeInterval = 300
    static let echo: TimeInterval = 0.5

    private(set) var lastSeen: Date?
    private(set) var posts: [Date] = []

    static func letsPointerTestsRun(away: TimeInterval?) -> Bool {
        away.map { $0 >= needed } ?? false
    }

    mutating func posted(at time: Date) {
        posts.append(time)
    }

    mutating func away(lastInput: Date, now: Date) -> TimeInterval? {
        let ours = posts.contains { abs($0.timeIntervalSince(lastInput)) < Self.echo }
        if !ours { lastSeen = max(lastSeen ?? lastInput, lastInput) }
        return lastSeen.map { now.timeIntervalSince($0) }
    }
}

// ADR 0013 D342
nonisolated enum Pointer {
    private static let presence = Mutex(Presence())

    static var location: CGPoint? { CGEvent(source: nil)?.location }

    static func move(to point: CGPoint) {
        post([.mouseMoved], at: point)
    }

    static func click(at point: CGPoint) {
        post([.leftMouseDown, .leftMouseUp], at: point)
    }

    static func away() -> TimeInterval? {
        let idle = CGEventSource.secondsSinceLastEventType(
            .hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        let now = Date()
        return presence.withLock { $0.away(lastInput: now.addingTimeInterval(-idle), now: now) }
    }

    private static func post(_ types: [CGEventType], at point: CGPoint) {
        for type in types {
            presence.withLock { $0.posted(at: Date()) }
            CGEvent(
                mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                mouseButton: .left
            )?.post(tap: .cghidEventTap)
        }
    }
}
