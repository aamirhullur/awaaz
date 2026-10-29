import AwaazCore
import Foundation
import GRDB

/// A row of the takes table: a TakeRecord flattened to columns. Dates are stored as seconds
/// since the reference date so they round-trip exactly; mode, receipt, the dictionary's
/// changes and the landing are JSON text, levels a blob, each NULL when the take has none.
struct TakeRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "takes"

    enum Columns {
        static let startedAt = Column(CodingKeys.startedAt)
        static let createdAt = Column(CodingKeys.createdAt)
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
                // A landing this build cannot read is dropped rather than the whole take.
                landing: landing.flatMap { try? Self.decode(Landing.self, from: $0) })
        } catch let error as DecodingError {
            throw TakeStoreError.corruptRow(id: id, reason: "\(error)")
        }
    }

    /// `value` as the JSON text its column holds.
    static func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }
}
