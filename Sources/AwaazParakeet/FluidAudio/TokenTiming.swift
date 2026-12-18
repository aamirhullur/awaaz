// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/AsrTypes.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import AwaazCore  // Awaaz: for the alternatives
import Foundation

struct TokenTiming: Codable, Sendable {
    public let token: String
    public let tokenId: Int
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let confidence: Float
    // Awaaz: the pieces the decoder ranked next at this token, as text. ADR 0002 D193
    public let alternatives: [HeardWord.Alternative]

    public init(
        token: String, tokenId: Int, startTime: TimeInterval, endTime: TimeInterval,
        confidence: Float, alternatives: [HeardWord.Alternative] = []
    ) {
        self.token = token
        self.tokenId = tokenId
        self.startTime = startTime
        self.endTime = endTime
        self.confidence = confidence
        self.alternatives = alternatives
    }

    // Awaaz: the same token with another end, keeping everything else.
    func ending(at end: TimeInterval) -> TokenTiming {
        TokenTiming(
            token: token, tokenId: tokenId, startTime: startTime, endTime: end,
            confidence: confidence, alternatives: alternatives)
    }
}
