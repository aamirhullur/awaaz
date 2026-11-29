import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization
import os

import enum AwaazRemote.TranscribeFailure

nonisolated enum FileFeed {
    struct Heard: Sendable, Equatable {
        let text: String
        let duration: Duration
    }

    @concurrent
    static func hear(
        audio: Int32, with recognizer: any SpeechRecognizing, locale: Locale,
        vocabulary: [String], updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async -> Result<Heard, TranscribeFailure> {
        var info = stat()
        guard fstat(audio, &info) == 0 else { return .failure(.fileUnreadable) }
        // ADR 0010 D101
        guard info.st_mode & S_IFMT == S_IFREG else { return .failure(.unsupportedAudio) }
        guard lseek(audio, 0, SEEK_SET) == 0 else { return .failure(.fileUnreadable) }
        let samples: [Float]
        do {
            samples = try Self.samples(of: URL(filePath: "/dev/fd/\(audio)"))
        } catch {
            return .failure(.unsupportedAudio)
        }
        guard !Task.isCancelled else { return .failure(.cancelled) }
        let stream: AsyncThrowingStream<TranscriptUpdate, any Error>
        do {
            stream = try await recognizer.start(locale: locale, vocabulary: vocabulary)
        } catch RecognitionError.modelsPreparing {
            return .failure(.modelsPreparing)
        } catch RecognitionError.localeUnsupported, RecognitionError.assetsMissing {
            return .failure(.unsupportedLocale)
        } catch {
            Logger.app.error("remote request could not start the recognizer: \(error)")
            return .failure(.internal)
        }
        let forwarding = Task {
            for try await update in stream { updates(update) }
        }
        let heard = await feed(samples, to: recognizer)
        forwarding.cancel()
        _ = await forwarding.result
        return heard
    }

    private static func feed(
        _ samples: [Float], to recognizer: any SpeechRecognizing
    ) async -> Result<Heard, TranscribeFailure> {
        for start in starts(in: samples) {
            guard !Task.isCancelled, let buffer = buffer(of: samples, from: start) else { break }
            await recognizer.feed(buffer)
        }
        guard !Task.isCancelled else {
            await recognizer.cancel()
            return .failure(.cancelled)
        }
        await recognizer.released()
        let cancelling = Mutex<Task<Void, Never>?>(nil)
        let finished = await Result { () async throws -> String in
            try await withTaskCancellationHandler {
                try await recognizer.finish()
            } onCancel: {
                cancelling.withLock { $0 = Task { await recognizer.cancel() } }
            }
        }
        // ADR 0001 D68
        await cancelling.withLock { $0 }?.value
        guard !Task.isCancelled else { return .failure(.cancelled) }
        guard case .success(let text) = finished else {
            Logger.app.error("remote request recognition failed: \(String(describing: finished))")
            return .failure(.internal)
        }
        let seconds = Double(samples.count) / SpeechAudio.sampleRate
        return .success(Heard(text: text, duration: .seconds(seconds)))
    }

    // ADR 0013 D94
    static let chunk = Int(SpeechAudio.sampleRate / 50)

    static func samples(of file: URL) throws -> [Float] {
        let input = try AVAudioFile(forReading: file)
        var samples = TakeSamples(takeID: UUID())
        try forEachBuffer(of: input) { samples.append($0) }
        return samples.finish()
    }

    static func forEachBuffer(
        of input: AVAudioFile, _ body: (AVAudioPCMBuffer) throws -> Void
    ) throws {
        let frames = AVAudioFrameCount(input.processingFormat.sampleRate / 10)
        while input.framePosition < input.length {
            guard
                let buffer = AVAudioPCMBuffer(
                    pcmFormat: input.processingFormat, frameCapacity: frames)
            else { break }
            try input.read(into: buffer, frameCount: frames)
            guard buffer.frameLength > 0 else { break }
            try body(buffer)
        }
    }

    static func starts(in samples: [Float]) -> StrideTo<Int> {
        stride(from: 0, to: samples.count, by: chunk)
    }

    static func buffer(of samples: [Float], from start: Int) -> CapturedBuffer? {
        let slice = samples[start..<min(start + chunk, samples.count)]
        guard
            let pcm = AVAudioPCMBuffer(
                pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(slice.count)),
            let channel = pcm.floatChannelData?[0]
        else { return nil }
        pcm.frameLength = AVAudioFrameCount(slice.count)
        for (offset, sample) in slice.enumerated() { channel[offset] = sample }
        let time = AVAudioTime(
            sampleTime: AVAudioFramePosition(start), atRate: SpeechAudio.sampleRate)
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }
}
