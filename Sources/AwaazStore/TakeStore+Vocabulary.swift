import AwaazCore
import Foundation
import GRDB

extension TakeStore {
    /// The dictionary, replacements and snippets, which replacements were learned, and the pairs
    /// never to learn, read in one transaction, each sorted.
    public func vocabulary() throws -> Vocabulary {
        try queue.read { db in
            Vocabulary(
                words: try String.fetchAll(
                    db, sql: "SELECT word FROM vocabulary_words ORDER BY word"),
                replacements: try Row.fetchAll(
                    db, sql: "SELECT spoken, written FROM replacements ORDER BY spoken"
                ).map { Replacement(spoken: $0["spoken"], written: $0["written"]) },
                snippets: try Row.fetchAll(
                    db, sql: "SELECT trigger, text FROM snippets ORDER BY trigger"
                ).map { Snippet(trigger: $0["trigger"], text: $0["text"]) },
                learned: try String.fetchAll(
                    db,
                    sql: "SELECT spoken FROM replacements WHERE origin = 'learned' ORDER BY spoken"),
                neverLearn: try Self.neverLearnPairs(db))
        }
    }

    /// Adds a dictionary word the person typed; one that is already there is left alone.
    public func addWord(_ word: String, at date: Date = .now) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO vocabulary_words (word, origin, createdAt)
                    VALUES (?, 'typed', ?)
                    """,
                arguments: [word, date.timeIntervalSinceReferenceDate])
        }
    }

    /// Adds a dictionary word a fix in `takeID` wrote over `heard`, made in the app
    /// `appBundleID` and `appName`; one that is already there is left alone. Returns whether
    /// it was added.
    @discardableResult
    public func learnWord(
        _ word: String, heard: String?, appBundleID: String? = nil, appName: String? = nil,
        takeID: UUID? = nil, at date: Date = .now
    ) throws -> Bool {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO vocabulary_words
                        (word, origin, heard, createdAt, appBundleID, appName, takeID)
                    VALUES (?, 'learned', ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    word, heard, date.timeIntervalSinceReferenceDate, appBundleID, appName,
                    takeID?.uuidString,
                ])
            return db.changesCount > 0
        }
    }

    /// Every dictionary word with where it came from, sorted.
    public func wordRecords() throws -> [WordRecord] {
        try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM vocabulary_words ORDER BY word").map { row in
                WordRecord(
                    word: row["word"],
                    origin: (row["origin"] as String?).flatMap(ReplacementOrigin.init),
                    heard: row["heard"],
                    createdAt: (row["createdAt"] as Double?).map(
                        Date.init(timeIntervalSinceReferenceDate:)),
                    appBundleID: row["appBundleID"], appName: row["appName"],
                    takeID: (row["takeID"] as String?).flatMap(UUID.init(uuidString:)))
            }
        }
    }

    /// Removes a word a fix added, as Remove on the Dictionary page does, and puts the pair
    /// it was learned from on never learn, so the same fix never adds it again. A word with
    /// no learned pair is only removed.
    public func removeLearnedWord(_ word: String, at date: Date = .now) throws {
        try queue.write { db in
            let heard = try String.fetchOne(
                db,
                sql: "SELECT heard FROM vocabulary_words WHERE word = ? AND origin = 'learned'",
                arguments: [word])
            try db.execute(sql: "DELETE FROM vocabulary_words WHERE word = ?", arguments: [word])
            guard let heard else { return }
            try Self.insertNeverLearn(
                NeverLearnPair(heard: heard, written: word, reason: .removed, at: date), db)
            try Self.count(.removed, at: date, db)
        }
    }

    /// Removes a dictionary word; one that is not there is not an error.
    public func removeWord(_ word: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM vocabulary_words WHERE word = ?", arguments: [word])
        }
    }

    /// Adds a replacement the person typed, or changes what an existing spoken form is written
    /// as; Fix a word, the Dictionary page and an import all save this way. A typed rule always
    /// wins: it replaces a learned rule whose spoken form differs only in case, and clears the
    /// pair from never learn. Changing a typed rule keeps its history; changing a learned rule
    /// with the same spoken form makes it typed, added now, and keeps its firings and reverts;
    /// what only a learned rule has, the app and take it was learned from, goes.
    public func setReplacement(_ replacement: Replacement, at date: Date = .now) throws {
        try queue.write { db in
            let key = Replacement.key(replacement.spoken)
            var same: ReplacementOrigin?
            for row in try Self.replacementRows(db, key: key) {
                if row.replacement.spoken == replacement.spoken {
                    same = row.origin
                } else if row.origin == .learned {
                    try db.execute(
                        sql: "DELETE FROM replacements WHERE spoken = ?",
                        arguments: [row.replacement.spoken])
                }
            }
            if same == .typed {
                try db.execute(
                    sql: "UPDATE replacements SET written = ? WHERE spoken = ?",
                    arguments: [replacement.written, replacement.spoken])
            } else if same == .learned {
                try db.execute(
                    sql: """
                        UPDATE replacements SET written = ?, origin = 'typed', createdAt = ?,
                            appBundleID = NULL, appName = NULL, takeID = NULL,
                            previousWritten = NULL, previousCreatedAt = NULL,
                            previousAppBundleID = NULL, previousAppName = NULL,
                            previousTakeID = NULL, previousTimesReverted = NULL
                        WHERE spoken = ?
                        """,
                    arguments: [
                        replacement.written, date.timeIntervalSinceReferenceDate,
                        replacement.spoken,
                    ])
            } else {
                try db.execute(
                    sql: "DELETE FROM replacements WHERE spoken = ?",
                    arguments: [replacement.spoken])
                try db.execute(
                    sql: """
                        INSERT INTO replacements (spoken, written, origin, createdAt)
                        VALUES (?, ?, 'typed', ?)
                        """,
                    arguments: [
                        replacement.spoken, replacement.written,
                        date.timeIntervalSinceReferenceDate,
                    ])
            }
            try Self.deleteNeverLearn(heard: key, written: replacement.written, db)
        }
    }

    /// Removes the replacement for a spoken form; one that is not there is not an error.
    public func removeReplacement(spoken: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM replacements WHERE spoken = ?", arguments: [spoken])
        }
    }

    /// Adds a snippet, or changes what an existing trigger expands to.
    public func setSnippet(_ snippet: Snippet) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO snippets (trigger, text) VALUES (?, ?)
                    ON CONFLICT (trigger) DO UPDATE SET text = excluded.text
                    """,
                arguments: [snippet.trigger, snippet.text])
        }
    }

    /// Removes the snippet for a trigger; one that is not there is not an error.
    public func removeSnippet(trigger: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM snippets WHERE trigger = ?", arguments: [trigger])
        }
    }
}
