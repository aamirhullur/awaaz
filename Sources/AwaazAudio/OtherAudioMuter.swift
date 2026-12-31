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
    /// The bundle id of the app the process runs from, its own for an app and the enclosing app's for a helper; empty outside an app.
    public let app: String
    public let isPlaying: Bool
    /// Whether it is running a microphone or another input now.
    public let isRecording: Bool

    public init(
        object: AudioObjectID, pid: pid_t, bundleID: String, app: String = "", isPlaying: Bool,
        isRecording: Bool = false
    ) {
        self.object = object
        self.pid = pid
        self.bundleID = bundleID
        self.app = app
        self.isPlaying = isPlaying
        self.isRecording = isRecording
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
            object: object, pid: pid, bundleID: bundleID, app: app ?? "", isPlaying: isPlaying,
            isRecording: isRecording)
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
        let inHeadphones = route == .headphones
        let kept = inHeadphones ? exceptions.union(calls).union(callServices) : exceptions
        let recording = inHeadphones ? processes.filter(\.isRecording) : []
        let sparing = processes.filter { process in
            process.pid == ownPID || process.isSpared
                || kept.contains { process.belongs(to: $0) }
                || recording.contains { process.isSameApp(as: $0) }
        }.map(\.object)
        let playing = processes.filter { $0.isPlaying && $0.pid != ownPID }.map(\.object)
        guard !playing.isEmpty else { return .skip(.nothingPlaying) }
        return Set(playing).isSubset(of: sparing)
            ? .skip(.onlyKeptPlaying) : .mute(sparing: sparing)
    }
}

// ADR 0003 D172
/// `OtherAudioMuting` through a Core Audio process tap whose mute behavior silences what it taps.
public final class OtherAudioMuter: OtherAudioMuting {
    private struct Active {
        let tapped: TapDevice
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
            let isHeld = state.withLock { state -> Bool in
                guard state.holders > 0 else { return false }
                state.active = active
                return true
            }
            // ADR 0003 D103
            guard isHeld else { return Self.stop(active) }
            Log.audio.notice(
                "other audio on \(String(describing: route), privacy: .public) muted in \(Int((ContinuousClock.now - began) / .milliseconds(1)), privacy: .public) ms, sparing \(sparing.count, privacy: .public) processes"
            )
        }
        return route
    }

    public func unmute() {
        let ended = state.withLock { state -> Active? in
            guard state.holders > 0 else { return nil }
            state.holders -= 1
            guard state.holders == 0 else { return nil }
            defer { state.active = nil }
            return state.active
        }
        guard let ended else { return }
        queue.async {
            Self.stop(ended)
            Log.audio.notice("other audio unmuted")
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
        description.muteBehavior = muting ? .muted : .unmuted
        let tapped: TapDevice
        do throws(TapDevice.Failure) {
            tapped = try TapDevice(description, named: "Awaaz Other Audio")
        } catch {
            switch error {
            case .tap(let status):
                Log.audio.error("other audio tap could not be made: \(status, privacy: .public)")
            case .device(let status):
                Log.audio.error("other audio tap could not be read: \(status, privacy: .public)")
            }
            return nil
        }
        var active = Active(tapped: tapped)
        var status = AudioDeviceCreateIOProcIDWithBlock(&active.proc, tapped.device, nil) {
            _, _, _, _, _ in
        }
        if status == noErr {
            status = AudioDeviceStart(tapped.device, active.proc)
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
            AudioDeviceStop(active.tapped.device, proc)
            AudioDeviceDestroyIOProcID(active.tapped.device, proc)
        }
        active.tapped.destroy()
    }

    static func outputInUse() -> Bool {
        AudioProperty.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice).map {
            AudioProperty.isSet(kAudioDevicePropertyDeviceIsRunningSomewhere, of: $0)
        } ?? false
    }

    // ADR 0003 D105
    /// Where the default output plays now.
    public static func route() -> OutputRoute {
        guard
            let device = AudioProperty.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice),
            let transport = AudioProperty.number(kAudioDevicePropertyTransportType, of: device)
        else { return .headphones }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            let source = AudioProperty.number(
                kAudioDevicePropertyDataSource, of: device,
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
        AudioProperty.objects(
            kAudioHardwarePropertyProcessObjectList, of: AudioProperty.system
        ).map { object in
            let pid =
                AudioProperty.value(kAudioProcessPropertyPID, of: object, initial: pid_t(-1)) ?? -1
            return AudioProcess(
                object: object, pid: pid,
                bundleID: AudioProperty.string(kAudioProcessPropertyBundleID, of: object) ?? "",
                executable: executablePath(of: pid) ?? "",
                isPlaying: AudioProperty.isSet(kAudioProcessPropertyIsRunningOutput, of: object),
                isRecording: AudioProperty.isSet(kAudioProcessPropertyIsRunningInput, of: object))
        }
    }

    /// The apps playing audio now, each once, without awaaz.
    public static func playingApps() -> [PlayingApp] {
        var seen = Set<String>()
        return processes().compactMap { process in
            guard process.isPlaying, process.pid != getpid() else { return nil }
            // ADR 0003 D107
            let isWebKit = process.bundleID.hasPrefix(AudioProcess.webKit)
            let app = isWebKit ? AudioProcess.safari : process.app
            let url =
                isWebKit ? URL(filePath: "/Applications/Safari.app") : appURL(of: process.pid)
            guard !app.isEmpty, let url, seen.insert(app).inserted else { return nil }
            return PlayingApp(bundleID: app, url: url)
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
        let parts = path.split(separator: "/")
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return "/" + parts[...index].joined(separator: "/")
    }
}
