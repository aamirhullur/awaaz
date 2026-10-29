import CoreAudio
import Foundation
import Synchronization
import os

/// Silences what other apps play while a take records, so a video on the speakers is not heard
/// as dictation.
///
/// The speaker bleed bench (2026-10-26) found nothing else holds up: a Twitch stream
/// at 69% volume reached the MacBook mic as loud as the voice and the take typed the stream (164%
/// WER over 31 real takes); WebRTC's echo canceller removed the stream but deleted most of the
/// voice with it (69%); muting kept the voice (12%, 7.7% with no video) and typed no word of
/// the stream, live and on the bench.
public protocol OtherAudioMuting: Sendable {
    /// Mutes the other apps' audio when the speakers are playing some, and says whether it did;
    /// the apps in `exceptions` (main bundle ids) keep playing. Returns at once: the mute itself
    /// takes hold about 100 ms later. Every true needs one `unmute`.
    func muteIfAudible(sparing exceptions: Set<String>) -> Bool
    /// Ends one `muteIfAudible` that returned true; the audio comes back once none is left.
    func unmute()
    /// Asks for the system audio recording grant now, without muting, so its prompt comes when
    /// the person turns the feature on and not in the middle of a take.
    func prepare()
}

/// Where the default output plays, for whether the mic can hear it.
public enum OutputRoute: Equatable, Sendable {
    /// The built-in speakers, or a display, TV or AirPlay speaker: the room hears it.
    case speakers
    /// Headphones, a Bluetooth or USB device, or a virtual one: assumed not to reach the mic,
    /// since AirPods and USB headsets are the common case and a wrong mute is worse than a miss.
    case headphones
}

/// One process that has audio open, as the HAL lists it.
public struct AudioProcess: Equatable, Sendable {
    public let object: AudioObjectID
    public let pid: pid_t
    public let bundleID: String
    /// The bundle id of the app the process runs from, its own for an app and the enclosing
    /// app's for a helper (Chrome's renderers, an Electron app's helpers); empty when it runs
    /// from no app bundle.
    public let app: String
    public let isPlaying: Bool

    public init(
        object: AudioObjectID, pid: pid_t, bundleID: String, app: String = "", isPlaying: Bool
    ) {
        self.object = object
        self.pid = pid
        self.bundleID = bundleID
        self.app = app
        self.isPlaying = isPlaying
    }

    /// Whether the person's exception for the app `bundleID` covers this process: through the
    /// app it runs from, or its own id, exactly or as that id's child ("id.helper"). Safari
    /// plays through WebKit's shared GPU process, which runs from no app, so Safari's
    /// exception covers it (and with it any other app's web views).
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
        case headphones
        case nothingPlaying
    }

    /// Never muted and never listed: VoiceOver and spoken content, which a person may be
    /// relying on to dictate. Apple's own services, matched as prefixes.
    public static let spared = [
        "com.apple.VoiceOver", "com.apple.speech", "com.apple.accessibility",
    ]

    /// Mute when the room can hear the output and something other than awaaz, the spared
    /// services and the person's `exceptions` is playing; those are left out of the tap.
    public static func decide(
        route: OutputRoute, processes: [AudioProcess], ownPID: pid_t, exceptions: Set<String>
    ) -> MuteDecision {
        guard route == .speakers else { return .skip(.headphones) }
        let sparing = processes.filter { process in
            process.pid == ownPID || spared.contains { process.bundleID.hasPrefix($0) }
                || exceptions.contains { process.belongs(to: $0) }
        }
        let spareSet = Set(sparing.map(\.object))
        guard processes.contains(where: { $0.isPlaying && !spareSet.contains($0.object) }) else {
            return .skip(.nothingPlaying)
        }
        return .mute(sparing: sparing.map(\.object))
    }
}

/// `OtherAudioMuting` through a Core Audio process tap whose mute behavior silences what it taps.
/// A tap only mutes while something reads it (a tap alone left a test tone at full level), so
/// each mute also makes a private aggregate device on the tap with an IO proc that reads and
/// drops it. Made in 78 ms, lets go in 9 ms (bleedrec, 2026-10-26). The tap belongs to this
/// process, so a crash or quit brings the audio back.
public final class OtherAudioMuter: OtherAudioMuting {
    private struct Active {
        var tap = AudioObjectID(kAudioObjectUnknown)
        var device = AudioObjectID(kAudioObjectUnknown)
        var proc: AudioDeviceIOProcID?
    }

    private struct State {
        /// Takes holding the mute; a take's tail can overlap the next one's press.
        var holders = 0
        var active: Active?
    }

    private let state = Mutex(State())
    /// Makes and tears down the tap in order, off the caller's thread.
    private let queue = DispatchQueue(label: "awaaz.other-audio", qos: .userInitiated)

    public init() {}

    /// Decides at the press from two quick reads, the output's route and whether anything
    /// is using it (about 1 ms), and leaves the per-process scan to the queue: asking the HAL
    /// about every process took 40 to 220 ms, too long on the main actor at a press.
    public func muteIfAudible(sparing exceptions: Set<String>) -> Bool {
        let route = Self.route()
        guard route == .speakers, Self.outputInUse() else {
            Log.audio.info(
                "other audio left playing: \(route == .speakers ? "nothing playing" : "headphones", privacy: .public)"
            )
            return false
        }
        state.withLock { $0.holders += 1 }
        queue.async { [self] in
            guard state.withLock({ $0.holders > 0 && $0.active == nil }) else { return }
            let began = ContinuousClock.now
            let decision = MuteDecision.decide(
                route: route, processes: Self.processes(), ownPID: getpid(),
                exceptions: exceptions)
            guard case .mute(let sparing) = decision else {
                // Only awaaz, VoiceOver or a never-mute app is playing: nothing to silence.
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
                    "other audio muted in \(Int((ContinuousClock.now - began) / .milliseconds(1)), privacy: .public) ms, sparing \(sparing.count, privacy: .public) processes"
                )
            } else {
                Self.stop(active)
            }
        }
        return true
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
            // A mute still being made sees no holder and tears its own tap down.
            if let active {
                Self.stop(active)
                Log.audio.notice("other audio unmuted")
            }
        }
    }

    public func prepare() {
        queue.async {
            // An unmuting tap, read for a moment: the grant's prompt shows, nothing goes quiet.
            if let active = Self.start(sparing: [], muting: false) {
                Self.stop(active)
            }
        }
    }

    // MARK: HAL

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

    private static func value<T>(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID, initial: T,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> T? {
        var address = address(selector, scope)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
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

    /// Whether any process is using the default output now.
    static func outputInUse() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard
            let device = value(
                kAudioHardwarePropertyDefaultOutputDevice, of: system,
                initial: AudioObjectID(kAudioObjectUnknown)),
            let running = value(
                kAudioDevicePropertyDeviceIsRunningSomewhere, of: device, initial: UInt32(0))
        else { return false }
        return running != 0
    }

    /// The default output's route: built-in speakers (not the headphone jack), a display or
    /// TV, or AirPlay are heard in the room.
    static func route() -> OutputRoute {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard
            let device = value(
                kAudioHardwarePropertyDefaultOutputDevice, of: system,
                initial: AudioObjectID(kAudioObjectUnknown)),
            let transport = value(kAudioDevicePropertyTransportType, of: device, initial: UInt32(0))
        else { return .headphones }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            let source = value(
                kAudioDevicePropertyDataSource, of: device, initial: UInt32(0),
                scope: kAudioObjectPropertyScopeOutput)
            // 'hdpn': the headphone jack.
            return source == 0x6864_706E ? .headphones : .speakers
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort,
            kAudioDeviceTransportTypeAirPlay:
            return .speakers
        default:
            return .headphones
        }
    }

    /// Every process the HAL has audio open for.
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
        return objects.map { object in
            let pid = value(kAudioProcessPropertyPID, of: object, initial: pid_t(-1)) ?? -1
            return AudioProcess(
                object: object, pid: pid,
                bundleID: string(kAudioProcessPropertyBundleID, of: object) ?? "",
                app: appURL(of: pid).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? "",
                isPlaying: value(
                    kAudioProcessPropertyIsRunningOutput, of: object, initial: UInt32(0)
                )
                .map { $0 != 0 } ?? false)
        }
    }

    /// The apps playing audio now, each once, without awaaz.
    public static func playingApps() -> [PlayingApp] {
        var seen = Set<String>()
        return processes().compactMap { process in
            guard process.isPlaying, process.pid != getpid() else { return nil }
            // WebKit's player stands for Safari, whose exception covers it.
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

    /// The outermost app bundle the process runs from, through its executable's path.
    static func appURL(of pid: pid_t) -> URL? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return appPath(ofExecutable: String(cString: buffer)).map { URL(filePath: $0) }
    }

    /// The outermost ".app" in an executable's path: Chrome's helper app nested in its
    /// framework belongs to Chrome itself.
    static func appPath(ofExecutable path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return "/" + parts[...index].joined(separator: "/")
    }
}
