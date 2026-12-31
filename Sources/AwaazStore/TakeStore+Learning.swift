import AwaazCore
import Foundation
import GRDB

/// What saving a learned rule did.
public enum LearnOutcome: Sendable, Equatable {
    /// The rule is new.
    case added
    /// It replaced a learned rule for the same heard words, whose written side undo puts back.
    case replaced(previous: Replacement)
    /// The same rule was already there.
    case unchanged
    /// The person typed a rule for the same heard words, which learning never overwrites.
    case keptTyped(Replacement)
}

/// What undoing a learned rule did.
public enum LearnUndoOutcome: Sendable, Equatable {
    /// No learned rule has that spoken form; a typed one is never undone.
    case notLearned
    // ADR 0009 D186
    /// The learned rule is gone and `restored`, the learned rule it replaced, is back when there was one.
    case undone(Replacement, restored: Replacement?, neverLearn: Bool)
}

// ADR 0007 D94
/// What merging an exported vocabulary brought in: how many of each the file held and were saved, and how many rules went.
public struct VocabularyMerge: Sendable, Equatable {
    public var words = 0
    public var replacements = 0
    public var snippets = 0
    public var neverLearn = 0
    /// Rules deleted because the file never learns their pair.
    public var removed = 0
}

extension TakeStore {
    /// Every replacement with its history, sorted by spoken form.
    public func replacementRecords() throws -> [ReplacementRecord] {
        try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM replacements ORDER BY spoken").map(
                Self.replacementRecord)
        }
    }

    // ADR 0009 D185
    /// Saves a rule learned from a fix in `takeID`, made in the app `appBundleID` and `appName`.
    @discardableResult
    public func learnReplacement(
        _ replacement: Replacement, appBundleID: String? = nil, appName: String? = nil,
        takeID: UUID? = nil, at date: Date = .now
    ) throws -> LearnOutcome {
        try queue.write { db in
            let outcome = try Self.learn(
                replacement, appBundleID: appBundleID, appName: appName, takeID: takeID, at: date,
                db)
            switch outcome {
            case .added, .replaced: try Self.count(.learned, at: date, db)
            case .unchanged, .keptTyped: break
            }
            return outcome
        }
    }

    // ADR 0007 D58
    static func learn(
        _ replacement: Replacement, appBundleID: String?, appName: String?, takeID: UUID?,
        at date: Date, _ db: Database
    ) throws -> LearnOutcome {
        let key = Replacement.key(replacement.spoken)
        let existing = try Self.replacementRows(db, key: key)
        if let typed = existing.first(where: { $0.origin == .typed }) {
            return .keptTyped(typed.replacement)
        }
        if existing.map(\.replacement) == [replacement] { return .unchanged }
        let previous = existing.first
        for row in existing { try deleteReplacement(row.replacement.spoken, db) }
        try db.execute(
            literal: """
                INSERT INTO replacements (spoken, written, origin, createdAt, appBundleID,
                    appName, takeID, previousWritten, previousCreatedAt, previousAppBundleID,
                    previousAppName, previousTakeID, previousTimesReverted)
                VALUES (\(replacement.spoken), \(replacement.written), 'learned',
                    \(date.timeIntervalSinceReferenceDate), \(appBundleID), \(appName),
                    \(takeID?.uuidString), \(previous?.replacement.written),
                    \(previous?.createdAt?.timeIntervalSinceReferenceDate),
                    \(previous?.appBundleID), \(previous?.appName),
                    \(previous?.takeID?.uuidString), \(previous?.timesReverted))
                """)
        try db.execute(sql: "DELETE FROM pending_fixes WHERE heard = ?", arguments: [key])
        return previous.map { .replaced(previous: $0.replacement) } ?? .added
    }

    static func deleteReplacement(_ spoken: String, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM replacements WHERE spoken = ?", arguments: [spoken])
    }

    // ADR 0009 D184
    /// Undoes the learned rule for `spoken`: removes it, and puts back the learned rule it replaced when there was one.
    @discardableResult
    public func undoLearned(spoken: String, at date: Date = .now) throws -> LearnUndoOutcome {
        try queue.write { db in
            guard
                let row = try Self.replacementRows(db, key: Replacement.key(spoken)).first(where: {
                    $0.replacement.spoken == spoken && $0.origin == .learned
                })
            else { return .notLearned }
            let restored = row.previousWritten.map { Replacement(spoken: spoken, written: $0) }
            if let restored {
                try db.execute(
                    sql: """
                        UPDATE replacements SET written = ?, previousWritten = NULL,
                            firedCount = 0, lastFiredAt = NULL,
                            createdAt = previousCreatedAt, appBundleID = previousAppBundleID,
                            appName = previousAppName, takeID = previousTakeID,
                            timesReverted = COALESCE(previousTimesReverted, 0),
                            previousCreatedAt = NULL, previousAppBundleID = NULL,
                            previousAppName = NULL, previousTakeID = NULL,
                            previousTimesReverted = NULL
                        WHERE spoken = ?
                        """,
                    arguments: [restored.written, spoken])
            } else {
                try Self.deleteReplacement(spoken, db)
            }
            let neverLearn = try Self.countUndo(
                heard: spoken, written: row.replacement.written, at: date, db)
            return .undone(row.replacement, restored: restored, neverLearn: neverLearn)
        }
    }

    // ADR 0009 D183
    /// Undoes a dictionary word a fix added for `heard`; returns whether this was the second undo, which adds the pair to never learn.
    @discardableResult
    public func undoAddedWord(_ word: String, heard: String, at date: Date = .now) throws -> Bool {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM vocabulary_words WHERE word = ?", arguments: [word])
            return try Self.countUndo(heard: heard, written: word, at: date, db)
        }
    }

    // ADR 0007 D59
    private static func countUndo(
        heard: String, written: String, at date: Date, _ db: Database
    ) throws -> Bool {
        let pair = NeverLearnPair(heard: heard, written: written, reason: .undoneTwice, at: date)
        try db.execute(
            sql: """
                INSERT INTO learn_undos (heard, written, count) VALUES (?, ?, 1)
                ON CONFLICT (heard, written) DO UPDATE SET count = count + 1
                """,
            arguments: [pair.heard, pair.written])
        let neverLearn = try undoRows(of: pair, db).reduce(0) { $0 + ($1["count"] as Int) } >= 2
        if neverLearn { try insertNeverLearn(pair, db) }
        try count(.undone, at: date, db)
        return neverLearn
    }

    // ADR 0009 D182
    /// Removes the replacement for a spoken form, as Remove on the Dictionary page does; one that is not there is not an error. `neverLearn` adds its pair to never learn.
    public func removeReplacement(
        spoken: String, neverLearn: Bool = false, at date: Date = .now
    ) throws {
        try queue.write { db in
            let row = try Row.fetchOne(
                db, sql: "SELECT written, origin FROM replacements WHERE spoken = ?",
                arguments: [spoken])
            try Self.deleteReplacement(spoken, db)
            guard neverLearn, let row else { return }
            try Self.insertNeverLearn(
                NeverLearnPair(heard: spoken, written: row["written"], reason: .removed, at: date),
                db)
            if row["origin"] as String == ReplacementOrigin.learned.rawValue {
                try Self.count(.removed, at: date, db)
            }
        }
    }

    // ADR 0009 D181
    /// Removes every learned rule and every word a fix added, and returns how many went.
    @discardableResult
    public func removeLearnedReplacements() throws -> Int {
        try queue.write { db in
            let heard = try String.fetchAll(
                db,
                sql: """
                    SELECT spoken FROM replacements WHERE origin = 'learned'
                    UNION ALL SELECT heard FROM vocabulary_words
                        WHERE origin = 'learned' AND heard IS NOT NULL
                    """)
            // ADR 0007 D60
            for heard in heard {
                try db.execute(
                    sql: "DELETE FROM learn_undos WHERE heard = ?",
                    arguments: [Replacement.key(heard)])
            }
            try db.execute(sql: "DELETE FROM replacements WHERE origin = 'learned'")
            let rules = db.changesCount
            try db.execute(sql: "DELETE FROM vocabulary_words WHERE origin = 'learned'")
            return rules + db.changesCount
        }
    }

    /// The pairs never to learn, sorted.
    public func neverLearnPairs() throws -> [NeverLearnPair] {
        try queue.read { db in try Self.neverLearnPairs(db) }
    }

    /// Adds a pair never to learn, or updates its reason and date.
    public func addNeverLearn(_ pair: NeverLearnPair) throws {
        try queue.write { db in try Self.insertNeverLearn(pair, db) }
    }

    /// Lets a pair be learned again, its undos forgotten with it; one that is not there is not an error.
    public func removeNeverLearn(heard: String, written: String) throws {
        try queue.write { db in try Self.deleteNeverLearn(heard: heard, written: written, db) }
    }

    // ADR 0007 D61
    static func deleteNeverLearn(heard: String, written: String, _ db: Database) throws {
        try db.execute(
            sql: "DELETE FROM never_learn WHERE heard = ? AND written = ?",
            arguments: [Replacement.key(heard), Replacement.key(written)])
        // ADR 0007 D62
        for row in try undoRows(of: NeverLearnPair(heard: heard, written: written), db) {
            try db.execute(
                sql: "DELETE FROM learn_undos WHERE heard = ? AND written = ?",
                arguments: [row["heard"] as String, row["written"] as String])
        }
    }

    // ADR 0007 D63
    private static func undoRows(of pair: NeverLearnPair, _ db: Database) throws -> [Row] {
        try Row.fetchAll(db, sql: "SELECT heard, written, count FROM learn_undos")
            .filter { pair.matches(heard: $0["heard"], written: $0["written"]) }
    }

    /// Keeps a fix that was not yet enough to learn from.
    public func recordPendingFix(_ fix: PendingFix) throws {
        try queue.write { db in try Self.insert(fix, db) }
    }

    static func insert(_ fix: PendingFix, _ db: Database) throws {
        try db.execute(
            literal: """
                INSERT INTO pending_fixes (heard, written, takeID, appBundleID, appName, at)
                VALUES (\(fix.heard), \(fix.written), \(fix.takeID.uuidString),
                    \(fix.appBundleID), \(fix.appName), \(fix.at.timeIntervalSinceReferenceDate))
                """)
    }

    /// The pending fixes, oldest first; with `heard`, only those of the same heard words in any case.
    public func pendingFixes(heard: String? = nil) throws -> [PendingFix] {
        guard let heard else { return try pendingFixes(where: "1") }
        return try pendingFixes(where: "heard = \(Replacement.key(heard))")
    }

    /// The pending fixes made to the takes `ids`, oldest first.
    public func pendingFixes(takes ids: [UUID]) throws -> [PendingFix] {
        guard !ids.isEmpty else { return [] }
        let list = try Self.list(of: ids)
        return try pendingFixes(where: "takeID IN \(list)")
    }

    private func pendingFixes(where condition: SQL) throws -> [PendingFix] {
        try queue.read { db in
            try SQLRequest<Row>(
                literal: "SELECT * FROM pending_fixes WHERE \(condition) ORDER BY at, id"
            ).fetchAll(db)
        }.map { row in
            PendingFix(
                heard: row["heard"], written: row["written"],
                takeID: try UUID(stored: row["takeID"], as: "takeID"),
                appBundleID: row["appBundleID"], appName: row["appName"],
                at: Date(timeIntervalSinceReferenceDate: row["at"]))
        }
    }

    /// Drops the pending fixes made before `date`, which are too old to count, and returns how many went.
    @discardableResult
    public func expirePendingFixes(before date: Date) throws -> Int {
        try queue.execute(
            "DELETE FROM pending_fixes WHERE at < \(date.timeIntervalSinceReferenceDate)")
    }

    /// Keeps what a fix to a take's paste did, for the line under the take's text.
    public func recordFixOutcome(_ outcome: FixOutcome) throws {
        try queue.write { db in try Self.insert(outcome, db) }
    }

    static func insert(_ outcome: FixOutcome, _ db: Database) throws {
        try db.execute(
            literal: """
                INSERT INTO fix_outcomes (takeID, kind, pasted, typed, spoken, written,
                    rangeStart, rangeEnd, reverts, noticed, at)
                VALUES (\(outcome.takeID.uuidString), \(outcome.kind.rawValue),
                    \(outcome.pasted), \(outcome.typed), \(outcome.spoken), \(outcome.written),
                    \(outcome.range?.lowerBound), \(outcome.range?.upperBound),
                    \(outcome.reverts), \(outcome.noticed),
                    \(outcome.at.timeIntervalSinceReferenceDate))
                """)
    }

    /// What the fixes to the takes `ids` did, oldest first, skipping outcomes of a kind this build does not know.
    public func fixOutcomes(takes ids: [UUID]) throws -> [FixOutcome] {
        guard !ids.isEmpty else { return [] }
        let list = try Self.list(of: ids)
        return try queue.read { db in
            try SQLRequest<Row>(
                literal: "SELECT * FROM fix_outcomes WHERE takeID IN \(list) ORDER BY at, id"
            ).fetchAll(db)
        }.compactMap { row in
            let start: Int? = row["rangeStart"]
            let end: Int? = row["rangeEnd"]
            guard let takeID = row.uuid("takeID"),
                let kind = FixOutcome.Kind(rawValue: row["kind"])
            else { return nil }
            return FixOutcome(
                takeID: takeID, kind: kind, pasted: row["pasted"], typed: row["typed"],
                spoken: row["spoken"], written: row["written"],
                range: start.flatMap { start in end.map { start..<max(start, $0) } },
                reverts: row["reverts"], noticed: row["noticed"],
                at: Date(timeIntervalSinceReferenceDate: row["at"]))
        }
    }

    // ADR 0009 D180
    /// Notes whether a notice said what the fixes to the takes `ids` taught.
    public func setFixOutcomesNoticed(_ noticed: Bool, takes ids: [UUID]) throws {
        let list = try Self.list(of: ids)
        try queue.execute(
            """
            UPDATE fix_outcomes SET noticed = \(noticed)
            WHERE takeID IN \(list) AND kind IN ('learned', 'addedWord')
            """)
    }

    // ADR 0009 D179
    /// Counts one firing of each rule in `spoken`, the spoken forms of the rules that changed a take's text.
    public func recordFirings(spoken: [String], at date: Date = .now) throws {
        try queue.write { db in
            for spoken in spoken {
                try db.execute(
                    sql: """
                        UPDATE replacements SET firedCount = firedCount + 1, lastFiredAt = ?
                        WHERE spoken = ?
                        """,
                    arguments: [date.timeIntervalSinceReferenceDate, spoken])
                if try Self.isLearned(spoken, db) { try Self.count(.fired, at: date, db) }
            }
        }
    }

    // ADR 0009 D178
    /// Counts one revert of the rule for `spoken` and returns how many it now has; 0 when there is no such rule.
    @discardableResult
    public func recordRevert(spoken: String, at date: Date = .now) throws -> Int {
        try queue.write { db in
            try db.execute(
                sql: "UPDATE replacements SET timesReverted = timesReverted + 1 WHERE spoken = ?",
                arguments: [spoken])
            if try Self.isLearned(spoken, db) { try Self.count(.reverted, at: date, db) }
            return try Int.fetchOne(
                db, sql: "SELECT timesReverted FROM replacements WHERE spoken = ?",
                arguments: [spoken]) ?? 0
        }
    }

    /// Counts one Put back: fixed words returned to what was heard after an undo.
    public func recordPutBack(at date: Date = .now) throws {
        try queue.write { db in try Self.count(.putBack, at: date, db) }
    }

    /// What learning has done since it first did anything, for the Dictionary page.
    public func learnHealth() throws -> LearnHealth {
        try queue.read { db in
            var counts: [LearnHealth.Count: Int] = [:]
            var since: Date?
            for row in try Row.fetchAll(db, sql: "SELECT name, count, since FROM learn_health") {
                guard let name = LearnHealth.Count(rawValue: row["name"]) else { continue }
                counts[name] = row["count"] as Int
                let first = Date(timeIntervalSinceReferenceDate: row["since"])
                since = min(since ?? first, first)
            }
            return LearnHealth(
                learned: counts[.learned] ?? 0, undone: counts[.undone] ?? 0,
                removed: counts[.removed] ?? 0, putBack: counts[.putBack] ?? 0,
                fired: counts[.fired] ?? 0, reverted: counts[.reverted] ?? 0, since: since)
        }
    }

    // ADR 0009 D203
    /// The stored takes' transcripts as heard that hold every one of `pieces`, in either case of their ASCII letters, newest first; with none, every transcript. With `since`, only the takes that started then or later.
    public func heardTranscripts(
        holding pieces: [String], since date: Date? = nil
    ) throws -> [HeardTranscript] {
        let holds = pieces.map { _ in " AND rawText LIKE ? ESCAPE '\\'" }.joined()
        var arguments: StatementArguments = [
            date?.timeIntervalSinceReferenceDate ?? -Double.greatestFiniteMagnitude
        ]
        arguments += StatementArguments(pieces.map(Self.likePattern))
        return try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT id, startedAt, rawText FROM takes WHERE startedAt >= ?\(holds)
                    ORDER BY startedAt DESC
                    """,
                arguments: arguments)
        }.compactMap { row in
            row.uuid("id").map {
                HeardTranscript(
                    takeID: $0, startedAt: Date(timeIntervalSinceReferenceDate: row["startedAt"]),
                    text: row["rawText"])
            }
        }
    }

    // ADR 0007 D93
    /// Merges an exported vocabulary into this store, as `--import-vocabulary` does.
    @discardableResult
    public func merge(_ vocabulary: Vocabulary, at date: Date = .now) throws -> VocabularyMerge {
        var merge = VocabularyMerge(
            words: vocabulary.words.count, snippets: vocabulary.snippets.count,
            neverLearn: vocabulary.neverLearn.count)
        let learned = Set(vocabulary.learned)
        for word in vocabulary.words { try addWord(word) }
        for replacement in vocabulary.replacements {
            if learned.contains(replacement.spoken) {
                let outcome = try queue.write { db in
                    try Self.learn(
                        replacement, appBundleID: nil, appName: nil, takeID: nil, at: date, db)
                }
                if case .keptTyped = outcome { continue }
            } else {
                try setReplacement(replacement, at: date)
            }
            merge.replacements += 1
        }
        for snippet in vocabulary.snippets { try setSnippet(snippet) }
        for pair in vocabulary.neverLearn {
            try queue.write { db in
                try Self.insertNeverLearn(pair, db)
                for row in try Self.replacementRows(db, key: pair.heard)
                where Replacement.key(row.replacement.written) == pair.written {
                    try Self.deleteReplacement(row.replacement.spoken, db)
                    merge.removed += 1
                }
            }
        }
        return merge
    }

    static func count(_ count: LearnHealth.Count, at date: Date, _ db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO learn_health (name, count, since) VALUES (?, 1, ?)
                ON CONFLICT (name) DO UPDATE SET count = count + 1
                """,
            arguments: [count.rawValue, date.timeIntervalSinceReferenceDate])
    }

    static func isLearned(_ spoken: String, _ db: Database) throws -> Bool {
        try String.fetchOne(
            db, sql: "SELECT origin FROM replacements WHERE spoken = ?", arguments: [spoken])
            == ReplacementOrigin.learned.rawValue
    }

    static func replacementRows(_ db: Database, key: String) throws -> [ReplacementRecord] {
        try Row.fetchAll(db, sql: "SELECT * FROM replacements").map(replacementRecord).filter {
            Replacement.key($0.replacement.spoken) == key
        }
    }

    static func replacementRecord(_ row: Row) -> ReplacementRecord {
        ReplacementRecord(
            replacement: Replacement(spoken: row["spoken"], written: row["written"]),
            origin: ReplacementOrigin(rawValue: row["origin"]) ?? .typed,
            createdAt: row.date("createdAt"), appBundleID: row["appBundleID"],
            appName: row["appName"], takeID: row.uuid("takeID"), firedCount: row["firedCount"],
            lastFiredAt: row.date("lastFiredAt"), timesReverted: row["timesReverted"],
            previousWritten: row["previousWritten"])
    }

    static func neverLearnPairs(_ db: Database) throws -> [NeverLearnPair] {
        try Row.fetchAll(db, sql: "SELECT * FROM never_learn ORDER BY heard, written").map { row in
            NeverLearnPair(
                heard: row["heard"], written: row["written"],
                reason: NeverLearnReason(rawValue: row["reason"]) ?? .removed, at: row.date("at"))
        }
    }

    static func insertNeverLearn(_ pair: NeverLearnPair, _ db: Database) throws {
        try db.execute(
            literal: """
                INSERT INTO never_learn (heard, written, reason, at)
                VALUES (\(pair.heard), \(pair.written), \(pair.reason.rawValue),
                    \(pair.at?.timeIntervalSinceReferenceDate))
                ON CONFLICT (heard, written) DO UPDATE SET reason = excluded.reason,
                    at = excluded.at
                """)
    }
}
