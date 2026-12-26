import Foundation
import GRDB

struct MeetingSpeakerRow: Codable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "meeting_speakers"
    // ADR 0007 D121
    static let voiceless = """
        id, meetingID, label, name, nameSource, voiceprintID, clueName, clueKind, clueLine, clueWords
        """

    var id: String
    var meetingID: String
    var label: Int
    var name: String?
    var nameSource: String?
    var voiceprintID: String?
    // ADR 0007 D114
    var voice: Data?
    var speechSeconds: Double?
    // ADR 0007 D120
    var clueName: String?
    var clueKind: String?
    var clueLine: Int64?
    var clueWords: String?

    init(_ record: MeetingSpeakerRecord, meetingID: UUID) {
        id = record.id.uuidString
        self.meetingID = meetingID.uuidString
        label = record.label
        name = record.name
        nameSource = name == nil ? nil : record.nameSource?.rawValue
        voiceprintID = record.voiceprintID?.uuidString
        voice = record.voice.map(Self.data)
        speechSeconds = record.voice == nil ? nil : record.speech
        let clue = name == nil ? record.clue : nil
        clueName = clue?.name
        clueKind = clue?.kind.rawValue
        clueLine = clue?.line
        clueWords = clue?.words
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
        // ADR 0007 D117
        let source = nameSource.flatMap(MeetingSpeakerRecord.NameSource.init(rawValue:))
        return MeetingSpeakerRecord(
            id: uuid, label: label, name: name, nameSource: name == nil ? nil : source,
            voiceprintID: voiceprintID.flatMap(UUID.init(uuidString:)),
            voice: voice.flatMap(Self.voice), speech: voice == nil ? nil : speechSeconds,
            clue: clue)
    }

    // ADR 0007 D120
    private var clue: SpeakerClue? {
        guard name == nil, let clueName, let clueLine, let clueWords,
            let kind = clueKind.flatMap(SpeakerClue.Kind.init(rawValue:))
        else { return nil }
        return SpeakerClue(name: clueName, kind: kind, line: clueLine, words: clueWords)
    }
}
