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

    // ADR 0007 D123
    private static let takesAtOnce = 100

    private let store: TakeStore

    /// An exporter reading from `store`.
    public init(store: TakeStore) {
        self.store = store
    }

    // ADR 0007 D123
    /// Exports every take, the dictionary and fixes, and all meeting transcripts, as they are when it starts.
    public func exportAll(to folder: URL) throws -> URL {
        let moment = try store.moment()
        defer { try? moment.queue.close() }
        return try exportAll(to: folder, from: moment)
    }

    func exportAll(to folder: URL, from moment: TakeStore) throws -> URL {
        try export(
            ids: moment.takeIDs(), from: moment, to: folder, includingDictionary: true,
            includingMeetings: true, everything: true, date: .now)
    }

    // ADR 0007 D82
    /// Writes a fresh dated export folder under `folder` and returns it.
    @discardableResult
    public func export(
        ids: [UUID], to folder: URL, includingDictionary: Bool = false,
        includingMeetings: Bool = false, date: Date = .now
    ) throws -> URL {
        if let missing = try store.missingTakes(in: ids).first {
            throw TakeStoreError.notFound(missing)
        }
        return try export(
            ids: ids, from: store, to: folder, includingDictionary: includingDictionary,
            includingMeetings: includingMeetings, everything: false, date: date)
    }

    private func export(
        ids: [UUID], from source: TakeStore, to folder: URL, includingDictionary: Bool,
        includingMeetings: Bool, everything: Bool, date: Date
    ) throws -> URL {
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
        let written = try writeTakes(ids, from: source, to: staging, leavingOutGone: everything)
        if includingDictionary {
            try Self.encoder.encode(try source.vocabulary()).write(
                to: staging.appending(path: "dictionary.json"), options: .atomic)
            let exported = Set(written)
            let fixes = Fixes(
                replacements: try source.replacementRecords(),
                pending: try source.pendingFixes().filter {
                    everything || exported.contains($0.takeID)
                },
                outcomes: try source.fixOutcomes(takes: written))
            try Self.encoder.encode(fixes).write(
                to: staging.appending(path: "fixes.json"), options: .atomic)
        }
        if includingMeetings { try writeMeetings(from: source, to: staging) }
        let target = try Self.publish(staging, in: folder, date: date)
        published = true
        Log.store.info("Exported \(written.count) takes")
        return target
    }

    private func writeTakes(
        _ ids: [UUID], from source: TakeStore, to staging: URL, leavingOutGone: Bool
    ) throws -> [UUID] {
        var takes = try JSONArrayFile<TakeRecord>(
            creating: staging.appending(path: "takes.json"), encoder: Self.encoder)
        var written: [UUID] = []
        written.reserveCapacity(ids.count)
        for start in stride(from: 0, to: ids.count, by: Self.takesAtOnce) {
            try autoreleasepool {
                let some = Array(ids[start..<min(start + Self.takesAtOnce, ids.count)])
                let gone = leavingOutGone ? Set(try store.missingTakes(in: some)) : []
                var kept: [TakeRecord] = []
                for record in try source.takes(ids: some.filter { !gone.contains($0) }) {
                    if record.audioPath != nil {
                        let audio: Data
                        do {
                            audio = try source.audio(for: record.id)
                        } catch
                            where leavingOutGone
                            && (try? store.missingTakes(in: [record.id])) == [record.id]
                        {
                            continue
                        }
                        try audio.write(
                            to: staging.appending(path: "\(record.id.uuidString).m4a"),
                            options: .atomic)
                    }
                    kept.append(record)
                }
                try takes.append(kept)
                written += kept.map(\.id)
            }
        }
        try takes.finish()
        return written
    }

    private func writeMeetings(from source: TakeStore, to staging: URL) throws {
        var meetings = try JSONArrayFile<StoredMeeting>(
            creating: staging.appending(path: "meetings.json"), encoder: Self.encoder)
        let ids = try source.meetingIDs()
        for id in ids {
            try autoreleasepool {
                guard let meeting = try source.storedMeeting(id: id) else {
                    throw TakeStoreError.meetingNotFound(id)
                }
                try meetings.append([meeting])
            }
        }
        try meetings.finish()
        Log.store.info("Exported \(ids.count) meetings")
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
