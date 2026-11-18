import AwaazCore
import AwaazStore
import Foundation

/// The Dictionary page's mapping between the store's vocabulary and its two tables: words and
/// replacements share the Replacements table, a word being a row whose two sides match.
enum DictionaryRows {
    /// A save refused because another row already has the heard or said side.
    struct Taken: Error, Equatable {
        let heard: String

        /// The line the page shows while the cell goes back to what it was.
        var message: String {
            "\"\(heard)\" is already in the dictionary."
        }
    }

    /// One change to the store that saving a row needs.
    enum Edit: Equatable {
        case addWord(String)
        case removeWord(String)
        /// Removes a word a fix added and puts the pair it was learned from on Never learn.
        case removeLearnedWord(String)
        /// Saved as typed: a learned replacement changed this way becomes the person's own.
        case setReplacement(spoken: String, written: String)
        case removeReplacement(spoken: String)
        /// Removes a learned replacement and puts its pair on Never learn.
        case removeLearned(spoken: String)
        case setSnippet(trigger: String, text: String)
        case removeSnippet(trigger: String)
    }

    /// The page's tabs: All and Learned show Replacements, the other two their own table.
    enum Tab: Hashable, CaseIterable {
        case all
        /// Only the rows awaaz learned from fixes.
        case learned
        case snippets
        case neverLearn

        /// The tab's part of its accessibility identifier.
        var accessibilityKey: String {
            switch self {
            case .all: "all"
            case .learned: "learned"
            case .snippets: "snippets"
            case .neverLearn: "neverLearn"
            }
        }

        var title: String {
            switch self {
            case .all: "All"
            case .learned: "Learned"
            case .snippets: "Snippets"
            case .neverLearn: "Never learn"
            }
        }

        /// Whether the tab shows the Replacements table, which the header's filter narrows.
        var showsReplacements: Bool {
            self == .all || self == .learned
        }

        /// The sorts the tab's rows have what they need for: a snippet has no date and no
        /// count, a never learn pair no count.
        var sorts: [DictionarySort] {
            switch self {
            case .all, .learned: DictionarySort.allCases
            case .snippets: [.name]
            case .neverLearn: [.name, .newest]
            }
        }

        /// The sort in force on the tab while `chosen` is picked: A to Z where the tab cannot
        /// sort that way.
        func sort(for chosen: DictionarySort) -> DictionarySort {
            sorts.contains(chosen) ? chosen : .fresh
        }

        /// Whether a Replacements row shows on this tab; none does on Snippets or Never learn.
        func includes(_ row: DictionaryRow) -> Bool {
            switch self {
            case .all: true
            case .learned: row.isLearned
            case .snippets, .neverLearn: false
            }
        }
    }

    /// A tab's count of what the search matches: the Replacements rows for All and Learned, the
    /// snippets, and the never learn pairs.
    static func count(
        of tab: Tab, replacements: [DictionaryRow], snippets: [DictionaryRow],
        neverLearn: [NeverLearnPair], query: String
    ) -> Int {
        switch tab {
        case .all, .learned:
            replacements.filter { tab.includes($0) && $0.matches(query) }.count
        case .snippets:
            snippets.filter { $0.matches(query) }.count
        case .neverLearn:
            neverLearn.filter { DictionaryRow(heard: $0.heard, written: $0.written).matches(query) }
                .count
        }
    }

    /// The Replacements table: every replacement and every word, sorted by the heard side. A
    /// replacement whose sides match reads as the word it is, and shows once when the same word
    /// is stored as well, so no two rows share an id. A replacement carries its history from
    /// `records` and a word from `words` when they have it.
    static func replacements(
        from vocabulary: Vocabulary, records: [ReplacementRecord] = [], words: [WordRecord] = []
    ) -> [DictionaryRow] {
        let histories = Dictionary(
            records.map { ($0.replacement.spoken, history(of: $0)) },
            uniquingKeysWith: { first, _ in first })
        let wordHistories = Dictionary(
            words.compactMap { record in history(of: record).map { (record.word, $0) } },
            uniquingKeysWith: { first, _ in first })
        let rows =
            vocabulary.replacements.map {
                DictionaryRow(heard: $0.spoken, written: $0.written, history: histories[$0.spoken])
            }
            + vocabulary.words.map {
                DictionaryRow(heard: $0, written: $0, history: wordHistories[$0])
            }
        var seen = Set<String>()
        return rows.filter { seen.insert($0.id).inserted }.sorted(by: heardOrder)
    }

    /// The Source column: how the row got there and when, "Learned in Slack, today 9:41 AM" or
    /// "Added by you, Sat 3 Oct", the how alone for a row saved before awaaz kept track; nil
    /// for a word saved before then, which leaves it blank.
    static func source(
        _ row: DictionaryRow, now: Date = AppClock.now, calendar: Calendar = AppClock.calendar,
        locale: Locale = .autoupdatingCurrent
    ) -> String? {
        guard let history = row.history else { return nil }
        let how =
            switch history.origin {
            case .typed: "Added by you"
            case .learned:
                history.appName.flatMap { $0.isEmpty ? nil : "Learned in \($0)" } ?? "Learned"
            }
        guard let createdAt = history.createdAt else { return how }
        return "\(how), \(moment(createdAt, now: now, calendar: calendar, locale: locale))"
    }

    /// How many takes the row changed, "Changed 6 takes", the Source column's help; nil for a
    /// word, which has no count.
    static func fired(_ row: DictionaryRow) -> String? {
        guard let count = row.history?.firedCount else { return nil }
        return count == 1 ? "Changed 1 take" : "Changed \(count.formatted()) takes"
    }

    /// The Never learn table, sorted by the heard side and then the written one.
    static func neverLearn(from vocabulary: Vocabulary) -> [NeverLearnPair] {
        vocabulary.neverLearn.sorted { lhs, rhs in
            lhs.heard != rhs.heard
                ? heardOrder(lhs.heard, rhs.heard) : heardOrder(lhs.written, rhs.written)
        }
    }

    /// The Why column of the Never learn table: "Undone twice, Fri 2 Oct" or "Removed, today
    /// 9:41 AM", the reason alone when the day is not known.
    static func why(
        _ pair: NeverLearnPair, now: Date = AppClock.now, calendar: Calendar = AppClock.calendar,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let reason =
            switch pair.reason {
            case .removed: "Removed"
            case .undoneTwice: "Undone twice"
            }
        guard let at = pair.at else { return reason }
        return "\(reason), \(moment(at, now: now, calendar: calendar, locale: locale))"
    }

    /// One count of the health line under the table.
    struct HealthCount: Equatable {
        let count: Int
        let label: String
    }

    /// What the health line counts from: "Since learning came on, Thu 1 Oct:"; nil while
    /// learning has done nothing, when the page leaves the line out.
    static func healthLead(
        _ health: LearnHealth, now: Date = AppClock.now, calendar: Calendar = AppClock.calendar,
        locale: Locale = .autoupdatingCurrent
    ) -> String? {
        guard let since = health.since else { return nil }
        return
            "Since learning came on, \(day(since, now: now, calendar: calendar, locale: locale)):"
    }

    /// The Snippets table, sorted by what is said.
    static func snippets(from vocabulary: Vocabulary) -> [DictionaryRow] {
        vocabulary.snippets.map { DictionaryRow(heard: $0.trigger, written: $0.text) }
            .sorted(by: heardOrder)
    }

    /// What saving a Replacements row takes: `old` is the row as stored, nil for a new one,
    /// and `edited` the row as edited, nil to remove it. Equal sides save as a word, an empty
    /// Written as side too; changing a row from one kind to the other removes the old entry.
    /// A row without a heard side is not saved. `rows` is the table as stored: a heard side
    /// that another row already has is refused, since the store would write over that row.
    /// Removing a learned row puts its pair on Never learn, an edit never does; a learned row
    /// saved with a new written side becomes the person's own.
    static func replacementEdits(
        from old: DictionaryRow?, to edited: DictionaryRow?, among rows: [DictionaryRow]
    ) throws(Taken) -> [Edit] {
        guard let edited else {
            return old.map { removal(of: $0, neverLearn: $0.isLearned) } ?? []
        }
        let removing = old.map { removal(of: $0, neverLearn: false) } ?? []
        guard let new = cleaned(replacement: edited), !new.hasSameSides(as: old) else {
            return []
        }
        try refuseTaken(new.heard, old: old, among: rows)
        let addition =
            new.isWord
            ? Edit.addWord(new.heard) : .setReplacement(spoken: new.heard, written: new.written)
        // A replacement keeping its heard side is changed in place.
        if let old, !old.isWord, !new.isWord, old.heard == new.heard {
            return [addition]
        }
        return removing + [addition]
    }

    /// What saving a Snippets row takes: `old` as stored, nil for a new one, and `new` as
    /// edited, nil to remove it. A row missing either side is not saved, and a Say side that
    /// another of `rows` already has is refused.
    static func snippetEdits(
        from old: DictionaryRow?, to new: DictionaryRow?, among rows: [DictionaryRow]
    ) throws(Taken) -> [Edit] {
        guard let new else {
            return old.map { [.removeSnippet(trigger: $0.heard)] } ?? []
        }
        guard let new = cleaned(snippet: new), !new.hasSameSides(as: old) else { return [] }
        try refuseTaken(new.heard, old: old, among: rows)
        var edits: [Edit] = []
        if let old, old.heard != new.heard {
            edits.append(.removeSnippet(trigger: old.heard))
        }
        edits.append(.setSnippet(trigger: new.heard, text: new.written))
        return edits
    }

    /// Both sides trimmed, an empty Written as side taking the heard one; nil without a heard
    /// side.
    private static func cleaned(replacement row: DictionaryRow) -> DictionaryRow? {
        let heard = trimmed(row.heard)
        guard !heard.isEmpty else { return nil }
        let written = trimmed(row.written)
        return DictionaryRow(heard: heard, written: written.isEmpty ? heard : written)
    }

    /// Both sides trimmed; nil when either is empty.
    private static func cleaned(snippet row: DictionaryRow) -> DictionaryRow? {
        let heard = trimmed(row.heard)
        let written = trimmed(row.written)
        guard !heard.isEmpty, !written.isEmpty else { return nil }
        return DictionaryRow(heard: heard, written: written)
    }

    /// Throws when `heard` changes onto the heard side of a row other than `old`.
    private static func refuseTaken(
        _ heard: String, old: DictionaryRow?, among rows: [DictionaryRow]
    ) throws(Taken) {
        guard heard != old?.heard,
            rows.contains(where: { $0.heard == heard && $0.id != old?.id })
        else {
            return
        }
        throw Taken(heard: heard)
    }

    /// What removing a stored row takes. A row whose sides match may be a word, a replacement
    /// saved with both sides the same, or both, so it removes both. With `neverLearn` the pair
    /// the row was learned from goes on Never learn.
    private static func removal(of row: DictionaryRow, neverLearn: Bool) -> [Edit] {
        let replacement: Edit =
            neverLearn
            ? .removeLearned(spoken: row.heard) : .removeReplacement(spoken: row.heard)
        let word: Edit = neverLearn ? .removeLearnedWord(row.heard) : .removeWord(row.heard)
        return row.isWord ? [word, replacement] : [replacement]
    }

    /// The history a record gives its row.
    private static func history(of record: ReplacementRecord) -> DictionaryRow.History {
        DictionaryRow.History(
            origin: record.origin, createdAt: record.createdAt, appName: record.appName,
            firedCount: record.firedCount)
    }

    /// The history a word's record gives its row; nil for a word saved before awaaz kept
    /// track.
    private static func history(of record: WordRecord) -> DictionaryRow.History? {
        record.origin.map {
            DictionaryRow.History(
                origin: $0, createdAt: record.createdAt, appName: record.appName, firedCount: nil)
        }
    }

    /// "today 9:41 AM" or "yesterday 9:41 AM", and further back the day alone, "Fri 2 Oct".
    private static func moment(
        _ date: Date, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        guard let recent = recentDay(date, now: now, calendar: calendar) else {
            return day(date, now: now, calendar: calendar, locale: locale)
        }
        var style = Date.FormatStyle(
            date: .omitted, time: .shortened, locale: locale, calendar: calendar)
        style.timeZone = calendar.timeZone
        return "\(recent) \(date.formatted(style))"
    }

    /// "today", "yesterday", "Fri 2 Oct", with the year when it is not this one.
    private static func day(
        _ date: Date, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        if let recent = recentDay(date, now: now, calendar: calendar) { return recent }
        var style = Date.FormatStyle(locale: locale, calendar: calendar).weekday(.abbreviated)
            .day().month(.abbreviated)
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) {
            style = style.year()
        }
        return date.formatted(style)
    }

    /// "today" or "yesterday" when `date` is one of them.
    private static func recentDay(_ date: Date, now: Date, calendar: Calendar) -> String? {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        else { return nil }
        return "yesterday"
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func heardOrder(_ lhs: DictionaryRow, _ rhs: DictionaryRow) -> Bool {
        heardOrder(lhs.heard, rhs.heard)
    }

    private static func heardOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
}
