import AwaazCore
import Foundation
import GRDB

// ADR 0007 D119
/// Where a search through the history, newest first, goes on from.
public struct SearchPlace: Equatable, Sendable {
    /// Before anything was read.
    public static let newest = SearchPlace(startedAt: .infinity, id: "")

    let startedAt: Double
    let id: String
}

// ADR 0007 D119
/// One stretch of the history a search has read: what in it may hold the words, newest first, and where the next stretch begins, or nil once the oldest was read.
public struct SearchStretch<Found: Sendable>: Sendable {
    public let found: [Found]
    public let next: SearchPlace?
}

extension TakeStore {
    // ADR 0007 D119
    /// Reads the next `limit` takes after `place` and returns those whose text may hold every one of `words`, their own words left unread as in `takes(limit:before:)`. The caller judges each one: a word is looked for anywhere in the text, and more loosely in text with accents.
    public func takes(
        holding words: [String], limit: Int, from place: SearchPlace
    ) throws -> SearchStretch<TakeRecord> {
        let sought = words.map { SoughtWord($0) }
        return try queue.read { db in
            let next = try Self.place(after: limit, in: "takes", from: place, db)
            var request =
                TakeRow.listed
                .filter(
                    sql: "(startedAt, id) < (?, ?)", arguments: [place.startedAt, place.id]
                )
                .order(sql: "startedAt DESC, id DESC")
            if let next {
                request = request.filter(
                    sql: "(startedAt, id) >= (?, ?)", arguments: [next.startedAt, next.id])
            }
            for word in sought {
                request = request.filter(
                    sql: word.condition(on: "finalText"), arguments: word.arguments)
            }
            return SearchStretch(
                found: try request.fetchAll(db).map { try $0.record() }, next: next)
        }
    }

    // ADR 0007 D119
    /// Reads the next `limit` meetings after `place` and returns, whole, those where every one of `words` may be in a line or in a speaker's name. The caller judges them, as with takes.
    public func meetings(
        holding words: [String], limit: Int, from place: SearchPlace
    ) throws -> SearchStretch<MeetingTranscript> {
        let sought = words.map { SoughtWord($0) }
        return try queue.read { db in
            let next = try Self.place(after: limit, in: "meetings", from: place, db)
            var sql = "SELECT * FROM meetings WHERE (startedAt, id) < (?, ?)"
            var arguments: StatementArguments = [place.startedAt, place.id]
            if let next {
                sql += " AND (startedAt, id) >= (?, ?)"
                arguments += [next.startedAt, next.id]
            }
            for word in sought {
                sql += """
                     AND (EXISTS (SELECT 1 FROM meeting_lines
                                  WHERE meetingID = meetings.id AND \(word.condition(on: "text")))
                          OR EXISTS (SELECT 1 FROM meeting_speakers
                                     WHERE meetingID = meetings.id
                                       AND \(word.condition(on: "name"))))
                    """
                arguments += word.arguments
                arguments += word.arguments
            }
            sql += " ORDER BY startedAt DESC, id DESC"
            let meetings = try MeetingRow.fetchAll(db, sql: sql, arguments: arguments)
                .map { try $0.record() }
            let speakers = try Self.speakers(of: meetings.map(\.id), db)
            let found = try meetings.map { meeting in
                MeetingTranscript(
                    meeting: meeting, speakers: speakers[meeting.id] ?? [],
                    lines: try Self.lines(of: meeting.id, db))
            }
            return SearchStretch(found: found, next: next)
        }
    }

    private static func place(
        after limit: Int, in table: String, from place: SearchPlace, _ db: Database
    ) throws -> SearchPlace? {
        let row = try Row.fetchOne(
            db,
            sql: """
                SELECT startedAt, id FROM \(table) WHERE (startedAt, id) < (?, ?)
                ORDER BY startedAt DESC, id DESC LIMIT 1 OFFSET ?
                """,
            arguments: [place.startedAt, place.id, limit - 1])
        return row.map { SearchPlace(startedAt: $0["startedAt"], id: $0["id"]) }
    }
}

// ADR 0007 D119
private struct SoughtWord {
    let plain: String
    let loose: String

    static let unmarked: Set<Character> = ["b", "f", "j", "m", "p", "q", "v", "w", "x"]

    init(_ word: String) {
        plain = TakeStore.likePattern(word)
        let open = word.lowercased().map { letter in
            letter.isNumber || Self.unmarked.contains(letter) ? letter : "_"
        }
        loose = "%\(String(open))%"
    }

    var arguments: StatementArguments { [plain, "*[^ -~]*", loose] }

    func condition(on column: String) -> String {
        """
        (\(column) LIKE ? ESCAPE '\\' OR (\(column) GLOB ? AND \(column) LIKE ? ESCAPE '\\'))
        """
    }
}
