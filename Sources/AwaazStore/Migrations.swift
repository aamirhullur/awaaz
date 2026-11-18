import GRDB

/// Every schema change awaaz.sqlite has seen, in order; the migrator applies the missing ones.
enum Migrations {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "takes") { table in
                table.primaryKey("id", .text)
                table.column("startedAt", .double).notNull()
                table.column("durationMs", .integer).notNull()
                table.column("mode", .jsonText).notNull()
                table.column("rawText", .text).notNull()
                table.column("finalText", .text).notNull()
                table.column("appBundleID", .text)
                table.column("appName", .text)
                table.column("windowTitle", .text)
                table.column("audioPath", .text)
                table.column("receipt", .jsonText)
                table.column("createdAt", .double).notNull()
            }
            try db.create(indexOn: "takes", columns: ["startedAt"])
            try db.create(table: "vocabulary_words") { table in
                table.primaryKey("word", .text)
            }
            try db.create(table: "replacements") { table in
                table.primaryKey("spoken", .text)
                table.column("written", .text).notNull()
            }
            try db.create(table: "snippets") { table in
                table.primaryKey("trigger", .text)
                table.column("text", .text).notNull()
            }
            try db.create(table: "app_profiles") { table in
                table.primaryKey("id", .text)
                table.column("json", .jsonText).notNull()
            }
        }
        migrator.registerMigration("v2") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "levels", .blob)
            }
        }
        migrator.registerMigration("v3") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "liveText", .text)
            }
        }
        // Learning from fixes: where each replacement came from and how it has fared, the pairs
        // never to learn, and the fixes not yet enough to learn from. Every replacement saved
        // before this was typed by the person, and when is not known.
        migrator.registerMigration("v4") { db in
            try db.alter(table: "replacements") { table in
                table.add(column: "origin", .text).notNull().defaults(to: "typed")
                table.add(column: "createdAt", .double)
                table.add(column: "appBundleID", .text)
                table.add(column: "appName", .text)
                table.add(column: "takeID", .text)
                table.add(column: "firedCount", .integer).notNull().defaults(to: 0)
                table.add(column: "lastFiredAt", .double)
                table.add(column: "timesReverted", .integer).notNull().defaults(to: 0)
                table.add(column: "previousWritten", .text)
            }
            try db.create(table: "never_learn") { table in
                table.column("heard", .text).notNull()
                table.column("written", .text).notNull()
                table.column("reason", .text).notNull()
                table.column("at", .double)
                table.primaryKey(["heard", "written"])
            }
            try db.create(table: "learn_undos") { table in
                table.column("heard", .text).notNull()
                table.column("written", .text).notNull()
                table.column("count", .integer).notNull()
                table.primaryKey(["heard", "written"])
            }
            try db.create(table: "pending_fixes") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("heard", .text).notNull()
                table.column("written", .text).notNull()
                table.column("takeID", .text).notNull()
                table.column("appBundleID", .text)
                table.column("appName", .text)
                table.column("at", .double).notNull()
            }
            try db.create(indexOn: "pending_fixes", columns: ["heard"])
        }
        // The Dictionary page's health line: one running count per thing learning has done,
        // with when it was first counted.
        migrator.registerMigration("v5") { db in
            try db.create(table: "learn_health") { table in
                table.primaryKey("name", .text)
                table.column("count", .integer).notNull()
                table.column("since", .double).notNull()
            }
        }
        // Which microphone each take was heard on, and how much of a Bluetooth take the Mac's
        // own microphone carried before the headset took over. Takes saved before have neither.
        migrator.registerMigration("v6") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "microphone", .text)
                table.add(column: "microphoneTransport", .text)
                table.add(column: "bridgedMs", .integer)
            }
        }
        // The Takes line of learning from fixes: what the dictionary changed in each take as it
        // was shaped, and what each fix to a take's paste taught. Takes saved before have
        // neither.
        migrator.registerMigration("v7") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "dictionaryChanges", .jsonText)
            }
            try db.create(table: "fix_outcomes") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("takeID", .text).notNull()
                table.column("kind", .text).notNull()
                table.column("pasted", .text).notNull()
                table.column("typed", .text).notNull()
                table.column("spoken", .text)
                table.column("written", .text)
                table.column("rangeStart", .integer)
                table.column("rangeEnd", .integer)
                table.column("reverts", .integer).notNull().defaults(to: 0)
                table.column("noticed", .boolean).notNull().defaults(to: false)
                table.column("at", .double).notNull()
            }
            try db.create(indexOn: "fix_outcomes", columns: ["takeID"])
        }
        // Smart landing: how a take found its field when nothing had focus, for its line in
        // Takes. Takes saved before have none.
        migrator.registerMigration("v8") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "landing", .jsonText)
            }
        }
        // Smart landing's remembered boxes, one row per app or browser site, sealed with the
        // takes rather than left in plain preferences.
        migrator.registerMigration("v9") { db in
            try db.create(table: "landing_boxes") { table in
                table.primaryKey("key", .text)
                table.column("json", .jsonText).notNull()
            }
        }
        // The rest of the learned rule a later fix replaced, beside its written side, so undo
        // brings back the rule as it was, not with the replacing rule's history. Rules replaced
        // before this come back with no history.
        migrator.registerMigration("v10") { db in
            try db.alter(table: "replacements") { table in
                table.add(column: "previousCreatedAt", .double)
                table.add(column: "previousAppBundleID", .text)
                table.add(column: "previousAppName", .text)
                table.add(column: "previousTakeID", .text)
                table.add(column: "previousTimesReverted", .integer)
            }
        }
        // Where each dictionary word came from, as a replacement has: a word a fix added was
        // indistinguishable from one the person typed ("abaz", "5TRAN", 2026-11-16), so it sat
        // in the dictionary unseen. Words saved before have none.
        migrator.registerMigration("v11") { db in
            try db.alter(table: "vocabulary_words") { table in
                table.add(column: "origin", .text)
                table.add(column: "heard", .text)
                table.add(column: "createdAt", .double)
                table.add(column: "appBundleID", .text)
                table.add(column: "appName", .text)
                table.add(column: "takeID", .text)
            }
        }
        return migrator
    }
}
