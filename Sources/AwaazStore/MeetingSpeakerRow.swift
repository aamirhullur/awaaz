import Foundation
import GRDB

struct MeetingSpeakerRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "meeting_speakers"

    var id: String
    var meetingID: String
    var label: Int
    var name: String?
    var nameSource: String?
    var voiceprintID: String?

    init(_ record: MeetingSpeakerRecord, meetingID: UUID) {
        id = record.id.uuidString
        self.meetingID = meetingID.uuidString
        label = record.label
        name = record.name
        nameSource = name == nil ? nil : record.nameSource?.rawValue
        voiceprintID = record.voiceprintID?.uuidString
    }

    func record() throws -> MeetingSpeakerRecord {
        guard let uuid = UUID(uuidString: id) else {
            throw TakeStoreError.corruptRow(id: id, reason: "id is not a UUID")
        }
        let source = try nameSource.map {
            guard let source = MeetingSpeakerRecord.NameSource(rawValue: $0) else {
                throw TakeStoreError.corruptRow(id: id, reason: "unknown name source \($0)")
            }
            return source
        }
        return MeetingSpeakerRecord(
            id: uuid, label: label, name: name, nameSource: name == nil ? nil : source,
            voiceprintID: voiceprintID.flatMap(UUID.init(uuidString:)))
    }
}
