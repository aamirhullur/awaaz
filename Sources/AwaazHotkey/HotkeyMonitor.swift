import ApplicationServices
import AwaazCore
import CoreGraphics
import Foundation
import KeyboardShortcuts
import Synchronization
import os

// ADR 0004 D79
/// Watches the push-to-talk key through a listen-only CGEvent tap on modifier changes that runs on its own thread, and streams its edges.
public final class HotkeyMonitor: Sendable {
    private struct State {
        var tap: CFMachPort?
        var keyTap: CFMachPort?
        var keySource: CFRunLoopSource?
        var runLoop: CFRunLoop?
        var continuation: AsyncStream<KeyEdge>.Continuation?
        var reader: KeyEdgeReader
        var comboTask: Task<Void, Never>?
        var stopping = false
    }

    // ADR 0013 D398
    struct TapEvent {
        var type: CGEventType
        var keyCode: Int64 = 0
        var flags: CGEventFlags = []
        var isAutorepeat = false
        var userData: Int64 = 0
        var timestamp: UInt64 = 0
    }

    // ADR 0004 D87
    struct KeyTime: Equatable, Sendable {
        enum Unit: String, Sendable {
            case nanoseconds
            case hostTicks = "host ticks"
        }

        let seconds: Double
        let unit: Unit
    }

    struct Timebase: Sendable {
        let numer: UInt64
        let denom: UInt64

        static let host: Timebase = {
            var info = mach_timebase_info_data_t()
            mach_timebase_info(&info)
            return Timebase(numer: UInt64(info.numer), denom: UInt64(info.denom))
        }()
    }

    // ADR 0004 D36
    static let hotkeyMask = mask(of: .flagsChanged)
    static let keyMask = mask(of: .keyDown)
    static let keyTimeWindow: UInt64 = 10_000_000_000

    private let hotkey: Hotkey
    private let keys: PersonKeys
    private let state: Mutex<State>

    /// A monitor for the key that records the person's key downs into keys.
    public init(hotkey: Hotkey, keys: PersonKeys) {
        self.hotkey = hotkey
        self.keys = keys
        state = Mutex(State(reader: KeyEdgeReader(hotkey: hotkey)))
    }

    /// True while the tap is installed and delivering edges.
    public var isActive: Bool {
        state.withLock { $0.tap != nil }
    }

    // ADR 0004 D78
    /// Installs the tap and streams its edges.
    public func edges() -> AsyncStream<KeyEdge> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: KeyEdge.self, bufferingPolicy: .unbounded)
        stop()
        guard AXIsProcessTrusted() else {
            Log.hotkey.error("accessibility is not granted, the hotkey tap was not created")
            continuation.finish()
            return stream
        }
        // ADR 0004 D37
        let installed: Bool = state.withLock { state in
            state.tap = tap(for: Self.hotkeyMask)
            guard state.tap != nil else { return false }
            state.continuation = continuation
            state.stopping = false
            if let shortcut = hotkey.shortcut {
                state.comboTask = Task { @MainActor [weak self] in
                    for await event in KeyboardShortcuts.events(for: shortcut) {
                        self?.comboKey(isDown: event == .keyDown)
                    }
                }
            }
            return true
        }
        guard installed else {
            Log.hotkey.error("the hotkey event tap could not be created")
            continuation.finish()
            return stream
        }
        continuation.onTermination = { [weak self] _ in self?.stop() }
        keys.onWatchChange { [weak self] in self?.pasteWatchChanged() }
        let thread = Thread { [self] in run() }
        thread.name = "com.razah.awaaz.hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        Log.hotkey.info("hotkey tap installed for \(self.hotkey.logName, privacy: .public)")
        return stream
    }

    // ADR 0004 D77
    /// Removes the tap and finishes the stream; safe to call more than once.
    public func stop() {
        let continuation: AsyncStream<KeyEdge>.Continuation? = state.withLock { state in
            state.stopping = true
            state.comboTask?.cancel()
            state.comboTask = nil
            Self.removeKeyTap(&state)
            if let tap = state.tap {
                CGEvent.tapEnable(tap: tap, enable: false)
                CFMachPortInvalidate(tap)
            }
            if let runLoop = state.runLoop {
                CFRunLoopStop(runLoop)
            }
            state.tap = nil
            state.runLoop = nil
            state.reader = KeyEdgeReader(hotkey: hotkey)
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }

    // ADR 0004 D76
    /// Watches keystrokes for Escape while watched, held, or a press or release is unread.
    public func watchKeys(_ watched: Bool, read: Int) {
        state.withLock { state in
            state.reader.watch(watched, read: read)
            syncKeyTap(&state)
        }
    }

    private func run() {
        let ready: Bool = state.withLock { state in
            guard !state.stopping, let tap = state.tap else { return false }
            let runLoop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(runLoop, source, .commonModes)
            state.runLoop = runLoop
            // ADR 0004 D38
            syncKeyTap(&state)
            return true
        }
        guard ready else { return }
        CFRunLoopRun()
        Log.hotkey.debug("hotkey tap thread finished")
    }

    func handle(_ event: TapEvent) {
        // ADR 0004 D87
        if event.type == .keyDown, !recordKeyDown(event) {
            return
        }
        switch event.type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.hotkey.notice("the system disabled a hotkey tap, re-enabling it")
            state.withLock { state in
                for tap in [state.tap, state.keyTap].compactMap(\.self) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
        case .keyDown where event.isAutorepeat:
            break
        default:
            // ADR 0004 D39
            let time = ProcessInfo.processInfo.systemUptime
            let seen = ContinuousClock.now
            state.withLock { state in
                let edge = state.reader.edge(
                    keyCode: event.keyCode, flags: event.flags, type: event.type, at: time,
                    seen: seen)
                deliver(edge, &state)
            }
        }
    }

    public func benchEvents(_ count: Int) {
        for index in 0..<count {
            let key = TapEvent(
                type: .flagsChanged, keyCode: 56, flags: index % 2 == 0 ? .maskShift : [],
                timestamp: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
            handle(key)
        }
    }

    private func recordKeyDown(_ event: TapEvent) -> Bool {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let time = Self.uptime(of: event.timestamp, at: now)
        guard keys.keyDown(userData: event.userData, at: time?.seconds) else {
            Log.hotkey.debug("a key Awaaz posted reached the key tap")
            return false
        }
        if let unit = time?.unit.rawValue {
            Log.hotkey.debug("a person's key, stamped in \(unit, privacy: .public)")
        } else {
            Log.hotkey.debug("a person's key, stamped in neither unit within 10 s: no input")
        }
        return true
    }

    // ADR 0004 D87
    static func uptime(
        of timestamp: UInt64, at now: UInt64, timebase: Timebase = .host
    ) -> KeyTime? {
        var readings: [(nanoseconds: UInt64, unit: KeyTime.Unit)] = [(timestamp, .nanoseconds)]
        let (ticks, overflow) = timestamp.multipliedReportingOverflow(by: timebase.numer)
        if !overflow {
            readings.append((ticks / timebase.denom, .hostTicks))
        }
        let recent = readings.filter {
            $0.nanoseconds <= now && now - $0.nanoseconds <= keyTimeWindow
        }
        guard let reading = recent.min(by: { $0.nanoseconds < $1.nanoseconds }) else {
            return nil
        }
        return KeyTime(seconds: Double(reading.nanoseconds) / 1e9, unit: reading.unit)
    }

    // ADR 0013 D398
    func untappedEdges() -> AsyncStream<KeyEdge> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: KeyEdge.self, bufferingPolicy: .unbounded)
        stop()
        state.withLock { state in
            state.continuation = continuation
            state.stopping = false
        }
        return stream
    }

    private func comboKey(isDown: Bool) {
        let time = ProcessInfo.processInfo.systemUptime
        let seen = ContinuousClock.now
        state.withLock { state in
            guard !state.stopping else { return }
            deliver(state.reader.comboKey(isDown: isDown, at: time, seen: seen), &state)
        }
    }

    // ADR 0004 D40
    private func deliver(_ edge: KeyEdge?, _ state: inout State) {
        syncKeyTap(&state)
        guard let edge else { return }
        state.continuation?.yield(edge)
    }

    private func pasteWatchChanged() {
        state.withLock { syncKeyTap(&$0) }
    }

    // ADR 0004 D87
    private func syncKeyTap(_ state: inout State) {
        if state.reader.watchesKeys || keys.isWatched {
            addKeyTap(&state)
        } else {
            Self.removeKeyTap(&state)
        }
    }

    private func tap(for mask: CGEventMask) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: hotkeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
    }

    // ADR 0004 D41
    private func addKeyTap(_ state: inout State) {
        guard state.keyTap == nil, let runLoop = state.runLoop else { return }
        guard let keyTap = tap(for: Self.keyMask) else {
            Log.hotkey.error(
                "the key tap could not be created, Escape and the person's keys go unseen")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, keyTap, 0)
        CFRunLoopAddSource(runLoop, source, .commonModes)
        state.keyTap = keyTap
        state.keySource = source
    }

    private static func removeKeyTap(_ state: inout State) {
        if let keyTap = state.keyTap {
            CGEvent.tapEnable(tap: keyTap, enable: false)
            CFMachPortInvalidate(keyTap)
        }
        if let source = state.keySource, let runLoop = state.runLoop {
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
        state.keyTap = nil
        state.keySource = nil
    }

    private static func mask(of type: CGEventType) -> CGEventMask {
        CGEventMask(1) << CGEventMask(type.rawValue)
    }
}

private func hotkeyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        Unmanaged<HotkeyMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            .handle(HotkeyMonitor.TapEvent(event, type: type))
    }
    return Unmanaged.passUnretained(event)
}

extension HotkeyMonitor.TapEvent {
    init(_ event: CGEvent, type: CGEventType) {
        self.init(
            type: type,
            keyCode: event.getIntegerValueField(.keyboardEventKeycode),
            flags: event.flags,
            isAutorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            userData: event.getIntegerValueField(.eventSourceUserData),
            timestamp: event.timestamp)
    }
}
