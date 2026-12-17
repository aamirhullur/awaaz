import AwaazCore
import AwaazSpeech
import Foundation
import Testing

@testable import AwaazParakeet

private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

private struct Spoken {
    let index: Int
    let text: String
    let start: Int
    let end: Int
    var placed: Int
    var placedEnd: Int
    var soft = false
}

private struct Span {
    let start: Int
    let end: Int

    func overlaps(_ start: Int, _ end: Int) -> Bool { start < self.end && self.start < end }
}

private struct Skip {
    let at: Int
    let reach: Int
    let length: Int

    var removed: Span { Span(start: at, end: at + length) }
    var unsent: Span { Span(start: at + reach, end: at + length) }
}

private struct Phrase {
    let start: Int
    let end: Int
    let opensAt: Int
    let endsAt: Int
}

private struct Script {
    static let rate = 16_000
    static let pad = 3_200
    static let padding = 4_800
    static let frame = 1_280
    static let vocabulary = ["go", "now", "the", "yes", "so", "and", "done.", "why?", "wow!"]
    static let shift = (TrackTake.jitter - 1) / 2

    var said: [Spoken] = []
    var phrases: [Phrase] = []
    var breaks: [Span] = []
    var skips: [Skip] = []
    var length = 0
    let seed: UInt64
    let shift: Int

    var unsent: [Span] { (breaks + skips.map(\.unsent)).sorted { $0.start < $1.start } }

    var expected: [Int] {
        let removed = breaks + skips.map(\.removed)
        return said.filter { word in !removed.contains { $0.overlaps(word.start, word.end) } }
            .map(\.index)
    }

    init(seed: UInt64, placing: TrackTakePropertyTests.Placing, shift: Int = Self.shift) {
        self.seed = seed
        self.shift = shift
        var rng = Seeded(state: seed)
        var at = Int.random(in: 4_000...40_000, using: &rng)
        var spans: [Span] = []
        var softAfter: Set<Int> = []
        var tied: Set<Int> = []
        let count = Int.random(in: 1...5, using: &rng)
        for index in 0..<count {
            let seconds =
                [0.4, 2.0, 8.0, 14.0, 20.0, 45.0, 80.0].randomElement(using: &rng)!
                * Double.random(in: 0.5...1, using: &rng)
            let dense = Int.random(in: 0..<4, using: &rng) == 0
            let first = said.count
            let begun = at
            while said.count == first || at - begun < Int(seconds * Double(Self.rate)) {
                let length =
                    Int.random(in: 0..<6, using: &rng) == 0
                    ? Self.frame : Int.random(in: 1_280...9_600, using: &rng)
                let text =
                    said.count > first && Int.random(in: 0..<4, using: &rng) == 0
                    ? said[said.count - 1].text : Self.vocabulary.randomElement(using: &rng)!
                if let last = said.last, said.count > first, last.end == at,
                    last.end - last.start == Self.frame, Bool.random(using: &rng)
                {
                    tied.insert(said.count)
                }
                said.append(
                    Spoken(
                        index: said.count, text: text, start: at, end: at + length, placed: at,
                        placedEnd: at + length))
                at += length
                switch Int.random(in: 0..<40, using: &rng) {
                case 0..<(dense ? 28 : 10): break
                case _ where dense: at += Int.random(in: 160...1_200, using: &rng)
                case 10..<24: at += Int.random(in: 160...1_600, using: &rng)
                case 24..<36: at += Int.random(in: 1_600...8_000, using: &rng)
                case 36..<39: at += Int.random(in: 8_000...9_000, using: &rng)
                default: at += Int.random(in: 16_000...208_000, using: &rng)
                }
            }
            let voiced = said[said.count - 1].end
            if index < count - 1, Int.random(in: 0..<3, using: &rng) == 0 {
                let end = voiced + Int.random(in: 1_600...6_400, using: &rng) + Self.pad
                spans.append(Span(start: said[first].start - Self.pad, end: end))
                let start = Int.random(
                    in: max(end - Self.pad, voiced + 1)...(end - 1),
                    using: &rng)
                said.append(
                    Spoken(
                        index: said.count, text: Self.vocabulary.randomElement(using: &rng)!,
                        start: start, end: end + Int.random(in: 160...1_600, using: &rng),
                        placed: start, placedEnd: 0, soft: true))
                said[said.count - 1].placedEnd = said[said.count - 1].end
                softAfter.insert(spans.count - 1)
                at = Int.random(
                    in: (end + 6_400)...(start + Self.pad + TrackTake.reach - shift), using: &rng)
            } else {
                spans.append(Span(start: said[first].start - Self.pad, end: voiced + Self.pad))
                at =
                    voiced
                    + (Bool.random(using: &rng)
                        ? Int.random(in: 9_600...12_800, using: &rng)
                        : Int.random(in: 9_600...48_000, using: &rng))
            }
        }
        length = at + Self.rate
        for (index, span) in spans.enumerated()
        where Int.random(in: 0..<3, using: &rng) == 0 && !softAfter.contains(index) {
            let at = Int.random(in: span.start...(span.end + 4_000), using: &rng)
            let next = index + 1 < spans.count ? spans[index + 1].start : length
            let length = Int.random(in: 4_800...48_000, using: &rng)
            let skip = Skip(
                at: at, reach: Int.random(in: 0...min(9_600, length), using: &rng), length: length)
            if skip.removed.end < next - Self.pad { skips.append(skip) }
        }
        for (index, (span, next)) in zip(spans, spans.dropFirst()).enumerated()
        where Int.random(in: 0..<3, using: &rng) == 0 && !softAfter.contains(index) {
            let from = span.end + 800
            let to = next.start - 800
            guard to - from >= 2_400,
                !skips.contains(where: { $0.removed.overlaps(from - Self.pad, to + Self.pad) })
            else { continue }
            let start = Int.random(in: from...(to - 2_400), using: &rng)
            breaks.append(
                Span(start: start, end: Int.random(in: (start + 2_400)...to, using: &rng)))
        }
        for span in spans {
            var start = span.start
            for skip in skips.filter({ $0.at < span.end && $0.removed.end > span.start }) {
                if skip.at > start {
                    phrases.append(
                        Phrase(start: start, end: skip.at, opensAt: start + 4_800, endsAt: .max))
                }
                start = max(start, skip.removed.end)
            }
            if start < span.end {
                let first = said.first { $0.start >= start && $0.end <= span.end }
                let voice = max(start, (first?.start ?? start + Self.pad) - Self.pad)
                phrases.append(
                    Phrase(
                        start: voice, end: span.end,
                        opensAt: voice + Self.pad + Int.random(in: 1_600...4_800, using: &rng),
                        endsAt: span.end + 6_400))
            }
        }
        if placing == .late {
            for index in said.indices where !said[index].soft {
                let word = said[index]
                let next = index + 1 < said.count ? said[index + 1].start : length
                let last = !spans.contains { $0.start <= word.start && next < $0.end }
                let latest = min(
                    next - 1,
                    last ? word.end + Self.pad + Self.padding - 1 - shift : word.end - 1)
                switch Int.random(in: 0..<3, using: &rng) {
                case 0: break
                case 1:
                    said[index].placed = Int.random(
                        in: word.start...min(word.end - 1, latest), using: &rng)
                default:
                    said[index].placed = Int.random(
                        in: (last ? word.end : word.start)...latest, using: &rng)
                }
                said[index].placedEnd = max(word.end, said[index].placed)
            }
        }
        for index in tied.sorted() {
            said[index].placed = said[index - 1].placed
            said[index].placedEnd = max(said[index].end, said[index].placed)
        }
    }

    func hear(_ window: TrackTake.Window) -> (piece: HeardPiece, said: [Int]) {
        let first = Int((window.start * Double(Self.rate)).rounded())
        let end = first + window.samples.count
        let seconds = Double(window.samples.count) / Double(Self.rate)
        var rng = Seeded(state: seed ^ UInt64(first) &* 0x2545_F491_4F6C_DD1D)
        var words: [HeardPiece.Word] = []
        var indices: [Int] = []
        var earliest = first
        for word in said where word.start >= first && word.end <= end {
            var moved = Seeded(state: seed ^ UInt64(first) &* 0x9E37 ^ UInt64(word.placed))
            let by = shift > 0 ? Int.random(in: -shift...shift, using: &moved) : 0
            let start = max(word.placed + by, earliest)
            earliest = start
            let misheard = word.start < first + 32_000 && Bool.random(using: &rng)
            words.append(
                HeardPiece.Word(
                    text: misheard ? word.text + "s" : word.text,
                    start: min(Double(start - first) / Double(Self.rate), seconds),
                    end: min(
                        Double(max(word.placedEnd + by, start) - first) / Double(Self.rate),
                        seconds),
                    confidence: 0.9))
            indices.append(word.index)
        }
        return (HeardPiece(words: words), indices)
    }
}

private struct Run {
    struct Given {
        let window: TrackTake.Window
        let kept: [TrackTake.Word]?
    }

    var take = TrackTake()
    var rng: Seeded
    var kept: [Int] = []
    var phantoms = 0
    var given: [Given] = []
    var inFlight: (window: TrackTake.Window, heard: HeardPiece, said: [Int])?
    var runaway = false
    let patience: Int
    let script: Script

    init(_ script: Script, seed: UInt64) {
        self.script = script
        rng = Seeded(state: seed ^ 0xA5A5_A5A5)
        patience = Int.random(in: 1...9, using: &rng)
    }

    mutating func deliver() {
        guard let (window, heard, said) = inFlight else { return }
        inFlight = nil
        let segment = take.heard(heard, in: window)
        given.append(Given(window: window, kept: segment?.words))
        guard let segment, !segment.words.isEmpty else { return }
        let first = Self.sample(window.start)
        let from = Self.sample(segment.start)
        let to = Self.sample(segment.end)
        let count = segment.words.count
        let distance = { (offset: Int) in
            segment.words.indices.reduce(0) { total, index in
                total
                    + abs(
                        first + Self.sample(heard.words[offset + index].start)
                            - Self.sample(segment.words[index].start))
            }
        }
        let offsets = (0..<max(heard.words.count - count + 1, 0)).filter { offset in
            segment.words.indices.allSatisfy { index in
                let word = heard.words[offset + index]
                let placed = first + Self.sample(word.start)
                return word.text.lowercased() == segment.words[index].text.lowercased()
                    && placed <= to
                    && Self.sample(segment.words[index].start) == max(placed, from)
            }
        }
        let offset = offsets.min { distance($0) < distance($1) }
        if let offset {
            kept += said[offset..<(offset + count)]
        } else {
            phantoms += count
        }
    }

    mutating func hear(finishing: Bool = false) {
        if inFlight != nil, finishing || Int.random(in: 0..<10, using: &rng) < patience {
            deliver()
        }
        guard finishing || Int.random(in: 0..<5, using: &rng) > 0 else { return }
        var asked = 0
        while inFlight == nil, let window = take.next {
            asked += 1
            guard asked < 500 else {
                runaway = true
                return
            }
            let heard = script.hear(window)
            inFlight = (window, heard.piece, heard.said)
            guard finishing || Int.random(in: 0..<10, using: &rng) < patience else { return }
            deliver()
        }
    }
    mutating func play() {
        let rate = Double(Script.rate)
        var added = 0
        var phrase = 0
        var open: Int?
        var skips = script.skips.sorted { $0.at < $1.at }
        let unsent = script.unsent
        while added < script.length {
            if let gap = unsent.first(where: { $0.start <= added && added < $0.end }) {
                added = gap.end
                continue
            }
            let stop = unsent.first { $0.start > added }?.start ?? script.length
            let chunk =
                Int.random(in: 0..<10, using: &rng) == 0
                ? Int.random(in: 24_000...80_000, using: &rng)
                : Int.random(in: 160...24_000, using: &rng)
            let next = min(stop, added + chunk)
            take.add([Float](repeating: 0, count: next - added), at: Double(added) / rate)
            added = next
            while true {
                let due = [
                    open.map { script.phrases[$0].endsAt },
                    phrase < script.phrases.count && open == nil
                        ? script.phrases[phrase].opensAt : nil,
                    skips.first.map { $0.at + $0.reach },
                ].compactMap { $0 }.filter { $0 <= added }.min()
                guard let due else { break }
                if let skip = skips.first, skip.at + skip.reach == due {
                    skips.removeFirst()
                    if let current = open, script.phrases[current].end <= skip.at {
                        take.end(at: Double(script.phrases[current].end) / rate)
                        open = nil
                    }
                    if open == nil, phrase < script.phrases.count,
                        script.phrases[phrase].start < skip.at
                    {
                        take.open(at: Double(script.phrases[phrase].start) / rate)
                        open = phrase
                        phrase += 1
                    }
                    take.cut(at: Double(skip.at) / rate)
                    if let current = open, script.phrases[current].end <= skip.at { open = nil }
                } else if let current = open, script.phrases[current].endsAt == due {
                    take.end(at: Double(script.phrases[current].end) / rate)
                    open = nil
                } else {
                    take.open(at: Double(script.phrases[phrase].start) / rate)
                    open = phrase
                    phrase += 1
                }
            }
            hear()
        }
        if let current = open { take.end(at: Double(script.phrases[current].end) / rate) }
        hear(finishing: true)
    }

    func report(_ indices: [Int]) -> String {
        indices.prefix(2).map { index in
            let word = script.said[index]
            let windows = given.filter {
                let first = Int(($0.window.start * Double(Script.rate)).rounded())
                return first < word.end && word.start < first + $0.window.samples.count
            }
            .map { given in
                "\(given.window.kind) \(Self.time(given.window.start))-\(Self.time(given.window.end))"
                    + " kept \(given.kept.map { $0.map { Self.time($0.start) }.joined(separator: " ") } ?? "stale")"
            }
            return
                "\(word.text) \(Self.time(word.start))-\(Self.time(word.end)) placed \(Self.time(word.placed)) in "
                + windows.joined(separator: "; ")
        }
        .joined(separator: " | ")
    }

    static func sample(_ seconds: Double) -> Int { Int((seconds * Double(Script.rate)).rounded()) }
    static func time(_ samples: Int) -> String { time(Double(samples) / Double(Script.rate)) }
    static func time(_ seconds: Double) -> String { String(format: "%.4f", seconds) }
}

@Suite struct TrackTakePropertyTests {
    enum Placing: String, CaseIterable, CustomTestStringConvertible {
        case exact
        case late

        var testDescription: String { rawValue }
    }

    static let seeds: ClosedRange<UInt64> =
        1...(ProcessInfo.processInfo.environment["AWAAZ_TAKE_SEEDS"].flatMap(UInt64.init) ?? 300)

    // ADR 0002 D188
    @Test(arguments: Placing.allCases)
    func everyWordSaidIsKeptOnceWhateverTheChunksPausesSkipsAndRepeats(placing: Placing) {
        var failures: [String] = []
        for seed in Self.seeds {
            let script = Script(seed: seed, placing: placing)
            var run = Run(script, seed: seed)
            run.play()
            let found = run.kept
            let expected = script.expected
            var counts: [Int: Int] = [:]
            for index in found { counts[index, default: 0] += 1 }
            let lost = expected.filter { counts[$0] == nil }
            let doubled = counts.filter { $0.value > 1 }.keys.sorted()
            let extra = Set(found).subtracting(expected).sorted()
            let ordered = zip(found, found.dropFirst()).allSatisfy { $0 < $1 }
            guard
                !lost.isEmpty || !doubled.isEmpty || !extra.isEmpty || run.phantoms > 0
                    || !ordered || run.runaway
            else { continue }
            var parts = ["seed \(seed):"]
            if !lost.isEmpty { parts.append("lost \(lost.count) [\(run.report(lost))]") }
            if !doubled.isEmpty {
                parts.append("doubled \(doubled.count) [\(run.report(doubled))]")
            }
            if !extra.isEmpty { parts.append("extra \(extra.count) [\(run.report(extra))]") }
            if run.phantoms > 0 { parts.append("\(run.phantoms) kept at no word's place") }
            if !ordered { parts.append("out of order") }
            if run.runaway { parts.append("next never ran dry") }
            failures.append(parts.joined(separator: " "))
        }
        #expect(
            failures.isEmpty,
            "\(failures.count) of \(Self.seeds.count) seeds lost or doubled a word:\n\(failures.joined(separator: "\n"))"
        )
    }
}
