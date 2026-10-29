import AVFAudio
import AwaazSpeech
import Foundation
import Testing

@testable import AwaazAudio

/// A Bluetooth take end to end with no hardware: spoken words (from `say`) heard by the Mac's
/// microphone at 48 kHz and by AirPods in their call profile at 24 kHz, after the faint burst
/// and half second of zeros the profile switch delivers, joined by the capture stream and
/// transcribed by the installed speech model. These are the takes that failed on real AirPods:
/// first when the handover sent audio back in time, then when it took the burst for the
/// headset's audio and the zeros swallowed the first words. Skipped where the model is not
/// installed.
@Suite(.serialized) struct BluetoothTakeTests {
    static let locale = Locale(identifier: "en-US")
    nonisolated static let sentence =
        "The quick brown fox jumps over the lazy dog near the river bank."

    static func modelInstalled() async -> Bool {
        await SpeechAssets.status(locale: locale) == .installed
    }

    /// The sentence spoken by `say`, as mono Float32 at `rate`. `say` runs once and is awaited
    /// without blocking a thread, since the final pass's timing tests share the pool.
    private static func speech(at rate: Double) async throws -> AVAudioPCMBuffer {
        let (samples, spokenRate) = try await spoken.value
        let source = try #require(
            AVAudioFormat(standardFormatWithSampleRate: spokenRate, channels: 1))
        let read = try #require(
            AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count)))
        read.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer {
            read.floatChannelData?[0].update(from: $0.baseAddress!, count: samples.count)
        }
        let target = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let converter = try FormatConverter(from: source, to: target)
        var joined = [Float]()
        for part in [try converter.convert(read), try converter.flush()] {
            let data = try #require(part.floatChannelData)
            joined += UnsafeBufferPointer(start: data[0], count: Int(part.frameLength))
        }
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(joined.count)))
        buffer.frameLength = AVAudioFrameCount(joined.count)
        joined.withUnsafeBufferPointer {
            buffer.floatChannelData?[0].update(from: $0.baseAddress!, count: joined.count)
        }
        return buffer
    }

    /// The first channel of what `say` spoke, and its rate.
    private nonisolated static let spoken = Task<([Float], Double), any Error> {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-speech-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: url) }
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-o", url.path(percentEncoded: false), sentence]
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            say.terminationHandler = { _ in done.resume() }
            do { try say.run() } catch { done.resume(throwing: error) }
        }
        let file = try AVAudioFile(forReading: url)
        guard
            let read = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: read)
        guard let data = read.floatChannelData else { throw CocoaError(.fileReadCorruptFile) }
        let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(read.frameLength)))
        return (samples, file.processingFormat.sampleRate)
    }

    /// `audio` from `delay` seconds into the take, after exact zeros, in 100 ms buffers stamped
    /// on the host clock from `origin`.
    private static func buffers(
        of audio: AVAudioPCMBuffer, after delay: Double, origin: UInt64
    ) throws -> [CapturedBuffer] {
        let rate = audio.format.sampleRate
        let chunk = Int(rate / 10)
        let lead = Int(delay * rate)
        let total = lead + Int(audio.frameLength)
        let source = try #require(audio.floatChannelData?[0])
        return try stride(from: 0, to: total, by: chunk).map { start in
            let frames = min(chunk, total - start)
            let buffer = try #require(
                AVAudioPCMBuffer(pcmFormat: audio.format, frameCapacity: AVAudioFrameCount(frames)))
            buffer.frameLength = AVAudioFrameCount(frames)
            let target = try #require(buffer.floatChannelData?[0])
            for frame in 0..<frames {
                let index = start + frame - lead
                target[frame] = index >= 0 ? source[index] : 0
            }
            let time = AVAudioTime(
                hostTime: origin + AVAudioTime.hostTime(forSeconds: Double(start) / rate),
                sampleTime: AVAudioFramePosition(start), atRate: rate)
            return CapturedBuffer(buffer: buffer, time: time, level: AudioLevel(measuring: buffer))
        }
    }

    /// What the recognizer makes of `buffers`, fed in order.
    private func transcribe(_ buffers: [CapturedBuffer]) async throws -> String {
        let recognizer = AppleSpeechRecognizer()
        _ = try await recognizer.start(locale: Self.locale, vocabulary: [])
        for buffer in buffers {
            await recognizer.feed(buffer)
        }
        return try await recognizer.finish()
    }

    private static func words(_ text: String) -> Set<String> {
        Set(
            text.lowercased().split { !$0.isLetter }.map(String.init))
    }

    /// The bridge carries the burst and the zeros, the headset the rest: the take is heard
    /// whole, its first words included.
    @Test(.enabled { await BluetoothTakeTests.modelInstalled() })
    func aBridgedTakeIsHeardWholeAcrossTheHandover() async throws {
        let origin = AVAudioTime.hostTime(forSeconds: 1_000)
        let bridge = try await Self.buffers(of: Self.speech(at: 48_000), after: 0, origin: origin)
        let headset = try await Self.buffers(of: Self.speech(at: 24_000), after: 0, origin: origin)
            .enumerated().map { index, captured in
                // The call profile's faint burst, 300 ms of it, then as long of zeros.
                switch index {
                case 0...2: Self.scaled(captured, by: 0.0002)
                case 3...5: Self.scaled(captured, by: 0)
                default: captured
                }
            }
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation, bridged: true)
        // The two inputs deliver side by side, the bridge a little ahead.
        for index in 0..<max(bridge.count, headset.count) {
            if index < bridge.count { output.receive(bridge[index], from: .bridge) }
            if index < headset.count { output.receive(headset[index], from: .microphone) }
        }
        output.finish()
        var joined: [CapturedBuffer] = []
        for await buffer in stream { joined.append(buffer) }
        #expect(joined.allSatisfy { $0.buffer.format == CaptureStream.format })
        // Real from 600 ms, and for long enough half a second on.
        #expect(output.bridgedSeconds > 1.09 && output.bridgedSeconds < 1.21)
        let text = try await transcribe(joined)
        let heard = Self.words(text)
        #expect(
            heard.isSuperset(of: ["the", "quick", "brown", "fox", "jumps", "lazy", "dog"]),
            "heard: \(text)")
    }

    /// Why the stream stamps every buffer with the exact frames before it: the analyzer fails
    /// a session whose audio goes back in time (SFSpeechErrorDomain 17, audioDisordered), as
    /// the first bridge did when its rounded stamps overlapped at the handover. A change of
    /// format alone it takes. If either expectation breaks, the platform changed.
    @Test(.enabled { await BluetoothTakeTests.modelInstalled() })
    func theAnalyzerTakesAFormatChangeButNotAudioThatGoesBack() async throws {
        let origin = AVAudioTime.hostTime(forSeconds: 1_000)
        let first = try await Self.buffers(of: Self.speech(at: 48_000), after: 0, origin: origin)
        let second = try await Self.buffers(of: Self.speech(at: 24_000), after: 0, origin: origin)
        let switched = Array(first.prefix(10)) + Array(second.dropFirst(10))
        #expect(Self.words(try await transcribe(switched)).contains("dog"))
        let overlapping = first.enumerated().map { index, captured in
            index == 10 ? Self.restamped(captured, back: 480) : captured
        }
        await #expect(throws: (any Error).self) {
            _ = try await transcribe(overlapping)
        }
    }

    /// `captured` stamped `frames` earlier than it is.
    private static func restamped(_ captured: CapturedBuffer, back frames: Int) -> CapturedBuffer {
        let time = captured.time
        return CapturedBuffer(
            buffer: captured.buffer,
            time: AVAudioTime(
                hostTime: time.hostTime, sampleTime: time.sampleTime - AVAudioFramePosition(frames),
                atRate: time.sampleRate),
            level: captured.level)
    }

    /// `captured` with its samples multiplied by `gain`, so 0 makes it exact zeros.
    private static func scaled(_ captured: CapturedBuffer, by gain: Float) -> CapturedBuffer {
        if let data = captured.buffer.floatChannelData?[0] {
            for frame in 0..<Int(captured.buffer.frameLength) { data[frame] *= gain }
        }
        return CapturedBuffer(
            buffer: captured.buffer, time: captured.time,
            level: AudioLevel(measuring: captured.buffer))
    }
}
