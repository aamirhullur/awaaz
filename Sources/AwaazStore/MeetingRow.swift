import Foundation
import GRDB

// ADR 0007 D102
struct MeetingRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "meetings"

    var id: String
    var startedAt: Double
    var endedAt: Double?
    var title: String?
    var appBundleID: String?
    var appName: String?
    var state: String
    var locale: String
    // ADR 0007 D115
    var ending: String?

    init(_ record: MeetingRecord) {
        id = record.id.uuidString
        startedAt = record.startedAt.timeIntervalSinceReferenceDate
        endedAt = record.endedAt?.timeIntervalSinceReferenceDate
        title = record.title
        appBundleID = record.appBundleID
        appName = record.appName
        state = record.state.rawValue
        locale = record.locale
        ending = record.ending?.rawValue
    }

    func record() throws -> MeetingRecord {
        guard let uuid = UUID(uuidString: id) else {
            throw TakeStoreError.corruptRow(id: id, reason: "id is not a UUID")
        }
        guard let state = MeetingRecord.State(rawValue: state) else {
            throw TakeStoreError.corruptRow(id: id, reason: "unknown meeting state \(state)")
        }
        let ended: MeetingRecord.Ending? = try ending.map { ending in
            guard let known = MeetingRecord.Ending(rawValue: ending) else {
                throw TakeStoreError.corruptRow(id: id, reason: "unknown meeting ending \(ending)")
            }
            return known
        }
        return MeetingRecord(
            id: uuid, startedAt: Date(timeIntervalSinceReferenceDate: startedAt),
            endedAt: endedAt.map(Date.init(timeIntervalSinceReferenceDate:)), title: title,
            appBundleID: appBundleID, appName: appName, state: state, locale: locale,
            ending: ended)
    }
}
