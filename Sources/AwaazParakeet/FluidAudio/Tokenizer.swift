// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Streaming/Tokenizer.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: the vocabulary
// is a plain dictionary, and the decoder's runners-up are read as text.

import AwaazCore
import Foundation

enum Tokenizer {
    /// The vocabulary's pieces by token id.
    static func vocabulary(at url: URL) throws -> [Int: String] {
        let pieces = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        return Dictionary(
            pieces.compactMap { id, piece in Int(id).map { ($0, piece) } },
            uniquingKeysWith: { first, _ in first })
    }

    /// `piece` with the marker of a word's start as a space.
    static func text(of piece: String) -> String {
        piece.replacingOccurrences(of: "\u{2581}", with: " ")
    }

    /// Adds `emissions` to `tokens` with their times. A token is emitted at a frame and has no
    /// length of its own, so it lasts one frame, or less when the next one comes sooner.
    static func append(
        _ emissions: [UnifiedRnntDecoder.Emission], to tokens: inout [RollingPass.Token],
        in vocabulary: [Int: String]
    ) {
        for emission in emissions {
            guard let piece = vocabulary[emission.token] else { continue }
            let start = Double(emission.frame) * UnifiedConfig.secondsPerFrame
            endLast(of: &tokens, by: start)
            tokens.append(
                RollingPass.Token(
                    text: text(of: piece), start: start, end: start + UnifiedConfig.secondsPerFrame,
                    confidence: emission.prob,
                    alternatives: alternatives(emission.alternatives, in: vocabulary)))
        }
    }

    /// Ends the last token at `time` when it runs past that.
    static func endLast(of tokens: inout [RollingPass.Token], by time: Double) {
        guard let last = tokens.indices.last else { return }
        tokens[last].end = min(tokens[last].end, max(tokens[last].start, time))
    }

    // ADR 0002 D193
    static func alternatives(
        _ candidates: [(token: Int, prob: Float)], in vocabulary: [Int: String]
    ) -> [HeardWord.Alternative] {
        candidates.compactMap { candidate in
            guard let piece = vocabulary[candidate.token],
                !(piece.hasPrefix("<") && piece.hasSuffix(">")),
                RollingPass.Token.spells(piece)
            else { return nil }
            return HeardWord.Alternative(text: text(of: piece), score: candidate.prob)
        }
    }
}
