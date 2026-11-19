import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct DictionaryRowsTests {
    private let vocabulary = Vocabulary(
        words: ["GRDB", "awaaz"],
        replacements: [
            Replacement(spoken: "tech tips", written: "tech debt"),
            Replacement(spoken: "a carrot", written: "Acare"),
        ],
        snippets: [
            Snippet(trigger: "my email", text: "name@example.com"),
            Snippet(trigger: "meeting link", text: "https://meet.example/name"),
        ])

    @Test func wordsJoinTheReplacementsWithMatchingSides() {
        let rows = DictionaryRows.replacements(from: vocabulary)
        #expect(
            rows == [
                DictionaryRow(heard: "a carrot", written: "Acare"),
                DictionaryRow(heard: "awaaz", written: "awaaz"),
                DictionaryRow(heard: "GRDB", written: "GRDB"),
                DictionaryRow(heard: "tech tips", written: "tech debt"),
            ])
        #expect(rows.filter(\.isWord).map(\.heard) == ["awaaz", "GRDB"])
    }

    @Test func anIdentityReplacementShowsOnceBesideTheSameWord() {
        let stored = Vocabulary(
            words: ["tech tips"],
            replacements: [
                Replacement(spoken: "tech tips", written: "tech tips"),
                Replacement(spoken: "gonna", written: "gonna"),
            ],
            snippets: [])
        let rows = DictionaryRows.replacements(from: stored)
        #expect(
            rows == [
                DictionaryRow(heard: "gonna", written: "gonna"),
                DictionaryRow(heard: "tech tips", written: "tech tips"),
            ])
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func aWordAndAReplacementWithTheSameHeardSideKeepApartIDs() {
        let word = DictionaryRow(heard: "grdb", written: "grdb")
        let replacement = DictionaryRow(heard: "grdb", written: "GRDB")
        #expect(word.id != replacement.id)
    }

    @Test func snippetsAreSortedBySay() {
        #expect(
            DictionaryRows.snippets(from: vocabulary).map(\.heard) == ["meeting link", "my email"])
    }

    @Test(
        "saving a Replacements row",
        arguments: [
            // New rows: equal or empty Written as saves a word.
            (nil, DictionaryRow(heard: "Claude", written: "Claude"), [.addWord("Claude")]),
            (nil, DictionaryRow(heard: " Claude ", written: ""), [.addWord("Claude")]),
            (
                nil, DictionaryRow(heard: "gee are dee bee", written: "GRDB"),
                [.setReplacement(spoken: "gee are dee bee", written: "GRDB")]
            ),
            (nil, DictionaryRow(heard: "  ", written: "x"), []),
            // A replacement keeping its heard side changes in place.
            (
                DictionaryRow(heard: "tech tips", written: "tech debt"),
                DictionaryRow(heard: "tech tips", written: "tech-debt"),
                [.setReplacement(spoken: "tech tips", written: "tech-debt")]
            ),
            // A new heard side removes the old one.
            (
                DictionaryRow(heard: "tech tips", written: "tech debt"),
                DictionaryRow(heard: "tech dips", written: "tech debt"),
                [
                    .removeReplacement(spoken: "tech tips"),
                    .setReplacement(spoken: "tech dips", written: "tech debt"),
                ]
            ),
            // A replacement whose sides come to match becomes a word.
            (
                DictionaryRow(heard: "tech tips", written: "tech debt"),
                DictionaryRow(heard: "tech tips", written: "tech tips"),
                [.removeReplacement(spoken: "tech tips"), .addWord("tech tips")]
            ),
            // A word given another written side becomes a replacement.
            (
                DictionaryRow(heard: "grdb", written: "grdb"),
                DictionaryRow(heard: "grdb", written: "GRDB"),
                [
                    .removeWord("grdb"), .removeReplacement(spoken: "grdb"),
                    .setReplacement(spoken: "grdb", written: "GRDB"),
                ]
            ),
            // A renamed word.
            (
                DictionaryRow(heard: "grdb", written: "grdb"),
                DictionaryRow(heard: "GRDB", written: "GRDB"),
                [.removeWord("grdb"), .removeReplacement(spoken: "grdb"), .addWord("GRDB")]
            ),
            // Nothing changed, or the heard side emptied: nothing is saved.
            (
                DictionaryRow(heard: "grdb", written: "grdb"),
                DictionaryRow(heard: "grdb", written: " grdb "), []
            ),
            (
                DictionaryRow(heard: "tech tips", written: "tech debt"),
                DictionaryRow(heard: "", written: "tech debt"), []
            ),
            // Removal.
            // A word row removes a replacement saved with matching sides as well.
            (
                DictionaryRow(heard: "grdb", written: "grdb"), nil,
                [.removeWord("grdb"), .removeReplacement(spoken: "grdb")]
            ),
            (
                DictionaryRow(heard: "tech tips", written: "tech debt"), nil,
                [.removeReplacement(spoken: "tech tips")]
            ),
        ] as [(DictionaryRow?, DictionaryRow?, [DictionaryRows.Edit])])
    func replacementEdits(
        old: DictionaryRow?, new: DictionaryRow?, expected: [DictionaryRows.Edit]
    ) throws {
        let stored = old.map { [$0] } ?? []
        #expect(try DictionaryRows.replacementEdits(from: old, to: new, among: stored) == expected)
    }

    @Test func aHeardSideAnotherRowHasIsRefused() {
        let rows = DictionaryRows.replacements(
            from: Vocabulary(
                words: ["GRDB"],
                replacements: [
                    Replacement(spoken: "gonna", written: "going to"),
                    Replacement(spoken: "tech tips", written: "tech debt"),
                ],
                snippets: []))
        let techTips = DictionaryRow(heard: "tech tips", written: "tech debt")
        #expect(throws: DictionaryRows.Taken(heard: "gonna")) {
            try DictionaryRows.replacementEdits(
                from: techTips, to: DictionaryRow(heard: " gonna ", written: "tech debt"),
                among: rows)
        }
        #expect(throws: DictionaryRows.Taken(heard: "GRDB")) {
            try DictionaryRows.replacementEdits(
                from: nil, to: DictionaryRow(heard: "GRDB", written: "grdb"), among: rows)
        }
        #expect(
            DictionaryRows.Taken(heard: "gonna").message
                == "\"gonna\" is already in the dictionary.")
    }

    @Test func keepingTheHeardSideIsNeverRefused() throws {
        // A word and a replacement may share a heard side; editing either keeps it.
        let word = DictionaryRow(heard: "grdb", written: "grdb")
        let replacement = DictionaryRow(heard: "grdb", written: "GRDB")
        let edits = try DictionaryRows.replacementEdits(
            from: replacement, to: DictionaryRow(heard: "grdb", written: "GRDB!"),
            among: [word, replacement])
        #expect(edits == [.setReplacement(spoken: "grdb", written: "GRDB!")])
    }

    @Test(
        "saving a Snippets row",
        arguments: [
            (
                nil, DictionaryRow(heard: "my email", written: "a@b.c"),
                [.setSnippet(trigger: "my email", text: "a@b.c")]
            ),
            (nil, DictionaryRow(heard: "my email", written: ""), []),
            (nil, DictionaryRow(heard: "", written: "a@b.c"), []),
            (
                DictionaryRow(heard: "my email", written: "a@b.c"),
                DictionaryRow(heard: "my email", written: "d@e.f"),
                [.setSnippet(trigger: "my email", text: "d@e.f")]
            ),
            (
                DictionaryRow(heard: "my email", written: "a@b.c"),
                DictionaryRow(heard: "work email", written: "a@b.c"),
                [
                    .removeSnippet(trigger: "my email"),
                    .setSnippet(trigger: "work email", text: "a@b.c"),
                ]
            ),
            (
                DictionaryRow(heard: "my email", written: "a@b.c"),
                DictionaryRow(heard: "my email", written: "a@b.c"), []
            ),
            (
                DictionaryRow(heard: "my email", written: "a@b.c"), nil,
                [.removeSnippet(trigger: "my email")]
            ),
        ] as [(DictionaryRow?, DictionaryRow?, [DictionaryRows.Edit])])
    func snippetEdits(
        old: DictionaryRow?, new: DictionaryRow?, expected: [DictionaryRows.Edit]
    )
        throws
    {
        let stored = old.map { [$0] } ?? []
        #expect(try DictionaryRows.snippetEdits(from: old, to: new, among: stored) == expected)
    }

    @Test func aSayAnotherSnippetHasIsRefused() {
        let rows = DictionaryRows.snippets(from: vocabulary)
        #expect(throws: DictionaryRows.Taken(heard: "my email")) {
            try DictionaryRows.snippetEdits(
                from: DictionaryRow(heard: "meeting link", written: "https://meet.example/name"),
                to: DictionaryRow(heard: "my email", written: "https://meet.example/name"),
                among: rows)
        }
        #expect(throws: DictionaryRows.Taken(heard: "my email")) {
            try DictionaryRows.snippetEdits(
                from: nil, to: DictionaryRow(heard: "my email", written: "x@y.z"), among: rows)
        }
    }

    // MARK: Learned rows

    /// 9:41 on Sunday 4 October 2026, UTC.
    private static let now = Date(timeIntervalSince1970: 1_791_106_860)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
    private static let locale = Locale(identifier: "en_GB")

    private static func record(
        _ spoken: String, _ written: String, _ origin: ReplacementOrigin, at: Date?,
        app: String? = nil, fired: Int = 0
    ) -> ReplacementRecord {
        ReplacementRecord(
            replacement: Replacement(spoken: spoken, written: written), origin: origin,
            createdAt: at, appName: app, firedCount: fired)
    }

    private static func source(_ row: DictionaryRow) -> String? {
        DictionaryRows.source(row, now: now, calendar: calendar, locale: locale)
    }

    private static let learned = DictionaryRow(
        heard: "Etme", written: "Aetme",
        history: DictionaryRow.History(
            origin: .learned, createdAt: now, appName: "Slack", firedCount: 6))
    private static let typed = DictionaryRow(
        heard: "tech tips", written: "tech debt",
        history: DictionaryRow.History(
            origin: .typed, createdAt: now, appName: nil, firedCount: 2))

    @Test func learnedAndTypedRowsCarryTheirHistory() {
        let rows = DictionaryRows.replacements(
            from: Vocabulary(
                words: ["GRDB"],
                replacements: [
                    Replacement(spoken: "Etme", written: "Aetme"),
                    Replacement(spoken: "a carrot", written: "Acare"),
                    Replacement(spoken: "tech tips", written: "tech debt"),
                ],
                learned: ["Etme"]),
            records: [
                Self.record("Etme", "Aetme", .learned, at: Self.now, app: "Slack", fired: 6),
                Self.record("a carrot", "Acare", .typed, at: nil, fired: 31),
                Self.record("tech tips", "tech debt", .typed, at: Self.now, fired: 2),
            ])
        #expect(rows.map(\.heard) == ["a carrot", "Etme", "GRDB", "tech tips"])
        #expect(rows.map(\.isLearned) == [false, true, false, false])
        #expect(
            rows.map(DictionaryRows.fired)
                == ["Changed 31 takes", "Changed 6 takes", nil, "Changed 2 takes"])
        #expect(rows[1] == Self.learned)
        #expect(rows[3] == Self.typed)
        // A word has no history.
        #expect(rows[2].history == nil)
    }

    @Test func sourceSaysWhoAddedARowAndWhen() throws {
        let yesterday = Self.now.addingTimeInterval(-86_400 - 3600)
        let twoDaysAgo = Self.now.addingTimeInterval(-2 * 86_400)
        let lastYear = Self.now.addingTimeInterval(-365 * 86_400)
        func row(_ origin: ReplacementOrigin, _ at: Date?, app: String? = nil) -> DictionaryRow {
            DictionaryRow(
                heard: "Etme", written: "Aetme",
                history: DictionaryRow.History(
                    origin: origin, createdAt: at, appName: app, firedCount: 0))
        }
        // Today and yesterday read with the time, in the Mac's own 12 or 24 hour clock.
        let today = try #require(Self.source(Self.learned))
        #expect(today.hasPrefix("Learned in Slack, today "))
        #expect(today.contains("9:41"))
        let recent = try #require(Self.source(row(.learned, yesterday)))
        #expect(recent.hasPrefix("Learned, yesterday "))
        #expect(recent.contains("8:41"))
        #expect(Self.source(row(.learned, yesterday, app: ""))?.hasPrefix("Learned, ") == true)
        #expect(Self.source(Self.typed)?.hasPrefix("Added by you, today ") == true)
        // Further back, the day alone, with the year when it is not this one.
        #expect(Self.source(row(.typed, twoDaysAgo)) == "Added by you, Fri 2 Oct")
        #expect(Self.source(row(.typed, lastYear)) == "Added by you, Sat, 4 Oct 2025")
        // A row saved before awaaz kept track says how alone; a word leaves it blank.
        #expect(Self.source(row(.typed, nil)) == "Added by you")
        #expect(Self.source(row(.learned, nil, app: "Slack")) == "Learned in Slack")
        #expect(Self.source(DictionaryRow(heard: "GRDB", written: "GRDB")) == nil)
    }

    /// A word a fix added looked exactly like one the person typed, so "abaz" and "5TROX" sat
    /// in the dictionary unseen (2026-11-16).
    @Test func aWordAFixAddedSaysSoAndListsAsLearned() throws {
        let rows = DictionaryRows.replacements(
            from: Vocabulary(words: ["5TROX", "abaz", "aevon"]),
            words: [
                WordRecord(
                    word: "5TROX", origin: .learned, heard: "5 trox", createdAt: Self.now,
                    appName: "Tern Pad"),
                WordRecord(word: "abaz"),
                WordRecord(word: "aevon", origin: .typed, createdAt: Self.now),
            ])
        #expect(rows.map(\.heard) == ["5TROX", "abaz", "aevon"])
        let fromFix = try #require(Self.source(rows[0]))
        #expect(fromFix.hasPrefix("Learned in Tern Pad, today "))
        // A word saved before awaaz kept track stays blank.
        #expect(Self.source(rows[1]) == nil)
        #expect(Self.source(rows[2])?.hasPrefix("Added by you, today ") == true)
        #expect(rows.filter(DictionaryRows.Tab.learned.includes).map(\.heard) == ["5TROX"])
        // A word keeps no count of the takes it changed.
        #expect(rows.map(DictionaryRows.fired) == [nil, nil, nil])
        // Removing it puts its pair on Never learn; a typed word is only removed.
        #expect(
            try DictionaryRows.replacementEdits(from: rows[0], to: nil, among: rows)
                == [.removeLearnedWord("5TROX"), .removeLearned(spoken: "5TROX")])
        #expect(
            try DictionaryRows.replacementEdits(from: rows[2], to: nil, among: rows)
                == [.removeWord("aevon"), .removeReplacement(spoken: "aevon")])
    }

    @Test func firedCountsOneTakeInTheSingular() {
        let once = DictionaryRow(
            heard: "Etme", written: "Aetme",
            history: DictionaryRow.History(
                origin: .learned, createdAt: nil, appName: nil, firedCount: 1))
        #expect(DictionaryRows.fired(once) == "Changed 1 take")
    }

    @Test func learnedShowsOnlyTheLearnedRows() {
        let word = DictionaryRow(heard: "GRDB", written: "GRDB")
        let rows = [Self.learned, Self.typed, word]
        #expect(rows.filter(DictionaryRows.Tab.all.includes) == rows)
        #expect(rows.filter(DictionaryRows.Tab.learned.includes) == [Self.learned])
        #expect(rows.filter(DictionaryRows.Tab.snippets.includes).isEmpty)
        #expect(rows.filter(DictionaryRows.Tab.neverLearn.includes).isEmpty)
        #expect(
            DictionaryRows.Tab.allCases.map(\.title)
                == ["All", "Learned", "Snippets", "Never learn"])
    }

    @Test func eachTabCountsWhatTheSearchMatches() {
        let word = DictionaryRow(heard: "GRDB", written: "GRDB")
        let replacements = [Self.learned, Self.typed, word]
        let snippets = DictionaryRows.snippets(from: vocabulary)
        let neverLearn = [
            NeverLearnPair(heard: "four", written: "for", reason: .undoneTwice),
            NeverLearnPair(heard: "Etme", written: "Etma", reason: .removed),
        ]
        func counts(_ query: String) -> [Int] {
            DictionaryRows.Tab.allCases.map {
                DictionaryRows.count(
                    of: $0, replacements: replacements, snippets: snippets,
                    neverLearn: neverLearn, query: query)
            }
        }
        #expect(counts("") == [3, 1, 2, 2])
        #expect(counts("etme") == [1, 1, 0, 1])
        #expect(counts("name") == [0, 0, 2, 0])
    }

    @Test func removingALearnedRowPutsItsPairOnNeverLearn() throws {
        let rows = [Self.learned, Self.typed]
        #expect(
            try DictionaryRows.replacementEdits(from: Self.learned, to: nil, among: rows)
                == [.removeLearned(spoken: "Etme")])
        // A typed row is removed as it always was.
        #expect(
            try DictionaryRows.replacementEdits(from: Self.typed, to: nil, among: rows)
                == [.removeReplacement(spoken: "tech tips")])
    }

    @Test func editingALearnedRowMakesItTyped() throws {
        let rows = [Self.learned, Self.typed]
        // A new written side saves in place as typed, which keeps the rule's history.
        #expect(
            try DictionaryRows.replacementEdits(
                from: Self.learned, to: DictionaryRow(heard: "Etme", written: "Aetme Inc"),
                among: rows) == [.setReplacement(spoken: "Etme", written: "Aetme Inc")])
        // A new heard side replaces the rule, and the old pair does not go on Never learn.
        #expect(
            try DictionaryRows.replacementEdits(
                from: Self.learned, to: DictionaryRow(heard: "Etma", written: "Aetme"),
                among: rows)
                == [
                    .removeReplacement(spoken: "Etme"),
                    .setReplacement(spoken: "Etma", written: "Aetme"),
                ])
        // The same sides, as a cell gives them back without the history, save nothing.
        #expect(
            try DictionaryRows.replacementEdits(
                from: Self.learned, to: DictionaryRow(heard: "Etme", written: " Aetme "),
                among: rows) == [])
    }

    @Test func aRemovedLearnedRowLandsOnNeverLearnAndAnEditedOneTurnsTyped() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-dictionary-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"), appName: "Slack")
        try store.learnReplacement(Replacement(spoken: "post grass", written: "Postgres"))
        try store.learnReplacement(Replacement(spoken: "cube cuddle", written: "kubectl"))
        try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
        let model = VocabularyModel()
        model.store = store
        func rows() -> [DictionaryRow] {
            DictionaryRows.replacements(from: model.vocabulary, records: model.records)
        }
        func row(_ heard: String) throws -> DictionaryRow {
            try #require(rows().first { $0.heard == heard })
        }

        model.apply(try DictionaryRows.replacementEdits(from: row("etme"), to: nil, among: rows()))
        #expect(model.vocabulary.neverLearn.map(\.heard) == ["etme"])
        #expect(model.health.removed == 1)
        #expect(
            DictionaryRows.why(
                try #require(model.vocabulary.neverLearn.first), now: .now,
                calendar: Self.calendar, locale: Self.locale
            ).hasPrefix("Removed, today"))

        model.apply(
            try DictionaryRows.replacementEdits(
                from: row("post grass"),
                to: DictionaryRow(heard: "post grass", written: "PostgreSQL"),
                among: rows()))
        #expect(try row("post grass").history?.origin == .typed)
        #expect(try row("post grass").written == "PostgreSQL")

        // Remove all learned words is a clean slate: kubectl goes, nothing joins Never learn.
        model.removeAllLearned()
        #expect(rows().map(\.heard) == ["post grass", "sequel"])
        #expect(model.vocabulary.neverLearn.map(\.heard) == ["etme"])

        // Taking a pair off Never learn lets it be learned again.
        model.removeNeverLearn(try #require(model.vocabulary.neverLearn.first))
        #expect(model.vocabulary.neverLearn.isEmpty)
        #expect(model.error == nil)
    }

    @Test func neverLearnReadsWhyAPairIsThere() {
        let pairs = DictionaryRows.neverLearn(
            from: Vocabulary(
                neverLearn: [
                    NeverLearnPair(heard: "Etme", written: "Aetme", reason: .removed),
                    NeverLearnPair(
                        heard: "Dhruv", written: "Druv", reason: .undoneTwice,
                        at: Self.now.addingTimeInterval(-2 * 86_400)),
                ]))
        #expect(pairs.map(\.heard) == ["dhruv", "etme"])
        #expect(
            pairs.map {
                DictionaryRows.why($0, now: Self.now, calendar: Self.calendar, locale: Self.locale)
            }
                == ["Undone twice, Fri 2 Oct", "Removed"])
    }

    @Test func theHealthLineReadsItsCountsInOrder() {
        let health = LearnHealth(
            learned: 6, undone: 2, removed: 1, putBack: 1, fired: 17, reverted: 1,
            since: Self.now.addingTimeInterval(-3 * 86_400))
        // Learned and put back read in the strip at the top; the line has the rest.
        #expect(
            DictionaryLearnSummary.otherCounts(health).map { "\($0.count) \($0.label)" }
                == ["2 undone", "1 removed", "17 fired", "1 reverted"])
        #expect(
            DictionaryRows.healthLead(
                health, now: Self.now, calendar: Self.calendar, locale: Self.locale)
                == "Since learning came on, Thu 1 Oct:")
        #expect(DictionaryRows.healthLead(LearnHealth()) == nil)
    }

    @Test func searchMatchesEitherSideIgnoringCase() {
        let row = DictionaryRow(heard: "a carrot", written: "Acare")
        #expect(row.matches(""))
        #expect(row.matches("CARROT"))
        #expect(row.matches("ami"))
        #expect(!row.matches("debt"))
    }
}
