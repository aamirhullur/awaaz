import Foundation

@testable import AwaazSpeakers

// ADR 0016 D33
struct TimedSpeakerSegment {
    let speakerId: String
    let startTimeSeconds: Float
    let endTimeSeconds: Float
}

// ADR 0016 D33
struct NestedReconstruction {
    let config: OfflineDiarizerConfig

    struct SegmentationOutput {
        let speakerWeights: [[[Float]]]
        let numChunks: Int
        let numFrames: Int
        let numSpeakers: Int
        let chunkOffsets: [Double]
        let frameDuration: Double
    }

    private struct Accumulator {
        var start: Double
        var end: Double
    }

    func buildSegments(
        segmentation: SegmentationOutput,
        hardClusters: [[Int]],
        centroids: Int
    ) -> [TimedSpeakerSegment] {
        guard segmentation.numChunks > 0, segmentation.numFrames > 0 else { return [] }

        let frameDuration = segmentation.frameDuration
        guard frameDuration > 0 else { return [] }

        let clusterCount = max(centroids, 1)
        let gapThreshold = 0.1

        var maxTime = 0.0
        for chunkIndex in 0..<segmentation.numChunks {
            let offset = chunkStartTime(for: chunkIndex, segmentation: segmentation)
            let end = offset + Double(segmentation.numFrames) * frameDuration
            if end > maxTime {
                maxTime = end
            }
        }

        let totalFrames = max(1, Int(ceil(maxTime / frameDuration)))
        var activationSums = Array(
            repeating: Array(repeating: 0.0, count: clusterCount),
            count: totalFrames
        )
        var expectedCountSums = [Double](repeating: 0, count: totalFrames)
        var expectedCountWeights = [Double](repeating: 0, count: totalFrames)

        for chunkIndex in 0..<segmentation.numChunks {
            guard chunkIndex < segmentation.speakerWeights.count else { continue }
            let chunkWeights = segmentation.speakerWeights[chunkIndex]
            guard !chunkWeights.isEmpty else { continue }

            let chunkOffset = chunkStartTime(for: chunkIndex, segmentation: segmentation)
            let chunkAssignments =
                chunkIndex < hardClusters.count
                ? hardClusters[chunkIndex] : Array(repeating: -2, count: segmentation.numSpeakers)

            for frameIndex in 0..<chunkWeights.count {
                let frameStart = chunkOffset + Double(frameIndex) * frameDuration
                var globalFrame = Int((frameStart / frameDuration).rounded())
                if globalFrame < 0 {
                    globalFrame = 0
                } else if globalFrame >= totalFrames {
                    globalFrame = totalFrames - 1
                }

                let weights = chunkWeights[frameIndex]
                var frameActivations = [Double](repeating: 0, count: clusterCount)

                for speakerIndex in 0..<min(weights.count, chunkAssignments.count) {
                    let cluster = chunkAssignments[speakerIndex]
                    guard cluster >= 0, cluster < clusterCount else { continue }
                    let value = Double(weights[speakerIndex])
                    if value > frameActivations[cluster] {
                        frameActivations[cluster] = value
                    }
                }

                let expectedCount = weights.reduce(0.0) { partialSum, value in
                    partialSum + Double(value)
                }
                expectedCountSums[globalFrame] += expectedCount
                expectedCountWeights[globalFrame] += 1

                for cluster in 0..<clusterCount {
                    let value = frameActivations[cluster]
                    if value > 0 {
                        activationSums[globalFrame][cluster] += value
                    }
                }
            }
        }

        var speakerCountPerFrame = [Int](repeating: 0, count: totalFrames)
        let maxAllowedSpeakers = min(clusterCount, segmentation.numSpeakers)
        for frame in 0..<totalFrames {
            let weight = expectedCountWeights[frame]
            guard weight > 0 else { continue }
            var rounded = Int((expectedCountSums[frame] / weight).rounded(.toNearestOrEven))
            if rounded < 0 { rounded = 0 }
            if rounded > maxAllowedSpeakers { rounded = maxAllowedSpeakers }
            speakerCountPerFrame[frame] = rounded
        }

        var perFrameClusters = [[Int]](repeating: [], count: totalFrames)
        for frame in 0..<totalFrames {
            let required = speakerCountPerFrame[frame]
            guard required > 0 else { continue }
            let ranked = activationSums[frame].enumerated().sorted { $0.element > $1.element }
            let selected = ranked.prefix(required).map { $0.offset }
            perFrameClusters[frame] = selected
        }

        var activeSegments: [Int: Accumulator] = [:]
        var rawSegments: [TimedSpeakerSegment] = []

        for frameIndex in 0..<totalFrames {
            let frameStart = Double(frameIndex) * frameDuration
            let frameEnd = frameStart + frameDuration
            let activeClusters = Set(perFrameClusters[frameIndex])

            for (cluster, accumulator) in activeSegments where !activeClusters.contains(cluster) {
                appendSegment(
                    cluster: cluster,
                    accumulator: accumulator,
                    endTime: frameStart,
                    output: &rawSegments
                )
            }
            activeSegments = activeSegments.filter { activeClusters.contains($0.key) }

            for cluster in activeClusters {
                if var existing = activeSegments[cluster] {
                    existing.end = frameEnd
                    activeSegments[cluster] = existing
                } else {
                    activeSegments[cluster] = Accumulator(
                        start: frameStart,
                        end: frameEnd
                    )
                }
            }
        }

        for (cluster, accumulator) in activeSegments {
            appendSegment(
                cluster: cluster,
                accumulator: accumulator,
                endTime: accumulator.end,
                output: &rawSegments
            )
        }

        let merged = mergeSegments(rawSegments, gapThreshold: gapThreshold)
        return sanitize(segments: merged)
    }

    private func appendSegment(
        cluster: Int,
        accumulator: Accumulator,
        endTime: Double,
        output: inout [TimedSpeakerSegment]
    ) {
        guard endTime > accumulator.start else { return }
        let segment = TimedSpeakerSegment(
            speakerId: "S\(cluster + 1)",
            startTimeSeconds: Float(accumulator.start),
            endTimeSeconds: Float(endTime)
        )
        output.append(segment)
    }

    private static func startsBefore(_ lhs: TimedSpeakerSegment, _ rhs: TimedSpeakerSegment) -> Bool
    {
        (lhs.startTimeSeconds, lhs.endTimeSeconds, lhs.speakerId)
            < (rhs.startTimeSeconds, rhs.endTimeSeconds, rhs.speakerId)
    }

    private func mergeSegments(
        _ segments: [TimedSpeakerSegment],
        gapThreshold: Double
    ) -> [TimedSpeakerSegment] {
        guard !segments.isEmpty else { return [] }

        let sorted = segments.sorted(by: Self.startsBefore)
        var merged: [TimedSpeakerSegment] = []
        var current = sorted[0]

        for segment in sorted.dropFirst() {
            if segment.speakerId == current.speakerId {
                let gap = Double(segment.startTimeSeconds) - Double(current.endTimeSeconds)
                if gap <= gapThreshold {
                    current = TimedSpeakerSegment(
                        speakerId: current.speakerId,
                        startTimeSeconds: current.startTimeSeconds,
                        endTimeSeconds: max(current.endTimeSeconds, segment.endTimeSeconds)
                    )
                    continue
                }
            }

            merged.append(current)
            current = segment
        }

        merged.append(current)
        return merged
    }

    private func sanitize(segments: [TimedSpeakerSegment]) -> [TimedSpeakerSegment] {
        var ordered = segments.sorted(by: Self.startsBefore)
        let minimumDuration = Float(config.minSegmentDuration)
        ordered = ordered.filter {
            ($0.endTimeSeconds - $0.startTimeSeconds) >= minimumDuration
        }
        return ordered
    }

    private func chunkStartTime(
        for chunkIndex: Int,
        segmentation: SegmentationOutput
    ) -> Double {
        segmentation.chunkOffsets[chunkIndex]
    }
}
