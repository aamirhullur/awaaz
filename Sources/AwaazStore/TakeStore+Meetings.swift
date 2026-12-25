import AwaazCore
import Foundation
import GRDB
import Synchronization
import os

extension TakeStore {
    /// Stores a new meeting with its first speakers, such as You; an id already stored throws.
    public func createMeeting(
        _ meeting: MeetingRecord, speakers: [MeetingSpeakerRecord] = []
    )
        throws
    {
        guard Exporter.canRepresentDate(meeting.startedAt),
            meeting.endedAt.map(Exporter.canRepresentDate) != false
        else { throw TakeStoreError.invalidMeetingTime }
        try queue.write { db in
            try MeetingRow(meeting).insert(db)
            for speaker in speakers {
                try MeetingSpeakerRow(speaker, meetingID: meeting.id).insert(db)
            }
        }
        Log.store.info("Created meeting \(meeting.id.uuidString, privacy: .public)")
    }

    /// Stores one line of `meeting` as its text arrives and returns the line's id; an unknown meeting throws `meetingNotFound`, a speaker the meeting does not have `speakerNotFound`.
    @discardableResult
    public func appendLine(
        to meeting: UUID, track: MeetingLineRecord.Track, speakerID: UUID? = nil,
        start: TimeInterval, end: TimeInterval, heard: String, text: String,
        words: [MeetingWord] = []
    ) throws -> Int64 {
        guard start.isFinite, end.isFinite else { throw TakeStoreError.invalidMeetingTime }
        let words = try MeetingLineRow.data(words)
        return try queue.write { db in
            try Self.requireMeeting(meeting, db)
            if let speakerID {
                try Self.requireSpeaker(speakerID, of: meeting, db)
            }
            try db.execute(
                sql: """
                    INSERT INTO meeting_lines
                        (meetingID, track, speakerID, startSeconds, endSeconds, heard, text, words)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    meeting.uuidString, track.rawValue, speakerID?.uuidString, start, end, heard,
                    text, words,
                ])
            return db.lastInsertedRowID
        }
    }

    /// Replaces one line's text with the person's fix and marks it edited; an unknown id throws `lineNotFound`.
    public func updateLine(id: Int64, text: String) throws {
        let changed = try queue.write { db -> Int in
            try db.execute(
                sql: "UPDATE meeting_lines SET text = ?, edited = 1 WHERE id = ?",
                arguments: [text, id])
            return db.changesCount
        }
        guard changed > 0 else { throw TakeStoreError.lineNotFound(id) }
    }

    /// Records when one meeting stopped recording, the state it moves to, sorting while its voices are sorted or else ready, and why it stopped when it stopped on its own; an unknown id throws `meetingNotFound`.
    public func endMeeting(
        id: UUID, at date: Date, state: MeetingRecord.State, ending: MeetingRecord.Ending? = nil
    ) throws {
        guard Exporter.canRepresentDate(date) else { throw TakeStoreError.invalidMeetingTime }
        // ADR 0007 D115
        try updateMeeting(
            id, sql: "UPDATE meetings SET endedAt = ?, state = ?, ending = ? WHERE id = ?",
            arguments: [
                date.timeIntervalSinceReferenceDate, state.rawValue, ending?.rawValue,
                id.uuidString,
            ])
        Log.store.info(
            "Ended meeting \(id.uuidString, privacy: .public), \(state.rawValue, privacy: .public)"
        )
    }

    // ADR 0007 D113
    /// Gives one meeting `title` only if it has none, and returns whether it did; an unknown id throws `meetingNotFound`.
    @discardableResult
    public func titleUntitledMeeting(id: UUID, _ title: String) throws -> Bool {
        try queue.write { db in
            try Self.requireMeeting(id, db)
            try db.execute(
                sql: "UPDATE meetings SET title = ? WHERE id = ? AND title IS NULL",
                arguments: [title, id.uuidString])
            return db.changesCount > 0
        }
    }

    // ADR 0016 D16
    package func finishUnsortedRecording(_ meeting: UUID, at date: Date) throws {
        guard Exporter.canRepresentDate(date) else { throw TakeStoreError.invalidMeetingTime }
        try updateMeeting(
            meeting,
            sql:
                "UPDATE meetings SET endedAt = ?, state = 'ready' WHERE id = ? AND state = 'recording'",
            arguments: [date.timeIntervalSinceReferenceDate, meeting.uuidString])
    }

    // ADR 0007 D121
    /// The newest `limit` meetings with counts and speakers, the speakers' voices left unread: `voice` and `speech` are nil whether or not a speaker has them. Pass the last start and id to continue through ties. A settled meeting whose record and speakers are as in `known`, summaries an earlier call returned, is given back from there without reading its lines.
    public func meetings(
        limit: Int, before: Date? = nil, beforeID: UUID? = nil, known: [MeetingSummary] = []
    ) throws
        -> [MeetingSummary]
    {
        let known = Dictionary(
            known.map { ($0.meeting.id, $0) }, uniquingKeysWith: { first, _ in first })
        return try queue.read { db in
            let meetings = try MeetingRow.fetchAll(
                db,
                sql: """
                    SELECT * FROM meetings WHERE (startedAt, id) < (?, ?)
                    ORDER BY startedAt DESC, id DESC LIMIT ?
                    """,
                arguments: [
                    before?.timeIntervalSinceReferenceDate ?? Double.infinity,
                    beforeID?.uuidString ?? "", limit,
                ]
            ).map { try $0.record() }
            let speakers = try Self.speakers(of: meetings.map(\.id), voices: false, db)
            return try meetings.map { meeting in
                let speakers = speakers[meeting.id] ?? []
                if let known = known[meeting.id], meeting.state.isSettled,
                    known.meeting == meeting, known.speakers == speakers
                {
                    return known
                }
                return try Self.summary(of: meeting, speakers: speakers, db)
            }
        }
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
            lastLine: row["lastLine"],
            you: (row["you"] as String?).flatMap(UUID.init(uuidString:)))
    }

    /// Whether the store has any meetings.
    public func hasMeetings() throws -> Bool {
        try queue.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM meetings)") == true
        }
    }

    /// One meeting's record without its speakers or lines, or nil.
    public func meetingRecord(id: UUID) throws -> MeetingRecord? {
        try queue.read { db in try MeetingRow.fetchOne(db, key: id.uuidString)?.record() }
    }

    // ADR 0007 D121
    /// One meeting with its speakers in label order and its lines in time order, or nil; with `words` false the lines' words are left unread and empty, so never store or export such a transcript.
    public func meeting(id: UUID, words: Bool = true) throws -> MeetingTranscript? {
        try queue.read { db in
            guard let row = try MeetingRow.fetchOne(db, key: id.uuidString) else { return nil }
            return MeetingTranscript(
                meeting: try row.record(), speakers: try Self.speakers(of: [id], db)[id] ?? [],
                lines: try MeetingLineRow.fetchAll(
                    db,
                    sql: """
                        SELECT \(words ? "*" : MeetingLineRow.wordless) FROM meeting_lines
                        WHERE meetingID = ? ORDER BY startSeconds, id
                        """,
                    arguments: [id.uuidString]
                ).map { try $0.record() })
        }
    }

    /// Everything stored for one meeting, as `restore(_:)` takes it back, or nil.
    public func storedMeeting(id: UUID) throws -> StoredMeeting? {
        let read = try queue.read {
            db -> (
                MeetingRecord, [MeetingName], [SpeakingMark], [TimeInterval],
                [MeetingSpeakerRecord], [MeetingLineRow]
            )? in
            guard let row = try MeetingRow.fetchOne(db, key: id.uuidString) else { return nil }
            return (
                try row.record(), try Self.meetingNames(of: id, db),
                try Self.speakingMarks(of: id, db), try Self.bookmarks(of: id, db),
                try Self.speakers(of: [id], db)[id] ?? [],
                try MeetingLineRow.fetchAll(
                    db,
                    sql:
                        "SELECT * FROM meeting_lines WHERE meetingID = ? ORDER BY startSeconds, id",
                    arguments: [id.uuidString])
            )
        }
        guard let (meeting, names, marks, bookmarks, speakers, lines) = read else { return nil }
        return StoredMeeting(
            meeting: meeting, speakers: speakers, lines: try lines.map { try $0.record() },
            names: names, marks: marks, bookmarks: bookmarks)
    }

    // ADR 0007 D110
    /// Puts back a meeting `deleteMeeting(id:)` removed, with its speakers, lines under their own ids, names, speaking marks and bookmarks, in one transaction; a meeting or line id already stored throws and stores nothing.
    public func restore(_ stored: StoredMeeting) throws {
        let meeting = stored.meeting
        guard Exporter.canRepresentDate(meeting.startedAt),
            meeting.endedAt.map(Exporter.canRepresentDate) != false,
            stored.lines.allSatisfy({ $0.start.isFinite && $0.end.isFinite }),
            stored.marks.allSatisfy({ $0.start.isFinite && $0.end.isFinite }),
            stored.bookmarks.allSatisfy({ $0.isFinite && $0 >= 0 })
        else { throw TakeStoreError.invalidMeetingTime }
        let words = try stored.lines.map { try MeetingLineRow.data($0.words) }
        try queue.write { db in
            try MeetingRow(meeting).insert(db)
            for speaker in stored.speakers {
                try MeetingSpeakerRow(speaker, meetingID: meeting.id).insert(db)
            }
            for (line, words) in zip(stored.lines, words) {
                try db.execute(
                    sql: """
                        INSERT INTO meeting_lines
                            (id, meetingID, track, speakerID, startSeconds, endSeconds, heard,
                             text, words, edited)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        line.id, meeting.id.uuidString, line.track.rawValue,
                        line.speakerID?.uuidString, line.start, line.end, line.heard, line.text,
                        words, line.edited,
                    ])
            }
            for name in stored.names {
                try db.execute(
                    sql: "INSERT INTO meeting_names (meetingID, name, source) VALUES (?, ?, ?)",
                    arguments: [meeting.id.uuidString, name.name, name.source.rawValue])
            }
            for mark in stored.marks {
                try db.execute(
                    sql: """
                        INSERT INTO meeting_marks (meetingID, name, startSeconds, endSeconds)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [meeting.id.uuidString, mark.name, mark.start, mark.end])
            }
            for offset in stored.bookmarks {
                try db.execute(
                    sql: "INSERT INTO meeting_bookmarks (meetingID, offsetSeconds) VALUES (?, ?)",
                    arguments: [meeting.id.uuidString, offset])
            }
        }
        Log.store.info("Restored meeting \(meeting.id.uuidString, privacy: .public)")
    }

    // ADR 0007 D104
    /// The newest `limit` meetings with matching lines. Pass the last start and id to continue through ties.
    public func meetings(
        matching query: String, limit: Int, before: Date, beforeID: UUID? = nil
    ) throws
        -> [MeetingTranscript]
    {
        let pattern = Self.likePattern(query)
        return try queue.read { db in
            let meetings = try MeetingRow.fetchAll(
                db,
                sql: """
                    SELECT * FROM meetings
                    WHERE (startedAt, id) < (?, ?) AND EXISTS (
                        SELECT 1 FROM meeting_lines
                        WHERE meetingID = meetings.id
                          AND (text LIKE ? ESCAPE '\\' OR heard LIKE ? ESCAPE '\\'))
                    ORDER BY startedAt DESC, id DESC LIMIT ?
                    """,
                arguments: [
                    before.timeIntervalSinceReferenceDate, beforeID?.uuidString ?? "", pattern,
                    pattern, limit,
                ]
            ).map { try $0.record() }
            guard !meetings.isEmpty else { return [] }
            let ids = meetings.map(\.id.uuidString)
            let lines = try MeetingLineRow.fetchAll(
                db,
                sql: """
                    SELECT * FROM meeting_lines
                    WHERE meetingID IN (\(databaseQuestionMarks(count: ids.count)))
                      AND (text LIKE ? ESCAPE '\\' OR heard LIKE ? ESCAPE '\\')
                    ORDER BY startSeconds, id
                    """,
                arguments: StatementArguments(ids + [pattern, pattern]))
            let linesByMeeting = Dictionary(grouping: lines, by: \.meetingID)
            let speakers = try Self.speakers(of: meetings.map(\.id), db)
            return try meetings.map { meeting in
                MeetingTranscript(
                    meeting: meeting, speakers: speakers[meeting.id] ?? [],
                    lines: try (linesByMeeting[meeting.id.uuidString] ?? []).map {
                        try $0.record()
                    })
            }
        }
    }

    /// Adds names the call showed for `meeting`; a name already there keeps its first source. An unknown meeting throws `meetingNotFound`.
    public func addMeetingNames(_ names: [MeetingName], to meeting: UUID) throws {
        try queue.write { db in
            try Self.requireMeeting(meeting, db)
            for name in names {
                try db.execute(
                    sql: """
                        INSERT OR IGNORE INTO meeting_names (meetingID, name, source)
                        VALUES (?, ?, ?)
                        """,
                    arguments: [meeting.uuidString, name.name, name.source.rawValue])
            }
        }
    }

    /// The names stored for `meeting`, sorted.
    public func meetingNames(of meeting: UUID) throws -> [MeetingName] {
        try queue.read { db in try Self.meetingNames(of: meeting, db) }
    }

    /// Adds spans when Google Meet showed someone speaking in `meeting`; an unknown meeting throws `meetingNotFound`.
    public func addSpeakingMarks(_ marks: [SpeakingMark], to meeting: UUID) throws {
        guard marks.allSatisfy({ $0.start.isFinite && $0.end.isFinite }) else {
            throw TakeStoreError.invalidMeetingTime
        }
        try queue.write { db in
            try Self.requireMeeting(meeting, db)
            for mark in marks {
                try db.execute(
                    sql: """
                        INSERT INTO meeting_marks (meetingID, name, startSeconds, endSeconds)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [meeting.uuidString, mark.name, mark.start, mark.end])
            }
        }
    }

    /// The speaking marks stored for `meeting`, in time order.
    public func speakingMarks(of meeting: UUID) throws -> [SpeakingMark] {
        try queue.read { db in try Self.speakingMarks(of: meeting, db) }
    }

    // ADR 0007 D112
    /// Saves the time of a bookmark in seconds since the meeting began.
    public func addBookmark(at offset: TimeInterval, to meeting: UUID) throws {
        guard offset.isFinite, offset >= 0 else { throw TakeStoreError.invalidMeetingTime }
        try queue.write { db in
            try Self.requireMeeting(meeting, db)
            try db.execute(
                sql: "INSERT INTO meeting_bookmarks (meetingID, offsetSeconds) VALUES (?, ?)",
                arguments: [meeting.uuidString, offset])
        }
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
        try Self.validateSpeakerAssignments(speakers: speakers, lines: lines)
        try queue.write { db in
            try Self.requireMeeting(meeting, db)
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
        try Self.validateSpeakerAssignments(speakers: speakers, lines: lines)
        try queue.write { db in
            let state = try String.fetchOne(
                db, sql: "SELECT state FROM meetings WHERE id = ?", arguments: [meeting.uuidString])
            guard let state else { throw TakeStoreError.meetingNotFound(meeting) }
            guard state == MeetingRecord.State.recording.rawValue else {
                throw TakeStoreError.meetingNotRecording(meeting)
            }
            let last = liveReadings.withLock { $0[meeting] }
            guard last.map({ reading >= $0 }) ?? true else {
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
        try Self.validateSpeakerAssignments(speakers: speakers, lines: lines)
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

    // ADR 0016 D28
    private static func writeSpeakers(
        of meeting: UUID, speakers: [MeetingSpeakerRecord], lines: [Int64: UUID], _ db: Database
    ) throws {
        let rows = speakers.map { MeetingSpeakerRow($0, meetingID: meeting) }
        let stored = try MeetingSpeakerRow.fetchAll(
            db, sql: "SELECT * FROM meeting_speakers WHERE meetingID = ?",
            arguments: [meeting.uuidString])
        for row in stored where !rows.contains(row) {
            try db.execute(sql: "DELETE FROM meeting_speakers WHERE id = ?", arguments: [row.id])
        }
        for row in rows where !stored.contains(row) {
            try row.insert(db)
        }
        var missing = Set(lines.keys)
        var changed: [(line: Int64, speaker: String?)] = []
        let current = try Row.fetchCursor(
            db, sql: "SELECT id, speakerID FROM meeting_lines WHERE meetingID = ?",
            arguments: [meeting.uuidString])
        while let row = try current.next() {
            let line: Int64 = row["id"]
            let speaker: String? = row["speakerID"]
            missing.remove(line)
            let wanted = lines[line]?.uuidString
            if speaker != wanted { changed.append((line, wanted)) }
        }
        if let line = missing.min() { throw TakeStoreError.lineNotFound(line) }
        for change in changed {
            try db.execute(
                sql: "UPDATE meeting_lines SET speakerID = ? WHERE id = ?",
                arguments: [change.speaker, change.line])
        }
    }

    private static func validateSpeakerAssignments(
        speakers: [MeetingSpeakerRecord], lines: [Int64: UUID]
    ) throws {
        let given = Set(speakers.map(\.id))
        if let unknown = lines.values.first(where: { !given.contains($0) }) {
            throw TakeStoreError.speakerNotFound(unknown)
        }
    }

    /// Names one speaker, and so every line of that voice, and drops the clue to its name; nil takes the name away. An unknown id throws `speakerNotFound`.
    public func renameSpeaker(
        id: UUID, to name: String?, source: MeetingSpeakerRecord.NameSource = .person
    ) throws {
        let changed = try queue.write { db -> Int in
            try Self.name(id, name, from: source, db)
            return db.changesCount
        }
        guard changed > 0 else { throw TakeStoreError.speakerNotFound(id) }
    }

    // ADR 0007 D120
    private static func name(
        _ speaker: UUID, _ name: String?, from source: MeetingSpeakerRecord.NameSource,
        _ db: Database
    ) throws {
        try db.execute(
            sql: """
                UPDATE meeting_speakers
                SET name = ?, nameSource = ?,
                    clueName = NULL, clueKind = NULL, clueLine = NULL, clueWords = NULL
                WHERE id = ?
                """,
            arguments: [name, name == nil ? nil : source.rawValue, speaker.uuidString])
    }

    // ADR 0007 D111
    /// Gives the lines of `track` in `meeting` that have no speaker a name the person typed: they join `speaker`, which takes `name`, or with no `speaker` a new speaker numbered after the meeting's others, in one transaction. Returns that speaker's id; an unknown meeting throws `meetingNotFound`, a speaker the meeting does not have `speakerNotFound`.
    @discardableResult
    public func nameUnsortedLines(
        of meeting: UUID, track: MeetingLineRecord.Track, speaker: UUID? = nil, to name: String
    ) throws -> UUID {
        let named = try queue.write { db -> UUID in
            try Self.requireMeeting(meeting, db)
            let id: UUID
            if let speaker {
                try Self.requireSpeaker(speaker, of: meeting, db)
                try Self.name(speaker, name, from: .person, db)
                id = speaker
            } else {
                let last =
                    try Int.fetchOne(
                        db, sql: "SELECT MAX(label) FROM meeting_speakers WHERE meetingID = ?",
                        arguments: [meeting.uuidString]) ?? 0
                let record = MeetingSpeakerRecord(
                    label: last + 1, name: name, nameSource: .person)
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
        try queue.write { db in
            try db.execute(sql: "DELETE FROM meetings WHERE id = ?", arguments: [id.uuidString])
        }
        Log.store.info("Deleted meeting \(id.uuidString, privacy: .public)")
    }

    /// Removes every meeting with everything stored for it, and returns how many it removed.
    @discardableResult
    public func deleteAllMeetings() throws -> Int {
        let removed = try queue.write { db -> Int in
            try db.execute(sql: "DELETE FROM meetings")
            return db.changesCount
        }
        Log.store.info("Deleted all \(removed) meetings")
        return removed
    }

    // ADR 0007 D106
    /// Removes every meeting that started before `date` and is no longer recording or sorting, with everything stored for it, and returns how many it removed.
    @discardableResult
    public func deleteMeetings(startedBefore date: Date) throws -> Int {
        let removed = try queue.write { db -> Int in
            try db.execute(
                sql: """
                    DELETE FROM meetings
                    WHERE startedAt < ? AND state NOT IN ('recording', 'sorting')
                    """,
                arguments: [date.timeIntervalSinceReferenceDate])
            return db.changesCount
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
        let marked = try queue.write { db -> Int in
            try db.execute(
                sql: """
                    UPDATE meetings SET state = 'interrupted'
                    WHERE state IN ('recording', 'sorting')
                    """)
            return db.changesCount
        }
        if marked > 0 {
            Log.store.notice("Marked \(marked) unfinished meetings interrupted")
        }
        return marked
    }

    func exportSnapshot() throws -> (
        ids: [UUID], meetings: [StoredMeeting], pending: [PendingFix]
    ) {
        let (ids, rows, pending) = try queue.read { db in
            let ids = try String.fetchAll(
                db, sql: "SELECT id FROM takes ORDER BY startedAt DESC, createdAt DESC")
            return (ids, try Self.meetingExportRows(db), try Self.pendingFixes(db))
        }
        let takeIDs = try ids.map { id in
            guard let uuid = UUID(uuidString: id) else {
                throw TakeStoreError.corruptRow(id: id, reason: "id is not a UUID")
            }
            return uuid
        }
        return (takeIDs, try Self.exportedMeetings(rows), pending)
    }

    func exportedMeetings() throws -> [StoredMeeting] {
        try Self.exportedMeetings(queue.read { try Self.meetingExportRows($0) })
    }

    private struct MeetingExportRows {
        let meetings: [(MeetingRecord, [MeetingName], [SpeakingMark], [TimeInterval])]
        let speakers: [MeetingSpeakerRow]
        let lines: [MeetingLineRow]
    }

    private static func meetingExportRows(_ db: Database) throws -> MeetingExportRows {
        let meetings = try MeetingRow.fetchAll(
            db, sql: "SELECT * FROM meetings ORDER BY startedAt DESC, id DESC"
        ).map { row in
            let meeting = try row.record()
            return (
                meeting, try meetingNames(of: meeting.id, db),
                try speakingMarks(of: meeting.id, db),
                try bookmarks(of: meeting.id, db)
            )
        }
        return MeetingExportRows(
            meetings: meetings,
            speakers: try MeetingSpeakerRow.fetchAll(
                db, sql: "SELECT * FROM meeting_speakers ORDER BY label"),
            lines: try MeetingLineRow.fetchAll(
                db, sql: "SELECT * FROM meeting_lines ORDER BY startSeconds, id"))
    }

    private static func exportedMeetings(_ rows: MeetingExportRows) throws -> [StoredMeeting] {
        let speakers = try byMeeting(rows.speakers)
        let lines = Dictionary(grouping: rows.lines, by: \.meetingID)
        return try rows.meetings.map { meeting, names, marks, bookmarks in
            StoredMeeting(
                meeting: meeting, speakers: speakers[meeting.id] ?? [],
                lines: try (lines[meeting.id.uuidString] ?? []).map { try $0.record() },
                names: names, marks: marks, bookmarks: bookmarks)
        }
    }

    private func updateMeeting(_ id: UUID, sql: String, arguments: StatementArguments) throws {
        let changed = try queue.write { db -> Int in
            try db.execute(sql: sql, arguments: arguments)
            return db.changesCount
        }
        guard changed > 0 else { throw TakeStoreError.meetingNotFound(id) }
    }

    private static func requireMeeting(_ id: UUID, _ db: Database) throws {
        guard try MeetingRow.exists(db, key: id.uuidString) else {
            throw TakeStoreError.meetingNotFound(id)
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
    ) throws -> [UUID:
        [MeetingSpeakerRecord]]
    {
        guard !meetings.isEmpty else { return [:] }
        return try byMeeting(
            MeetingSpeakerRow.fetchAll(
                db,
                sql: """
                    SELECT \(voices ? "*" : MeetingSpeakerRow.voiceless) FROM meeting_speakers
                    WHERE meetingID IN (\(databaseQuestionMarks(count: meetings.count)))
                    ORDER BY label
                    """,
                arguments: StatementArguments(meetings.map(\.uuidString))))
    }

    private static func byMeeting(
        _ rows: [MeetingSpeakerRow]
    ) throws -> [UUID:
        [MeetingSpeakerRecord]]
    {
        var speakers: [UUID: [MeetingSpeakerRecord]] = [:]
        for row in rows {
            guard let meeting = UUID(uuidString: row.meetingID) else {
                throw TakeStoreError.corruptRow(id: row.id, reason: "meeting id is not a UUID")
            }
            speakers[meeting, default: []].append(try row.record())
        }
        return speakers
    }

    private static func meetingNames(of meeting: UUID, _ db: Database) throws -> [MeetingName] {
        try Row.fetchAll(
            db, sql: "SELECT name, source FROM meeting_names WHERE meetingID = ? ORDER BY name",
            arguments: [meeting.uuidString]
        ).compactMap { row -> MeetingName? in
            // ADR 0007 D117
            let source: String = row["source"]
            return MeetingName.Source(rawValue: source).map {
                MeetingName(name: row["name"], source: $0)
            }
        }
    }

    private static func speakingMarks(of meeting: UUID, _ db: Database) throws -> [SpeakingMark] {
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
