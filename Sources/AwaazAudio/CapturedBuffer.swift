import AVFAudio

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
    var end: UInt64 {
        time.hostTime
            + AVAudioTime.hostTime(
                forSeconds: Double(buffer.frameLength) / buffer.format.sampleRate)
    }

    func dropping(before instant: UInt64) -> CapturedBuffer? {
        guard instant > time.hostTime else { return self }
        let rate = buffer.format.sampleRate
        let cut = Int(
            (AVAudioTime.seconds(forHostTime: instant - time.hostTime) * rate).rounded())
        let frames = Int(buffer.frameLength) - cut
        guard frames > 0 else { return nil }
        guard cut > 0 else { return self }
        guard let pcm = buffer.slice(from: cut, frames: frames) else { return nil }
        let start = time.hostTime + AVAudioTime.hostTime(forSeconds: Double(cut) / rate)
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: start), level: AudioLevel(measuring: pcm))
    }
}
