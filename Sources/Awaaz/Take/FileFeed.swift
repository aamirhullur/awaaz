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

    // ADR 0001 D69
    static let longest = Duration.seconds(2 * 60 * 60)

    @concurrent
    static func hear(
        audio: Int32, with recognizer: any SpeechRecognizing, locale: Locale,
        vocabulary: [String], longest: Duration = longest,
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async -> Result<Heard, TranscribeFailure> {
        var info = stat()
        guard fstat(audio, &info) == 0 else { return .failure(.fileUnreadable) }
        // ADR 0010 D101
        guard info.st_mode & S_IFMT == S_IFREG else { return .failure(.unsupportedAudio) }
        guard lseek(audio, 0, SEEK_SET) == 0 else { return .failure(.fileUnreadable) }
        let input: AVAudioFile
        let converter: FormatConverter
        do {
            input = try AVAudioFile(forReading: URL(filePath: "/dev/fd/\(audio)"))
            converter = try FormatConverter(from: input.processingFormat)
        } catch {
            return .failure(.unsupportedAudio)
        }
        let limit = Int(longest.seconds * SpeechAudio.sampleRate)
        guard Double(input.length) / input.processingFormat.sampleRate <= longest.seconds else {
            return .failure(.tooLong)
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
        let heard = await feed(input, through: converter, limit: limit, to: recognizer)
        forwarding.cancel()
        _ = await forwarding.result
        return heard
    }

    private enum Fed {
        case all(samples: Int)
        case failed(TranscribeFailure)
    }

    // ADR 0001 D70
    private static func decode(
        _ input: AVAudioFile, through converter: FormatConverter, limit: Int,
        into recognizer: any SpeechRecognizing
    ) async -> Fed {
        var pending: [Float] = []
        var fed = 0
        var ended = false
        do {
            while !ended, !Task.isCancelled {
                let block: AVAudioPCMBuffer
                if let read = try nextBuffer(of: input) {
                    block = try converter.convert(read)
                } else {
                    block = try converter.flush()
                    ended = true
                }
                if let channel = block.floatChannelData?[0] {
                    pending.append(
                        contentsOf: UnsafeBufferPointer(start: channel, count: Int(block.frameLength)))
                }
                while pending.count >= chunk || (ended && !pending.isEmpty) {
                    let count = min(chunk, pending.count)
                    guard fed + count <= limit else { return .failed(.tooLong) }
                    guard let buffer = buffer(of: pending[..<count], at: fed) else {
                        return .failed(.internal)
                    }
                    await recognizer.feed(buffer)
                    fed += count
                    pending.removeFirst(count)
                }
            }
        } catch {
            Logger.app.error("remote request could not decode its file: \(error)")
            return .failed(.unsupportedAudio)
        }
        guard fed > 0 || input.length == 0 || Task.isCancelled else {
            return .failed(.unsupportedAudio)
        }
        return .all(samples: fed)
    }

    private static func feed(
        _ input: AVAudioFile, through converter: FormatConverter, limit: Int,
        to recognizer: any SpeechRecognizing
    ) async -> Result<Heard, TranscribeFailure> {
        let samples: Int
        switch await decode(input, through: converter, limit: limit, into: recognizer) {
        case .all(let count):
            samples = count
        case .failed(let failure):
            await recognizer.cancel()
            return .failure(failure)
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
        let seconds = Double(samples) / SpeechAudio.sampleRate
        return .success(Heard(text: text, duration: .seconds(seconds)))
    }

    private static func nextBuffer(of input: AVAudioFile) throws -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(input.processingFormat.sampleRate / 10)
        guard input.framePosition < input.length,
            let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: frames)
        else { return nil }
        try input.read(into: buffer, frameCount: frames)
        return buffer.frameLength > 0 ? buffer : nil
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
        buffer(of: samples[start..<min(start + chunk, samples.count)], at: start)
    }

    static func buffer(of slice: ArraySlice<Float>, at position: Int) -> CapturedBuffer? {
        guard
            let pcm = AVAudioPCMBuffer(
                pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(slice.count)),
            let channel = pcm.floatChannelData?[0]
        else { return nil }
        pcm.frameLength = AVAudioFrameCount(slice.count)
        for (offset, sample) in slice.enumerated() { channel[offset] = sample }
        let time = AVAudioTime(
            sampleTime: AVAudioFramePosition(position), atRate: SpeechAudio.sampleRate)
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }
}
