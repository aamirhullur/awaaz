import AVFAudio

/// One buffer of a take with its timestamp and level. Out of `AudioCapturing` every buffer is
/// in one format, `CaptureStream.format`; inside capture a buffer is in its device's format.
public struct CapturedBuffer: @unchecked Sendable {
    /// The audio. Nothing mutates it after capture, which is what makes the unchecked conformance sound.
    public let buffer: AVAudioPCMBuffer
    /// When its first frame was captured: on the host clock, and out of `AudioCapturing` also
    /// in frames since the take began.
    public let time: AVAudioTime
    /// Peak and RMS of channel 0.
    public let level: AudioLevel

    public init(buffer: AVAudioPCMBuffer, time: AVAudioTime, level: AudioLevel) {
        self.buffer = buffer
        self.time = time
        self.level = level
    }
}
