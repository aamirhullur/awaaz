import AwaazCore
import AwaazStore
import Foundation

// ADR 0008 D6
enum DictionaryRows {
    struct Taken: Error, Equatable {
        let heard: String

        var message: String {
            "\"\(heard)\" is already in the dictionary."
        }
    }

    enum Edit: Equatable {
        case addWord(String)
        case removeWord(String)
        // ADR 0009 D58
        case removeLearnedWord(String)
        // ADR 0009 D59
        case setReplacement(spoken: String, written: String)
        case removeReplacement(spoken: String)
        case removeLearned(spoken: String)
        case setSnippet(trigger: String, text: String)
        case removeSnippet(trigger: String)
    }

    enum Tab: Hashable, CaseIterable {
        case all
        case learned
        case snippets
        case neverLearn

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

        var showsReplacements: Bool {
            self == .all || self == .learned
        }

        var sorts: [DictionarySort] {
            switch self {
            case .all, .learned: DictionarySort.allCases
            case .snippets: [.name]
            case .neverLearn: [.name, .newest]
            }
        }

        func sort(for chosen: DictionarySort) -> DictionarySort {
            sorts.contains(chosen) ? chosen : .fresh
        }

        func includes(_ row: DictionaryRow) -> Bool {
            switch self {
            case .all: true
            case .learned: row.isLearned
            case .snippets, .neverLearn: false
            }
        }
    }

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

    // ADR 0008 D7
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

    static func fired(_ row: DictionaryRow) -> String? {
        guard let count = row.history?.firedCount else { return nil }
        return count == 1 ? "Changed 1 take" : "Changed \(count.formatted()) takes"
    }

    static func neverLearn(from vocabulary: Vocabulary) -> [NeverLearnPair] {
        vocabulary.neverLearn.sorted { lhs, rhs in
            lhs.heard != rhs.heard
                ? heardOrder(lhs.heard, rhs.heard) : heardOrder(lhs.written, rhs.written)
        }
    }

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

    struct HealthCount: Equatable {
        let count: Int
        let label: String
    }

    static func healthLead(
        _ health: LearnHealth, now: Date = AppClock.now, calendar: Calendar = AppClock.calendar,
        locale: Locale = .autoupdatingCurrent
    ) -> String? {
        guard let since = health.since else { return nil }
        return
            "Since learning came on, \(day(since, now: now, calendar: calendar, locale: locale)):"
    }

    static func snippets(from vocabulary: Vocabulary) -> [DictionaryRow] {
        vocabulary.snippets.map { DictionaryRow(heard: $0.trigger, written: $0.text) }
            .sorted(by: heardOrder)
    }

    // ADR 0008 D8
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
        if let old, !old.isWord, !new.isWord, old.heard == new.heard {
            return [addition]
        }
        return removing + [addition]
    }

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

    private static func cleaned(replacement row: DictionaryRow) -> DictionaryRow? {
        let heard = trimmed(row.heard)
        guard !heard.isEmpty else { return nil }
        let written = trimmed(row.written)
        return DictionaryRow(heard: heard, written: written.isEmpty ? heard : written)
    }

    private static func cleaned(snippet row: DictionaryRow) -> DictionaryRow? {
        let heard = trimmed(row.heard)
        let written = trimmed(row.written)
        guard !heard.isEmpty, !written.isEmpty else { return nil }
        return DictionaryRow(heard: heard, written: written)
    }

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

    // ADR 0008 D9
    private static func removal(of row: DictionaryRow, neverLearn: Bool) -> [Edit] {
        let replacement: Edit =
            neverLearn
            ? .removeLearned(spoken: row.heard) : .removeReplacement(spoken: row.heard)
        let word: Edit = neverLearn ? .removeLearnedWord(row.heard) : .removeWord(row.heard)
        return row.isWord ? [word, replacement] : [replacement]
    }

    private static func history(of record: ReplacementRecord) -> DictionaryRow.History {
        DictionaryRow.History(
            origin: record.origin, createdAt: record.createdAt, appName: record.appName,
            firedCount: record.firedCount)
    }

    private static func history(of record: WordRecord) -> DictionaryRow.History? {
        record.origin.map {
            DictionaryRow.History(
                origin: $0, createdAt: record.createdAt, appName: record.appName, firedCount: nil)
        }
    }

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
