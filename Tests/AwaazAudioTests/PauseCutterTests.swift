import AVFAudio
import Testing

@testable import AwaazAudio

struct Track {
    static let rate = PauseCutter.sampleRate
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

@Suite struct PauseCutterTests {
    private struct Cut {
        let at: Double
        let piece: PauseCutter.Piece

        var start: Double { Track.seconds(piece.start) }
        var seconds: Double { Double(piece.samples.count) / PauseCutter.sampleRate }
        var end: Double { start + seconds }
    }

    private static let bucket = 0.0201

    private func cut(
        _ track: Track, with cutter: inout PauseCutter, finishing: Bool = true
    ) -> [Cut] {
        var cuts = feed(track.buffers, to: &cutter)
        if finishing {
            cuts += cutter.finish().map { Cut(at: track.at, piece: $0) }
        }
        return cuts
    }

    private func feed(
        _ buffers: some Sequence<(at: Double, buffer: CapturedBuffer)>,
        to cutter: inout PauseCutter
    ) -> [Cut] {
        var cuts: [Cut] = []
        for (at, buffer) in buffers {
            let end = at + Double(buffer.buffer.frameLength) / Track.rate
            cuts += cutter.add(buffer).map { Cut(at: end, piece: $0) }
        }
        return cuts
    }

    private func cut(_ track: Track) -> [Cut] {
        var cutter = PauseCutter()
        return cut(track, with: &cutter)
    }

    // ADR 0003 D195
    @Test func aPauseAfterASecondOfSpeechEndsThePieceThere() throws {
        var track = Track()
        track.silence(1)
        track.tone(1.5)
        track.silence(2)
        let cuts = cut(track)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].at - 3.1) < Self.bucket, "out once the pause reaches 0.6 s")
        #expect(abs(cuts[0].start - 0.8) < Self.bucket, "0.2 s of silence before the voice")
        #expect(abs(cuts[0].end - 2.7) < Self.bucket, "0.2 s of silence after it")
    }

    @Test func aShorterPauseKeepsThePieceOpen() throws {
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

    @Test func underASecondOfSpeechAPauseDoesNotEndThePiece() throws {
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

        var cutter = PauseCutter()
        #expect(cut(track, with: &cutter, finishing: false).count == 0)
        #expect(cutter.finish().count == 1)
    }

    @Test func finishingKeepsVoiceInTheLastPartialBucket() throws {
        var track = Track()
        track.tone(1.015)

        let cuts = cut(track)
        let piece = try #require(cuts.first)
        #expect(piece.piece.samples.count == 16_240)
    }

    @Test func aSkipKeepsThePartialVoiceBeforeItsStart() throws {
        var track = Track()
        track.tone(1.02)
        var cutter = PauseCutter()
        _ = cut(track, with: &cutter, finishing: false)

        cutter.skip(from: Track.hostTime(1.015))

        let piece = try #require(cutter.finish().first)
        #expect(piece.samples.count == 16_240)
    }

    @Test func noPieceRunsPastTenSeconds() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(25)
        track.silence(1)
        let cuts = cut(track)
        #expect(cuts.count == 3)
        #expect(cuts.allSatisfy { $0.seconds <= 10 + 1e-9 })
        for (earlier, later) in zip(cuts, cuts.dropFirst()) {
            #expect(abs(later.start - earlier.end) < 1e-3, "speech with no pause loses nothing")
        }
        #expect(abs((cuts.last?.end ?? 0) - 25.7) < Self.bucket)
    }

    // ADR 0003 D198
    @Test func theTenSecondCutFallsOnTheLongestPause() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(4)
        track.silence(0.4)
        track.tone(3)
        track.silence(0.2)
        track.tone(5)
        track.silence(1)
        let cuts = cut(track)
        try #require(cuts.count == 2)
        #expect(abs(cuts[0].at - 10.3) < Self.bucket, "out at 10 s")
        #expect(abs(cuts[0].end - 4.7) < Self.bucket, "cut in the 0.4 s pause, not the 0.2 s one")
        #expect(abs(cuts[1].start - 4.7) < Self.bucket)
        #expect(abs(cuts[1].end - 13.3) < Self.bucket)
    }

    @Test func aLoneWordWaitsForTheCapAndComesOutTrimmed() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(0.4)
        track.silence(12)
        var cutter = PauseCutter()
        let cuts = cut(track, with: &cutter, finishing: false)
        try #require(cuts.count == 1)
        #expect(abs(cuts[0].at - 10.3) < Self.bucket)
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 1.1) < Self.bucket)
    }

    // ADR 0003 D206
    @Test func noPieceToComeStartsBeforeTheSettledTime() throws {
        var cutter = PauseCutter()
        #expect(cutter.settled == nil)
        var track = Track()
        track.silence(2)
        _ = feed(track.buffers, to: &cutter)
        let quiet = Track.seconds(try #require(cutter.settled))
        #expect(abs(quiet - 1.8) < Self.bucket, "silence settles all but its last 0.2 s")
        track.tone(3)
        track.silence(0.3)
        _ = feed(track.buffers.dropFirst(100), to: &cutter)
        let open = Track.seconds(try #require(cutter.settled))
        #expect(abs(open - 1.8) < Self.bucket, "an open stretch holds it at the stretch's start")
        let pieces = cutter.finish()
        try #require(pieces.count == 1)
        #expect(Track.seconds(pieces[0].start) >= open - 1e-6)
        let end = Track.seconds(pieces[0].start) + Double(pieces[0].samples.count) / Track.rate
        #expect(Track.seconds(try #require(cutter.settled)) >= end - 1e-3)
    }

    // ADR 0017 D10
    @Test func theLastSpeechIsWhereTheVoiceStopped() throws {
        var cutter = PauseCutter()
        var track = Track()
        track.silence(2, noise: 0.00018)
        track.tone(1, amplitude: 0.0025, noise: 0.00018)
        _ = feed(track.buffers, to: &cutter)
        #expect(cutter.lastSpeech == nil, "a murmur under the speech floor is no speech")
        track.tone(1.5)
        track.silence(3)
        _ = feed(track.buffers.dropFirst(150), to: &cutter)
        let spoke = Track.seconds(try #require(cutter.lastSpeech))
        #expect(abs(spoke - 4.5) < Self.bucket)
    }

    @Test func silenceAndSteadyRoomNoiseNeverMakeAPiece() {
        var track = Track()
        track.silence(5)
        track.silence(20, noise: 0.0056)
        track.silence(3)
        #expect(cut(track).isEmpty)
    }

    // ADR 0003 D199
    @Test(arguments: [(Float(0.0025), 0), (Float(0.01), 1)])
    func aMurmurUnderTheSpeechFloorIsNoPiece(amplitude: Float, pieces: Int) {
        var track = Track()
        track.silence(3, noise: 0.00018)
        track.tone(2, amplitude: amplitude, noise: 0.00018)
        track.silence(2, noise: 0.00018)
        #expect(cut(track).count == pieces)
    }

    @Test func aVoiceOverRoomNoiseIsCutAtItsPause() throws {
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
    @Test func aPieceCarriesItsVoicesLevel() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5, amplitude: 0.2)
        track.silence(1)
        let piece = try #require(cut(track).first?.piece)
        #expect(abs(piece.level.rms - 0.2 / Float(2).squareRoot()) < 0.005)
        #expect(abs(piece.level.peak - 0.2) < 0.005)
    }

    // ADR 0003 D197
    @Test func dictationMidCallNeverReachesAPiece() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1)
        track.tone(2, amplitude: 0.5)
        track.tone(2)
        track.silence(1)
        var cutter = PauseCutter()
        cutter.skip(from: Track.hostTime(1.5))
        cutter.keep(from: Track.hostTime(3.5))
        let cuts = cut(track, with: &cutter)
        try #require(cuts.count == 2)
        #expect(cuts.allSatisfy { $0.piece.level.peak < 0.1001 })
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 1.5) < Self.bucket, "closed where the dictation began")
        #expect(abs(cuts[1].start - 3.5) < Self.bucket)
        #expect(abs(cuts[1].end - 5.7) < Self.bucket)
    }

    @Test func aSkipThatReachesBackDropsWhatIsStillOpen() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5)
        track.tone(1, amplitude: 0.5)
        track.silence(2)
        var cutter = PauseCutter()
        #expect(feed(track.buffers.filter { $0.at < 2.5 }, to: &cutter).isEmpty)
        cutter.skip(from: Track.hostTime(2))
        cutter.keep(from: Track.hostTime(3))
        let cuts =
            feed(track.buffers.filter { $0.at >= 2.5 }, to: &cutter)
            + cutter.finish().map {
                Cut(at: track.at, piece: $0)
            }
        try #require(cuts.count == 1)
        #expect(cuts[0].piece.level.peak < 0.1001)
        #expect(abs(cuts[0].start - 0.3) < Self.bucket)
        #expect(abs(cuts[0].end - 2) < Self.bucket)
        #expect(abs(cuts[0].at - 2.52) < Self.bucket, "out with the next buffer")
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
        var cutter = PauseCutter()
        #expect(feed(track.buffers, to: &cutter).count == 0)

        cutter.skip(from: Track.hostTime(skip))

        let pieces = cutter.finish()
        try #require(pieces.count == 1)
        #expect(pieces[0].level.peak < 0.1001, "the dictated samples after the gap stay out")
        #expect(abs(Track.seconds(pieces[0].start) - 0.3) < Self.bucket)
        #expect(abs(Double(pieces[0].samples.count) / Track.rate - 1.7) < Self.bucket)
    }

    @Test func aClosedSkipInAGapSeparatesThePieces() throws {
        var track = Track()
        track.tone(1.5)
        let gapStart = track.at
        track.jump(0.08)
        track.tone(1.5)
        var cutter = PauseCutter()
        cutter.skip(from: Track.hostTime(gapStart + 0.02))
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
        var cutter = PauseCutter()
        cutter.skip(from: Track.hostTime(skip))
        cutter.keep(from: Track.hostTime(skip + 0.019))

        let cuts = cut(track, with: &cutter)
        try #require(cuts.count == 2)
        #expect(cuts.allSatisfy { $0.piece.level.peak < 0.1001 })
    }

    @Test func anUnstampedTailFollowsTheTrackIntoAnOpenSkip() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.5)
        track.silence(1)
        var cutter = PauseCutter()
        var cuts = feed(track.buffers, to: &cutter)
        cutter.skip(from: Track.hostTime(2.8))
        var tail = Track()
        tail.tone(0.3, amplitude: 0.5)
        for (_, buffer) in tail.buffers {
            let unstamped = CapturedBuffer(
                buffer: buffer.buffer, time: AVAudioTime(sampleTime: 0, atRate: Track.rate),
                level: buffer.level)
            cuts += cutter.add(unstamped).map { Cut(at: track.at, piece: $0) }
        }
        cuts += cutter.finish().map { Cut(at: track.at, piece: $0) }
        try #require(cuts.count == 1, "the resampler's last frames of a take stay out")
        #expect(cuts[0].piece.level.peak < 0.1001)
    }

    @Test func anUnstampedBeginningCannotBypassASkip() {
        var track = Track()
        track.tone(0.3, amplitude: 0.5)
        var cutter = PauseCutter()
        cutter.skip(from: Track.hostTime(0))
        var emitted = 0
        for (_, buffer) in track.buffers {
            let unstamped = CapturedBuffer(
                buffer: buffer.buffer, time: AVAudioTime(sampleTime: 0, atRate: Track.rate),
                level: buffer.level)
            emitted += cutter.add(unstamped).count
        }
        emitted += cutter.finish().count
        #expect(emitted == 0)
    }

    // ADR 0003 D196
    @Test func aGapInTheTrackEndsThePiece() throws {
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

    @Test func finishingGivesTheOpenPieceAndNothingForSilence() throws {
        var speaking = Track()
        speaking.silence(0.5)
        speaking.tone(0.8)
        #expect(cut(speaking).count == 1)
        var quiet = Track()
        quiet.silence(3)
        #expect(cut(quiet).isEmpty)
    }

    @Test func piecesKeepTheirSamples() throws {
        var track = Track()
        track.silence(0.5)
        track.tone(1.2)
        track.silence(1)
        let piece = try #require(cut(track).first?.piece)
        let expected = track.buffers.flatMap { _, captured in
            Array(
                UnsafeBufferPointer(
                    start: captured.buffer.floatChannelData?[0],
                    count: Int(captured.buffer.frameLength)))
        }
        let offset = Int((0.3 * PauseCutter.sampleRate).rounded())
        #expect(Array(expected[offset..<(offset + piece.samples.count)]) == piece.samples)
        #expect(piece.duration == .seconds(Double(piece.samples.count) / 16_000))
    }
}
