import ApplicationServices
import AwaazCore
import CoreGraphics
import Foundation
import KeyboardShortcuts
import Synchronization
import os

/// Watches the push-to-talk key through a listen-only CGEvent tap on modifier changes that runs
/// on its own thread, so the main thread never sees the tap. Ordinary keystrokes reach the
/// process only while the key is held or a take is locked: a second listen-only keyDown tap,
/// for Escape, lives exactly that long. A key combo is registered as a system hotkey instead,
/// whose press and release arrive on the main thread; the modifier tap still runs, for the
/// Escape tap's run loop.
public final class HotkeyMonitor: Sendable {
    private struct State {
        var tap: CFMachPort?
        var escapeTap: CFMachPort?
        var escapeSource: CFRunLoopSource?
        var runLoop: CFRunLoop?
        var continuation: AsyncStream<HotkeyEvent>.Continuation?
        var reader: KeyEdgeReader
        var decoder: HotkeyDecoder
        /// Reads the key combo's system hotkey, while there is one.
        var comboTask: Task<Void, Never>?
        var stopping = false
        /// When the tap saw the key event behind the last press and the last release.
        var lastDown: ContinuousClock.Instant?
        var lastUp: ContinuousClock.Instant?
    }

    /// What the long-lived tap sees: modifier changes, never keystrokes.
    static let hotkeyMask = mask(of: .flagsChanged)
    /// What the Escape tap sees while the key is held.
    static let escapeMask = mask(of: .keyDown)

    private let hotkey: Hotkey
    private let state: Mutex<State>

    /// With `toggles` a press locks the take and the next press ends it, with no hold.
    public init(hotkey: Hotkey, toggles: Bool = false) {
        self.hotkey = hotkey
        state = Mutex(
            State(reader: KeyEdgeReader(hotkey: hotkey), decoder: HotkeyDecoder(toggles: toggles)))
    }

    /// True while the tap is installed and delivering events.
    public var isActive: Bool {
        state.withLock { $0.tap != nil }
    }

    /// Installs the tap and streams its events. Finishes at once when the process is not trusted
    /// for Accessibility or the tap cannot be created; `isActive` is then false. One consumer at a
    /// time: a second call finishes the first stream.
    public func events() -> AsyncStream<HotkeyEvent> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: HotkeyEvent.self, bufferingPolicy: .unbounded)
        stop()
        guard AXIsProcessTrusted() else {
            Log.hotkey.error("accessibility is not granted, the hotkey tap was not created")
            continuation.finish()
            return stream
        }
        // The tap lives only while the tap thread holds `self`, so the unretained pointer stays
        // valid for every callback.
        let installed: Bool = state.withLock { state in
            state.tap = tap(for: Self.hotkeyMask)
            guard state.tap != nil else { return false }
            state.continuation = continuation
            state.reader = KeyEdgeReader(hotkey: hotkey)
            state.decoder = HotkeyDecoder(toggles: state.decoder.toggles)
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
        let thread = Thread { [self] in run() }
        thread.name = "com.razah.awaaz.hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        Log.hotkey.info("hotkey tap installed for \(self.hotkey.logName, privacy: .public)")
        return stream
    }

    /// Removes the tap and finishes the stream. Safe to call more than once.
    public func stop() {
        let continuation: AsyncStream<HotkeyEvent>.Continuation? = state.withLock { state in
            state.stopping = true
            state.comboTask?.cancel()
            state.comboTask = nil
            Self.removeEscapeTap(&state)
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
            state.decoder = HotkeyDecoder(toggles: state.decoder.toggles)
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }

    /// Switches tap to toggle on or off from the next press, without restarting the tap, so a
    /// take in flight keeps its lock.
    public func setToggles(_ toggles: Bool) {
        state.withLock { $0.decoder.toggles = toggles }
    }

    /// Ends a locked take's lock from the app's side, at its time limit or on a failure, so the
    /// next press starts a take again and Escape is no longer watched.
    public func unlock() {
        state.withLock { state in
            state.decoder.unlock()
            syncEscapeTap(&state)
        }
    }

    private func run() {
        let ready: Bool = state.withLock { state in
            guard !state.stopping, let tap = state.tap else { return false }
            let runLoop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(runLoop, source, .commonModes)
            state.runLoop = runLoop
            return true
        }
        guard ready else { return }
        CFRunLoopRun()
        Log.hotkey.debug("hotkey tap thread finished")
    }

    /// When the tap saw the key event behind the last `event`, before it crossed to whoever
    /// reads the stream: the press for `down` and `lock`, the release for `up`.
    public func time(of event: HotkeyEvent) -> ContinuousClock.Instant? {
        state.withLock { state in
            switch event {
            case .down, .lock: state.lastDown
            case .up: state.lastUp
            case .escape, .abandon: nil
            }
        }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.hotkey.notice("the system disabled a hotkey tap, re-enabling it")
            state.withLock { state in
                for tap in [state.tap, state.escapeTap].compactMap(\.self) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
        case .keyDown where event.getIntegerValueField(.keyboardEventAutorepeat) != 0:
            break
        default:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            // The time the callback runs, on the uptime clock: the event's own timestamp is in
            // host ticks, whose length differs between machines.
            let time = ProcessInfo.processInfo.systemUptime
            let seen = ContinuousClock.now
            state.withLock { state in
                let edge = state.reader.edge(
                    keyCode: keyCode, flags: flags, type: type, at: time, seen: seen)
                deliver(edge, &state)
            }
        }
    }

    /// The key combo's system hotkey went down or up.
    private func comboKey(isDown: Bool) {
        let time = ProcessInfo.processInfo.systemUptime
        let seen = ContinuousClock.now
        state.withLock { state in
            guard !state.stopping else { return }
            deliver(state.reader.comboKey(isDown: isDown, at: time, seen: seen), &state)
        }
    }

    /// Decodes `edge`, notes when its hotkey event happened and streams it, after the Escape tap
    /// follows the decoder.
    private func deliver(_ edge: KeyEdge?, _ state: inout State) {
        let hotkey = edge.flatMap { state.decoder.decode($0) }
        syncEscapeTap(&state)
        guard let hotkey else { return }
        switch hotkey {
        case .down, .lock: state.lastDown = .now
        case .up: state.lastUp = .now
        case .escape, .abandon: break
        }
        state.continuation?.yield(hotkey)
    }

    /// Installs the Escape tap while the decoder watches Escape and removes it otherwise.
    private func syncEscapeTap(_ state: inout State) {
        state.reader.watched = state.decoder.watchesEscape
        if state.reader.watchesKeys {
            addEscapeTap(&state)
        } else {
            Self.removeEscapeTap(&state)
        }
    }

    /// A listen-only session tap for `mask` that calls back into this monitor.
    private func tap(for mask: CGEventMask) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: hotkeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
    }

    /// Starts watching keystrokes for Escape, on the tap thread's run loop, now that the key is
    /// down or a take is locked. Without it the take still runs; only Escape is lost.
    private func addEscapeTap(_ state: inout State) {
        guard state.escapeTap == nil, let runLoop = state.runLoop else { return }
        guard let escapeTap = tap(for: Self.escapeMask) else {
            Log.hotkey.error("the Escape tap could not be created, Escape is off for this take")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, escapeTap, 0)
        CFRunLoopAddSource(runLoop, source, .commonModes)
        state.escapeTap = escapeTap
        state.escapeSource = source
    }

    /// Stops watching keystrokes: the key is up with no lock, or the monitor is stopping.
    private static func removeEscapeTap(_ state: inout State) {
        if let escapeTap = state.escapeTap {
            CGEvent.tapEnable(tap: escapeTap, enable: false)
            CFMachPortInvalidate(escapeTap)
        }
        if let source = state.escapeSource, let runLoop = state.runLoop {
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
        state.escapeTap = nil
        state.escapeSource = nil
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
            .handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}
