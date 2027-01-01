import AVFAudio
import os

// ADR 0003 D164
/// One buffer of a take with its timestamp and level.
public struct CapturedBuffer: @unchecked Sendable {
    /// The audio. Nothing mutates it after capture, which is what makes the unchecked conformance sound.
    public let buffer: AVAudioPCMBuffer
    /// When its first frame was captured: on the host clock, and out of `AudioCapturing` also in frames since the take began.
    public let time: AVAudioTime
    /// Peak and RMS of channel 0.
    public let level: AudioLevel

    public init(buffer: AVAudioPCMBuffer, time: AVAudioTime, level: AudioLevel) {
        self.buffer = buffer
        self.time = time
        self.level = level
    }
}

extension CapturedBuffer {
    var seconds: Double { Double(buffer.frameLength) / buffer.format.sampleRate }

    var end: UInt64 { time.hostTime + AVAudioTime.hostTime(forSeconds: seconds) }

    func dropping(before instant: UInt64) -> CapturedBuffer? {
        slice(from: frames(until: instant))
    }

    func keeping(before instant: UInt64) -> CapturedBuffer? {
        slice(from: 0, count: frames(until: instant))
    }

    private func frames(until instant: UInt64) -> Int {
        let elapsed = max(instant, time.hostTime) - time.hostTime
        return Int((AVAudioTime.seconds(forHostTime: elapsed) * buffer.format.sampleRate).rounded())
    }

    // ADR 0003 D33
    func slice(from offset: Int, count: Int = .max) -> CapturedBuffer? {
        let length = Int(buffer.frameLength)
        let frames = min(count, length - offset)
        guard frames > 0 else { return nil }
        guard frames < length else { return self }
        guard let pcm = buffer.slice(from: offset, frames: frames) else {
            Log.audio.error("a cut buffer could not be copied, \(frames) frames dropped")
            return nil
        }
        let cut = AVAudioTime.hostTime(forSeconds: Double(offset) / pcm.format.sampleRate)
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: time.hostTime + cut),
            level: AudioLevel(measuring: pcm))
    }
}

extension AVAudioPCMBuffer {
    /// The samples of channel 0; none when the buffer is not Float32.
    public var firstChannel: [Float] {
        guard let channel = floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(frameLength)))
    }
}
