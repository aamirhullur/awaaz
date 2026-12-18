import Foundation

// ADR 0008 D136
struct SaidWords {
    struct Said {
        let word: String
        let fragment: Bool
        let endsSentence: Bool
        let setOff: Bool

        init?(_ raw: Substring) {
            let text = raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            let isWordy = { (character: Character) in character.isLetter || character.isNumber }
            guard let first = text.firstIndex(where: isWordy),
                let last = text.lastIndex(where: isWordy)
            else { return nil }
            let tail = text[text.index(after: last)...]
            word = String(text[first...last])
            fragment = tail.first == "-"
            endsSentence = tail.contains { ".?!".contains($0) }
            setOff = tail.contains { ",.?!;:".contains($0) }
        }
    }

    static let fillers: Set<String> = ["um", "uh", "er", "erm", "ah", "hmm", "mm", "uhm"]

    static let cues: [[String]] = [
        ["no"], ["sorry"], ["i", "mean"], ["actually"], ["wait"], ["rather"], ["or", "rather"],
        ["scratch", "that"], ["i", "meant"],
    ]

    static let openers: [[String]] = [
        ["so"], ["well"], ["okay"], ["ok"], ["alright"], ["all", "right"],
    ]

    static let asides: [[String]] = [["you", "know"], ["i", "mean"]]

    static let counted: [[String]] = [
        ["one", "first"], ["two", "second"], ["three", "third"], ["four", "fourth"],
        ["five", "fifth"], ["six", "sixth"], ["seven", "seventh"], ["eight", "eighth"],
        ["nine", "ninth"], ["ten", "tenth"],
    ]

    static let longestRun = 10

    let said: [Said]
    let words: [String]
    let kept: [String]
    let lineMarkers: [Int: Int]

    init(write: String, input: String) {
        said = input.split(whereSeparator: \.isWhitespace).compactMap(Said.init)
        words = said.map(\.word)
        var kept: [String] = []
        var lineMarkers: [Int: Int] = [:]
        let lines = write.split(whereSeparator: \.isNewline).map {
            $0.split(whereSeparator: \.isWhitespace)
        }
        let markers = lines.compactMap { $0.first.flatMap(Self.marker) }
        let numbered = !markers.isEmpty && markers == Array(1...markers.count)
        for line in lines {
            var raws = line[...]
            let marker = numbered ? raws.first.flatMap(Self.marker) : nil
            if marker != nil { raws = raws.dropFirst() }
            let lineWords = raws.compactMap(Said.init).map(\.word)
            if let marker, !lineWords.isEmpty { lineMarkers[kept.count] = marker }
            kept += lineWords
        }
        self.kept = kept
        self.lineMarkers = lineMarkers
    }

    static func keeps(_ write: String, from input: String) -> Bool {
        SaidWords(write: write, input: input).aligns()
    }

    private static func marker(_ raw: Substring) -> Int? {
        (try? #/(\d+)[.)]/#.wholeMatch(in: raw)).flatMap { Int($0.output.1) }
    }

    func aligns() -> Bool {
        let n = said.count
        let m = kept.count
        let width = m + 1
        let lead = leadingOpeners()
        let free = said.indices.map { freeDeletions(at: $0, lead: lead) }
        let repaired = said.indices.map { corrections(at: $0) }
        var ok = [Bool](repeating: false, count: (n + 1) * width)
        ok[n * width + m] = true
        func aligned(_ i: Int, _ j: Int) -> Bool { ok[i * width + j] }
        func keptNext(_ end: Int, _ j: Int) -> Bool {
            end < n && j < m && words[end] == kept[j] && aligned(end + 1, j + 1)
        }
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in 0...m {
                let restart =
                    j < m && words[i].count < kept[j].count && kept[j].hasPrefix(words[i])
                let cues = lineMarkers[j].map { listCues(at: i, for: $0) } ?? []
                let value =
                    keptNext(i, j) || free[i].contains { aligned(i + $0, j) }
                    || (restart && aligned(i + 1, j))
                    || repaired[i].contains { keptNext(i + $0, j) }
                    || cues.contains { keptNext(i + $0, j) }
                ok[i * width + j] = value
            }
        }
        return ok[0]
    }

    private func phrase(_ run: [String], at index: Int) -> Bool {
        words[index...].starts(with: run)
    }

    private func leadingOpeners() -> Int {
        let units = Self.openers + Self.fillers.map { [$0] }
        var end = 0
        while let unit = units.first(where: { phrase($0, at: end) }) {
            end += unit.count
        }
        return end
    }

    private func freeDeletions(at index: Int, lead: Int) -> [Int] {
        var lengths: [Int] = []
        if Self.fillers.contains(words[index]) || said[index].fragment { lengths.append(1) }
        for length in 1...Self.longestRun where index + 2 * length <= words.count {
            if words[index..<index + length] == words[index + length..<index + 2 * length] {
                lengths.append(length)
            }
        }
        for opener in Self.openers where phrase(opener, at: index) {
            if index + opener.count <= lead { lengths.append(opener.count) }
        }
        for aside in Self.asides where phrase(aside, at: index) {
            let end = index + aside.count
            let before = index == 0 || said[index - 1].setOff
            let after = end == said.count || said[end - 1].setOff
            if before && after { lengths.append(aside.count) }
        }
        return lengths
    }

    private func corrections(at index: Int) -> [Int] {
        var lengths: [Int] = []
        var saysSomething = false
        for end in index..<min(index + Self.longestRun, said.count) {
            saysSomething = saysSomething || !Self.fillers.contains(words[end])
            if said[end].endsSentence { break }
            guard saysSomething else { continue }
            for cue in Self.cues where phrase(cue, at: end + 1) {
                lengths.append(end + 1 + cue.count - index)
            }
        }
        return lengths
    }

    private func listCues(at index: Int, for marker: Int) -> [Int] {
        var forms: Set<String> = [String(marker)]
        if Self.counted.indices.contains(marker - 1) { forms.formUnion(Self.counted[marker - 1]) }
        var lengths: [Int] = []
        if forms.contains(words[index]) { lengths.append(1) }
        if words[index] == "number", index + 1 < words.count, forms.contains(words[index + 1]) {
            lengths.append(2)
        }
        return lengths
    }
}
