import AwaazSpeech
import Foundation

// ADR 0002 D185
/// The take rules for one track of a meeting, heard as one long dictation take that never releases: a phrase's end stands in for the release, every word is kept once by where the engine placed it, and a long phrase commits up to a gap between words every 12 s, as the rolling pass does.
public struct TrackTake: Sendable {
    /// The rate its samples are at, mono.
    public static let sampleRate = RollingPass.sampleRate
    // ADR 0002 D186
    static let padding = sample(at: UnifiedRecognizer.wholeTakeSilence)
    static let endWindow = RollingPass.windowSamples - padding
    // ADR 0002 D185
    static let lookback = sample(at: RollingPass.context)
    static let margin = sample(at: RollingPass.forcedCutMargin)
    static let cutAfter = sample(at: RollingPass.cutAfter)
    static let cutRetry = sample(at: RollingPass.cutRetry)
    static let leastGap = sample(at: 0.08)
    static let clearGap = sample(at: RollingPass.clearGap)
    // ADR 0003 D196
    static let longestFill = sample(at: 0.1)
    // ADR 0002 D187
    static let cutsKept = 16

    /// A stretch of the track for the engine to hear, at most one encoder run long.
    public struct Window: Sendable, Equatable {
        /// What hearing it decides.
        public enum Kind: Sendable, Equatable {
            /// A commit up to a gap between words while the phrase goes on.
            case rolling
            /// A part of a phrase too long for one window, committed up to a gap or, with none, up to the margin.
            case part
            /// The last of an ended phrase: every word after the commit turns final.
            case last
        }

        /// The number of the phrase it hears.
        public let phrase: Int
        /// What hearing it decides.
        public let kind: Kind
        /// The track's samples from `start` on.
        public let samples: [Float]
        let first: Int
        let held: Int
        let cuts: Int

        /// Seconds from the meeting's start to its first sample.
        public var start: Double { TrackTake.time(of: first) }
        /// Seconds from the meeting's start to its end.
        public var end: Double { TrackTake.time(of: first + samples.count) }
    }

    /// A word made final, its times in seconds from the meeting's start.
    public struct Word: Sendable, Equatable {
        public let text: String
        public let start: Double
        public let end: Double

        /// Creates a word.
        public init(text: String, start: Double, end: Double) {
            self.text = text
            self.start = start
            self.end = end
        }
    }

    /// A stretch of one phrase that turned final together and its words, kept as one line when it has any.
    public struct Segment: Sendable, Equatable {
        public let phrase: Int
        /// Seconds from the meeting's start: where the phrase or its last commit left off.
        public let start: Double
        public let end: Double
        public let words: [Word]

        /// The words with a space between each.
        public var text: String { words.map(\.text).joined(separator: " ") }
    }

    private struct Run {
        var start: Int
        var samples: [Float]

        var end: Int { start + samples.count }
    }

    private struct Phrase {
        let id: Int
        let start: Int
        var end: Int?
        var done: Int
        var triedAt: Int?
    }

    private struct Placed {
        let text: String
        let start: Int
        let end: Int
    }

    private var runs: [Run] = []
    private var broken = true
    private var phrases: [Phrase] = []
    private var committed = 0
    private var lastText = ""
    private var made = 0
    private var cutsMade = 0
    private var recentCuts: [Int] = []

    /// Creates a take with no audio.
    public init() {}

    /// Seconds of audio held.
    public var seconds: Double {
        Self.time(of: runs.reduce(0) { $0 + $1.samples.count })
    }

    /// Whether no phrase is open or waits to be heard.
    public var isEmpty: Bool { phrases.isEmpty }

    /// The earliest time not final yet: where the oldest unfinished phrase's words not yet committed start; nil when every phrase is final.
    public var unsettled: Double? {
        phrases.first.map { Self.time(of: $0.done) }
    }

    /// Adds the track's samples from `start` seconds on: a gap up to `longestFill` is heard as silence, a longer one starts the next phrase with no context before it, and samples before the last ones added are dropped.
    public mutating func add(_ samples: [Float], at start: Double) {
        var samples = samples
        var first = Self.sample(at: start)
        if !broken, let last = runs.indices.last {
            let end = runs[last].end
            if first < end {
                let overlap = min(samples.count, end - first)
                samples.removeFirst(overlap)
                first += overlap
            }
            guard !samples.isEmpty else { return }
            if first - end <= Self.longestFill {
                runs[last].samples += [Float](repeating: 0, count: first - end) + samples
                trim()
                return
            }
        }
        guard !samples.isEmpty else { return }
        if let end = runs.last?.end {
            close(at: end)
        }
        runs.append(Run(start: first, samples: samples))
        // ADR 0002 D188
        committed = min(committed, first)
        broken = false
        trim()
    }

    /// Opens a phrase whose audio starts at `start` seconds and returns its number, unique in the take.
    @discardableResult
    public mutating func open(at start: Double) -> Int {
        end(at: start)
        made += 1
        let first = Self.sample(at: start)
        phrases.append(Phrase(id: made, start: first, done: first))
        return made
    }

    /// Ends the open phrase at `end` seconds, after its last voice.
    public mutating func end(at end: Double) {
        close(at: Self.sample(at: end))
    }

    // ADR 0002 D187
    /// Drops the audio from `time` seconds on, as a skip does when it reaches back: a phrase that started there is forgotten, one open across it ends there, and the next phrase is heard with no context before it.
    public mutating func cut(at time: Double) {
        let at = Self.sample(at: time)
        cutsMade += 1
        recentCuts = Array((recentCuts + [at]).suffix(Self.cutsKept))
        while let last = runs.last, last.start >= at {
            runs.removeLast()
        }
        if let last = runs.indices.last, runs[last].end > at {
            runs[last].samples.removeLast(runs[last].end - at)
        }
        broken = true
        phrases.removeAll { $0.start >= at }
        for index in phrases.indices where phrases[index].end.map({ $0 > at }) ?? true {
            phrases[index].end = at
        }
        trim()
    }

    // ADR 0002 D185
    /// The next window to hear: the oldest phrase's end once it ended, else a rolling commit once 12 s of it are not final; nil when none is due.
    public var next: Window? {
        guard let phrase = phrases.first else { return nil }
        guard let run = audio(of: phrase) else {
            guard phrase.end != nil else { return nil }
            return Window(
                phrase: phrase.id, kind: .last, samples: [], first: phrase.start,
                held: phrase.start, cuts: cutsMade)
        }
        let first = start(of: phrase, in: run)
        if let end = phrase.end {
            let last = min(end, first + Self.endWindow)
            return window(
                phrase, kind: last >= end ? .last : .part, in: run, from: first, to: last,
                held: runs.last?.end ?? last)
        }
        let newest = run.end
        guard newest - keptFrom(phrase) >= Self.cutAfter,
            phrase.triedAt.map({ newest - $0 >= Self.cutRetry }) ?? true
        else { return nil }
        let last = min(newest, first + RollingPass.windowSamples)
        return window(
            phrase, kind: last < newest ? .part : .rolling, in: run, from: first, to: last,
            held: newest)
    }

    /// Takes what the engine heard in `window`, as `next` gave it, and returns the stretch of the phrase that turned final with its words, which can be none; nil when nothing turned final.
    public mutating func heard(_ heard: HeardPiece, in window: Window) -> Segment? {
        guard !isStale(window), let phrase = phrases.first, phrase.id == window.phrase else {
            return nil
        }
        // ADR 0002 D188
        let from = keptFrom(phrase)
        let words = heard.words.compactMap { word -> Placed? in
            let text = word.text.trimmingCharacters(in: .whitespaces)
            let start = window.first + Self.sample(at: word.start)
            guard !text.isEmpty, start >= from else { return nil }
            return Placed(
                text: text, start: start, end: max(window.first + Self.sample(at: word.end), start))
        }
        let limit = window.first + window.samples.count - Self.margin
        let kept: Int
        let reached: Int
        switch window.kind {
        case .rolling:
            phrases[0].triedAt = window.held
            guard let gap = Self.widestGap(in: words, endingBy: limit) else { return nil }
            kept = gap
            reached = Self.between(words[gap - 1], words[gap])
        case .part:
            let ready = words.prefix { $0.end <= limit }.count
            kept =
                Self.latestClearGap(in: words, upTo: ready).flatMap {
                    Self.between(words[$0 - 1], words[$0]) - Self.lookback > window.first
                        ? $0 : nil
                } ?? ready
            if kept < words.count {
                reached =
                    kept > 0
                    ? Self.between(words[kept - 1], words[kept])
                    : max(min(limit, words[kept].start), from + 1)
            } else {
                reached = max(limit, (words.last?.start ?? limit) + 1)
            }
        case .last:
            kept = words.count
            reached = through(phrase)
        }
        let to = window.kind == .last ? max(phrase.end ?? reached, phrase.done) : reached
        let segment = segment(Array(words.prefix(kept)), of: phrase, from: phrase.done, to: to)
        committed = max(committed, reached)
        if window.kind == .last {
            phrases.removeFirst()
        } else {
            phrases[0].done = to
        }
        trim()
        return segment
    }

    /// Gives up on `window` when the engine failed it, and returns the seconds of the phrase lost: a rolling commit is tried again later, an ended phrase's words not yet final are lost.
    public mutating func drop(_ window: Window) -> Double {
        guard !isStale(window), let phrase = phrases.first, phrase.id == window.phrase else {
            return 0
        }
        guard window.kind != .rolling, let end = phrase.end else {
            phrases[0].triedAt = window.held
            return 0
        }
        return forget(phrase, ending: end)
    }

    /// Drops the oldest unfinished phrase unheard, or the open phrase's audio older than one window, to hold less audio; returns the seconds of speech lost, nil when nothing could go.
    public mutating func dropOldest() -> Double? {
        guard let phrase = phrases.first else { return nil }
        if let end = phrase.end {
            return forget(phrase, ending: end)
        }
        guard let newest = runs.last?.end else { return nil }
        let from = keptFrom(phrase)
        let kept = newest - RollingPass.windowSamples
        guard kept > from else { return nil }
        phrases[0].done = kept
        committed = max(committed, kept)
        trim()
        return Self.time(of: kept - from)
    }

    private mutating func close(at end: Int) {
        guard let last = phrases.indices.last, phrases[last].end == nil else { return }
        phrases[last].end = max(end, phrases[last].start)
    }

    private mutating func forget(_ phrase: Phrase, ending end: Int) -> Double {
        phrases.removeFirst()
        let lost = end - keptFrom(phrase)
        committed = max(committed, through(phrase))
        trim()
        return Self.time(of: max(lost, 0))
    }

    private func keptFrom(_ phrase: Phrase) -> Int {
        max(committed, phrase.start)
    }

    // ADR 0002 D188
    private func through(_ phrase: Phrase) -> Int {
        let end = phrase.end ?? phrase.start
        let own = runs.lastIndex { $0.start <= phrase.start } ?? 0
        let next = runs.indices.contains(own + 1) ? runs[own + 1].start : .max
        return min(end + Self.padding, next)
    }

    private func audio(of phrase: Phrase) -> Run? {
        runs.last { $0.start <= phrase.start } ?? runs.first
    }

    private func start(of phrase: Phrase, in run: Run) -> Int {
        min(max(run.start, keptFrom(phrase) - Self.lookback), run.end)
    }

    private func window(
        _ phrase: Phrase, kind: Window.Kind, in run: Run, from first: Int, to last: Int, held: Int
    ) -> Window {
        let from = min(max(first - run.start, 0), run.samples.count)
        let to = min(max(last - run.start, from), run.samples.count)
        return Window(
            phrase: phrase.id, kind: kind, samples: Array(run.samples[from..<to]),
            first: run.start + from, held: held, cuts: cutsMade)
    }

    // ADR 0002 D185
    private static func widestGap(in words: [Placed], endingBy limit: Int) -> Int? {
        var best: (index: Int, gap: Int)?
        for index in words.indices.dropFirst() where words[index - 1].end <= limit {
            let gap = words[index].start - words[index - 1].end
            if gap > best?.gap ?? leastGap {
                best = (index, gap)
            }
        }
        return best?.index
    }

    private static func latestClearGap(in words: [Placed], upTo ready: Int) -> Int? {
        (1..<max(min(ready + 1, words.count), 1)).last {
            words[$0].start - words[$0 - 1].end >= clearGap
        }
    }

    private static func between(_ kept: Placed, _ next: Placed) -> Int {
        max(kept.start + 1, min((kept.end + next.start + 1) / 2, next.start))
    }

    // ADR 0002 D187
    private func isStale(_ window: Window) -> Bool {
        let since = cutsMade - window.cuts
        guard since > 0 else { return false }
        guard since <= recentCuts.count else { return true }
        return recentCuts.suffix(since).contains { $0 < window.first + window.samples.count }
    }

    // ADR 0002 D156
    private mutating func segment(
        _ words: [Placed], of phrase: Phrase, from start: Int, to end: Int
    ) -> Segment? {
        var made = words.map { word in
            let from = min(max(word.start, start), end)
            return Word(
                text: word.text, start: Self.time(of: from),
                end: Self.time(of: min(max(word.end, from), end)))
        }
        guard let first = made.first else {
            return end > start
                ? Segment(
                    phrase: phrase.id, start: Self.time(of: start), end: Self.time(of: end),
                    words: [])
                : nil
        }
        if let mark = lastText.last, ".!?".contains(mark), let letter = first.text.first,
            letter.isLowercase
        {
            made[0] = Word(
                text: letter.uppercased() + first.text.dropFirst(), start: first.start,
                end: first.end)
        }
        lastText = made[made.count - 1].text
        return Segment(
            phrase: phrase.id, start: Self.time(of: start), end: Self.time(of: max(end, start)),
            words: made)
    }

    private mutating func trim() {
        guard let newest = runs.last?.end else { return }
        let keep: Int
        if let phrase = phrases.first, let run = audio(of: phrase) {
            keep = start(of: phrase, in: run)
        } else {
            keep = newest - RollingPass.windowSamples
        }
        runs.removeAll { $0.end < keep }
        guard let first = runs.indices.first, keep - runs[first].start >= Int(Self.sampleRate)
        else { return }
        let dropped = keep - runs[first].start
        runs[first].samples.removeFirst(dropped)
        runs[first].start += dropped
    }

    static func sample(at seconds: Double) -> Int {
        Int((seconds * sampleRate).rounded())
    }

    static func time(of sample: Int) -> Double {
        Double(sample) / sampleRate
    }
}
