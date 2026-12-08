import AVFAudio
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

    struct Parts {
        var output: () -> AudioStreamBasicDescription?
        var play: (AsyncStream<Heard>.Continuation, Rendered) throws -> Playing
        var tap:
            (AsyncStream<Heard>.Continuation, @escaping @Sendable () -> Double) throws -> () -> Void

        static var live: Parts {
            Parts(output: outputFormat, play: playTone, tap: tapOwnProcess)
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
        guard carriesTone(output) else {
            Log.audio.notice(
                "system audio check: output \(describe(output), privacy: .public) may drop the tone"
            )
            return nil
        }
        let (heard, signal) = AsyncStream<Heard>.makeStream()
        let rendered = Rendered()
        let stopTap: () -> Void
        do {
            stopTap = try parts.tap(signal) { rendered.seconds(at: rate) }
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
                // ADR 0003 D216
                if answer == .denied, playing?.running() != true { return nil }
                return answer.allowed
            }
            // ADR 0003 D216
            guard playing == nil else { continue }
            do {
                playing = try parts.play(signal, rendered)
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

    static func outputFormat() -> AudioStreamBasicDescription? {
        guard let device = defaultOutput() else { return nil }
        return AudioProperty.streamFormat(kAudioStreamPropertyPhysicalFormat, of: device)
    }

    static func defaultOutput() -> AudioObjectID? {
        AudioProperty.value(
            kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject),
            initial: AudioObjectID(kAudioObjectUnknown)
        ).flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
    }

    static func playTone(
        _ heard: AsyncStream<Heard>.Continuation, rendered: Rendered
    ) throws -> Playing {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
            throw CaptureError.engineFailed("no tone format")
        }
        let engine = AVAudioEngine()
        // ADR 0003 D216
        let source = AVAudioSourceNode(format: format) { _, timestamp, frames, list in
            let start = timestamp.pointee.mSampleTime
            for buffer in UnsafeMutableAudioBufferListPointer(list) {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for index in 0..<Int(frames) {
                    let phase = 2 * Double.pi * frequency * (start + Double(index)) / rate
                    data[index] = level * Float(sin(phase))
                }
            }
            rendered.add(frames)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in heard.yield(.outputChanged) }
        do {
            try engine.start()
        } catch {
            NotificationCenter.default.removeObserver(observer)
            throw error
        }
        return Playing(
            stop: {
                NotificationCenter.default.removeObserver(observer)
                engine.stop()
            }, running: { engine.isRunning })
    }

    static func tapOwnProcess(
        _ heard: AsyncStream<Heard>.Continuation, rendered: @escaping @Sendable () -> Double
    ) throws -> () -> Void {
        guard let own = processObject(of: getpid()) else {
            throw CaptureError.engineFailed("no process object")
        }
        let tap = try ProcessTap(processes: [own])
        let output = outputFormat().map(describe) ?? "unknown"
        let tapped = tap.format.map(describe) ?? "unknown"
        Log.audio.notice(
            "system audio check: output \(output, privacy: .public), tap \(tapped, privacy: .public)"
        )
        try tap.start(
            into: { captured in
                let buffer = captured.buffer
                heard.yield(
                    .read(
                        sounds: buffer.hasSound,
                        seconds: Double(buffer.frameLength) / buffer.format.sampleRate,
                        rendered: rendered()))
            },
            ended: { _ in heard.yield(.ended) })
        return { tap.stop() }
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
    /// The frames of tone rendered so far: the tone adds to it on the audio thread, and the tap stamps each read with it.
    final class Rendered: Sendable {
        private let frames = Atomic<Int>(0)

        func add(_ count: AVAudioFrameCount) {
            frames.wrappingAdd(Int(count), ordering: .relaxed)
        }

        func seconds(at rate: Double) -> Double {
            Double(frames.load(ordering: .relaxed)) / rate
        }
    }
}
