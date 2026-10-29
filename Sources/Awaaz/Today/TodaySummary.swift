import AwaazCore
import AwaazStore
import Foundation

/// What the Today page says about the day, worked out from the listed takes, what fixes to them
/// did, the dictionary's records and the store's stats for the day and the week: the sentence,
/// the numbers line, the words learned, the span of the day trace and the week's facts. Pure,
/// so every line of copy is tested.
///
/// The history lists only its newest takes, so the day's counts and the week come from the
/// stats when they cover `now`, and from the listed takes otherwise; the trace, the list and
/// the top app always use the listed takes, which hold the most recent.
struct TodaySummary: Equatable {
    /// The heading's sentence in three parts, so the spoken part can be drawn in the voice
    /// color: `Today you said ` then `164 words` then `, most of them to T3 Code`.
    struct Headline: Equatable {
        let lead: String
        /// The words said, nil when nothing was.
        let spoken: String?
        let tail: String
    }

    /// One count on the numbers line: the value drawn strong, then its label.
    struct Figure: Equatable {
        let value: String
        let label: String
    }

    /// A word learned from a fix: what was heard and what awaaz writes now.
    struct LearnedWord: Equatable, Identifiable {
        let heard: String
        let written: String
        /// The app the fix was made in; nil when the store did not keep it.
        let appName: String?

        var id: String { heard }

        /// `From your fix in T3 Code`, or without the app when it is not known.
        var origin: String {
            guard let appName, !appName.isEmpty else { return "From your fix" }
            return "From your fix in \(appName)"
        }
    }

    /// One line of the This week list.
    struct Fact: Equatable, Identifiable {
        let label: String
        let value: String

        var id: String { label }
    }

    /// Today's listed takes, newest first.
    let takes: [HistoryRow]
    /// How many takes started today, the ones older than the list included.
    let takeCount: Int
    /// Words in today's final texts.
    let words: Int
    /// Time spoken today.
    let speaking: Duration
    /// The app most of today's words went to; nil when no take could tell its app.
    let topApp: String?
    /// The share of today's words that went to `topApp`, 0 to 1.
    let topAppShare: Double
    /// How many apps today's takes could name.
    let appCount: Int
    /// Today's takes whose text was not pasted into a field.
    let notLanded: Int
    /// Words learned from fixes today, newest first.
    let learned: [LearnedWord]
    /// Takes a fix taught a word from.
    let teachingTakes: Set<HistoryRow.ID>
    /// The hours the day trace covers.
    let span: TodaySpan
    /// The This week list.
    let week: [Fact]

    /// The summary of `now`'s day from `rows`, newest first as the history lists them, with
    /// `todayStats` and `weekStats` counting every stored take of the day and the week; stats
    /// that do not cover `now` are left aside.
    init(
        rows: [HistoryRow], outcomes: [HistoryRow.ID: [FixOutcome]] = [:],
        records: [ReplacementRecord] = [], todayStats: TakeStats? = nil,
        weekStats: TakeStats? = nil, now: Date = AppClock.now,
        calendar: Calendar = AppClock.calendar, locale: Locale = .autoupdatingCurrent
    ) {
        let today = rows.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
        takes = today
        if let stats = todayStats, stats.covers(now) {
            takeCount = stats.takes
            words = stats.words
            speaking = .milliseconds(stats.durationMs)
            notLanded = stats.notLanded
        } else {
            takeCount = today.count
            words = today.reduce(0) { $0 + $1.wordCount }
            speaking = today.reduce(.zero) { $0 + $1.duration }
            notLanded = today.count { $0.didNotLand }
        }

        var wordsByApp: [String: (words: Int, takes: Int)] = [:]
        for row in today {
            guard let app = row.appName, !app.isEmpty else { continue }
            wordsByApp[app, default: (0, 0)].words += row.wordCount
            wordsByApp[app, default: (0, 0)].takes += 1
        }
        let top = wordsByApp.max { lhs, rhs in
            if lhs.value.words != rhs.value.words { return lhs.value.words < rhs.value.words }
            if lhs.value.takes != rhs.value.takes { return lhs.value.takes < rhs.value.takes }
            return lhs.key > rhs.key
        }
        topApp = top?.key
        topAppShare = words > 0 ? Double(top?.value.words ?? 0) / Double(words) : 0
        appCount = wordsByApp.count

        let ids = Set(today.map(\.id))
        teachingTakes = Set(
            outcomes.filter { ids.contains($0.key) }
                .filter { $0.value.contains { $0.kind == .learned || $0.kind == .addedWord } }
                .keys)
        learned =
            records
            .filter { record in
                record.origin == .learned
                    && record.createdAt.map { calendar.isDate($0, inSameDayAs: now) } == true
            }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
            .map {
                LearnedWord(
                    heard: $0.replacement.spoken, written: $0.replacement.written,
                    appName: $0.appName)
            }
        span = TodaySpan(rows: today, now: now, calendar: calendar)
        week = Self.week(
            rows: rows, stats: weekStats, now: now, calendar: calendar, locale: locale)
    }

    /// Whether nothing was said today.
    var isEmpty: Bool {
        takes.isEmpty
    }

    /// Words per minute of speaking, rounded; nil before a second has been spoken.
    var wordsPerMinute: Int? {
        let minutes = speaking.seconds / 60
        guard speaking.seconds >= 1 else { return nil }
        return Int((Double(words) / minutes).rounded())
    }

    /// `Today you said 164 words, most of them to T3 Code`: all of them when one app had every
    /// word, the most when the top app had half or less, and no app at all when none could be
    /// told. `Nothing said yet today` before the first word.
    var headline: Headline {
        guard words > 0 else {
            return Headline(lead: "Nothing said yet today", spoken: nil, tail: "")
        }
        let spoken = Self.count(words, "word", "words")
        guard let topApp else { return Headline(lead: "Today you said ", spoken: spoken, tail: "") }
        let tail =
            if words == 1 {
                ", to \(topApp)"
            } else if topAppShare >= 1 {
                ", all of them to \(topApp)"
            } else if topAppShare > 0.5 {
                ", most of them to \(topApp)"
            } else {
                ", the most to \(topApp)"
            }
        return Headline(lead: "Today you said ", spoken: spoken, tail: tail)
    }

    /// The numbers line, `9 takes, 110 wpm, 1 did not land, 2 words learned`, wpm left out
    /// before anything was spoken; empty on a day with no takes.
    var figures: [Figure] {
        guard !isEmpty else { return [] }
        var figures = [
            Figure(value: takeCount.formatted(), label: takeCount == 1 ? "take" : "takes")
        ]
        if let wordsPerMinute {
            figures.append(Figure(value: wordsPerMinute.formatted(), label: "wpm"))
        }
        figures.append(Figure(value: notLanded.formatted(), label: "did not land"))
        figures.append(
            Figure(
                value: learned.count.formatted(),
                label: learned.count == 1 ? "word learned" : "words learned"))
        return figures
    }

    /// Whether a fix to `row` taught a word.
    func taughtAWord(_ row: HistoryRow) -> Bool {
        teachingTakes.contains(row.id)
    }

    /// `1 word` or `164 words`, with the locale's grouping.
    private static func count(_ value: Int, _ one: String, _ many: String) -> String {
        "\(value.formatted()) \(value == 1 ? one : many)"
    }

    /// Words, Takes and Busiest hour over the calendar week holding `now`, from `stats` when
    /// they cover `now`, otherwise from the takes the history lists; empty when the week has
    /// none.
    static func week(
        rows: [HistoryRow], stats: TakeStats? = nil, now: Date, calendar: Calendar,
        locale: Locale
    ) -> [Fact] {
        let takes: Int
        let words: Int
        let hour: Int?
        if let stats, stats.covers(now) {
            takes = stats.takes
            words = stats.words
            hour = busiestHour(byHour: stats.takesByHour)
        } else {
            guard let interval = calendar.dateInterval(of: .weekOfYear, for: now) else {
                return []
            }
            let week = rows.filter {
                $0.startedAt >= interval.start && $0.startedAt < interval.end
            }
            takes = week.count
            words = week.reduce(0) { $0 + $1.wordCount }
            hour = busiestHour(of: week, calendar: calendar)
        }
        guard takes > 0 else { return [] }
        var facts = [
            Fact(label: "Words", value: words.formatted()),
            Fact(label: "Takes", value: takes.formatted()),
        ]
        if let hour {
            facts.append(
                Fact(
                    label: "Busiest hour",
                    value: hourLabel(hour, on: now, calendar: calendar, locale: locale)))
        }
        return facts
    }

    /// The hour of the day that started the most of `rows`, the earliest on a tie.
    static func busiestHour(of rows: [HistoryRow], calendar: Calendar) -> Int? {
        var counts = Array(repeating: 0, count: 24)
        for row in rows {
            counts[calendar.component(.hour, from: row.startedAt)] += 1
        }
        return busiestHour(byHour: counts)
    }

    /// The hour with the most takes in `counts`, one count per hour from midnight, the earliest
    /// on a tie; nil when every count is 0.
    static func busiestHour(byHour counts: [Int]) -> Int? {
        guard let most = counts.max(), most > 0 else { return nil }
        return counts.firstIndex(of: most)
    }

    /// `12 AM`, `3 PM` or `15`, as the locale writes an hour.
    static func hourLabel(_ hour: Int, on day: Date, calendar: Calendar, locale: Locale) -> String {
        let date =
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        var style = Date.FormatStyle(locale: locale, calendar: calendar).hour()
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// The eyebrow over the heading, `Sunday, 5 October` as the locale writes it.
    static func dateLine(
        _ now: Date, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar).weekday(.wide).day()
            .month(.wide)
        style.timeZone = calendar.timeZone
        return now.formatted(style)
    }
}

/// The hours the Today trace covers: 9 AM to 1 AM the next morning, widened to the hour of any
/// take or of now that falls outside, with four or five evenly spaced hour labels.
struct TodaySpan: Equatable {
    let start: Date
    let end: Date
    /// Where the now caret sits.
    let now: Date
    let marks: [Date]

    /// The trace's usual first hour, 9 AM.
    static let firstHour = 9
    /// The trace's usual end, 1 AM the next morning, in hours after midnight.
    static let lastHour = 25
    /// How many gaps the hour labels split the trace into, at most.
    static let labelGaps = 4

    init(rows: [HistoryRow], now: Date, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: now)
        let usualStart = calendar.date(byAdding: .hour, value: Self.firstHour, to: day) ?? day
        let usualEnd = calendar.date(byAdding: .hour, value: Self.lastHour, to: day) ?? day
        let starts = rows.map(\.startedAt) + [now]
        let ends = rows.map { $0.startedAt.addingTimeInterval($0.duration.seconds) } + [now]
        let first = starts.min() ?? now
        let last = ends.max() ?? now
        let firstHourStart = calendar.dateInterval(of: .hour, for: first)?.start ?? first
        let lastHourEnd = calendar.dateInterval(of: .hour, for: last)?.end ?? last
        let start = min(usualStart, firstHourStart)
        let end = max(usualEnd, lastHourEnd)
        let hours = max(1, Int((end.timeIntervalSince(start) / 3600).rounded()))
        let step = max(1, Int((Double(hours) / Double(Self.labelGaps)).rounded(.up)))
        self.start = start
        self.end = end
        self.now = now
        marks = stride(from: 0, through: hours, by: step).compactMap {
            calendar.date(byAdding: .hour, value: $0, to: start)
        }
    }

    /// Where `date` falls on the trace, 0 at the start and 1 at the end.
    func fraction(of date: Date) -> CGFloat {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return CGFloat(min(max(date.timeIntervalSince(start) / total, 0), 1))
    }
}
