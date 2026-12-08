import AVFAudio
import Testing

@testable import AwaazAudio

struct Track {
    static let rate = PhraseCutter.sampleRate
    static let origin: Double = 100

    private(set) var buffers: [(at: Double, buffer: CapturedBuffer)] = []
    private(set) var at: Double = 0
    private var sample = 0
    private var seed: UInt32 = 7

    static func hostTime(_ seconds: Double) -> UInt64 {
        AVAudioTime.hostTime(forSeconds: origin + seconds)
    }

    static func seconds(_ hostTime: UInt64) -> Double {
        AVAudioTime.seconds(forHostTime: hostTime) - origin
    }

    mutating func tone(
        _ seconds: Double, amplitude: Float = 0.1, frequency: Double = 220, noise: Float = 0
    ) {
        add(seconds) { track, index in
            amplitude * Float(sin(2 * Double.pi * frequency * Double(index) / Self.rate))
                + track.noise(noise)
        }
    }

    mutating func silence(_ seconds: Double, noise: Float = 0) {
        add(seconds) { track, _ in track.noise(noise) }
    }

    mutating func jump(_ seconds: Double) {
        at += seconds
    }

    private mutating func noise(_ amplitude: Float) -> Float {
        guard amplitude > 0 else { return 0 }
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return amplitude * (Float(seed) / Float(UInt32.max) * 2 - 1) * Float(3).squareRoot()
    }

    private mutating func add(_ seconds: Double, _ value: (inout Track, Int) -> Float) {
        let frames = Int((seconds * Self.rate).rounded())
        var written = 0
        while written < frames {
            let count = min(320, frames - written)
            guard
                let pcm = AVAudioPCMBuffer(
                    pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(count)),
                let data = pcm.floatChannelData?[0]
            else { return }
            pcm.frameLength = AVAudioFrameCount(count)
            for frame in 0..<count {
                let index = sample + frame
                data[frame] = value(&self, index)
            }
            let time = AVAudioTime(hostTime: Self.hostTime(at))
            buffers.append(
                (at, CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))))
            sample += count
            written += count
            at += Double(count) / Self.rate
        }
    }
}

struct Phrases {
    struct Phrase {
        let at: Double
        let startTime: UInt64
        let endTime: UInt64
        let samples: [Float]
        let level: Float

        var start: Double { Track.seconds(startTime) }
        var end: Double { Track.seconds(endTime) }
        var seconds: Double { Double(samples.count) / PhraseCutter.sampleRate }
        var peak: Float { samples.reduce(0) { max($0, $1.magnitude) } }
    }

    private var audio: [(start: Double, samples: [Float])] = []
    private var open: UInt64?
    private(set) var made: [Phrase] = []
    private(set) var opened = 0
    private(set) var passed: [Float] = []

    mutating func take(_ events: [PhraseCutter.Event], at: Double) {
        for event in events {
            switch event {
            case .audio(let start, let samples):
                audio.append((AVAudioTime.seconds(forHostTime: start), samples))
                passed += samples
            case .opened(let start):
                open = start
                opened += 1
            case .ended(let end, let level):
                guard let start = open else {
                    Issue.record("a phrase ended that never opened")
                    continue
                }
                open = nil
                made.append(
                    Phrase(
                        at: at, startTime: start, endTime: end,
                        samples: samples(from: start, to: end), level: level))
            case .cut(let start):
                let from = AVAudioTime.seconds(forHostTime: start)
                audio = audio.map { chunk in
                    (
                        chunk.start,
                        Array(chunk.samples.prefix(Self.count(from: chunk.start, to: from)))
                    )
                }
            }
        }
    }

    private func samples(from start: UInt64, to end: UInt64) -> [Float] {
        let from = AVAudioTime.seconds(forHostTime: start)
        let to = AVAudioTime.seconds(forHostTime: end)
        return audio.flatMap { chunk in
            chunk.samples[
                min(
                    Self.count(from: chunk.start, to: from), chunk.samples.count)..<min(
                        Self.count(from: chunk.start, to: to), chunk.samples.count)]
        }
    }

    private static func count(from start: Double, to time: Double) -> Int {
        max(Int(((time - start) * PhraseCutter.sampleRate - 1e-3).rounded(.up)), 0)
    }
}

@Suite struct PhraseCutterTests {
    private static let bucket = 0.0201

    private func cut(
        _ track: Track, with cutter: inout PhraseCutter, finishing: Bool = true
    )
        -> [Phrases.Phrase]
    {
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        if finishing {
            phrases.take(cutter.finish(), at: track.at)
        }
        return phrases.made
    }

    private func feed(
        _ buffers: some Sequence<(at: Double, buffer: CapturedBuffer)>,
        to cutter: inout PhraseCutter, into phrases: inout Phrases
    ) {
        for (at, buffer) in buffers {
            let end = at + Double(buffer.buffer.frameLength) / Track.rate
            phrases.take(cutter.add(buffer), at: end)
        }
    }

    private func cut(_ track: Track) -> [Phrases.Phrase] {
        var cutter = PhraseCutter()
        return cut(track, with: &cutter)
    }

    // ADR 0003 D195
    @Test func aPauseAfterASecondOfSpeechEndsThePhraseThere() throws {
        var track = Track()
        track.silence(1)
        track.tone(1.5)
        track.silence(2)
        let cuts = cut(track)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].at - 3.1) < Self.bucket, "ended once the pause reaches 0.6 s")
        #expect(abs(cuts[0].start - 0.8) < Self.bucket, "0.2 s of silence before the voice")
        #expect(abs(cuts[0].end - 2.7) < Self.bucket, "0.2 s of silence after it")
    }

    @Test func aShorterPauseKeepsThePhraseOpen() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5)
        track.silence(0.5)
        track.tone(1)
        track.silence(1)
        let cuts = cut(track)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 3.7) < Self.bucket)
    }

    @Test func underASecondOfSpeechAPauseDoesNotEndThePhrase() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(0.5)
        track.silence(1)
        track.tone(0.7)
        track.silence(1)
        let cuts = cut(track)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 2.9) < Self.bucket, "both words, the pause between them kept")
    }

    @Test func silenceBetweenShortWordsDoesNotCountTowardSpeech() {
        var track = Track()
        track.tone(0.2)
        track.silence(0.5)
        track.tone(0.3)
        track.silence(0.7)

        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        #expect(phrases.made.isEmpty, "0.5 s of voice waits for 1.2 s of quiet")
        phrases.take(cutter.finish(), at: track.at)
        #expect(phrases.made.count == 1)
    }

    @Test func finishingKeepsVoiceInTheLastPartialBucket() throws {
        var track = Track()
        track.tone(1.015)

        let phrase = try #require(cut(track).first)
        #expect(phrase.samples.count == 16_240)
    }

    @Test func aSkipKeepsThePartialVoiceBeforeItsStart() throws {
        var track = Track()
        track.tone(1.02)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)

        phrases.take(cutter.skip(from: Track.hostTime(1.015)), at: track.at)
        phrases.take(cutter.finish(), at: track.at)

        let phrase = try #require(phrases.made.first)
        #expect(phrases.made.count == 1)
        #expect(phrase.samples.count == 16_240)
    }

    // ADR 0003 D193
    @Test func aLongStretchOfSpeechStaysOnePhraseAndLosesNothing() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(25)
        track.silence(1)
        let cuts = cut(track)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 25.7) < Self.bucket)
        #expect(abs(cuts[0].seconds - 25.4) < Self.bucket)
    }

    // ADR 0003 D210
    @Test func aLoneWordEndsAfterTheQuietAndComesOutTrimmed() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(0.4)
        track.silence(12)
        var cutter = PhraseCutter()
        let cuts = cut(track, with: &cutter, finishing: false)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].at - 2.1) < Self.bucket, "ended after 1.2 s of quiet")
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 1.1) < Self.bucket)
    }

    // ADR 0003 D206
    @Test func noPhraseOpensBeforeTheSettledTime() throws {
        var cutter = PhraseCutter()
        #expect(cutter.settled == nil)
        var track = Track()
        track.silence(2)
        track.tone(3)
        track.silence(0.7)
        track.tone(0.3)
        track.silence(1.5)
        track.tone(2)
        track.silence(2)
        var settled = -Double.infinity
        var opened = 0
        for (_, buffer) in track.buffers {
            for case .opened(let start) in cutter.add(buffer) {
                opened += 1
                #expect(Track.seconds(start) >= settled - 1e-6)
            }
            let now = Track.seconds(try #require(cutter.settled))
            #expect(now >= settled - 1e-6)
            settled = now
        }
        #expect(opened == 3)
        #expect(abs(settled - (track.at - 0.2)) < Self.bucket, "silence settles all but 0.2 s")
    }

    // ADR 0017 D10
    @Test func theLastSpeechIsWhereTheVoiceStopped() throws {
        var cutter = PhraseCutter()
        var phrases = Phrases()
        var track = Track()
        track.silence(2, noise: 0.00018)
        track.tone(1, amplitude: 0.0025, noise: 0.00018)
        feed(track.buffers, to: &cutter, into: &phrases)
        #expect(cutter.lastSpeech == nil, "a murmur under the speech floor is no speech")
        track.tone(1.5)
        track.silence(3)
        feed(track.buffers.dropFirst(150), to: &cutter, into: &phrases)
        let spoke = Track.seconds(try #require(cutter.lastSpeech))
        #expect(abs(spoke - 4.5) < Self.bucket)
    }

    @Test func silenceAndSteadyRoomNoiseNeverMakeAPhrase() {
        var track = Track()
        track.silence(5)
        track.silence(20, noise: 0.0056)
        track.silence(3)
        #expect(cut(track).isEmpty)
    }

    // ADR 0003 D199
    @Test(arguments: [(Float(0.0025), 0), (Float(0.01), 1)])
    func aMurmurUnderTheSpeechFloorIsNoPhrase(amplitude: Float, phrases: Int) {
        var track = Track()
        track.silence(3, noise: 0.00018)
        track.tone(2, amplitude: amplitude, noise: 0.00018)
        track.silence(2, noise: 0.00018)
        #expect(cut(track).count == phrases)
    }

    @Test func aVoiceOverRoomNoiseEndsAtItsPause() throws {
        var track = Track()
        track.silence(2, noise: 0.0056)
        track.tone(1.5, amplitude: 0.05, noise: 0.0056)
        track.silence(2, noise: 0.0056)
        let cuts = cut(track)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].start - 1.8) < Self.bucket)
        #expect(abs(cuts[0].end - 3.7) < Self.bucket)
    }

    // ADR 0003 D194
    @Test func aPhraseCarriesItsVoicesLevel() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5, amplitude: 0.2)
        track.silence(1)
        let phrase = try #require(cut(track).first)
        #expect(abs(phrase.level - 0.2 / Float(2).squareRoot()) < 0.005)
        #expect(abs(phrase.peak - 0.2) < 0.005)
    }

    // ADR 0003 D197
    @Test func dictationMidCallNeverReachesAPhrase() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1)
        track.tone(2, amplitude: 0.5)
        track.tone(2)
        track.silence(1)
        var cutter = PhraseCutter()
        #expect(cutter.skip(from: Track.hostTime(1.5)).isEmpty)
        cutter.keep(from: Track.hostTime(3.5))
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        phrases.take(cutter.finish(), at: track.at)
        let cuts = phrases.made
        try #require(cuts.count == 2)
        #expect(phrases.passed.allSatisfy { $0.magnitude < 0.1001 }, "no dictated sample passed on")
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 1.5) < Self.bucket, "ended where the dictation began")
        #expect(abs(cuts[1].start - 3.5) < Self.bucket)
        #expect(abs(cuts[1].end - 5.7) < Self.bucket)
    }

    // ADR 0003 D211
    @Test func aSkipAheadOfTheAudioEndsThePhraseOnlyWhenTheAudioGetsThere() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(3)
        track.tone(2, amplitude: 0.5)
        track.tone(2)
        track.silence(1)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers.filter { $0.at < 2.5 }, to: &cutter, into: &phrases)
        phrases.take(cutter.skip(from: Track.hostTime(3.5)), at: 2.5)
        cutter.keep(from: Track.hostTime(5.5))
        feed(track.buffers.filter { $0.at >= 2.5 }, to: &cutter, into: &phrases)
        phrases.take(cutter.finish(), at: track.at)
        let cuts = phrases.made
        #expect(phrases.opened == 2, "the speech before the press stays one phrase")
        try #require(cuts.count == 2)
        #expect(phrases.passed.allSatisfy { $0.magnitude < 0.1001 }, "no dictated sample passed on")
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 3.5) < Self.bucket, "ended where the dictation began")
        #expect(abs(cuts[1].start - 5.5) < Self.bucket)
        #expect(abs(cuts[1].end - 7.7) < Self.bucket)
    }

    @Test func aSkipThatReachesBackEndsThePhraseAndCutsWhatWasPassedOn() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5)
        track.tone(1, amplitude: 0.5)
        track.silence(2)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers.filter { $0.at < 2.5 }, to: &cutter, into: &phrases)
        #expect(phrases.made.isEmpty)
        let skipped = cutter.skip(from: Track.hostTime(2))
        #expect(skipped.last == .cut(Track.hostTime(2)))
        phrases.take(skipped, at: 2.5)
        cutter.keep(from: Track.hostTime(3))
        feed(track.buffers.filter { $0.at >= 2.5 }, to: &cutter, into: &phrases)
        phrases.take(cutter.finish(), at: track.at)
        let cuts = phrases.made
        try #require(cuts.count == 1)
        #expect(cuts[0].peak < 0.1001)
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 2) < Self.bucket)
        #expect(abs(cuts[0].at - 2.5) < Self.bucket, "ended by the skip itself")
    }

    @Test(arguments: [1, 3])
    func aLateSkipUsesTheBufferTimeAfterShortGaps(gaps: Int) throws {
        var track = Track()
        track.silence(0.5)
        for _ in 0..<gaps {
            track.tone(1.5 / Double(gaps))
            track.jump(0.08)
        }
        let skip = track.at
        track.tone(0.3, amplitude: 0.5)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        #expect(phrases.made.isEmpty)

        phrases.take(cutter.skip(from: Track.hostTime(skip)), at: track.at)
        phrases.take(cutter.finish(), at: track.at)

        let cuts = phrases.made
        try #require(cuts.count == 1)
        #expect(cuts[0].peak < 0.1001, "the dictated samples after the gap stay out")
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].seconds - 1.7) < Self.bucket)
    }

    @Test func aClosedSkipInAGapSeparatesThePhrases() throws {
        var track = Track()
        track.tone(1.5)
        let gapStart = track.at
        track.jump(0.08)
        track.tone(1.5)
        var cutter = PhraseCutter()
        _ = cutter.skip(from: Track.hostTime(gapStart + 0.02))
        cutter.keep(from: Track.hostTime(gapStart + 0.06))

        let cuts = cut(track, with: &cutter)
        try #require(cuts.count == 2)
        #expect(abs(cuts[0].end - 1.5) < Self.bucket)
        #expect(abs(cuts[1].start - 1.58) < Self.bucket)
    }

    @Test func anOverlappingBufferCannotReplayAClosedSkip() throws {
        var track = Track()
        track.tone(1.5)
        let skip = track.at
        track.silence(0.02)
        track.jump(-0.02)
        track.tone(0.02, amplitude: 0.5)
        track.tone(1.5)
        var cutter = PhraseCutter()
        _ = cutter.skip(from: Track.hostTime(skip))
        cutter.keep(from: Track.hostTime(skip + 0.019))

        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        phrases.take(cutter.finish(), at: track.at)
        try #require(phrases.made.count == 2)
        #expect(phrases.passed.allSatisfy { $0.magnitude < 0.1001 })
    }

    @Test func anUnstampedTailFollowsTheTrackIntoAnOpenSkip() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5)
        track.silence(1)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        phrases.take(cutter.skip(from: Track.hostTime(2.8)), at: track.at)
        var tail = Track()
        tail.tone(0.3, amplitude: 0.5)
        for (_, buffer) in tail.buffers {
            let unstamped = CapturedBuffer(
                buffer: buffer.buffer, time: AVAudioTime(sampleTime: 0, atRate: Track.rate),
                level: buffer.level)
            phrases.take(cutter.add(unstamped), at: track.at)
        }
        phrases.take(cutter.finish(), at: track.at)
        try #require(phrases.made.count == 1, "the resampler's last frames of a take stay out")
        #expect(phrases.passed.allSatisfy { $0.magnitude < 0.1001 })
    }

    @Test func anUnstampedBeginningCannotBypassASkip() {
        var track = Track()
        track.tone(0.3, amplitude: 0.5)
        var cutter = PhraseCutter()
        var events = cutter.skip(from: Track.hostTime(0))
        for (_, buffer) in track.buffers {
            let unstamped = CapturedBuffer(
                buffer: buffer.buffer, time: AVAudioTime(sampleTime: 0, atRate: Track.rate),
                level: buffer.level)
            events += cutter.add(unstamped)
        }
        events += cutter.finish()
        #expect(events.isEmpty)
    }

    // ADR 0003 D196
    @Test func aGapInTheTrackEndsThePhrase() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(0.5)
        track.jump(1)
        track.tone(1.5)
        track.silence(1)
        let cuts = cut(track)
        try #require(cuts.count == 2)
        #expect(abs(cuts[0].end - 1) < Self.bucket)
        #expect(abs(cuts[1].start - 2) < Self.bucket)
        #expect(abs(cuts[1].end - 3.7) < Self.bucket)
    }

    @Test func finishingEndsTheOpenPhraseAndNothingForSilence() throws {
        var speaking = Track()
        speaking.silence(0.5)
        speaking.tone(0.8)
        #expect(cut(speaking).count == 1)
        var quiet = Track()
        quiet.silence(3)
        #expect(cut(quiet).isEmpty)
    }

    @Test func everySampleIsPassedOnOnceInOrderAndAPhraseKeepsItsOwn() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.2)
        track.silence(1)
        var cutter = PhraseCutter()
        var phrases = Phrases()
        feed(track.buffers, to: &cutter, into: &phrases)
        phrases.take(cutter.finish(), at: track.at)
        let expected = track.buffers.flatMap { _, captured in
            Array(
                UnsafeBufferPointer(
                    start: captured.buffer.floatChannelData?[0],
                    count: Int(captured.buffer.frameLength)))
        }
        #expect(phrases.passed == expected)
        let phrase = try #require(phrases.made.first)
        let offset = Int((0.3 * PhraseCutter.sampleRate).rounded())
        #expect(Array(expected[offset..<(offset + phrase.samples.count)]) == phrase.samples)
    }
}
