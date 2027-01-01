import AwaazCore
import Foundation
import GRDB

extension TakeStore {
    /// The dictionary, replacements, snippets, learned replacements and pairs never to learn, read in one transaction, each sorted.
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
        try queue.execute(
            """
            INSERT OR IGNORE INTO vocabulary_words (word, origin, createdAt)
            VALUES (\(word), 'typed', \(date.timeIntervalSinceReferenceDate))
            """)
    }

    /// Adds a dictionary word a fix in `takeID` wrote over `heard`, made in the app `appBundleID` and `appName`; returns whether it was added.
    @discardableResult
    public func learnWord(
        _ word: String, heard: String?, appBundleID: String? = nil, appName: String? = nil,
        takeID: UUID? = nil, at date: Date = .now
    ) throws -> Bool {
        try queue.execute(
            """
            INSERT OR IGNORE INTO vocabulary_words
                (word, origin, heard, createdAt, appBundleID, appName, takeID)
            VALUES (\(word), 'learned', \(heard), \(date.timeIntervalSinceReferenceDate),
                \(appBundleID), \(appName), \(takeID?.uuidString))
            """) > 0
    }

    /// Every dictionary word with where it came from, sorted.
    public func wordRecords() throws -> [WordRecord] {
        try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM vocabulary_words ORDER BY word").map { row in
                WordRecord(
                    word: row["word"],
                    origin: (row["origin"] as String?).flatMap(ReplacementOrigin.init),
                    heard: row["heard"], createdAt: row.date("createdAt"),
                    appBundleID: row["appBundleID"], appName: row["appName"],
                    takeID: row.uuid("takeID"))
            }
        }
    }

    // ADR 0009 D188
    /// Removes a word a fix added, as Remove on the Dictionary page does, and puts the pair it was learned from on never learn.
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
        try queue.execute("DELETE FROM vocabulary_words WHERE word = \(word)")
    }

    // ADR 0009 D187
    /// Adds a replacement the person typed, or changes what an existing spoken form is written as.
    public func setReplacement(_ replacement: Replacement, at date: Date = .now) throws {
        try queue.write { db in
            let key = Replacement.key(replacement.spoken)
            for row in try Self.replacementRows(db, key: key)
            where row.origin == .learned && row.replacement.spoken != replacement.spoken {
                try Self.deleteReplacement(row.replacement.spoken, db)
            }
            try db.execute(
                sql: """
                    INSERT INTO replacements (spoken, written, origin, createdAt)
                    VALUES (?, ?, 'typed', ?)
                    ON CONFLICT (spoken) DO UPDATE SET written = excluded.written, origin = 'typed',
                        createdAt = CASE origin WHEN 'learned' THEN excluded.createdAt
                            ELSE createdAt END,
                        appBundleID = NULL, appName = NULL, takeID = NULL,
                        previousWritten = NULL, previousCreatedAt = NULL,
                        previousAppBundleID = NULL, previousAppName = NULL,
                        previousTakeID = NULL, previousTimesReverted = NULL
                    """,
                arguments: [
                    replacement.spoken, replacement.written, date.timeIntervalSinceReferenceDate,
                ])
            try Self.deleteNeverLearn(heard: key, written: replacement.written, db)
        }
    }

    /// Adds a snippet, or changes what an existing trigger expands to.
    public func setSnippet(_ snippet: Snippet) throws {
        try queue.execute(
            """
            INSERT INTO snippets (trigger, text) VALUES (\(snippet.trigger), \(snippet.text))
            ON CONFLICT (trigger) DO UPDATE SET text = excluded.text
            """)
    }

    /// Removes the snippet for a trigger; one that is not there is not an error.
    public func removeSnippet(trigger: String) throws {
        try queue.execute("DELETE FROM snippets WHERE trigger = \(trigger)")
    }
}
