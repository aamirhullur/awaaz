import Foundation

/// What the takes that started in one span of time add up to, for the Today page's numbers
/// and its This week list: read by `TakeStore.stats(from:to:calendar:)` over every stored take
/// in the span, not only the newest the history lists.
public struct TakeStats: Sendable, Equatable {
    /// The span's start, included.
    public var from: Date
    /// The span's end, left out.
    public var to: Date
    /// How many takes started in the span.
    public var takes = 0
    /// Words in their final texts, split on whitespace as the history counts them.
    public var words = 0
    /// Their recordings' length added up, in milliseconds.
    public var durationMs = 0
    /// How many started in each hour of the day, 24 counts from midnight, in the calendar the
    /// stats were read with.
    public var takesByHour = Array(repeating: 0, count: 24)
    /// How many did not land: no paste receipt and a final text with something in it.
    public var notLanded = 0

    /// Creates stats for the span from `from` up to `to`; the counts default to none.
    public init(
        from: Date, to: Date, takes: Int = 0, words: Int = 0, durationMs: Int = 0,
        takesByHour: [Int] = Array(repeating: 0, count: 24), notLanded: Int = 0
    ) {
        self.from = from
        self.to = to
        self.takes = takes
        self.words = words
        self.durationMs = durationMs
        self.takesByHour = takesByHour
        self.notLanded = notLanded
    }

    /// Whether `date` falls in the span.
    public func covers(_ date: Date) -> Bool {
        from <= date && date < to
    }

    /// Whether a take with `finalText` and no receipt did not land, the rule the Takes page's
    /// marker uses: blank text has nothing to paste, so it is never a miss.
    public static func didNotLand(finalText: String, hasReceipt: Bool) -> Bool {
        !hasReceipt && !finalText.allSatisfy(\.isWhitespace)
    }

    /// How many words `text` holds, split on whitespace.
    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}
