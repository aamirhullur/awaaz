import AVFAudio
import AwaazAudio
import Foundation
import Synchronization

/// The microphone of an E2E run, which never opens a real one: each take gets `seconds` of a
/// 440 Hz tone at once, then the stream stays open until `stop`, as a held key's microphone
/// would. One device, as the real one is: a start while it runs throws.
nonisolated final class ToneCapture: AudioCapturing {
    /// The device every take reports it ran on.
    static let device = AudioDevice(
        id: 0, uid: "e2e.tone", name: "E2E tone", isDefault: true, transport: .virtual)

    private let seconds: Double
    private let open = Mutex<AsyncStream<CapturedBuffer>.Continuation?>(nil)

    init(seconds: Double = 3) {
        self.seconds = seconds
    }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let running = open.withLock { open -> Bool in
            guard open == nil else { return true }
            open = continuation
            return false
        }
        if running { throw CaptureError.alreadyRunning }
        for buffer in Self.tone(seconds: seconds) {
            continuation.yield(buffer)
        }
        return stream
    }

    func stop() async -> CaptureSummary? {
        let continuation = open.withLock { open in
            defer { open = nil }
            return open
        }
        guard let continuation else { return nil }
        continuation.finish()
        return CaptureSummary(device: Self.device)
    }

    /// A tone in tenths of a second, as capture promises it: one format, back to back. An
    /// `amplitude` of 0.001 is under the speech floor, a tap's room noise.
    static func tone(seconds: Double, amplitude: Float = 0.3) -> [CapturedBuffer] {
        let format = CaptureStream.format
        let frames = AVAudioFrameCount(format.sampleRate / 10)
        return (0..<Int(seconds * 10)).compactMap { index in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
                let data = buffer.floatChannelData
            else { return nil }
            buffer.frameLength = frames
            for frame in 0..<Int(frames) {
                let time = Double(index * Int(frames) + frame) / format.sampleRate
                data[0][frame] = amplitude * Float(sin(2 * Double.pi * 440 * time))
            }
            return CapturedBuffer(
                buffer: buffer,
                time: AVAudioTime(
                    sampleTime: AVAudioFramePosition(index) * AVAudioFramePosition(frames),
                    atRate: format.sampleRate),
                level: AudioLevel(measuring: buffer))
        }
    }
}
