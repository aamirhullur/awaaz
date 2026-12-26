import SwiftUI

// ADR 0011 D425
struct PreviewTail {
    let words: [PreviewText.Word]
    let dropped: Int
    let text: Text

    init(words: [PreviewText.Word], dropped: Int) {
        self.words = words
        self.dropped = dropped
        text = Self.composed(words[...])
    }

    // ADR 0011 D429
    private static func composed(_ words: ArraySlice<PreviewText.Word>) -> Text {
        guard words.count > 1 else {
            return words.first.map {
                Text(verbatim: $0.text)
                    .customAttribute(PreviewWordIndex(index: words.startIndex))
            } ?? Text(verbatim: "")
        }
        let middle = words.startIndex + words.count / 2
        return Text("\(composed(words[..<middle]))\(composed(words[middle...]))")
    }
}
