import AVFAudio
import AwaazTestSupport
import CoreAudio
import Foundation
import Synchronization
import Testing

@testable import AwaazAudio

final class ProcessWorld: Sendable {
    let sources = OpenedSources()
    private let reports: SourceReports<[AudioProcess]>

    init(_ processes: [AudioProcess]) {
        reports = SourceReports(processes)
    }

    func change(to processes: [AudioProcess]) {
        reports.change(to: processes)
    }

    func tap(
        matching matches: @escaping @Sendable (AudioProcess) -> Bool, ownPID: pid_t = 999
    ) -> CallTap {
        CallTap(
            matching: matches, ownPID: ownPID, lists: reports.changes,
            open: { [sources] objects throws(CaptureError) in
                try sources.open(objects.map(String.init).joined(separator: ","))
            })
    }

    func tap(app: String) -> CallTap {
        tap(matching: { $0.belongs(to: app) })
    }
}

@Suite struct CallTapTests {
    static let zoom = AudioProcess(
        object: 41, pid: 401, bundleID: "us.zoom.xos", app: "us.zoom.xos", isPlaying: true)
    static let zoomHelper = AudioProcess(
        object: 42, pid: 402, bundleID: "us.zoom.CptHost", app: "us.zoom.xos", isPlaying: false)
    static let slack = AudioProcess(
        object: 51, pid: 501, bundleID: "com.tinyspeck.slackmacgap",
        app: "com.tinyspeck.slackmacgap", isPlaying: true)
    static let awaaz = AudioProcess(
        object: 61, pid: 999, bundleID: "com.razah.awaaz", app: "com.razah.awaaz",
        isPlaying: false)

    // ADR 0003 D188
    @Test func everyProcessOfTheAppIsTappedAndNoOther() async throws {
        let world = ProcessWorld([Self.zoom, Self.slack, Self.zoomHelper])
        let tap = world.tap(app: "us.zoom.xos")
        _ = try await tap.start()
        #expect(world.sources.latest("41,42")?.isRunning == true)
        #expect(world.sources.count == 1)
        await tap.stop()
    }

    // ADR 0003 D222
    @Test func aTapOfEveryAppLeavesOutVoiceOverAndSpokenContent() async throws {
        let spared = [
            AudioProcess(
                object: 71, pid: 701, bundleID: "com.apple.VoiceOver", app: "com.apple.VoiceOver",
                isPlaying: true),
            AudioProcess(
                object: 72, pid: 702, bundleID: "com.apple.speech.speechsynthesisd", app: "",
                isPlaying: true),
            AudioProcess(
                object: 73, pid: 703, bundleID: "com.apple.accessibility.heard", app: "",
                isPlaying: true),
        ]
        let world = ProcessWorld([Self.zoom, Self.awaaz] + spared)
        let tap = world.tap(matching: CallTap.everyAppMatches)
        _ = try await tap.start()
        #expect(world.sources.latest("41")?.isRunning == true)
        #expect(world.sources.count == 1)
        await tap.stop()
    }

    @Test func awaazNeverTapsItself() async throws {
        let world = ProcessWorld([Self.zoom, Self.awaaz])
        let tap = world.tap(matching: { _ in true })
        _ = try await tap.start()
        #expect(world.sources.latest("41")?.isRunning == true)
        await tap.stop()
    }

    // ADR 0003 D190
    @Test func aHelperThatStartsMidCallJoinsTheTap() async throws {
        let world = ProcessWorld([Self.zoom])
        let tap = world.tap(app: "us.zoom.xos")
        _ = try await tap.start()
        let first = try #require(world.sources.latest("41"))
        world.change(to: [Self.zoom, Self.slack])
        world.change(to: [Self.zoom, Self.slack, Self.zoomHelper])
        try #require(await eventually { world.sources.latest("41,42")?.isRunning == true })
        for buffer in buffers(from: 0, to: 0.1) { first.deliver(buffer) }
        let joined = try #require(world.sources.latest("41,42"))
        for buffer in buffers(from: 0, to: 0.1) { joined.deliver(buffer) }
        try #require(await eventually { first.stops == 1 })
        #expect(world.sources.count == 2, "slack starting changed nothing")
        await tap.stop()
    }

    @Test func theTapOpensFromTheFirstWatchedProcessList() async throws {
        let sources = OpenedSources()
        let (reports, report) = AsyncStream<[AudioProcess]>.makeStream()
        report.yield([])
        let tap = CallTap(
            matching: { _ in true }, ownPID: 999, lists: { reports },
            open: { _ throws(CaptureError) in try sources.open("41") })

        _ = try await tap.start()
        #expect(sources.count == 0)
        report.yield([Self.zoom])
        try #require(await eventually { sources.latest("41")?.isRunning == true })
        #expect(sources.opened("41").count == 1)
        await tap.stop()
    }

    @Test func anAppWithNoAudioYetIsTappedOnceItHasSome() async throws {
        let world = ProcessWorld([Self.slack])
        let tap = world.tap(app: "us.zoom.xos")
        _ = try await tap.start()
        #expect(world.sources.count == 0)
        world.change(to: [Self.slack, Self.zoom])
        try #require(await eventually { world.sources.latest("41")?.isRunning == true })
        world.change(to: [Self.slack])
        try #require(await eventually { world.sources.latest("41")?.isRunning == false })
        await tap.stop()
    }

    @Test func whatTheAppPlaysStreamsAt16kMonoOnTheHostClock() async throws {
        let world = ProcessWorld([Self.zoom])
        let tap = world.tap(app: "us.zoom.xos")
        let stream = try await tap.start()
        let source = try #require(world.sources.latest("41"))
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 960, amplitudes: [0.3]))
        for index in 0..<10 {
            source.deliver(
                CapturedBuffer(
                    buffer: pcm, time: AVAudioTime(hostTime: Track.hostTime(Double(index) * 0.02)),
                    level: AudioLevel(measuring: pcm)))
        }
        await tap.stop()
        let out = await gather(stream)
        #expect(!out.isEmpty)
        #expect(out.allSatisfy { $0.buffer.format == CaptureStream.format })
        let first = try #require(out.first)
        #expect(abs(Track.seconds(first.time.hostTime)) < 0.001)
        let frames = out.reduce(0) { $0 + Int($1.buffer.frameLength) }
        #expect(abs(frames - 3200) < 64)
    }

    @Test func aSecondStartIsRefusedAndStopEndsTheStream() async throws {
        let world = ProcessWorld([Self.zoom])
        let tap = world.tap(app: "us.zoom.xos")
        let stream = try await tap.start()
        await #expect(throws: CaptureError.alreadyRunning) { try await tap.start() }
        await tap.stop()
        _ = await gather(stream)
        #expect(world.sources.latest("41")?.stops == 1)
        await tap.stop()
    }

    @Test func releasingTheTapClosesCaptureAndFinishesTheStream() async throws {
        let world = ProcessWorld([Self.zoom])
        var tap: CallTap? = world.tap(app: "us.zoom.xos")
        let stream = try await #require(tap).start()
        let source = try #require(world.sources.latest("41"))
        let finished = Mutex(false)
        let reading = Task {
            _ = await gather(stream)
            finished.withLock { $0 = true }
        }
        defer { reading.cancel() }

        tap = nil

        try #require(await eventually { finished.withLock { $0 } })
        #expect(source.stops == 1)
    }

    @Test func aCancelledStartDoesNotOpenATap() async {
        let world = ProcessWorld([Self.zoom])
        let tap = world.tap(app: "us.zoom.xos")
        let starting = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await #expect(throws: CancellationError.self) { try await tap.start() }
        }
        await starting.value
        #expect(world.sources.count == 0)
        await tap.stop()
    }

    @Test(arguments: [false, true])
    func startingCanBeInterruptedBeforeTheFirstReport(byStopping: Bool) async throws {
        let sources = OpenedSources()
        let (reports, report) = AsyncStream<[AudioProcess]>.makeStream()
        let subscribed = Mutex(false)
        let finished = Mutex(false)
        let tap = CallTap(
            matching: { _ in true }, ownPID: 999,
            lists: {
                subscribed.withLock { $0 = true }
                return reports
            },
            open: { _ throws(CaptureError) in try sources.open("41") })
        let starting = Task {
            await #expect(throws: CancellationError.self) { try await tap.start() }
            finished.withLock { $0 = true }
        }
        defer {
            report.finish()
            starting.cancel()
        }
        try #require(await eventually { subscribed.withLock { $0 } })

        let stopping = Task {
            if byStopping {
                await tap.stop()
            } else {
                starting.cancel()
            }
        }

        try #require(await eventually { finished.withLock { $0 } })
        await stopping.value
        #expect(sources.count == 0)
    }

    @Test func cancellingWhileTheTapOpensLeavesNoRunningCapture() async throws {
        let sources = OpenedSources()
        let opening = HeldTeardown()
        defer { opening.release() }
        let tap = CallTap(
            matching: { _ in true }, ownPID: 999,
            lists: SourceReports([Self.zoom]).changes,
            open: { _ throws(CaptureError) in
                opening.hold()
                return try sources.open("41")
            })
        let starting = Task { try await tap.start() }
        try #require(await eventually { opening.isHeld })
        starting.cancel()
        opening.release()
        await #expect(throws: CancellationError.self) { try await starting.value }
        #expect(sources.latest("41")?.isRunning == false)
        await tap.stop()
    }

    @Test func aStartIsRefusedUntilThePreviousTapFinishesStopping() async throws {
        let world = ProcessWorld([Self.zoom])
        let tap = world.tap(app: "us.zoom.xos")
        try await expectStartDuringTeardownRefused(tap, sources: world.sources, name: "41")
    }
}

final class Heard: Sendable {
    private let buffers = Mutex<[CapturedBuffer]>([])

    var all: [CapturedBuffer] { buffers.withLock { $0 } }

    var seconds: Double {
        buffers.withLock { $0.reduce(0) { $0 + Double($1.buffer.frameLength) / 16_000 } }
    }

    func add(_ buffer: CapturedBuffer) {
        buffers.withLock { $0.append(buffer) }
    }

    func samples(from start: UInt64, to end: UInt64) -> [Float] {
        all.filter { $0.time.hostTime >= start && $0.time.hostTime < end }.flatMap { captured in
            Array(
                UnsafeBufferPointer(
                    start: captured.buffer.floatChannelData?[0],
                    count: Int(captured.buffer.frameLength)))
        }
    }

    static func decibels(of samples: [Float], at frequency: Double) -> Float {
        let block = 1600
        var power = 0.0
        var blocks = 0
        var start = 0
        while start + block <= samples.count {
            var real = 0.0
            var imaginary = 0.0
            for index in 0..<block {
                let phase = 2 * Double.pi * frequency * Double(index) / 16_000
                real += Double(samples[start + index]) * cos(phase)
                imaginary += Double(samples[start + index]) * sin(phase)
            }
            let amplitude = 2 * (real * real + imaginary * imaginary).squareRoot() / Double(block)
            power += amplitude * amplitude / 2
            blocks += 1
            start += block
        }
        guard blocks > 0, power > 0 else { return -.infinity }
        return Float(10 * log10(power / Double(blocks)))
    }
}

final class Players: Sendable {
    private let pids = Mutex<Set<pid_t>>([])
    private let running = Mutex<[ChildProcess]>([])

    func contains(_ pid: pid_t) -> Bool { pids.withLock { $0.contains(pid) } }

    var reportSoFar: String {
        running.withLock { $0 }.map { "afplay \($0.process.processIdentifier): \($0.reportSoFar)" }
            .joined(separator: "; ")
    }

    func play(_ file: URL) throws -> pid_t {
        let player = try ChildProcess(
            URL(filePath: "/usr/bin/afplay"), [file.path(percentEncoded: false)])
        running.withLock { $0.append(player) }
        pids.withLock { _ = $0.insert(player.process.processIdentifier) }
        return player.process.processIdentifier
    }

    func stopAll() {
        for player in running.withLock({ $0 }) where player.isRunning {
            player.process.terminate()
            player.process.waitUntilExit()
        }
    }

    // ADR 0003 D203
    static func tone(
        _ frequency: Double, seconds: Double, in folder: URL,
        peak: Float = Float(pow(10, -90.0 / 20))
    ) throws -> URL {
        let url = folder.appending(path: "\(Int(frequency))-\(peak).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32,
            interleaved: false)
        let frames = AVAudioFrameCount(seconds * 48_000)
        let pcm = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        let data = try #require(pcm.floatChannelData?[0])
        pcm.frameLength = frames
        for index in 0..<Int(frames) {
            data[index] = peak * Float(sin(2 * Double.pi * frequency * Double(index) / 48_000))
        }
        try file.write(from: pcm)
        return url
    }
}

@Suite(
    .enabled(
        if: ProcessInfo.processInfo.environment["AWAAZ_CALL_TAP"] == "1",
        "plays inaudible -90 dBFS tones through afplay and taps them; AWAAZ_CALL_TAP=1"),
    .serialized)
struct CallTapLiveTests {
    @Test func aTapHearsItsAppAndTakesInANewProcessWithNoGap() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-call-tap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let players = Players()
        defer {
            players.stopAll()
            try? FileManager.default.removeItem(at: folder)
        }
        let low = try Players.tone(440, seconds: 8, in: folder)
        let high = try Players.tone(660, seconds: 5, in: folder)
        let first = try players.play(low)
        try #require(
            await eventually { OtherAudioMuter.processes().contains { $0.pid == first } },
            "\(players.reportSoFar)")
        let tap = CallTap(matching: { players.contains($0.pid) })
        let stream = try await tap.start()
        let heard = Heard()
        let listening = Task {
            for await buffer in stream { heard.add(buffer) }
        }
        try #require(await eventually { heard.seconds >= 2 }, "\(players.reportSoFar)")
        let joined = mach_absolute_time()
        let joining = try players.play(high)
        try #require(
            await eventually { OtherAudioMuter.processes().contains { $0.pid == joining } },
            "\(players.reportSoFar)")
        try #require(
            await eventually {
                Heard.decibels(
                    of: heard.samples(from: joined, to: .max), at: 660) > -100
            }, "\(players.reportSoFar)")
        let rebuilt = heard.all.last?.end ?? joined
        let second = AVAudioTime.hostTime(forSeconds: 1)
        try #require(
            await eventually { (heard.all.last?.end ?? 0) > rebuilt + second },
            "\(players.reportSoFar)")
        await tap.stop()
        await listening.value
        let all = heard.all
        #expect(all.allSatisfy { $0.buffer.format == CaptureStream.format })
        #expect(all.allSatisfy { $0.time.isHostTimeValid })
        let start = try #require(all.first).time.hostTime
        let before = heard.samples(
            from: start + AVAudioTime.hostTime(forSeconds: 0.3), to: joined)
        let after = heard.samples(from: rebuilt, to: .max)
        let lowBefore = Heard.decibels(of: before, at: 440)
        let highAfter = Heard.decibels(of: after, at: 660)
        let lowAfter = Heard.decibels(of: after, at: 440)
        #expect(abs(lowBefore + 93) < 2, "the first process at its file's level: \(lowBefore)")
        #expect(abs(highAfter + 93) < 2, "the second process once it joined: \(highAfter)")
        #expect(abs(lowAfter + 93) < 2, "the first kept through the rebuild: \(lowAfter)")
        var widest = (gap: 0.0, at: 0.0)
        for (earlier, later) in zip(all, all.dropFirst()) {
            let gap =
                AVAudioTime.seconds(forHostTime: later.time.hostTime)
                - AVAudioTime.seconds(forHostTime: earlier.end)
            if abs(gap) > abs(widest.gap) {
                widest = (gap, AVAudioTime.seconds(forHostTime: later.time.hostTime))
            }
        }
        let joinedAt = AVAudioTime.seconds(forHostTime: joined)
        #expect(
            abs(widest.gap) < 0.003, "no gap or overlap past 3 ms, the widest was \(widest.gap) s")
        print(
            "call tap live: 440 Hz before \(lowBefore) dB, 660 Hz after \(highAfter) dB, 440 Hz after \(lowAfter) dB, widest step \(widest.gap * 1000) ms (a gap when positive) at \(widest.at - joinedAt) s from the second process starting, over \(all.count) buffers"
        )
    }

    // ADR 0003 D214
    @Test func anAppPlayingSilenceReadsAsExactZerosAndTheGrantCheckStillHearsAwaaz() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-call-silence-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let players = Players()
        defer {
            players.stopAll()
            try? FileManager.default.removeItem(at: folder)
        }
        let silence = try Players.tone(440, seconds: 8, in: folder, peak: 0)
        let playing = try players.play(silence)
        try #require(
            await eventually {
                OtherAudioMuter.processes().contains { $0.pid == playing && $0.isPlaying }
            })
        let tap = CallTap(matching: { players.contains($0.pid) })
        let stream = try await tap.start()
        let heard = Heard()
        let listening = Task {
            for await buffer in stream { heard.add(buffer) }
        }
        try #require(await eventually { heard.seconds >= ZeroRun.window + 0.5 })
        var run = ZeroRun()
        let changes = heard.all.compactMap { run.add($0.buffer) }
        let allowed = await SystemAudioGrant.check()
        await tap.stop()
        await listening.value
        print(
            "call tap silence: \(heard.seconds) s read, changes \(changes), any sample not zero: \(heard.all.contains { $0.buffer.hasSound }), system audio allowed: \(String(describing: allowed))"
        )
        #expect(changes == [.silent], "a working tap on a silent app reads exact zeros")
        #expect(allowed == true, "the check hears awaaz's own inaudible tone")
    }
}
