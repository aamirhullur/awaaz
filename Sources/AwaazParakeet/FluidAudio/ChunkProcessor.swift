// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/SlidingWindow/TDT/ChunkProcessor.swift and
// Sources/FluidAudio/ASR/Parakeet/SlidingWindow/CustomVocabulary/Rescorer/VocabularyRescorer+Utilities.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import Foundation

// Awaaz: the token window and the seam collapse `WholeUnifiedEngine` runs on its window, without
// the windowed TDT pipeline, its overlap merge or its seam-gap repair.
struct ChunkProcessor {
    // Awaaz: with the decoder's runners-up. ADR 0002 D193
    typealias TokenWindow = (
        token: Int, timestamp: Int, confidence: Float, duration: Int,
        alternatives: [(token: Int, prob: Float)]
    )

    // - process ~14.96s of audio per window (frame-aligned) to stay under encoder limit
    // - 2.0s overlap (frame-aligned) to give the decoder slack when merging windows
    let overlapSeconds: Double = 2.0

    /// Drops an adjacent case-only duplicate of a seam word ("…have Have a…")
    /// left by a false sentence start, at word granularity (issue #706) — see
    /// "Case-Folded Matching" in Documentation/ASR/LongTranscription.md for
    /// the collapse conditions and what is deliberately left alone.
    func collapseSeamWordDuplicates(
        _ tokens: [TokenWindow],
        vocabulary: [Int: String]
    ) -> [TokenWindow] {
        guard !vocabulary.isEmpty, tokens.count > 1 else { return tokens }
        let overlapFrames = Int((overlapSeconds / ASRConstants.secondsPerEncoderFrame).rounded())

        func piece(_ id: Int) -> String { vocabulary[id] ?? "" }
        func startsWord(_ id: Int) -> Bool {
            let p = piece(id)
            return p.hasPrefix(ASRConstants.sentencePieceWordBoundary) || p.hasPrefix(" ")
        }

        struct Word {
            var tokens: [TokenWindow]
            var core: String
            var startTimestamp: Int
            var endsSentence: Bool
        }

        // Segment the token stream into words on word-initial pieces.
        var words: [Word] = []
        for token in tokens {
            if words.isEmpty || startsWord(token.token) {
                words.append(
                    Word(
                        tokens: [token], core: "", startTimestamp: token.timestamp,
                        endsSentence: false))
            } else {
                words[words.count - 1].tokens.append(token)
            }
        }

        let strippable = CharacterSet.punctuationCharacters.union(.whitespaces)
        for index in words.indices {
            var text = ""
            for token in words[index].tokens {
                text += stripWordBoundaryPrefix(piece(token.token))
            }
            words[index].core = text.trimmingCharacters(in: strippable)
            if let last = text.last { words[index].endsSentence = ".?!:".contains(last) }
        }

        var keep = [Bool](repeating: true, count: words.count)
        var lastKept = -1
        for index in words.indices {
            guard lastKept >= 0 else {
                lastKept = index
                continue
            }
            let previous = words[lastKept]
            let current = words[index]
            let previousCore = previous.core
            let currentCore = current.core

            let isSeamDuplicate =
                !previousCore.isEmpty && !currentCore.isEmpty
                && previousCore != currentCore
                && previousCore.lowercased() == currentCore.lowercased()
                && currentCore.first?.isLetter == true
                && !previous.endsSentence
                && current.startTimestamp - previous.startTimestamp <= overlapFrames

            guard isSeamDuplicate else {
                lastKept = index
                continue
            }

            // Keep the lower-cased copy; if neither is lower-case keep the
            // earlier (left-context) one.
            if currentCore == currentCore.lowercased(), previousCore != previousCore.lowercased() {
                keep[lastKept] = false
                lastKept = index
            } else {
                keep[index] = false
            }
        }

        var result: [TokenWindow] = []
        result.reserveCapacity(tokens.count)
        for index in words.indices where keep[index] {
            result.append(contentsOf: words[index].tokens)
        }
        return result
    }
}

/// Strip word boundary prefix from a token.
///
/// Removes the leading `▁` or space character if present.
///
/// - Parameter token: The token string to process
/// - Returns: Token with word boundary prefix removed
func stripWordBoundaryPrefix(_ token: String) -> String {
    if token.hasPrefix(ASRConstants.sentencePieceWordBoundary) || token.hasPrefix(" ") {
        return String(token.dropFirst())
    }
    return token
}
