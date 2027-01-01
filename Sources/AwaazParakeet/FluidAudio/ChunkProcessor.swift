// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/SlidingWindow/TDT/ChunkProcessor.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: only
// the collapse of a word said twice, which `WholeUnifiedEngine` runs on its one window.

import Foundation

enum ChunkProcessor {
    private struct Word {
        let tokens: [UnifiedRnntDecoder.Emission]
        let core: String
        let endsSentence: Bool

        init(_ tokens: [UnifiedRnntDecoder.Emission], in vocabulary: [Int: String]) {
            self.tokens = tokens
            let text = tokens.map { Tokenizer.text(of: vocabulary[$0.token] ?? "") }.joined()
            core = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            endsSentence = text.last.map { ".?!:".contains($0) } ?? false
        }

        /// Whether it is `previous` again in another case, at most 2 s on in the same sentence.
        func repeats(_ previous: Word) -> Bool {
            core.first?.isLetter == true && core != previous.core
                && core.lowercased() == previous.core.lowercased() && !previous.endsSentence
                && tokens[0].frame - previous.tokens[0].frame <= 25
        }
    }

    /// Drops an adjacent case-only duplicate of a word ("...have Have a...") left by a false
    /// sentence start, keeping the lowercase copy, else the earlier one.
    static func collapseSeamWordDuplicates(
        _ tokens: [UnifiedRnntDecoder.Emission], vocabulary: [Int: String]
    ) -> [UnifiedRnntDecoder.Emission] {
        var groups: [[UnifiedRnntDecoder.Emission]] = []
        for token in tokens {
            if groups.isEmpty || vocabulary[token.token]?.hasPrefix("\u{2581}") == true {
                groups.append([token])
            } else {
                groups[groups.count - 1].append(token)
            }
        }
        var kept: [Word] = []
        for word in groups.map({ Word($0, in: vocabulary) }) {
            guard let previous = kept.last, word.repeats(previous) else {
                kept.append(word)
                continue
            }
            if word.core == word.core.lowercased() { kept[kept.count - 1] = word }
        }
        return kept.flatMap(\.tokens)
    }
}
