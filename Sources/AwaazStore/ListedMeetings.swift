import Foundation
import GRDB

// ADR 0007 D121
struct ListedMeetings: Sendable {
    var summaries: [UUID: MeetingSummary] = [:]
    private var place: Int64 = 0
    private var others: Int64?

    // ADR 0007 D121
    static func watch(_ db: Database) throws {
        try db.execute(
            sql: """
                PRAGMA recursive_triggers = ON;
                CREATE TEMP TABLE changed_meetings (
                    place INTEGER PRIMARY KEY AUTOINCREMENT, meetingID TEXT NOT NULL UNIQUE)
                """)
        for (table, column) in [
            ("meetings", "id"), ("meeting_speakers", "meetingID"), ("meeting_lines", "meetingID"),
        ] {
            let lives =
                table == "meetings"
                ? "" : "WHEN EXISTS (SELECT 1 FROM meetings WHERE id = OLD.meetingID)"
            for (change, ids, when) in [
                ("INSERT", "SELECT NEW.\(column)", ""),
                ("UPDATE", "SELECT OLD.\(column) UNION SELECT NEW.\(column)", ""),
                ("DELETE", "SELECT OLD.\(column)", lives),
            ] {
                try db.execute(
                    sql: """
                        CREATE TEMP TRIGGER changed_\(table)_\(change)
                        AFTER \(change) ON main.\(table) \(when) BEGIN
                            DELETE FROM changed_meetings WHERE meetingID IN (\(ids));
                            INSERT INTO changed_meetings (meetingID) \(ids);
                        END
                        """)
            }
        }
    }

    // ADR 0007 D121
    mutating func forgetChanged(_ db: Database) throws {
        let others = try Int64.fetchOne(db, sql: "PRAGMA data_version")
        if others != self.others { summaries = [:] }
        self.others = others
        let changed = try Row.fetchCursor(
            db,
            sql: "SELECT place, meetingID FROM changed_meetings WHERE place > ? ORDER BY place",
            arguments: [place])
        while let row = try changed.next() {
            place = row["place"]
            if let id = UUID(uuidString: row["meetingID"]) { summaries[id] = nil }
        }
    }
}
