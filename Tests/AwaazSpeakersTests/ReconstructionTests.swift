import Testing

@testable import AwaazSpeakers

// ADR 0016 D33
@Suite struct ReconstructionTests {
    struct Call: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var voices = 5
        var windows = 14
        var lost = 0.1
        var shared = false
        var scattered = false
        var assigned = 14
    }

    static let calls = [
        Call(testDescription: "weights of 0 and 1"),
        Call(testDescription: "one voice", voices: 1),
        Call(testDescription: "no voice at all", voices: 0),
        Call(testDescription: "80 voices", voices: 80),
        Call(testDescription: "most speakers given no voice", lost: 0.7),
        Call(testDescription: "every speaker given no voice", lost: 1),
        Call(testDescription: "two speakers given one voice", shared: true),
        Call(testDescription: "windows out of order", scattered: true),
        Call(testDescription: "windows with no voices given", assigned: 9),
        Call(testDescription: "one window", windows: 1),
        Call(testDescription: "no window", windows: 0),
    ]

    @Test(arguments: calls)
    func theSegmentsAreUpstreams(_ call: Call) {
        var spoken = 0
        for seed in 1...4 {
            var random = Seeded(state: UInt64(seed))
            let (windows, clusters) = Self.make(call, &random)
            var config = OfflineDiarizerConfig.default
            config.minSegmentDuration = 0.02
            let flat = OfflineReconstruction.segments(
                windows: windows, clusters: clusters, clusterCount: max(call.voices, 1),
                minDuration: config.minSegmentDuration)
            let weights = windows.map { window in
                window.mask.map { bits in (0..<3).map { Float((bits >> $0) & 1) } }
            }
            let nested = NestedReconstruction(config: config).buildSegments(
                segmentation: NestedReconstruction.SegmentationOutput(
                    speakerWeights: weights, numChunks: windows.count, numFrames: 120,
                    numSpeakers: 3, chunkOffsets: windows.map(\.offset),
                    frameDuration: 10.0 / 589),
                hardClusters: clusters.map { $0.map { $0 ?? -2 } }, centroids: call.voices)
            #expect(flat.map(Self.bits) == nested.map(Self.bits))
            spoken += flat.count
        }
        #expect((spoken > 0) == (call.windows > 0))
    }

    static func bits(_ span: SpeakerSpan) -> [String] {
        ["S\(span.speaker + 1)"] + [span.start, span.end].map { String($0.bitPattern) }
    }

    static func bits(_ segment: TimedSpeakerSegment) -> [String] {
        [segment.speakerId]
            + [segment.startTimeSeconds, segment.endTimeSeconds].map {
                String(Double($0).bitPattern)
            }
    }

    struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static func make(
        _ call: Call, _ random: inout Seeded
    ) -> ([WindowAnalysis], [[Int?]]) {
        var windows: [WindowAnalysis] = []
        var clusters: [[Int?]] = []
        for window in 0..<call.windows {
            let offset =
                call.scattered ? Double.random(in: -1...20, using: &random) : Double(window) * 1.7
            var talking = UInt8(0)
            var mask: [UInt8] = []
            for _ in 0..<120 {
                for speaker in 0..<3 where Int.random(in: 0..<15, using: &random) == 0 {
                    talking ^= 1 << speaker
                }
                mask.append(talking)
            }
            windows.append(
                WindowAnalysis(
                    offset: offset, frameDuration: 10.0 / 589, mask: mask, voices: []))
            let given = call.voices > 0 ? Int.random(in: 0..<call.voices, using: &random) : 0
            clusters.append(
                (0..<3).map { speaker -> Int? in
                    guard window < call.assigned, call.voices > 0,
                        Double.random(in: 0..<1, using: &random) >= call.lost
                    else { return nil }
                    return call.shared ? given : (given + speaker) % call.voices
                })
        }
        return (windows, clusters)
    }
}
