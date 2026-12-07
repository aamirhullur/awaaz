import Carbon
import CoreGraphics
import Foundation
import Synchronization

// ADR 0013 D342
nonisolated struct Presence: Equatable {
    enum Refusal: Error, Equatable {
        case neverAway
        case away(seconds: Int)
        case cannotListen
        case secureInput
        case personBack(Stranger?)
        case cannotPost
    }

    struct Stranger: Equatable {
        let type: UInt32
        let pid: Int64
    }

    struct Senses: Equatable {
        var now: TimeInterval
        var idle: TimeInterval
        var mayListen = true
        var secureInput = false
    }

    static let needed: TimeInterval = 300
    static let marker: Int64 = 0x4157_415A_5445_5354
    static let postLands: TimeInterval = 0.25

    private(set) var listening = false
    private(set) var checked: TimeInterval?
    private(set) var blind = false
    private(set) var personBack = false
    private(set) var stranger: Stranger?
    private var posted: TimeInterval?
    private(set) var personLast: TimeInterval?

    func startsTap(mayListen: Bool) -> Bool { mayListen && !listening && !personBack }

    mutating func listens() {
        listening = true
    }

    mutating func check(_ senses: Senses) -> Refusal? {
        guard senses.mayListen, listening else { return .cannotListen }
        if checked == nil, !personBack, !blind, !senses.secureInput {
            notes(input: senses.now - senses.idle)
            let quiet = senses.now - (personLast ?? senses.now - senses.idle)
            guard quiet >= Self.needed else { return .away(seconds: Int(quiet)) }
            checked = senses.now
        }
        return refusal(senses)
    }

    mutating func refusal(_ senses: Senses) -> Refusal? {
        guard listening else { return .cannotListen }
        if senses.secureInput { blind = true }
        if blind { return .secureInput }
        guard let checked else { return .neverAway }
        let input = senses.now - senses.idle
        if input > checked, input > (posted ?? checked) + Self.postLands { personBack = true }
        return personBack ? .personBack(stranger) : nil
    }

    // ADR 0013 D351
    mutating func posts(at now: TimeInterval, idle: TimeInterval) {
        notes(input: now - idle)
        posted = now
    }

    private mutating func notes(input: TimeInterval) {
        guard input > (posted ?? -.infinity) + Self.postLands else { return }
        personLast = max(personLast ?? input, input)
    }

    mutating func saw(userData: Int64, type: UInt32, pid: Int64) {
        guard userData != Self.marker else { return }
        if !personBack { stranger = Stranger(type: type, pid: pid) }
        personBack = true
    }

    mutating func stopsListening() {
        listening = false
        personBack = true
    }
}

// ADR 0013 D342
nonisolated enum Pointer {
    static let listensTo = CGEventMask.max
    private static let presence = Mutex(Presence())

    static var location: CGPoint? { CGEvent(source: nil)?.location }

    static func check() -> Presence.Refusal? {
        let mayListen = CGPreflightListenEventAccess()
        if presence.withLock({ $0.startsTap(mayListen: mayListen) }), Listener.start() {
            presence.withLock { $0.listens() }
        }
        let senses = senses(mayListen: mayListen)
        return presence.withLock { $0.check(senses) }
    }

    static func refusal() -> Presence.Refusal? {
        let senses = senses(mayListen: true)
        return presence.withLock { $0.refusal(senses) }
    }

    static func stillAllowed() throws {
        if let refusal = refusal() { try Skip.becausePointerRefused(refusal) }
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

    static func sequence<Event>(
        _ types: [CGEventType], make: (CGEventType) -> Event?, refusal: () -> Presence.Refusal?,
        post: (Event) -> Void
    ) -> Presence.Refusal? {
        let events = types.compactMap(make)
        guard events.count == types.count else { return .cannotPost }
        if let refusal = refusal() { return refusal }
        for event in events { post(event) }
        return nil
    }

    static func saw(userData: Int64, type: UInt32, pid: Int64) {
        presence.withLock { $0.saw(userData: userData, type: type, pid: pid) }
    }

    static func stopsListening() {
        presence.withLock { $0.stopsListening() }
    }

    static func posts() {
        let now = ProcessInfo.processInfo.systemUptime
        let idle = idle()
        presence.withLock { $0.posts(at: now, idle: idle) }
    }

    private static func idle() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(
            .hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }

    private static func senses(mayListen: Bool) -> Presence.Senses {
        Presence.Senses(
            now: ProcessInfo.processInfo.systemUptime,
            idle: idle(),
            mayListen: mayListen, secureInput: IsSecureEventInputEnabled())
    }

    private static func send(_ types: [CGEventType], at point: CGPoint) -> Presence.Refusal? {
        sequence(types, make: { event($0, at: point) }, refusal: refusal) { event in
            posts()
            event.post(tap: .cghidEventTap)
        }
    }

    private static func event(_ type: CGEventType, at point: CGPoint) -> CGEvent? {
        let event = CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
        return event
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
                Pointer.saw(
                    userData: event.getIntegerValueField(.eventSourceUserData), type: type.rawValue,
                    pid: event.getIntegerValueField(.eventSourceUnixProcessID))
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
            Pointer.posts()
            event.postToPid(pid)
        }
    }
}
