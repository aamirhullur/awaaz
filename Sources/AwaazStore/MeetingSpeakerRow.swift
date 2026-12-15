import Foundation
import GRDB

struct MeetingSpeakerRow: Codable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "meeting_speakers"

    var id: String
    var meetingID: String
    var label: Int
    var name: String?
    var nameSource: String?
    var voiceprintID: String?
    // ADR 0007 D114
    var voice: Data?
    var speechSeconds: Double?

    init(_ record: MeetingSpeakerRecord, meetingID: UUID) {
        id = record.id.uuidString
        self.meetingID = meetingID.uuidString
        label = record.label
        name = record.name
        nameSource = name == nil ? nil : record.nameSource?.rawValue
        voiceprintID = record.voiceprintID?.uuidString
        voice = record.voice.map(Self.data)
        speechSeconds = record.voice == nil ? nil : record.speech
    }

    // ADR 0007 D114
    static func data(_ voice: [Float]) -> Data {
        var bytes = Data(capacity: voice.count * 4)
        for value in voice {
            withUnsafeBytes(of: value.bitPattern.littleEndian) { bytes.append(contentsOf: $0) }
        }
        return bytes
    }

    static func voice(_ data: Data) -> [Float]? {
        guard !data.isEmpty, data.count.isMultiple(of: 4) else { return nil }
        return stride(from: 0, to: data.count, by: 4).map { offset in
            let bits = data[data.startIndex + offset..<data.startIndex + offset + 4]
                .enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * $1.offset) }
            return Float(bitPattern: bits)
        }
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
            voiceprintID: voiceprintID.flatMap(UUID.init(uuidString:)),
            voice: voice.flatMap(Self.voice), speech: voice == nil ? nil : speechSeconds)
    }
}
