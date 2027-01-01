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
        case removeNeverLearn(NeverLearnPair)
        // ADR 0009 D63
        case removeAllLearned
        // ADR 0009 D62
        case undoAddedWord(String, heard: String)
        case setSnippet(trigger: String, text: String)
        case removeSnippet(trigger: String)

        func apply(to store: TakeStore) throws {
            switch self {
            case .addWord(let word): try store.addWord(word)
            case .removeWord(let word): try store.removeWord(word)
            case .removeLearnedWord(let word): try store.removeLearnedWord(word)
            case .setReplacement(let spoken, let written):
                let row = DictionaryRow(heard: spoken, written: written).trimmed
                guard !row.heard.isEmpty, !row.written.isEmpty else { return }
                try store.setReplacement(Replacement(spoken: row.heard, written: row.written))
            case .removeReplacement(let spoken): try store.removeReplacement(spoken: spoken)
            case .removeLearned(let spoken):
                try store.removeReplacement(spoken: spoken, neverLearn: true)
            case .removeNeverLearn(let pair):
                try store.removeNeverLearn(heard: pair.heard, written: pair.written)
            case .removeAllLearned: try store.removeLearnedReplacements()
            case .undoAddedWord(let word, let heard): try store.undoAddedWord(word, heard: heard)
            case .setSnippet(let trigger, let text):
                try store.setSnippet(Snippet(trigger: trigger, text: text))
            case .removeSnippet(let trigger): try store.removeSnippet(trigger: trigger)
            }
        }
    }

    enum Tab: String, CaseIterable {
        case all
        case learned
        case snippets
        case neverLearn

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
            sorts.contains(chosen) ? chosen : .name
        }
    }

    // ADR 0008 D7
    static func replacements(
        from vocabulary: Vocabulary, records: [ReplacementRecord] = [], words: [WordRecord] = []
    ) -> [DictionaryRow] {
        let histories = Dictionary(
            records.map { record in
                (
                    record.replacement.spoken,
                    DictionaryRow.History(
                        origin: record.origin, createdAt: record.createdAt,
                        appName: record.appName, firedCount: record.firedCount)
                )
            },
            uniquingKeysWith: { first, _ in first })
        let wordHistories = Dictionary(
            words.compactMap { record in
                record.origin.map {
                    (
                        record.word,
                        DictionaryRow.History(
                            origin: $0, createdAt: record.createdAt, appName: record.appName,
                            firedCount: nil)
                    )
                }
            },
            uniquingKeysWith: { first, _ in first })
        let rows =
            vocabulary.replacements.map {
                DictionaryRow(heard: $0.spoken, written: $0.written, history: histories[$0.spoken])
            }
            + vocabulary.words.map {
                DictionaryRow(heard: $0, written: $0, history: wordHistories[$0])
            }
        var seen = Set<String>()
        return rows.filter { seen.insert($0.id).inserted }
            .sorted { heardOrder($0.heard, $1.heard) }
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
            .sorted { heardOrder($0.heard, $1.heard) }
    }

    // ADR 0008 D8
    static func edits(
        _ kind: DictionaryDraft.Kind, from old: DictionaryRow?, to edited: DictionaryRow,
        among rows: [DictionaryRow]
    ) throws(Taken) -> [Edit] {
        let edited = edited.trimmed
        let new = DictionaryRow(
            heard: edited.heard,
            written: kind == .replacement && edited.written.isEmpty ? edited.heard : edited.written)
        guard !new.heard.isEmpty, !new.written.isEmpty, !new.hasSameSides(as: old) else {
            return []
        }
        if new.heard != old?.heard,
            rows.contains(where: { $0.heard == new.heard && $0.id != old?.id })
        {
            throw Taken(heard: new.heard)
        }
        switch kind {
        case .replacement:
            let addition =
                new.isWord
                ? Edit.addWord(new.heard)
                : .setReplacement(spoken: new.heard, written: new.written)
            guard let old, old.isWord || new.isWord || old.heard != new.heard else {
                return [addition]
            }
            return removal(of: old, neverLearn: false) + [addition]
        case .snippet:
            let addition = Edit.setSnippet(trigger: new.heard, text: new.written)
            guard let old, old.heard != new.heard else { return [addition] }
            return [.removeSnippet(trigger: old.heard), addition]
        }
    }

    // ADR 0008 D9
    static func removal(of row: DictionaryRow, neverLearn: Bool) -> [Edit] {
        let both: [Edit] =
            neverLearn
            ? [.removeLearnedWord(row.heard), .removeLearned(spoken: row.heard)]
            : [.removeWord(row.heard), .removeReplacement(spoken: row.heard)]
        return row.isWord ? both : Array(both.dropFirst())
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

    private static func heardOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
}
