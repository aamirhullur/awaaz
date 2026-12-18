// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Streaming/Tokenizer.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import AwaazCore  // Awaaz: for the alternatives
import Foundation

final class Tokenizer: Sendable {
    private let vocab: [String: String]
    private let idToToken: [Int: String]

    public init(vocabPath: URL) throws {
        let data = try Data(contentsOf: vocabPath)
        let json = try JSONSerialization.jsonObject(with: data, options: []) as! [String: String]

        self.vocab = json
        var idToToken: [Int: String] = [:]
        for (key, value) in json {
            if let id = Int(key) {
                idToToken[id] = value
            }
        }
        self.idToToken = idToToken
    }

    public func decode(ids: [Int]) -> String {
        var text = ""
        for id in ids {
            if let token = idToToken[id] {
                text += token
            }
        }
        // Replace SentencePiece word boundary marker with space, then trim
        return text.replacingOccurrences(of: "\u{2581}", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Returns the exact token string from vocab for a token id.
    public func rawToken(for id: Int) -> String? {
        idToToken[id]
    }

    /// Return the raw SentencePiece piece for a given token id, or `nil`
    /// if the id is not in the vocabulary. Used by callers that need
    /// the original piece text (e.g. multilingual lang-tag inspection).
    public func piece(forId id: Int) -> String? {
        return idToToken[id]
    }

    /// Full id → piece mapping. Used by overlap-merge logic that needs to
    /// classify pieces (e.g. `ChunkProcessor.spliceSafeTokenIds`).
    public var vocabulary: [Int: String] {
        idToToken
    }

    // Awaaz: the decoder's runners-up as the text of their pieces. ADR 0002 D193
    static func alternatives(
        _ candidates: [(token: Int, prob: Float)], in vocabulary: [Int: String]
    ) -> [HeardWord.Alternative] {
        Array(
            candidates.lazy.compactMap { candidate -> HeardWord.Alternative? in
                guard let piece = vocabulary[candidate.token],
                    !(piece.hasPrefix("<") && piece.hasSuffix(">")),
                    RollingPass.Token.spells(piece)
                else { return nil }
                return HeardWord.Alternative(
                    text: piece.replacingOccurrences(of: "\u{2581}", with: " "),
                    score: candidate.prob)
            }
            .prefix(UnifiedRnntDecoder.alternativesKept))
    }
}
