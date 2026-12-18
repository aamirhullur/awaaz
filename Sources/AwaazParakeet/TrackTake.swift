import AwaazAudio
import AwaazCore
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
    // ADR 0002 D188
    static let jitter = sample(at: RollingPass.jitter)
    static let commitGap = 2 * jitter
    static let reach = sample(at: PhraseRule.pause)
    static let anchors = 3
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

    private struct Seam {
        let at: Int
        let words: [Placed]
        let kept: Int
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
    private var seam: Seam?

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

    /// Seconds of phrase audio not final yet, the open phrase's included.
    public var unheard: Double {
        guard let newest = runs.last?.end else { return 0 }
        return Self.time(
            of: phrases.reduce(0) { total, phrase in
                total + max(0, (phrase.end ?? newest) - notFinal(phrase))
            })
    }

    /// Whether a window is due to be heard, as `next` would give one.
    public var isDue: Bool { plan != nil }

    /// The numbers of the phrases not final yet, oldest first.
    public var phraseNumbers: [Int] { phrases.map(\.id) }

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

    // ADR 0002 D185
    /// Ends the track: the open phrase ends at the last sample added, or at its start when none was, and an ended phrase whose end is past it is heard with the audio there is.
    public mutating func finish() {
        close(at: runs.last?.end ?? 0)
        broken = true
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
        plan.map { plan in
            guard let run = plan.run else {
                return Window(
                    phrase: plan.phrase.id, kind: plan.kind, samples: [], first: plan.first,
                    held: plan.held, cuts: cutsMade)
            }
            let window = window(
                plan.phrase, kind: plan.kind, in: run, from: plan.first, to: plan.last,
                held: plan.held)
            assert(
                plan.kind == .last || !window.samples.isEmpty,
                "only a phrase's last window can hold no audio")
            return window
        }
    }

    private var plan:
        (phrase: Phrase, kind: Window.Kind, run: Run?, first: Int, last: Int, held: Int)?
    {
        guard let phrase = phrases.first else { return nil }
        guard let run = audio(of: phrase) else {
            guard phrase.end != nil else { return nil }
            return (phrase, .last, nil, phrase.start, phrase.start, phrase.start)
        }
        let first = start(of: phrase, in: run)
        if let end = phrase.end {
            let last = min(end, first + Self.endWindow)
            guard last <= run.end || isClosed(run) else { return nil }
            let isLast = last >= end || (isClosed(run) && last >= run.end)
            return (phrase, isLast ? .last : .part, run, first, last, runs.last?.end ?? last)
        }
        let newest = run.end
        guard newest - notFinal(phrase) >= Self.cutAfter,
            phrase.triedAt.map({ newest - $0 >= Self.cutRetry }) ?? true
        else { return nil }
        let last = min(newest, first + RollingPass.windowSamples)
        let isPart = last < newest || newest - notFinal(phrase) >= Self.cutAfter + Self.cutRetry
        return (phrase, isPart ? .part : .rolling, run, first, last, newest)
    }

    /// Takes what the engine heard in `window`, as `next` gave it, and returns the stretch of the phrase that turned final with its words, which can be none; nil when nothing turned final.
    public mutating func heard(_ heard: HeardPiece, in window: Window) -> Segment? {
        guard !isStale(window), let phrase = phrases.first, phrase.id == window.phrase else {
            return nil
        }
        // ADR 0002 D188
        let from = keptFrom(phrase)
        let placed = heard.words.compactMap { word -> Placed? in
            let text = word.text.trimmingCharacters(in: .whitespaces)
            let start = window.first + Self.sample(at: word.start)
            guard !text.isEmpty else { return nil }
            return Placed(
                text: text, start: start, end: max(window.first + Self.sample(at: word.end), start))
        }
        let words = Array(placed[firstNew(in: placed, from: from, heardFrom: window.first)...])
        let windowEnd = window.first + window.samples.count
        let limit = windowEnd - Self.margin
        let ready = words.prefix { $0.end <= limit }.count
        let middle = (notFinal(phrase) + windowEnd) / 2
        var kept: Int
        let reached: Int
        switch window.kind {
        case .rolling:
            phrases[0].triedAt = window.held
            guard
                let gap = Self.gapToCommit(
                    in: words, upTo: ready, endingAfter: middle, latest: false)
            else { return nil }
            kept = gap
            reached = Self.between(words[gap - 1], words[gap])
        case .part:
            let movesOn = { (gap: Int) in
                Self.between(words[gap - 1], words[gap]) - Self.lookback > window.first
            }
            if let gap = Self.gapToCommit(
                in: words, upTo: ready, endingAfter: middle, latest: true, where: movesOn)
            {
                kept = gap
            } else if ready == words.count {
                kept = ready
            } else if let gap = Self.spreadGap(in: words, upTo: ready, where: movesOn) {
                kept = gap
            } else {
                kept = Self.unsplit(words, keeping: ready)
            }
            if kept == 0, let first = words.first, first.start < from + Self.jitter {
                kept = 1
                while kept < words.count, words[kept].start <= words[kept - 1].start {
                    kept += 1
                }
            }
            if kept == words.count {
                reached = words.last.map { max(limit, $0.start + Self.jitter + 1) } ?? limit
            } else if kept > 0 {
                reached = Self.between(words[kept - 1], words[kept])
            } else {
                reached = max(min(limit, words[0].start - Self.jitter), from + 1)
            }
        case .last:
            kept = words.count
            reached =
                words.last.map {
                    $0.end < windowEnd
                        ? min($0.end + Self.jitter, through(phrase)) : through(phrase)
                } ?? from
        }
        let to = max(window.kind == .last ? windowEnd : reached, phrase.done)
        let segment = segment(Array(words.prefix(kept)), of: phrase, from: phrase.done, to: to)
        committed = max(committed, reached)
        seam = Seam(
            at: committed,
            words: words.prefix(kept).suffix(Self.anchors)
                + words.dropFirst(kept).prefix(Self.anchors),
            kept: min(kept, Self.anchors), end: windowEnd)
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

    // ADR 0017 D2
    /// Drops the oldest unfinished phrases unheard, or the open phrase's audio older than one window, until the take holds at most `seconds` of audio or nothing more can go; returns the seconds of speech lost.
    public mutating func hold(atMost seconds: Double) -> Double {
        var lost = 0.0
        while self.seconds > seconds {
            let held = self.seconds
            guard let dropped = dropOldest(), self.seconds < held else { break }
            lost += dropped
        }
        return lost
    }

    private mutating func dropOldest() -> Double? {
        guard let phrase = phrases.first else { return nil }
        if let end = phrase.end {
            return forget(phrase, ending: end)
        }
        guard let newest = runs.last?.end else { return nil }
        let from = notFinal(phrase)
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

    // ADR 0002 D188
    private func firstNew(in placed: [Placed], from: Int, heardFrom first: Int) -> Int {
        let byPlace = placed.firstIndex { $0.start >= from } ?? placed.count
        guard let seam, seam.at == from, first < seam.end else { return byPlace }
        let pairs = Self.align(seam, placed)
        let paired =
            pairs.last { $0.seam < seam.kept }.map { pair in
                placed[(pair.placed + 1)...].firstIndex { $0.start != placed[pair.placed].start }
                    ?? placed.count
            } ?? min(pairs.first?.placed ?? byPlace, byPlace)
        let low = placed.firstIndex { $0.start > from - Self.jitter } ?? placed.count
        let high = placed.firstIndex { $0.start >= from + Self.jitter } ?? placed.count
        return min(max(paired, low), high)
    }

    // ADR 0002 D188
    private static func align(_ seam: Seam, _ placed: [Placed]) -> [(seam: Int, placed: Int)] {
        struct Score: Comparable {
            var count = 0
            var off = 0

            static func < (lhs: Score, rhs: Score) -> Bool {
                (lhs.count, -lhs.off) < (rhs.count, -rhs.off)
            }
        }
        let paired = { (best: Score, old: Placed, new: Placed) -> Score? in
            let off = abs(new.start - old.start)
            let reach = old.start >= seam.end ? padding + jitter : jitter
            guard new.start - old.start < reach, old.start - new.start < jitter else { return nil }
            return Score(count: best.count + 1, off: best.off + off)
        }
        var best = Array(
            repeating: Array(repeating: Score(), count: placed.count + 1),
            count: seam.words.count + 1)
        for old in seam.words.indices.reversed() {
            for new in placed.indices.reversed() {
                let skipped = max(best[old + 1][new], best[old][new + 1])
                best[old][new] =
                    paired(best[old + 1][new + 1], seam.words[old], placed[new]).map {
                        max($0, skipped)
                    } ?? skipped
            }
        }
        var pairs: [(seam: Int, placed: Int)] = []
        var old = 0
        var new = 0
        while old < seam.words.count, new < placed.count {
            if paired(best[old + 1][new + 1], seam.words[old], placed[new]) == best[old][new] {
                pairs.append((old, new))
                old += 1
                new += 1
            } else if best[old + 1][new] == best[old][new] {
                old += 1
            } else {
                new += 1
            }
        }
        return pairs
    }

    private mutating func forget(_ phrase: Phrase, ending end: Int) -> Double {
        phrases.removeFirst()
        let lost = end - notFinal(phrase)
        committed = max(committed, through(phrase))
        trim()
        return Self.time(of: max(lost, 0))
    }

    // ADR 0002 D188
    private func keptFrom(_ phrase: Phrase) -> Int {
        max(committed, phrase.start - Self.reach, audio(of: phrase)?.start ?? phrase.start)
    }

    private func notFinal(_ phrase: Phrase) -> Int {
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

    // ADR 0002 D185
    private func start(of phrase: Phrase, in run: Run) -> Int {
        min(max(run.start, notFinal(phrase) - Self.lookback), run.end)
    }

    private func isClosed(_ run: Run) -> Bool {
        broken || runs.last?.start != run.start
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
    private static func gapToCommit(
        in words: [Placed], upTo ready: Int, endingAfter middle: Int, latest: Bool,
        where allowed: (Int) -> Bool = { _ in true }
    ) -> Int? {
        let gaps = gaps(in: words, upTo: ready).filter {
            words[$0].start - words[$0 - 1].end >= commitGap && allowed($0)
        }
        let late = gaps.filter { words[$0 - 1].end >= middle }
        let ended = late.last { endsSentence(words[$0 - 1].text) }
        return ended
            ?? (latest ? gaps.last : widest(of: late, in: words) ?? widest(of: gaps, in: words))
    }

    // ADR 0002 D185
    private static func endsSentence(_ text: String) -> Bool {
        text.last { !"\"')]}".contains($0) }.map { ".?!".contains($0) } ?? false
    }

    private static func spreadGap(
        in words: [Placed], upTo ready: Int, where allowed: (Int) -> Bool
    ) -> Int? {
        let spread = { (gap: Int) in words[gap].start - words[gap - 1].start }
        let gaps = gaps(in: words, upTo: ready).filter { spread($0) > 0 && allowed($0) }
        return gaps.last { spread($0) > commitGap }
            ?? gaps.reversed().max { spread($0) < spread($1) }
    }

    private static func gaps(in words: [Placed], upTo ready: Int) -> Range<Int> {
        1..<max(min(ready + 1, words.count), 1)
    }

    private static func widest(of gaps: [Int], in words: [Placed]) -> Int? {
        gaps.max {
            words[$0].start - words[$0 - 1].end < words[$1].start - words[$1 - 1].end
        }
    }

    private static func unsplit(_ words: [Placed], keeping count: Int) -> Int {
        var count = count
        while count > 0, count < words.count, words[count].start <= words[count - 1].start {
            count -= 1
        }
        return count
    }

    // ADR 0002 D188
    private static func between(_ kept: Placed, _ next: Placed) -> Int {
        let low = kept.start + jitter + 1
        let high = next.start - jitter
        guard low <= high else { return max(kept.start + 1, (kept.start + next.start + 1) / 2) }
        return min(max((kept.end + next.start + 1) / 2, low), high)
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
        if Self.endsSentence(lastText), let letter = first.text.first, letter.isLowercase {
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
