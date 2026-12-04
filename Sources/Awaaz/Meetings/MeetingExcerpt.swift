import AwaazMeetings
import Foundation

// ADR 0017 D22
struct MeetingExcerpt: Equatable {
    struct Row: Identifiable, Equatable {
        enum Content: Equatable {
            case line(Track, String)
            case dictation
        }

        let id: Int
        let start: Double
        let content: Content
    }

    static let shown = 8

    private(set) var rows: [Row] = []
    private var marks: [Double] = []
    private var made = 0

    mutating func add(_ lines: [HeardLine]) {
        for line in lines {
            insert(start: line.start, content: .line(line.track, line.text))
        }
    }

    mutating func add(dictationAt start: Double) {
        insert(start: start, content: .dictation)
    }

    mutating func mark(at offset: Double) {
        marks.append(offset)
    }

    var flagged: Set<Row.ID> {
        Set(
            marks.compactMap { offset in
                rows.last { $0.content != .dictation && $0.start <= offset }?.id
            })
    }

    private mutating func insert(start: Double, content: Row.Content) {
        let index = rows.lastIndex { $0.start <= start }.map { $0 + 1 } ?? 0
        if content == .dictation {
            let before = index > 0 ? rows[index - 1].content : nil
            let after = index < rows.count ? rows[index].content : nil
            guard before != .dictation, after != .dictation else { return }
        }
        made += 1
        rows.insert(Row(id: made, start: start, content: content), at: index)
        rows = Array(rows.suffix(Self.shown))
        if let first = rows.first {
            marks.removeAll { $0 < first.start }
        }
    }
}
