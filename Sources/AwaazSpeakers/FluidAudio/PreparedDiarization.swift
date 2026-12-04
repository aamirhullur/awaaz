// Copied from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Core/PreparedDiarization.swift.
// Awaaz copies the parts of FluidAudio's offline diarizer it uses rather than link the package.
// This copy stands apart from the FluidAudio 0.17.5 copy in AwaazParakeet: neither uses the
// other. Changes are marked Awaaz, and upstream's `#if Diarizer` guard is dropped; the rest is
// as upstream.

import Foundation

/// Cacheable result of deterministic segmentation and embedding extraction.
///
/// Pass it to `OfflineDiarizerManager.cluster(_:)` to re-run clustering without repeating
/// model inference.
@available(macOS 14.0, iOS 17.0, *)
public struct PreparedDiarization: Sendable {
    let audioSource: AudioSampleSource

    let segmentation: SegmentationOutput

    let timedEmbeddings: [TimedEmbedding]

    let audioLoadingSeconds: TimeInterval

    let segmentationSeconds: TimeInterval

    let embeddingExtractionSeconds: TimeInterval

    let prepareWallSeconds: TimeInterval

    public var embeddingCount: Int { timedEmbeddings.count }

    public var segmentationChunkCount: Int { segmentation.numChunks }
}
