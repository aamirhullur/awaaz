import AwaazCore
import AwaazStore
import Foundation

// ADR 0011 D302
struct TodaySummary: Equatable {
    // ADR 0011 D303
    struct Headline: Equatable {
        let lead: String
        let spoken: String?
        let tail: String
    }

    struct Figure: Equatable, Identifiable {
        let value: String
        let label: String

        var id: String { label }
    }

    struct LearnedWord: Equatable, Identifiable {
        let heard: String
        let written: String
        let appName: String?

        var id: String { heard }

        var origin: String {
            guard let appName, !appName.isEmpty else { return "From your fix" }
            return "From your fix in \(appName)"
        }
    }

    let takes: [HistoryRow]
    let topApp: String?
    // ADR 0011 D304
    let topAppShare: Double
    let learned: [LearnedWord]
    let span: TodaySpan
    let week: [Figure]
    private let stats: TakeStats
    private let teachingTakes: Set<HistoryRow.ID>

    init(
        rows: [HistoryRow], outcomes: [HistoryRow.ID: [FixOutcome]] = [:],
        records: [ReplacementRecord] = [], todayStats: TakeStats? = nil,
        weekStats: TakeStats? = nil, now: Date = AppClock.now,
        calendar: Calendar = AppClock.calendar, locale: Locale = .autoupdatingCurrent
    ) {
        func current(_ read: TakeStats?, or listed: @autoclosure () -> [HistoryRow]) -> TakeStats {
            if let read, read.covers(now) { return read }
            return TakeStats(of: listed(), calendar: calendar)
        }
        let today = rows.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
        takes = today
        let day = current(todayStats, or: today)
        stats = day

        let named = today.filter { $0.appName?.isEmpty == false }
        let top = Dictionary(grouping: named, by: \.appLabel)
            .mapValues { TakeStats(of: $0, calendar: calendar) }
            .max { lhs, rhs in
                (lhs.value.words, lhs.value.takes, rhs.key)
                    < (rhs.value.words, rhs.value.takes, lhs.key)
            }
        topApp = top?.key
        topAppShare = day.words > 0 ? Double(top?.value.words ?? 0) / Double(day.words) : 0

        teachingTakes = Set(
            outcomes.filter { _, outcomes in
                outcomes.contains { $0.kind == .learned || $0.kind == .addedWord }
            }.keys)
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

        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)
        let weekly = current(
            weekStats,
            or: rows.filter { row in
                thisWeek.map { $0.start <= row.startedAt && row.startedAt < $0.end } ?? false
            })
        guard weekly.takes > 0 else {
            week = []
            return
        }
        let busiest = Self.busiestHour(byHour: weekly.takesByHour).map { hour in
            var style = Date.FormatStyle(locale: locale, calendar: calendar).hour()
            style.timeZone = calendar.timeZone
            let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
            return Figure(value: start.formatted(style), label: "Busiest hour")
        }
        week =
            [
                Figure(value: weekly.words.formatted(), label: "Words"),
                Figure(value: weekly.takes.formatted(), label: "Takes"),
            ] + [busiest].compactMap(\.self)
    }

    var takeCount: Int { stats.takes }
    var words: Int { stats.words }
    var notLanded: Int { stats.notLanded }

    var isEmpty: Bool {
        takes.isEmpty
    }

    var wordsPerMinute: Int? {
        let seconds = Duration.milliseconds(stats.durationMs).seconds
        guard seconds >= 1 else { return nil }
        return Int((Double(words) / (seconds / 60)).rounded())
    }

    var headline: Headline {
        guard words > 0 else {
            return Headline(lead: "Nothing said yet today", spoken: nil, tail: "")
        }
        let tail =
            switch topApp {
            case nil: ""
            case let app? where words == 1: ", to \(app)"
            case let app? where topAppShare >= 1: ", all of them to \(app)"
            case let app? where topAppShare > 0.5: ", most of them to \(app)"
            case let app?: ", the most to \(app)"
            }
        return Headline(
            lead: "Today you said ",
            spoken: "\(words.formatted()) \(words == 1 ? "word" : "words")",
            tail: tail)
    }

    var figures: [Figure] {
        guard !isEmpty else { return [] }
        let pace = wordsPerMinute.map { Figure(value: $0.formatted(), label: "wpm") }
        let figures: [Figure?] = [
            Figure(value: takeCount.formatted(), label: takeCount == 1 ? "take" : "takes"), pace,
            Figure(value: notLanded.formatted(), label: "did not land"),
            Figure(
                value: learned.count.formatted(),
                label: learned.count == 1 ? "word learned" : "words learned"),
        ]
        return figures.compactMap(\.self)
    }

    func taughtAWord(_ row: HistoryRow) -> Bool {
        teachingTakes.contains(row.id)
    }

    static func busiestHour(byHour counts: [Int]) -> Int? {
        guard let most = counts.max(), most > 0 else { return nil }
        return counts.firstIndex(of: most)
    }
}

extension TakeStats {
    init(of rows: [HistoryRow], calendar: Calendar) {
        var byHour = Array(repeating: 0, count: 24)
        for row in rows { byHour[calendar.component(.hour, from: row.startedAt)] += 1 }
        self.init(
            from: .distantPast, to: .distantFuture, takes: rows.count,
            words: rows.reduce(0) { $0 + $1.wordCount },
            durationMs: rows.reduce(0) { $0 + $1.durationMs }, takesByHour: byHour,
            notLanded: rows.count(where: \.didNotLand))
    }
}

struct TodaySpan: Equatable {
    let start: Date
    let end: Date
    let now: Date
    let marks: [Date]

    static let firstHour = 9
    // ADR 0011 D305
    static let lastHour = 25
    static let labelGaps = 4

    init(rows: [HistoryRow], now: Date, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: now)
        let usualStart = calendar.date(byAdding: .hour, value: Self.firstHour, to: day) ?? day
        let usualEnd = calendar.date(byAdding: .hour, value: Self.lastHour, to: day) ?? day
        let first = rows.map(\.startedAt).reduce(now, min)
        let last = rows.map { $0.startedAt + $0.duration.seconds }.reduce(now, max)
        let start = min(usualStart, calendar.dateInterval(of: .hour, for: first)?.start ?? first)
        let end = max(usualEnd, calendar.dateInterval(of: .hour, for: last)?.end ?? last)
        let hours = max(1, Int((end.timeIntervalSince(start) / 3600).rounded()))
        let step = max(1, Int((Double(hours) / Double(Self.labelGaps)).rounded(.up)))
        self.start = start
        self.end = end
        self.now = now
        marks = stride(from: 0, through: hours, by: step).compactMap {
            calendar.date(byAdding: .hour, value: $0, to: start)
        }
    }

    func fraction(of date: Date) -> CGFloat {
        CGFloat(min(max(date.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1))
    }
}
