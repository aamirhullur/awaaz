import CoreAudio
import Foundation
import Synchronization
import os

/// Which apps use audio: `InputUse` in the app, fakes in tests.
public protocol InputUseWatching: Sendable {
    /// What the apps do with audio now, then again each time it changes.
    func changes() -> AsyncStream<AudioUse>
}

// ADR 0003 D220
/// What the apps on this Mac do with audio, by bundle id, as one report of the watch.
public struct AudioUse: Equatable, Sendable {
    /// The apps running a microphone.
    public var recording: Set<String>
    /// The apps playing sound.
    public var playing: Set<String>
    /// The apps in `recording` the watch did not hear take a microphone: on one before it began, or found by a read another app's signal set off.
    public var unheard: Set<String>

    /// A report; `unheard` keeps only apps in `recording`.
    public init(
        recording: Set<String> = [], playing: Set<String> = [], unheard: Set<String> = []
    ) {
        self.recording = recording
        self.playing = playing
        self.unheard = unheard.intersection(recording)
    }
}

// ADR 0003 D200
/// Follows which apps run a microphone or play sound from the HAL's own events, and once a second while a microphone runs: helpers fold into their app and awaaz leaves itself out.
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

    public func changes() -> AsyncStream<AudioUse> {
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
            processes.filter(\.isRecording).compactMap {
                app(of: $0, ownPID: ownPID, isRunning: isRunning)
            })
    }

    static func app(
        of process: AudioProcess, ownPID: pid_t, isRunning: (String) -> Bool
    ) -> String? {
        guard process.pid != ownPID else { return nil }
        if process.bundleID.hasPrefix(AudioProcess.webKit) { return AudioProcess.safari }
        if !process.app.isEmpty { return process.app }
        // ADR 0003 D208
        guard !process.bundleID.isEmpty, isRunning(process.bundleID) else { return nil }
        return process.bundleID
    }
}

// ADR 0003 D201
struct HAL: Sendable {
    typealias Listener =
        @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void
    typealias Action = @Sendable () -> Void

    struct Signal: Hashable, Sendable {
        let object: AudioObjectID
        let selector: AudioObjectPropertySelector
        var scope = kAudioObjectPropertyScopeGlobal

        var address: AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(
                mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }

        // ADR 0003 D201
        var name: String { "object \(object) \(Self.code(selector)) in \(Self.code(scope))" }

        static func code(_ value: UInt32) -> String {
            let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
            guard bytes.allSatisfy({ (0x20..<0x7F).contains($0) }) else { return String(value) }
            return "'" + String(decoding: bytes, as: UTF8.self) + "'"
        }
    }

    struct Device: Hashable, Sendable {
        let object: AudioObjectID
        let isRunning: Bool
    }

    static let system = AudioObjectID(kAudioObjectSystemObject)

    var processes: @Sendable () -> [AudioProcess]
    var inputDevices: @Sendable () -> [Device]
    var uptime: @Sendable () -> Duration
    var listen: @Sendable (Signal, DispatchQueue, @escaping Listener) -> OSStatus
    var unlisten: @Sendable (Signal, DispatchQueue, @escaping Listener) -> Void
    // ADR 0003 D221
    var every: @Sendable (Duration, DispatchQueue, @escaping Action) -> Action

    static let live = HAL(
        processes: { OtherAudioMuter.processes() },
        inputDevices: {
            AudioDevices.inputIDs().map {
                Device(object: $0, isRunning: AudioDevices.isRunningSomewhere($0))
            }
        },
        uptime: { .nanoseconds(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) },
        listen: { signal, queue, listener in
            var address = signal.address
            return AudioObjectAddPropertyListenerBlock(signal.object, &address, queue, listener)
        },
        unlisten: { signal, queue, listener in
            var address = signal.address
            AudioObjectRemovePropertyListenerBlock(signal.object, &address, queue, listener)
        },
        every: { interval, queue, action in
            let ticker = Ticker(every: interval, on: queue, action)
            return { ticker.stop() }
        })
}

// ADR 0003 D221
private final class Ticker: Sendable {
    private let timer: Mutex<(any DispatchSourceTimer)?>

    init(every interval: Duration, on queue: DispatchQueue, _ action: @escaping HAL.Action) {
        let step = DispatchTimeInterval.milliseconds(Int(interval / .milliseconds(1)))
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + step, repeating: step, leeway: .milliseconds(100))
        source.setEventHandler { action() }
        source.activate()
        timer = Mutex(source)
    }

    func stop() {
        timer.withLock { source in
            source?.cancel()
            source = nil
        }
    }
}

// ADR 0003 D201
private final class InputWatch: Sendable {
    private struct State {
        var listening: [HAL.Signal: HAL.Listener] = [:]
        var last: Read?
        var told: AudioUse?
        var isCancelled = false
        var ticking: HAL.Action?
        var refused: Set<HAL.Signal> = []
    }

    private struct Read {
        let listed: Set<AudioObjectID>
        let running: Set<AudioObjectID>
        let at: Duration
    }

    private enum Cause {
        case start
        case tick
        case signal(HAL.Signal)
    }

    // ADR 0003 D220
    static let tie: Duration = .milliseconds(250)
    // ADR 0003 D221
    static let again: Duration = .seconds(1)

    private let queue = DispatchQueue(label: "com.razah.awaaz.audio.input-use")
    private let state = Mutex(State())
    private let ownPID: pid_t
    private let hal: HAL
    private let isRunning: @Sendable (String) -> Bool
    private let tell: @Sendable (AudioUse) -> Void

    init(
        ownPID: pid_t, hal: HAL, isRunning: @escaping @Sendable (String) -> Bool,
        tell: @escaping @Sendable (AudioUse) -> Void
    ) {
        self.ownPID = ownPID
        self.hal = hal
        self.isRunning = isRunning
        self.tell = tell
    }

    func start() {
        queue.async { [self] in look(after: .start) }
    }

    func cancel() {
        queue.async { [self] in
            let (listening, ticking) = state.withLock { state in
                state.isCancelled = true
                defer {
                    state.listening = [:]
                    state.ticking = nil
                }
                return (state.listening, state.ticking)
            }
            for (signal, listener) in listening {
                hal.unlisten(signal, queue, listener)
            }
            ticking?()
        }
    }

    private func look(after cause: Cause) {
        guard !state.withLock({ $0.isCancelled }) else { return }
        let listed = hal.processes()
        let devices = hal.inputDevices()
        tick(whileRunning: devices.contains(where: \.isRunning))
        let wanted = Self.signals(of: listed, devices: devices.map(\.object))
        let (added, removed) = state.withLock { state in
            (
                wanted.subtracting(state.listening.keys),
                state.listening.filter { !wanted.contains($0.key) }
            )
        }
        var made: [HAL.Signal: HAL.Listener] = [:]
        var refused: [HAL.Signal: OSStatus] = [:]
        for signal in added {
            let listener: HAL.Listener = { [weak self] _, _ in self?.look(after: .signal(signal)) }
            let status = hal.listen(signal, queue, listener)
            // ADR 0003 D201
            guard status == noErr else {
                refused[signal] = status
                continue
            }
            made[signal] = listener
        }
        for (signal, listener) in removed {
            hal.unlisten(signal, queue, listener)
        }
        let unlogged = state.withLock { state in
            defer { state.refused = Set(refused.keys) }
            return refused.filter { !state.refused.contains($0.key) }
        }
        for (signal, status) in unlogged {
            Log.audio.error(
                "input use listener failed on \(signal.name, privacy: .public): \(status, privacy: .public)"
            )
        }
        // ADR 0003 D202
        let found = made.isEmpty ? listed : hal.processes()
        let read = Read(
            listed: Set(found.map(\.object)),
            running: Set(devices.filter(\.isRunning).map(\.object)), at: hal.uptime())
        let use = state.withLock { state -> AudioUse? in
            state.listening.merge(made) { _, new in new }
            for signal in removed.keys { state.listening[signal] = nil }
            defer { state.last = read }
            let use = report(of: found, in: read, after: cause, told: state.told, last: state.last)
            guard use != state.told else { return nil }
            state.told = use
            return use
        }
        if let use {
            tell(use)
        }
    }

    // ADR 0003 D221
    private func tick(whileRunning running: Bool) {
        let stop = state.withLock { state -> HAL.Action? in
            guard !running else { return nil }
            defer { state.ticking = nil }
            return state.ticking
        }
        stop?()
        guard running, state.withLock({ $0.ticking == nil && !$0.isCancelled }) else { return }
        let ticking = hal.every(Self.again, queue) { [weak self] in self?.look(after: .tick) }
        state.withLock { $0.ticking = ticking }
    }

    // ADR 0003 D220
    private func report(
        of found: [AudioProcess], in read: Read, after cause: Cause, told: AudioUse?, last: Read?
    ) -> AudioUse {
        let app: (AudioProcess) -> String? = {
            InputUse.app(of: $0, ownPID: self.ownPID, isRunning: self.isRunning)
        }
        let recording = Set(found.filter(\.isRecording).compactMap(app))
        let playing = Set(found.filter(\.isPlaying).compactMap(app))
        let started = recording.subtracting(told?.recording ?? [])
        let heard = started.filter { name in
            guard let last else { return false }
            let trigger: HAL.Signal
            switch cause {
            case .start: return false
            // ADR 0003 D221
            case .tick: return true
            case .signal(let signal): trigger = signal
            }
            if read.at - last.at <= Self.tie { return true }
            switch trigger.selector {
            case kAudioHardwarePropertyProcessObjectList where trigger.object == HAL.system:
                return found.contains {
                    $0.isRecording && !last.listed.contains($0.object) && app($0) == name
                }
            case kAudioDevicePropertyDeviceIsRunningSomewhere:
                return !last.running.contains(trigger.object)
                    && read.running.contains(trigger.object)
            default:
                return trigger.object != HAL.system
                    && found.contains { $0.object == trigger.object && app($0) == name }
            }
        }
        return AudioUse(
            recording: recording, playing: playing,
            unheard: (told?.unheard ?? []).union(started.subtracting(heard)))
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
