import AVFAudio
import AudioToolbox
import AwaazCore
import CoreAudio
import Foundation
import Synchronization
import os

// ADR 0003 D214
/// Whether macOS lets awaaz read what other apps play (System Audio Recording), which no public call reports.
public enum SystemAudioGrant {
    // ADR 0003 D215
    static let level = Float(pow(10, -100.0 / 20))
    static let frequency = 440.0
    static let rate = 48_000.0
    /// Seconds of tone the check must play, and read back as only zeros, before it says the grant is missing.
    public static let listen = 0.5
    // ADR 0003 D216
    /// Seconds of reads the check waits for its tone to start, and then for it to keep playing, before it answers unknown.
    public static let giveUp = 1.5
    // ADR 0012 D65
    static let checking = DispatchQueue(label: "com.razah.awaaz.audio.system-audio-check")
    static let toneBuffers = DispatchQueue(label: "com.razah.awaaz.audio.system-audio-tone")

    enum Heard: Equatable, Sendable {
        case outputChanged
        case read(sounds: Bool, seconds: Double, rendered: Double)
        case ended
    }

    enum Answer: Equatable {
        case allowed
        case denied
        case unknown

        var allowed: Bool? {
            switch self {
            case .allowed: true
            case .denied: false
            case .unknown: nil
            }
        }
    }

    // ADR 0003 D216
    struct Listening {
        private var counted = 0.0
        private var waited = 0.0

        mutating func add(_ heard: Heard) -> Answer? {
            switch heard {
            case .outputChanged, .ended:
                return .unknown
            case .read(sounds: true, _, _):
                return .allowed
            case .read(sounds: false, let seconds, let rendered):
                guard rendered > 0 else {
                    waited += seconds
                    return waited >= SystemAudioGrant.giveUp ? .unknown : nil
                }
                counted += seconds
                if counted >= SystemAudioGrant.listen, rendered >= SystemAudioGrant.listen {
                    return .denied
                }
                return counted >= SystemAudioGrant.giveUp ? .unknown : nil
            }
        }
    }

    struct Playing {
        var stop: () -> Void
        var running: () -> Bool
    }

    struct Output {
        var device: AudioObjectID
        var format: AudioStreamBasicDescription
    }

    struct Parts {
        var output: () -> Output?
        var play: (AsyncStream<Heard>.Continuation, Rendered) async throws -> Playing
        var tap:
            (AsyncStream<Heard>.Continuation, @escaping @Sendable () -> Double) async throws ->
                () -> Void

        static var live: Parts {
            Parts(output: currentOutput, play: playTone, tap: tapOwnProcess)
        }
    }

    /// Taps awaaz's own process, plays an inaudible tone once the tap reads and looks for it: true when the tap hears it, false when the tap reads only exact zeros once the tone plays, nil when the check could not tell.
    @concurrent
    public static func check() async -> Bool? {
        await check(with: .live)
    }

    static func check(with parts: Parts, trace: (Heard) -> Void = { _ in }) async -> Bool? {
        guard let output = parts.output() else {
            Log.audio.error("system audio check: no output format")
            return nil
        }
        // ADR 0003 D217
        guard carriesTone(output.format) else {
            Log.audio.notice(
                "system audio check: output \(describe(output.format), privacy: .public) may drop the tone"
            )
            return nil
        }
        let (heard, signal) = AsyncStream<Heard>.makeStream()
        let rendered = Rendered()
        let stopTap: () -> Void
        do {
            stopTap = try await parts.tap(signal) { rendered.seconds(at: rate) }
        } catch {
            Log.audio.error("system audio check: no tap (\(error))")
            return nil
        }
        defer { stopTap() }
        var playing: Playing?
        defer { playing?.stop() }
        var listening = Listening()
        for await event in heard {
            trace(event)
            if let answer = listening.add(event) {
                guard answer == .denied else { return answer.allowed }
                // ADR 0003 D216
                guard playing?.running() == true else { return nil }
                // ADR 0003 D217
                guard let now = parts.output(), now.device == output.device, carriesTone(now.format)
                else {
                    Log.audio.notice("system audio check: output changed while it listened")
                    return nil
                }
                return false
            }
            // ADR 0003 D216
            guard playing == nil else { continue }
            do {
                playing = try await parts.play(signal, rendered)
            } catch {
                Log.audio.error("system audio check: no tone (\(error))")
                return nil
            }
        }
        return nil
    }

    // ADR 0003 D217
    static func carriesTone(_ format: AudioStreamBasicDescription) -> Bool {
        format.mFormatFlags & kAudioFormatFlagIsFloat != 0 || format.mBitsPerChannel > 16
    }

    static func describe(_ format: AudioStreamBasicDescription) -> String {
        let kind = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 ? "float" : "int"
        return
            "\(Int(format.mSampleRate)) Hz, \(format.mChannelsPerFrame) ch, \(format.mBitsPerChannel)-bit \(kind)"
    }

    static func currentOutput() -> Output? {
        guard let device = defaultOutput(),
            let format = AudioProperty.streamFormat(kAudioStreamPropertyPhysicalFormat, of: device)
        else { return nil }
        return Output(device: device, format: format)
    }

    static func defaultOutput() -> AudioObjectID? {
        AudioProperty.value(
            kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject),
            initial: AudioObjectID(kAudioObjectUnknown)
        ).flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
    }

    // ADR 0003 D53
    // ADR 0012 D65
    static func playTone(
        _ heard: AsyncStream<Heard>.Continuation, rendered: Rendered
    ) async throws -> Playing {
        let tone = try await Blocking.run(on: checking) { () throws -> Tone in
            try Tone(heard: heard, rendered: rendered)
        }
        return Playing(stop: { checking.async { tone.stop() } }, running: { tone.running })
    }

    // ADR 0012 D65
    static func tapOwnProcess(
        _ heard: AsyncStream<Heard>.Continuation, rendered: @escaping @Sendable () -> Double
    ) async throws -> () -> Void {
        let tap = try await Blocking.run(on: checking) { () throws -> ProcessTap in
            guard let own = processObject(of: getpid()) else {
                throw CaptureError.engineFailed("no process object")
            }
            let made = try ProcessTap(processes: [own])
            let output = currentOutput().map { describe($0.format) } ?? "unknown"
            let tapped = made.format.map(describe) ?? "unknown"
            Log.audio.notice(
                "system audio check: output \(output, privacy: .public), tap \(tapped, privacy: .public)"
            )
            try made.start(
                into: { captured in
                    let buffer = captured.buffer
                    heard.yield(
                        .read(
                            sounds: buffer.hasSound,
                            seconds: Double(buffer.frameLength) / buffer.format.sampleRate,
                            rendered: rendered()))
                },
                ended: { _ in heard.yield(.ended) })
            return made
        }
        return { checking.async { tap.stop() } }
    }

    static func processObject(of pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var qualifier = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size),
            &qualifier, &size, &object)
        guard status == noErr, object != kAudioObjectUnknown else { return nil }
        return object
    }
}

extension SystemAudioGrant {
    // ADR 0003 D216
    final class Rendered: Sendable {
        private let frames = Atomic<Int>(0)

        func add(_ count: AVAudioFrameCount) {
            frames.wrappingAdd(Int(count), ordering: .relaxed)
        }

        func seconds(at rate: Double) -> Double {
            Double(frames.load(ordering: .relaxed)) / rate
        }
    }

    // ADR 0003 D53
    // ADR 0003 D216
    final class Tone: Sendable {
        static let frames = 1024
        static let primed = 3
        static let outputDevice = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

        private let audioQueue = Mutex<AudioQueueRef?>(nil)
        private let written = Atomic<Int>(0)
        private let ended = Atomic<Bool>(false)
        private let outputChanged:
            @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void

        init(heard: AsyncStream<Heard>.Continuation, rendered: Rendered) throws(CaptureError) {
            outputChanged = { _, _ in heard.yield(.outputChanged) }
            let returned:
                @Sendable @convention(block) (AudioQueueRef, AudioQueueBufferRef) -> Void = {
                    [self] output, buffer in
                    rendered.add(AVAudioFrameCount(Tone.frames))
                    audioQueue.withLock { stored in
                        guard stored != nil else { return }
                        fill(buffer)
                        AudioQueueEnqueueBuffer(output, buffer, 0, nil)
                    }
                }
            var address = Tone.outputDevice
            let watching = AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, SystemAudioGrant.toneBuffers,
                outputChanged)
            if watching != noErr {
                Log.audio.error("system audio check: output not watched (\(watching))")
            }
            var format = AudioStreamBasicDescription(
                mSampleRate: SystemAudioGrant.rate, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1,
                mBitsPerChannel: 32, mReserved: 0)
            let status = audioQueue.withLock { output -> OSStatus in
                var status = AudioQueueNewOutputWithDispatchQueue(
                    &output, &format, 0, SystemAudioGrant.toneBuffers, returned)
                guard status == noErr, let made = output else { return status }
                for _ in 0..<Tone.primed {
                    var buffer: AudioQueueBufferRef?
                    status = AudioQueueAllocateBuffer(
                        made, UInt32(Tone.frames * MemoryLayout<Float>.size), &buffer)
                    guard status == noErr, let buffer else { return status }
                    fill(buffer)
                    status = AudioQueueEnqueueBuffer(made, buffer, 0, nil)
                    guard status == noErr else { return status }
                }
                return AudioQueueStart(made, nil)
            }
            guard status == noErr else {
                stop()
                throw .engineFailed("tone not started (\(status))")
            }
        }

        var running: Bool {
            audioQueue.withLock { output -> Bool in
                guard let made = output else { return false }
                var value: UInt32 = 0
                var size = UInt32(MemoryLayout<UInt32>.size)
                let status = AudioQueueGetProperty(
                    made, kAudioQueueProperty_IsRunning, &value, &size)
                return status == noErr && value != 0
            }
        }

        func stop() {
            guard !ended.exchange(true, ordering: .relaxed) else { return }
            var address = Tone.outputDevice
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, SystemAudioGrant.toneBuffers,
                outputChanged)
            let made = audioQueue.withLock { output in
                defer { output = nil }
                return output
            }
            guard let made else { return }
            AudioQueueStop(made, true)
            AudioQueueDispose(made, true)
        }

        private func fill(_ buffer: AudioQueueBufferRef) {
            let first = written.wrappingAdd(Tone.frames, ordering: .relaxed).oldValue
            let data = buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self)
            for index in 0..<Tone.frames {
                let phase =
                    2 * Double.pi * SystemAudioGrant.frequency * Double(first + index)
                    / SystemAudioGrant.rate
                data[index] = SystemAudioGrant.level * Float(sin(phase))
            }
            buffer.pointee.mAudioDataByteSize = UInt32(Tone.frames * MemoryLayout<Float>.size)
        }
    }
}
