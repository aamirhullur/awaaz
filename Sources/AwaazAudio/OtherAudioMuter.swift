import CoreAudio
import Foundation
import Synchronization
import os

// ADR 0003 D176
/// Silences what other apps play while a take records, so a video is not heard as dictation and does not talk over the person.
public protocol OtherAudioMuting: Sendable {
    // ADR 0003 D175
    /// Mutes the other apps' audio when some is playing, and says where it played, nil when it muted none; the apps in `exceptions` keep playing, and in headphones the call apps `calls` too.
    func muteIfAudible(sparing exceptions: Set<String>, calls: Set<String>) -> OutputRoute?
    /// Ends one `muteIfAudible` that returned a route; the audio comes back once none is left.
    func unmute()
    /// Asks for the system audio recording grant now, without muting, so its prompt comes when the person turns the feature on.
    func prepare()
}

/// Where the default output plays, for whether the mic can hear it.
public enum OutputRoute: Equatable, Sendable {
    /// The built-in speakers, or a display, TV or AirPlay speaker: the room hears it.
    case speakers
    // ADR 0003 D174
    /// Headphones, a Bluetooth or USB device, or a virtual one: assumed not to reach the mic.
    case headphones
}

/// One process that has audio open, as the HAL lists it.
public struct AudioProcess: Equatable, Sendable {
    public let object: AudioObjectID
    public let pid: pid_t
    public let bundleID: String
    /// The path of the process's executable, empty when it cannot be read.
    public let executable: String
    /// The bundle id of the app the process runs from, its own for an app and the enclosing app's for a helper; empty outside an app.
    public let app: String
    public let isPlaying: Bool
    /// Whether it is running a microphone or another input now.
    public let isRecording: Bool

    public init(
        object: AudioObjectID, pid: pid_t, bundleID: String, app: String = "", isPlaying: Bool,
        isRecording: Bool = false
    ) {
        self.init(
            object: object, pid: pid, bundleID: bundleID, executable: "", app: app,
            isPlaying: isPlaying, isRecording: isRecording)
    }

    /// A process as the HAL lists it, with its app read from the outermost app bundle around `executable`.
    public init(
        object: AudioObjectID, pid: pid_t, bundleID: String, executable: String, isPlaying: Bool,
        isRecording: Bool = false
    ) {
        let app = OtherAudioMuter.appPath(ofExecutable: executable).flatMap {
            Bundle(url: URL(filePath: $0))?.bundleIdentifier
        }
        self.init(
            object: object, pid: pid, bundleID: bundleID, executable: executable, app: app ?? "",
            isPlaying: isPlaying, isRecording: isRecording)
    }

    private init(
        object: AudioObjectID, pid: pid_t, bundleID: String, executable: String, app: String,
        isPlaying: Bool, isRecording: Bool
    ) {
        self.object = object
        self.pid = pid
        self.bundleID = bundleID
        self.executable = executable
        self.app = app
        self.isPlaying = isPlaying
        self.isRecording = isRecording
    }

    // ADR 0003 D222
    var isSpared: Bool {
        MuteDecision.spared.contains { bundleID.hasPrefix($0) }
    }

    // ADR 0003 D223
    func isSameApp(as other: AudioProcess) -> Bool {
        object == other.object || (!app.isEmpty && app == other.app)
    }

    // ADR 0003 D173
    /// Whether the person's exception for the app `bundleID` covers this process: through the app it runs from, its own id or a child id.
    public func belongs(to bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        return app == bundleID || self.bundleID == bundleID
            || self.bundleID.hasPrefix(bundleID + ".")
            || (bundleID == Self.safari && self.bundleID.hasPrefix(Self.webKit))
    }

    static let safari = "com.apple.Safari"
    static let webKit = "com.apple.WebKit."
}

/// An app playing audio now, for the Never mute list's Add App menu.
public struct PlayingApp: Equatable, Sendable {
    public let bundleID: String
    public let url: URL
}

/// What a press does about other audio.
public enum MuteDecision: Equatable, Sendable {
    /// Mute every process but these.
    case mute(sparing: [AudioObjectID])
    case skip(Reason)

    public enum Reason: Equatable, Sendable {
        case nothingPlaying
        // ADR 0003 D102
        case onlyKeptPlaying
    }

    /// Never muted, never listed and never recorded: VoiceOver and spoken content, which a person may be relying on.
    public static let spared = [
        "com.apple.VoiceOver", "com.apple.speech", "com.apple.accessibility",
    ]

    // ADR 0003 D223
    static let callServices: Set<String> = ["com.apple.avconferenced"]

    /// Mute when something other than awaaz, the spared services, the person's `exceptions` and, in headphones, an app on a call is playing.
    public static func decide(
        route: OutputRoute, processes: [AudioProcess], ownPID: pid_t, exceptions: Set<String>,
        calls: Set<String>
    ) -> MuteDecision {
        // ADR 0003 D223
        let kept =
            route == .headphones
            ? exceptions.union(calls).union(callServices) : exceptions
        let recording = route == .headphones ? processes.filter(\.isRecording) : []
        let sparing = processes.filter { process in
            process.pid == ownPID || process.isSpared
                || kept.contains { process.belongs(to: $0) }
                || recording.contains { process.isSameApp(as: $0) }
        }
        let spareSet = Set(sparing.map(\.object))
        let playing = processes.filter { $0.isPlaying && $0.pid != ownPID }
        guard !playing.isEmpty else { return .skip(.nothingPlaying) }
        guard playing.contains(where: { !spareSet.contains($0.object) }) else {
            return .skip(.onlyKeptPlaying)
        }
        return .mute(sparing: sparing.map(\.object))
    }
}

// ADR 0003 D172
/// `OtherAudioMuting` through a Core Audio process tap whose mute behavior silences what it taps.
public final class OtherAudioMuter: OtherAudioMuting {
    private struct Active {
        var tap = AudioObjectID(kAudioObjectUnknown)
        var device = AudioObjectID(kAudioObjectUnknown)
        var proc: AudioDeviceIOProcID?
    }

    private struct State {
        // ADR 0003 D100
        var holders = 0
        var active: Active?
    }

    private let state = Mutex(State())
    // ADR 0003 D101
    private let queue = DispatchQueue(label: "awaaz.other-audio", qos: .userInitiated)

    public init() {}

    // ADR 0003 D171
    /// Decides at the press from two quick reads, whether anything is using the output and its route; the per-process scan is left to the queue.
    public func muteIfAudible(sparing exceptions: Set<String>, calls: Set<String>) -> OutputRoute? {
        guard Self.outputInUse() else {
            Log.audio.info("other audio left playing: nothing playing")
            return nil
        }
        let route = Self.route()
        state.withLock { $0.holders += 1 }
        queue.async { [self] in
            guard state.withLock({ $0.holders > 0 && $0.active == nil }) else { return }
            let began = ContinuousClock.now
            let decision = MuteDecision.decide(
                route: route, processes: Self.processes(), ownPID: getpid(),
                exceptions: exceptions, calls: calls)
            guard case .mute(let sparing) = decision else {
                // ADR 0003 D102
                Log.audio.info(
                    "other audio left playing: \(String(describing: decision), privacy: .public)")
                return
            }
            guard let active = Self.start(sparing: sparing, muting: true) else { return }
            let keep = state.withLock { state -> Bool in
                guard state.holders > 0 else { return false }
                state.active = active
                return true
            }
            if keep {
                Log.audio.notice(
                    "other audio on \(String(describing: route), privacy: .public) muted in \(Int((ContinuousClock.now - began) / .milliseconds(1)), privacy: .public) ms, sparing \(sparing.count, privacy: .public) processes"
                )
            } else {
                Self.stop(active)
            }
        }
        return route
    }

    public func unmute() {
        let ended = state.withLock { state -> Active?? in
            guard state.holders > 0 else { return nil }
            state.holders -= 1
            guard state.holders == 0 else { return .some(nil) }
            defer { state.active = nil }
            return .some(state.active)
        }
        guard case .some(let active) = ended else { return }
        queue.async {
            // ADR 0003 D103
            if let active {
                Self.stop(active)
                Log.audio.notice("other audio unmuted")
            }
        }
    }

    public func prepare() {
        queue.async {
            // ADR 0003 D104
            if let active = Self.start(sparing: [], muting: false) {
                Self.stop(active)
            }
        }
    }

    private static func start(sparing: [AudioObjectID], muting: Bool) -> Active? {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: sparing)
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = muting ? .muted : .unmuted
        var active = Active()
        var status = AudioHardwareCreateProcessTap(description, &active.tap)
        guard status == noErr else {
            Log.audio.error("other audio tap could not be made: \(status, privacy: .public)")
            return nil
        }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Awaaz Other Audio",
            kAudioAggregateDeviceUIDKey: "awaaz-other-audio-\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &active.device)
        if status == noErr {
            status = AudioDeviceCreateIOProcIDWithBlock(&active.proc, active.device, nil) {
                _, _, _, _, _ in
            }
        }
        if status == noErr {
            status = AudioDeviceStart(active.device, active.proc)
        }
        guard status == noErr else {
            Log.audio.error("other audio tap could not be read: \(status, privacy: .public)")
            stop(active)
            return nil
        }
        return active
    }

    private static func stop(_ active: Active) {
        if let proc = active.proc {
            AudioDeviceStop(active.device, proc)
            AudioDeviceDestroyIOProcID(active.device, proc)
        }
        if active.device != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(active.device)
        }
        if active.tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(active.tap)
        }
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func string(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID
    ) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
            let value
        else { return nil }
        return value.takeRetainedValue() as String
    }

    static func outputInUse() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard
            let device = AudioProperty.value(
                kAudioHardwarePropertyDefaultOutputDevice, of: system,
                initial: AudioObjectID(kAudioObjectUnknown)),
            let running = AudioProperty.value(
                kAudioDevicePropertyDeviceIsRunningSomewhere, of: device, initial: UInt32(0))
        else { return false }
        return running != 0
    }

    // ADR 0003 D105
    /// Where the default output plays now.
    public static func route() -> OutputRoute {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard
            let device = AudioProperty.value(
                kAudioHardwarePropertyDefaultOutputDevice, of: system,
                initial: AudioObjectID(kAudioObjectUnknown)),
            let transport = AudioProperty.value(
                kAudioDevicePropertyTransportType, of: device, initial: UInt32(0))
        else { return .headphones }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            let source = AudioProperty.value(
                kAudioDevicePropertyDataSource, of: device, initial: UInt32(0),
                scope: kAudioObjectPropertyScopeOutput)
            // ADR 0003 D106
            return source == 0x6864_706E ? .headphones : .speakers
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort,
            kAudioDeviceTransportTypeAirPlay:
            return .speakers
        default:
            return .headphones
        }
    }

    static func processes() -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else {
            return []
        }
        var objects = [AudioObjectID](
            repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return objects.compactMap { object in
            let isRecording =
                AudioProperty.value(
                    kAudioProcessPropertyIsRunningInput, of: object, initial: UInt32(0)
                )
                .map { $0 != 0 } ?? false
            let pid =
                AudioProperty.value(kAudioProcessPropertyPID, of: object, initial: pid_t(-1)) ?? -1
            return AudioProcess(
                object: object, pid: pid,
                bundleID: string(kAudioProcessPropertyBundleID, of: object) ?? "",
                executable: executablePath(of: pid) ?? "",
                isPlaying: AudioProperty.value(
                    kAudioProcessPropertyIsRunningOutput, of: object, initial: UInt32(0)
                )
                .map { $0 != 0 } ?? false,
                isRecording: isRecording)
        }
    }

    /// The apps playing audio now, each once, without awaaz.
    public static func playingApps() -> [PlayingApp] {
        var seen = Set<String>()
        return processes().compactMap { process in
            guard process.isPlaying, process.pid != getpid() else { return nil }
            // ADR 0003 D107
            if process.bundleID.hasPrefix(AudioProcess.webKit) {
                guard seen.insert(AudioProcess.safari).inserted else { return nil }
                return PlayingApp(
                    bundleID: AudioProcess.safari, url: URL(filePath: "/Applications/Safari.app"))
            }
            guard !process.app.isEmpty, let url = appURL(of: process.pid),
                seen.insert(process.app).inserted
            else { return nil }
            return PlayingApp(bundleID: process.app, url: url)
        }
    }

    // ADR 0003 D108
    static func appURL(of pid: pid_t) -> URL? {
        executablePath(of: pid).flatMap(appPath(ofExecutable:)).map { URL(filePath: $0) }
    }

    static func executablePath(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    // ADR 0003 D109
    static func appPath(ofExecutable path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return "/" + parts[...index].joined(separator: "/")
    }
}
