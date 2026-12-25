import AwaazSpeakers
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

actor TimedVoices: VoiceSorting {
    static let clock = ContinuousClock()
    private let pass: SpeakerPass
    private(set) var reached = 0.0
    private(set) var adding = false
    private(set) var work: [Duration] = []
    private(set) var finishing: Duration?

    init(models: URL) {
        pass = SpeakerPass(models: models)
    }

    func add(_ samples: [Float], at start: TimeInterval) async throws {
        adding = true
        defer { adding = false }
        let began = Self.clock.now
        try await pass.add(samples, at: start)
        work.append(Self.clock.now - began)
        reached = start + Double(samples.count) / CallRecording.sampleRate
    }

    func finish() async throws -> SpeakerSorting {
        let began = Self.clock.now
        let sorting = try await pass.finish()
        finishing = Self.clock.now - began
        return sorting
    }

    func voicesSoFar() async -> LiveVoices? { await pass.voicesSoFar() }
}

nonisolated enum Standup {
    // ADR 0016 D13
    static let models = ProcessInfo.processInfo.environment["AWAAZ_SPEAKER_MODELS"].map {
        URL(filePath: $0)
    }
}

// ADR 0016 D19
@MainActor
@Suite(
    .serialized,
    .enabled(
        if: Standup.models != nil && CallRecording.folder != nil,
        "set AWAAZ_SPEAKER_MODELS to the speaker models and AWAAZ_CALL_AUDIO to a call's audio"))
struct MeetingStandupTests {
    private static func most(
        _ turns: [CallRecording.Turn], from start: Double, to end: Double
    ) -> String? {
        var covered: [String: Double] = [:]
        for turn in turns where turn.start < end && turn.end > start {
            covered[turn.speaker, default: 0] += min(turn.end, end) - max(turn.start, start)
        }
        return covered.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    private static func bestAgreement(
        _ pairs: [(heard: String, reference: String, seconds: Double)]
    ) -> Double {
        let heard = Set(pairs.map(\.heard)).sorted()
        let reference = Set(pairs.map(\.reference)).sorted()
        var together: [String: [String: Double]] = [:]
        for pair in pairs {
            together[pair.heard, default: [:]][pair.reference, default: 0] += pair.seconds
        }
        func best(_ index: Int, _ taken: Set<String>) -> Double {
            guard index < heard.count else { return 0 }
            var top = best(index + 1, taken)
            for speaker in reference where !taken.contains(speaker) {
                top = max(
                    top,
                    (together[heard[index]]?[speaker] ?? 0)
                        + best(index + 1, taken.union([speaker])))
            }
            return top
        }
        let total = pairs.reduce(0) { $0 + $1.seconds }
        return total > 0 ? best(0, []) / total : 0
    }

    // ADR 0013 D457
    @Test func aRealCallsLinesTakeTheReferenceSpeakers() async throws {
        let folder = try #require(CallRecording.folder)
        let audio = try CallRecording.samples(in: folder)
        let seconds = Double(audio.count) / CallRecording.sampleRate
        let reference = try CallRecording.reference(beside: folder, until: seconds)
        let voices = TimedVoices(models: try #require(Standup.models))
        let recognizer = FakeRecognizer(takes: ["hello there"], hears: { _ in "said on the call" })
        try await MeetingCoordinatorTests().withCall(recognizer: recognizer, voices: { voices }) {
            call in
            call.them.play(audio)
            try await call.start()
            var played = 0.0
            var pressWait: Duration?
            while played < seconds {
                played = min(played + 60, seconds)
                call.play(through: played)
                if pressWait == nil, played >= 120 {
                    try #require(await eventually { await voices.adding })
                    let pressed = TimedVoices.clock.now
                    call.rig.key.press(at: 0)
                    try #require(await eventually { recognizer.sessionsStarted == 1 })
                    pressWait = TimedVoices.clock.now - pressed
                    call.rig.key.release(at: 1)
                    try #require(await eventually { call.rig.storedTakes() == 1 })
                }
                try #require(await eventually { await voices.reached >= played - 60 })
            }
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            let label = Dictionary(
                uniqueKeysWithValues: transcript.speakers.map { ($0.id, "Speaker \($0.label)") })
            let lines = transcript.lines.filter { $0.track == .call }
            let pairs = lines.compactMap { line -> (String, String, Double)? in
                guard let heard = line.speakerID.flatMap({ label[$0] }),
                    let said = Self.most(reference, from: line.start, to: line.end)
                else { return nil }
                return (heard, said, line.end - line.start)
            }
            let agreement = Self.bestAgreement(pairs)
            let files = MeetingCoordinatorTests.files(in: call.rig.store.directory)
            let stored = try FileManager.default.contentsOfDirectory(
                at: call.rig.store.directory, includingPropertiesForKeys: [.fileSizeKey]
            )
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            let feeds = await voices.work
            let finish = await voices.finishing
            let work = feeds.reduce(Duration.zero, +)
            print(
                """
                standup: \(String(format: "%.1f", seconds)) s, \(lines.count) call lines, \
                \(pairs.count) sorted, \(transcript.speakers.count) speakers against \
                \(Set(reference.map(\.speaker)).count), agreement \(String(format: "%.3f", agreement)), \
                feed \(work) over \(feeds.count) pieces (longest \(feeds.max() ?? .zero)), \
                finish \(finish ?? .zero), press waited \(pressWait ?? .zero), \
                store \(stored) bytes in \(files)
                """)
            #expect(transcript.meeting.state == .ready)
            #expect(transcript.speakers.count == Set(reference.map(\.speaker)).count)
            #expect(Double(pairs.count) >= 0.85 * Double(lines.count))
            #expect(agreement >= 0.95)
            #expect(files.allSatisfy { $0.hasPrefix("awaaz.sqlite") }, "no audio: \(files)")
            #expect(stored < 1_000_000, "a call's audio is \(audio.count * 4) bytes")
        }
    }
}
