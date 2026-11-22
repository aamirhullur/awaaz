import AwaazCore
import AwaazStore
import Foundation

enum DictionaryLearnSummary: Equatable {
    struct Latest: Equatable {
        // ADR 0009 D53
        let heard: String
        let written: String
        let at: Date
    }

    case howTo
    case learned(count: Int, putBack: Int, latest: Latest?)

    // ADR 0009 D54
    static func make(
        health: LearnHealth, records: [ReplacementRecord], replacements: [DictionaryRow],
        neverLearn: [NeverLearnPair]
    ) -> DictionaryLearnSummary {
        let latest = latest(in: records)
        let count = { (tab: DictionaryRows.Tab) in
            DictionaryRows.count(
                of: tab, replacements: replacements, snippets: [], neverLearn: neverLearn,
                query: "")
        }
        let learned = count(.learned)
        let putBack = count(.neverLearn)
        guard health.learned > 0 || learned > 0 || putBack > 0 || latest != nil else {
            return .howTo
        }
        return .learned(count: learned, putBack: putBack, latest: latest)
    }

    static func latest(in records: [ReplacementRecord]) -> Latest? {
        records
            .compactMap { record -> Latest? in
                guard record.origin == .learned, let at = record.createdAt else { return nil }
                return Latest(
                    heard: record.replacement.spoken, written: record.replacement.written, at: at)
            }
            .max { $0.at < $1.at }
    }

    var countPhrases: (learned: String, putBack: String)? {
        guard case .learned(let count, let putBack, _) = self else { return nil }
        return ("\(count.formatted()) learned", "\(putBack.formatted()) put back")
    }

    var countsLine: String? {
        countPhrases.map { "\($0.learned) from your fixes, \($0.putBack) by you" }
    }

    var latest: Latest? {
        guard case .learned(_, _, let latest) = self else { return nil }
        return latest
    }

    static let howToLine =
        "Fix a word where it landed, or in Takes. When you fix the same word twice, awaaz learns it."

    static let howToExample = (heard: "flicker", written: "Flickr")

    static func when(
        _ date: Date, now: Date = AppClock.now, locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = AppClock.calendar
    ) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
    }

    // ADR 0009 D55
    static func otherCounts(_ health: LearnHealth) -> [DictionaryRows.HealthCount] {
        [
            DictionaryRows.HealthCount(count: health.undone, label: "undone"),
            DictionaryRows.HealthCount(count: health.removed, label: "removed"),
            DictionaryRows.HealthCount(count: health.fired, label: "fired"),
            DictionaryRows.HealthCount(count: health.reverted, label: "reverted"),
        ]
    }
}
