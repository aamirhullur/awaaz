import AwaazCore
import AwaazMeetings
import AwaazStore
import Foundation
import Observation
import os

nonisolated struct LineHit: Identifiable, Equatable {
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

    // ADR 0011 D410
    enum Search: Equatable {
        case idle
        case running
        case done
        case full
        case failed
    }

    // ADR 0011 D418
    enum Fault: CaseIterable {
        case talks
        case calls
        case search
        case sound
    }

    private(set) var place = Place.day
    private(set) var shownDay = AppClock.calendar.startOfDay(for: AppClock.now)
    private(set) var days: [LineDay] = []
    private(set) var focus: UUID?
    var lit: LineSpot?
    var hovered: LineSpot?
    private(set) var scroll: LineScroll?
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            find()
            forgetQuestion()
        }
    }
    private(set) var hits: [LineHit] = []
    // ADR 0011 D410
    private(set) var search = Search.idle
    // ADR 0011 D418
    private(set) var faults: [Fault: String] = [:]
    private(set) var today = AppClock.calendar.startOfDay(for: AppClock.now)
    let playback = AudioPlayback()
    // ADR 0011 D407
    private(set) var done: Set<String>

    // ADR 0011 D407
    @ObservationIgnored private var tickedNow: Set<String> = []
    @ObservationIgnored private var scrolls = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var talks: [HistoryRow] = []
    @ObservationIgnored private var rows: [MeetingListRow] = []
    @ObservationIgnored private var events: [LineEvent] = []
    // ADR 0011 D415
    @ObservationIgnored private var read: [UUID: Read] = [:]
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    @ObservationIgnored private var near: [LineHit] = []
    @ObservationIgnored private var far: [LineHit] = []
    @ObservationIgnored private(set) var finding: Task<Void, Never>?
    // ADR 0011 D410
    @ObservationIgnored private var question: (take: UUID, text: String, at: Date)?
    // ADR 0011 D417
    @ObservationIgnored private var isAnswered = false
    @ObservationIgnored private var opensFirst = false
    private(set) var isPicking = false
    @ObservationIgnored private var picked: [UUID: (text: String, said: [LineSaid])] = [:]
    @ObservationIgnored private weak var history: HistoryModel?
    @ObservationIgnored private weak var meetings: MeetingsModel?

    // ADR 0011 D415
    private struct Read {
        let row: MeetingListRow
        var call: LineCall
        var isPicked: Bool
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        done = Set(defaults.stringArray(forKey: SettingsKey.lineDone) ?? [])
    }

    // ADR 0011 D418
    var error: String? { Fault.allCases.lazy.compactMap { self.faults[$0] }.first }

    var isAsking: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var shownIndex: Int { days.firstIndex { $0.day == shownDay } ?? 0 }

    var shown: LineDay { days.first { $0.day == shownDay } ?? LineDay(day: shownDay) }

    var week: DateInterval {
        AppClock.calendar.dateInterval(of: .weekOfYear, for: shownDay)
            ?? DateInterval(start: shownDay, duration: 0)
    }

    // ADR 0011 D416
    func holds(_ date: Date) -> Bool {
        let week = week
        return date >= week.start && date < week.end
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
            hits: isAsking ? hits : [], isPicking: isPicking && place == .week)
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
        dayChanged()
        reload()
    }

    // ADR 0011 D416
    func dayChanged() {
        let was = today
        today = AppClock.calendar.startOfDay(for: AppClock.now)
        guard today != was else { return }
        if shownDay == was, !isInCall, !isAsking {
            go(to: place, day: today)
        } else {
            let noon = shownDay.addingTimeInterval(12 * 3600)
            shownDay = AppClock.calendar.startOfDay(for: noon)
        }
        reload()
    }

    // ADR 0011 D416
    func leave() {
        go(to: .day, day: today)
        tickedNow = []
        playback.stop()
    }

    func reload() {
        attempt(.talks) { talks = try readTalks() }
        attempt(.calls) { try readCalls() }
        arrange()
        if isAsking { find(afresh: true) }
    }

    func reloadTalks() {
        attempt(.talks) { talks = try readTalks() }
        arrange()
        // ADR 0011 D410
        if isAsking, search == .failed, history?.store != nil { find() }
    }

    func reloadCalls() {
        attempt(.calls) { try readCalls() }
        arrange()
    }

    private func attempt(_ fault: Fault, _ reading: () throws -> Void) {
        do {
            try reading()
            clear(fault)
        } catch {
            fail(fault, "The line could not be read", error)
        }
    }

    private func clear(_ fault: Fault) {
        if faults[fault] != nil { faults[fault] = nil }
    }

    private func fail(_ fault: Fault, _ what: String, _ error: any Error) {
        faults[fault] = "\(what): \(error)"
        Logger.app.error("\(what, privacy: .public): \(error)")
    }

    // ADR 0011 D403
    private func arrange() {
        let calendar = AppClock.calendar
        let start = week.start
        let all = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        // ADR 0011 D415
        let calls = rows.map { read[$0.id]?.call ?? LineCall($0) }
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
        guard days != self.days else { return }
        self.days = days
        if isAsking { findNear() }
    }

    // ADR 0011 D403
    private func readTalks() throws -> [HistoryRow] {
        guard let history, let store = history.store else { return [] }
        let week = week
        let rows =
            if let oldest = history.rows.last, oldest.startedAt < week.start {
                history.rows.filter { $0.startedAt >= week.start }
            } else {
                try store.takes(since: week.start, before: week.end).map(HistoryRow.init)
            }
        let shown = rows.filter { $0.startedAt < week.end }
        let ids = Set(shown.map(\.id))
        picked = picked.filter { ids.contains($0.key) }
        return shown
    }

    // ADR 0011 D415
    private func readCalls() throws {
        reading?.cancel()
        reading = nil
        guard let meetings, let store = meetings.store else {
            rows = []
            read = [:]
            return
        }
        let week = week
        let reaches =
            !meetings.hasOlder || (meetings.rows.last?.startedAt ?? AppClock.now) < week.start
        let known =
            reaches
            ? meetings.rows
            : try store.meetings(limit: MeetingsModel.limit, before: week.end, since: week.start)
                .map(MeetingListRow.init)
        rows = known.filter { $0.startedAt >= week.start && $0.startedAt < week.end }
        var kept = rows
        for row in lastOnes(among: meetings.rows) where !kept.contains(where: { $0.id == row.id }) {
            kept.append(row)
        }
        let ids = Set(kept.map(\.id))
        read = read.filter { ids.contains($0.key) }
        var unread = kept.filter { read[$0.id]?.row != $0 }
        if let open = meetings.conversation,
            let at = unread.firstIndex(where: { $0.id == open.transcript.meeting.id })
        {
            keep(LineCall(open), of: unread.remove(at: at))
        }
        guard !unread.isEmpty || nextUnpicked != nil else { return }
        reading = Task { [weak self, unread] in await self?.hear(unread, in: store) }
    }

    // ADR 0011 D409
    private func lastOnes(among rows: [MeetingListRow]) -> [MeetingListRow] {
        let now = AppClock.now
        let before = rows.filter { $0.startedAt < week.start }
        let ahead = events.filter {
            $0.start > now && AppClock.calendar.isDate($0.start, inSameDayAs: now)
        }
        return ahead.compactMap { event in
            let wanted = Set(event.people.map(Self.firstName))
            return before.first { !wanted.isDisjoint(with: $0.people.map(Self.firstName)) }
        }
    }

    // ADR 0011 D415
    private var isHearing: Bool { rows.contains { read[$0.id] == nil } }

    // ADR 0011 D415
    private func hear(_ unread: [MeetingListRow], in store: TakeStore) async {
        defer { if !Task.isCancelled { reading = nil } }
        if !unread.isEmpty {
            let heard = await Self.calls(unread.map(\.id), in: store)
            guard !Task.isCancelled else { return }
            for row in unread {
                if let call = heard.calls[row.id] { keep(call, of: row) }
            }
            arrange()
            if let error = heard.error { fail(.calls, "A call could not be read", error) }
        }
        while !Task.isCancelled, let call = nextUnpicked {
            let said = await Self.picked(from: call.turns)
            guard var known = read[call.id], known.call.hasSameTalk(as: call) else { continue }
            known.call.said = said
            known.isPicked = true
            read[call.id] = known
            arrange()
        }
    }

    // ADR 0011 D415
    private func keep(_ call: LineCall, of row: MeetingListRow) {
        var call = call
        var isPicked = call.isLive
        if let known = read[row.id], known.isPicked, known.call.hasSameTalk(as: call) {
            call.said = known.call.said
            isPicked = true
        }
        read[row.id] = Read(row: row, call: call, isPicked: isPicked)
    }

    // ADR 0011 D415
    private var nextUnpicked: LineCall? {
        let left = read.values.filter { !$0.isPicked }.map(\.call)
        let shown = left.filter { AppClock.calendar.isDate($0.start, inSameDayAs: shownDay) }
        return (shown.isEmpty ? left : shown).max { $0.start < $1.start }
    }

    // ADR 0011 D415
    @concurrent private nonisolated static func calls(
        _ ids: [UUID], in store: TakeStore
    ) async -> (calls: [UUID: LineCall], error: (any Error)?) {
        var calls: [UUID: LineCall] = [:]
        var fault: (any Error)?
        for id in ids {
            guard !Task.isCancelled else { break }
            do {
                let transcript = try await store.onQueue { try $0.meeting(id: id) }
                if let transcript { calls[id] = LineCall(MeetingConversation(transcript)) }
            } catch {
                fault = error
            }
        }
        return (calls, fault)
    }

    // ADR 0011 D415
    @concurrent private nonisolated static func picked(
        from turns: [LineCall.Turn]
    ) async -> [LineSaid] {
        LineSaid.picked(from: turns)
    }

    // ADR 0011 D403
    func take(_ conversation: MeetingConversation) {
        let id = conversation.transcript.meeting.id
        guard let row = read[id]?.row ?? rows.first(where: { $0.id == id }) else { return }
        keep(LineCall(conversation), of: row)
        arrange()
        // ADR 0011 D404
        if case .turn(id, let turn) = lit, let now = conversation.turn(holding: turn)?.id,
            now != turn
        {
            show(.turn(id, now), atOnce: true)
        }
        guard reading == nil, nextUnpicked != nil, let store = meetings?.store else { return }
        reading = Task { [weak self] in await self?.hear([], in: store) }
    }

    // ADR 0011 D408
    func readEvents(from coordinator: MeetingCoordinator) async {
        let week = week
        let found = await coordinator.events(from: week.start, to: week.end)
        guard week == self.week, !Task.isCancelled else { return }
        show(found)
    }

    // ADR 0011 D408
    func show(_ found: [CalendarEvent]) {
        let events = found.compactMap(LineEvent.init)
        guard events != self.events else { return }
        self.events = events
        arrange()
        // ADR 0011 D409
        reloadCalls()
    }

    func go(to place: Place, day: Date? = nil, lit: LineSpot? = nil) {
        isPicking = false
        clear(.sound)
        if let day, day != shownDay {
            let isInWeek = holds(day)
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

    func show(_ spot: LineSpot, atOnce: Bool = false) {
        lit = spot
        bring(spot, atOnce: atOnce)
    }

    // ADR 0011 D404
    func unfold(_ spot: LineSpot) {
        lit = spot
        bring(spot, inSight: true)
    }

    // ADR 0011 D404
    private func bring(_ spot: LineSpot?, atOnce: Bool = false, inSight: Bool = false) {
        scrolls += 1
        scroll = spot.map {
            LineScroll(spot: $0, count: scrolls, isAtOnce: atOnce, isInSight: inSight)
        }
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
            guard let start = rows.first(where: { $0.id == id })?.startedAt ?? read[id]?.call.start
            else { return }
            go(
                to: .call(id), day: AppClock.calendar.startOfDay(for: start),
                lit: spot == .call(id) ? nil : spot)
        case .event: break
        }
    }

    // ADR 0011 D404
    func zoomOut() {
        if !query.isEmpty {
            query = ""
            lit = nil
            return
        }
        switch place {
        case .call(let id): go(to: .day, lit: .call(id))
        case .day:
            if case .talk = lit { lit = nil } else { go(to: .week) }
        case .week: break
        case .words, .privacy, .settings: go(to: .day)
        }
    }

    // ADR 0011 D416
    var canTurnForward: Bool {
        place == .week ? !holds(today) && shownDay < today : shownDay < today
    }

    // ADR 0011 D416
    func turn(by steps: Int) {
        let days = place == .week ? steps * 7 : steps
        guard steps < 0 || canTurnForward,
            let day = AppClock.calendar.date(byAdding: .day, value: days, to: shownDay)
        else { return }
        go(to: place == .week ? .week : .day, day: min(day, today))
    }

    // ADR 0011 D417
    private var spots: [LineSpot] {
        if isAsking { return hits.map(\.spot) }
        return switch place {
        case .day: shown.entries.map(\.id)
        case .call(let id): focused?.turns.map { .turn(id, $0.id) } ?? []
        case .week, .words, .privacy, .settings: []
        }
    }

    // ADR 0011 D417
    func step(by steps: Int) -> Bool {
        if place == .week, !isAsking { return pick(by: steps) }
        let spots = spots
        guard !spots.isEmpty else { return false }
        let at = lit.flatMap { spots.firstIndex(of: $0) }
        let next = at.map { min(max($0 + steps, 0), spots.count - 1) }
        show(spots[next ?? (steps > 0 ? 0 : spots.count - 1)], atOnce: true)
        return true
    }

    // ADR 0011 D417
    private func pick(by steps: Int) -> Bool {
        let past = days.map(\.day).filter { $0 <= today }
        guard let at = past.firstIndex(of: shownDay) else { return false }
        go(to: .week, day: past[min(max(at + steps, 0), past.count - 1)])
        isPicking = true
        return true
    }

    // ADR 0011 D417
    func openLit() {
        if isAsking {
            guard isAnswered else { return opensFirst = true }
            if let hit = hits.first(where: { $0.spot == lit }) ?? hits.first { open(hit) }
        } else if place == .week {
            go(to: .day)
        } else if case .call(let id) = lit, place == .day {
            open(.call(id))
        }
    }

    // ADR 0011 D417
    func playLit() -> Bool {
        guard query.isEmpty else { return false }
        guard place == .day, case .talk(let id) = lit, let history,
            shown.talks.contains(where: { $0.id == id && $0.hasAudio })
        else { return true }
        do {
            try playback.toggle(take: id) { try history.audio(for: id) }
            clear(.sound)
        } catch {
            fail(.sound, "The take could not be played", error)
        }
        return true
    }

    // ADR 0011 D411
    func follow(_ page: Page, takes selected: HistoryRow?) {
        switch page {
        case .today:
            if place != .day, place != .week { go(to: .day, day: today) }
        case .takes:
            guard let selected else { return go(to: .day, day: today) }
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
        guard place != .call(id), let meetings else { return }
        let open = meetings.conversation?.transcript.meeting
        guard
            let start = open?.id == id
                ? open?.startedAt : meetings.rows.first(where: { $0.id == id })?.startedAt
        else { return }
        go(to: .call(id), day: AppClock.calendar.startOfDay(for: start))
    }

    // ADR 0011 D407
    var owed: [LinePromise] {
        guard shownDay == today else { return promises(on: [shown]) }
        return promises(on: days).filter {
            $0.at >= today || !done.contains($0.id) || tickedNow.contains($0.id)
        }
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
        if isDone { tickedNow.insert(promise.id) }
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
        let last = read.values.map(\.call).sorted { $0.start > $1.start }.first { call in
            !wanted.isDisjoint(with: call.others.map(Self.firstName))
        }
        guard let last, let said = last.said.last(where: { $0.kind == .open }) else { return nil }
        return (last, said)
    }

    static func firstName(_ name: String) -> String {
        name.split(separator: " ").first.map { $0.lowercased() } ?? name.lowercased()
    }

    // ADR 0011 D410
    func landed(_ take: UUID, _ text: String, at date: Date) {
        question = (take, text, date)
        forgetQuestion()
    }

    // ADR 0011 D410
    private func forgetQuestion() {
        guard let asked = question else { return }
        guard Date.now.timeIntervalSince(asked.at) < Brand.Line.landing else {
            return question = nil
        }
        guard isAsked(asked.text) else { return }
        question = nil
        _ = history?.delete(ids: [asked.take])
    }

    // ADR 0011 D410
    private func isAsked(_ text: String) -> Bool {
        func spaced(_ text: String) -> String {
            " " + LineFinder.words(of: text).joined(separator: " ") + " "
        }
        return isAsking && spaced(query).contains(spaced(text))
    }

    // ADR 0011 D410
    private func find(afresh: Bool = false) {
        finding?.cancel()
        finding = nil
        isAnswered = false
        opensFirst = false
        clear(.search)
        if afresh || !isAsking {
            near = []
            far = []
            showFound()
        }
        search = isAsking ? .running : .idle
        guard isAsking else { return }
        let finder = LineFinder(query)
        finding = Task { [weak self] in
            try? await Task.sleep(for: Brand.Line.findPause)
            guard !Task.isCancelled else { return }
            await self?.look(for: finder)
        }
    }

    // ADR 0011 D410
    private func look(for finder: LineFinder) async {
        let week = week
        let days = days
        let found = await LineSearch.hits(of: finder, in: days)
        guard !Task.isCancelled else { return }
        near = found
        far = []
        showFound()
        isAnswered = true
        if opensFirst, let hit = hits.first { return open(hit) }
        guard let store = history?.store else { return search = .failed }
        let past = LineSearch(finder: finder, store: store)
        var place = LineSearch.Place()
        do {
            while !place.isOver, hits.count < Brand.Line.mostFound {
                let read = try await past.hits(from: place, outside: week)
                guard !Task.isCancelled else { return }
                place = read.next
                guard !read.hits.isEmpty else { continue }
                far += read.hits
                showFound()
            }
        } catch {
            guard !Task.isCancelled else { return }
            search = .failed
            return fail(.search, "Older words could not be searched", error)
        }
        // ADR 0011 D415
        while isHearing, let reading { await reading.value }
        guard !Task.isCancelled else { return }
        let again = await LineSearch.hits(of: finder, in: self.days)
        guard !Task.isCancelled else { return }
        near = again
        showFound()
        if opensFirst, let hit = hits.first { return open(hit) }
        search = isHearing ? .failed : place.isOver ? .done : .full
    }

    // ADR 0011 D410
    private func findNear() {
        let finder = LineFinder(query)
        let days = days
        Task { [weak self] in
            let found = await LineSearch.hits(of: finder, in: days)
            guard let self, LineFinder(query).words == finder.words, days == self.days else {
                return
            }
            near = found
            showFound()
        }
    }

    private func showFound() {
        let found = (near + far).sorted { $0.at > $1.at }
        if found != hits { hits = found }
    }
}

nonisolated extension LineCall.Turn {
    init(_ row: HistoryRow) {
        self.init(id: 0, person: 0, start: 0, end: row.duration.seconds, text: row.finalText)
    }
}
