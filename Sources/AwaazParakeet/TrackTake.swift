import AwaazSpeech
import Foundation

// ADR 0002 D185
/// The take rules for one track of a meeting, heard as one long dictation take that never releases: a phrase's end stands in for the release, so what is not final yet is heard in one window with what came before it as context, and a long phrase commits up to a gap between words every 12 s, as the rolling pass does.
public struct TrackTake: Sendable {
    /// The rate its samples are at, mono.
    public static let sampleRate = RollingPass.sampleRate
    // ADR 0002 D186
    static let endWindow = RollingPass.window - UnifiedRecognizer.wholeTakeSilence
    // ADR 0003 D196
    static let longestFill = Int((0.1 * sampleRate).rounded())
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
        /// Seconds from the meeting's start to its first sample.
        public let start: Double
        /// The track's samples from `start` on.
        public let samples: [Float]
        let held: Double
        let cuts: Int

        /// Seconds from the meeting's start to its end.
        public var end: Double { start + Double(samples.count) / TrackTake.sampleRate }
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
        var start: Double
        var samples: [Float]

        var end: Double { start + Double(samples.count) / TrackTake.sampleRate }
    }

    private struct Phrase {
        let id: Int
        var start: Double
        var end: Double?
        var resume: Double?
        var triedAt = -Double.infinity
    }

    private var runs: [Run] = []
    private var broken = true
    private var phrases: [Phrase] = []
    private var commit = RollingPass.Commit(until: -.infinity, boundary: -.infinity)
    private var made = 0
    private var cutsMade = 0
    private var recentCuts: [Double] = []

    /// Creates a take with no audio.
    public init() {}

    /// Seconds of audio held.
    public var seconds: Double {
        runs.reduce(0) { $0 + Double($1.samples.count) } / Self.sampleRate
    }

    /// Whether no phrase is open or waits to be heard.
    public var isEmpty: Bool { phrases.isEmpty }

    /// The earliest time not final yet: where the oldest unfinished phrase's words not yet committed start; nil when every phrase is final.
    public var unsettled: Double? {
        phrases.first.map { max($0.start, commit.until) }
    }

    /// Adds the track's samples from `start` seconds on: a gap up to `longestFill` is heard as silence, a longer one starts the next phrase with no context before it, and samples before the last ones added are dropped.
    public mutating func add(_ samples: [Float], at start: Double) {
        var samples = samples
        var start = start
        if !broken, let last = runs.indices.last {
            let end = runs[last].end
            if start < end {
                let overlap = min(samples.count, Int(((end - start) * Self.sampleRate).rounded()))
                samples.removeFirst(overlap)
                start += Double(overlap) / Self.sampleRate
            }
            guard !samples.isEmpty else { return }
            let gap = Int(((start - end) * Self.sampleRate).rounded())
            if gap <= Self.longestFill {
                runs[last].samples += [Float](repeating: 0, count: max(gap, 0)) + samples
                trim()
                return
            }
        }
        guard !samples.isEmpty else { return }
        if let end = runs.last?.end {
            self.end(at: end)
        }
        runs.append(Run(start: start, samples: samples))
        broken = false
        trim()
    }

    /// Opens a phrase whose audio starts at `start` seconds and returns its number, unique in the take.
    @discardableResult
    public mutating func open(at start: Double) -> Int {
        end(at: start)
        made += 1
        phrases.append(Phrase(id: made, start: max(start, runs.last?.start ?? start)))
        return made
    }

    /// Ends the open phrase at `end` seconds, after its last voice.
    public mutating func end(at end: Double) {
        guard let last = phrases.indices.last, phrases[last].end == nil else { return }
        phrases[last].end = max(end, phrases[last].start)
    }

    // ADR 0002 D187
    /// Drops the audio from `time` seconds on, as a skip does when it reaches back: a phrase that started there is forgotten, one open across it ends there, and the next phrase is heard with no context before it.
    public mutating func cut(at time: Double) {
        cutsMade += 1
        recentCuts = Array((recentCuts + [time]).suffix(Self.cutsKept))
        while let last = runs.last, last.start >= time {
            runs.removeLast()
        }
        if let last = runs.indices.last, runs[last].end > time {
            let kept = Int(((time - runs[last].start) * Self.sampleRate).rounded())
            runs[last].samples.removeLast(runs[last].samples.count - max(kept, 0))
        }
        broken = true
        phrases.removeAll { $0.start >= time }
        for index in phrases.indices where phrases[index].end.map({ $0 > time }) ?? true {
            phrases[index].end = time
        }
        trim()
    }

    /// The next window to hear: the oldest phrase's end once it ended, else a rolling commit once 12 s of it are not final; nil when none is due.
    public var next: Window? {
        guard let phrase = phrases.first else { return nil }
        let start = windowStart(of: phrase)
        if let end = phrase.end {
            let last = min(end, start + Self.endWindow)
            return window(
                phrase, kind: last >= end ? .last : .part, from: start, to: last,
                held: runs.last?.end ?? last)
        }
        // ADR 0002 D185
        guard let newest = runs.last?.end,
            newest - max(phrase.start, commit.until) >= RollingPass.cutAfter,
            newest - phrase.triedAt >= RollingPass.cutRetry
        else { return nil }
        let last = min(newest, start + RollingPass.window)
        return window(
            phrase, kind: last < newest ? .part : .rolling, from: start, to: last, held: newest)
    }

    /// Takes what the engine heard in `window`, as `next` gave it, and returns the stretch of the phrase that turned final with its words, which can be none; nil when nothing turned final.
    public mutating func heard(_ heard: HeardPiece, in window: Window) -> Segment? {
        guard !isStale(window), let phrase = phrases.first, phrase.id == window.phrase else {
            return nil
        }
        // ADR 0002 D186
        let lastSample = window.kind == .last ? window.end : -Double.infinity
        // ADR 0002 D188
        let tokens = heard.words.map {
            RollingPass.Token(
                text: " " + $0.text, start: window.start + $0.start, end: window.start + $0.end,
                confidence: $0.confidence)
        }
        .filter { token in
            token.start >= phrase.start
                && ((phrase.end.map { token.start < $0 } ?? true) || token.start <= lastSample)
        }
        let fresh = commit.until <= phrase.start
        let basis =
            fresh ? RollingPass.Commit(until: phrase.start, boundary: phrase.start) : commit
        let all = RollingPass.words(of: tokens)
        let first = RollingPass.firstKept(in: all, after: basis, oneWordStartsBefore: basis.until)
        let committed: Range<Int>?
        switch window.kind {
        case .rolling:
            phrases[0].triedAt = window.held
            committed = RollingPass.cutRange(all, first: first, ending: window.end, latest: false)
        case .part:
            if let cut = RollingPass.cutRange(all, first: first, ending: window.end, latest: true),
                all[cut.upperBound - 1].start - RollingPass.context > window.start
            {
                committed = cut
            } else {
                committed = RollingPass.forcedRange(all, first: first, ending: window.end)
            }
        case .last:
            committed = first < all.count ? first..<all.count : nil
        }
        let words = committed.map { Array(all[$0]) } ?? []
        var until = window.kind == .last ? phrase.end ?? window.end : words.last?.end ?? basis.until
        let boundary = words.last?.start ?? basis.boundary
        if window.kind == .part {
            // ADR 0002 D36
            let resume = max(
                window.start + 1 / Self.sampleRate,
                !words.isEmpty && boundary - RollingPass.context > window.start
                    ? boundary - RollingPass.context : window.end - RollingPass.context)
            phrases[0].resume = resume
            if words.isEmpty {
                until = max(until, resume)
            }
        }
        let segment = segment(
            words, of: phrase, from: fresh ? phrase.start : basis.until, to: until)
        commit = RollingPass.Commit(
            text: String(
                [commit.text, segment?.text ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                    .suffix(80)),
            until: max(until, commit.until), boundary: boundary,
            tail: Array((basis.tail + words.map(\.key).filter { !$0.isEmpty }).suffix(3)))
        if window.kind == .last {
            phrases.removeFirst()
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
        phrases.removeFirst()
        let lost = end - max(phrase.start, commit.until)
        commit.until = max(commit.until, end)
        trim()
        return max(lost, 0)
    }

    /// Drops the oldest unfinished phrase unheard, or the open phrase's audio older than one window, to hold less audio; returns the seconds of speech lost, nil when nothing could go.
    public mutating func dropOldest() -> Double? {
        guard let phrase = phrases.first else { return nil }
        if let end = phrase.end {
            phrases.removeFirst()
            let lost = end - max(phrase.start, commit.until)
            commit.until = max(commit.until, end)
            trim()
            return max(lost, 0)
        }
        guard let newest = runs.last?.end else { return nil }
        let from = max(phrase.start, commit.until)
        let kept = newest - RollingPass.window
        guard kept > from else { return nil }
        phrases[0].start = kept
        commit.until = max(commit.until, kept)
        trim()
        return kept - from
    }

    // ADR 0002 D185
    private func windowStart(of phrase: Phrase) -> Double {
        let need = commit.until > phrase.start ? commit.boundary : phrase.start
        let start = max(need - RollingPass.context, phrase.resume ?? -.infinity)
        let run = runs.last { $0.start <= phrase.start } ?? runs.first
        return max(start, run?.start ?? start)
    }

    private func window(
        _ phrase: Phrase, kind: Window.Kind, from start: Double, to end: Double, held: Double
    ) -> Window {
        guard let run = runs.last(where: { $0.start <= max(start, phrase.start) }) ?? runs.first
        else {
            return Window(
                phrase: phrase.id, kind: kind, start: start, samples: [], held: held,
                cuts: cutsMade)
        }
        let first = min(
            max(Int(((start - run.start) * Self.sampleRate).rounded()), 0), run.samples.count)
        let count = max(Int(((end - start) * Self.sampleRate).rounded()), 0)
        let last = min(first + count, run.samples.count)
        return Window(
            phrase: phrase.id, kind: kind, start: run.start + Double(first) / Self.sampleRate,
            samples: Array(run.samples[first..<last]), held: held, cuts: cutsMade)
    }

    // ADR 0002 D187
    private func isStale(_ window: Window) -> Bool {
        let since = cutsMade - window.cuts
        guard since > 0 else { return false }
        guard since <= recentCuts.count else { return true }
        return recentCuts.suffix(since).contains { $0 < window.end }
    }

    // ADR 0002 D156
    private func segment(
        _ words: [RollingPass.Word], of phrase: Phrase, from start: Double, to end: Double
    ) -> Segment? {
        var made = words.compactMap { word -> Word? in
            let text = word.text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            let from = min(max(word.start, start), end)
            return Word(text: text, start: from, end: min(max(word.end, from), end))
        }
        guard let first = made.first else {
            return end > start ? Segment(phrase: phrase.id, start: start, end: end, words: []) : nil
        }
        if let mark = commit.text.last, ".!?".contains(mark), let letter = first.text.first,
            letter.isLowercase
        {
            made[0] = Word(
                text: letter.uppercased() + first.text.dropFirst(), start: first.start,
                end: first.end)
        }
        return Segment(phrase: phrase.id, start: start, end: max(end, start), words: made)
    }

    private mutating func trim() {
        guard let newest = runs.last?.end else { return }
        let keep: Double
        if let phrase = phrases.first {
            keep = windowStart(of: phrase)
        } else {
            keep = newest - RollingPass.window
        }
        runs.removeAll { $0.end <= keep }
        guard let first = runs.indices.first, keep - runs[first].start >= 1 else { return }
        let dropped = Int(((keep - runs[first].start) * Self.sampleRate).rounded(.down))
        runs[first].samples.removeFirst(dropped)
        runs[first].start += Double(dropped) / Self.sampleRate
    }
}
