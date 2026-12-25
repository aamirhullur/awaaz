import SwiftUI

// ADR 0011 D425
struct PreviewTail: Equatable {
    let words: [PreviewText.Word]
    let dropped: Int
    let text: Text
    private let stillAt: Date

    init(words: [PreviewText.Word], dropped: Int) {
        self.words = words
        self.dropped = dropped
        text = Self.composed(words[...])
        let last = words.reduce(Date.distantPast) { latest, word in
            [word.firmStart, word.arriveStart, word.appearStart, word.leaveStart]
                .compactMap(\.self).reduce(latest, max)
        }
        stillAt = last.addingTimeInterval(Self.longestMotion)
    }

    static func == (lhs: PreviewTail, rhs: PreviewTail) -> Bool {
        lhs.words == rhs.words && lhs.dropped == rhs.dropped
    }

    static var asksEveryMoment = false

    // ADR 0011 D428
    func moment(at now: Date) -> Date {
        now < stillAt || Self.asksEveryMoment ? now : .distantFuture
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

    private static let longestMotion =
        [
            Brand.Motion.textFirm, Brand.Motion.textArrive, Brand.Motion.textSettleOut,
            Brand.Motion.textSettleIn, Brand.Motion.Reduced.textFirm,
            Brand.Motion.Reduced.textArrive, Brand.Motion.Reduced.textSettleOut,
            Brand.Motion.Reduced.textSettleIn,
        ].map(\.duration).max() ?? 0
}
