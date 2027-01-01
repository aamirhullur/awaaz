// ADR 0008 D15
struct SortedWords: Sendable {
    private let words: [String]

    // ADR 0008 D17
    init(_ list: String) {
        words = list.utf8.split { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\n") }
            .map { String(decoding: $0, as: UTF8.self) }
    }

    func contains(_ word: String) -> Bool {
        var low = words.startIndex
        var high = words.endIndex
        while low < high {
            let middle = (low + high) / 2
            if words[middle] < word {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < words.endIndex && words[low] == word
    }
}
