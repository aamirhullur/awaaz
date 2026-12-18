import Foundation

// ADR 0008 D136
struct SaidWords {
    struct Said {
        let word: String
        let fragment: Bool
        let endsSentence: Bool
        let setOff: Bool
        let joined: Bool

        static func all(_ raw: Substring) -> [Said] {
            let text = raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            let isWordy = { (character: Character) in character.isLetter || character.isNumber }
            guard let first = text.firstIndex(where: isWordy),
                let last = text.lastIndex(where: isWordy)
            else { return [] }
            let tail = text[text.index(after: last)...]
            let parts = text[first...last].split(separator: "-").map(String.init)
            return parts.indices.map { index in
                let isLast = index == parts.count - 1
                return Said(
                    word: parts[index], fragment: isLast && tail.first == "-",
                    endsSentence: isLast && tail.contains { ".?!".contains($0) },
                    setOff: isLast && tail.contains { ",.?!;:".contains($0) }, joined: !isLast)
            }
        }
    }

    struct Correction {
        let length: Int
        let run: Range<Int>
    }

    static let fillers: Set<String> = ["um", "uh", "er", "erm", "ah", "hmm", "mm", "uhm"]

    static let cues: [[String]] = [
        ["no"], ["sorry"], ["i", "mean"], ["actually"], ["wait"], ["rather"], ["or", "rather"],
        ["scratch", "that"], ["i", "meant"],
    ]

    static let openers: [[String]] = [
        ["so"], ["well"], ["okay"], ["ok"], ["alright"], ["all", "right"],
    ]

    static let cueWords = Set(cues.filter { $0.count == 1 }.map { $0[0] })

    static let numberWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
        "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred", "thousand", "million", "billion", "half", "quarter", "dozen", "couple", "noon",
        "midnight",
    ]

    static let answers: Set<String> = [
        "yes", "yeah", "yep", "yup", "nope", "okay", "ok", "sure", "maybe", "perhaps", "probably",
        "fine", "right", "done", "thanks",
    ]

    static let asides: [[String]] = [["you", "know"], ["i", "mean"]]

    static let counted: [[String]] = [
        ["one", "first", "firstly"], ["two", "second", "secondly"], ["three", "third", "thirdly"],
        ["four", "fourth", "fourthly"], ["five", "fifth", "fifthly"], ["six", "sixth"],
        ["seven", "seventh"], ["eight", "eighth"], ["nine", "ninth"], ["ten", "tenth"],
    ]

    static let longestRun = 10

    let said: [Said]
    let words: [String]
    let kept: [String]
    let lineMarkers: [Int: Int]

    init(write: String, input: String) {
        said = input.split(whereSeparator: \.isWhitespace).flatMap(Said.all)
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
            let lineWords = raws.flatMap(Said.all).map(\.word)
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
                let cues = lineMarkers[j].map { listCues(at: i, for: $0) } ?? []
                let value =
                    keptNext(i, j) || free[i].contains { aligned(i + $0, j) }
                    || repaired[i].contains { keptNext(i + $0.length, j) && repairs($0, at: j) }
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
        var end = 0
        while end < words.count {
            if Self.fillers.contains(words[end]) {
                end += 1
                continue
            }
            guard let opener = Self.openers.first(where: { phrase($0, at: end) }),
                !said[end + opener.count - 1].joined,
                opener == ["so"] || said[end + opener.count - 1].setOff
            else { break }
            end += opener.count
        }
        return end
    }

    private func freeDeletions(at index: Int, lead: Int) -> [Int] {
        var lengths: [Int] = []
        if Self.fillers.contains(words[index]) || said[index].fragment { lengths.append(1) }
        for length in 1...Self.longestRun where index + 2 * length <= words.count {
            if words[index..<index + length] == words[index + length..<index + 2 * length],
                !said[index..<index + length].contains(where: { $0.setOff || $0.joined }),
                !words[index..<index + length].allSatisfy(Self.isNumber),
                !words[index..<index + length].contains(where: ProtectedTokens.isNegation)
            {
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

    private func corrections(at index: Int) -> [Correction] {
        var lengths: [Correction] = []
        var saysSomething = false
        for end in index..<min(index + Self.longestRun, said.count) {
            if ProtectedTokens.isNegation(words[end]) || said[end].endsSentence { break }
            saysSomething = saysSomething || !Self.fillers.contains(words[end])
            guard saysSomething, said[end].setOff else { continue }
            for cue in Self.cues where phrase(cue, at: end + 1) {
                guard cue != ["no"] || said[end + 1].setOff else { continue }
                var after = end + 1 + cue.count
                lengths.append(Correction(length: after - index, run: index..<end + 1))
                while after < words.count, Self.fillers.contains(words[after]) {
                    after += 1
                    lengths.append(Correction(length: after - index, run: index..<end + 1))
                }
            }
        }
        return lengths
    }

    private func repairs(_ correction: Correction, at start: Int) -> Bool {
        var content = correction.run.map { words[$0] }.filter { !Self.fillers.contains($0) }
        while content.count > 1, let last = content.last, Self.cueWords.contains(last) {
            content.removeLast()
        }
        if content.count == 1, Self.answers.contains(content[0]) { return false }
        let repair = Array(kept[start..<min(start + content.count + 1, kept.count)])
        if content.count > 1, !Self.restates(content, in: repair) { return false }
        guard content.contains(where: Self.isNumber) else { return true }
        return repair.contains(where: Self.isNumber)
    }

    static func restates(_ run: [String], in repair: [String]) -> Bool {
        var previous = Array(0...repair.count)
        for (row, word) in run.enumerated() {
            var current = [row + 1] + Array(repeating: 0, count: repair.count)
            for column in repair.indices {
                current[column + 1] = min(
                    previous[column + 1] + 1, current[column] + 1,
                    previous[column] + (word == repair[column] ? 0 : 1))
            }
            previous = current
        }
        return previous.indices.contains { length in
            previous[length] <= 1 && (length >= run.count || run.first == repair.first)
        }
    }

    static func isNumber(_ word: String) -> Bool {
        word.contains(where: \.isNumber) || numberWords.contains(word)
            || counted.contains { $0.dropFirst().contains(word) }
    }

    private func listCues(at index: Int, for marker: Int) -> [Int] {
        let names = Self.counted.indices.contains(marker - 1) ? Self.counted[marker - 1] : []
        let counts = Set([String(marker)] + names.prefix(1))
        let ordinals = Set(names.dropFirst())
        var lengths: [Int] = []
        if ordinals.contains(words[index]) || (counts.contains(words[index]) && said[index].setOff)
        {
            lengths.append(1)
        }
        if words[index] == "number", index + 1 < words.count, counts.contains(words[index + 1]) {
            lengths.append(2)
        }
        return lengths
    }
}
