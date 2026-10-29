import AwaazCore
import AwaazStore
import Foundation

/// What the strip at the top of the Dictionary page says of learning from fixes: how many words
/// it learned and how many the person put back, with the newest learned word and its Undo; a
/// how-to while nothing has been learned.
enum DictionaryLearnSummary: Equatable {
    /// The newest learned rule, which the strip names and its Undo takes back.
    struct Latest: Equatable {
        /// The rule's spoken side, as it was saved, which undo is keyed by.
        let heard: String
        let written: String
        let at: Date
    }

    /// Nothing has been learned yet: the strip says how a word is learned.
    case howTo
    /// The counts, and the newest learned rule while one is still there.
    case learned(count: Int, putBack: Int, latest: Latest?)

    /// The strip's state: the counts once learning has
    /// learned anything or a learned rule or never learn pair is there, and the how-to before
    /// then. Learned counts the rows the Learned tab lists and put back the pairs Never learn
    /// lists, the search aside, so the strip and the tabs never disagree; a word undone or
    /// removed leaves the first count for the second, or for the health line.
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

    /// The learned rule added last; nil when there is none with a date.
    static func latest(in records: [ReplacementRecord]) -> Latest? {
        records
            .compactMap { record -> Latest? in
                guard record.origin == .learned, let at = record.createdAt else { return nil }
                return Latest(
                    heard: record.replacement.spoken, written: record.replacement.written, at: at)
            }
            .max { $0.at < $1.at }
    }

    /// The counts the strip makes bold, "6 learned" and "1 put back", or nil when it shows none.
    var countPhrases: (learned: String, putBack: String)? {
        guard case .learned(let count, let putBack, _) = self else { return nil }
        return ("\(count.formatted()) learned", "\(putBack.formatted()) put back")
    }

    /// The counts as one line, "6 learned from your fixes, 1 put back by you", for VoiceOver.
    var countsLine: String? {
        countPhrases.map { "\($0.learned) from your fixes, \($0.putBack) by you" }
    }

    /// The newest learned rule, while there is one.
    var latest: Latest? {
        guard case .learned(_, _, let latest) = self else { return nil }
        return latest
    }

    /// The how-to line shown before anything is learned.
    static let howToLine =
        "Fix a word where it landed, or in Takes. When you fix the same word twice, awaaz learns it."

    /// The words the how-to shows as an example, heard and then written.
    static let howToExample = (heard: "flicker", written: "Flickr")

    /// How long ago the latest rule was learned: "just now" under a minute, then "2 hours ago"
    /// or "yesterday" in the Mac's language.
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

    /// The health counts for the line under the table, in the order the line reads them: what
    /// learning took back, and how often it fired. Learned and put back read in the strip, from
    /// the lists rather than these counts.
    static func otherCounts(_ health: LearnHealth) -> [DictionaryRows.HealthCount] {
        [
            DictionaryRows.HealthCount(count: health.undone, label: "undone"),
            DictionaryRows.HealthCount(count: health.removed, label: "removed"),
            DictionaryRows.HealthCount(count: health.fired, label: "fired"),
            DictionaryRows.HealthCount(count: health.reverted, label: "reverted"),
        ]
    }
}
