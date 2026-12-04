import Foundation

// ADR 0016 D3
struct WindowAnalysis: Sendable {
    let masks: [[UInt8]]
    let offsets: [Double]
    let embeddings: [TimedEmbedding]
    let frames: Int
    let frameDuration: Double
    let speakers: Int

    init(_ segmentation: SegmentationOutput, _ embeddings: [TimedEmbedding]) {
        precondition(
            segmentation.numSpeakers <= UInt8.bitWidth, "a window's speakers fit in a byte")
        masks = segmentation.speakerWeights.map { window in
            window.map { weights in
                weights.indices.reduce(UInt8(0)) { bits, speaker in
                    weights[speaker] > 0.5 ? bits | 1 << speaker : bits
                }
            }
        }
        offsets = segmentation.chunkOffsets
        self.embeddings = embeddings
        frames = segmentation.numFrames
        frameDuration = segmentation.frameDuration
        speakers = segmentation.numSpeakers
    }
}
