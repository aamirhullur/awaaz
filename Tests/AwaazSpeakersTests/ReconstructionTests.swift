import Testing

@testable import AwaazSpeakers

// ADR 0016 D33
@Suite struct ReconstructionTests {
    struct Call: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var voices = 5
        var windows = 14
        var soft = false
        var lost = 0.1
        var shared = false
        var scattered = false
        var assigned = 14
        var weighted = 14
        var exclusive = false
        var reembeds = false
        var fails = false
    }

    static let calls = [
        Call(testDescription: "weights of 0 and 1"),
        Call(testDescription: "weights between 0 and 1", soft: true),
        Call(testDescription: "one voice", voices: 1),
        Call(testDescription: "no voice at all", voices: 0),
        Call(testDescription: "80 voices", voices: 80),
        Call(testDescription: "80 voices, weights between 0 and 1", voices: 80, soft: true),
        Call(testDescription: "most speakers given no voice", lost: 0.7),
        Call(testDescription: "every speaker given no voice", lost: 1),
        Call(testDescription: "two speakers given one voice", soft: true, shared: true),
        Call(testDescription: "windows out of order", scattered: true),
        Call(testDescription: "windows with no voices given", assigned: 9),
        Call(testDescription: "windows with no weights", weighted: 9),
        Call(testDescription: "one window", windows: 1),
        Call(testDescription: "no window", windows: 0),
        Call(testDescription: "overlaps cut", exclusive: true),
        Call(testDescription: "voteless speech heard again", lost: 0.6, reembeds: true),
        Call(
            testDescription: "voteless speech not heard again", lost: 0.6, reembeds: true,
            fails: true),
    ]

    @Test(arguments: calls)
    func theSegmentsAreUpstreams(_ call: Call) {
        var spoken = 0
        for seed in 1...4 {
            var random = Seeded(state: UInt64(seed))
            let (segmentation, clusters) = Self.make(call, &random)
            let centroids = (0..<call.voices).map { voice in
                (0..<4).map { Double($0 == voice % 4 ? 1 : voice) / 80 }
            }
            var config = OfflineDiarizerConfig.default
            config.minSegmentDuration = 0.02
            config.exclusiveSegments = call.exclusive
            config.zeroVoteReembed = .init(enabled: call.reembeds, minDurationSeconds: 0.05)
            var heard: [[Double]] = [[], []]
            func embedder(_ place: Int) -> (Double, Double) -> [Float]? {
                { start, end in
                    heard[place] += [start, end]
                    return call.fails ? nil : [Float(start), 1, Float(end), 0.5]
                }
            }
            let flat = OfflineReconstruction(config: config).buildSegments(
                segmentation: segmentation, hardClusters: clusters, centroids: centroids,
                spanEmbedder: embedder(0))
            let nested = NestedReconstruction(config: config).buildSegments(
                segmentation: segmentation, hardClusters: clusters, centroids: centroids,
                spanEmbedder: embedder(1))
            #expect(flat.map(Self.bits) == nested.map(Self.bits))
            #expect(heard[0] == heard[1])
            #expect(heard[0].isEmpty == !call.reembeds)
            spoken += flat.count
        }
        #expect((spoken > 0) == (call.windows > 0))
    }

    static func bits(_ segment: TimedSpeakerSegment) -> [String] {
        [segment.speakerId]
            + ([segment.startTimeSeconds, segment.endTimeSeconds, segment.qualityScore]
            + segment.embedding).map { String($0.bitPattern) }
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
    ) -> (SegmentationOutput, [[Int]]) {
        let frames = 120
        var offsets: [Double] = []
        var weights: [[[Float]]] = []
        var clusters: [[Int]] = []
        for window in 0..<call.windows {
            offsets.append(
                call.scattered
                    ? Double.random(in: -1...20, using: &random) : Double(window) * 1.7)
            var talking = [false, false, false]
            var mask: [[Float]] = []
            for _ in 0..<frames {
                for speaker in 0..<3 where Int.random(in: 0..<15, using: &random) == 0 {
                    talking[speaker].toggle()
                }
                mask.append(
                    talking.map {
                        guard $0 else { return 0 }
                        return call.soft ? Float.random(in: 0...1, using: &random) : 1
                    })
            }
            weights.append(window < call.weighted ? mask : [])
            let given = call.voices > 0 ? Int.random(in: 0..<call.voices, using: &random) : 0
            clusters.append(
                (0..<3).map { speaker in
                    guard call.voices > 0, Double.random(in: 0..<1, using: &random) >= call.lost
                    else { return -2 }
                    return call.shared ? given : (given + speaker) % call.voices
                })
        }
        let segmentation = SegmentationOutput(
            logProbs: [], speakerWeights: weights, numChunks: call.windows, numFrames: frames,
            numSpeakers: 3, chunkOffsets: offsets, frameDuration: 10.0 / 589)
        return (segmentation, Array(clusters.prefix(call.assigned)))
    }
}
