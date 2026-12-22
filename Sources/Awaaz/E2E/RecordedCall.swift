import AVFAudio
import AwaazAudio
import AwaazMeetings
import Foundation
import Synchronization

nonisolated final class RecordedCall: TrackCapturing {
    static let flag = "--e2e-call-audio"

    static var folder: URL? {
        let arguments = CommandLine.arguments
        guard E2EMode.isActive, let index = arguments.firstIndex(of: flag),
            arguments.indices.contains(index + 1)
        else { return nil }
        return URL(filePath: arguments[index + 1], directoryHint: .isDirectory)
    }

    private let file: URL
    private let open = Mutex<AsyncStream<CapturedBuffer>.Continuation?>(nil)

    init(file: URL) {
        self.file = file
    }

    func start() async throws -> AsyncStream<CapturedBuffer> {
        let said = try Self.buffers(of: file)
        let quiet = ToneCapture.tone(seconds: 0.1, amplitude: 0)[0]
        let (stream, sink) = AsyncStream<CapturedBuffer>.makeStream()
        open.withLock { $0 = sink }
        let talking = Task {
            let began = mach_absolute_time()
            let start = ContinuousClock.now
            var index = 0
            while !Task.isCancelled {
                let captured = index < said.count ? said[index] : quiet
                let time = began + AVAudioTime.hostTime(forSeconds: Double(index) / 10)
                sink.yield(
                    CapturedBuffer(
                        buffer: captured.buffer, time: AVAudioTime(hostTime: time),
                        level: captured.level))
                index += 1
                try? await Task.sleep(until: start + .milliseconds(100 * index))
            }
        }
        sink.onTermination = { _ in talking.cancel() }
        return stream
    }

    func stop() async {
        open.withLock {
            $0?.finish()
            $0 = nil
        }
    }

    private static func buffers(of file: URL) throws -> [CapturedBuffer] {
        let audio = try AVAudioFile(
            forReading: file, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = AVAudioFrameCount(CaptureStream.format.sampleRate / 10)
        var buffers: [CapturedBuffer] = []
        while audio.framePosition < audio.length {
            guard
                let buffer = AVAudioPCMBuffer(
                    pcmFormat: audio.processingFormat, frameCapacity: frames)
            else { break }
            try audio.read(into: buffer, frameCount: frames)
            guard buffer.frameLength > 0 else { break }
            buffers.append(
                CapturedBuffer(
                    buffer: buffer, time: AVAudioTime(hostTime: mach_absolute_time()),
                    level: AudioLevel(measuring: buffer)))
        }
        return buffers
    }
}
