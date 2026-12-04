import CoreAudio
import Foundation
import Synchronization
import os

/// Which apps are using a microphone: `InputUse` in the app, fakes in tests.
public protocol InputUseWatching: Sendable {
    /// The apps using a microphone now, by bundle id, then the set again each time it changes.
    func changes() -> AsyncStream<Set<String>>
}

/// A daemon that runs the microphone for call apps, so its use counts as theirs.
public struct CallDaemon: Sendable {
    /// The path of its executable.
    public let executable: String
    /// The apps it runs calls for: its use counts as the first of them running, or the first when none is.
    public let apps: [String]
    /// The name of the first app, for when none of them is running.
    public let name: String
}

// ADR 0003 D200
/// Follows which apps run a microphone from the HAL's own events, never polling: helpers fold into their app and awaaz leaves itself out.
public struct InputUse: InputUseWatching {
    // ADR 0003 D208
    /// The daemons whose microphone use is a call app's.
    public static let callDaemons = [
        CallDaemon(
            executable: "/usr/libexec/avconferenced",
            apps: ["com.apple.FaceTime", "com.apple.mobilephone"], name: "FaceTime")
    ]

    private let ownPID: pid_t
    private let processes: @Sendable () -> [AudioProcess]
    private let isRunning: @Sendable (String) -> Bool

    /// Watches this Mac's processes; `isRunning` says whether an app with a bundle id is open.
    public init(isRunning: @escaping @Sendable (String) -> Bool) {
        self.init(ownPID: getpid(), processes: OtherAudioMuter.processes, isRunning: isRunning)
    }

    init(
        ownPID: pid_t, processes: @escaping @Sendable () -> [AudioProcess],
        isRunning: @escaping @Sendable (String) -> Bool
    ) {
        self.ownPID = ownPID
        self.processes = processes
        self.isRunning = isRunning
    }

    public func changes() -> AsyncStream<Set<String>> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watch = InputWatch(ownPID: ownPID, processes: processes, isRunning: isRunning) {
                continuation.yield($0)
            }
            continuation.onTermination = { _ in watch.cancel() }
            watch.start()
        }
    }

    // ADR 0003 D207
    /// The processes that have audio open now, read once from the HAL, as for a menu that is opening; it starts no watch.
    public static func processesNow() -> [AudioProcess] {
        OtherAudioMuter.processes()
    }

    /// The apps among `processes` running an input now, by bundle id, without `ownPID`: a helper as the app it runs from, WebKit as Safari, a call daemon as its app, and a process in no app left out.
    public static func apps(
        of processes: [AudioProcess], ownPID: pid_t, isRunning: (String) -> Bool
    ) -> Set<String> {
        Set(
            processes.compactMap { process in
                guard process.isRecording, process.pid != ownPID else { return nil }
                if process.bundleID.hasPrefix(AudioProcess.webKit) { return AudioProcess.safari }
                if let daemon = callDaemons.first(where: { $0.executable == process.executable }) {
                    return daemon.apps.first(where: isRunning) ?? daemon.apps.first
                }
                return process.app.isEmpty ? nil : process.app
            })
    }
}

// ADR 0003 D201
private final class InputWatch: Sendable {
    typealias Listener =
        @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void

    private struct State {
        var listener: Listener?
        var watched: Set<AudioObjectID> = []
        var told: Set<String>?
        var isCancelled = false
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private let queue = DispatchQueue(label: "com.razah.awaaz.audio.input-use")
    private let state = Mutex(State())
    private let ownPID: pid_t
    private let processes: @Sendable () -> [AudioProcess]
    private let isRunning: @Sendable (String) -> Bool
    private let tell: @Sendable (Set<String>) -> Void

    init(
        ownPID: pid_t, processes: @escaping @Sendable () -> [AudioProcess],
        isRunning: @escaping @Sendable (String) -> Bool,
        tell: @escaping @Sendable (Set<String>) -> Void
    ) {
        self.ownPID = ownPID
        self.processes = processes
        self.isRunning = isRunning
        self.tell = tell
    }

    func start() {
        let listener: Listener = { [weak self] _, _ in self?.look() }
        state.withLock { $0.listener = listener }
        queue.async { [self] in
            var address = Self.address(kAudioHardwarePropertyProcessObjectList)
            let status = AudioObjectAddPropertyListenerBlock(
                Self.system, &address, queue, listener)
            if status != noErr {
                Log.audio.error("input use listener failed: \(status)")
            }
            look()
        }
    }

    func cancel() {
        queue.async { [self] in
            let (listener, watched) = state.withLock { state in
                state.isCancelled = true
                defer {
                    state.listener = nil
                    state.watched = []
                }
                return (state.listener, state.watched)
            }
            guard let listener else { return }
            var address = Self.address(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListenerBlock(Self.system, &address, queue, listener)
            for object in watched {
                var input = Self.address(kAudioProcessPropertyIsRunningInput)
                AudioObjectRemovePropertyListenerBlock(object, &input, queue, listener)
            }
        }
    }

    private func look() {
        guard let listener = state.withLock({ $0.isCancelled ? nil : $0.listener }) else { return }
        let listed = processes()
        let objects = Set(listed.map(\.object))
        let (added, removed) = state.withLock { state in
            defer { state.watched = objects }
            return (objects.subtracting(state.watched), state.watched.subtracting(objects))
        }
        for object in added {
            var address = Self.address(kAudioProcessPropertyIsRunningInput)
            AudioObjectAddPropertyListenerBlock(object, &address, queue, listener)
        }
        for object in removed {
            var address = Self.address(kAudioProcessPropertyIsRunningInput)
            AudioObjectRemovePropertyListenerBlock(object, &address, queue, listener)
        }
        // ADR 0003 D202
        let found = added.isEmpty ? listed : processes()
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

    private static func address(
        _ selector: AudioObjectPropertySelector
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }
}
