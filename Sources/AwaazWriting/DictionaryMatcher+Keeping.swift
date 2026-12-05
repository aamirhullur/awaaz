import AwaazCore

// ADR 0017 D25
extension DictionaryMatcher {
    /// `correct(_:)`, except that a word taken from the screen is put back as heard wherever `keeps` holds for the heard word and the screen word.
    public func correct(
        _ text: String, keeping keeps: (_ heard: String, _ screen: String) -> Bool
    ) -> String {
        guard !screenTerms.isEmpty else { return correct(text) }
        let corrected = correct(ShapedText(heard: text))
        return corrected.spans.map { span in
            if case .matcher(let term) = span.origin, screenTerms.contains(term) {
                let heard = corrected.heardText(in: span.heardRange)
                if keeps(heard, term) { return heard }
            }
            return corrected.text(in: span.range)
        }
        .joined()
    }
}
