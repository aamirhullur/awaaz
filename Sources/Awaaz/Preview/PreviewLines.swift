import AppKit
import SwiftUI

// ADR 0011 D425
struct PreviewLines {
    private struct Start {
        let word: Int
        let offset: Int
        // ADR 0011 D426
        let direction: Character?
        // ADR 0011 D426
        let isDecided: Bool

        static let leftToRight: Character = "\u{200E}"
        static let fromTheRight: Character = "\u{200F}"
    }

    // ADR 0011 D425
    static let kept = Brand.Panel.maxVisibleLines + 2
    // ADR 0011 D430
    static let whole = 3 * Brand.Panel.maxVisibleLines

    private var words: [PreviewText.Word] = []
    private var width: CGFloat = 0
    private var starts: [Start] = []
    private(set) var check = PreviewLineCheck()

    mutating func tail(of words: [PreviewText.Word], width: CGFloat) -> PreviewTail {
        // ADR 0011 D430
        if words.isEmpty { check = PreviewLineCheck() }
        guard !check.hasDiffered else {
            return PreviewTail(words: words, dropped: 0, starts: [], check: check)
        }
        follow(words, width: width)
        let dropped = starts.count > Self.whole ? starts.count - Self.kept : 0
        let kept = dropped > 0 ? Self.words(words, from: starts[dropped]) : words
        return PreviewTail(
            words: kept, dropped: dropped, starts: positions(from: dropped, in: kept), check: check)
    }

    // ADR 0011 D430
    private func positions(from dropped: Int, in kept: [PreviewText.Word]) -> [Int] {
        guard let first = starts.dropFirst(dropped).first else { return [] }
        let cut = words[first.word].text.utf16.count - (kept.first?.text.utf16.count ?? 0)
        var index = first.word
        var begins = -cut
        var paragraph = 0
        return starts[dropped...].map { start in
            guard start.word > first.word || start.offset > first.offset else { return 0 }
            while index < start.word {
                begins += words[index].text.utf16.count
                index += 1
            }
            let position = begins + start.offset
            if start.direction == nil { paragraph = position }
            return position - paragraph
        }
    }

    private mutating func follow(_ words: [PreviewText.Word], width: CGFloat) {
        guard words != self.words || width != self.width else { return }
        let shared = width == self.width ? min(self.words.count, words.count) : 0
        let same = (0..<shared).first { self.words[$0].text != words[$0].text } ?? shared
        let changed = same < max(self.words.count, words.count)
        self.words = words
        self.width = width
        guard changed else { return }
        // ADR 0011 D425
        starts = Array(starts.prefix { $0.word < same }.dropLast(2))
        // ADR 0011 D426
        while let last = starts.last, last.direction != nil, !last.isDecided {
            starts.removeLast()
        }
        let from =
            starts.popLast() ?? Start(word: 0, offset: 0, direction: nil, isDecided: false)
        starts += Self.starts(of: words, from: from, width: width)
    }

    private static func words(
        _ words: [PreviewText.Word], from start: Start
    ) -> [PreviewText.Word] {
        var rest = Array(words[start.word...])
        guard let first = rest.first?.text else { return [] }
        rest[0].text = String(first[first.utf16.index(first.startIndex, offsetBy: start.offset)...])
        // ADR 0011 D426
        if let direction = start.direction,
            direction == Start.fromTheRight || rest.contains(where: \.holdsRightToLeft)
        {
            rest[0].text.insert(direction, at: rest[0].text.startIndex)
        }
        return rest
    }

    // ADR 0011 D431
    private static let breaking: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakStrategy = .standard
        return style
    }()

    private static func starts(
        of words: [PreviewText.Word], from start: Start, width: CGFloat
    ) -> [Start] {
        let rest = Self.words(words, from: start)
        guard !rest.isEmpty else { return [] }
        let storage = NSTextContentStorage()
        let manager = NSTextLayoutManager()
        storage.addTextLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: width, height: 0))
        container.lineFragmentPadding = 0
        manager.textContainer = container
        storage.attributedString = NSAttributedString(
            string: rest.map(\.text).joined(),
            attributes: [
                .font: NSFont.systemFont(ofSize: Brand.Font.Size.previewText),
                .paragraphStyle: breaking,
            ])

        let origin = storage.documentRange.location
        let cut = words[start.word].text.utf16.count - rest[0].text.utf16.count
        var found: [Start] = []
        var index = 0
        var begins = 0
        manager.enumerateTextLayoutFragments(from: origin, options: .ensuresLayout) { paragraph in
            let location = paragraph.rangeInElement.location
            let at = storage.offset(from: origin, to: location)
            let isRightToLeft = manager.baseWritingDirection(at: location) == .rightToLeft
            let text = (paragraph.textElement as? NSTextParagraph)?.attributedString.string ?? ""
            let letter = text.firstIndex(where: \.isLetter)?.utf16Offset(in: text) ?? .max
            for (line, fragment) in paragraph.textLineFragments.enumerated() {
                let position = at + fragment.characterRange.location
                guard position > 0 else {
                    found.append(start)
                    continue
                }
                while index < rest.count - 1, begins + rest[index].text.utf16.count <= position {
                    begins += rest[index].text.utf16.count
                    index += 1
                }
                found.append(
                    Start(
                        word: start.word + index,
                        offset: position - begins + (index == 0 ? cut : 0),
                        direction: line == 0
                            ? nil : isRightToLeft ? Start.fromTheRight : Start.leftToRight,
                        isDecided: at == 0 && start.isDecided
                            || letter < fragment.characterRange.location))
            }
            return true
        }
        return found
    }
}
