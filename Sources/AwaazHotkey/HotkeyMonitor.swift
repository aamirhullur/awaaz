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
        var escapeTap: CFMachPort?
        var escapeSource: CFRunLoopSource?
        var runLoop: CFRunLoop?
        var continuation: AsyncStream<KeyEdge>.Continuation?
        var reader: KeyEdgeReader
        var comboTask: Task<Void, Never>?
        var stopping = false
    }

    // ADR 0004 D36
    static let hotkeyMask = mask(of: .flagsChanged)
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

    // ADR 0004 D76
    /// Watches keystrokes for Escape while watched, held, or a press or release is unread.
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
            // ADR 0004 D38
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
            // ADR 0004 D39
            let time = ProcessInfo.processInfo.systemUptime
            let seen = ContinuousClock.now
            state.withLock { state in
                let edge = state.reader.edge(
                    keyCode: keyCode, flags: flags, type: type, at: time, seen: seen)
                deliver(edge, &state)
            }
        }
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
        syncEscapeTap(&state)
        guard let edge else { return }
        state.continuation?.yield(edge)
    }

    private func syncEscapeTap(_ state: inout State) {
        if state.reader.watchesKeys {
            addEscapeTap(&state)
        } else {
            Self.removeEscapeTap(&state)
        }
    }

    private func tap(for mask: CGEventMask) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: hotkeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
    }

    // ADR 0004 D41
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
