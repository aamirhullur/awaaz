import AwaazCore
import AwaazHotkey
import CoreGraphics
import Foundation
import Synchronization
import os

/// The push-to-talk key as `HotkeyMonitor` runs it, with posted keys in place of the event tap:
/// each key goes through a real `KeyEdgeReader` the moment it is posted, and its edge is queued
/// for the app, which decodes it later on the main actor. So the tap runs ahead of the app as it
/// does on its own thread, and a keystroke posted while the key is up and the app watches none
/// is lost, as the real tap never sees it. Tests post keys by calling it; an E2E run's harness
/// posts `PostedKeys` notifications, which it hears only while it delivers edges.
nonisolated final class PostedHotkey: NSObject, HotkeyWatching {
    private struct State {
        var reader: KeyEdgeReader
        var continuation: AsyncStream<KeyEdge>.Continuation?
        var readByApp = 0
    }

    /// C, the other key a posted `otherKey` presses.
    static let otherKeyCode: Int64 = 8
    static let escapeKeyCode: Int64 = 53

    private let hotkey: Hotkey
    private let listens: Bool
    private let state: Mutex<State>

    /// A key for `hotkey`; `listens` hears the E2E harness's `PostedKeys` notifications.
    init(hotkey: Hotkey = .rightOption, listens: Bool = false) {
        self.hotkey = hotkey
        self.listens = listens
        state = Mutex(State(reader: KeyEdgeReader(hotkey: hotkey)))
        super.init()
    }

    /// Whether keystrokes reach the app now: while the key is held, or while the app watches
    /// them, as it must for a locked take's Escape.
    var watchesKeys: Bool { state.withLock { $0.reader.watchesKeys } }

    /// The hotkey goes down at `time`, in seconds on the uptime clock.
    func press(at time: TimeInterval) {
        toggle(isDown: true, at: time)
    }

    /// The hotkey comes up at `time`.
    func release(at time: TimeInterval) {
        toggle(isDown: false, at: time)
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

    /// Every key of a burst, in order.
    func post(_ keys: PostedKeys) {
        for stroke in keys.strokes {
            switch stroke.key {
            case .press: press(at: stroke.time)
            case .release: release(at: stroke.time)
            case .escape: key(Self.escapeKeyCode, at: stroke.time)
            case .otherKey: key(Self.otherKeyCode, at: stroke.time)
            }
        }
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
        if listens {
            // An app in the background has its distributed notifications held until it is
            // active again, and the E2E app never is.
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(heard(_:)), name: PostedKeys.name, object: nil,
                suspensionBehavior: .deliverImmediately)
        }
        return stream
    }

    /// Finishes the stream and forgets the key's press and the app's watch, as a new tap knows
    /// neither.
    func stop() {
        if listens {
            DistributedNotificationCenter.default().removeObserver(
                self, name: PostedKeys.name, object: nil)
        }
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

    /// One burst from the harness, while edges are delivered.
    @objc private func heard(_ notification: Notification) {
        guard let keys = PostedKeys(userInfo: notification.userInfo) else {
            Logger.app.error("E2E keys notification without a whole burst, ignored")
            return
        }
        post(keys)
    }

    private var keys: Set<Hotkey.ModifierKey> {
        guard case .modifierKeys(let keys) = hotkey else { return [] }
        return keys
    }

    private var keyCode: Int64 { keys.first?.keyCode ?? 0 }

    private var flag: UInt64 { keys.reduce(0) { $0 | $1.flag } }

    /// Modifier keys change their flags; a key combo's system hotkey goes down or up.
    private func toggle(isDown: Bool, at time: TimeInterval) {
        guard case .keyCombo = hotkey else {
            post(
                keyCode: keyCode, flags: CGEventFlags(rawValue: isDown ? flag : 0),
                type: .flagsChanged, at: time)
            return
        }
        state.withLock { state in
            guard let continuation = state.continuation,
                let edge = state.reader.comboKey(isDown: isDown, at: time, seen: .now)
            else { return }
            continuation.yield(edge)
        }
    }

    /// A key event reaches the reader only while edges are delivered, as only an installed tap
    /// sees one.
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
