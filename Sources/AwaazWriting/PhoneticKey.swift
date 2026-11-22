// ADR 0008 D63
enum PhoneticKey {
    // ADR 0008 D64
    static func accentFolded(_ key: String) -> String {
        String(key.map { $0 == "W" ? "F" : $0 })
    }

    static func of(_ word: some StringProtocol) -> String {
        var letters = Array(word.lowercased().filter { $0.isASCII && $0.isLetter })
        guard !letters.isEmpty else { return "" }
        if letters.count > 1 {
            let start = String(letters[0...1])
            if ["ae", "gn", "kn", "pn", "wr", "ps"].contains(start) {
                letters.removeFirst()
            } else if start == "wh" {
                letters.remove(at: 1)
            }
        }
        if letters[0] == "x" { letters[0] = "s" }

        var key = ""
        var index = 0
        func at(_ offset: Int) -> Character? {
            letters.indices.contains(index + offset) ? letters[index + offset] : nil
        }
        while index < letters.count {
            let letter = letters[index]
            let previous = at(-1)
            let next = at(1)
            let afterNext = at(2)
            // ADR 0008 D65
            if letter == previous, letter != "c" {
                index += 1
                continue
            }
            switch letter {
            case "a", "e", "i", "o", "u":
                if index == 0 { key += "A" }
            case "b":
                if !(previous == "m" && next == nil) { key += "B" }
            case "c":
                if next == "i", afterNext == "a" {
                    key += "X"
                } else if next == "h" {
                    key += previous == "s" ? "K" : "X"
                    index += 1
                } else if let next, "iey".contains(next) {
                    if previous != "s" { key += "S" }
                } else {
                    key += "K"
                }
            case "d":
                if next == "g", let afterNext, "iey".contains(afterNext) {
                    key += "J"
                    index += 1
                } else {
                    key += "T"
                }
            case "g":
                if next == "h" {
                    // ADR 0008 D66
                    if index == 0 || afterNext.map(Self.isVowel) == true { key += "K" }
                    index += 1
                } else if next == "n", afterNext == nil || (afterNext == "e" && at(3) == "d") {
                } else if let next, "iey".contains(next) {
                    key += "J"
                } else {
                    key += "K"
                }
            case "h":
                // ADR 0008 D67
                if next.map(Self.isVowel) == true, previous.map(Self.isVowel) != true {
                    key += "H"
                }
            case "k":
                if previous != "c" { key += "K" }
            case "p":
                if next == "h" {
                    key += "F"
                    index += 1
                } else {
                    key += "P"
                }
            case "q":
                key += "K"
            case "s":
                if next == "h" {
                    key += "X"
                    index += 1
                } else if next == "i", afterNext == "o" || afterNext == "a" {
                    key += "X"
                } else {
                    key += "S"
                }
            case "t":
                if next == "i", afterNext == "o" || afterNext == "a" {
                    key += "X"
                } else if next == "h" {
                    key += "0"
                    index += 1
                } else if !(next == "c" && afterNext == "h") {
                    key += "T"
                }
            case "v":
                key += "F"
            case "w", "y":
                if next.map(Self.isVowel) == true { key += letter.uppercased() }
            case "x":
                key += "KS"
            case "z":
                key += "S"
            default:
                key += letter.uppercased()
            }
            index += 1
        }
        return key
    }

    private static func isVowel(_ letter: Character) -> Bool {
        "aeiou".contains(letter)
    }
}
