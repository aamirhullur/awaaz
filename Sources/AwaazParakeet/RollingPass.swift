import Foundation

/// The rules of the rolling pass, Unified's lab setting that hears a long take whole as it
/// goes instead of all at once at the release: every `cutAfter` seconds the last 15 s are
/// heard and the words up to a gap between words committed, so the release hears one encoder
/// window whatever the take's length. Pure, so they are tested without the models.
///
/// The offline encoder hears a fixed 15 s window for the same cost whatever it holds, so each
/// pass hears the last 15 s and keeps only the words after the last commit, with everything
/// before them as context. The next window finds the committed words again by their text, as
/// the seam between two windows is found, since a word's emission moves a frame or two
/// between windows: cut by time alone, "the" at a pause was kept by both (2026-10-08).
///
/// A take under `cutAfter` seconds is heard exactly as the whole-take pass hears it. Hearing
/// the take at every pause instead (one seam per phrase) was measured first, on 120 of
/// Real takes against Whisper large v3: 4.4 percent of words wrong to the whole-take pass's
/// 3.9, and no faster, since one window at the release costs the same whatever was heard
/// before; cutting every 12 s got 3.9 percent, the same words on every take under 12 s, and on
/// takes over 20 s a wait after the release of at most 202 ms to the whole-take pass's 349.
public enum RollingPass {
    /// Samples the offline encoder decodes in one run: 187 frames of 80 ms, 14.96 s. FluidAudio
    /// hears anything longer on a fixed grid whose last window can be a 2 s fragment with no
    /// context, and merges it in where it emitted more tokens. A rolling window of 15.0 s, 640
    /// samples over, did exactly that: "what the response should have been", heard right by the
    /// full window, was pasted as "what the this one should have been", the fragment's words
    /// (2026-10-22). So no slice handed to the pass is ever longer than this, and the copy of
    /// that pass, `WholeUnifiedEngine`, refuses one that is.
    public static let windowSamples = 239_360
    static let sampleRate = 16_000.0
    /// `windowSamples` in seconds.
    public static let window = Double(windowSamples) / sampleRate
    /// How far a word's emission moves between two windows, a frame or two; when the committed
    /// words are not found in the next window by their text, its words are kept from this
    /// long after the last committed word's start.
    public static let jitter: Double = 0.12
    /// How far from where it was committed the last committed word is looked for in the next
    /// window, by its text, with one word and with more.
    static let reachOneWord: Double = 0.5
    static let reach: Double = 1.0
    /// Seconds of uncommitted take before a pass hears it and commits up to a gap between
    /// words, so the next window still holds every uncommitted word with context.
    public static let cutAfter: Double = 12
    /// Seconds before a pass that found no gap to cut at is tried again.
    public static let cutRetry: Double = 2
    /// At a cut, words that ended this close to the window's end stay uncommitted: they were
    /// heard with too little after them.
    public static let forcedCutMargin: Double = 2
    /// Seconds of committed speech a window hears again before its first kept word, at least.
    public static let context: Double = 2

    /// One token of a window, as the offline pass emits it: `text` starts with a space when it
    /// begins a word; `start` and `end` are seconds into the take.
    public struct Token: Sendable, Equatable {
        public let text: String
        public let start: Double
        public let end: Double

        public init(text: String, start: Double, end: Double) {
            self.text = text
            self.start = start
            self.end = end
        }

        var startsWord: Bool { text.hasPrefix(" ") && !isPunctuation }
        var isPunctuation: Bool {
            let bare = text.trimmingCharacters(in: .whitespaces)
            return !bare.isEmpty && bare.allSatisfy { Self.punctuation.contains($0) }
        }
        static let punctuation: Set<Character> = [".", ",", "!", "?", ";", ":"]
    }

    /// A word of a window: its tokens' text with the punctuation after it, when it was
    /// emitted, and its letters alone for finding it again in another window.
    struct Word {
        var text: String
        let start: Double
        var end: Double
        /// False for the pieces before a window's first word start: no word of their own.
        var isWord = true
        var key: String { isWord ? Self.key(of: text) : "" }

        static func key(of text: String) -> String {
            text.lowercased().filter(\.isLetter)
        }

        /// The punctuation the word carries, "" when none.
        var punctuation: String {
            String(text.reversed().prefix { Token.punctuation.contains($0) }.reversed())
        }
    }

    /// What the take has committed so far, and how the next window finds where to go on.
    public struct Commit: Sendable, Equatable {
        public var text: String
        /// Seconds into the take the committed words reach; the audio before it is heard again
        /// only as context.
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
        /// The punctuation the window put after the last committed word, nil when it heard no
        /// committed word.
        public var punctuation: String?
        /// When the last kept word was emitted, nil when none was.
        public var lastStart: Double?
        public var keys: [String]
    }

    /// Where a window ending at `end` starts: `window` back, or further when the uncommitted
    /// stretch and its context need more (`hear` then hears it in more than one window).
    public static func windowStart(ending end: Double, after commit: Commit) -> Double {
        max(0, min(end - window, commit.boundary - context))
    }

    /// The window's words after the committed ones: found by the last committed words' text
    /// near where they were committed, as the seam between two windows is found, or failing
    /// that by time, from `jitter` after the last committed word's emission.
    public static func keep(_ tokens: [Token], after commit: Commit) -> Kept {
        let words = words(of: tokens)
        let first: Int
        if commit.text.isEmpty, commit.tail.isEmpty {
            // Nothing committed: every word is new, one that starts the take included.
            first = 0
        } else if let matched = match(commit, in: words) {
            first = matched + 1
        } else {
            first =
                words.firstIndex { !$0.key.isEmpty && $0.start > commit.boundary + jitter }
                ?? words.count
        }
        let kept = words[first...]
        return Kept(
            words: kept.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines),
            punctuation: first == 0 ? nil : words[first - 1].punctuation,
            lastStart: kept.last?.start, keys: kept.map(\.key).filter { !$0.isEmpty })
    }

    /// The commit after a window's `kept` words, heard up to `until`.
    public static func commit(_ kept: Kept, after commit: Commit, until: Double) -> Commit {
        Commit(
            text: join(commit.text, punctuation: kept.punctuation, kept.words), until: until,
            boundary: kept.lastStart ?? commit.boundary,
            tail: Array((commit.tail + kept.keys).suffix(3)))
    }

    /// `committed` with `words` after it. The window that heard `words` heard the committed
    /// words before them with what followed, so its punctuation after them wins when it has
    /// any; a sentence's first word is capitalised.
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

    /// The commit a cut makes from a window: every word after the committed ones up to the
    /// widest gap between words whose earlier word ended before `end` less the margin. Nil
    /// when no two words leave a gap to cut at.
    /// With `latest`, the latest gap of at least `clearGap` instead, so a window commits as much
    /// as it can and the next hears on from late in it.
    public static func cut(
        _ tokens: [Token], ending end: Double, after commit: Commit, latest: Bool = false
    ) -> Commit? {
        cutWords(
            words(of: tokens), kept: keep(tokens, after: commit), ending: end, after: commit,
            latest: latest)
    }

    /// A gap between words a cut takes over a wider one earlier, with `latest`.
    static let clearGap = 0.2

    private static func cutWords(
        _ all: [Word], kept: Kept, ending end: Double, after commit: Commit, latest: Bool
    ) -> Commit? {
        // The kept words are the last `kept.keys.count` real words of the window.
        let real = all.indices.filter { !all[$0].key.isEmpty }
        let keptIndices = real.suffix(kept.keys.count)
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
        let committed = all[keptIndices.first!..<best.index]
        let partial = Kept(
            words: committed.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines),
            punctuation: kept.punctuation, lastStart: committed.last?.start,
            keys: committed.map(\.key).filter { !$0.isEmpty })
        return self.commit(partial, after: commit, until: all[best.index - 1].end)
    }

    /// The commit of every word after the committed ones that ended `forcedCutMargin` before
    /// `end`, for a window with no gap between them to cut at; `commit` itself when none did.
    static func forcedCut(_ tokens: [Token], ending end: Double, after commit: Commit) -> Commit {
        let all = words(of: tokens)
        let kept = keep(tokens, after: commit)
        let real = all.indices.filter { !all[$0].key.isEmpty }
        let committed = real.suffix(kept.keys.count).prefix { all[$0].end <= end - forcedCutMargin }
        guard let first = committed.first, let last = committed.last else { return commit }
        let words = all[first...last]
        let partial = Kept(
            words: words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines),
            punctuation: kept.punctuation, lastStart: words.last?.start,
            keys: words.map(\.key).filter { !$0.isEmpty })
        return self.commit(partial, after: commit, until: all[last].end)
    }

    /// The text of samples `start..<total` of a take joined to `commit`, heard in windows of
    /// at most `windowSamples`, each one encoder run, by `hear` (tokens in seconds into the
    /// take). Every window but the last commits its words up to a gap, as a rolling pass does,
    /// and the next starts `context` before the last committed word, so every word is heard
    /// with context and in one window, and none is a fragment.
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
            // A window that committed nothing past its own context carries only its last
            // stretch, where any word it left uncommitted is.
            let resume =
                commit.boundary - context > startSeconds
                ? commit.boundary - context : endSeconds - context
            start = max(start + 1, Int((resume * sampleRate).rounded(.down)))
        }
    }

    /// The window's words: each starts at a word-start token and carries the tokens up to the
    /// next, punctuation included. Tokens before the first word start make a word with no
    /// letters, which is never kept.
    static func words(of tokens: [Token]) -> [Word] {
        var words: [Word] = []
        for token in tokens {
            if token.startsWord || words.isEmpty {
                words.append(
                    Word(
                        text: token.text, start: token.start, end: token.end,
                        isWord: token.startsWord))
            } else {
                words[words.count - 1].text += token.text
                words[words.count - 1].end = token.end
            }
        }
        return words
    }

    /// The index of the word that ends the committed tail in `words`: the longest run of the
    /// tail's last words found near the boundary, the nearest when several.
    static func match(_ commit: Commit, in words: [Word]) -> Int? {
        for count in stride(from: min(3, commit.tail.count), through: 1, by: -1) {
            let tail = Array(commit.tail.suffix(count))
            let reach = count == 1 ? reachOneWord : reach
            var best: (index: Int, distance: Double)?
            for last in words.indices where last + 1 >= count {
                let run = words[(last + 1 - count)...last]
                guard run.map(\.key) == tail else { continue }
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
