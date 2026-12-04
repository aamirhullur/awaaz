import Foundation

// ADR 0002 D163
/// The rules of the rolling pass, which hears a long take whole as it goes instead of all at once at the release.
public enum RollingPass {
    // ADR 0002 D162
    /// Samples the offline encoder decodes in one run: 187 frames of 80 ms, 14.96 s.
    public static let windowSamples = 239_360
    static let sampleRate = 16_000.0
    /// `windowSamples` in seconds.
    public static let window = Double(windowSamples) / sampleRate
    // ADR 0002 D161
    /// How far a word's emission moves between two windows, in seconds.
    public static let jitter: Double = 0.12
    // ADR 0002 D160
    static let reachOneWord: Double = 0.5
    static let reach: Double = 1.0
    // ADR 0002 D159
    /// Seconds of uncommitted take before a pass hears it and commits up to a gap between words.
    public static let cutAfter: Double = 12
    /// Seconds before a pass that found no gap to cut at is tried again.
    public static let cutRetry: Double = 2
    // ADR 0002 D158
    /// At a cut, words that ended this close to the window's end stay uncommitted.
    public static let forcedCutMargin: Double = 2
    /// Seconds of committed speech a window hears again before its first kept word, at least.
    public static let context: Double = 2

    /// One token of a window: text starts with a space when it begins a word; start and end are seconds into the take; confidence is the engine's, 0 to 1.
    public struct Token: Sendable, Equatable {
        public let text: String
        public let start: Double
        public let end: Double
        public let confidence: Float

        public init(text: String, start: Double, end: Double, confidence: Float = 1) {
            self.text = text
            self.start = start
            self.end = end
            self.confidence = confidence
        }

        var startsWord: Bool { text.hasPrefix(" ") && !isPunctuation }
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
        var isWord = true
        var key: String { isWord ? Self.key(of: text) : "" }

        static func key(of text: String) -> String {
            text.lowercased().filter(\.isLetter)
        }

        var punctuation: String {
            String(text.reversed().prefix { Token.punctuation.contains($0) }.reversed())
        }
    }

    /// What the take has committed so far, and how the next window finds where to go on.
    public struct Commit: Sendable, Equatable {
        public var text: String
        /// Seconds into the take the committed words reach; the audio before it is heard again only as context.
        public var until: Double
        /// When the last committed word was emitted.
        public var boundary: Double
        /// The last committed words, by their letters, for finding them in the next window.
        public var tail: [String]

        public init(text: String = "", until: Double = 0, boundary: Double = 0, tail: [String] = [])
        {
            self.text = text
            self.until = until
            self.boundary = boundary
            self.tail = tail
        }
    }

    /// What a window adds after the commit.
    public struct Kept: Sendable, Equatable {
        public var words: String
        /// The punctuation the window put after the last committed word, nil when it heard no committed word.
        public var punctuation: String?
        /// When the last kept word was emitted, nil when none was.
        public var lastStart: Double?
        public var keys: [String]
    }

    // ADR 0002 D177
    /// Where a window ending at end starts: window back, or further when the uncommitted stretch and its context need more.
    public static func windowStart(ending end: Double, after commit: Commit) -> Double {
        max(0, min(end - window, commit.boundary - context))
    }

    // ADR 0002 D157
    /// The window's words after the committed ones, found by the last committed words' text, else by time.
    public static func keep(_ tokens: [Token], after commit: Commit) -> Kept {
        let words = words(of: tokens)
        let first = firstKept(in: words, after: commit)
        let kept = words[first...]
        return Kept(
            words: kept.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines),
            punctuation: first == 0 ? nil : words[first - 1].punctuation,
            lastStart: kept.last?.start, keys: kept.map(\.key).filter { !$0.isEmpty })
    }

    static func firstKept(
        in words: [Word], after commit: Commit, oneWordStartsBefore: Double = .infinity
    ) -> Int {
        if commit.text.isEmpty, commit.tail.isEmpty { return 0 }
        if let matched = match(commit, in: words, oneWordStartsBefore: oneWordStartsBefore) {
            return matched + 1
        }
        return words.firstIndex { !$0.key.isEmpty && $0.start > commit.boundary + jitter }
            ?? words.count
    }

    /// The commit after a window's `kept` words, heard up to `until`.
    public static func commit(_ kept: Kept, after commit: Commit, until: Double) -> Commit {
        Commit(
            text: join(commit.text, punctuation: kept.punctuation, kept.words), until: until,
            boundary: kept.lastStart ?? commit.boundary,
            tail: Array((commit.tail + kept.keys).suffix(3)))
    }

    // ADR 0002 D156
    /// committed with words after it; the later window's punctuation after the committed words wins.
    public static func join(_ committed: String, punctuation: String?, _ words: String) -> String {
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
    public static func cut(
        _ tokens: [Token], ending end: Double, after commit: Commit, latest: Bool = false
    ) -> Commit? {
        let all = words(of: tokens)
        let kept = keep(tokens, after: commit)
        return cutRange(all, first: firstKept(in: all, after: commit), ending: end, latest: latest)
            .map { committing(all[$0], punctuation: kept.punctuation, after: commit) }
    }

    // ADR 0002 D155
    static let clearGap = 0.2

    static func cutRange(_ all: [Word], first: Int, ending end: Double, latest: Bool) -> Range<Int>?
    {
        let keptIndices = all.indices.filter { $0 >= first && !all[$0].key.isEmpty }
        guard keptIndices.count >= 2 else { return nil }
        let lastEnd = end - forcedCutMargin
        var best: (index: Int, gap: Double)?
        for (previous, index) in zip(keptIndices, keptIndices.dropFirst())
        where all[previous].end <= lastEnd {
            let gap = all[index].start - all[previous].end
            if gap > (best?.gap ?? 0.08) || (latest && gap >= clearGap) {
                best = (index, gap)
            }
        }
        guard let best else { return nil }
        return keptIndices[0]..<best.index
    }

    // ADR 0002 D154
    static func forcedCut(_ tokens: [Token], ending end: Double, after commit: Commit) -> Commit {
        let all = words(of: tokens)
        let kept = keep(tokens, after: commit)
        guard
            let range = forcedRange(
                all, first: firstKept(in: all, after: commit), ending: end)
        else { return commit }
        return committing(all[range], punctuation: kept.punctuation, after: commit)
    }

    static func forcedRange(_ all: [Word], first: Int, ending end: Double) -> Range<Int>? {
        let committed = all.indices.filter { $0 >= first && !all[$0].key.isEmpty }
            .prefix { all[$0].end <= end - forcedCutMargin }
        guard let first = committed.first, let last = committed.last else { return nil }
        return first..<(last + 1)
    }

    private static func committing(
        _ words: ArraySlice<Word>, punctuation: String?, after commit: Commit
    ) -> Commit {
        let partial = Kept(
            words: words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines),
            punctuation: punctuation, lastStart: words.last?.start,
            keys: words.map(\.key).filter { !$0.isEmpty })
        return self.commit(partial, after: commit, until: words.last?.end ?? commit.until)
    }

    // ADR 0002 D153
    /// The text of samples start..<total of a take joined to commit, heard in windows of at most windowSamples.
    public static func hear(
        from start: Int, to total: Int, after commit: Commit,
        window hear: (Range<Int>) async throws -> [Token]
    ) async throws -> String {
        var commit = commit
        var start = max(0, start)
        while true {
            let end = min(total, start + windowSamples)
            let tokens = try await hear(start..<end)
            if end >= total {
                let kept = keep(tokens, after: commit)
                return join(commit.text, punctuation: kept.punctuation, kept.words)
            }
            let startSeconds = Double(start) / sampleRate
            let endSeconds = Double(end) / sampleRate
            var next = commit
            if let cut = cut(tokens, ending: endSeconds, after: commit, latest: true),
                cut.boundary - context > startSeconds
            {
                next = cut
            } else {
                next = forcedCut(tokens, ending: endSeconds, after: commit)
            }
            commit = next
            // ADR 0002 D36
            let resume =
                commit.boundary - context > startSeconds
                ? commit.boundary - context : endSeconds - context
            start = max(start + 1, Int((resume * sampleRate).rounded(.down)))
        }
    }

    // ADR 0002 D152
    static func words(of tokens: [Token]) -> [Word] {
        var words: [Word] = []
        for token in tokens {
            if token.startsWord || words.isEmpty {
                words.append(
                    Word(
                        text: token.text, start: token.start, end: token.end,
                        confidence: token.confidence, isWord: token.startsWord))
            } else {
                words[words.count - 1].text += token.text
                words[words.count - 1].end = token.end
                words[words.count - 1].confidence = min(
                    words[words.count - 1].confidence, token.confidence)
            }
        }
        return words
    }

    static func match(
        _ commit: Commit, in words: [Word], oneWordStartsBefore: Double = .infinity
    ) -> Int? {
        for count in stride(from: min(3, commit.tail.count), through: 1, by: -1) {
            let tail = Array(commit.tail.suffix(count))
            let reach = count == 1 ? reachOneWord : reach
            var best: (index: Int, distance: Double)?
            for last in words.indices where last + 1 >= count {
                let run = words[(last + 1 - count)...last]
                guard run.map(\.key) == tail,
                    count > 1 || words[last].start < oneWordStartsBefore
                else { continue }
                let distance = abs(words[last].start - commit.boundary)
                if distance <= reach, distance < (best?.distance ?? .infinity) {
                    best = (last, distance)
                }
            }
            if let best { return best.index }
        }
        return nil
    }
}
