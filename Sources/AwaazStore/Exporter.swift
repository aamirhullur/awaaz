import AwaazCore
import Foundation
import os

/// Decrypts takes into a plain folder, the sanctioned way history leaves the app.
public struct Exporter: Sendable {
    struct Fixes: Codable, Equatable {
        var replacements: [ReplacementRecord]
        var pending: [PendingFix]
        var outcomes: [FixOutcome]
    }

    struct Meeting: Codable, Equatable {
        var meeting: MeetingRecord
        var speakers: [MeetingSpeakerRecord]
        var lines: [MeetingLineRecord]
        var names: [MeetingName]
        var marks: [SpeakingMark]
    }

    private let store: TakeStore

    /// An exporter reading from `store`.
    public init(store: TakeStore) {
        self.store = store
    }

    /// Exports every take, the dictionary and fixes, and all meeting transcripts.
    public func exportAll(to folder: URL) throws -> URL {
        try exportAll(to: folder, snapshot: store.exportSnapshot())
    }

    func exportAll(
        to folder: URL, snapshot: (ids: [UUID], meetings: [Meeting], pending: [PendingFix])
    ) throws -> URL {
        try export(
            ids: snapshot.ids, to: folder, includingDictionary: true, meetings: snapshot.meetings,
            pending: snapshot.pending, skippingGone: true, date: .now)
    }

    // ADR 0007 D82
    /// Writes a fresh dated export folder under `folder` and returns it.
    @discardableResult
    public func export(
        ids: [UUID], to folder: URL, includingDictionary: Bool = false,
        includingMeetings: Bool = false, date: Date = .now
    ) throws -> URL {
        try export(
            ids: ids, to: folder, includingDictionary: includingDictionary,
            meetings: includingMeetings ? store.exportedMeetings() : nil, date: date)
    }

    private func export(
        ids: [UUID], to folder: URL, includingDictionary: Bool, meetings: [Meeting]?,
        pending: [PendingFix]? = nil, skippingGone: Bool = false, date: Date
    ) throws -> URL {
        var records: [TakeRecord] = []
        records.reserveCapacity(ids.count)
        for id in ids {
            guard let record = try store.take(id: id) else {
                if skippingGone { continue }
                throw TakeStoreError.notFound(id)
            }
            records.append(record)
        }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let staging = folder.appending(path: ".awaaz-export-\(UUID().uuidString)")
        try files.createDirectory(
            at: staging, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        var published = false
        defer {
            if !published {
                do {
                    try files.removeItem(at: staging)
                } catch {
                    Log.store.error("Could not remove partial export: \(error)")
                }
            }
        }
        var gone: Set<UUID> = []
        for record in records where record.audioPath != nil {
            let audio: Data
            do {
                audio = try store.audio(for: record.id)
            } catch  where skippingGone && (try? store.take(id: record.id)) == .some(nil) {
                gone.insert(record.id)
                continue
            }
            try audio.write(
                to: staging.appending(path: "\(record.id.uuidString).m4a"), options: .atomic)
        }
        records.removeAll { gone.contains($0.id) }
        try Self.encoder.encode(records).write(
            to: staging.appending(path: "takes.json"), options: .atomic)
        if includingDictionary {
            try Self.encoder.encode(try store.vocabulary()).write(
                to: staging.appending(path: "dictionary.json"), options: .atomic)
            let exportedIDs = Set(ids)
            let fixes = Fixes(
                replacements: try store.replacementRecords(),
                pending: try pending
                    ?? store.pendingFixes().filter { exportedIDs.contains($0.takeID) },
                outcomes: try store.fixOutcomes(takes: ids))
            try Self.encoder.encode(fixes).write(
                to: staging.appending(path: "fixes.json"), options: .atomic)
        }
        if let meetings {
            try Self.encoder.encode(meetings).write(
                to: staging.appending(path: "meetings.json"), options: .atomic)
            Log.store.info("Exported \(meetings.count) meetings")
        }
        let target = try Self.publish(staging, in: folder, date: date)
        published = true
        Log.store.info("Exported \(records.count) takes")
        return target
    }

    private static func publish(_ staging: URL, in folder: URL, date: Date) throws -> URL {
        let files = FileManager.default
        let name = folderName(for: date)
        let target = folder.appending(path: name)
        do {
            try files.moveItem(at: staging, to: target)
            return target
        } catch CocoaError.fileWriteFileExists {
            let unique = folder.appending(path: "\(name)-\(UUID().uuidString)")
            try files.moveItem(at: staging, to: unique)
            return unique
        }
    }

    static func folderName(for date: Date) -> String {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return "\(day)-awaaz-export"
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Self.dateStyle))
        }
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: Self.dateStyle)
        }
        return decoder
    }

    static func canRepresentDate(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSinceReferenceDate
        guard seconds.isFinite,
            let decoded = try? Date(date.formatted(dateStyle), strategy: dateStyle)
        else { return false }
        return abs(date.timeIntervalSince(decoded)) <= 0.001 + seconds.ulp
    }

    private static let dateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}
