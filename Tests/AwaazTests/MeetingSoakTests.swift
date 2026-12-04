import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazParakeet
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
import Darwin
import Foundation
import Synchronization
import Testing

@testable import Awaaz

// ADR 0017 D18
nonisolated enum CallSoak {
    static let environment = ProcessInfo.processInfo.environment
    static let folder = environment["AWAAZ_CALL_AUDIO"].map { URL(filePath: $0) }
    static let models = environment["AWAAZ_ENGLISH_MODELS"].map { URL(filePath: $0) }
    static let reference = environment["AWAAZ_CALL_REFERENCE"].map { URL(filePath: $0) }
    static let speed = environment["AWAAZ_SOAK_SPEED"].flatMap(Double.init) ?? 1
    static let longRun = environment["AWAAZ_SOAK_MINUTES"].flatMap(Double.init) ?? 60
    static var isEnabled: Bool { folder != nil && models != nil }

    static let rate = PauseCutter.sampleRate
    static let frames = 320
    static let anchor = AVAudioTime.hostTime(forSeconds: HostNow.origin)

    static let call: Result<[Float], any Error> = Result {
        guard let folder else { return [] }
        return try load(folder)
    }

    static let engine = Task { () -> UnifiedRecognizer? in
        guard let models else { return nil }
        let engine = UnifiedRecognizer(modelsDirectory: models)
        await engine.warmUp()
        return await engine.currentReadiness == .ready ? engine : nil
    }

    static func load(_ folder: URL) throws -> [Float] {
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        )
        .filter { !$0.lastPathComponent.hasPrefix(".") }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var samples: [Float] = []
        func append(_ pcm: AVAudioPCMBuffer) {
            guard let channel = pcm.floatChannelData?[0] else { return }
            samples.append(
                contentsOf: UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength)))
        }
        for url in files {
            guard let file = try? AVAudioFile(forReading: url) else { continue }
            let converter = try FormatConverter(
                from: file.processingFormat, to: CaptureStream.format)
            let block = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
            while file.framePosition < file.length,
                let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: block),
                (try? file.read(into: pcm)) != nil, pcm.frameLength > 0
            {
                append(try converter.convert(pcm))
            }
            append(try converter.flush())
        }
        return samples
    }

    static func buffer(_ index: Int, _ signal: Signal) -> CapturedBuffer {
        let pcm = AVAudioPCMBuffer(
            pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(frames))!
        pcm.frameLength = AVAudioFrameCount(frames)
        let data = pcm.floatChannelData![0]
        let first = index * frames
        for frame in 0..<frames {
            data[frame] = signal(first + frame)
        }
        let time = AVAudioTime(
            hostTime: AVAudioTime.hostTime(forSeconds: HostNow.origin + Double(first) / rate))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }

    static func expected(_ signal: Signal, track: Track, buffers: Int) -> [Expected] {
        var cutter = PauseCutter()
        var found: [Expected] = []
        func note(_ pieces: [PauseCutter.Piece], at index: Int) {
            for cut in pieces {
                let piece = MeetingCoordinator.piece(cut, of: track, since: anchor)
                found.append(
                    Expected(
                        key: PieceKey(cut.samples), track: track, start: piece.start,
                        duration: piece.duration,
                        emitted: Double((index + 1) * frames) / rate))
            }
        }
        for index in 0..<buffers {
            note(cutter.add(buffer(index, signal)), at: index)
        }
        note(cutter.finish(), at: buffers - 1)
        return found
    }

    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    static func footprint() -> Double {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : 0
    }

    static func percentile(_ values: [Double], _ share: Double) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
    }

    static func report(_ name: String, _ lines: [String]) {
        print(lines.map { "soak \(name): \($0)" }.joined(separator: "\n"))
    }
}

nonisolated struct Signal: Sendable {
    var audio: [Float] = []
    var gain: Float = 1
    var delay = 0
    var offset = 0
    var hiss: Float = 0.001

    static let quiet = Signal()

    func callAsFunction(_ frame: Int) -> Float {
        let noise = UInt32(truncatingIfNeeded: (frame &* 2_654_435_761) >> 7) & 0xFFFF
        var value = hiss * (Float(noise) / 32_768 - 1)
        if !audio.isEmpty, frame >= delay {
            value += gain * audio[(frame - delay + offset) % audio.count]
        }
        return value
    }
}

nonisolated struct PieceKey: Hashable, Sendable {
    let count: Int
    let first: Float
    let middle: Float

    init(_ samples: [Float]) {
        count = samples.count
        first = samples.first ?? 0
        middle = samples.isEmpty ? 0 : samples[samples.count / 2]
    }

    var seconds: Double { Double(count) / CallSoak.rate }
}

nonisolated struct Expected: Sendable {
    let key: PieceKey
    let track: Track
    let start: Double
    let duration: Double
    let emitted: Double
}

nonisolated final class TimedHearing: PieceHearing {
    enum Outcome: Sendable, Equatable {
        case heard
        case cancelled
        case failed(String)
    }

    struct Run: Sendable {
        let key: PieceKey
        let seconds: Double
        let cpu: Double
        let words: Int
        let outcome: Outcome
    }

    private struct State {
        var runs: [Run] = []
        var heardSeconds = 0.0
        var inEngine = 0
        var holds = false
        var held: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())
    private let engine: any PieceHearing

    init(_ engine: any PieceHearing) {
        self.engine = engine
    }

    var runs: [Run] { state.withLock { $0.runs } }
    var inEngine: Int { state.withLock { $0.inEngine } }
    var heard: [Run] { runs.filter { $0.outcome == .heard } }
    var heardSeconds: Double { state.withLock { $0.heardSeconds } }

    func hold() {
        state.withLock { $0.holds = true }
    }

    func release() {
        let held = state.withLock { state in
            state.holds = false
            defer { state.held = [] }
            return state.held
        }
        for waiter in held { waiter.resume() }
    }

    func piecesReady() async -> Bool {
        await engine.piecesReady()
    }

    func hear(piece samples: [Float]) async throws -> HeardPiece {
        await withCheckedContinuation { waiter in
            let waits = state.withLock { state in
                if state.holds { state.held.append(waiter) }
                return state.holds
            }
            if !waits { waiter.resume() }
        }
        let started = ContinuousClock.now
        let cpu = CallSoak.cpuSeconds()
        state.withLock { $0.inEngine += 1 }
        let outcome: Result<HeardPiece, any Error>
        do {
            outcome = .success(try await engine.hear(piece: samples))
        } catch {
            outcome = .failure(error)
        }
        let kind: Outcome =
            switch outcome {
            case .success: .heard
            case .failure(is CancellationError): .cancelled
            case .failure(let error): .failed(String(describing: error))
            }
        let run = Run(
            key: PieceKey(samples), seconds: (ContinuousClock.now - started).seconds,
            cpu: CallSoak.cpuSeconds() - cpu, words: (try? outcome.get().words.count) ?? 0,
            outcome: kind)
        state.withLock { state in
            state.inEngine -= 1
            state.runs.append(run)
            if kind == .heard { state.heardSeconds += run.key.seconds }
        }
        return try outcome.get()
    }
}

final class Soak {
    enum Pace {
        case realTime(Double)
        case draining(speed: Double, past: Double)
    }

    struct Minute {
        let at: Double
        let footprint: Double
        let cpu: Double
        let hearing: Double
        let backlog: Double
    }

    let rig: HotkeyTakeTests.Rig
    let meetings: MeetingCoordinator
    let hearing: TimedHearing
    let callTrack: FakeTrack
    let youTrack: FakeTrack
    let host: HostNow
    let speakers: Speakers
    var call: Signal
    var you = Signal.quiet
    var expected: [Expected] = [] {
        didSet {
            emitted = expected.sorted { $0.emitted < $1.emitted }
            cutThrough = 0
            cutSeconds = 0
        }
    }
    private var emitted: [Expected] = []
    private var cutThrough = 0
    private var cutSeconds = 0.0
    private(set) var sent = 0
    private(set) var meeting: UUID?
    private(set) var backlogs: [Double] = []
    private(set) var minutes: [Minute] = []
    private(set) var footprintBefore = 0.0
    private(set) var storeBefore = 0
    private(set) var cpuBefore = 0.0
    private var wall: ContinuousClock.Instant?

    init(
        rig: HotkeyTakeTests.Rig, meetings: MeetingCoordinator, hearing: TimedHearing,
        callTrack: FakeTrack, youTrack: FakeTrack, host: HostNow, speakers: Speakers,
        call: Signal
    ) {
        self.rig = rig
        self.meetings = meetings
        self.hearing = hearing
        self.callTrack = callTrack
        self.youTrack = youTrack
        self.host = host
        self.speakers = speakers
        self.call = call
    }

    static func buffers(_ seconds: Double) -> Int {
        Int((seconds * CallSoak.rate / Double(CallSoak.frames)).rounded())
    }

    var seconds: Double { Double(sent * CallSoak.frames) / CallSoak.rate }

    var lines: [MeetingLineRecord] {
        meeting.flatMap { try? rig.store.meeting(id: $0) }?.lines ?? []
    }

    var state: MeetingRecord.State? {
        meeting.flatMap { try? rig.store.meeting(id: $0) }?.meeting.state
    }

    var backlog: Double {
        while cutThrough < emitted.count, emitted[cutThrough].emitted <= seconds {
            cutSeconds += emitted[cutThrough].duration
            cutThrough += 1
        }
        return max(0, cutSeconds - hearing.heardSeconds)
    }

    func storeBytes() -> Int {
        let files = try? FileManager.default.contentsOfDirectory(
            at: rig.store.directory, includingPropertiesForKeys: [.fileSizeKey])
        return (files ?? []).compactMap {
            try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize
        }.reduce(0, +)
    }

    func start() async throws {
        storeBefore = storeBytes()
        footprintBefore = CallSoak.footprint()
        cpuBefore = CallSoak.cpuSeconds()
        try #require(await meetings.start(app: FakeCall.app, name: "Call"))
        meeting = meetings.recording?.id
    }

    func play(until seconds: Double, pace: Pace, while going: (() -> Bool)? = nil) async {
        let target = Self.buffers(seconds)
        let step = going == nil ? 5 : 1
        var started = wall ?? ContinuousClock.now
        wall = started
        while sent < target, going?() ?? true {
            for _ in 0..<min(step, target - sent) {
                host.now = Double((sent + 1) * CallSoak.frames) / CallSoak.rate
                callTrack.deliver(CallSoak.buffer(sent, call))
                youTrack.deliver(CallSoak.buffer(sent, you))
                sent += 1
            }
            let backlog = self.backlog
            backlogs.append(backlog)
            if sent % Self.buffers(60) == 0 || sent == target {
                minutes.append(
                    Minute(
                        at: self.seconds, footprint: CallSoak.footprint(),
                        cpu: CallSoak.cpuSeconds() - cpuBefore,
                        hearing: hearing.runs.reduce(0) { $0 + $1.seconds }, backlog: backlog))
            }
            let speed: Double
            switch pace {
            case .realTime(let pace):
                speed = pace
            case .draining(let pace, let past):
                speed = pace
                if backlog > past {
                    _ = await eventually { self.backlog <= past / 2 }
                    started = ContinuousClock.now - .seconds(self.seconds / speed)
                    wall = started
                }
            }
            try? await Task.sleep(
                until: started + .seconds(self.seconds / speed), clock: .continuous)
        }
    }

    func stop() async -> Double {
        let started = ContinuousClock.now
        await meetings.stop()
        return (ContinuousClock.now - started).seconds
    }
}

nonisolated enum Overlap {
    static let fillers: Set<String> = ["uh", "um", "uhm", "hmm", "mm", "mhm", "ah", "er"]

    static func words(_ text: String) -> [String] {
        text.replacing(#/\[[^\]]*\]/#, with: " ").lowercased()
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
            .filter { !fillers.contains($0) }
    }

    static func matched(_ reference: [String], _ heard: [String]) -> [(Int, Int)] {
        let rows = reference.count
        let columns = heard.count
        var table = [Int32](repeating: 0, count: (rows + 1) * (columns + 1))
        for row in stride(from: rows - 1, through: 0, by: -1) {
            for column in stride(from: columns - 1, through: 0, by: -1) {
                let here = row * (columns + 1) + column
                table[here] =
                    reference[row] == heard[column]
                    ? table[here + columns + 2] + 1
                    : max(table[here + columns + 1], table[here + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var row = 0
        var column = 0
        while row < rows, column < columns {
            let here = row * (columns + 1) + column
            if reference[row] == heard[column] {
                pairs.append((row, column))
                row += 1
                column += 1
            } else if table[here + columns + 1] >= table[here + 1] {
                row += 1
            } else {
                column += 1
            }
        }
        return pairs
    }
}

// ADR 0017 D18
@MainActor @Suite(.serialized, .enabled(if: CallSoak.isEnabled))
struct MeetingSoakTests {
    nonisolated static let dictated = "dictated into another app"

    func withSoak(
        route: OutputRoute = .headphones, _ body: (Soak) async throws -> Void
    ) async throws {
        let audio = try CallSoak.call.get()
        try #require(audio.count > Int(CallSoak.rate) * 60, "under a minute of call audio")
        let engine = try #require(await CallSoak.engine.value, "the English engine did not load")
        let hearing = TimedHearing(engine)
        let takes = FakeRecognizer(takes: Array(repeating: Self.dictated, count: 12))
        try await HotkeyTakeTests().withRig(recognizer: takes, pieces: hearing) { rig in
            let callTrack = FakeTrack()
            let youTrack = FakeTrack()
            let inputUse = FakeInputUse([FakeCall.app])
            let host = HostNow()
            let speakers = Speakers(route)
            var parts = MeetingCoordinator.Parts()
            parts.callTrack = { _ in callTrack }
            parts.youTrack = { _ in youTrack }
            parts.inputUse = inputUse
            parts.route = { speakers.route }
            parts.clock = rig.clock
            parts.hostTime = { _ in host.hostTime() }
            parts.systemAudio = { true }
            let meetings = MeetingCoordinator(
                takes: rig.coordinator, settings: rig.coordinator.settings, parts: parts)
            await meetings.open(rig.store)
            let soak = Soak(
                rig: rig, meetings: meetings, hearing: hearing, callTrack: callTrack,
                youTrack: youTrack, host: host, speakers: speakers, call: Signal(audio: audio))
            try await body(soak)
            hearing.release()
            if meetings.recording != nil { await meetings.stop() }
            #expect(meetings.phase == .idle)
            #expect(await eventually { !callTrack.isRunning && !youTrack.isRunning })
            #expect(await eventually { rig.coordinator.recognizerHolder == .nobody })
        }
    }

    func checkPieces(_ soak: Soak, _ name: String) -> [String] {
        let heard = soak.hearing.heard.map(\.key)
        let expected = soak.expected.sorted { $0.start < $1.start }
        let wanted = expected.map(\.key)
        let firstDifference =
            zip(heard, wanted).enumerated().first { $0.element.0 != $0.element.1 }?.offset
            ?? min(heard.count, wanted.count)
        #expect(
            heard == wanted,
            "\(name): \(heard.count) pieces heard, \(wanted.count) cut, first difference at \(firstDifference)"
        )
        let lines = soak.lines
        let starts = Set(expected.map { ($0.start * 1e6).rounded() })
        let unplaced = lines.filter { !starts.contains(($0.start * 1e6).rounded()) }
        #expect(unplaced.isEmpty, "\(name): \(unplaced.count) lines sit on no piece")
        #expect(lines.map(\.start) == lines.map(\.start).sorted(), "\(name): lines out of order")
        #expect(Set(lines.map(\.start)).count == lines.count, "\(name): a piece made two lines")
        let outside = lines.filter { line in
            line.end <= line.start
                || line.words.contains {
                    $0.start < line.start - 1e-6 || $0.end > line.end + 1e-6 || $0.end < $0.start
                }
        }
        #expect(outside.isEmpty, "\(name): \(outside.count) lines with times outside their piece")
        let calls = lines.filter { $0.track == .call }
        let overlapping = zip(calls, calls.dropFirst()).filter { $0.end > $1.start + 1e-6 }
        #expect(overlapping.isEmpty, "\(name): \(overlapping.count) call lines overlap the next")
        let worded = soak.hearing.heard.filter { $0.words > 0 }.count
        let cancelled = soak.hearing.runs.filter { $0.outcome == .cancelled }.count
        let failed = soak.hearing.runs.filter {
            if case .failed = $0.outcome { true } else { false }
        }
        #expect(failed.isEmpty, "\(name): engine failures \(failed.map(\.outcome))")
        let speech = expected.reduce(0) { $0 + $1.duration }
        let longest = expected.map(\.duration).max() ?? 0
        return [
            "pieces cut \(wanted.count) (\(Int(speech)) s of \(Int(soak.seconds)) s), heard \(heard.count), with words \(worded), lines \(lines.count) (you \(lines.filter { $0.track == .you }.count)), runs cancelled \(cancelled), longest piece \(String(format: "%.1f", longest)) s"
        ]
    }

    func costs(_ soak: Soak, stopped: Double, realTime: Bool = true) -> [String] {
        let runs = soak.hearing.runs
        let engineSeconds = runs.reduce(0) { $0 + $1.seconds }
        let engineCPU = runs.reduce(0) { $0 + $1.cpu }
        let cpu = CallSoak.cpuSeconds() - soak.cpuBefore
        let minutes = soak.seconds / 60
        let peak = max(soak.minutes.map(\.footprint).max() ?? 0, CallSoak.footprint())
        let perRun = runs.map(\.seconds)
        return [
            "recognizer \(String(format: "%.2f", engineSeconds / minutes)) s per minute of call, per piece p50 \(Int(CallSoak.percentile(perRun, 0.5) * 1000)) ms p95 \(Int(CallSoak.percentile(perRun, 0.95) * 1000)) ms max \(Int((perRun.max() ?? 0) * 1000)) ms",
            realTime
                ? "cpu outside hearing \(String(format: "%.2f", 100 * (cpu - engineCPU) / soak.seconds)) % of one core (harness included), in hearing \(String(format: "%.1f", engineCPU)) s"
                : "cpu \(String(format: "%.0f", cpu)) s in all, \(String(format: "%.1f", 100 * cpu / soak.seconds)) % of one core averaged over the call, engine included",
            "footprint before \(Int(soak.footprintBefore)) MB, peak \(Int(peak)) MB (+\(Int(peak - soak.footprintBefore)) MB), now \(Int(CallSoak.footprint())) MB",
            "backlog max \(String(format: "%.1f", soak.backlogs.max() ?? 0)) s, p95 \(String(format: "%.1f", CallSoak.percentile(soak.backlogs, 0.95))) s; stop drained in \(String(format: "%.2f", stopped)) s",
        ]
    }

    func overlap(_ soak: Soak) throws -> [String] {
        guard let url = CallSoak.reference else { return ["no reference transcript given"] }
        let reference = Overlap.words(
            try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
                .filter { $0.hasPrefix("[") }.joined(separator: " ")
                .replacing(#/\*\*[^*]*\*\*/#, with: " "))
        let lines = soak.lines
        var heard: [String] = []
        var lineOf: [Int] = []
        for (index, line) in lines.enumerated() {
            let words = Overlap.words(line.text)
            heard += words
            lineOf += Array(repeating: index, count: words.count)
        }
        let pairs = Overlap.matched(reference, heard)
        let recall = Double(pairs.count) / Double(max(reference.count, 1))
        let span = (pairs.last?.1 ?? 0) - (pairs.first?.1 ?? 0) + 1
        let precision = Double(pairs.count) / Double(max(span, 1))
        var atSeams = 0
        var inside = 0
        var runs: [Int] = []
        for (before, after) in zip([(-1, -1)] + pairs, pairs + [(reference.count, heard.count)]) {
            let missing = after.0 - before.0 - 1
            guard missing >= 3 else { continue }
            runs.append(missing)
            let left = before.1 >= 0 ? lineOf[before.1] : -1
            let right = after.1 < heard.count ? lineOf[after.1] : lines.count
            if left != right { atSeams += missing } else { inside += missing }
        }
        var doubled = 0
        var joined = 0
        for (line, next) in zip(lines, lines.dropFirst())
        where line.track == next.track && next.start - line.end < 0.05 {
            joined += 1
            if let last = Overlap.words(line.text).last, Overlap.words(next.text).first == last {
                doubled += 1
            }
        }
        #expect(recall >= 0.85, "word recall \(recall) against the reference")
        return [
            "word overlap: recall \(String(format: "%.3f", recall)) (\(pairs.count) of \(reference.count) reference words), precision \(String(format: "%.3f", precision)) (\(span) of \(heard.count) words heard in the reference's span)",
            "missing runs of 3+ reference words: \(runs.count) (\(runs.reduce(0, +)) words), \(atSeams) at a line seam, \(inside) inside a line",
            "seams with no gap between pieces \(joined), word doubled across one \(doubled)",
        ]
    }

    // ADR 0017 D18
    @Test func theStandupBecomesItsTranscriptInOrder() async throws {
        try await withSoak { soak in
            let seconds = Double(soak.call.audio.count) / CallSoak.rate
            let buffers = Soak.buffers(seconds)
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: buffers)
            let quiet = CallSoak.expected(.quiet, track: .you, buffers: buffers)
            #expect(quiet.isEmpty, "the quiet You track cut \(quiet.count) pieces")
            try await soak.start()
            await soak.play(until: seconds, pace: .realTime(CallSoak.speed))
            let latencies = soak.expected.map(\.emitted)
            let stopped = await soak.stop()
            #expect(soak.state == .ready)
            #expect(soak.backlogs.allSatisfy { $0 < PieceQueue.limit })
            let files = MeetingCoordinatorTests.files(in: soak.rig.store.directory)
            #expect(files.allSatisfy { $0.hasPrefix("awaaz.sqlite") }, "no audio: \(files)")
            var report = checkPieces(soak, "standup")
            report += costs(soak, stopped: stopped)
            report += try overlap(soak)
            report.append("speed \(CallSoak.speed)x, \(latencies.count) pieces")
            CallSoak.report("standup", report)
            let peak = max(soak.minutes.map(\.footprint).max() ?? 0, CallSoak.footprint())
            #expect(peak - soak.footprintBefore < 150, "meeting memory over budget")
        }
    }

    // ADR 0001 D72
    @Test func dictationMidCallGoesFirstLosesNoPieceAndStaysOut() async throws {
        try await withSoak { soak in
            let seconds = 240.0
            let presses = [40.0, 95.0, 150.0, 205.0]
            let speech = Signal(audio: soak.call.audio, offset: Int(CallSoak.rate) * 300)
            soak.expected = CallSoak.expected(
                soak.call, track: .call, buffers: Soak.buffers(seconds))
            try await soak.start()
            var waits: [Double] = []
            var held = 0
            for (index, at) in presses.enumerated() {
                await soak.play(until: at, pace: .realTime(CallSoak.speed))
                await soak.play(until: at + 30, pace: .realTime(CallSoak.speed)) {
                    soak.hearing.inEngine == 0
                }
                let sessions = soak.rig.recognizer.sessionsStarted
                let pressed = ContinuousClock.now
                held += soak.hearing.inEngine
                soak.rig.key.press(at: Double(index) * 10)
                soak.you = speech
                try #require(
                    await eventually { soak.rig.recognizer.sessionsStarted == sessions + 1 })
                waits.append((ContinuousClock.now - pressed).seconds * 1000)
                await soak.play(until: soak.seconds + 2.5, pace: .realTime(CallSoak.speed))
                soak.rig.key.release(at: Double(index) * 10 + 2.5)
                try #require(await eventually { soak.rig.storedTakes() == index + 1 })
                soak.you = .quiet
            }
            await soak.play(until: seconds, pace: .realTime(CallSoak.speed))
            _ = await soak.stop()
            let runs = soak.hearing.runs
            let cancelled = runs.indices.filter { runs[$0].outcome == .cancelled }
            for index in cancelled {
                let after = runs[(index + 1)...].first { $0.outcome != .cancelled }
                #expect(after?.key == runs[index].key, "the piece a press took is heard next")
                #expect(after?.outcome == .heard)
            }
            #expect(cancelled.count >= 1, "no press landed on a piece in the engine")
            let lines = soak.lines
            #expect(lines.allSatisfy { $0.track == .call }, "dictation reached the transcript")
            #expect(!lines.contains { $0.text.lowercased().contains("another app") })
            let takes = try soak.rig.store.takes(limit: 10)
            #expect(takes.count == presses.count)
            #expect(takes.allSatisfy { $0.rawText == Self.dictated })
            var report = checkPieces(soak, "dictation")
            report.append(
                "presses \(presses.count), landed on a piece in the engine \(held), pieces taken back \(cancelled.count), press to take start ms \(waits.map { Int($0) })"
            )
            CallSoak.report("dictation", report)
            #expect(waits.allSatisfy { $0 < 1000 }, "a take waited a second or more for a piece")
        }
    }

    // ADR 0017 D4
    @Test func onSpeakersTheCallsEchoStaysOutAndTheQueueKeepsUp() async throws {
        try await withSoak(route: .speakers) { soak in
            let seconds = 180.0
            let buffers = Soak.buffers(seconds)
            soak.you = Signal(audio: soak.call.audio, gain: 0.1, delay: 960)
            soak.expected =
                CallSoak.expected(soak.call, track: .call, buffers: buffers)
                + CallSoak.expected(soak.you, track: .you, buffers: buffers)
            try await soak.start()
            await soak.play(until: seconds, pace: .realTime(CallSoak.speed))
            let stopped = await soak.stop()
            let lines = soak.lines
            let you = lines.filter { $0.track == .you }
            let youPieces = soak.expected.filter { $0.track == .you }.count
            var report = [
                "you pieces \(youPieces), you lines kept \(you.count), call lines \(lines.count - you.count)"
            ]
            report += costs(soak, stopped: stopped)
            CallSoak.report("speakers", report)
            #expect(
                Double(you.count) <= Double(max(youPieces, 1)) * 0.1,
                "the call's echo reached the transcript as \(you.count) You lines")
            #expect(soak.backlogs.allSatisfy { $0 < PieceQueue.limit })
        }
    }

    // ADR 0017 D2
    @Test func anHourOfCallStaysInItsBudgets() async throws {
        try await withSoak { soak in
            let seconds = CallSoak.longRun * 60
            soak.expected = CallSoak.expected(
                soak.call, track: .call, buffers: Soak.buffers(seconds))
            try await soak.start()
            await soak.play(until: seconds, pace: .draining(speed: 30, past: 60))
            let stopped = await soak.stop()
            var report = checkPieces(soak, "hour")
            report += costs(soak, stopped: stopped, realTime: false)
            let service = Dictionary(
                soak.hearing.heard.map { ($0.key, $0.seconds) }, uniquingKeysWith: max)
            var free = 0.0
            var queued: [Expected] = []
            var waiting = soak.expected.sorted { $0.emitted < $1.emitted }[...]
            var worst = 0.0
            var lag: [Double] = []
            while !waiting.isEmpty || !queued.isEmpty {
                if queued.isEmpty, let next = waiting.first { free = max(free, next.emitted) }
                while let next = waiting.first, next.emitted <= free {
                    queued.append(waiting.removeFirst())
                }
                worst = max(worst, queued.reduce(0) { $0 + $1.duration })
                guard let index = queued.indices.min(by: { queued[$0].start < queued[$1].start })
                else { continue }
                let piece = queued.remove(at: index)
                free += service[piece.key] ?? 0
                lag.append(free - piece.emitted)
            }
            report.append(
                "at real time: most queued \(String(format: "%.1f", worst)) s, piece ready to line p50 \(Int(CallSoak.percentile(lag, 0.5) * 1000)) ms p95 \(Int(CallSoak.percentile(lag, 0.95) * 1000)) ms max \(Int((lag.max() ?? 0) * 1000)) ms"
            )
            report.append(
                "store \(soak.storeBytes() / 1024) KB after \(Int(seconds / 60)) min, \(soak.storeBefore / 1024) KB before"
            )
            for minute in soak.minutes where Int(minute.at) % 600 == 0 {
                report.append(
                    "at \(Int(minute.at / 60)) min: footprint \(Int(minute.footprint)) MB, cpu \(String(format: "%.0f", minute.cpu)) s, engine \(String(format: "%.0f", minute.hearing)) s, backlog \(String(format: "%.1f", minute.backlog)) s"
                )
            }
            CallSoak.report("hour", report)
            #expect(worst < PieceQueue.limit, "at real time the queue would pass its bound")
            let settled = soak.minutes.filter { $0.at >= 600 }.map(\.footprint)
            #expect(
                (settled.max() ?? 0) - (settled.min() ?? 0) < 50,
                "memory grows over the hour: \(settled.map { Int($0) })")
            let peak = soak.minutes.map(\.footprint).max() ?? 0
            #expect(peak - soak.footprintBefore < 150, "meeting memory over budget")
        }
    }

    // ADR 0017 D13
    @Test func stopMidPieceHearsEverythingCut() async throws {
        try await withSoak { soak in
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: Soak.buffers(105))
            try await soak.start()
            await soak.play(until: 75, pace: .realTime(CallSoak.speed * 4))
            await soak.play(until: 105, pace: .realTime(CallSoak.speed * 4)) {
                soak.hearing.inEngine == 0
            }
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: soak.sent)
            let inEngine = soak.hearing.inEngine
            let stopped = await soak.stop()
            #expect(soak.state == .ready)
            var report = checkPieces(soak, "stop")
            report.append(
                "stopped at \(String(format: "%.1f", soak.seconds)) s with \(inEngine) piece in the engine, drained in \(String(format: "%.2f", stopped)) s"
            )
            CallSoak.report("stop", report)
        }
    }

    // ADR 0017 D14
    @Test func quitMidCallKeepsTheLinesHeard() async throws {
        try await withSoak { soak in
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: Soak.buffers(105))
            try await soak.start()
            await soak.play(until: 75, pace: .realTime(CallSoak.speed * 4))
            try #require(await eventually { soak.backlog == 0 && soak.hearing.inEngine == 0 })
            let before = soak.lines
            await soak.play(until: 90, pace: .realTime(CallSoak.speed * 4)) {
                soak.hearing.inEngine == 0
            }
            soak.meetings.endAtQuit()
            let after = soak.lines
            #expect(soak.state == .interrupted)
            #expect(Array(after.prefix(before.count)).map(\.heard) == before.map(\.heard))
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: soak.sent)
            let unheard = soak.expected.reduce(0) { $0 + $1.duration } - soak.hearing.heardSeconds
            CallSoak.report(
                "quit",
                [
                    "quit at \(String(format: "%.1f", soak.seconds)) s: lines \(before.count) settled before, \(after.count) kept, \(String(format: "%.1f", unheard)) s of speech cut but not heard"
                ])
            let relaunched = MeetingCoordinator(
                takes: soak.rig.coordinator, settings: soak.rig.coordinator.settings)
            await relaunched.open(soak.rig.store)
            #expect(soak.state == .interrupted, "a relaunch leaves a quit meeting as quit left it")
        }
    }

    // ADR 0007 D107
    @Test func aKilledAppLeavesAnInterruptedMeetingWithItsLines() async throws {
        try await withSoak { soak in
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: Soak.buffers(105))
            try await soak.start()
            await soak.play(until: 75, pace: .realTime(CallSoak.speed * 4))
            try #require(await eventually { soak.backlog == 0 && soak.hearing.inEngine == 0 })
            soak.hearing.hold()
            await soak.play(until: 90, pace: .realTime(CallSoak.speed * 4))
            let written = soak.lines
            try #require(written.count >= 3)
            let meeting = try #require(soak.meeting)
            let reopened = try TakeStore(
                directory: soak.rig.store.directory, custody: soak.rig.custody)
            let relaunched = MeetingCoordinator(
                takes: soak.rig.coordinator, settings: soak.rig.coordinator.settings)
            await relaunched.open(reopened)
            let found = try reopened.meeting(id: meeting)
            #expect(found?.meeting.state == .interrupted)
            #expect(found?.lines.map(\.heard) == written.map(\.heard))
            CallSoak.report(
                "kill",
                [
                    "killed at \(String(format: "%.1f", soak.seconds)) s: relaunch finds \(found.map { "\($0.meeting.state)" } ?? "nothing") with \(found?.lines.count ?? 0) of \(written.count) lines"
                ])
        }
    }
}
