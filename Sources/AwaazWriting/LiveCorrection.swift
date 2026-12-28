import AwaazCore

// ADR 0008 D159
/// `DictionaryMatcher.correct(_:)` for a text that grows as a person speaks: the same answer, working only on the words a new one can still change.
public struct LiveCorrection: Sendable {
    private let matcher: DictionaryMatcher
    private var heard = ""
    private var written = ""
    private(set) var cuts: [SettledCut] = []

    public init(matcher: DictionaryMatcher) {
        self.matcher = matcher
    }

    /// `text` as `matcher.correct(_:)` writes it, whatever the texts before it were.
    public mutating func correct(_ text: String) -> String {
        var text = text
        text.makeContiguousUTF8()
        let kept = text.sharedStart(with: heard)
        let held = cuts.count
        while let last = cuts.last, last.reach > kept { cuts.removeLast() }
        let cut = cuts.last ?? SettledCut()
        if cuts.count < held {
            written = String(decoding: written.utf8.prefix(cut.written), as: UTF8.self)
        }
        heard = text
        let (settled, open, next) = matcher.correct(text, after: cut)
        if next != cut {
            written += settled
            cuts.append(next)
        }
        return written + open
    }
}

// ADR 0008 D160
struct SettledCut: Equatable {
    static let wordsBefore = 3
    static let wordsAfter = 8

    var context = 0
    var start = 0
    var reach = 0
    var written = 0
}
