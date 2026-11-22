import GRDB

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
        // ADR 0007 D46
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
        migrator.registerMigration("v5") { db in
            try db.create(table: "learn_health") { table in
                table.primaryKey("name", .text)
                table.column("count", .integer).notNull()
                table.column("since", .double).notNull()
            }
        }
        // ADR 0007 D47
        migrator.registerMigration("v6") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "microphone", .text)
                table.add(column: "microphoneTransport", .text)
                table.add(column: "bridgedMs", .integer)
            }
        }
        // ADR 0007 D48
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
        // ADR 0007 D49
        migrator.registerMigration("v8") { db in
            try db.alter(table: "takes") { table in
                table.add(column: "landing", .jsonText)
            }
        }
        // ADR 0007 D50
        migrator.registerMigration("v9") { db in
            try db.create(table: "landing_boxes") { table in
                table.primaryKey("key", .text)
                table.column("json", .jsonText).notNull()
            }
        }
        // ADR 0007 D51
        migrator.registerMigration("v10") { db in
            try db.alter(table: "replacements") { table in
                table.add(column: "previousCreatedAt", .double)
                table.add(column: "previousAppBundleID", .text)
                table.add(column: "previousAppName", .text)
                table.add(column: "previousTakeID", .text)
                table.add(column: "previousTimesReverted", .integer)
            }
        }
        // ADR 0007 D52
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
