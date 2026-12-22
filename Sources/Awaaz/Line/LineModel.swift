import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

struct LineHit: Identifiable, Equatable {
    let spot: LineSpot
    let day: Date
    let at: Date
    let who: String
    let before: String?
    let text: String

    var id: LineSpot { spot }
}

struct LinePromise: Identifiable, Equatable {
    let id: String
    let spot: LineSpot
    let at: Date
    let text: String
    let place: String
}

// ADR 0011 D403
@Observable
final class LineModel {
    enum Place: Equatable {
        case week
        case day
        case call(UUID)
        case words
        case privacy
        case settings

        var isOnTheLine: Bool {
            switch self {
            case .week, .day, .call: true
            case .words, .privacy, .settings: false
            }
        }

        var page: Page {
            switch self {
            case .week, .day: .today
            case .call: .meetings
            case .words: .dictionary
            case .privacy: .privacy
            case .settings: .settings
            }
        }
    }

    private(set) var place = Place.day
    private(set) var shownDay = AppClock.calendar.startOfDay(for: AppClock.now)
    private(set) var days: [LineDay] = []
    private(set) var focus: UUID?
    var lit: LineSpot?
    var hovered: LineSpot?
    private(set) var scroll: LineScroll?
    var query = "" {
        didSet { if query != oldValue { find() } }
    }
    private(set) var hits: [LineHit] = []
    private(set) var error: String?
    // ADR 0011 D407
    private(set) var done: Set<String>

    @ObservationIgnored private var scrolls = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var talks: [HistoryRow] = []
    @ObservationIgnored private var calls: [LineCall] = []
    @ObservationIgnored private var events: [LineEvent] = []
    @ObservationIgnored private var read: [UUID: (row: MeetingListRow, call: LineCall)] = [:]
    @ObservationIgnored private var picked: [UUID: (text: String, said: [LineSaid])] = [:]
    @ObservationIgnored private weak var history: HistoryModel?
    @ObservationIgnored private weak var meetings: MeetingsModel?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        done = Set(defaults.stringArray(forKey: SettingsKey.lineDone) ?? [])
    }

    var isAsking: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var today: Date { AppClock.calendar.startOfDay(for: AppClock.now) }

    var shownIndex: Int { days.firstIndex { $0.day == shownDay } ?? 0 }

    var shown: LineDay { days.first { $0.day == shownDay } ?? LineDay(day: shownDay) }

    var week: DateInterval {
        AppClock.calendar.dateInterval(of: .weekOfYear, for: shownDay)
            ?? DateInterval(start: shownDay, duration: 0)
    }

    var focused: LineCall? {
        focus.flatMap { id in days.lazy.flatMap(\.calls).first { $0.id == id } }
    }

    private var isInCall: Bool {
        if case .call = place { return focused != nil }
        return false
    }

    // ADR 0011 D404
    var zoom: LineZoom {
        LineZoom(
            week: isAsking || place == .week ? 1 : 0, call: !isAsking && isInCall ? 1 : 0,
            row: Double(shownIndex), dim: isAsking ? 1 : 0)
    }

    var height: CGFloat {
        guard place.isOnTheLine else { return 0 }
        if isAsking || place == .week { return LineGeometry.weekHeight(days: days.count) }
        if isInCall, let focused {
            return LineGeometry.callHeight(people: focused.people.count)
        }
        return Brand.Line.dayHeight
    }

    func scene(at now: Date) -> LineScene {
        LineScene(
            days: days, shown: shownIndex, now: now, focus: focused, lit: lit, hovered: hovered,
            hits: isAsking ? hits : [])
    }

    // ADR 0011 D403
    var pageID: String {
        if isAsking { return "found" }
        return switch place {
        case .week: "week \(week.start.timeIntervalSinceReferenceDate)"
        case .day: "day \(shownDay.timeIntervalSinceReferenceDate)"
        case .call(let id): id.uuidString
        case .words, .privacy, .settings: place.page.rawValue
        }
    }

    func follow(_ history: HistoryModel, _ meetings: MeetingsModel) {
        self.history = history
        self.meetings = meetings
        reload()
    }

    func reload() {
        attempt {
            talks = try readTalks()
            calls = try readCalls()
        }
    }

    func reloadTalks() { attempt { talks = try readTalks() } }

    func reloadCalls() { attempt { calls = try readCalls() } }

    private func attempt(_ reading: () throws -> Void) {
        do {
            try reading()
            error = nil
        } catch {
            self.error = "The line could not be read: \(error)"
            Logger.app.error("the line could not be read: \(error)")
        }
        arrange()
    }

    // ADR 0011 D403
    private func arrange() {
        let calendar = AppClock.calendar
        let start = week.start
        let all = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let days = all.map { day in
            func isHere(_ date: Date) -> Bool { calendar.isDate(date, inSameDayAs: day) }
            return LineDay(
                day: day, talks: talks.filter { isHere($0.startedAt) },
                calls: calls.filter { isHere($0.start) }.sorted { $0.start < $1.start },
                events: events.filter { isHere($0.start) }.sorted { $0.start < $1.start })
        }
        .filter { day in
            !calendar.isDateInWeekend(day.day) || !day.isEmpty || day.day == today
                || day.day == shownDay
        }
        if days != self.days { self.days = days }
        if isAsking { find() }
    }

    // ADR 0011 D403
    private func readTalks() throws -> [HistoryRow] {
        guard let history, let store = history.store else { return [] }
        let week = week
        let rows =
            if let oldest = history.rows.last, oldest.startedAt < week.start {
                history.rows.filter { $0.startedAt >= week.start }
            } else {
                try store.takes(since: week.start).map(HistoryRow.init)
            }
        let shown = rows.filter { $0.startedAt < week.end && !Self.isAQuestion($0) }
        let ids = Set(shown.map(\.id))
        picked = picked.filter { ids.contains($0.key) }
        return shown
    }

    // ADR 0011 D410
    private static func isAQuestion(_ row: HistoryRow) -> Bool {
        row.appBundleID.map(AppFlavor.isAwaaz) ?? false
    }

    // ADR 0011 D403
    private func readCalls() throws -> [LineCall] {
        guard let meetings, let store = meetings.store else { return [] }
        let week = week
        let reaches =
            !meetings.hasOlder || (meetings.rows.last?.startedAt ?? AppClock.now) < week.start
        let rows =
            reaches
            ? meetings.rows
            : try store.meetings(limit: MeetingsModel.limit, before: week.end)
                .map(MeetingListRow.init)
        var kept: [UUID: (row: MeetingListRow, call: LineCall)] = [:]
        for row in rows where row.startedAt >= week.start && row.startedAt < week.end {
            if let known = read[row.id], known.row == row {
                kept[row.id] = known
            } else if let transcript = try store.meeting(id: row.id) {
                kept[row.id] = (row, LineCall(MeetingConversation(transcript)))
            }
        }
        read = kept
        return kept.values.map(\.call)
    }

    // ADR 0011 D403
    func take(_ conversation: MeetingConversation) {
        let id = conversation.transcript.meeting.id
        guard let known = read[id] else { return }
        let call = LineCall(conversation)
        guard call != known.call else { return }
        read[id] = (known.row, call)
        calls = read.values.map(\.call)
        arrange()
    }

    // ADR 0011 D408
    func readEvents(from coordinator: MeetingCoordinator) async {
        let week = week
        let found = await coordinator.events(from: week.start, to: week.end)
        guard week == self.week, !Task.isCancelled else { return }
        let events = found.compactMap(LineEvent.init)
        guard events != self.events else { return }
        self.events = events
        arrange()
    }

    func go(to place: Place, day: Date? = nil, lit: LineSpot? = nil) {
        if let day, day != shownDay {
            let isInWeek = week.contains(day)
            shownDay = day
            if isInWeek { arrange() } else { reload() }
        }
        if case .call(let id) = place { focus = id }
        self.place = place
        self.lit = lit
        bring(lit)
        hovered = nil
        if !query.isEmpty { query = "" }
    }

    func show(_ spot: LineSpot) {
        lit = spot
        bring(spot)
    }

    // ADR 0011 D404
    private func bring(_ spot: LineSpot?) {
        scrolls += 1
        scroll = spot.map { LineScroll(spot: $0, count: scrolls) }
    }

    func open(_ hit: LineHit) {
        switch hit.spot {
        case .turn(let call, _), .call(let call):
            go(to: .call(call), day: hit.day, lit: hit.spot)
        case .talk, .event: go(to: .day, day: hit.day, lit: hit.spot)
        }
    }

    // ADR 0011 D404
    func open(_ spot: LineSpot) {
        switch spot {
        case .talk(let id):
            guard let day = days.first(where: { $0.talks.contains { $0.id == id } }) else { return }
            go(to: .day, day: day.day, lit: spot)
        case .call(let id), .turn(let id, _):
            guard let day = days.first(where: { $0.calls.contains { $0.id == id } }) else { return }
            go(to: .call(id), day: day.day, lit: spot == .call(id) ? nil : spot)
        case .event: break
        }
    }

    // ADR 0011 D404
    func zoomOut() {
        if !query.isEmpty {
            query = ""
            return
        }
        switch place {
        case .call(let id): go(to: .day, lit: .call(id))
        case .day where lit != nil: lit = nil
        case .day: go(to: .week)
        case .week: break
        case .words, .privacy, .settings: go(to: .day)
        }
    }

    func show(dayOffset: Int) {
        guard let day = AppClock.calendar.date(byAdding: .day, value: dayOffset, to: shownDay),
            day <= today
        else { return }
        go(to: .day, day: day)
    }

    // ADR 0011 D411
    func follow(_ page: Page, takes selected: HistoryRow?) {
        switch page {
        case .today:
            if place != .day, place != .week { go(to: .day) }
        case .takes:
            guard let selected else { return go(to: .day) }
            go(
                to: .day, day: AppClock.calendar.startOfDay(for: selected.startedAt),
                lit: .talk(selected.id))
        case .meetings: break
        case .dictionary: if place != .words { go(to: .words) }
        case .privacy: if place != .privacy { go(to: .privacy) }
        case .settings: if place != .settings { go(to: .settings) }
        }
    }

    // ADR 0011 D411
    func follow(call id: UUID?) {
        guard let id else {
            if case .call = place { go(to: .day) }
            return
        }
        guard place != .call(id), let row = meetings?.rows.first(where: { $0.id == id }) else {
            return
        }
        go(to: .call(id), day: AppClock.calendar.startOfDay(for: row.startedAt))
    }

    // ADR 0011 D407
    func promises(on days: [LineDay]) -> [LinePromise] {
        days.flatMap { day in
            let talks = day.talks.flatMap { row in
                said(in: row).filter { $0.kind == .will }.map {
                    LinePromise(
                        id: "\(row.id.uuidString):\($0.order)", spot: .talk(row.id),
                        at: row.startedAt,
                        text: $0.text, place: "In \(row.appLabel)")
                }
            }
            let calls = day.calls.flatMap { call in
                call.said.filter { $0.kind == .will && $0.person == 0 }.map { said in
                    LinePromise(
                        id: "\(call.id.uuidString):\(said.id)", spot: .turn(call.id, said.turn),
                        at: call.turns.first { $0.id == said.turn }.map(call.when) ?? call.start,
                        text: said.text,
                        place: call.company.map { "To \($0), in \(call.title)" }
                            ?? "In \(call.title)")
                }
            }
            return talks + calls
        }
        .sorted { $0.at > $1.at }
    }

    // ADR 0011 D407
    private func said(in row: HistoryRow) -> [LineSaid] {
        if let known = picked[row.id], known.text == row.finalText { return known.said }
        let said = LineSaid.picked(from: row)
        picked[row.id] = (row.finalText, said)
        return said
    }

    func setDone(_ promise: LinePromise, _ isDone: Bool) {
        if isDone { done.insert(promise.id) } else { done.remove(promise.id) }
        defaults.set(done.sorted(), forKey: SettingsKey.lineDone)
    }

    // ADR 0011 D413
    func forgetTicks() {
        done = []
        defaults.removeObject(forKey: SettingsKey.lineDone)
    }

    // ADR 0011 D409
    func next(after now: Date) -> LineEvent? {
        days.first { $0.day == today }?.events.first {
            $0.start > now && $0.start.timeIntervalSince(now) < Brand.Line.soon
        }
    }

    // ADR 0011 D409
    func leftOpen(with people: [String]) -> (call: LineCall, said: LineSaid)? {
        let wanted = Set(people.map(Self.firstName))
        let last = days.flatMap(\.calls).sorted { $0.start > $1.start }.first { call in
            !wanted.isDisjoint(with: call.others.map(Self.firstName))
        }
        guard let last, let said = last.said.last(where: { $0.kind == .open }) else { return nil }
        return (last, said)
    }

    static func firstName(_ name: String) -> String {
        name.split(separator: " ").first.map { $0.lowercased() } ?? name.lowercased()
    }

    // ADR 0011 D410
    private func find() {
        guard isAsking else {
            hits = []
            return
        }
        let finder = LineFinder(query)
        let found = finder.hits(in: days) + older(finder)
        if found != hits { hits = found }
    }

    // ADR 0011 D410
    private func older(_ finder: LineFinder) -> [LineHit] {
        guard let word = finder.rarest, let store = history?.store else { return [] }
        let start = week.start
        do {
            let takes = try store.takes(matching: word, limit: Brand.Line.olderLimit, before: start)
            let calls = try store.meetings(
                matching: word, limit: Brand.Line.olderLimit, before: start)
            let day = LineDay(
                day: start, talks: takes.map(HistoryRow.init).filter { !Self.isAQuestion($0) },
                calls: calls.map { LineCall(MeetingConversation($0)) })
            return finder.hits(in: [day])
        } catch {
            Logger.app.error("older words could not be searched: \(error)")
            return []
        }
    }
}

extension LineCall.Turn {
    init(_ row: HistoryRow) {
        self.init(id: 0, person: 0, start: 0, end: row.duration.seconds, text: row.finalText)
    }
}
