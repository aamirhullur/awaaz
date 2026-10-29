import AwaazCore
import Foundation
import os

/// Decrypts takes into a plain folder: `takes.json` plus one m4a per take that has audio, and
/// for Export All the dictionary and the fixes it learned from. The sanctioned way history
/// leaves the app.
public struct Exporter: Sendable {
    /// What `fixes.json` holds: every replacement with where it came from and how it has fared,
    /// the fixes not yet enough to learn from, and what the fixes to the exported takes did.
    struct Fixes: Codable, Equatable {
        var replacements: [ReplacementRecord]
        var pending: [PendingFix]
        var outcomes: [FixOutcome]
    }

    private let store: TakeStore

    /// An exporter reading from `store`.
    public init(store: TakeStore) {
        self.store = store
    }

    /// Writes `<folder>/<yyyy-MM-dd>-awaaz-export/` for the local day of `date`, holding
    /// `takes.json` (an array of TakeRecord with ISO 8601 dates) and `<uuid>.m4a` for every take
    /// with audio, each file written atomically. With `includingDictionary`, as Export All asks,
    /// it also holds `dictionary.json`, the vocabulary as `--export-vocabulary` writes it, and
    /// `fixes.json`. Returns that folder. An unknown id throws `TakeStoreError.notFound` before
    /// anything is written.
    @discardableResult
    public func export(
        ids: [UUID], to folder: URL, includingDictionary: Bool = false, date: Date = .now
    ) throws -> URL {
        var records: [TakeRecord] = []
        records.reserveCapacity(ids.count)
        for id in ids {
            guard let record = try store.take(id: id) else {
                throw TakeStoreError.notFound(id)
            }
            records.append(record)
        }
        let target = folder.appending(path: Self.folderName(for: date))
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for record in records where record.audioPath != nil {
            try store.audio(for: record.id).write(
                to: target.appending(path: "\(record.id.uuidString).m4a"), options: .atomic)
        }
        try Self.encoder.encode(records).write(
            to: target.appending(path: "takes.json"), options: .atomic)
        if includingDictionary {
            try Self.encoder.encode(try store.vocabulary()).write(
                to: target.appending(path: "dictionary.json"), options: .atomic)
            let fixes = Fixes(
                replacements: try store.replacementRecords(), pending: try store.pendingFixes(),
                outcomes: try store.fixOutcomes(takes: ids))
            try Self.encoder.encode(fixes).write(
                to: target.appending(path: "fixes.json"), options: .atomic)
        }
        Log.store.info("Exported \(records.count) takes")
        return target
    }

    /// `<yyyy-MM-dd>-awaaz-export` for the local calendar day of `date`.
    static func folderName(for date: Date) -> String {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return "\(day)-awaaz-export"
    }

    /// Pretty, sorted JSON with dates as ISO 8601 including milliseconds.
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Self.dateStyle))
        }
        return encoder
    }

    /// Reads what `encoder` wrote.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: Self.dateStyle)
        }
        return decoder
    }

    private static let dateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}
