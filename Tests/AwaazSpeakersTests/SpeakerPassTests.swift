import Foundation
import Testing

@testable import AwaazSpeakers

actor HeldPass {
    private let pass: SpeakerPass

    init(models: URL) {
        pass = SpeakerPass(models: models)
    }

    var mostHeldSeconds: TimeInterval { pass.mostHeldSeconds }

    func add(_ samples: [Float], at start: TimeInterval) async throws {
        try await pass.add(samples, at: start)
    }

    func finish() async throws -> SpeakerSorting {
        try await pass.finish()
    }
}

// ADR 0016 D13
@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil, "set AWAAZ_SPEAKER_MODELS to the speaker models' folder"))
struct SpeakerPassTests {
    static let rate = WindowFeed.sampleRate
    static let pieces = [1.3, 7.9, 4.2, 10.0, 2.6, 5.5, 9.1, 0.4, 6.0, 3.3]

    private func folder() throws -> URL {
        try #require(Fixture.models)
    }

    private func wholeTrack(_ track: [Float]) async throws -> SpeakerSorting {
        let models = try await SpeakerModels.load(from: folder())
        let audio = FeedAudio(start: 0, samples: track)
        let step = OfflineDiarizerConfig.default.samplesPerStep
        var windows: [WindowAnalysis] = []
        for first in stride(from: 0, to: track.count, by: 10 * step) {
            let batch = stride(from: first, to: min(first + 10 * step, track.count), by: step)
            windows += try await SpeakerPass.analyze(audio, windows: Array(batch), models: models)
        }
        let result = try OfflineDiarizerManager.cluster(
            windows, psi: models.pldaPsi, config: .default)
        return SpeakerSorting(result, until: Double(track.count) / Double(Self.rate))
    }

    private func feed(_ pass: SpeakerPass, _ audio: ArraySlice<Float>, at start: Int) async throws {
        var index = audio.startIndex
        var turn = 0
        while index < audio.endIndex {
            let end = min(
                audio.endIndex,
                index + Int(Self.pieces[turn % Self.pieces.count] * Double(Self.rate)))
            let at = start + index - audio.startIndex
            try await pass.add(Array(audio[index..<end]), at: Double(at) / Double(Self.rate))
            index = end
            turn += 1
        }
    }

    private func der(_ reference: SpeakerSorting, _ heard: SpeakerSorting) -> Double {
        Scoring.der(reference: Scoring.turns(reference), hypothesis: Scoring.turns(heard))
    }

    @Test func unevenPiecesSortAsTheWholeTrackDoes() async throws {
        let audio = try Fixture.synth()
        let pass = SpeakerPass(models: try folder())
        try await feed(pass, audio[...], at: 0)
        #expect(pass.holdsModels)
        #expect(pass.windows == 12)
        let sorting = try await pass.finish()
        let whole = try await wholeTrack(audio)
        print("speakers: DER \(der(whole, sorting)) against the whole track")
        #expect(der(whole, sorting) < 0.005)
        #expect(sorting.speakers == whole.speakers)
        #expect(sorting.centroids.allSatisfy { $0.count == 256 })
        #expect(pass.mostHeldSeconds <= 20)
        #expect(pass.skippedWindows == 0)
        #expect(!pass.holdsModels)
        #expect(pass.windows == 0)
    }

    // ADR 0016 D22
    @Test func theVoicesHeardSoFarAreToldBeforeTheCallEnds() async throws {
        let audio = try Fixture.synth()
        let pass = SpeakerPass(models: try folder())
        try await feed(pass, audio[...], at: 0)
        let live = try #require(await pass.voicesSoFar())
        #expect(live.windows == pass.windows)
        #expect(live.voices.count >= 2)
        let turns = try Fixture.synthTurns()
        let told = turns.map { live.voice(from: $0.start, to: $0.end) }
        let sorting = try await pass.finish()
        let sorted = turns.map { sorting.speaker(from: $0.start, to: $0.end) }
        print(
            "speakers: \(live.voices.count) voices so far, turns told \(told), sorted at the end \(sorted)"
        )
        #expect(told.allSatisfy { $0 != nil }, "every turn of the script has a voice so far")
        #expect(await pass.voicesSoFar() == nil, "a finished pass tells no voices")
    }

    // ADR 0016 D25
    @Test func theScriptsLinesHoldTwoSpeakersOrMoreBeforeTheCallEnds() async throws {
        let audio = try Fixture.synth()
        let turns = try Fixture.synthTurns().sorted { $0.start < $1.start }
        let pass = SpeakerPass(models: try folder())
        var speakers = LiveSpeakers()
        var shown = [LiveSpeakers.Label?](repeating: nil, count: turns.count)
        var fed = 0.0
        func look() async throws {
            let live = try #require(await pass.voicesSoFar())
            for index in turns.indices {
                let turn = turns[index]
                let label = speakers.label(
                    from: turn.start, to: turn.end, shown: shown[index], by: live)
                if let held = shown[index], held.holds {
                    #expect(label == held, "a held label never changes")
                }
                shown[index] = label
            }
        }
        for turn in turns {
            let first = max(Int(turn.start * Double(Self.rate)), Int(fed * Double(Self.rate)))
            let last = min(Int(turn.end * Double(Self.rate)), audio.count)
            guard first < last else { continue }
            try await pass.add(Array(audio[first..<last]), at: Double(first) / Double(Self.rate))
            fed = Double(last) / Double(Self.rate)
            try await look()
        }
        try await pass.add([], at: fed + 12)
        try await look()
        print("speakers: lines held as \(shown.map { $0?.speaker })")
        #expect(shown.allSatisfy { $0?.holds == true }, "every window over every line has run")
        #expect(Set(shown.compactMap { $0?.speaker }).count >= 2, "two voices or more show")
        _ = try await pass.finish()
    }

    private func scriptScore() async throws -> (voices: Int, der: Double) {
        let pass = SpeakerPass(models: try folder())
        try await feed(pass, try Fixture.synth()[...], at: 0)
        let sorting = try await pass.finish()
        let script = Scoring.der(
            reference: try Fixture.synthTurns(), hypothesis: Scoring.turns(sorting))
        print("speakers: \(sorting.speakers) voices, DER \(script) against the script")
        return (sorting.speakers, script)
    }

    // ADR 0016 D20
    @Test(
        .enabled(
            if: Fixture.hasNeuralEngine,
            "its thresholds hold for Neural Engine output, and this Mac has no Neural Engine"))
    func theFourVoicesOfTheScriptAreHeard() async throws {
        let score = try await scriptScore()
        #expect(score.voices == 4)
        #expect(score.der < 0.1)
    }

    // ADR 0016 D20
    @Test(
        .enabled(
            if: !Fixture.hasNeuralEngine,
            "this Mac has a Neural Engine, so theFourVoicesOfTheScriptAreHeard holds the full score"
        ))
    func withoutANeuralEngineTheScriptKeepsMostOfItsVoices() async throws {
        let score = try await scriptScore()
        #expect((3...4).contains(score.voices))
        #expect(score.der < 0.3)
    }

    // ADR 0016 D6
    @Test func aLongSilenceSkipsWindowsAndChangesNothing() async throws {
        let audio = try Fixture.synth()
        let cut = 10 * Self.rate
        let gap = 40 * Self.rate
        let pass = SpeakerPass(models: try folder())
        try await feed(pass, audio[..<cut], at: 0)
        try await feed(pass, audio[cut...], at: cut + gap)
        let sorting = try await pass.finish()
        let track = Array(audio[..<cut]) + Array(repeating: 0, count: gap) + Array(audio[cut...])
        let whole = try await wholeTrack(track)
        print("speakers: DER \(der(whole, sorting)) against the whole track with a 40 s gap")
        #expect(pass.skippedWindows == 8)
        #expect(der(whole, sorting) < 0.005)
        #expect(sorting.speakers == whole.speakers)
        #expect(pass.mostHeldSeconds <= 20)
    }

    // ADR 0016 D6
    @Test func silenceHearsNoOne() async throws {
        let config = OfflineDiarizerConfig.default
        let models = try await SpeakerModels.load(from: folder())
        let silence = FeedAudio(
            start: 0, samples: Array(repeating: 0, count: 3 * config.samplesPerWindow))
        let analyzed = try await SpeakerPass.analyze(
            silence, windows: [0, config.samplesPerStep, 2 * config.samplesPerWindow],
            models: models)
        #expect(analyzed.count == 3)
        #expect(analyzed.allSatisfy { $0.mask.allSatisfy { $0 == 0 } })
        #expect(analyzed.allSatisfy { $0.voices.isEmpty })
    }

    // ADR 0016 D5
    @Test func aPrecancelledPieceCanBeSentAgain() async throws {
        let audio = try Fixture.synth()
        let cuts = [0, 9 * Self.rate, 21 * Self.rate, audio.count]
        let pieces = zip(cuts, cuts.dropFirst()).map {
            (samples: Array(audio[$0..<$1]), start: Double($0) / Double(Self.rate))
        }
        let unbroken = SpeakerPass(models: try folder())
        for piece in pieces {
            try await unbroken.add(piece.samples, at: piece.start)
        }
        let expected = try await unbroken.finish()
        let held = HeldPass(models: try folder())
        try await held.add(pieces[0].samples, at: pieces[0].start)
        let stopped = pieces[1]
        let stopping = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await held.add(stopped.samples, at: stopped.start)
        }
        await #expect(throws: CancellationError.self) { try await stopping.value }
        for piece in pieces.dropFirst() {
            try await held.add(piece.samples, at: piece.start)
        }
        #expect(try await held.finish() == expected)
    }
}
