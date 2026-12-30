import AwaazCore
import Foundation
import GRDB

// ADR 0007 D56
struct TakeRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "takes"

    enum Columns {
        static let startedAt = Column(CodingKeys.startedAt)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    // ADR 0007 D118
    static var listed: QueryInterfaceRequest<TakeRow> {
        TakeRow.select(AllColumnsExcluding([CodingKeys.words.stringValue]))
    }

    var id: String
    var startedAt: Double
    var durationMs: Int
    var mode: String
    var rawText: String
    var finalText: String
    var appBundleID: String?
    var appName: String?
    var windowTitle: String?
    var audioPath: String?
    var receipt: String?
    var createdAt: Double
    var levels: Data?
    var liveText: String?
    var microphone: String?
    var microphoneTransport: String?
    var bridgedMs: Int?
    var dictionaryChanges: String?
    var landing: String?
    var words: Data?
    var cancelled: Bool

    init(_ record: TakeRecord, createdAt: Date) throws {
        id = record.id.uuidString
        startedAt = record.startedAt.timeIntervalSinceReferenceDate
        durationMs = record.durationMs
        mode = try Self.json(StoredTakeMode(record.mode))
        rawText = record.rawText
        finalText = record.finalText
        appBundleID = record.appBundleID
        appName = record.appName
        windowTitle = record.windowTitle
        audioPath = record.audioPath
        receipt = try record.receipt.map(Self.json)
        self.createdAt = createdAt.timeIntervalSinceReferenceDate
        levels = record.levels.isEmpty ? nil : Data(record.levels)
        liveText = record.liveText
        microphone = record.microphone
        microphoneTransport = record.microphoneTransport
        bridgedMs = record.bridgedMs
        dictionaryChanges =
            record.dictionaryChanges.isEmpty ? nil : try Self.json(record.dictionaryChanges)
        landing = try record.landing.map(Self.json)
        // ADR 0007 D118
        words = record.words.flatMap { try? JSONEncoder().encode(StoredHeardWords($0)) }
        cancelled = record.cancelled
    }

    func record() throws -> TakeRecord {
        guard let uuid = UUID(uuidString: id) else {
            throw TakeStoreError.corruptRow(id: id, reason: "id is not a UUID")
        }
        do {
            return TakeRecord(
                id: uuid,
                startedAt: Date(timeIntervalSinceReferenceDate: startedAt),
                durationMs: durationMs,
                rawText: rawText,
                finalText: finalText,
                mode: try Self.decode(StoredTakeMode.self, from: mode).mode,
                appBundleID: appBundleID,
                appName: appName,
                windowTitle: windowTitle,
                audioPath: audioPath,
                receipt: try receipt.map { try Self.decode(Receipt.self, from: $0) },
                levels: levels.map(Array.init) ?? [],
                liveText: liveText,
                microphone: microphone,
                microphoneTransport: microphoneTransport,
                bridgedMs: bridgedMs,
                dictionaryChanges: try dictionaryChanges.map {
                    try Self.decode([DictionaryChange].self, from: $0)
                } ?? [],
                // ADR 0007 D57
                landing: landing.flatMap { try? Self.decode(Landing.self, from: $0) },
                // ADR 0007 D118
                words: words.flatMap {
                    try? JSONDecoder().decode(StoredHeardWords.self, from: $0).words
                },
                cancelled: cancelled)
        } catch let error as DecodingError {
            throw TakeStoreError.corruptRow(id: id, reason: "\(error)")
        }
    }

    static func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }
}
