import AwaazCore
import Foundation

struct FixAWord: Equatable {
    let text: String
    let range: Range<String.Index>
    var written: String

    // ADR 0009 D1
    init?(text: String, selection: NSRange) {
        guard let selected = Range(selection, in: text) else { return nil }
        let words = WordSnap.trimmed(selected, in: text)
        guard !words.isEmpty, !text[words].contains(where: \.isNewline) else { return nil }
        self.text = text
        range = words
        written = String(text[words])
    }

    var heard: String {
        String(text[range])
    }

    // ADR 0009 D2
    var canAlways: Bool {
        replacement != nil
    }

    var replacement: Replacement? {
        let written = written.trimmingCharacters(in: .whitespaces)
        guard !written.isEmpty, !written.contains(where: \.isNewline), written != heard else {
            return nil
        }
        return Replacement(spoken: heard, written: written)
    }

    var fixedText: String {
        replacement.map { text.replacingCharacters(in: range, with: $0.written) } ?? text
    }

    var fixedRange: NSRange? {
        replacement.map {
            NSRange(
                location: NSRange(range, in: text).location, length: $0.written.utf16.count)
        }
    }
}
