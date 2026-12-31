import Foundation
import GRDB

struct MeetingLineRow: Codable, FetchableRecord {
    static let databaseTableName = "meeting_lines"
    // ADR 0007 D121
    static let wordless =
        "id, meetingID, track, speakerID, startSeconds, endSeconds, heard, text, edited"

    var id: Int64
    var meetingID: String
    var track: String
    var speakerID: String?
    var startSeconds: Double
    var endSeconds: Double
    var heard: String
    var text: String
    var words: Data?
    var edited: Bool

    func record() throws -> MeetingLineRecord {
        guard let track = MeetingLineRecord.Track(rawValue: track) else {
            throw TakeStoreError.corruptRow(id: "\(id)", reason: "unknown track \(track)")
        }
        let words: [MeetingWord]
        do {
            words =
                try self.words.map { try JSONDecoder().decode(StoredWords.self, from: $0) }?
                .words ?? []
        } catch let error as DecodingError {
            throw TakeStoreError.corruptRow(id: "\(id)", reason: "\(error)")
        }
        return MeetingLineRecord(
            id: id, track: track, speakerID: speakerID.flatMap(UUID.init(uuidString:)),
            start: startSeconds, end: endSeconds, heard: heard, text: text, words: words,
            edited: edited)
    }

    static func data(_ words: [MeetingWord]) throws -> Data? {
        words.isEmpty ? nil : try JSONEncoder().encode(StoredWords(words))
    }
}

// ADR 0007 D103
struct StoredWords: Codable {
    var words: [MeetingWord]

    init(_ words: [MeetingWord]) {
        self.words = words
    }

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var words: [MeetingWord] = []
        while !container.isAtEnd {
            let text = try container.decode(String.self)
            let start = try container.decode(Int.self)
            let end = try container.decode(Int.self)
            words.append(
                MeetingWord(text: text, start: Double(start) / 1000, end: Double(end) / 1000))
        }
        self.words = words
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        for word in words {
            try container.encode(word.text)
            try container.encode(try wholeThousandths(word.start, of: word))
            try container.encode(try wholeThousandths(word.end, of: word))
        }
    }
}
