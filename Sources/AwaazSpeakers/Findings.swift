import Foundation

// ADR 0016 D3
struct Findings: Sendable {
    private(set) var masks: [[UInt8]] = []
    private(set) var offsets: [Double] = []
    private(set) var embeddings: [TimedEmbedding] = []
    private(set) var frames = 0
    private(set) var frameDuration = 0.0
    private(set) var speakers = 0

    var windows: Int { masks.count }

    mutating func keep(_ analysis: WindowAnalysis) {
        let base = masks.count
        masks += analysis.masks
        offsets += analysis.offsets
        embeddings += analysis.embeddings.map { found in
            TimedEmbedding(
                chunkIndex: found.chunkIndex + base, speakerIndex: found.speakerIndex,
                startFrame: found.startFrame, endFrame: found.endFrame, frameWeights: [],
                startTime: found.startTime, endTime: found.endTime,
                embedding256: found.embedding256, rho128: found.rho128)
        }
        frames = analysis.frames
        frameDuration = analysis.frameDuration
        speakers = analysis.speakers
    }

    var prepared: PreparedDiarization {
        let weights = masks.map { window in
            window.map { bits in (0..<speakers).map { Float((bits >> $0) & 1) } }
        }
        let segmentation = SegmentationOutput(
            logProbs: [], speakerWeights: weights, numChunks: masks.count, numFrames: frames,
            numSpeakers: speakers, chunkOffsets: offsets, frameDuration: frameDuration)
        return PreparedDiarization(
            audioSource: ArrayAudioSampleSource(samples: []), segmentation: segmentation,
            timedEmbeddings: embeddings, audioLoadingSeconds: 0, segmentationSeconds: 0,
            embeddingExtractionSeconds: 0, prepareWallSeconds: 0)
    }
}
