import Foundation
import GRDB

// ADR 0007 D102
extension MeetingRecord {
    init(row: Row) throws {
        let id: String = row["id"]
        let state: String = row["state"]
        guard let known = State(rawValue: state) else {
            throw TakeStoreError.corruptRow(id: id, reason: "unknown meeting state \(state)")
        }
        self.init(
            id: try UUID(stored: id),
            startedAt: Date(timeIntervalSinceReferenceDate: row["startedAt"]),
            endedAt: row.date("endedAt"), title: row["title"], appBundleID: row["appBundleID"],
            appName: row["appName"], state: known, locale: row["locale"],
            // ADR 0007 D115
            ending: (row["ending"] as String?).flatMap(Ending.init(rawValue:)))
    }

    func insert(_ db: Database) throws {
        try db.execute(
            literal: """
                INSERT INTO meetings
                    (id, startedAt, endedAt, title, appBundleID, appName, state, locale, ending)
                VALUES (\(id.uuidString), \(startedAt.timeIntervalSinceReferenceDate),
                    \(endedAt?.timeIntervalSinceReferenceDate), \(title), \(appBundleID),
                    \(appName), \(state.rawValue), \(locale), \(ending?.rawValue))
                """)
    }
}
