// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/AsrTypes.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import Foundation

struct TokenTiming: Codable, Sendable {
    public let token: String
    public let tokenId: Int
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let confidence: Float

    public init(
        token: String, tokenId: Int, startTime: TimeInterval, endTime: TimeInterval,
        confidence: Float
    ) {
        self.token = token
        self.tokenId = tokenId
        self.startTime = startTime
        self.endTime = endTime
        self.confidence = confidence
    }
}
