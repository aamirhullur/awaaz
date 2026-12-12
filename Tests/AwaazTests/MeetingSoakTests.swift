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

    static let rate = PhraseCutter.sampleRate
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
        var cutter = PhraseCutter()
        var found: [Expected] = []
        var open: UInt64?
        func note(_ events: [PhraseCutter.Event], at index: Int) {
            for event in events {
                switch event {
                case .opened(let start):
                    open = start
                case .ended(let end, _):
                    guard let start = open else { continue }
                    open = nil
                    found.append(
                        Expected(
                            track: track, start: MeetingCoordinator.seconds(start, since: anchor),
                            end: MeetingCoordinator.seconds(end, since: anchor),
                            emitted: Double((index + 1) * frames) / rate))
                case .audio, .cut:
                    continue
                }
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

nonisolated struct Expected: Sendable {
    let track: Track
    let start: Double
    let end: Double
    let emitted: Double

    var duration: Double { end - start }
}

nonisolated final class TimedHearing: PieceHearing {
    enum Outcome: Sendable, Equatable {
        case heard
        case cancelled
        case failed(String)
    }

    struct Run: Sendable {
        let audio: Double
        let seconds: Double
        let cpu: Double
        let words: Int
        let outcome: Outcome
    }

    private struct State {
        var runs: [Run] = []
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
            audio: Double(samples.count) / CallSoak.rate,
            seconds: (ContinuousClock.now - started).seconds,
            cpu: CallSoak.cpuSeconds() - cpu, words: (try? outcome.get().words.count) ?? 0,
            outcome: kind)
        state.withLock { state in
            state.inEngine -= 1
            state.runs.append(run)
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
    var expected: [Expected] = []
    private(set) var sent = 0
    private(set) var meeting: UUID?
    private(set) var backlogs: [Double] = []
    private(set) var storedAt: [Double] = []
    private(set) var minutes: [Minute] = []
    private(set) var footprintBefore = 0.0
    private(set) var storeBefore = 0
    private(set) var cpuBefore = 0.0
    private var wall: ContinuousClock.Instant?
    private var speed = CallSoak.speed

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

    var backlog: Double { meetings.unheard }

    var settledDown: Bool { !meetings.hasWindowDue && hearing.inEngine == 0 }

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
            noteStored(at: self.seconds)
            let backlog = self.backlog
            backlogs.append(backlog)
            if sent % Self.buffers(60) == 0 || sent == target {
                minutes.append(
                    Minute(
                        at: self.seconds, footprint: CallSoak.footprint(),
                        cpu: CallSoak.cpuSeconds() - cpuBefore,
                        hearing: hearing.runs.reduce(0) { $0 + $1.seconds }, backlog: backlog))
            }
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
        let counts = Observations { [weak meetings = self.meetings] in meetings?.linesStored ?? 0 }
        let stored = Task { [weak self] in
            for await count in counts {
                guard !Task.isCancelled, let self else { return }
                noteStored(count, at: seconds + (ContinuousClock.now - started).seconds * speed)
            }
        }
        await meetings.stop()
        noteStored(at: seconds + (ContinuousClock.now - started).seconds * speed)
        stored.cancel()
        return (ContinuousClock.now - started).seconds
    }

    private func noteStored(_ count: Int? = nil, at seconds: Double) {
        while storedAt.count < count ?? meetings.linesStored {
            storedAt.append(seconds)
        }
    }
}

nonisolated enum Overlap {
    static let fillers: Set<String> = ["uh", "um", "uhm", "hmm", "mm", "mhm", "ah", "er"]

    struct Token {
        let key: String
        let capital: Bool
        let ends: Bool
    }

    static func words(_ text: String) -> [String] {
        tokens(text).map(\.key)
    }

    static func tokens(_ text: String) -> [Token] {
        let characters = Array(text.replacing(#/\[[^\]]*\]/#, with: " "))
        func isWord(_ character: Character) -> Bool {
            character.isLetter || character.isNumber || character == "'"
        }
        var found: [Token] = []
        var index = 0
        while index < characters.count {
            guard isWord(characters[index]) else {
                index += 1
                continue
            }
            let start = index
            while index < characters.count, isWord(characters[index]) { index += 1 }
            let word = String(characters[start..<index])
            let ends = index < characters.count && ".?!".contains(characters[index])
            guard !fillers.contains(word.lowercased()) else {
                if ends, let last = found.popLast() {
                    found.append(Token(key: last.key, capital: last.capital, ends: true))
                }
                continue
            }
            found.append(
                Token(key: word.lowercased(), capital: word.first?.isUppercase == true, ends: ends))
        }
        return found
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
            // ADR 0013 D431
            parts.speakerQoS = .userInitiated
            let meetings = MeetingCoordinator(
                takes: rig.coordinator, settings: rig.coordinator.settings, parts: parts)
            // ADR 0013 D432
            rig.wait(for: Leftovers(meetings))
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

    func checkPhrases(_ soak: Soak, _ name: String) -> [String] {
        let expected = soak.expected.sorted { $0.start < $1.start }
        let lines = soak.lines
        func track(_ line: MeetingLineRecord) -> Track { line.track == .you ? .you : .call }
        let unplaced = lines.filter { line in
            !expected.contains {
                $0.track == track(line) && line.start >= $0.start - 1e-3
                    && line.end <= $0.end + 1e-3
            }
        }
        #expect(unplaced.isEmpty, "\(name): \(unplaced.count) lines sit in no phrase")
        let silent = expected.filter { phrase in
            !lines.contains {
                track($0) == phrase.track && $0.start < phrase.end && $0.end > phrase.start
            }
        }
        #expect(
            silent.allSatisfy { $0.duration < 2 },
            "\(name): phrases of 2 s or more made no line: \(silent.filter { $0.duration >= 2 }.map { String(format: "%.1f+%.1f", $0.start, $0.duration) })"
        )
        #expect(lines.map(\.start) == lines.map(\.start).sorted(), "\(name): lines out of order")
        #expect(Set(lines.map(\.start)).count == lines.count, "\(name): two lines start together")
        let outside = lines.filter { line in
            line.end <= line.start
                || line.words.contains {
                    $0.start < line.start - 1e-6 || $0.end > line.end + 1e-6 || $0.end < $0.start
                }
        }
        #expect(outside.isEmpty, "\(name): \(outside.count) lines with times outside their span")
        let calls = lines.filter { $0.track == .call }
        let overlapping = zip(calls, calls.dropFirst()).filter { $0.end > $1.start + 1e-6 }
        #expect(overlapping.isEmpty, "\(name): \(overlapping.count) call lines overlap the next")
        let heard = soak.hearing.heard
        let worded = heard.filter { $0.words > 0 }.count
        let cancelled = soak.hearing.runs.filter { $0.outcome == .cancelled }.count
        let failed = soak.hearing.runs.filter {
            if case .failed = $0.outcome { true } else { false }
        }
        #expect(failed.isEmpty, "\(name): engine failures \(failed.map(\.outcome))")
        let speech = expected.reduce(0) { $0 + $1.duration }
        let longest = expected.map(\.duration).max() ?? 0
        let windowed = heard.reduce(0) { $0 + $1.audio }
        return [
            "phrases \(expected.count) (\(Int(speech)) s of \(Int(soak.seconds)) s), longest \(String(format: "%.1f", longest)) s, with no line \(silent.count); windows heard \(heard.count) (\(Int(windowed)) s of audio), with words \(worded), cancelled \(cancelled); lines \(lines.count) (you \(lines.filter { $0.track == .you }.count))"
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
        let spoken = Overlap.tokens(
            try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
                .filter { $0.hasPrefix("[") }.joined(separator: " ")
                .replacing(#/\*\*[^*]*\*\*/#, with: " "))
        let reference = spoken.map(\.key)
        let lines = soak.lines
        var tokens: [Overlap.Token] = []
        var lineOf: [Int] = []
        var firstOf: [Int] = []
        for (index, line) in lines.enumerated() {
            let words = Overlap.tokens(line.text)
            firstOf.append(tokens.count)
            tokens += words
            lineOf += Array(repeating: index, count: words.count)
        }
        let heard = tokens.map(\.key)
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
        let referenceOf = Dictionary(uniqueKeysWithValues: pairs.map { ($0.1, $0.0) })
        var seams = 0
        var strayPeriods = 0
        var wrongCapitals = 0
        var doubledAtSeams = 0
        var lostAtSeams = 0
        var lostRunsAtSeams = 0
        for index in lines.indices.dropLast()
        where lines[index].track == lines[index + 1].track && firstOf[index] < firstOf[index + 1]
            && firstOf[index + 1] < tokens.count
        {
            seams += 1
            let last = firstOf[index + 1] - 1
            let first = firstOf[index + 1]
            if tokens[last].ends, let at = referenceOf[last], !spoken[at].ends {
                strayPeriods += 1
            }
            if tokens[first].capital, let at = referenceOf[first], !spoken[at].capital {
                wrongCapitals += 1
            }
            if tokens[last].key == tokens[first].key,
                referenceOf[last] == nil || referenceOf[first] == nil
            {
                doubledAtSeams += 1
            }
        }
        for (before, after) in zip(pairs, pairs.dropFirst()) where after.0 - before.0 > 1 {
            guard lineOf[before.1] != lineOf[after.1] else { continue }
            lostAtSeams += after.0 - before.0 - 1
            lostRunsAtSeams += 1
        }
        var insideStray = 0
        var insideCapitals = 0
        for (at, index) in pairs {
            let atEnd = index + 1 == tokens.count || lineOf[index + 1] != lineOf[index]
            let atStart = index == 0 || lineOf[index - 1] != lineOf[index]
            if !atEnd, tokens[index].ends, !spoken[at].ends { insideStray += 1 }
            if !atStart, tokens[index].capital, !spoken[at].capital { insideCapitals += 1 }
        }
        let minutes = soak.seconds / 60
        let defects = strayPeriods + wrongCapitals + doubledAtSeams + lostRunsAtSeams
        #expect(recall >= 0.85, "word recall \(recall) against the reference")
        return [
            "word overlap: recall \(String(format: "%.3f", recall)) (\(pairs.count) of \(reference.count) reference words), precision \(String(format: "%.3f", precision)) (\(span) of \(heard.count) words heard in the reference's span)",
            "missing runs of 3+ reference words: \(runs.count) (\(runs.reduce(0, +)) words), \(atSeams) at a line seam, \(inside) inside a line",
            "seams with no gap between pieces \(joined), word doubled across one \(doubled)",
            "line seams on one track \(seams): stray period \(strayPeriods), wrong capital \(wrongCapitals), word doubled \(doubledAtSeams), reference words lost at a seam \(lostAtSeams) in \(lostRunsAtSeams) runs; join defects \(defects), \(String(format: "%.2f", Double(defects) / max(minutes, 1e-9))) per minute",
            "inside lines: stray period \(insideStray), wrong capital \(insideCapitals), over \(pairs.count) matched words",
        ]
    }

    func delays(_ soak: Soak) -> [String] {
        let lines = soak.lines.sorted { $0.id < $1.id }
        let delays = zip(lines, soak.storedAt).map { line, stored in
            stored - (line.words.last?.end ?? line.end)
        }
        let ends = zip(lines, soak.storedAt).filter { line, _ in
            line.text.last.map { ".?!".contains($0) } == true
        }.map { line, stored in stored - (line.words.last?.end ?? line.end) }
        func ms(_ values: [Double], _ share: Double) -> Int {
            Int(CallSoak.percentile(values, share) * 1000)
        }
        return [
            "last word said to line stored p50 \(ms(delays, 0.5)) ms p95 \(ms(delays, 0.95)) ms max \(Int((delays.max() ?? 0) * 1000)) ms over \(delays.count) lines; lines ending a sentence p50 \(ms(ends, 0.5)) ms p95 \(ms(ends, 0.95)) ms over \(ends.count)"
        ]
    }

    func cuts(_ soak: Soak) -> [String] {
        let cut = Dictionary(grouping: soak.lines, by: \.track).values.flatMap { lines in
            let lines = lines.sorted { $0.start < $1.start }
            return zip(lines, lines.dropFirst()).filter { abs($1.start - $0.end) < 0.05 }.map(\.0)
        }
        let lengths = cut.map { $0.end - $0.start }
        let all = soak.lines.map { $0.end - $0.start }
        let sentences = cut.filter { $0.text.last.map { ".?!".contains($0) } == true }.count
        func seconds(_ values: [Double], _ share: Double) -> String {
            String(format: "%.1f", CallSoak.percentile(values, share))
        }
        return [
            "lines cut inside a phrase \(cut.count), \(sentences) ending a sentence, length min \(String(format: "%.1f", lengths.min() ?? 0)) p50 \(seconds(lengths, 0.5)) max \(String(format: "%.1f", lengths.max() ?? 0)) s; all lines p50 \(seconds(all, 0.5)) p95 \(seconds(all, 0.95)) max \(String(format: "%.1f", all.max() ?? 0)) s"
        ]
    }

    // ADR 0017 D18
    @Test func theStandupBecomesItsTranscriptInOrder() async throws {
        try await withSoak { soak in
            let seconds = Double(soak.call.audio.count) / CallSoak.rate
            let buffers = Soak.buffers(seconds)
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: buffers)
            let quiet = CallSoak.expected(.quiet, track: .you, buffers: buffers)
            #expect(quiet.isEmpty, "the quiet You track made \(quiet.count) phrases")
            try await soak.start()
            await soak.play(until: seconds, pace: .realTime(CallSoak.speed))
            let stopped = await soak.stop()
            #expect(soak.state == .ready)
            #expect(soak.backlogs.allSatisfy { $0 < MeetingCoordinator.heldLimit })
            let files = MeetingCoordinatorTests.files(in: soak.rig.store.directory)
            #expect(files.allSatisfy { $0.hasPrefix("awaaz.sqlite") }, "no audio: \(files)")
            var report = checkPhrases(soak, "standup")
            report += costs(soak, stopped: stopped)
            report += try overlap(soak)
            report += delays(soak)
            report += cuts(soak)
            report.append("speed \(CallSoak.speed)x")
            CallSoak.report("standup", report)
            let peak = max(soak.minutes.map(\.footprint).max() ?? 0, CallSoak.footprint())
            #expect(peak - soak.footprintBefore < 150, "meeting memory over budget")
        }
    }

    // ADR 0001 D72
    @Test func dictationMidCallGoesFirstLosesNoPhraseAndStaysOut() async throws {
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
                #expect(after?.outcome == .heard, "the window a press took is heard again")
            }
            #expect(cancelled.count >= 1, "no press landed on a window in the engine")
            let lines = soak.lines
            #expect(lines.allSatisfy { $0.track == .call }, "dictation reached the transcript")
            #expect(!lines.contains { $0.text.lowercased().contains("another app") })
            let takes = try soak.rig.store.takes(limit: 10)
            #expect(takes.count == presses.count)
            #expect(takes.allSatisfy { $0.rawText == Self.dictated })
            var report = checkPhrases(soak, "dictation")
            report.append(
                "presses \(presses.count), landed on a window in the engine \(held), windows taken back \(cancelled.count), press to take start ms \(waits.map { Int($0) })"
            )
            CallSoak.report("dictation", report)
            #expect(waits.allSatisfy { $0 < 1000 }, "a take waited a second or more for a window")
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
            let youPhrases = soak.expected.filter { $0.track == .you }.count
            var report = [
                "you phrases \(youPhrases), you lines kept \(you.count), call lines \(lines.count - you.count)"
            ]
            report += costs(soak, stopped: stopped)
            CallSoak.report("speakers", report)
            #expect(
                Double(you.count) <= Double(max(youPhrases, 1)) * 0.1,
                "the call's echo reached the transcript as \(you.count) You lines")
            #expect(soak.backlogs.allSatisfy { $0 < MeetingCoordinator.heldLimit })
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
            var report = checkPhrases(soak, "hour")
            report += costs(soak, stopped: stopped, realTime: false)
            let engine = soak.hearing.runs.reduce(0) { $0 + $1.seconds }
            let busy = engine / max(seconds, 1)
            report.append(
                "at real time the engine would be busy \(String(format: "%.1f", 100 * busy)) % of the call"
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
            #expect(busy < 0.5, "at real time the engine would fall behind")
            let settled = soak.minutes.filter { $0.at >= 600 }.map(\.footprint)
            #expect(
                (settled.max() ?? 0) - (settled.min() ?? 0) < 50,
                "memory grows over the hour: \(settled.map { Int($0) })")
            let peak = soak.minutes.map(\.footprint).max() ?? 0
            #expect(peak - soak.footprintBefore < 150, "meeting memory over budget")
        }
    }

    // ADR 0017 D13
    @Test func stopMidPhraseHearsEveryPhrase() async throws {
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
            var report = checkPhrases(soak, "stop")
            report.append(
                "stopped at \(String(format: "%.1f", soak.seconds)) s with \(inEngine) window in the engine, drained in \(String(format: "%.2f", stopped)) s"
            )
            CallSoak.report("stop", report)
        }
    }

    // ADR 0017 D14
    @Test func quitMidPhraseKeepsTheLinesHeardAndHearsTheOpenPhrase() async throws {
        try await withSoak { soak in
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: Soak.buffers(105))
            try await soak.start()
            await soak.play(until: 75, pace: .realTime(CallSoak.speed * 4))
            try #require(await eventually { soak.settledDown })
            let before = soak.lines
            await soak.play(until: 90, pace: .realTime(CallSoak.speed * 4)) {
                soak.hearing.inEngine == 0
            }
            let open = soak.meetings.unheard
            let started = ContinuousClock.now
            await soak.meetings.drainAtQuit()?.value
            let drained = (ContinuousClock.now - started).seconds
            let left = soak.meetings.unheard
            soak.meetings.endAtQuit()
            let after = soak.lines
            #expect(soak.state == .interrupted)
            #expect(Array(after.prefix(before.count)).map(\.heard) == before.map(\.heard))
            #expect(drained < 2.5, "the quit drain took \(drained) s")
            soak.expected = CallSoak.expected(soak.call, track: .call, buffers: soak.sent)
            CallSoak.report(
                "quit",
                [
                    "quit at \(String(format: "%.1f", soak.seconds)) s: lines \(before.count) settled before, \(after.count) kept, \(String(format: "%.1f", open)) s not final at the quit, \(String(format: "%.1f", left)) s left unheard after a drain of \(String(format: "%.2f", drained)) s"
                ])
            let relaunched = MeetingCoordinator(
                takes: soak.rig.coordinator, settings: soak.rig.coordinator.settings)
            soak.rig.wait(for: Leftovers(relaunched))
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
            try #require(await eventually { soak.settledDown })
            soak.hearing.hold()
            await soak.play(until: 90, pace: .realTime(CallSoak.speed * 4))
            let written = soak.lines
            try #require(written.count >= 3)
            let meeting = try #require(soak.meeting)
            let reopened = try TakeStore(
                directory: soak.rig.store.directory, custody: soak.rig.custody)
            let relaunched = MeetingCoordinator(
                takes: soak.rig.coordinator, settings: soak.rig.coordinator.settings)
            soak.rig.wait(for: Leftovers(relaunched, reopened))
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
