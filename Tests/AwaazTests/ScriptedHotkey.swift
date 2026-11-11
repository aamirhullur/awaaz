import AwaazCore
import AwaazHotkey
import CoreGraphics
import Foundation
import Synchronization

/// The push-to-talk key as `HotkeyMonitor` runs it, with a test in place of the event tap: each
/// key event goes through a real `HotkeyDecoder` the moment the test posts it, and its hotkey
/// event is queued for the app, which reads it later on the main actor. So the decoder runs
/// ahead of the app as it does on the tap's thread, and an `unlock` the app sends meets the
/// decoder as the later key events left it.
final class ScriptedHotkey: HotkeyWatching {
    private struct State {
        var reader: KeyEdgeReader
        var decoder: HotkeyDecoder
        var continuation: AsyncStream<HotkeyEvent>.Continuation?
    }

    private let hotkey: Hotkey
    private let state: Mutex<State>

    init(hotkey: Hotkey = .rightOption, toggles: Bool = false) {
        self.hotkey = hotkey
        state = Mutex(
            State(reader: KeyEdgeReader(hotkey: hotkey), decoder: HotkeyDecoder(toggles: toggles)))
    }

    /// Whether the decoder holds a lock, which must match a locked take recording in the app.
    var isLocked: Bool { state.withLock { $0.decoder.isLocked } }

    /// The hotkey's modifier keys go down at `time`, in seconds.
    func press(at time: TimeInterval) {
        post(keyCode: keyCode, flags: CGEventFlags(rawValue: flag), type: .flagsChanged, at: time)
    }

    /// The hotkey's modifier keys come up at `time`.
    func release(at time: TimeInterval) {
        post(keyCode: keyCode, flags: [], type: .flagsChanged, at: time)
    }

    /// An ordinary key goes down at `time`: Escape is 53, C is 8.
    func key(_ keyCode: Int64, at time: TimeInterval) {
        post(keyCode: keyCode, flags: CGEventFlags(rawValue: flag), type: .keyDown, at: time)
    }

    /// A press and its release `held` seconds later.
    func tap(at time: TimeInterval, held: TimeInterval = 0.05) {
        press(at: time)
        release(at: time + held)
    }

    var isActive: Bool { state.withLock { $0.continuation != nil } }

    func events() -> AsyncStream<HotkeyEvent> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: HotkeyEvent.self, bufferingPolicy: .unbounded)
        stop()
        state.withLock { state in
            state.reader = KeyEdgeReader(hotkey: hotkey)
            state.decoder = HotkeyDecoder(toggles: state.decoder.toggles)
            state.continuation = continuation
        }
        return stream
    }

    func stop() {
        let continuation = state.withLock { state in
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }

    func setToggles(_ toggles: Bool) {
        state.withLock { $0.decoder.toggles = toggles }
    }

    func unlock() {
        state.withLock { state in
            state.decoder.unlock()
            state.reader.watched = state.decoder.watchesEscape
        }
    }

    func time(of event: HotkeyEvent) -> ContinuousClock.Instant? { nil }

    private var keys: Set<Hotkey.ModifierKey> {
        guard case .modifierKeys(let keys) = hotkey else { return [] }
        return keys
    }

    private var keyCode: Int64 { keys.first?.keyCode ?? 0 }

    private var flag: UInt64 { keys.reduce(0) { $0 | $1.flag } }

    private func post(keyCode: Int64, flags: CGEventFlags, type: CGEventType, at time: TimeInterval)
    {
        state.withLock { state in
            let edge = state.reader.edge(
                keyCode: keyCode, flags: flags, type: type, at: time, seen: .now)
            let event = edge.flatMap { state.decoder.decode($0) }
            state.reader.watched = state.decoder.watchesEscape
            guard let event else { return }
            state.continuation?.yield(event)
        }
    }
}
