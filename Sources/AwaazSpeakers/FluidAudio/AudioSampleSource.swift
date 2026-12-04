// Copied from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Shared/AudioSampleSource.swift.
// Awaaz copies the parts of FluidAudio's offline diarizer it uses rather than link the package.
// This copy stands apart from the FluidAudio 0.17.5 copy in AwaazParakeet: neither uses the
// other. Changes are marked Awaaz, and upstream's `#if Diarizer` guard is dropped; the rest is
// as upstream.

import Foundation

public protocol AudioSampleSource: Sendable {
    var sampleCount: Int { get }
    func copySamples(
        into destination: UnsafeMutablePointer<Float>,
        offset: Int,
        count: Int
    ) throws
}

public struct ArrayAudioSampleSource: AudioSampleSource {
    private let samples: [Float]

    public init(samples: [Float]) {
        self.samples = samples
    }

    public var sampleCount: Int {
        samples.count
    }

    public func copySamples(
        into destination: UnsafeMutablePointer<Float>,
        offset: Int,
        count: Int
    ) throws {
        guard count > 0 else { return }
        guard !samples.isEmpty else { return }
        let clampedOffset = max(0, offset)
        guard clampedOffset < samples.count else { return }
        let available = min(samples.count - clampedOffset, count)
        samples.withUnsafeBufferPointer { pointer in
            destination.update(
                from: pointer.baseAddress!.advanced(by: clampedOffset),
                count: available
            )
        }
    }
}

// Awaaz: no disk-backed or mapped-WAV sources (`DiskBackedAudioSampleSource`, `PcmWavLayout`):
// Awaaz never puts call audio in a file. ADR 0016 D2
