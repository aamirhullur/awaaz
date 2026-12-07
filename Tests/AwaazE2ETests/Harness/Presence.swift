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

    var startsTap: Bool { !listening && !personBack }

    mutating func listens() {
        listening = true
    }

    mutating func check(idle: TimeInterval, mayListen: Bool) -> Refusal? {
        guard mayListen, listening else { return .cannotListen }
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
    static let listensTo = CGEventMask.max
    private static let presence = Mutex(Presence())

    static var location: CGPoint? { CGEvent(source: nil)?.location }

    static func check() -> Presence.Refusal? {
        if presence.withLock(\.startsTap), Listener.start() {
            presence.withLock { $0.listens() }
        }
        let idle = CGEventSource.secondsSinceLastEventType(
            .hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        let mayListen = CGPreflightListenEventAccess()
        return presence.withLock { $0.check(idle: idle, mayListen: mayListen) }
    }

    static func refusal() -> Presence.Refusal? {
        presence.withLock { $0.refusal() }
    }

    static func move(to point: CGPoint) throws {
        if let refusal = send([.mouseMoved], at: point) { try Skip.becausePointerRefused(refusal) }
    }

    static func click(at point: CGPoint) throws {
        if let refusal = send([.leftMouseDown, .leftMouseUp], at: point) {
            try Skip.becausePointerRefused(refusal)
        }
    }

    static func moveBackIfAllowed(to point: CGPoint) {
        _ = send([.mouseMoved], at: point)
    }

    static func sequence(
        _ types: [CGEventType], refusal: () -> Presence.Refusal?, post: (CGEventType) -> Void
    ) -> Presence.Refusal? {
        if let refusal = refusal() { return refusal }
        for type in types { post(type) }
        return nil
    }

    static func saw(userData: Int64) {
        presence.withLock { $0.saw(userData: userData) }
    }

    static func stopsListening() {
        presence.withLock { $0.stopsListening() }
    }

    private static func send(_ types: [CGEventType], at point: CGPoint) -> Presence.Refusal? {
        sequence(types, refusal: refusal) { type in
            guard
                let event = CGEvent(
                    mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                    mouseButton: .left)
            else { return }
            event.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
            event.post(tap: .cghidEventTap)
        }
    }

    private enum Listener {
        static func start() -> Bool {
            guard
                let tap = CGEvent.tapCreate(
                    tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                    eventsOfInterest: Pointer.listensTo, callback: heard, userInfo: nil)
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

extension Keyboard {
    // ADR 0013 D169
    static func press(_ key: CGKeyCode, flags: CGEventFlags = [], to pid: pid_t) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            else { continue }
            event.flags = flags
            // ADR 0013 D342
            event.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
            event.postToPid(pid)
        }
    }
}
