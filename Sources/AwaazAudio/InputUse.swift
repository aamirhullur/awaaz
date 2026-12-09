import CoreAudio
import Foundation
import Synchronization
import os

/// Which apps are using a microphone: `InputUse` in the app, fakes in tests.
public protocol InputUseWatching: Sendable {
    /// The apps using a microphone now, by bundle id, then the set again each time it changes.
    func changes() -> AsyncStream<Set<String>>
}

// ADR 0003 D200
/// Follows which apps run a microphone from the HAL's own events, never polling: helpers fold into their app and awaaz leaves itself out.
public struct InputUse: InputUseWatching {
    private let ownPID: pid_t
    private let hal: HAL
    private let isRunning: @Sendable (String) -> Bool

    /// Watches this Mac's processes; `isRunning` says whether an app with a bundle id is open.
    public init(isRunning: @escaping @Sendable (String) -> Bool) {
        self.init(ownPID: getpid(), hal: .live, isRunning: isRunning)
    }

    init(ownPID: pid_t, hal: HAL, isRunning: @escaping @Sendable (String) -> Bool) {
        self.ownPID = ownPID
        self.hal = hal
        self.isRunning = isRunning
    }

    public func changes() -> AsyncStream<Set<String>> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watch = InputWatch(ownPID: ownPID, hal: hal, isRunning: isRunning) {
                continuation.yield($0)
            }
            continuation.onTermination = { _ in watch.cancel() }
            watch.start()
        }
    }

    /// The apps among `processes` running an input now, by bundle id, without `ownPID`: a helper as the app it runs from, WebKit as Safari, a process outside any app as the open app with its bundle id, and any other left out.
    public static func apps(
        of processes: [AudioProcess], ownPID: pid_t, isRunning: (String) -> Bool
    ) -> Set<String> {
        Set(
            processes.compactMap { process in
                guard process.isRecording, process.pid != ownPID else { return nil }
                if process.bundleID.hasPrefix(AudioProcess.webKit) { return AudioProcess.safari }
                if !process.app.isEmpty { return process.app }
                // ADR 0003 D208
                guard !process.bundleID.isEmpty, isRunning(process.bundleID) else { return nil }
                return process.bundleID
            })
    }
}

// ADR 0003 D201
struct HAL: Sendable {
    typealias Listener =
        @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void

    struct Signal: Hashable, Sendable {
        let object: AudioObjectID
        let selector: AudioObjectPropertySelector
        var scope = kAudioObjectPropertyScopeGlobal

        var address: AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(
                mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
    }

    static let system = AudioObjectID(kAudioObjectSystemObject)

    var processes: @Sendable () -> [AudioProcess]
    var inputDevices: @Sendable () -> [AudioObjectID]
    var listen: @Sendable (Signal, DispatchQueue, @escaping Listener) -> OSStatus
    var unlisten: @Sendable (Signal, DispatchQueue, @escaping Listener) -> Void

    static let live = HAL(
        processes: { OtherAudioMuter.processes() },
        inputDevices: { AudioDevices.inputIDs() },
        listen: { signal, queue, listener in
            var address = signal.address
            return AudioObjectAddPropertyListenerBlock(signal.object, &address, queue, listener)
        },
        unlisten: { signal, queue, listener in
            var address = signal.address
            AudioObjectRemovePropertyListenerBlock(signal.object, &address, queue, listener)
        })
}

// ADR 0003 D201
private final class InputWatch: Sendable {
    private struct State {
        var listener: HAL.Listener?
        var listening: Set<HAL.Signal> = []
        var told: Set<String>?
        var isCancelled = false
    }

    private let queue = DispatchQueue(label: "com.razah.awaaz.audio.input-use")
    private let state = Mutex(State())
    private let ownPID: pid_t
    private let hal: HAL
    private let isRunning: @Sendable (String) -> Bool
    private let tell: @Sendable (Set<String>) -> Void

    init(
        ownPID: pid_t, hal: HAL, isRunning: @escaping @Sendable (String) -> Bool,
        tell: @escaping @Sendable (Set<String>) -> Void
    ) {
        self.ownPID = ownPID
        self.hal = hal
        self.isRunning = isRunning
        self.tell = tell
    }

    func start() {
        let listener: HAL.Listener = { [weak self] _, _ in self?.look() }
        state.withLock { $0.listener = listener }
        queue.async { [self] in look() }
    }

    func cancel() {
        queue.async { [self] in
            let (listener, listening) = state.withLock { state in
                state.isCancelled = true
                defer {
                    state.listener = nil
                    state.listening = []
                }
                return (state.listener, state.listening)
            }
            guard let listener else { return }
            for signal in listening {
                hal.unlisten(signal, queue, listener)
            }
        }
    }

    private func look() {
        guard let listener = state.withLock({ $0.isCancelled ? nil : $0.listener }) else { return }
        let listed = hal.processes()
        let wanted = Self.signals(of: listed, devices: hal.inputDevices())
        let (added, removed) = state.withLock { state in
            defer { state.listening = wanted }
            return (wanted.subtracting(state.listening), state.listening.subtracting(wanted))
        }
        for signal in added {
            let status = hal.listen(signal, queue, listener)
            if status != noErr, signal.object == HAL.system {
                Log.audio.error("input use listener failed: \(status)")
            }
        }
        for signal in removed {
            hal.unlisten(signal, queue, listener)
        }
        // ADR 0003 D202
        let found = added.isEmpty ? listed : hal.processes()
        let apps = InputUse.apps(of: found, ownPID: ownPID, isRunning: isRunning)
        let changed = state.withLock { state -> Bool in
            guard state.told != apps else { return false }
            state.told = apps
            return true
        }
        if changed {
            tell(apps)
        }
    }

    // ADR 0003 D219
    private static func signals(
        of processes: [AudioProcess], devices: [AudioObjectID]
    ) -> Set<HAL.Signal> {
        var signals: Set<HAL.Signal> = [
            HAL.Signal(object: HAL.system, selector: kAudioHardwarePropertyProcessObjectList),
            HAL.Signal(object: HAL.system, selector: kAudioHardwarePropertyDevices),
        ]
        for process in processes {
            signals.formUnion([
                HAL.Signal(object: process.object, selector: kAudioProcessPropertyIsRunningInput),
                HAL.Signal(object: process.object, selector: kAudioProcessPropertyIsRunning),
                HAL.Signal(
                    object: process.object, selector: kAudioProcessPropertyDevices,
                    scope: kAudioObjectPropertyScopeWildcard),
            ])
        }
        for device in devices {
            signals.insert(
                HAL.Signal(object: device, selector: kAudioDevicePropertyDeviceIsRunningSomewhere))
        }
        return signals
    }
}
