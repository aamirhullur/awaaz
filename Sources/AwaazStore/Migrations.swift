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
            // ADR 0006 D48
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
        // ADR 0007 D102
        migrator.registerMigration("v12") { db in
            try db.create(table: "meetings") { table in
                table.primaryKey("id", .text)
                table.column("startedAt", .double).notNull()
                table.column("endedAt", .double)
                table.column("title", .text)
                table.column("appBundleID", .text)
                table.column("appName", .text)
                table.column("state", .text).notNull()
                table.column("locale", .text).notNull()
            }
            try db.create(indexOn: "meetings", columns: ["startedAt"])
            try db.create(table: "meeting_speakers") { table in
                table.primaryKey("id", .text)
                table.column("meetingID", .text).notNull()
                    .references("meetings", onDelete: .cascade)
                table.column("label", .integer).notNull()
                table.column("name", .text)
                table.column("nameSource", .text)
                table.column("voiceprintID", .text)
            }
            try db.create(
                indexOn: "meeting_speakers", columns: ["meetingID", "label"], options: .unique)
            try db.create(table: "meeting_lines") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("meetingID", .text).notNull()
                    .references("meetings", onDelete: .cascade)
                table.column("track", .text).notNull()
                table.column("speakerID", .text)
                    .references("meeting_speakers", onDelete: .setNull)
                table.column("startSeconds", .double).notNull()
                table.column("endSeconds", .double).notNull()
                table.column("heard", .text).notNull()
                table.column("text", .text).notNull()
                table.column("words", .blob)
                table.column("edited", .boolean).notNull().defaults(to: false)
            }
            try db.create(indexOn: "meeting_lines", columns: ["meetingID", "startSeconds"])
            try db.create(indexOn: "meeting_lines", columns: ["speakerID"])
            try db.create(table: "meeting_names") { table in
                table.column("meetingID", .text).notNull()
                    .references("meetings", onDelete: .cascade)
                table.column("name", .text).notNull()
                table.column("source", .text).notNull()
                table.primaryKey(["meetingID", "name"])
            }
            try db.create(table: "meeting_marks") { table in
                table.column("meetingID", .text).notNull()
                    .references("meetings", onDelete: .cascade)
                table.column("name", .text).notNull()
                table.column("startSeconds", .double).notNull()
                table.column("endSeconds", .double).notNull()
            }
            try db.create(indexOn: "meeting_marks", columns: ["meetingID", "startSeconds"])
        }
        // ADR 0007 D112
        migrator.registerMigration("v13") { db in
            try db.create(table: "meeting_bookmarks") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("meetingID", .text).notNull()
                    .references("meetings", onDelete: .cascade)
                table.column("offsetSeconds", .double).notNull()
            }
            try db.create(indexOn: "meeting_bookmarks", columns: ["meetingID", "offsetSeconds"])
        }
        // ADR 0007 D114
        migrator.registerMigration("v14") { db in
            try db.alter(table: "meeting_speakers") { table in
                table.add(column: "voice", .blob)
                table.add(column: "speechSeconds", .double)
            }
        }
        // ADR 0007 D115
        migrator.registerMigration("v15") { db in
            try db.alter(table: "meetings") { table in
                table.add(column: "ending", .text)
            }
        }
        // ADR 0007 D116
        migrator.registerMigration("v16") { db in
            try db.create(table: "imports") { table in
                table.primaryKey("name", .text)
            }
        }
        // ADR 0007 D118
        migrator.registerMigration("v17", foreignKeyChecks: .immediate) { db in
            try db.alter(table: "takes") { table in
                table.add(column: "words", .blob)
            }
        }
        // ADR 0007 D120
        migrator.registerMigration("v18", foreignKeyChecks: .immediate) { db in
            try db.alter(table: "meeting_speakers") { table in
                table.add(column: "clueName", .text)
                table.add(column: "clueKind", .text)
                table.add(column: "clueLine", .integer)
                table.add(column: "clueWords", .text)
            }
        }
        // ADR 0007 D126
        migrator.registerMigration("v19", foreignKeyChecks: .immediate) { db in
            try db.alter(table: "takes") { table in
                table.add(column: "cancelled", .boolean).notNull().defaults(to: false)
            }
        }
        return migrator
    }
}
