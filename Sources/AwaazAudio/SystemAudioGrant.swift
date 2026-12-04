import AVFAudio
import CoreAudio
import Foundation
import os

// ADR 0003 D211
/// Whether macOS lets awaaz read what other apps play (System Audio Recording), which no public call reports.
public enum SystemAudioGrant {
    // ADR 0003 D212
    static let level = Float(pow(10, -100.0 / 20))
    static let frequency = 440.0
    static let listen = 0.5

    /// Plays an inaudible tone, taps awaaz's own process and looks for it: true when the tap hears it, false when the tap reads only exact zeros, nil when the check could not run.
    @concurrent
    public static func check() async -> Bool? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1) else {
            return nil
        }
        let engine = AVAudioEngine()
        let source = AVAudioSourceNode(format: format) { _, timestamp, frames, list in
            let start = timestamp.pointee.mSampleTime
            for buffer in UnsafeMutableAudioBufferListPointer(list) {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for index in 0..<Int(frames) {
                    let phase = 2 * Double.pi * frequency * (start + Double(index)) / 48_000
                    data[index] = level * Float(sin(phase))
                }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            Log.audio.error("system audio check: no output (\(error))")
            return nil
        }
        defer { engine.stop() }
        guard let own = processObject(of: getpid()) else {
            Log.audio.error("system audio check: no process object")
            return nil
        }
        let tap: ProcessTap
        do {
            tap = try ProcessTap(processes: [own])
        } catch {
            Log.audio.error("system audio check: \(error)")
            return nil
        }
        defer { tap.stop() }
        let (reads, report) = AsyncStream<(sounds: Bool, seconds: Double)>.makeStream()
        do {
            try tap.start(
                into: { captured in
                    let buffer = captured.buffer
                    report.yield(
                        (buffer.hasSound, Double(buffer.frameLength) / buffer.format.sampleRate))
                },
                ended: { _ in report.finish() })
        } catch {
            Log.audio.error("system audio check: tap did not start (\(error))")
            return nil
        }
        var seconds = 0.0
        for await read in reads {
            if read.sounds { return true }
            seconds += read.seconds
            if seconds >= listen { return false }
        }
        return nil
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
