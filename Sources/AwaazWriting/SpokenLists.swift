import AwaazCore
import Foundation

// ADR 0008 D147
/// Puts the items of a list said out loud on lines of their own: "one, ... two, ..." numbered, "bullet points ..." with dashes.
public enum SpokenLists {
    // ADR 0008 D147
    /// The text with its list laid out, or nil when it says no clear list, or the take is not one dictated in English.
    public static func laidOut(_ text: ShapedText, mode: TakeMode, locale: Locale) -> ShapedText? {
        guard mode == .dictate, SpokenCleanup.applies(to: locale) else { return nil }
        let reader = SpokenListReader(text)
        return reader.list().map { layOut($0, from: reader, in: text) }
    }

    // ADR 0008 D155
    /// The text on one line when it holds a list laid out before, and unchanged when it holds none.
    public static func onOneLine(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline)
        guard lines.contains(where: opensWithMark) else { return text }
        return lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }

    // ADR 0008 D155
    /// Whether the text begins with a list's mark, which belongs at the start of a line.
    public static func opensWithMark(_ text: some StringProtocol) -> Bool {
        if text.hasPrefix("- ") { return true }
        let number = text.prefix { $0.isASCII && $0.isNumber }
        return (1...2).contains(number.count) && text.dropFirst(number.count).hasPrefix(". ")
    }

    // ADR 0008 D152
    private static func layOut(
        _ list: SpokenList, from reader: SpokenListReader, in text: ShapedText
    ) -> ShapedText {
        let words = reader.words
        var page = Page(text.text)
        let opening = words[list.items[0].lowerBound].start
        let ending = words[words.count - 1].end
        func endLine(before mark: Int) {
            let last = words[mark - 1]
            if reader.takesColon(before: mark, itemCount: list.items.count) {
                page.write(":", from: last.markStart, to: last.markEnd)
            } else {
                page.copy(from: last.markStart, to: last.markEnd)
            }
            page.copy(from: last.markEnd, to: last.end)
            page.breakLine(from: last.end, to: words[mark])
        }
        if list.lead > 0 {
            page.copy(from: page.start, to: words[list.lead - 1].markStart)
            endLine(before: list.lead)
        } else {
            page.copy(from: page.start, to: words[0].start)
        }
        page.write(mark(1, in: list), from: words[list.lead].start, to: opening)
        var count = 1
        let endsSentences = list.items.dropLast().contains {
            words[$0.upperBound - 1].endsSentence
        }
        for (number, item) in list.items.enumerated() {
            let last = words[item.upperBound - 1]
            page.open(words[item.lowerBound], to: last.markStart)
            switch last.mark {
            case nil:
                if endsSentences, page.endsInWord { page.write(".", from: last.end, to: last.end) }
            case ",", ";", ":":
                page.settle(last, as: endsSentences ? "." : nil)
            case "." where !endsSentences && list.items.count > 1:
                page.settle(last, as: nil)
            default:
                page.copy(from: last.markStart, to: last.markEnd)
            }
            page.copy(from: last.markEnd, to: last.end)
            guard number + 1 < list.items.count else { break }
            let next = words[list.items[number + 1].lowerBound].start
            count += 1
            guard let heading = list.headings[number + 1] else {
                page.write("\n" + mark(count, in: list), from: last.end, to: next)
                continue
            }
            count = 1
            page.write("\n", from: last.end, to: words[heading.lowerBound].start)
            page.open(words[heading.lowerBound], to: words[heading.upperBound - 1].markStart)
            endLine(before: heading.upperBound)
            page.write(mark(count, in: list), from: words[heading.upperBound].start, to: next)
        }
        if list.end < words.count {
            page.breakLine(from: words[list.end - 1].end, to: words[list.end])
            page.open(words[list.end], to: page.end)
        } else {
            page.copy(from: ending, to: page.end)
        }
        return text.passed(through: page.pieces.pieces, removing: page.removed)
    }

    private static func mark(_ number: Int, in list: SpokenList) -> String {
        list.isBulleted ? "- " : "\(number). "
    }

    // ADR 0008 D152
    private struct Page {
        typealias Place = SpokenListReader.Place

        let source: String
        let start: Place
        let end: Place
        let capitalizes: Bool
        private(set) var pieces = ShapedPieces()
        private(set) var removed: [Range<Int>] = []

        init(_ source: String) {
            self.source = source
            start = Place(index: source.startIndex, offset: 0)
            end = Place(index: source.endIndex, offset: source.utf16.count)
            capitalizes = source.first { $0.isLetter || $0.isNumber }?.isLowercase == false
        }

        var endsInWord: Bool { pieces.text.last.map { $0.isLetter || $0.isNumber } ?? false }

        mutating func copy(from start: Place, to end: Place) {
            guard start.offset < end.offset else { return }
            pieces.copy(source[start.index..<end.index], at: start.offset)
        }

        mutating func write(_ text: String, from start: Place, to end: Place) {
            pieces.write(text, over: start.offset..<end.offset, origin: .command)
        }

        mutating func breakLine(from start: Place, to word: SpokenListReader.Word) {
            if word.hasBreakBefore {
                copy(from: start, to: word.start)
            } else {
                write("\n", from: start, to: word.start)
            }
        }

        mutating func settle(_ word: SpokenListReader.Word, as mark: String?) {
            if let mark {
                write(mark, from: word.markStart, to: word.markEnd)
            } else {
                removed.append(word.markStart.offset..<word.markEnd.offset)
            }
        }

        mutating func open(_ word: SpokenListReader.Word, to end: Place) {
            let stop = word.markStart.offset < end.offset ? word.markStart : end
            let first = source[word.start.index..<stop.index]
            if capitalizes, word.isHeard, let capital = SpokenCleanup.Atom.capitalized(first) {
                pieces.write(
                    capital, over: word.start.offset..<stop.offset, origin: .cleanup)
            } else {
                copy(from: word.start, to: stop)
            }
            copy(from: stop, to: end)
        }
    }
}
