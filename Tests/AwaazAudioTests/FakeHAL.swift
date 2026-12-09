import CoreAudio
import Foundation
import Synchronization

@testable import AwaazAudio

// ADR 0003 D201
final class FakeHAL: Sendable {
    private struct State {
        var processes: [AudioProcess]
        var devices: [AudioObjectID]
        var uptime: Duration = .zero
        var listeners: [HAL.Signal: (DispatchQueue, HAL.Listener)] = [:]
    }

    private let state: Mutex<State>

    init(_ processes: [AudioProcess] = [], devices: [AudioObjectID] = []) {
        state = Mutex(State(processes: processes, devices: devices))
    }

    var listeners: Int { state.withLock { $0.listeners.count } }

    func isListening(to signal: HAL.Signal) -> Bool {
        state.withLock { $0.listeners[signal] != nil }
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
                self.state.withLock { $0.listeners[signal] = (queue, listener) }
                return noErr
            },
            unlisten: { signal, _, _ in
                _ = self.state.withLock { $0.listeners.removeValue(forKey: signal) }
            })
    }

    func change(
        processes: [AudioProcess]? = nil, devices: [AudioObjectID]? = nil,
        after wait: Duration = .seconds(5), notifying notified: HAL.Signal
    ) {
        let heard = state.withLock { state in
            if let processes { state.processes = processes }
            if let devices { state.devices = devices }
            state.uptime += wait
            return state.listeners.filter { Self.hears($0.key, notified) }.map(\.value)
        }
        for (queue, listener) in heard {
            queue.async {
                withUnsafePointer(to: notified.address) { listener(1, $0) }
            }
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
