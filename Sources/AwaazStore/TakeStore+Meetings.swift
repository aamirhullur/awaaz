import AwaazCore
import Foundation
import GRDB
import Synchronization
import os

extension TakeStore {
    /// Stores a new meeting with its first speakers, such as You; an id already stored throws.
    public func createMeeting(
        _ meeting: MeetingRecord, speakers: [MeetingSpeakerRecord] = []
    ) throws {
        try insert(
            StoredMeeting(meeting: meeting, speakers: speakers, lines: [], names: [], marks: []))
        Log.store.info("Created meeting \(meeting.id.uuidString, privacy: .public)")
    }

    /// Stores one line of `meeting` as its text arrives and returns the line's id; an unknown meeting throws `meetingNotFound`, a speaker the meeting does not have `speakerNotFound`.
    @discardableResult
    public func appendLine(
        to meeting: UUID, track: MeetingLineRecord.Track, speakerID: UUID? = nil,
        start: TimeInterval, end: TimeInterval, heard: String, text: String,
        words: [MeetingWord] = []
    ) throws -> Int64 {
        let line = MeetingLineRecord(
            id: 0, track: track, speakerID: speakerID, start: start, end: end, heard: heard,
            text: text)
        try Self.requireExportable(seconds: [start, end])
        let words = try MeetingLineRow.data(words)
        return try write(to: meeting) { db -> Int64 in
            if let speakerID { try Self.requireSpeaker(speakerID, of: meeting, db) }
            try Self.insert(line, id: nil, words: words, to: meeting, db)
            return db.lastInsertedRowID
        }
    }

    /// Replaces one line's text with the person's fix and marks it edited; an unknown id throws `lineNotFound`.
    public func updateLine(id: Int64, text: String) throws {
        try queue.execute(
            "UPDATE meeting_lines SET text = \(text), edited = 1 WHERE id = \(id)",
            orThrow: .lineNotFound(id))
    }

    /// Records when one meeting stopped recording, the state it moves to, sorting while its voices are sorted or else ready, and why it stopped when it stopped on its own; an unknown id throws `meetingNotFound`.
    public func endMeeting(
        id: UUID, at date: Date, state: MeetingRecord.State, ending: MeetingRecord.Ending? = nil
    ) throws {
        try Self.requireExportable([date])
        // ADR 0007 D115
        try queue.execute(
            """
            UPDATE meetings SET endedAt = \(date.timeIntervalSinceReferenceDate),
                state = \(state.rawValue), ending = \(ending?.rawValue)
            WHERE id = \(id.uuidString)
            """, orThrow: .meetingNotFound(id))
        Log.store.info(
            "Ended meeting \(id.uuidString, privacy: .public), \(state.rawValue, privacy: .public)"
        )
    }

    // ADR 0007 D113
    /// Gives one meeting `title` only if it has none, and returns whether it did; an unknown id throws `meetingNotFound`.
    @discardableResult
    public func titleUntitledMeeting(id: UUID, _ title: String) throws -> Bool {
        try write(to: id) { db -> Bool in
            try db.execute(
                sql: "UPDATE meetings SET title = ? WHERE id = ? AND title IS NULL",
                arguments: [title, id.uuidString])
            return db.changesCount > 0
        }
    }

    // ADR 0016 D16
    package func finishUnsortedRecording(_ meeting: UUID, at date: Date) throws {
        try Self.requireExportable([date])
        try queue.execute(
            """
            UPDATE meetings SET endedAt = \(date.timeIntervalSinceReferenceDate), state = 'ready'
            WHERE id = \(meeting.uuidString) AND state = 'recording'
            """, orThrow: .meetingNotFound(meeting))
    }

    // ADR 0007 D121
    /// The newest `limit` meetings with counts and speakers, the speakers' voices left unread: `voice` and `speech` are nil whether or not a speaker has them. Pass the last start and id to continue through ties.
    public func meetings(
        limit: Int, before: Date? = nil, beforeID: UUID? = nil
    ) throws -> [MeetingSummary] {
        try queue.read { db in
            var listed = self.listed.withLock { $0 }
            try listed.forgetChanged(db)
            let meetings = try Self.newest(limit, before: before, beforeID: beforeID, db)
            let unread = meetings.filter { listed.summaries[$0.id] == nil }
            let speakers = try Self.speakers(of: unread.map(\.id), voices: false, db)
            for meeting in unread {
                listed.summaries[meeting.id] = try Self.summary(
                    of: meeting, speakers: speakers[meeting.id] ?? [], db)
            }
            self.listed.withLock { $0 = listed }
            return meetings.compactMap { listed.summaries[$0.id] }
        }
    }

    // ADR 0007 D104
    private static func newest(
        _ limit: Int, before: Date?, beforeID: UUID?, holding: SQL = "1", _ db: Database
    ) throws -> [MeetingRecord] {
        let start = before?.timeIntervalSinceReferenceDate ?? .infinity
        let last = beforeID?.uuidString ?? ""
        return try SQLRequest<MeetingRow>(
            literal: """
                SELECT * FROM meetings
                WHERE (startedAt, id) < (\(start), \(last)) AND \(holding)
                ORDER BY startedAt DESC, id DESC LIMIT \(limit)
                """
        ).fetchAll(db).map { try $0.record() }
    }

    // ADR 0007 D121
    private static func summary(
        of meeting: MeetingRecord, speakers: [MeetingSpeakerRecord], _ db: Database
    ) throws -> MeetingSummary {
        let statement = try db.cachedStatement(
            sql: """
                SELECT
                    (SELECT COUNT(*) FROM meeting_lines WHERE meetingID = :id) AS lineCount,
                    CASE WHEN :ended THEN NULL ELSE
                        (SELECT MAX(endSeconds) FROM meeting_lines WHERE meetingID = :id)
                    END AS lastEnd,
                    (SELECT text FROM meeting_lines WHERE meetingID = :id
                        ORDER BY startSeconds, id LIMIT 1) AS firstLine,
                    (SELECT text FROM meeting_lines WHERE meetingID = :id
                        ORDER BY startSeconds DESC, id DESC LIMIT 1) AS lastLine,
                    CASE WHEN :unsorted THEN NULL ELSE
                        (SELECT speakerID FROM meeting_lines WHERE meetingID = :id
                            AND track = 'you' AND speakerID IS NOT NULL
                            ORDER BY startSeconds, id LIMIT 1)
                    END AS you
                """)
        guard
            let row = try Row.fetchOne(
                statement,
                arguments: [
                    "id": meeting.id.uuidString, "ended": meeting.endedAt != nil,
                    "unsorted": speakers.isEmpty,
                ])
        else { throw TakeStoreError.meetingNotFound(meeting.id) }
        let lastEnd: Double? = row["lastEnd"]
        return MeetingSummary(
            meeting: meeting,
            duration: meeting.endedAt.map { $0.timeIntervalSince(meeting.startedAt) }
                ?? lastEnd ?? 0,
            lineCount: row["lineCount"], speakers: speakers, firstLine: row["firstLine"],
            lastLine: row["lastLine"], you: row.uuid("you"))
    }

    /// Whether the store has any meetings.
    public func hasMeetings() throws -> Bool {
        try queue.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM meetings)") == true
        }
    }

    /// One meeting's record without its speakers or lines, or nil.
    public func meetingRecord(id: UUID) throws -> MeetingRecord? {
        try queue.read { db in try Self.record(of: id, db) }
    }

    // ADR 0007 D121
    /// One meeting with its speakers in label order and its lines in time order, or nil; with `words` false the lines' words are left unread and empty, so never store or export such a transcript.
    public func meeting(id: UUID, words: Bool = true) throws -> MeetingTranscript? {
        try queue.read { db in
            guard let meeting = try Self.record(of: id, db) else { return nil }
            return MeetingTranscript(
                meeting: meeting, speakers: try Self.speakers(of: [id], db)[id] ?? [],
                lines: try Self.lines(of: id, words: words, db).map { try $0.record() })
        }
    }

    /// Everything stored for one meeting, as `restore(_:)` takes it back, or nil.
    public func storedMeeting(id: UUID) throws -> StoredMeeting? {
        let read = try queue.read { db -> (StoredMeeting, [MeetingLineRow])? in
            guard let meeting = try Self.record(of: id, db) else { return nil }
            let stored = StoredMeeting(
                meeting: meeting, speakers: try Self.speakers(of: [id], db)[id] ?? [], lines: [],
                names: try Self.meetingNames(of: id, db),
                marks: try Self.speakingMarks(of: id, db), bookmarks: try Self.bookmarks(of: id, db)
            )
            return (stored, try Self.lines(of: id, words: true, db))
        }
        guard let (meeting, lines) = read else { return nil }
        var stored = meeting
        stored.lines = try lines.map { try $0.record() }
        return stored
    }

    private static func record(of id: UUID, _ db: Database) throws -> MeetingRecord? {
        try MeetingRow.fetchOne(db, key: id.uuidString)?.record()
    }

    private static func lines(of id: UUID, words: Bool, _ db: Database) throws -> [MeetingLineRow] {
        try MeetingLineRow.fetchAll(
            db,
            sql: """
                SELECT \(words ? "*" : MeetingLineRow.wordless) FROM meeting_lines
                WHERE meetingID = ? ORDER BY startSeconds, id
                """,
            arguments: [id.uuidString])
    }

    // ADR 0007 D110
    /// Puts back a meeting `deleteMeeting(id:)` removed, with its speakers, lines under their own ids, names, speaking marks and bookmarks, in one transaction; a meeting or line id already stored throws and stores nothing.
    public func restore(_ stored: StoredMeeting) throws {
        let meeting = stored.meeting
        try insert(stored)
        Log.store.info("Restored meeting \(meeting.id.uuidString, privacy: .public)")
    }

    private func insert(_ stored: StoredMeeting) throws {
        let id = stored.meeting.id
        try Self.requireExportable([stored.meeting.startedAt, stored.meeting.endedAt])
        try Self.requireExportable(seconds: stored.lines.flatMap { [$0.start, $0.end] })
        try Self.requireExportable(seconds: stored.marks.flatMap { [$0.start, $0.end] })
        try stored.bookmarks.forEach(Self.requireBookmark)
        let words = try stored.lines.map { try MeetingLineRow.data($0.words) }
        try queue.write { db in
            try MeetingRow(stored.meeting).insert(db)
            for speaker in stored.speakers {
                try MeetingSpeakerRow(speaker, meetingID: id).insert(db)
            }
            for (line, words) in zip(stored.lines, words) {
                try Self.insert(line, id: line.id, words: words, to: id, db)
            }
            for name in stored.names {
                try db.execute(
                    sql: "INSERT INTO meeting_names (meetingID, name, source) VALUES (?, ?, ?)",
                    arguments: [id.uuidString, name.name, name.source.rawValue])
            }
            try Self.insert(stored.marks, to: id, db)
            for offset in stored.bookmarks { try Self.insert(bookmark: offset, to: id, db) }
        }
    }

    private static func insert(
        _ line: MeetingLineRecord, id: Int64?, words: Data?, to meeting: UUID, _ db: Database
    ) throws {
        try db.execute(
            literal: """
                INSERT INTO meeting_lines
                    (id, meetingID, track, speakerID, startSeconds, endSeconds, heard, text, words,
                     edited)
                VALUES (\(id), \(meeting.uuidString), \(line.track.rawValue),
                    \(line.speakerID?.uuidString), \(line.start), \(line.end), \(line.heard),
                    \(line.text), \(words), \(line.edited))
                """)
    }

    private static func insert(_ marks: [SpeakingMark], to meeting: UUID, _ db: Database) throws {
        for mark in marks {
            try db.execute(
                literal: """
                    INSERT INTO meeting_marks (meetingID, name, startSeconds, endSeconds)
                    VALUES (\(meeting.uuidString), \(mark.name), \(mark.start), \(mark.end))
                    """)
        }
    }

    private static func insert(
        bookmark offset: TimeInterval, to meeting: UUID, _ db: Database
    ) throws {
        try db.execute(
            sql: "INSERT INTO meeting_bookmarks (meetingID, offsetSeconds) VALUES (?, ?)",
            arguments: [meeting.uuidString, offset])
    }

    private static func requireBookmark(_ offset: TimeInterval) throws {
        guard offset.isFinite, offset >= 0 else { throw TakeStoreError.invalidMeetingTime }
    }

    private static func requireExportable(
        _ dates: [Date?] = [], seconds: [TimeInterval] = []
    ) throws {
        guard dates.compactMap(\.self).allSatisfy(Exporter.canRepresentDate),
            seconds.allSatisfy(\.isFinite)
        else { throw TakeStoreError.invalidMeetingTime }
    }

    // ADR 0007 D104
    /// The newest `limit` meetings with matching lines. Pass the last start and id to continue through ties.
    public func meetings(
        matching query: String, limit: Int, before: Date, beforeID: UUID? = nil
    ) throws -> [MeetingTranscript] {
        let pattern = Self.likePattern(query)
        let holds: SQL =
            "(text LIKE \(pattern) ESCAPE '\\' OR heard LIKE \(pattern) ESCAPE '\\')"
        return try queue.read { db in
            let meetings = try Self.newest(
                limit, before: before, beforeID: beforeID,
                holding: """
                    EXISTS (SELECT 1 FROM meeting_lines
                        WHERE meetingID = meetings.id AND \(holds))
                    """, db)
            guard !meetings.isEmpty else { return [] }
            let ids = meetings.map(\.id.uuidString)
            let rows = try SQLRequest<MeetingLineRow>(
                literal: """
                    SELECT * FROM meeting_lines WHERE meetingID IN \(ids) AND \(holds)
                    ORDER BY startSeconds, id
                    """
            ).fetchAll(db)
            let lines = Dictionary(grouping: rows, by: \.meetingID)
            let speakers = try Self.speakers(of: meetings.map(\.id), db)
            return try meetings.map { meeting in
                MeetingTranscript(
                    meeting: meeting, speakers: speakers[meeting.id] ?? [],
                    lines: try (lines[meeting.id.uuidString] ?? []).map { try $0.record() })
            }
        }
    }

    /// Adds names the call showed for `meeting`; a name already there keeps its first source. An unknown meeting throws `meetingNotFound`.
    public func addMeetingNames(_ names: [MeetingName], to meeting: UUID) throws {
        try write(to: meeting) { db in
            for name in names {
                try db.execute(
                    literal: """
                        INSERT OR IGNORE INTO meeting_names (meetingID, name, source)
                        VALUES (\(meeting.uuidString), \(name.name), \(name.source.rawValue))
                        """)
            }
        }
    }

    /// Adds spans when Google Meet showed someone speaking in `meeting`; an unknown meeting throws `meetingNotFound`.
    public func addSpeakingMarks(_ marks: [SpeakingMark], to meeting: UUID) throws {
        try Self.requireExportable(seconds: marks.flatMap { [$0.start, $0.end] })
        try write(to: meeting) { db in try Self.insert(marks, to: meeting, db) }
    }

    // ADR 0007 D112
    /// Saves the time of a bookmark in seconds since the meeting began.
    public func addBookmark(at offset: TimeInterval, to meeting: UUID) throws {
        try Self.requireBookmark(offset)
        try write(to: meeting) { db in try Self.insert(bookmark: offset, to: meeting, db) }
    }

    /// Bookmark offsets for the meeting, in time order.
    public func bookmarks(of meeting: UUID) throws -> [TimeInterval] {
        try queue.read { db in try Self.bookmarks(of: meeting, db) }
    }

    private static func bookmarks(of meeting: UUID, _ db: Database) throws -> [TimeInterval] {
        try Double.fetchAll(
            db,
            sql: """
                SELECT offsetSeconds FROM meeting_bookmarks WHERE meetingID = ?
                ORDER BY offsetSeconds, id
                """,
            arguments: [meeting.uuidString])
    }

    // ADR 0007 D105
    /// Replaces `meeting`'s speakers with `speakers` and points each line in `lines` at its speaker, in one transaction; every other line is left with no speaker, and a failure leaves the speakers and lines as they were.
    public func replaceSpeakers(
        of meeting: UUID, with speakers: [MeetingSpeakerRecord], lines: [Int64: UUID]
    ) throws {
        try Self.requireSpeakers(of: lines, in: speakers)
        try write(to: meeting) { db in
            try Self.writeSpeakers(of: meeting, speakers: speakers, lines: lines, db)
        }
        Log.store.info(
            "Sorted meeting \(meeting.uuidString, privacy: .public) into \(speakers.count) speakers"
        )
    }

    // ADR 0016 D28
    /// Replaces a recording meeting's speakers with the ones its live panel shows as of `reading`, which counts up through the call, and points each line in `lines` at its speaker, in one transaction; every other line is left with no speaker. A meeting no longer recording throws `meetingNotRecording`, and a reading older than one already kept throws `liveSpeakersOutdated`; both keep what the meeting has, so a write that reaches the store late never replaces a newer reading or the speakers sorted at its end.
    public func keepLiveSpeakers(
        of meeting: UUID, reading: Int, speakers: [MeetingSpeakerRecord], lines: [Int64: UUID]
    ) throws {
        try Self.requireSpeakers(of: lines, in: speakers)
        try queue.write { db in
            let state = try String.fetchOne(
                db, sql: "SELECT state FROM meetings WHERE id = ?", arguments: [meeting.uuidString])
            guard let state else { throw TakeStoreError.meetingNotFound(meeting) }
            guard state == MeetingRecord.State.recording.rawValue else {
                throw TakeStoreError.meetingNotRecording(meeting)
            }
            let last = liveReadings.withLock { $0[meeting] } ?? reading
            guard reading >= last else {
                throw TakeStoreError.liveSpeakersOutdated(meeting)
            }
            try Self.writeSpeakers(of: meeting, speakers: speakers, lines: lines, db)
            liveReadings.withLock { $0[meeting] = reading }
        }
    }

    // ADR 0016 D16
    /// Writes a sorting meeting's speaker assignments and moves it to ready in one transaction.
    public func completeSpeakerSorting(
        of meeting: UUID, speakers: [MeetingSpeakerRecord], lines: [Int64: UUID]
    ) throws {
        try Self.requireSpeakers(of: lines, in: speakers)
        try queue.write { db in
            try Self.readyAfterSorting(meeting, db)
            try Self.writeSpeakers(of: meeting, speakers: speakers, lines: lines, db)
        }
    }

    package func completeUnsortedMeeting(_ meeting: UUID) throws {
        try queue.write { db in try Self.readyAfterSorting(meeting, db) }
    }

    private static func readyAfterSorting(_ meeting: UUID, _ db: Database) throws {
        try db.execute(
            sql: "UPDATE meetings SET state = 'ready' WHERE id = ? AND state = 'sorting'",
            arguments: [meeting.uuidString])
        guard db.changesCount > 0 else { throw TakeStoreError.meetingNotSorting(meeting) }
    }

    private static func requireSpeakers(
        of lines: [Int64: UUID], in speakers: [MeetingSpeakerRecord]
    ) throws {
        if let unknown = Set(lines.values).subtracting(speakers.map(\.id)).first {
            throw TakeStoreError.speakerNotFound(unknown)
        }
    }

    // ADR 0016 D28
    private static func writeSpeakers(
        of meeting: UUID, speakers: [MeetingSpeakerRecord], lines: [Int64: UUID], _ db: Database
    ) throws {
        let rows = speakers.map { MeetingSpeakerRow($0, meetingID: meeting) }
        let stored = try MeetingSpeakerRow.fetchAll(
            db, sql: "SELECT * FROM meeting_speakers WHERE meetingID = ?",
            arguments: [meeting.uuidString])
        for row in stored where !rows.contains(row) { try row.delete(db) }
        for row in rows where !stored.contains(row) { try row.insert(db) }
        let current = try Row.fetchAll(
            db, sql: "SELECT id, speakerID FROM meeting_lines WHERE meetingID = ?",
            arguments: [meeting.uuidString])
        if let line = Set(lines.keys).subtracting(current.map { $0["id"] as Int64 }).min() {
            throw TakeStoreError.lineNotFound(line)
        }
        for row in current {
            let line: Int64 = row["id"]
            let speaker: String? = row["speakerID"]
            let wanted = lines[line]?.uuidString
            guard speaker != wanted else { continue }
            try db.execute(
                sql: "UPDATE meeting_lines SET speakerID = ? WHERE id = ?",
                arguments: [wanted, line])
        }
    }

    /// Names one speaker, and so every line of that voice, and drops the clue to its name; nil takes the name away. An unknown id throws `speakerNotFound`.
    public func renameSpeaker(
        id: UUID, to name: String?, source: MeetingSpeakerRecord.NameSource = .person
    ) throws {
        try queue.execute(Self.naming(id, name, from: source), orThrow: .speakerNotFound(id))
    }

    // ADR 0007 D120
    private static func naming(
        _ speaker: UUID, _ name: String?, from source: MeetingSpeakerRecord.NameSource
    ) -> SQL {
        let nameSource = name.map { _ in source.rawValue }
        return """
            UPDATE meeting_speakers
            SET name = \(name), nameSource = \(nameSource),
                clueName = NULL, clueKind = NULL, clueLine = NULL, clueWords = NULL
            WHERE id = \(speaker.uuidString)
            """
    }

    // ADR 0007 D111
    /// Gives the lines of `track` in `meeting` that have no speaker a name the person typed: they join `speaker`, which takes `name`, or with no `speaker` a new speaker numbered after the meeting's others, in one transaction. Returns that speaker's id; an unknown meeting throws `meetingNotFound`, a speaker the meeting does not have `speakerNotFound`.
    @discardableResult
    public func nameUnsortedLines(
        of meeting: UUID, track: MeetingLineRecord.Track, speaker: UUID? = nil, to name: String
    ) throws -> UUID {
        let named = try write(to: meeting) { db -> UUID in
            let id: UUID
            if let speaker {
                try Self.requireSpeaker(speaker, of: meeting, db)
                try db.execute(literal: Self.naming(speaker, name, from: .person))
                id = speaker
            } else {
                let last =
                    try Int.fetchOne(
                        db, sql: "SELECT MAX(label) FROM meeting_speakers WHERE meetingID = ?",
                        arguments: [meeting.uuidString]) ?? 0
                let record = MeetingSpeakerRecord(label: last + 1, name: name, nameSource: .person)
                try MeetingSpeakerRow(record, meetingID: meeting).insert(db)
                id = record.id
            }
            try db.execute(
                sql: """
                    UPDATE meeting_lines SET speakerID = ?
                    WHERE meetingID = ? AND track = ? AND speakerID IS NULL
                    """,
                arguments: [id.uuidString, meeting.uuidString, track.rawValue])
            return id
        }
        Log.store.info(
            "Named the \(track.rawValue, privacy: .public) lines of meeting \(meeting.uuidString, privacy: .public)"
        )
        return named
    }

    /// Removes one meeting with its speakers, lines, names and marks; an unknown id is not an error.
    public func deleteMeeting(id: UUID) throws {
        try queue.execute("DELETE FROM meetings WHERE id = \(id.uuidString)")
        Log.store.info("Deleted meeting \(id.uuidString, privacy: .public)")
    }

    // ADR 0007 D106
    /// Removes every meeting that started before `date` and is no longer recording or sorting, with everything stored for it, and returns how many it removed.
    @discardableResult
    public func deleteMeetings(startedBefore date: Date) throws -> Int {
        var removed = 0
        while true {
            // ADR 0007 D124
            try queue.giveWay()
            let gone = try queue.execute(
                """
                DELETE FROM meetings WHERE id = (
                    SELECT id FROM meetings
                    WHERE startedAt < \(date.timeIntervalSinceReferenceDate)
                        AND state NOT IN ('recording', 'sorting')
                    ORDER BY startedAt LIMIT 1)
                """)
            guard gone > 0 else { break }
            removed += gone
        }
        if removed > 0 {
            Log.store.info("Deleted \(removed) meetings past their keeping")
        }
        return removed
    }

    // ADR 0007 D107
    /// Marks every unfinished meeting as interrupted, keeping its lines and any recorded end time.
    @discardableResult
    public func interruptUnfinishedMeetings() throws -> Int {
        let marked = try queue.execute(
            "UPDATE meetings SET state = 'interrupted' WHERE state IN ('recording', 'sorting')")
        if marked > 0 {
            Log.store.notice("Marked \(marked) unfinished meetings interrupted")
        }
        return marked
    }

    private func write<T>(to meeting: UUID, _ updates: (Database) throws -> T) throws -> T {
        try queue.write { db -> T in
            let found = try Bool.fetchOne(
                db, sql: "SELECT EXISTS (SELECT 1 FROM meetings WHERE id = ?)",
                arguments: [meeting.uuidString])
            guard found == true else { throw TakeStoreError.meetingNotFound(meeting) }
            return try updates(db)
        }
    }

    private static func requireSpeaker(_ id: UUID, of meeting: UUID, _ db: Database) throws {
        let found = try Bool.fetchOne(
            db,
            sql: "SELECT EXISTS (SELECT 1 FROM meeting_speakers WHERE id = ? AND meetingID = ?)",
            arguments: [id.uuidString, meeting.uuidString])
        guard found == true else { throw TakeStoreError.speakerNotFound(id) }
    }

    private static func speakers(
        of meetings: [UUID], voices: Bool = true, _ db: Database
    ) throws -> [UUID: [MeetingSpeakerRecord]] {
        guard !meetings.isEmpty else { return [:] }
        let rows = try MeetingSpeakerRow.fetchAll(
            db,
            sql: """
                SELECT \(voices ? "*" : MeetingSpeakerRow.voiceless) FROM meeting_speakers
                WHERE meetingID IN (\(databaseQuestionMarks(count: meetings.count)))
                ORDER BY label
                """,
            arguments: StatementArguments(meetings.map(\.uuidString)))
        var speakers: [UUID: [MeetingSpeakerRecord]] = [:]
        for row in rows {
            guard let meeting = UUID(uuidString: row.meetingID) else {
                throw TakeStoreError.corruptRow(id: row.id, reason: "meeting id is not a UUID")
            }
            speakers[meeting, default: []].append(try row.record())
        }
        return speakers
    }

    static func meetingNames(of meeting: UUID, _ db: Database) throws -> [MeetingName] {
        try Row.fetchAll(
            db, sql: "SELECT name, source FROM meeting_names WHERE meetingID = ? ORDER BY name",
            arguments: [meeting.uuidString]
        ).compactMap { row in
            // ADR 0007 D117
            MeetingName.Source(rawValue: row["source"]).map {
                MeetingName(name: row["name"], source: $0)
            }
        }
    }

    static func speakingMarks(of meeting: UUID, _ db: Database) throws -> [SpeakingMark] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT name, startSeconds, endSeconds FROM meeting_marks WHERE meetingID = ?
                ORDER BY startSeconds, rowid
                """,
            arguments: [meeting.uuidString]
        ).map { SpeakingMark(name: $0["name"], start: $0["startSeconds"], end: $0["endSeconds"]) }
    }
}
