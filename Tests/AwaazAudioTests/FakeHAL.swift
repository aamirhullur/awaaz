import CoreAudio
import Foundation
import Synchronization

@testable import AwaazAudio

// ADR 0003 D201
final class FakeHAL: Sendable {
    private struct Ticker {
        let every: Duration
        let queue: DispatchQueue
        let action: HAL.Action
    }

    private struct State {
        var processes: [AudioProcess]
        var devices: [AudioObjectID]
        var uptime: Duration = .zero
        var listeners: [HAL.Signal: (DispatchQueue, HAL.Listener)] = [:]
        var refused: Set<HAL.Signal> = []
        var tickers: [Int: Ticker] = [:]
        var nextTicker = 0
    }

    private let state: Mutex<State>

    init(_ processes: [AudioProcess] = [], devices: [AudioObjectID] = []) {
        state = Mutex(State(processes: processes, devices: devices))
    }

    var listeners: Int { state.withLock { $0.listeners.count } }

    func isListening(to signal: HAL.Signal) -> Bool {
        state.withLock { $0.listeners[signal] != nil }
    }

    // ADR 0003 D221
    var ticking: [Duration] { state.withLock { $0.tickers.values.map(\.every) } }

    // ADR 0003 D201
    func refuse(_ signal: HAL.Signal) {
        state.withLock { _ = $0.refused.insert(signal) }
    }

    var hal: HAL {
        HAL(
            processes: { self.state.withLock { $0.processes } },
            inputDevices: {
                self.state.withLock { state in
                    let isRunning = state.processes.contains(where: \.isRecording)
                    return state.devices.map { HAL.Device(object: $0, isRunning: isRunning) }
                }
            },
            uptime: { self.state.withLock { $0.uptime } },
            listen: { signal, queue, listener in
                self.state.withLock { state -> OSStatus in
                    if state.refused.remove(signal) != nil { return kAudioHardwareBadObjectError }
                    state.listeners[signal] = (queue, listener)
                    return noErr
                }
            },
            unlisten: { signal, _, _ in
                _ = self.state.withLock { $0.listeners.removeValue(forKey: signal) }
            },
            every: { every, queue, action in
                let id = self.state.withLock { state -> Int in
                    defer { state.nextTicker += 1 }
                    state.tickers[state.nextTicker] = Ticker(
                        every: every, queue: queue, action: action)
                    return state.nextTicker
                }
                return { _ = self.state.withLock { $0.tickers.removeValue(forKey: id) } }
            })
    }

    func change(
        processes: [AudioProcess]? = nil, devices: [AudioObjectID]? = nil,
        after wait: Duration = .seconds(5), notifying notified: HAL.Signal? = nil
    ) {
        let heard = state.withLock { state -> [(DispatchQueue, HAL.Listener)] in
            if let processes { state.processes = processes }
            if let devices { state.devices = devices }
            state.uptime += wait
            guard let notified else { return [] }
            return state.listeners.filter { Self.hears($0.key, notified) }.map(\.value)
        }
        guard let notified else { return }
        for (queue, listener) in heard {
            queue.async {
                withUnsafePointer(to: notified.address) { listener(1, $0) }
            }
        }
    }

    // ADR 0003 D221
    func tick() {
        let actions = state.withLock { state -> [(DispatchQueue, HAL.Action)] in
            let tickers = Array(state.tickers.values)
            state.uptime += tickers.map(\.every).max() ?? .zero
            return tickers.map { ($0.queue, $0.action) }
        }
        for (queue, action) in actions {
            queue.async { action() }
        }
    }

    static func hears(_ listened: HAL.Signal, _ notified: HAL.Signal) -> Bool {
        let anySelector = kAudioObjectPropertySelectorWildcard
        let anyScope = kAudioObjectPropertyScopeWildcard
        return listened.object == notified.object
            && (listened.selector == notified.selector || listened.selector == anySelector
                || notified.selector == anySelector)
            && (listened.scope == notified.scope || listened.scope == anyScope
                || notified.scope == anyScope)
    }
}
