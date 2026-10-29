import AwaazCore
import Foundation

/// Always write as: the words heard in a take's text, what they should be written as, and the
/// take's text with the fix made at the selection. The popover is a view of this value.
struct FixAWord: Equatable {
    /// The take's final text.
    let text: String
    /// The selected words in `text`, without the whitespace around them.
    let range: Range<String.Index>
    /// What the words are written as; the field starts with the heard words.
    var written: String

    /// Nil when the selection is empty, only whitespace, or runs across a line break: a fix is
    /// for words within one line of text.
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

    /// The selected words, as the recogniser heard them.
    var heard: String {
        String(text[range])
    }

    /// Whether Always, and Once, may be pressed: there is something on one line to write, and
    /// it differs from the heard words. The field opens with the heard words and Always is the
    /// default button, so without that rule Return twice would save a replacement of the words
    /// by themselves.
    var canAlways: Bool {
        let written = trimmedWritten
        return !written.isEmpty && !written.contains(where: \.isNewline) && written != heard
    }

    /// The rule Always saves to the dictionary: spoken is what was heard.
    var replacement: Replacement? {
        guard canAlways else { return nil }
        return Replacement(spoken: heard, written: trimmedWritten)
    }

    /// The take's text with the selected words written as `written`, at the selection only; an
    /// earlier or later occurrence of the same words stays as it is.
    var fixedText: String {
        guard canAlways else { return text }
        return text.replacingCharacters(in: range, with: trimmedWritten)
    }

    /// Where the written words sit in `fixedText`, for the mark that shows what the fix
    /// changed; nil when there is no fix to make.
    var fixedRange: NSRange? {
        guard canAlways else { return nil }
        let start = NSRange(range, in: text).location
        return NSRange(location: start, length: trimmedWritten.utf16.count)
    }

    private var trimmedWritten: String {
        written.trimmingCharacters(in: .whitespaces)
    }
}
