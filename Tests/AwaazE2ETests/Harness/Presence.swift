import Carbon
import CoreGraphics
import Foundation
import Synchronization

// ADR 0013 D342
nonisolated struct Presence: Equatable {
    enum Refusal: Error, Equatable {
        case neverAway
        case away(seconds: Int, by: Stranger? = nil)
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
        var tapOn = true
    }

    static let needed: TimeInterval = 300
    static let marker: Int64 = 0x4157_415A_5445_5354
    static let postLands: TimeInterval = 0.25

    // ADR 0013 D396
    static func idle(onRunner: Bool, clock: () -> TimeInterval) -> TimeInterval {
        onRunner ? .infinity : clock()
    }

    private(set) var listening = false
    private(set) var checked: TimeInterval?
    private(set) var blind = false
    private(set) var personBack = false
    private(set) var stranger: Stranger?
    private var posted: TimeInterval?
    private(set) var personLast: TimeInterval?
    private(set) var unwatched = false
    private(set) var ours: Set<Int64> = []
    private(set) var lastBy: Stranger?

    func startsTap(mayListen: Bool) -> Bool { mayListen && !listening && !personBack && !unwatched }

    // ADR 0013 D351
    mutating func listens(mayListen: Bool, startTap: () -> Bool, sense: () -> Senses) -> Senses {
        guard startsTap(mayListen: mayListen), startTap() else { return sense() }
        listening = true
        let senses = sense()
        personLast = senses.now - senses.idle
        return senses
    }

    mutating func posts(
        mayListen: Bool, startTap: () -> Bool, sense: () -> Senses, _ post: () -> Void
    ) {
        let senses = listens(mayListen: mayListen, startTap: startTap, sense: sense)
        if !listening { unwatched = true }
        notes(senses)
        posted = max(posted ?? senses.now, senses.now)
        post()
    }

    mutating func sends(_ count: Int, sense: () -> Senses, _ post: (Int) -> Void) -> Refusal? {
        var senses = sense()
        if let refusal = refusal(senses) { return refusal }
        for index in 0..<count {
            if index > 0 {
                senses = sense()
                notes(senses)
            }
            posted = max(posted ?? senses.now, senses.now)
            post(index)
        }
        return nil
    }

    mutating func check(mayListen: Bool, startTap: () -> Bool, sense: () -> Senses) -> Refusal? {
        check(listens(mayListen: mayListen, startTap: startTap, sense: sense))
    }

    mutating func check(_ senses: Senses) -> Refusal? {
        notes(senses)
        guard senses.mayListen, listening, !unwatched, let personLast else { return .cannotListen }
        if checked == nil, !personBack, !blind {
            let quiet = senses.now - personLast
            guard quiet >= Self.needed else { return .away(seconds: Int(quiet), by: lastBy) }
            checked = senses.now
        }
        return decision()
    }

    mutating func refusal(_ senses: Senses) -> Refusal? {
        notes(senses)
        return decision()
    }

    init() {}

    init(driving pid: Int64) {
        ours = [pid]
    }

    mutating func drives(_ pid: Int64) {
        ours.insert(pid)
    }

    mutating func saw(userData: Int64, type: UInt32, pid: Int64, at now: TimeInterval) {
        guard userData != Self.marker, !ours.contains(pid) else {
            posted = max(posted ?? now, now)
            return
        }
        person(at: now, Stranger(type: type, pid: pid))
    }

    mutating func stopsListening() {
        listening = false
        personBack = true
    }

    private func decision() -> Refusal? {
        guard listening, !unwatched else { return .cannotListen }
        if blind { return .secureInput }
        guard checked != nil else { return .neverAway }
        return personBack ? .personBack(stranger) : nil
    }

    private mutating func notes(_ senses: Senses) {
        if senses.secureInput { blind = true }
        guard listening else { return }
        guard senses.tapOn else { return stopsListening() }
        let input = senses.now - senses.idle
        if input > (posted ?? -.infinity) + Self.postLands { person(at: input, nil) }
    }

    private mutating func person(at time: TimeInterval, _ seen: Stranger?) {
        guard let checked, time > checked else {
            if time > personLast ?? -.infinity {
                personLast = time
                lastBy = seen
            }
            return
        }
        if !personBack { stranger = seen }
        personBack = true
    }
}

// ADR 0013 D342
nonisolated enum Pointer {
    static let listensTo = CGEventMask.max
    private static let presence = Mutex(Presence(driving: Int64(getpid())))
    private static let tap = Mutex<CFMachPort?>(nil)

    static var location: CGPoint? { CGEvent(source: nil)?.location }

    static func check() -> Presence.Refusal? {
        let mayListen = CGPreflightListenEventAccess()
        return presence.withLock {
            $0.check(mayListen: mayListen, startTap: Listener.start) {
                senses(mayListen: mayListen)
            }
        }
    }

    static func refusal() -> Presence.Refusal? {
        presence.withLock { $0.refusal(senses(mayListen: true)) }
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
        _ types: [CGEventType], make: (CGEventType) -> Event?,
        send: ([Event]) -> Presence.Refusal?
    ) -> Presence.Refusal? {
        let events = types.compactMap(make)
        guard events.count == types.count else { return .cannotPost }
        return send(events)
    }

    static func drives(_ pid: pid_t) {
        presence.withLock { $0.drives(Int64(pid)) }
    }

    static func saw(userData: Int64, type: UInt32, pid: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        presence.withLock { $0.saw(userData: userData, type: type, pid: pid, at: now) }
    }

    static func stopsListening() {
        presence.withLock { $0.stopsListening() }
    }

    static func posts(_ post: () -> Void) {
        let mayListen = CGPreflightListenEventAccess()
        presence.withLock {
            $0.posts(
                mayListen: mayListen, startTap: Listener.start,
                sense: { senses(mayListen: mayListen) }, post)
        }
    }

    // ADR 0013 D355
    private static func senses(mayListen: Bool) -> Presence.Senses {
        Presence.Senses(
            now: ProcessInfo.processInfo.systemUptime,
            idle: Presence.idle(onRunner: E2EEnvironment.onHostedRunner) {
                CGEventSource.secondsSinceLastEventType(
                    .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            },
            mayListen: mayListen, secureInput: IsSecureEventInputEnabled(),
            tapOn: tap.withLock { $0.map { CGEvent.tapIsEnabled(tap: $0) } ?? false })
    }

    private static func send(_ types: [CGEventType], at point: CGPoint) -> Presence.Refusal? {
        sequence(types, make: { event($0, at: point) }, send: deliver)
    }

    private static func deliver(_ events: [CGEvent]) -> Presence.Refusal? {
        presence.withLock { state in
            state.sends(events.count, sense: { senses(mayListen: true) }) {
                events[$0].post(tap: .cghidEventTap)
            }
        }
    }

    struct Wheel: CustomStringConvertible {
        var lines: Int32 = 0
        var pixels: Int32 = 0
        var phase: Int64 = 0
        var momentum: Int64 = 0

        var description: String {
            lines != 0
                ? "wheel lines \(lines)"
                : "wheel pixels \(pixels) phase \(phase) momentum \(momentum)"
        }
    }

    // ADR 0011 D384
    static func scroll(_ wheel: Wheel, at point: CGPoint) throws {
        let refusal = sequence(
            [CGEventType.scrollWheel], make: { _ in wheelEvent(wheel, at: point) }, send: deliver)
        if let refusal { try Skip.becausePointerRefused(refusal) }
    }

    // ADR 0011 D384
    static func mouse(_ type: CGEventType, at point: CGPoint) throws {
        if let refusal = send([type], at: point) { try Skip.becausePointerRefused(refusal) }
    }

    private static func wheelEvent(_ wheel: Wheel, at point: CGPoint) -> CGEvent? {
        let continuous = wheel.lines == 0
        let event = CGEvent(
            scrollWheelEvent2Source: nil, units: continuous ? .pixel : .line, wheelCount: 1,
            wheel1: continuous ? wheel.pixels : wheel.lines, wheel2: 0, wheel3: 0)
        event?.location = point
        event?.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
        event?.setIntegerValueField(.scrollWheelEventScrollPhase, value: wheel.phase)
        event?.setIntegerValueField(.scrollWheelEventMomentumPhase, value: wheel.momentum)
        event?.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
        return event
    }

    private static func event(_ type: CGEventType, at point: CGPoint) -> CGEvent? {
        let event = CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
        return event
    }

    private enum Listener {
        static func start() -> Bool {
            tap.withLock { stored in
                guard
                    let made = CGEvent.tapCreate(
                        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                        eventsOfInterest: Pointer.listensTo, callback: heard, userInfo: nil)
                else { return false }
                let source = CFMachPortCreateRunLoopSource(nil, made, 0)
                let thread = Thread {
                    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
                    CFRunLoopRun()
                }
                thread.name = "e2e presence"
                thread.start()
                stored = made
                return true
            }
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
            Pointer.posts { event.postToPid(pid) }
        }
    }
}
