import CoreGraphics
import Foundation
import Synchronization

// ADR 0013 D342
nonisolated struct Presence: Equatable {
    enum Refusal: Error, Equatable {
        case neverAway
        case away(seconds: Int)
        case cannotListen
        case personBack
    }

    static let needed: TimeInterval = 300
    static let marker: Int64 = 0x4157_415A_5445_5354

    private(set) var listening = false
    private(set) var checked = false
    private(set) var personBack = false

    mutating func listens() {
        listening = true
    }

    mutating func check(idle: TimeInterval) -> Refusal? {
        guard listening else { return .cannotListen }
        guard !personBack else { return .personBack }
        if checked { return nil }
        guard idle >= Self.needed else { return .away(seconds: Int(idle)) }
        checked = true
        return nil
    }

    mutating func saw(userData: Int64) {
        if userData != Self.marker { personBack = true }
    }

    mutating func stopsListening() {
        listening = false
        personBack = true
    }

    func refusal() -> Refusal? {
        guard listening else { return .cannotListen }
        guard checked else { return .neverAway }
        return personBack ? .personBack : nil
    }
}

// ADR 0013 D342
nonisolated enum Pointer {
    private static let presence = Mutex(Presence())

    static var location: CGPoint? { CGEvent(source: nil)?.location }

    static func check() -> Presence.Refusal? {
        if !presence.withLock(\.listening), Listener.start() {
            presence.withLock { $0.listens() }
        }
        let idle = CGEventSource.secondsSinceLastEventType(
            .hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        return presence.withLock { $0.check(idle: idle) }
    }

    static func move(to point: CGPoint) throws {
        try post([.mouseMoved], at: point)
    }

    static func click(at point: CGPoint) throws {
        try post([.leftMouseDown, .leftMouseUp], at: point)
    }

    static func saw(userData: Int64) {
        presence.withLock { $0.saw(userData: userData) }
    }

    static func stopsListening() {
        presence.withLock { $0.stopsListening() }
    }

    private static func post(_ types: [CGEventType], at point: CGPoint) throws {
        for type in types {
            if let refusal = presence.withLock({ $0.refusal() }) {
                try Skip.becausePointerRefused(refusal)
            }
            guard
                let event = CGEvent(
                    mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                    mouseButton: .left)
            else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
            event.post(tap: .cghidEventTap)
        }
    }

    private enum Listener {
        static let mask: CGEventMask = [
            CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged, .scrollWheel,
            .keyDown, .keyUp, .flagsChanged,
        ].reduce(0) { $0 | (1 << $1.rawValue) }

        static func start() -> Bool {
            guard
                let tap = CGEvent.tapCreate(
                    tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                    eventsOfInterest: mask, callback: heard, userInfo: nil)
            else { return false }
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            let thread = Thread {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                CFRunLoopRun()
            }
            thread.name = "e2e presence"
            thread.start()
            return true
        }

        static let heard: CGEventTapCallBack = { _, type, event, _ in
            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                Pointer.stopsListening()
            default:
                Pointer.saw(userData: event.getIntegerValueField(.eventSourceUserData))
            }
            return Unmanaged.passUnretained(event)
        }
    }
}
