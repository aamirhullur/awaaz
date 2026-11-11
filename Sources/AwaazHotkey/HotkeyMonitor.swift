import ApplicationServices
import AwaazCore
import CoreGraphics
import Foundation
import KeyboardShortcuts
import Synchronization
import os

/// Watches the push-to-talk key through a listen-only CGEvent tap on modifier changes that runs
/// on its own thread, so the main thread never sees the tap, and streams what the key did as
/// edges. Ordinary keystrokes reach the process only while the key is held or the app watches
/// them: a second listen-only keyDown tap, for Escape, lives exactly that long. A key combo is
/// registered as a system hotkey instead, whose press and release arrive on the main thread; the
/// modifier tap still runs, for the Escape tap's run loop.
public final class HotkeyMonitor: Sendable {
    private struct State {
        var tap: CFMachPort?
        var escapeTap: CFMachPort?
        var escapeSource: CFRunLoopSource?
        var runLoop: CFRunLoop?
        var continuation: AsyncStream<KeyEdge>.Continuation?
        var reader: KeyEdgeReader
        /// Reads the key combo's system hotkey, while there is one.
        var comboTask: Task<Void, Never>?
        var stopping = false
    }

    /// What the long-lived tap sees: modifier changes, never keystrokes.
    static let hotkeyMask = mask(of: .flagsChanged)
    /// What the Escape tap sees while keystrokes are watched.
    static let escapeMask = mask(of: .keyDown)

    private let hotkey: Hotkey
    private let state: Mutex<State>

    public init(hotkey: Hotkey) {
        self.hotkey = hotkey
        state = Mutex(State(reader: KeyEdgeReader(hotkey: hotkey)))
    }

    /// True while the tap is installed and delivering edges.
    public var isActive: Bool {
        state.withLock { $0.tap != nil }
    }

    /// Installs the tap and streams its edges. Finishes at once when the process is not trusted
    /// for Accessibility or the tap cannot be created; `isActive` is then false. One consumer at a
    /// time: a second call finishes the first stream.
    public func edges() -> AsyncStream<KeyEdge> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: KeyEdge.self, bufferingPolicy: .unbounded)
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

    /// Removes the tap and finishes the stream. Safe to call more than once. The key's press, if
    /// any, and the app's watch go with it.
    public func stop() {
        let continuation: AsyncStream<KeyEdge>.Continuation? = state.withLock { state in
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
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }

    /// Watches keystrokes for Escape while `watched`, as well as while the key is held or a
    /// press or release is unread: the app says so after every edge, so a late call is put
    /// right by the next, and a lock the app has yet to read keeps its Escape.
    public func watchKeys(_ watched: Bool, read: Int) {
        state.withLock { state in
            state.reader.watch(watched, read: read)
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
            // A watch asked for before the run loop was here, as for a lock kept across a
            // hotkey change, takes hold now.
            syncEscapeTap(&state)
            return true
        }
        guard ready else { return }
        CFRunLoopRun()
        Log.hotkey.debug("hotkey tap thread finished")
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

    /// Streams `edge`, after the Escape tap follows the key.
    private func deliver(_ edge: KeyEdge?, _ state: inout State) {
        syncEscapeTap(&state)
        guard let edge else { return }
        state.continuation?.yield(edge)
    }

    /// Installs the Escape tap while keystrokes are watched and removes it otherwise.
    private func syncEscapeTap(_ state: inout State) {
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
    /// down or the app watches them. Without it the take still runs; only Escape is lost.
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

    /// Stops watching keystrokes: the key is up and the app watches none, or the monitor is
    /// stopping.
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
