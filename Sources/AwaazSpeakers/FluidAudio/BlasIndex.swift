// Copied from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/SlidingWindow/TDT/Decoder/BlasIndex.swift.
// Awaaz copies the parts of FluidAudio's offline diarizer it uses rather than link the package.
// This copy stands apart from the FluidAudio 0.17.5 copy in AwaazParakeet: neither uses the
// other. Changes are marked Awaaz; the rest is as upstream.

import Accelerate

typealias BlasIndex = Int32

@inline(__always)
func makeBlasIndex(_ value: Int, label: String) throws -> BlasIndex {
    guard let cast = BlasIndex(exactly: value) else {
        // Awaaz: the diarizer's error, so no speech recognition file comes along.
        throw OfflineDiarizationError.processingFailed("\(label) exceeds supported range")
    }
    return cast
}
