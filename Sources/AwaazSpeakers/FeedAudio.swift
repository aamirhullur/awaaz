import Foundation

// ADR 0016 D3
struct FeedAudio: AudioSampleSource {
    let start: Int
    let samples: [Float]

    var sampleCount: Int { start + samples.count }

    func copySamples(into destination: UnsafeMutablePointer<Float>, offset: Int, count: Int) throws
    {
        guard count > 0 else { return }
        guard offset >= start else {
            throw OfflineDiarizationError.processingFailed(
                "a window read audio from before the kept tail")
        }
        let local = offset - start
        guard local < samples.count else { return }
        let available = min(samples.count - local, count)
        samples.withUnsafeBufferPointer { kept in
            guard let base = kept.baseAddress else { return }
            destination.update(from: base + local, count: available)
        }
    }
}
