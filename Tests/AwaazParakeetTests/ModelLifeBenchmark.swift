import AVFAudio
import AwaazAudio
import AwaazSpeech
@preconcurrency import CoreML
import Darwin
import Foundation
import Testing

@testable import AwaazParakeet

private func ms(_ duration: Duration) -> Double { duration / .milliseconds(1) }

private func fixed(_ value: Double, _ digits: Int = 1) -> String {
    String(format: "%.\(digits)f", value)
}

private func held() -> (footprint: Double, resident: Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return (Double(info.phys_footprint) / 1e6, Double(info.resident_size) / 1e6)
}

private func diskRead() -> Double {
    var info = rusage_info_v4()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return Double(info.ri_diskio_bytesread) / 1e6
}

@Suite(
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH_LIFE"] != nil))
struct ModelLifeBenchmark {
    static let clock = ContinuousClock()
    static let environment = ProcessInfo.processInfo.environment
    static let folder = URL(filePath: environment["AWAAZ_BENCH_MODEL"] ?? "/")
    static let name = environment["AWAAZ_BENCH_LIFE"] ?? ""

    static func say(_ text: String) { print("BENCH life \(name) | \(text)") }

    static func timed<Value>(
        _ label: String, _ body: () async throws -> Value
    ) async rethrows -> Value {
        let before = held()
        let read = diskRead()
        let began = clock.now
        let value = try await body()
        let took = ms(clock.now - began)
        let after = held()
        say(
            "\(label): \(fixed(took)) ms, footprint \(fixed(before.footprint)) to \(fixed(after.footprint)) MB, resident \(fixed(before.resident)) to \(fixed(after.resident)) MB, disk \(fixed(diskRead() - read)) MB"
        )
        return value
    }

    static func speech() throws -> [Float] {
        let path = try #require(environment["AWAAZ_BENCH_SPEECH"])
        let file = try AVAudioFile(forReading: URL(filePath: path))
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData)[0]
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    static func pcm(_ part: ArraySlice<Float>) throws -> AVAudioPCMBuffer {
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(part.count)))
        buffer.frameLength = AVAudioFrameCount(part.count)
        for (offset, sample) in part.enumerated() {
            buffer.floatChannelData![0][offset] = sample
        }
        return buffer
    }

    @Test(.enabled(if: ModelLifeBenchmark.name.hasPrefix("engines")))
    func engines() async throws {
        let live = LiveUnifiedEngine(config: UnifiedLatency.standard.config)
        let whole = WholeUnifiedEngine()
        let folder = Self.folder
        if Self.name.contains("together") {
            try await Self.timed("both engines loaded at the same time") {
                async let one: Void = live.loadModels(from: folder)
                async let two: Void = whole.loadModels(from: folder)
                _ = try await (one, two)
            }
        } else {
            try await Self.timed("live engine loaded") {
                try await live.loadModels(from: folder)
            }
            try await Self.timed("whole engine loaded after it") {
                try await whole.loadModels(from: folder)
            }
        }
        let speech = try Self.speech()
        for run in 1...10 {
            _ = try await Self.timed("whole pass over 3 s, run \(run)") {
                try await whole.transcribe(Array(speech[..<48_000]))
            }
        }
        for run in 1...10 {
            let part = speech[((run - 1) * 8_960)..<(run * 8_960)]
            try await live.appendAudio(Self.pcm(part))
            try await Self.timed("live words, 0.56 s step \(run)") {
                try await live.processBufferedAudio()
            }
        }
        let again = LiveUnifiedEngine(config: UnifiedLatency.standard.config)
        try await Self.timed("live engine loaded a second time") {
            try await again.loadModels(from: folder)
        }
        await again.cleanup()
        await live.cleanup()
        Self.say("live engine let go: footprint \(fixed(held().footprint)) MB")
    }

    struct Take {
        var text = ""
        var refused = 0.0
        var firstWord: Double?
        var answered = 0.0
        var free = 0.0
        var pass = "none"
    }

    @concurrent
    static func take(
        _ recognizer: UnifiedRecognizer, _ samples: [Float]
    ) async throws -> Take {
        var take = Take()
        let pressed = clock.now
        var updates: AsyncThrowingStream<TranscriptUpdate, any Error>?
        while updates == nil {
            do {
                updates = try await recognizer.start(
                    locale: Locale(identifier: "en_US"), vocabulary: [])
            } catch RecognitionError.modelsPreparing {
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        take.refused = ms(clock.now - pressed)
        let began = clock.now
        let stream = try #require(updates)
        let shown = Task.detached { () -> ContinuousClock.Instant? in
            var first: ContinuousClock.Instant?
            do {
                for try await update in stream where first == nil && !update.text.isEmpty {
                    first = ContinuousClock.now
                }
            } catch {}
            return first
        }
        let step = 1600
        for start in stride(from: 0, to: samples.count, by: step) {
            let end = min(start + step, samples.count)
            try await Task.sleep(
                until: began + .seconds(Double(end) / 16_000), clock: .continuous)
            if end == samples.count { await recognizer.released() }
            let buffer = try pcm(samples[start..<end])
            await recognizer.feed(
                CapturedBuffer(
                    buffer: buffer,
                    time: AVAudioTime(sampleTime: AVAudioFramePosition(start), atRate: 16_000),
                    level: AudioLevel(measuring: buffer)))
        }
        let released = clock.now
        take.text = try await recognizer.finish()
        take.answered = ms(clock.now - released)
        take.pass = await recognizer.lastPasted?.rawValue ?? "none"
        await recognizer.untilPutAway()
        take.free = ms(clock.now - released)
        take.firstWord = await shown.value.map { ms($0 - began) }
        return take
    }

    static func report(
        _ label: String, _ recognizer: UnifiedRecognizer, _ samples: [Float]
    ) async throws {
        let read = diskRead()
        let take = try await take(recognizer, samples)
        say(
            "\(label): refused for \(fixed(take.refused)) ms, first word shown \(take.firstWord.map { fixed($0) } ?? "never") ms after the press, text \(fixed(take.answered)) ms after release from the \(take.pass), engine free at \(fixed(take.free)) ms, \(take.text.split(separator: " ").count) words, disk \(fixed(diskRead() - read)) MB"
        )
    }

    static func purge() async throws {
        guard let flag = environment["AWAAZ_BENCH_PURGE"] else { return }
        _ = FileManager.default.createFile(atPath: flag, contents: nil)
        for _ in 0..<600 where FileManager.default.fileExists(atPath: flag) {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    static func squeeze() {
        let bytes = Int(Double(ProcessInfo.processInfo.physicalMemory) * 0.8)
        guard let start = mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0),
            start != MAP_FAILED
        else { return }
        arc4random_buf(start, bytes)
        munmap(start, bytes)
    }

    static func readAhead() {
        let encoder = folder.appending(
            path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8))
        guard
            let files = FileManager.default.enumerator(atPath: encoder.path(percentEncoded: false))
        else { return }
        for case let file as String in files where file.hasSuffix("weight.bin") {
            let path = encoder.appending(path: file).path(percentEncoded: false)
            guard let data = FileHandle(forReadingAtPath: path) else { continue }
            while let piece = try? data.read(upToCount: 8 << 20), !piece.isEmpty {}
            try? data.close()
        }
    }

    @Test(.enabled(if: ModelLifeBenchmark.name.hasPrefix("takes")))
    func takes() async throws {
        let samples = Array(try Self.speech()[..<64_000])
        let recognizer = UnifiedRecognizer(modelsDirectory: Self.folder)
        let launched = Self.clock.now
        let warming = Task {
            await recognizer.warmUp()
            return Self.clock.now
        }
        try await Self.report("take pressed at launch", recognizer, samples)
        Self.say("all models warm \(fixed(ms(await warming.value - launched))) ms after launch")
        for run in 2...7 {
            try await Self.report("take \(run)", recognizer, samples)
        }
        let memory = held()
        Self.say(
            "idle, both engines: footprint \(fixed(memory.footprint)) MB, resident \(fixed(memory.resident)) MB"
        )
        try await Task.sleep(for: .seconds(60))
        try await Self.report("take after 60 s idle", recognizer, samples)
        try await Self.report("the one after it", recognizer, samples)
        for round in 1...3 {
            try await Self.purge()
            try await Self.report("file cache purged, take, round \(round)", recognizer, samples)
            Self.squeeze()
            try await Self.report("memory squeezed, take, round \(round)", recognizer, samples)
            try await Self.report(
                "memory squeezed, take after, round \(round)", recognizer, samples)
            Self.squeeze()
            let reading = Task.detached { Self.readAhead() }
            try await Self.report(
                "memory squeezed, weights read from the press, round \(round)", recognizer, samples)
            await reading.value
        }
    }
}
