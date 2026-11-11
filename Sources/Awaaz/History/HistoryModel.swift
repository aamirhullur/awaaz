import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

/// The takes the History window shows, read from the store newest first and refreshed after
/// every stored take, plus the one selection and the shown day that the header, its filter and
/// the list all share.
@Observable
final class HistoryModel {
    /// How many takes the window reads at a time: the newest to begin with, and as many older
    /// ones again each time the list reaches its end.
    static let limit = 200

    private(set) var rows: [HistoryRow] = [] {
        didSet { derive() }
    }
    /// Rows after the chip and the search, newest first. Kept, with `sections` and the quiet
    /// between takes, and worked out again only when the takes, the chip, the search or the
    /// shown day change: the list reads them on every update, and an update that changed none
    /// of them leaves the list alone.
    private(set) var filteredRows: [HistoryRow] = []
    /// The list's day sections, newest first, with an empty section for the shown day when it
    /// has no takes so the list can say so.
    private(set) var sections: [HistorySection] = []
    /// Each section's lines by its day: its takes with the quiet between them.
    private var entries: [Date: [HistoryEntry]] = [:]
    /// Whether the store holds takes older than the listed ones, for the list to read at its end.
    private(set) var hasOlder = false
    /// How far back the list has been taken, by its end or by the header's day; nil while it
    /// holds the newest takes only. Every reload reads back to here, and always to the start
    /// of today, so the Today page has the whole day however long it is.
    @ObservationIgnored private var depth: Date?
    /// While a search is on, the takes older than `rows` that match it, newest first, read
    /// from the store so the search covers every take and not only the listed ones.
    private(set) var found: [HistoryRow] = []
    /// Whether the store holds more matches older than `found`, for the list to read at its
    /// end.
    private(set) var foundHasOlder = false
    /// How many older matches a search reads; a page, and a page more each time the list
    /// reaches its end.
    @ObservationIgnored private var foundLimit = HistoryModel.limit
    /// What every take that started today adds up to, the ones older than the list included;
    /// nil without a store. Read again with the list, so after a new day starts it covers the
    /// day before until the next reload.
    private(set) var todayStats: TakeStats?
    /// What every take of this calendar week adds up to, for the Today page's This week list;
    /// read and dated like `todayStats`.
    private(set) var weekStats: TakeStats?
    /// What the fixes to the listed takes did, by take, oldest first, for the lines under a
    /// take's text; read only where learning from fixes is built.
    private(set) var outcomes: [HistoryRow.ID: [FixOutcome]] = [:]
    /// The last store failure, shown in the window.
    private(set) var error: String?
    /// The history store once it is open.
    var store: TakeStore? {
        didSet { reload() }
    }
    /// The day the header shows, as its local midnight.
    private(set) var shownDay = AppClock.calendar.startOfDay(for: AppClock.now) {
        didSet { derive() }
    }
    /// Which way the shown day last moved, the side the new day arrives from.
    private(set) var dayDirection = HistoryDayDirection.next
    /// The chip in force.
    var filter = HistoryFilter.all {
        didSet { derive() }
    }
    /// The search field's text.
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            foundLimit = Self.limit
            find()
            derive()
            leaveADayOnlyTheSearchReached()
        }
    }
    /// The selected takes: one is the open take, several are a selection to act on.
    var selection: Set<HistoryRow.ID> = [] {
        didSet { selectionChanged(from: oldValue) }
    }
    /// Where the list should scroll next; the list clears it once it has.
    var scrollRequest: HistoryScrollRequest?
    /// The take whose text should take the keyboard focus next, so a selection and Return fix a
    /// word; the text view clears it once it has.
    var textFocusRequest: HistoryRow.ID?
    /// Paste again's caption under the take it ran on, for `Brand.Timing.pasteAgainNoteHold`.
    private(set) var pasteAgainNote: PasteAgainNote?
    /// The take Paste again is running on, so its buttons wait for it.
    private(set) var pastingAgain: HistoryRow.ID?
    /// Puts a take that did not land into the field focused now: the coordinator's
    /// `pasteAgain(take:)`, set when it is made.
    @ObservationIgnored var pasteAgainAction: ((HistoryRow.ID) async -> PasteAgainOutcome)?
    @ObservationIgnored private var noteReset: Task<Void, Never>?
    /// The writing profiles a take's app resolves to, the ones the Apps page edits.
    private let profiles: ProfilesModel

    private let calendar = AppClock.calendar

    init(profiles: ProfilesModel) {
        self.profiles = profiles
    }

    /// Reads the newest takes again, and what fixes to them did; the coordinator calls this
    /// after each stored take and each fix weighed.
    func reload() {
        guard let store else {
            found = []
            foundHasOlder = false
            hasOlder = false
            rows = []
            outcomes = [:]
            todayStats = nil
            weekStats = nil
            return
        }
        do {
            let today = calendar.startOfDay(for: AppClock.now)
            let deep = try store.takes(since: min(depth ?? today, today))
            let records = deep.count >= Self.limit ? deep : try store.takes(limit: Self.limit)
            hasOlder =
                try records.last.map {
                    try !store.takes(limit: 1, before: $0.startedAt).isEmpty
                } ?? false
            try readFound(from: store, before: records.last?.startedAt)
            rows = records.map(HistoryRow.init)
            try readStats(from: store)
            outcomes = Dictionary(
                grouping: try store.fixOutcomes(takes: (rows + found).map(\.id)), by: \.takeID)
            error = nil
            selection = selection.filter { row(for: $0) != nil }
        } catch {
            fail("History could not be read", error)
        }
    }

    /// Reads the next `limit` older takes onto the end of the list, or during a search the next
    /// `limit` older matches; the list calls this when its last take scrolls in.
    func loadOlder() {
        if isSearching {
            guard foundHasOlder else { return }
            foundLimit += Self.limit
            find()
            derive()
            return
        }
        guard hasOlder, let store, let oldest = rows.last else { return }
        do {
            guard let last = try store.takes(limit: Self.limit, before: oldest.startedAt).last
            else { return }
            depth = last.startedAt
            reload()
        } catch {
            fail("History could not be read", error)
        }
    }

    /// The writing profile `row`'s app resolves to, as the Apps page has the profiles now.
    func profile(for row: HistoryRow) -> AppProfile {
        row.profile(in: profiles.resolver)
    }

    // MARK: The shown day

    /// Whether there is any take at all; the first-launch empty state covers the window if not.
    var hasTakes: Bool {
        !rows.isEmpty
    }

    /// The shown day's takes, oldest first, for the header.
    var shownRows: [HistoryRow] {
        rows.filter { calendar.isDate($0.startedAt, inSameDayAs: shownDay) }.reversed()
    }

    /// The header's numbers for the shown day.
    var stats: HistoryDayStats {
        HistoryDayStats(shownRows)
    }

    /// All, then one chip per app used on the shown day, busiest first, then Did not land when
    /// any of the day's takes did not land. A chip in force stays at 0 when its takes go.
    var chips: [HistoryChip] {
        let day = shownRows
        var counts: [String: Int] = [:]
        for row in day {
            counts[row.appLabel, default: 0] += 1
        }
        var chips = counts.sorted { lhs, rhs in
            lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
        }.map { HistoryChip(filter: .app($0.key), count: $0.value) }
        if case .app(let label) = filter, counts[label] == nil {
            chips.append(HistoryChip(filter: filter, count: 0))
        }
        let missed = day.count(where: \.didNotLand)
        if missed > 0 || filter == .missed {
            chips.append(HistoryChip(filter: .missed, count: missed))
        }
        return [HistoryChip(filter: .all, count: day.count)] + chips
    }

    /// How many of today's takes did not land, for the sidebar's badge beside Takes: from
    /// `todayStats`, so takes older than the list count too, or over the listed takes when the
    /// stats are from an earlier day.
    var missedTodayCount: Int {
        let now = AppClock.now
        if let todayStats, todayStats.covers(now) { return todayStats.notLanded }
        return MissedTake.count(in: rows, on: now, calendar: calendar)
    }

    /// `Today, Tuesday 23 September` and the like.
    var shownDayTitle: String {
        let date = shownDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
        if isToday(shownDay) { return "Today, \(date)" }
        if isYesterday(shownDay) { return "Yesterday, \(date)" }
        return date
    }

    /// Whether the shown day can move forward; never past today.
    var canShowNextDay: Bool {
        shownDay < calendar.startOfDay(for: AppClock.now)
    }

    /// Moves the shown day by `days`, never past today, and scrolls the list to that day.
    func showDay(offsetBy days: Int) {
        guard let day = calendar.date(byAdding: .day, value: days, to: shownDay) else { return }
        show(day: min(day, calendar.startOfDay(for: AppClock.now)), scroll: true)
    }

    /// Moves the shown day to `day`; `scroll` asks the list to follow, which scrolling the list
    /// itself does not.
    func show(day: Date, scroll: Bool) {
        let midnight = calendar.startOfDay(for: day)
        guard midnight != shownDay || scroll else { return }
        if let direction = HistoryDayDirection(from: shownDay, to: midnight) {
            dayDirection = direction
        }
        // A day the header asked for that is older than the list: the list is read back to it.
        if scroll, hasOlder, let oldest = rows.last, midnight < oldest.startedAt {
            depth = midnight
            reload()
        }
        shownDay = midnight
        if filter != .all, !shownRows.contains(where: filter.admits) {
            filter = .all
        }
        if scroll {
            scrollRequest = .day(midnight)
        }
    }

    /// The nearest day before or after the shown one that has takes, for the empty day's arrow.
    var nearestDayWithTakes: Date? {
        let days = Set(rows.map { calendar.startOfDay(for: $0.startedAt) })
        return days.min {
            abs($0.timeIntervalSince(shownDay)) < abs($1.timeIntervalSince(shownDay))
        }
    }

    // MARK: The list

    /// Whether a search is narrowing the list.
    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// A section's lines: its takes, newest first, with a quiet rule between two an hour or
    /// more apart while `showsQuiet`.
    func entries(of section: HistorySection) -> [HistoryEntry] {
        entries[section.day] ?? []
    }

    /// The one selected take, when exactly one is selected.
    var selected: HistoryRow? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return row(for: id)
    }

    /// Selects `id`, which opens it; `scroll` also brings its row into view.
    func select(_ id: HistoryRow.ID, scroll: Bool) {
        selection = [id]
        if scroll {
            scrollRequest = .take(id)
        }
    }

    /// Shows the take with its text taking the keyboard focus, every filter off, so a selection
    /// and Return fix a word in it: the menu's Fix a Word.
    func focusText(of id: HistoryRow.ID) {
        query = ""
        filter = .all
        select(id, scroll: true)
        textFocusRequest = id
    }

    /// Shows the newest take's day with the list scrolled to its header and no take open; the
    /// window opens this way.
    func showNewest() {
        guard selection.isEmpty, let newest = rows.first else { return }
        show(day: newest.startedAt, scroll: true)
    }

    /// Whether a fix to `row` taught a word, for `learned a word` on its line.
    func taughtAWord(_ row: HistoryRow) -> Bool {
        outcomes[row.id]?.contains { $0.kind == .learned || $0.kind == .addedWord } ?? false
    }

    /// The selected takes, oldest first, the order they were said in.
    var selectedRows: [HistoryRow] {
        (rows + found).filter { selection.contains($0.id) }.reversed()
    }

    /// Whether the journal draws the quiet between takes: only with every take of the day
    /// listed, since a filter or a search leaves takes that were not neighbours.
    var showsQuiet: Bool {
        filter == .all && !isSearching
    }

    // MARK: Actions

    /// Removes takes, text and audio, and hands them back so Undo can restore them.
    func delete(ids: Set<HistoryRow.ID>) -> [RemovedTake] {
        guard let store else { return [] }
        var removed: [RemovedTake] = []
        do {
            // One read each for every take's fix outcomes and pending fixes, not one per take.
            let outcomes = Dictionary(
                grouping: try store.fixOutcomes(takes: Array(ids)), by: \.takeID)
            let pending = Dictionary(
                grouping: try store.pendingFixes(takes: Array(ids)), by: \.takeID)
            for id in ids {
                guard let record = try store.take(id: id) else { continue }
                let audio = record.audioPath == nil ? nil : try store.audio(for: id)
                try store.delete(id: id)
                removed.append(
                    RemovedTake(
                        record: record, audio: audio, outcomes: outcomes[id] ?? [],
                        pendingFixes: pending[id] ?? []))
            }
            error = nil
        } catch {
            fail("A take could not be deleted", error)
        }
        selection.subtract(ids)
        reload()
        return removed
    }

    /// Puts deleted takes back, audio and what their fixes did included, sealed straight from
    /// memory, and selects them, so the detail shows a restored take again.
    func restore(_ removed: [RemovedTake]) {
        guard let store else { return }
        do {
            // Learning a rule spends the pending fixes of its heard words made before it, so a
            // fix older than its heard words' learned rule stays gone: back, it would teach the
            // rule again. A fix made after the rule, as one spelling it otherwise, comes back.
            let learnedAt =
                removed.contains { !$0.pendingFixes.isEmpty }
                ? Dictionary(
                    try store.replacementRecords().filter { $0.origin == .learned }.map {
                        (Replacement.key($0.replacement.spoken), $0.createdAt ?? .distantPast)
                    },
                    uniquingKeysWith: max) : [:]
            func spent(_ fix: PendingFix) -> Bool {
                learnedAt[fix.heard].map { fix.at < $0 } ?? false
            }
            for take in removed {
                var record = take.record
                record.audioPath = nil
                try store.save(record, audioData: take.audio)
                // The line under the take, and its Undo or Add it back, come back with it.
                for outcome in take.outcomes {
                    try store.recordFixOutcome(outcome)
                }
                for fix in take.pendingFixes where !spent(fix) {
                    try store.recordPendingFix(fix)
                }
            }
            error = nil
        } catch {
            fail("A take could not be restored", error)
        }
        reload()
        selection = Set(removed.map(\.record.id))
    }

    /// Removes every take in the store, text and audio, the ones older than the list included,
    /// and the pending fixes made to them.
    func deleteAll() {
        guard let store else { return }
        do {
            var batch = try store.takes(limit: Self.limit)
            while !batch.isEmpty {
                for take in batch {
                    try store.delete(id: take.id)
                }
                batch = try store.takes(limit: Self.limit)
            }
            // A fix that was not yet enough to learn from holds words of a take too.
            try store.clearPendingFixes()
            depth = nil
            hasOlder = false
            found = []
            foundHasOlder = false
            rows = []
            outcomes = [:]
            selection = []
            try readStats(from: store)
            error = nil
        } catch {
            fail("Not every take could be deleted", error)
            reload()
        }
    }

    /// The decrypted m4a of one take.
    func audio(for id: HistoryRow.ID) throws -> Data {
        guard let store else { throw TakeStoreError.noAudio(id) }
        return try store.audio(for: id)
    }

    /// Writes the takes as plain JSON and m4a into `folder`, with `includingDictionary` the
    /// dictionary and the fixes it learned from too.
    func export(ids: [HistoryRow.ID], to folder: URL, includingDictionary: Bool = false) {
        guard let store else { return }
        do {
            let target = try Exporter(store: store).export(
                ids: ids, to: folder, includingDictionary: includingDictionary)
            error = nil
            Logger.app.info("exported \(ids.count) takes to \(target.path)")
        } catch {
            fail("The export failed", error)
        }
    }

    /// Stores a take's corrected final text, the raw transcript untouched, and reads the list
    /// again.
    func setFinalText(id: HistoryRow.ID, text: String) {
        guard let store else { return }
        do {
            try store.update(id: id, finalText: text)
            error = nil
            // Reading the list again clears the error, so only a saved fix reads it.
            reload()
        } catch {
            fail("The fix could not be saved", error)
        }
    }

    /// Runs Paste again on a take that did not land, one at a time, then reads the list again
    /// so a landed take loses its marker, and notes the outcome's caption under the take.
    func pasteAgain(_ id: HistoryRow.ID) async {
        guard pastingAgain == nil, let pasteAgainAction else { return }
        pastingAgain = id
        let outcome = await pasteAgainAction(id)
        pastingAgain = nil
        reload()
        noteReset?.cancel()
        guard let caption = outcome.caption else {
            pasteAgainNote = nil
            return
        }
        pasteAgainNote = PasteAgainNote(take: id, caption: caption)
        noteReset = Task { [weak self] in
            try? await Task.sleep(for: Brand.Timing.pasteAgainNoteHold)
            guard !Task.isCancelled else { return }
            self?.pasteAgainNote = nil
        }
    }

    /// Writes every take in the store, the ones older than the list included, as plain JSON
    /// and m4a into `folder`, with the dictionary and the fixes it learned from.
    func exportAll(to folder: URL) {
        guard let store else { return }
        do {
            export(
                ids: try store.takes(limit: Int.max).map(\.id), to: folder,
                includingDictionary: true)
        } catch {
            fail("The export failed", error)
        }
    }

    // MARK: Private

    /// Works out `filteredRows`, `sections` and their lines from the takes, the chip, the
    /// search and the shown day, and stores only what came out different.
    private func derive() {
        let query = query.trimmingCharacters(in: .whitespaces)
        let filtered =
            rows.filter { filter.admits($0) && Self.matches($0, query) }
            + found.filter(filter.admits)
        if filtered != filteredRows {
            filteredRows = filtered
        }
        var days: [(day: Date, rows: [HistoryRow])] = []
        for row in filtered {
            let day = calendar.startOfDay(for: row.startedAt)
            if days.last?.day == day {
                days[days.count - 1].rows.append(row)
            } else {
                days.append((day, [row]))
            }
        }
        if query.isEmpty, !days.contains(where: { $0.day == shownDay }) {
            let index = days.firstIndex { $0.day < shownDay } ?? days.endIndex
            days.insert((shownDay, []), at: index)
        }
        let sections = days.map {
            HistorySection(day: $0.day, title: title(for: $0.day), rows: $0.rows)
        }
        let showsQuiet = filter == .all && query.isEmpty
        let entries = Dictionary(
            uniqueKeysWithValues: sections.map {
                ($0.day, $0.entries(showingQuiet: showsQuiet, calendar: calendar))
            })
        if sections != self.sections {
            self.sections = sections
        }
        if entries != self.entries {
            self.entries = entries
        }
    }

    /// Reads `found` for the search in force and reports a store failure; the search field
    /// and the list's end call this, a reload reads it with the list.
    private func find() {
        guard let store else { return }
        do {
            try readFound(from: store, before: hasOlder ? rows.last?.startedAt : nil)
            outcomes.merge(
                Dictionary(
                    grouping: try store.fixOutcomes(takes: found.map(\.id)), by: \.takeID)
            ) { _, new in new }
        } catch {
            fail("History could not be read", error)
        }
    }

    /// Reads the matches older than `oldest`, the list's last take; none without a search, or
    /// when the list already holds every take.
    private func readFound(from store: TakeStore, before oldest: Date?) throws {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, hasOlder, let oldest else {
            found = []
            foundHasOlder = false
            return
        }
        let matches = try store.takes(matching: query, limit: foundLimit + 1, before: oldest)
        foundHasOlder = matches.count > foundLimit
        found = matches.prefix(foundLimit).map(HistoryRow.init)
    }

    /// A search can open a take older than the list, which moves the shown day there. Once
    /// the search ends the list no longer reaches that day, so the newest day is shown again.
    private func leaveADayOnlyTheSearchReached() {
        guard !isSearching, hasOlder, let newest = rows.first, let oldest = rows.last,
            shownDay < calendar.startOfDay(for: oldest.startedAt)
        else { return }
        show(day: newest.startedAt, scroll: true)
    }

    private func row(for id: HistoryRow.ID) -> HistoryRow? {
        rows.first { $0.id == id } ?? found.first { $0.id == id }
    }

    /// Reads `todayStats` and `weekStats` for the day and the calendar week holding now.
    private func readStats(from store: TakeStore) throws {
        let now = AppClock.now
        todayStats = try calendar.dateInterval(of: .day, for: now).map {
            try store.stats(from: $0.start, to: $0.end, calendar: calendar)
        }
        weekStats = try calendar.dateInterval(of: .weekOfYear, for: now).map {
            try store.stats(from: $0.start, to: $0.end, calendar: calendar)
        }
    }

    /// A single selected take moves the shown day to its day, so the header names it.
    private func selectionChanged(from previous: Set<HistoryRow.ID>) {
        guard selection != previous, let selected else { return }
        show(day: selected.startedAt, scroll: false)
    }

    private static func matches(_ row: HistoryRow, _ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return row.finalText.localizedCaseInsensitiveContains(query)
            || row.rawText.localizedCaseInsensitiveContains(query)
            || row.appLabel.localizedCaseInsensitiveContains(query)
    }

    private func fail(_ what: String, _ error: any Error) {
        self.error = "\(what): \(error)"
        Logger.app.error("\(what, privacy: .public): \(error)")
    }

    /// Today, Yesterday, then the weekday and date.
    private func title(for day: Date) -> String {
        if isToday(day) { return "Today" }
        if isYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private func isToday(_ day: Date) -> Bool {
        calendar.isDate(day, inSameDayAs: AppClock.now)
    }

    private func isYesterday(_ day: Date) -> Bool {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: AppClock.now) else {
            return false
        }
        return calendar.isDate(day, inSameDayAs: yesterday)
    }
}
