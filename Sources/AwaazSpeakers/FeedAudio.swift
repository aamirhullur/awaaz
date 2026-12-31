import Foundation

// ADR 0016 D3
struct FeedAudio: Sendable {
    let start: Int
    let samples: [Float]

    func window(at offset: Int, count: Int) throws -> [Float] {
        guard offset >= start else {
            throw OfflineDiarizationError.processingFailed(
                "a window read audio from before the kept tail")
        }
        let kept = Array(samples.dropFirst(offset - start).prefix(count))
        return kept + [Float](repeating: 0, count: count - kept.count)
    }
}
