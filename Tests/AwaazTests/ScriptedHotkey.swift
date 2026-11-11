import AwaazCore
import AwaazHotkey
import CoreGraphics
import Foundation
import Synchronization

/// The push-to-talk key as `HotkeyMonitor` runs it, with a test in place of the event tap: each
/// key event goes through a real `KeyEdgeReader` the moment the test posts it, and its edge is
/// queued for the app, which decodes it later on the main actor. So the tap runs ahead of the
/// app as it does on its own thread, and a keystroke posted while the key is up and the app
/// watches none is lost, as the real tap never sees it.
final class ScriptedHotkey: HotkeyWatching {
    private struct State {
        var reader: KeyEdgeReader
        var continuation: AsyncStream<KeyEdge>.Continuation?
        var readByApp = 0
    }

    private let hotkey: Hotkey
    private let state: Mutex<State>

    init(hotkey: Hotkey = .rightOption) {
        self.hotkey = hotkey
        state = Mutex(State(reader: KeyEdgeReader(hotkey: hotkey)))
    }

    /// Whether keystrokes reach the app now: while the key is held, or while the app watches
    /// them, as it must for a locked take's Escape.
    var watchesKeys: Bool { state.withLock { $0.reader.watchesKeys } }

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

    /// Whether the app has said it read every press and release posted since it began reading.
    var appReadEveryPress: Bool {
        state.withLock { $0.readByApp == $0.reader.sent }
    }

    var isActive: Bool { state.withLock { $0.continuation != nil } }

    func edges() -> AsyncStream<KeyEdge> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: KeyEdge.self, bufferingPolicy: .unbounded)
        stop()
        state.withLock { $0.continuation = continuation }
        return stream
    }

    /// Finishes the stream and forgets the key's press and the app's watch, as a new tap knows
    /// neither.
    func stop() {
        let continuation = state.withLock { state in
            defer {
                state.continuation = nil
                state.reader = KeyEdgeReader(hotkey: hotkey)
                state.readByApp = 0
            }
            return state.continuation
        }
        continuation?.finish()
    }

    func watchKeys(_ watched: Bool, read: Int) {
        state.withLock { state in
            state.reader.watch(watched, read: read)
            state.readByApp = read
        }
    }

    private var keys: Set<Hotkey.ModifierKey> {
        guard case .modifierKeys(let keys) = hotkey else { return [] }
        return keys
    }

    private var keyCode: Int64 { keys.first?.keyCode ?? 0 }

    private var flag: UInt64 { keys.reduce(0) { $0 | $1.flag } }

    /// A key event reaches the reader only while a tap is installed.
    private func post(keyCode: Int64, flags: CGEventFlags, type: CGEventType, at time: TimeInterval)
    {
        state.withLock { state in
            guard let continuation = state.continuation,
                let edge = state.reader.edge(
                    keyCode: keyCode, flags: flags, type: type, at: time, seen: .now)
            else { return }
            continuation.yield(edge)
        }
    }
}
