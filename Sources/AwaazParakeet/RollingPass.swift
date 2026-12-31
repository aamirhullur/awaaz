import AwaazCore
import Foundation

// ADR 0002 D163
/// The rules of the rolling pass, which hears a long take whole as it goes instead of all at once at the release.
enum RollingPass {
    // ADR 0002 D162
    /// Samples the offline encoder decodes in one run: 187 frames of 80 ms, 14.96 s.
    static let windowSamples = 239_360
    static let sampleRate = 16_000.0
    /// `windowSamples` in seconds.
    static let window = Double(windowSamples) / sampleRate
    // ADR 0002 D161
    /// How far a word's emission moves between two windows, in seconds.
    static let jitter: Double = 0.12
    // ADR 0002 D160
    static let reachOneWord: Double = 0.5
    static let reach: Double = 1.0
    // ADR 0002 D159
    /// Seconds of uncommitted take before a pass hears it and commits up to a gap between words.
    static let cutAfter: Double = 12
    /// Seconds before a pass that found no gap to cut at is tried again.
    static let cutRetry: Double = 2
    // ADR 0002 D158
    /// At a cut, words that ended this close to the window's end stay uncommitted.
    static let forcedCutMargin: Double = 2
    /// Seconds of committed speech a window hears again before its first kept word, at least.
    static let context: Double = 2
    // ADR 0002 D155
    static let clearGap = 0.2

    /// One token as an engine heard it: text starts with a space when it begins a word; start and end are its emission times in seconds; confidence is the engine's, 0 to 1.
    struct Token: Sendable, Equatable {
        let text: String
        var start: Double
        var end: Double
        var confidence: Float = 1
        // ADR 0002 D193
        /// The pieces the engine ranked next at this token, most likely first.
        var alternatives: [HeardWord.Alternative] = []

        /// The token `offset` seconds later, neither end past `limit`.
        func moved(by offset: Double = 0, until limit: Double = .infinity) -> Token {
            var moved = self
            moved.start = min(start + offset, limit)
            moved.end = min(end + offset, limit)
            return moved
        }

        var startsWord: Bool { text.hasPrefix(" ") && !isPunctuation }
        // ADR 0002 D193
        var isSpelled: Bool { Self.spells(text) }
        static func spells(_ text: String) -> Bool {
            text.contains { $0.isLetter || $0.isNumber }
        }
        var isPunctuation: Bool {
            let bare = text.trimmingCharacters(in: .whitespaces)
            return !bare.isEmpty && bare.allSatisfy { Self.punctuation.contains($0) }
        }
        static let punctuation: Set<Character> = [".", ",", "!", "?", ";", ":"]
    }

    // ADR 0002 D34
    struct Word {
        var text: String
        let start: Double
        var end: Double
        var confidence: Float
        // ADR 0002 D35
        let isWord: Bool
        // ADR 0002 D193
        var alternatives: [HeardWord.Alternative]
        var key: String { isWord ? text.lowercased().filter(\.isLetter) : "" }

        // ADR 0002 D193
        static func alternatives(of token: Token, after prefix: String) -> [HeardWord.Alternative] {
            let fitting = token.alternatives.lazy.compactMap {
                candidate -> HeardWord.Alternative? in
                let written = (prefix + candidate.text).trimmingCharacters(in: .whitespaces)
                return candidate.text.hasPrefix(" ") == token.text.hasPrefix(" ")
                    && !written.isEmpty
                    ? HeardWord.Alternative(text: written, score: candidate.score) : nil
            }
            return Array(fitting.prefix(UnifiedRnntDecoder.alternativesKept))
        }

        var punctuation: String {
            String(text.reversed().prefix { Token.punctuation.contains($0) }.reversed())
        }
    }

    /// What the take has committed so far, and how the next window finds where to go on.
    struct Commit: Sendable {
        var text = ""
        /// Seconds into the take the committed words reach; the audio before it is heard again only as context.
        var until = 0.0
        /// When the last committed word was emitted.
        var boundary = 0.0
        /// The last committed words, by their letters, for finding them in the next window.
        var tail: [String] = []
        // ADR 0002 D192
        var heard: [Word] = []
    }

    /// What a window adds after the commit.
    struct Kept {
        /// The punctuation the window put after the last committed word, nil when it heard no committed word.
        let punctuation: String?
        // ADR 0002 D192
        let heard: [Word]

        var words: String {
            heard.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        /// When the last kept word was emitted, nil when none was.
        var lastStart: Double? { heard.last?.start }
        var keys: [String] { heard.map(\.key).filter { !$0.isEmpty } }
    }

    // ADR 0002 D192
    /// What a pass heard: its text, and its words with their evidence.
    struct Heard: Sendable, Equatable {
        let text: String
        let words: [HeardWord]
    }

    // ADR 0002 D177
    /// Where a window ending at end starts: window back, or further when the uncommitted stretch and its context need more.
    static func windowStart(ending end: Double, after commit: Commit) -> Double {
        max(0, min(end - window, commit.boundary - context))
    }

    /// `windowStart` in samples, for a window ending at sample `end`.
    static func firstSample(ending end: Int, after commit: Commit) -> Int {
        let start = windowStart(ending: Double(end) / sampleRate, after: commit)
        return Int((start * sampleRate).rounded(.down))
    }

    // ADR 0002 D195
    static func fullWindowStart(after commit: Commit) -> Int {
        Int((windowStart(ending: .infinity, after: commit) * sampleRate).rounded(.down))
    }

    // ADR 0002 D157
    /// The window's words after the committed ones, found by the last committed words' text, else by time.
    static func keep(_ tokens: [Token], after commit: Commit) -> Kept {
        let words = words(of: tokens)
        let first: Int
        if commit.text.isEmpty, commit.tail.isEmpty {
            first = 0
        } else if let matched = match(commit, in: words) {
            first = matched + 1
        } else {
            first =
                words.firstIndex { !$0.key.isEmpty && $0.start > commit.boundary + jitter }
                ?? words.count
        }
        return Kept(
            punctuation: first == 0 ? nil : words[first - 1].punctuation,
            heard: Array(words[first...]))
    }

    /// The commit after a window's `kept` words, heard up to `until`.
    static func commit(_ kept: Kept, after commit: Commit, until: Double) -> Commit {
        Commit(
            text: join(commit.text, punctuation: kept.punctuation, kept.words), until: until,
            boundary: kept.lastStart ?? commit.boundary,
            tail: Array((commit.tail + kept.keys).suffix(3)), heard: commit.heard + kept.heard)
    }

    private static func commit(
        _ words: Range<Int>, of kept: Kept, after commit: Commit
    ) -> Commit {
        Self.commit(
            Kept(punctuation: kept.punctuation, heard: Array(kept.heard[words])), after: commit,
            until: kept.heard[words.upperBound - 1].end)
    }

    // ADR 0002 D156
    /// committed with words after it; the later window's punctuation after the committed words wins.
    static func join(_ committed: String, punctuation: String?, _ words: String) -> String {
        var text = committed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let punctuation, !punctuation.isEmpty {
            while let last = text.last, Token.punctuation.contains(last) {
                text.removeLast()
            }
            text += punctuation
        }
        var words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return text }
        if let last = text.last, ".!?".contains(last), let first = words.first, first.isLowercase {
            words = first.uppercased() + words.dropFirst()
        }
        return text.isEmpty ? words : text + " " + words
    }

    /// The commit a cut makes from a window, up to the widest gap before end less the margin, or the latest clear gap with latest.
    static func cut(
        _ tokens: [Token], ending end: Double, after commit: Commit, latest: Bool = false
    ) -> Commit? {
        let kept = keep(tokens, after: commit)
        let words = kept.heard
        let real = words.indices.filter { !words[$0].key.isEmpty }
        var best: (index: Int, gap: Double)?
        for (previous, index) in zip(real, real.dropFirst())
        where words[previous].end <= end - forcedCutMargin {
            let gap = words[index].start - words[previous].end
            if gap > (best?.gap ?? 0.08) || (latest && gap >= clearGap) {
                best = (index, gap)
            }
        }
        guard let best else { return nil }
        return self.commit(real[0]..<best.index, of: kept, after: commit)
    }

    // ADR 0002 D154
    static func forcedCut(_ tokens: [Token], ending end: Double, after commit: Commit) -> Commit {
        let kept = keep(tokens, after: commit)
        let ready = kept.heard.indices.filter { !kept.heard[$0].key.isEmpty }
            .prefix { kept.heard[$0].end <= end - forcedCutMargin }
        guard let first = ready.first, let last = ready.last else { return commit }
        return self.commit(first..<(last + 1), of: kept, after: commit)
    }

    // ADR 0002 D153
    /// The text of samples start..<total of a take joined to commit, heard in windows of at most windowSamples, with its words.
    static func hear(
        from start: Int, to total: Int, after commit: Commit,
        window hear: (Range<Int>) async throws -> [Token]
    ) async throws -> Heard {
        var commit = commit
        var start = max(0, start)
        while start + windowSamples < total {
            let tokens = try await hear(start..<(start + windowSamples))
            (commit, start) = goOn(from: start, after: commit, hearing: tokens)
        }
        let kept = keep(try await hear(start..<total), after: commit)
        let whole = self.commit(kept, after: commit, until: commit.until)
        return Heard(text: whole.text, words: heardWords(of: whole.heard))
    }

    // ADR 0002 D195
    static func goOn(
        from start: Int, after commit: Commit, hearing tokens: [Token]
    ) -> (commit: Commit, start: Int) {
        let startSeconds = Double(start) / sampleRate
        let endSeconds = Double(start + windowSamples) / sampleRate
        let next: Commit
        if let cut = cut(tokens, ending: endSeconds, after: commit, latest: true),
            cut.boundary - context > startSeconds
        {
            next = cut
        } else {
            next = forcedCut(tokens, ending: endSeconds, after: commit)
        }
        // ADR 0002 D36
        let last = next.boundary - context > startSeconds ? next.boundary : endSeconds
        return (next, max(start + 1, Int(((last - context) * sampleRate).rounded(.down))))
    }

    // ADR 0002 D152
    static func words(of tokens: [Token]) -> [Word] {
        var words: [Word] = []
        for token in tokens {
            if token.startsWord || words.isEmpty {
                words.append(
                    Word(
                        text: token.text, start: token.start, end: token.end,
                        confidence: token.confidence, isWord: token.startsWord,
                        alternatives: Word.alternatives(of: token, after: "")))
            } else {
                let last = words.count - 1
                // ADR 0002 D193
                if token.isSpelled,
                    token.confidence < words[last].confidence
                        || !Token.spells(words[last].text)
                {
                    words[last].alternatives = Word.alternatives(
                        of: token, after: words[last].text)
                    words[last].confidence = token.confidence
                }
                words[last].text += token.text
                words[last].end = token.end
            }
        }
        return words
    }

    // ADR 0002 D192
    static func heardWords(of tokens: [Token]) -> [HeardWord] {
        heardWords(of: words(of: tokens))
    }

    private static func heardWords(of words: [Word]) -> [HeardWord] {
        words.map { word in
            HeardWord(
                text: word.text.trimmingCharacters(in: .whitespaces), start: word.start,
                end: word.end, confidence: word.confidence, alternatives: word.alternatives)
        }
        .filter { !$0.text.isEmpty }
    }

    private static func match(_ commit: Commit, in words: [Word]) -> Int? {
        let distance = { (index: Int) in abs(words[index].start - commit.boundary) }
        for count in stride(from: min(3, commit.tail.count), through: 1, by: -1) {
            let reach = count == 1 ? reachOneWord : Self.reach
            let matches = words.indices.dropFirst(count - 1).filter { last in
                distance(last) <= reach
                    && words[(last + 1 - count)...last].map(\.key).elementsEqual(
                        commit.tail.suffix(count))
            }
            if let nearest = matches.min(by: { distance($0) < distance($1) }) { return nearest }
        }
        return nil
    }
}
