import Foundation
import GRDB

extension MeetingLineRecord {
    // ADR 0007 D121
    static let wordless =
        "id, meetingID, track, speakerID, startSeconds, endSeconds, heard, text, edited"

    init(row: Row) throws {
        let id: Int64 = row["id"]
        let track: String = row["track"]
        guard let known = Track(rawValue: track) else {
            throw TakeStoreError.corruptRow(id: "\(id)", reason: "unknown track \(track)")
        }
        let words: [MeetingWord]
        do {
            words =
                try (row["words"] as Data?).map {
                    try JSONDecoder().decode(StoredWords.self, from: $0).words
                } ?? []
        } catch let error as DecodingError {
            throw TakeStoreError.corruptRow(id: "\(id)", reason: "\(error)")
        }
        self.init(
            id: id, track: known, speakerID: row.uuid("speakerID"), start: row["startSeconds"],
            end: row["endSeconds"], heard: row["heard"], text: row["text"], words: words,
            edited: row["edited"])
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
