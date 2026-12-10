import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D5
struct Drive {
    struct Stop: Error {}

    var feed: WindowFeed
    var run: [Int] = []
    var read: [Int: [Float]] = [:]
    var runsLeft = Int.max

    init(window: Int, step: Int) {
        feed = WindowFeed(window: window, step: step)
    }

    mutating func add(_ samples: [Float], at start: Int) throws {
        for slice in feed.slices(of: samples, at: start) {
            try settle(final: false, silentUntil: start, silenceGoesOn: samples.isEmpty)
            feed.append(slice)
        }
        try settle(final: false, silentUntil: start, silenceGoesOn: samples.isEmpty)
    }

    mutating func settle(final: Bool, silentUntil end: Int = 0, silenceGoesOn: Bool = false) throws
    {
        let ready = feed.ready(final: final, silentUntil: end, silenceGoesOn: silenceGoesOn)
        if !ready.run.isEmpty {
            guard runsLeft > 0 else { throw Stop() }
            runsLeft -= 1
            for offset in ready.run {
                var window = [Float](repeating: 0, count: feed.window)
                try window.withUnsafeMutableBufferPointer { destination in
                    let base = try #require(destination.baseAddress)
                    try feed.audio.copySamples(into: base, offset: offset, count: feed.window)
                }
                read[offset] = window
            }
            run += ready.run
        }
        feed.advance(past: ready)
    }

    static func windows(of track: [Float], window: Int, step: Int) -> [Int: [Float]] {
        var windows: [Int: [Float]] = [:]
        for offset in stride(from: 0, to: track.count, by: step) {
            let kept = track[offset..<min(offset + window, track.count)]
            windows[offset] = Array(kept) + Array(repeating: 0, count: window - kept.count)
        }
        return windows
    }
}

@Suite struct WindowFeedTests {
    private static let pieces = [3, 7, 1, 10, 4, 4, 9, 2, 6, 5, 8, 1, 1, 10, 3]

    private func ramp(_ count: Int, from start: Int = 0) -> [Float] {
        (start..<(start + count)).map { Float($0 + 1) }
    }

    @Test func timeRoundsToTheNearestSample() {
        #expect(WindowFeed.sample(at: 0) == 0)
        #expect(WindowFeed.sample(at: 1) == 16_000)
        #expect(WindowFeed.sample(at: 0.000_03) == 0)
        #expect(WindowFeed.sample(at: 0.000_04) == 1)
        #expect(WindowFeed.sample(at: 2.5) == 40_000)
    }

    @Test func aGapBeforeAPieceIsSilenceInWindowSizedSlices() {
        let feed = WindowFeed(window: 10, step: 2)
        #expect(
            feed.slices(of: [1, 2, 3], at: 25) == [
                .gap(10), .gap(10), .gap(5), .audio([1, 2, 3]),
            ])
    }

    @Test func aLongPieceIsCutIntoWindowSizedSlices() {
        let feed = WindowFeed(window: 10, step: 2)
        let samples = ramp(25)
        #expect(
            feed.slices(of: samples, at: 0) == [
                .audio(samples[0..<10]), .audio(samples[10..<20]), .audio(samples[20..<25]),
            ])
    }

    @Test func aPieceThatOverlapsWhatCameKeepsOnlyItsNewEnd() {
        var feed = WindowFeed(window: 10, step: 2)
        feed.append(.audio(ramp(8)[...]))
        #expect(feed.slices(of: [9, 9, 9, 7, 8, 9], at: 5) == [.audio([7, 8, 9])])
        #expect(feed.slices(of: [1, 2], at: 3) == [])
        #expect(feed.slices(of: [], at: 8) == [])
    }

    @Test func aPieceThatStartsBeforeTheCallKeepsOnlyItsPartAfter() {
        let feed = WindowFeed(window: 10, step: 2)
        let samples = ramp(5)
        #expect(WindowFeed.sample(at: -0.000_125) == -2)
        #expect(feed.slices(of: samples, at: -2) == [.audio(samples[2...])])
        #expect(feed.slices(of: samples, at: -5) == [])
    }

    @Test(arguments: [(10, 2), (10, 10), (7, 3)])
    func windowsReadWhatTheWholeTrackWouldGive(window: Int, step: Int) throws {
        var drive = Drive(window: window, step: step)
        var track: [Float] = []
        for (index, size) in Self.pieces.enumerated() {
            let start = index == 6 ? track.count + window - 1 : track.count
            track += Array(repeating: 0, count: start - track.count) + ramp(size, from: start)
            try drive.add(ramp(size, from: start), at: start)
        }
        try drive.settle(final: true)
        let whole = Drive.windows(of: track, window: window, step: step)
        #expect(drive.run == Array(stride(from: 0, to: track.count, by: step)))
        #expect(drive.read == whole)
        #expect(drive.feed.received == track.count)
        #expect(drive.feed.skipped == 0)
    }

    @Test func piecesOutOfLineAreTrimmedNotRepeated() throws {
        var drive = Drive(window: 10, step: 2)
        let track = ramp(40)
        try drive.add(Array(track[0..<12]), at: 0)
        try drive.add(Array(track[8..<20]), at: 8)
        try drive.add(Array(track[15..<18]), at: 15)
        try drive.add(Array(track[20..<40]), at: 20)
        try drive.settle(final: true)
        #expect(drive.read == Drive.windows(of: track, window: 10, step: 2))
    }

    @Test func aPieceRetriedAfterAStopLandsOnce() throws {
        let track = ramp(60)
        var whole = Drive(window: 10, step: 2)
        var stopped = Drive(window: 10, step: 2)
        for (start, end) in [(0, 9), (9, 31), (31, 60)] {
            try whole.add(Array(track[start..<end]), at: start)
        }
        try whole.settle(final: true)
        try stopped.add(Array(track[0..<9]), at: 0)
        stopped.runsLeft = 0
        #expect(throws: Drive.Stop.self) { try stopped.add(Array(track[9..<31]), at: 9) }
        #expect(stopped.feed.received == 19)
        stopped.runsLeft = .max
        try stopped.add(Array(track[9..<31]), at: 9)
        try stopped.add(Array(track[31..<60]), at: 31)
        try stopped.settle(final: true)
        #expect(stopped.run == whole.run)
        #expect(stopped.read == whole.read)
    }

    @Test func theFeedHoldsUnderTwoWindows() throws {
        let config = OfflineDiarizerConfig.default
        var drive = Drive(window: config.samplesPerWindow, step: config.samplesPerStep)
        drive.runsLeft = .max
        var start = 0
        for seconds in [1.3, 7.9, 4.2, 10.0, 2.6, 5.5, 9.1, 0.4, 10.0, 10.0, 3.3, 6.8] {
            let count = Int(seconds * 16_000)
            try drive.add([Float](repeating: 0.1, count: count), at: start)
            start += count
        }
        try drive.settle(final: true)
        #expect(drive.feed.mostHeld < 2 * config.samplesPerWindow)
        #expect(drive.feed.mostHeld <= 20 * WindowFeed.sampleRate)
        #expect(drive.feed.tail.count < config.samplesPerWindow)
    }

    // ADR 0016 D6
    @Test(arguments: [(25, 0), (26, 1), (40, 8)])
    func onlyWindowsDeepInALongGapAreSkipped(gap: Int, skipped: Int) throws {
        let config = OfflineDiarizerConfig.default
        let second = WindowFeed.sampleRate
        var drive = Drive(window: config.samplesPerWindow, step: config.samplesPerStep)
        let speech = ramp(10 * second)
        try drive.add(speech, at: 0)
        try drive.add(speech, at: (10 + gap) * second)
        try drive.settle(final: true)
        let track = speech + Array(repeating: 0, count: gap * second) + speech
        let whole = Drive.windows(
            of: track, window: config.samplesPerWindow, step: config.samplesPerStep)
        let left = Set(whole.keys).subtracting(drive.run)
        #expect(drive.feed.skipped == skipped)
        #expect(left.count == skipped)
        #expect(left.allSatisfy { whole[$0]?.allSatisfy { $0 == 0 } == true })
        #expect(drive.read == whole.filter { !left.contains($0.key) })
    }

    // ADR 0016 D25
    @Test func silenceGivenInHalfSecondPiecesSkipsWhatOneGapSkips() throws {
        let config = OfflineDiarizerConfig.default
        let second = WindowFeed.sampleRate
        let speech = ramp(10 * second)
        var atOnce = Drive(window: config.samplesPerWindow, step: config.samplesPerStep)
        try atOnce.add(speech, at: 0)
        try atOnce.add(speech, at: 100 * second)
        try atOnce.settle(final: true)
        var halves = Drive(window: config.samplesPerWindow, step: config.samplesPerStep)
        try halves.add(speech, at: 0)
        for half in 21...200 {
            try halves.add([], at: half * second / 2)
        }
        try halves.add(speech, at: 100 * second)
        try halves.settle(final: true)
        #expect(atOnce.feed.skipped == 33)
        #expect(halves.feed.skipped == atOnce.feed.skipped)
        #expect(halves.run == atOnce.run)
        #expect(halves.read == atOnce.read)
        #expect(halves.feed.mostHeld < 2 * config.samplesPerWindow)
    }

    @Test(arguments: [(17, 0), (18, 1)])
    func aLeadingGapCanSkipTheFirstWindow(gap: Int, skipped: Int) throws {
        var drive = Drive(window: 10, step: 2)
        try drive.add([1], at: gap)
        try drive.settle(final: true)
        #expect(drive.feed.skipped == skipped)
        #expect(drive.run.contains(0) == (skipped == 0))
    }

    @Test func aGapLeftOpenByAStopIsNotTakenForSilence() throws {
        let config = OfflineDiarizerConfig.default
        let second = WindowFeed.sampleRate
        var drive = Drive(window: config.samplesPerWindow, step: config.samplesPerStep)
        try drive.add(ramp(10 * second), at: 0)
        drive.runsLeft = 1
        #expect(throws: Drive.Stop.self) { try drive.add(ramp(second), at: 50 * second) }
        drive.runsLeft = .max
        try drive.add(ramp(30 * second), at: 20 * second)
        try drive.settle(final: true)
        #expect(drive.feed.skipped == 0)
    }

    @Test func theKeptAudioCopiesOnlyWhatItHolds() throws {
        let audio = FeedAudio(start: 4, samples: [1, 2, 3])
        #expect(audio.sampleCount == 7)
        var window = [Float](repeating: 9, count: 5)
        try window.withUnsafeMutableBufferPointer { destination in
            let base = try #require(destination.baseAddress)
            try audio.copySamples(into: base, offset: 5, count: 5)
        }
        #expect(window == [2, 3, 9, 9, 9])
        #expect(throws: OfflineDiarizationError.self) {
            try window.withUnsafeMutableBufferPointer { destination in
                let base = try #require(destination.baseAddress)
                try audio.copySamples(into: base, offset: 3, count: 2)
            }
        }
    }
}
