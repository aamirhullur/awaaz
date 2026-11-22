import AwaazCore
import Foundation

struct FixAWord: Equatable {
    let text: String
    let range: Range<String.Index>
    var written: String

    // ADR 0009 D1
    init?(text: String, selection: NSRange) {
        guard let selected = Range(selection, in: text) else { return nil }
        var lower = selected.lowerBound
        var upper = selected.upperBound
        while lower < upper, text[lower].isWhitespace {
            lower = text.index(after: lower)
        }
        while upper > lower, text[text.index(before: upper)].isWhitespace {
            upper = text.index(before: upper)
        }
        guard lower < upper, !text[lower..<upper].contains(where: \.isNewline) else { return nil }
        self.text = text
        range = lower..<upper
        written = String(text[lower..<upper])
    }

    var heard: String {
        String(text[range])
    }

    // ADR 0009 D2
    var canAlways: Bool {
        let written = trimmedWritten
        return !written.isEmpty && !written.contains(where: \.isNewline) && written != heard
    }

    var replacement: Replacement? {
        guard canAlways else { return nil }
        return Replacement(spoken: heard, written: trimmedWritten)
    }

    var fixedText: String {
        guard canAlways else { return text }
        return text.replacingCharacters(in: range, with: trimmedWritten)
    }

    var fixedRange: NSRange? {
        guard canAlways else { return nil }
        let start = NSRange(range, in: text).location
        return NSRange(location: start, length: trimmedWritten.utf16.count)
    }

    private var trimmedWritten: String {
        written.trimmingCharacters(in: .whitespaces)
    }
}
