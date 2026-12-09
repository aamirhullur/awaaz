import AVFAudio
import AwaazCore
import CoreAudio
import Foundation
import Synchronization

// ADR 0003 D218
/// What macOS shows at this moment of the System Audio Recording grant, as lines to compare between a run with the grant on and one with it off.
public enum SystemAudioProbe {
    static let otherLevel = Float(pow(10, -90.0 / 20))
    static let checkLimit: Duration = .seconds(5)

    /// Runs the grant check, makes taps step by step on awaaz and on an afplay of an inaudible tone, and reports each step; `scratch` holds the tone file.
    @concurrent
    public static func report(scratch: URL) async -> [String] {
        var lines = [
            "time: \(Date.now.ISO8601Format())",
            "app: \(Bundle.main.bundleIdentifier ?? "none"), pid \(getpid())",
            "output: \(outputLine())",
        ]
        let trace = Trace()
        let answer = await Deadline.first(
            of: { await SystemAudioGrant.check(with: .live) { trace.add($0) } },
            within: checkLimit, on: ContinuousClock())
        if let answer {
            lines.append("check(): \(answer.map { String($0) } ?? "nil")")
        } else {
            lines.append("check(): no answer within \(checkLimit.components.seconds) s")
        }
        lines.append("check heard: \(trace.line)")
        if let own = SystemAudioGrant.processObject(of: getpid()) {
            // ADR 0012 D65
            lines += await Blocking.run(on: SystemAudioGrant.checking) {
                steps(for: [own], named: "own tap")
            }
        } else {
            lines.append("own tap: no process object")
        }
        lines += await otherApp(scratch: scratch)
        return lines
    }

    static func outputLine() -> String {
        guard let device = SystemAudioGrant.defaultOutput() else { return "none" }
        let transport = AudioProperty.value(
            kAudioDevicePropertyTransportType, of: device, initial: UInt32(0))
        let physical = AudioProperty.streamFormat(kAudioStreamPropertyPhysicalFormat, of: device)
        let virtual = AudioProperty.streamFormat(kAudioStreamPropertyVirtualFormat, of: device)
        return [
            "transport \(transport.map(AudioProperty.code) ?? "unknown")",
            "physical \(physical.map(SystemAudioGrant.describe) ?? "unreadable")",
            "virtual \(virtual.map(SystemAudioGrant.describe) ?? "unreadable")",
            "tone carried \(physical.map(SystemAudioGrant.carriesTone).map { String($0) } ?? "unknown")",
        ].joined(separator: ", ")
    }

    static func steps(for processes: [AudioObjectID], named name: String) -> [String] {
        let description = CATapDescription(monoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        let made = AudioHardwareCreateProcessTap(description, &tap)
        var lines = ["\(name) create: \(AudioProperty.describe(made))"]
        guard made == noErr else { return lines }
        defer { AudioHardwareDestroyProcessTap(tap) }
        let format = AudioProperty.value(
            kAudioTapPropertyFormat, of: tap, initial: AudioStreamBasicDescription())
        lines.append("\(name) format: \(format.map(SystemAudioGrant.describe) ?? "unreadable")")
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyDescription, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var reference = description
        let set = withUnsafeMutablePointer(to: &reference) {
            AudioObjectSetPropertyData(
                tap, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), $0)
        }
        lines.append("\(name) set description: \(AudioProperty.describe(set))")
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Awaaz Probe",
            kAudioAggregateDeviceUIDKey: "awaaz-probe-\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        let built = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        lines.append("\(name) aggregate: \(AudioProperty.describe(built))")
        guard built == noErr else { return lines }
        defer { AudioHardwareDestroyAggregateDevice(device) }
        var procedure: AudioDeviceIOProcID?
        let created = AudioDeviceCreateIOProcIDWithBlock(&procedure, device, nil) { _, _, _, _, _ in
        }
        lines.append("\(name) io proc: \(AudioProperty.describe(created))")
        guard created == noErr, let procedure else { return lines }
        defer { AudioDeviceDestroyIOProcID(device, procedure) }
        let started = AudioDeviceStart(device, procedure)
        lines.append("\(name) start: \(AudioProperty.describe(started))")
        if started == noErr { AudioDeviceStop(device, procedure) }
        return lines
    }

    static func otherApp(scratch: URL) async -> [String] {
        let file = scratch.appending(path: "probe-tone.wav")
        do {
            try writeTone(to: file)
        } catch {
            return ["other app: no tone file (\(error))"]
        }
        let (found, report) = AsyncStream<AudioObjectID?>.makeStream(
            bufferingPolicy: .bufferingOldest(1))
        let player = Process()
        player.executableURL = URL(filePath: "/usr/bin/afplay")
        player.arguments = [file.path(percentEncoded: false)]
        player.terminationHandler = { _ in report.yield(nil) }
        do {
            try player.run()
        } catch {
            return ["other app: afplay did not run (\(error))"]
        }
        defer { player.terminate() }
        let pid = player.processIdentifier
        let watching = Task {
            for await list in CallTap.processLists() {
                guard let process = list.first(where: { $0.pid == pid }) else { continue }
                report.yield(process.object)
                return
            }
        }
        defer {
            watching.cancel()
            report.finish()
        }
        var object: AudioObjectID?
        for await first in found {
            object = first
            break
        }
        guard let object else {
            return ["other app: afplay \(pid) ended before it had an audio process"]
        }
        var lines = ["other app: afplay of a 440 Hz tone at -90 dBFS, pid \(pid)"]
        // ADR 0012 D65
        lines += await Blocking.run(on: SystemAudioGrant.checking) {
            steps(for: [object], named: "other tap")
        }
        lines.append("other tap read: \(await read(object, during: .seconds(1.5)))")
        return lines
    }

    static func read(_ object: AudioObjectID, during duration: Duration) async -> String {
        let counts = Counts()
        let tap: ProcessTap
        do {
            // ADR 0012 D65
            tap = try await Blocking.run(on: SystemAudioGrant.checking) { () throws -> ProcessTap in
                let made = try ProcessTap(processes: [object])
                try made.start(into: { counts.add($0.buffer) }, ended: { _ in })
                return made
            }
        } catch {
            return "no read (\(error))"
        }
        try? await Task.sleep(for: duration)
        await Blocking.run(on: SystemAudioGrant.checking) { tap.stop() }
        return counts.line
    }

    static func writeTone(to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32,
            interleaved: false)
        let frames = AVAudioFrameCount(4 * 48_000)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
            let data = pcm.floatChannelData?[0]
        else { throw CaptureError.engineFailed("no tone buffer") }
        pcm.frameLength = frames
        for index in 0..<Int(frames) {
            data[index] = otherLevel * Float(sin(2 * Double.pi * 440 * Double(index) / 48_000))
        }
        try file.write(from: pcm)
    }
}

private final class Trace: Sendable {
    private struct State {
        var beforeRender = 0
        var reads = 0
        var sounding = 0
        var zerosAfterTone = 0
        var zeroSeconds = 0.0
        var rendered = 0.0
        var changed = false
        var ended = false
    }

    private let state = Mutex(State())

    func add(_ heard: SystemAudioGrant.Heard) {
        state.withLock {
            switch heard {
            case .outputChanged: $0.changed = true
            case .ended: $0.ended = true
            case .read(let sounds, let seconds, let rendered):
                $0.reads += 1
                if sounds { $0.sounding += 1 }
                if rendered == 0 { $0.beforeRender += 1 }
                // ADR 0003 D216
                if rendered > 0, !sounds {
                    $0.zerosAfterTone += 1
                    $0.zeroSeconds += seconds
                }
                $0.rendered = rendered
            }
        }
    }

    var line: String {
        state.withLock {
            "\($0.reads) reads, \($0.beforeRender) before the tone rendered, \($0.zerosAfterTone) of only zeros after it began (\(String(format: "%.2f", $0.zeroSeconds)) s), \($0.sounding) with sound, \(String(format: "%.2f", $0.rendered)) s of tone rendered, output changed \($0.changed), tap ended \($0.ended)"
        }
    }
}

private final class Counts: Sendable {
    private let state = Mutex((frames: 0, notZero: 0, peak: Float(0)))

    func add(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData else { return }
        let samples = UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
        let notZero = samples.count { $0 != 0 }
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        state.withLock {
            $0.frames += samples.count
            $0.notZero += notZero
            $0.peak = max($0.peak, peak)
        }
    }

    var line: String {
        state.withLock {
            let level = $0.peak > 0 ? String(format: "%.1f dBFS", 20 * log10($0.peak)) : "none"
            return "\($0.frames) frames, \($0.notZero) samples not zero, peak \(level)"
        }
    }
}
