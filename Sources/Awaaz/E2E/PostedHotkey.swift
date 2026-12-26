import AwaazCore
import AwaazHotkey
import CoreGraphics
import Foundation
import Synchronization
import os

// ADR 0013 D46
nonisolated final class PostedHotkey: NSObject, HotkeyWatching {
    private struct State {
        var reader: KeyEdgeReader
        var continuation: AsyncStream<KeyEdge>.Continuation?
        var readByApp = 0
    }

    // ADR 0013 D47
    static let otherKeyCode: Int64 = 8
    static let escapeKeyCode: Int64 = 53

    private let hotkey: Hotkey
    private let listens: Bool
    private let state: Mutex<State>

    // ADR 0013 D48
    init(hotkey: Hotkey = .rightOption, listens: Bool = false) {
        self.hotkey = hotkey
        self.listens = listens
        state = Mutex(State(reader: KeyEdgeReader(hotkey: hotkey)))
        super.init()
    }

    // ADR 0004 D3
    var watchesKeys: Bool { state.withLock { $0.reader.watchesKeys } }

    // ADR 0013 D49
    func press(at time: TimeInterval) {
        toggle(isDown: true, at: time)
    }

    func release(at time: TimeInterval) {
        toggle(isDown: false, at: time)
    }

    func key(_ keyCode: Int64, at time: TimeInterval) {
        post(keyCode: keyCode, flags: CGEventFlags(rawValue: flag), type: .keyDown, at: time)
    }

    func tap(at time: TimeInterval, held: TimeInterval = 0.05) {
        press(at: time)
        release(at: time + held)
    }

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
            // ADR 0013 D50
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(heard(_:)), name: PostedKeys.name, object: nil,
                suspensionBehavior: .deliverImmediately)
        }
        return stream
    }

    // ADR 0013 D51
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

    @objc private func heard(_ notification: Notification) {
        guard let keys = PostedKeys(userInfo: notification.userInfo) else {
            Logger.app.error("E2E keys notification without a whole burst, ignored")
            return
        }
        if let sent = keys.strokes.last?.time {
            let late = Int((ProcessInfo.processInfo.systemUptime - sent) * 1000)
            let names = keys.strokes.map(\.key.rawValue).joined(separator: "+")
            BenchControl.note("keys \(names) \(late) ms late")
        }
        post(keys)
    }

    private var keys: Set<Hotkey.ModifierKey> {
        guard case .modifierKeys(let keys) = hotkey else { return [] }
        return keys
    }

    private var keyCode: Int64 { keys.first?.keyCode ?? 0 }

    private var flag: UInt64 { keys.reduce(0) { $0 | $1.flag } }

    // ADR 0004 D4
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

    // ADR 0013 D52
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
