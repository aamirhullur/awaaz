import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

// ADR 0011 D140
@Observable
final class HistoryModel {
    static let limit = 200

    private(set) var rows: [HistoryRow] = [] {
        didSet {
            everyMatch = nil
            derive()
        }
    }
    // ADR 0011 D141
    private(set) var filteredRows: [HistoryRow] = []
    // ADR 0011 D142
    private(set) var sections: [HistorySection] = []
    private var entries: [Date: [HistoryEntry]] = [:]
    private(set) var hasOlder = false
    // ADR 0011 D143
    @ObservationIgnored private var depth: Date?
    // ADR 0011 D143
    @ObservationIgnored private var wholeReadDay: Date?
    // ADR 0011 D143
    @ObservationIgnored private var derivesFrom = Date.distantPast
    // ADR 0011 D144
    private var listedQuery = ""
    private(set) var found: [HistoryRow] = []
    private(set) var foundHasOlder = false
    @ObservationIgnored private var everyMatch: (query: String, found: [HistoryRow])?
    @ObservationIgnored private var foundLimit = HistoryModel.limit
    @ObservationIgnored private var endReached: HistoryRow.ID?
    @ObservationIgnored private(set) var search: Task<Void, Never>?
    @ObservationIgnored private var slowSearch: Task<Void, Never>?
    private(set) var searchIsSlow = false
    private(set) var todayStats: TakeStats?
    private(set) var weekStats: TakeStats?
    private(set) var outcomes: [HistoryRow.ID: [FixOutcome]] = [:]
    private(set) var error: String?
    private(set) var isExportingAll = false
    // ADR 0007 D108
    private(set) var isDeletingAll = false
    @ObservationIgnored private(set) var audioRemoval: Task<Void, Never>?
    private(set) var hasStoredHistory = false
    var store: TakeStore? {
        didSet { reload() }
    }
    private(set) var today = AppClock.calendar.startOfDay(for: AppClock.now)
    private(set) var shownDay = AppClock.calendar.startOfDay(for: AppClock.now) {
        didSet { derive() }
    }
    private(set) var dayDirection = HistoryDayDirection.next
    var filter = HistoryFilter.all {
        didSet { derive() }
    }
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            foundLimit = Self.limit
            foundHasOlder = false
            endReached = nil
            find()
            leaveADayOnlyTheSearchReached()
        }
    }
    var selection: Set<HistoryRow.ID> = [] {
        didSet { selectionChanged(from: oldValue) }
    }
    var scrollRequest: HistoryScrollRequest?
    var textFocusRequest: HistoryRow.ID?
    private(set) var pasteAgainNote: PasteAgainNote?
    private(set) var pastingAgain: HistoryRow.ID?
    @ObservationIgnored var pasteAgainAction: ((HistoryRow.ID) async -> PasteAgainOutcome)?
    @ObservationIgnored private(set) var pasteAgainTask: Task<Void, Never>?
    @ObservationIgnored private var noteReset: Task<Void, Never>?
    private let center: NotificationCenter
    @ObservationIgnored private var dayObserver: (any NSObjectProtocol)?

    private let calendar = AppClock.calendar

    init(center: NotificationCenter = .default) {
        self.center = center
        dayObserver = center.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayChanged() }
        }
    }

    isolated deinit {
        if let dayObserver { center.removeObserver(dayObserver) }
    }

    func reload(restoring restored: [HistoryRow.ID] = []) {
        guard let store else {
            forgetRows()
            todayStats = nil
            weekStats = nil
            return
        }
        wholeReadDay = nil
        attempt("History could not be read") {
            hasStoredHistory = try store.hasHistory()
            today = calendar.startOfDay(for: AppClock.now)
            let deep = try store.takes(since: min(depth ?? today, today))
            let records = deep.count >= Self.limit ? deep : try store.takes(limit: Self.limit)
            hasOlder =
                try records.last.map {
                    try !store.takes(limit: 1, before: $0.startedAt).isEmpty
                } ?? false
            found = try stillFound(
                in: store, before: records.last?.startedAt, restored: restored)
            rows = records.map(HistoryRow.init)
            find()
            try readStats(from: store)
            outcomes = Self.byTake(try store.fixOutcomes(takes: (rows + found).map(\.id)))
            error = nil
            selection = selection.filter { row(for: $0) != nil }
            wholeReadDay = today
        }
    }

    private func forgetRows() {
        hasStoredHistory = false
        hasOlder = false
        find()
        rows = []
        outcomes = [:]
    }

    // ADR 0011 D143
    func reloadAfterTake(_ id: HistoryRow.ID) {
        if (try? readNewest(with: id)) != true { reload() }
    }

    private func readNewest(with id: HistoryRow.ID) throws -> Bool {
        guard let store, !isSearching, rows.count > Self.limit,
            wholeReadDay == calendar.startOfDay(for: AppClock.now),
            let newest = rows.first?.startedAt, let oldest = rows.last?.startedAt
        else { return false }
        let records = try store.takes(since: newest)
        let known = rows.prefix { $0.startedAt >= newest }.count
        guard records.contains(where: { $0.id == id }),
            try store.countTakes(since: oldest) == rows.count - known + records.count
        else { return false }
        let fixes = Self.byTake(try store.fixOutcomes(takes: records.map(\.id)))
        hasOlder = try !store.takes(limit: 1, before: oldest).isEmpty
        try readStats(from: store)
        derivesFrom = calendar.startOfDay(for: newest)
        rows.replaceSubrange(..<known, with: records.map(HistoryRow.init))
        derivesFrom = .distantPast
        for record in records { outcomes[record.id] = fixes[record.id] }
        hasStoredHistory = true
        error = nil
        selection = selection.filter { row(for: $0) != nil }
        return true
    }

    private func dayChanged() {
        today = calendar.startOfDay(for: AppClock.now)
        derive()
        guard let store else { return }
        attempt("History could not be read") { try readStats(from: store) }
    }

    func loadOlder() {
        if !searched.isEmpty {
            guard foundHasOlder else {
                endReached = filteredRows.last?.id
                return
            }
            foundLimit += Self.limit
            foundHasOlder = false
            find()
            return
        }
        guard hasOlder, let store, let oldest = rows.last else { return }
        attempt("History could not be read") {
            guard let last = try store.takes(limit: Self.limit, before: oldest.startedAt).last
            else { return }
            depth = last.startedAt
            reload()
        }
    }

    var hasTakes: Bool {
        !rows.isEmpty
    }

    var shownRows: [HistoryRow] {
        rows.filter { calendar.isDate($0.startedAt, inSameDayAs: shownDay) }.reversed()
    }

    var dayMeta: String {
        let day = shownRows
        let words = day.reduce(0) { $0 + $1.wordCount }
        let speaking: Duration = day.reduce(.zero) { $0 + $1.duration }
        let seconds = Int(speaking.seconds.rounded())
        let minutes = seconds >= 60 ? ["\(seconds / 60) min"] : []
        let rest = seconds % 60 > 0 || minutes.isEmpty ? ["\(seconds % 60) s"] : []
        let length = (minutes + rest).joined(separator: " ")
        return
            "\(Self.counted(day.count, "take")), \(Self.counted(words, "word")), \(length) of speaking"
    }

    private static func counted(_ count: Int, _ noun: String) -> String {
        count == 1 ? "1 \(noun)" : "\(count.formatted()) \(noun)s"
    }

    // ADR 0011 D145
    var chips: [HistoryChip] {
        let day = shownRows
        let counts = Dictionary(grouping: day, by: \.appLabel).mapValues(\.count)
        var chips = [HistoryChip(filter: .all, count: day.count)]
        chips += counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { HistoryChip(filter: .app($0.key), count: $0.value) }
        if case .app(let label) = filter, counts[label] == nil {
            chips.append(HistoryChip(filter: filter, count: 0))
        }
        let missed = day.count(where: \.didNotLand)
        if missed > 0 || filter == .missed {
            chips.append(HistoryChip(filter: .missed, count: missed))
        }
        return chips
    }

    // ADR 0011 D146
    var missedTodayCount: Int {
        todayStats?.notLanded ?? 0
    }

    var shownDayTitle: String {
        let date = shownDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let title = title(for: shownDay)
        return title == date ? date : "\(title), \(date)"
    }

    var canShowNextDay: Bool {
        shownDay < today
    }

    func showDay(offsetBy days: Int) {
        guard let day = calendar.date(byAdding: .day, value: days, to: shownDay) else { return }
        show(day: min(day, calendar.startOfDay(for: AppClock.now)), scroll: true)
    }

    // ADR 0011 D147
    func show(day: Date, scroll: Bool) {
        let midnight = calendar.startOfDay(for: day)
        guard midnight != shownDay || scroll else { return }
        if let direction = HistoryDayDirection(from: shownDay, to: midnight) {
            dayDirection = direction
        }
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

    var nearestDayWithTakes: Date? {
        rows.map { calendar.startOfDay(for: $0.startedAt) }.min {
            abs($0.timeIntervalSince(shownDay)) < abs($1.timeIntervalSince(shownDay))
        }
    }

    var isSearching: Bool {
        !listedQuery.isEmpty
    }

    private var searched: String {
        query.trimmingCharacters(in: .whitespaces)
    }

    func entries(of section: HistorySection) -> [HistoryEntry] {
        entries[section.day] ?? []
    }

    var selected: HistoryRow? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return row(for: id)
    }

    func select(_ id: HistoryRow.ID, scroll: Bool) {
        selection = [id]
        if scroll {
            scrollRequest = .take(id)
        }
    }

    func open(_ id: HistoryRow.ID) {
        query = ""
        filter = .all
        select(id, scroll: true)
    }

    func focusText(of id: HistoryRow.ID) {
        open(id)
        textFocusRequest = id
    }

    func showNewest() {
        guard selection.isEmpty, let newest = rows.first else { return }
        show(day: newest.startedAt, scroll: true)
    }

    func taughtAWord(_ row: HistoryRow) -> Bool {
        outcomes[row.id]?.contains { $0.kind == .learned || $0.kind == .addedWord } ?? false
    }

    var selectedRows: [HistoryRow] {
        (rows + found).filter { selection.contains($0.id) }.reversed()
    }

    // ADR 0011 D148
    var showsQuiet: Bool {
        filter == .all && !isSearching
    }

    func delete(ids: Set<HistoryRow.ID>) -> [RemovedTake] {
        guard let store else { return [] }
        var removed: [RemovedTake] = []
        var failure: (any Error)?
        do {
            // ADR 0011 D149
            let outcomes = Self.byTake(try store.fixOutcomes(takes: Array(ids)))
            let pending = Dictionary(
                grouping: try store.pendingFixes(takes: Array(ids)), by: \.takeID)
            // ADR 0007 D125
            let places = Dictionary(
                zip((rows + found).map(\.id), 0...), uniquingKeysWith: { first, _ in first })
            var undoable: [RemovedTake] = []
            let oldestFirst = ids.sorted { places[$0] ?? 0 > places[$1] ?? 0 }
            for record in try store.storedTakes(among: oldestFirst) {
                do {
                    undoable.append(
                        RemovedTake(
                            record: record, audio: try store.audio(of: record),
                            outcomes: outcomes[record.id] ?? [],
                            pendingFixes: pending[record.id] ?? []))
                } catch {
                    failure = failure ?? error
                }
            }
            let left = try store.delete(ids: undoable.map(\.record.id))
            failure = failure ?? left
            removed = undoable
        } catch {
            failure = error
        }
        selection.subtract(ids)
        reload()
        if let failure { fail("A take could not be deleted", failure) }
        return removed
    }

    func restore(_ removed: [RemovedTake]) {
        guard let store else { return }
        var failure: (any Error)?
        do {
            // ADR 0009 D44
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
            func restore(_ takes: [RemovedTake]) throws {
                try store.restore(
                    takes.map { take in
                        var record = take.record
                        record.audioPath = nil
                        return (record, take.audio)
                    }, outcomes: takes.flatMap(\.outcomes),
                    pendingFixes: takes.flatMap(\.pendingFixes).filter { !spent($0) })
            }
            do {
                try restore(removed)
            } catch {
                // ADR 0007 D125
                for take in removed { try restore([take]) }
            }
        } catch {
            failure = error
        }
        reload(restoring: removed.map(\.record.id))
        if let failure { fail("A take could not be restored", failure) }
        selection = Set(removed.map(\.record.id))
    }

    func deleteAll() {
        guard let store, !isExportingAll, !isDeletingAll else { return }
        // ADR 0007 D108
        do {
            try store.deleteHistory()
            depth = nil
            forgetRows()
            selection = []
            try readStats(from: store)
            error = nil
        } catch {
            reload()
            fail("Not all history could be deleted", error)
        }
        removeAudio(from: store)
    }

    // ADR 0007 D108
    private func removeAudio(from store: TakeStore) {
        isDeletingAll = true
        audioRemoval = Task {
            do {
                try await store.onQueue { store in try store.removeDeletedAudio() }
                hasStoredHistory = try store.hasHistory()
            } catch {
                reload()
                fail("Not all history could be deleted", error)
            }
            isDeletingAll = false
            audioRemoval = nil
        }
    }

    // ADR 0007 D15
    func audio(for id: HistoryRow.ID) throws -> Data {
        guard let store else { throw TakeStoreError.noAudio(id) }
        return try store.audio(for: id)
    }

    func export(ids: [HistoryRow.ID], to folder: URL) {
        guard let store else { return }
        attempt("The export failed") {
            let target = try Exporter(store: store).export(ids: ids, to: folder)
            error = nil
            Logger.app.info("exported \(ids.count) takes to \(target.path)")
        }
    }

    func setFinalText(id: HistoryRow.ID, text: String) {
        guard let store else { return }
        attempt("The fix could not be saved") {
            try store.update(id: id, finalText: text)
            error = nil
            // ADR 0011 D150
            reload()
        }
    }

    func startPasteAgain(_ id: HistoryRow.ID) {
        guard pasteAgainTask == nil else { return }
        pasteAgainTask = Task {
            await pasteAgain(id)
            pasteAgainTask = nil
        }
    }

    func pasteAgain(_ id: HistoryRow.ID) async {
        guard pastingAgain == nil, let pasteAgainAction else { return }
        pastingAgain = id
        let outcome = await pasteAgainAction(id)
        pastingAgain = nil
        reload()
        noteReset?.cancel()
        pasteAgainNote = outcome.caption.map { PasteAgainNote(take: id, caption: $0) }
        guard pasteAgainNote != nil else { return }
        noteReset = Task { [weak self] in
            try? await Task.sleep(for: Brand.Timing.pasteAgainNoteHold)
            guard !Task.isCancelled else { return }
            self?.pasteAgainNote = nil
        }
    }

    // ADR 0007 D108
    func exportAll(
        to folder: URL,
        using export: @escaping @Sendable (TakeStore, URL) throws -> URL = {
            try Exporter(store: $0).exportAll(to: $1)
        }
    ) async {
        guard let store, !isExportingAll, !isDeletingAll else { return }
        isExportingAll = true
        defer { isExportingAll = false }
        do {
            // ADR 0012 D75
            let target = try await store.onQueue { store in try export(store, folder) }
            error = nil
            Logger.app.info("exported all history to \(target.path)")
        } catch {
            fail("The export failed", error)
        }
    }

    private func derive() {
        let query = listedQuery
        let filtered =
            rows.prefix { $0.startedAt >= derivesFrom }
            .filter { filter.admits($0) && Self.matches($0, query) }
            + found.filter(filter.admits)
        let listed = filtered + filteredRows.drop { $0.startedAt >= derivesFrom }
        if listed != filteredRows {
            filteredRows = listed
        }
        var days = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.startedAt) }
        if query.isEmpty, shownDay >= derivesFrom {
            days[shownDay, default: []] += []
        }
        let derived = days.sorted { $0.key > $1.key }.map { day, rows in
            HistorySection(day: day, title: title(for: day), rows: rows)
        }
        let sections = derived + self.sections.drop { $0.day >= derivesFrom }
        let showsQuiet = filter == .all && query.isEmpty
        var entries = self.entries.filter { $0.key < derivesFrom }
        for section in derived {
            entries[section.day] = section.entries(showingQuiet: showsQuiet, calendar: calendar)
        }
        if sections != self.sections {
            self.sections = sections
        }
        if entries != self.entries {
            self.entries = entries
        }
    }

    // ADR 0011 D144
    private func find() {
        search?.cancel()
        search = nil
        slowSearch?.cancel()
        searchIsSlow = false
        let query = searched
        guard !query.isEmpty, hasOlder, let store, let oldest = rows.last?.startedAt else {
            list([], for: query)
            return
        }
        // ADR 0011 D144
        if let everyMatch, TakeStore.holds(query, everyMatch.query) {
            list(everyMatch.found.filter { Self.holds($0, query) }, for: query)
            return
        }
        let limit = foundLimit
        search = Task {
            do {
                let matches = try await store.takes(
                    matching: query, limit: limit + 1, before: oldest)
                let ids = matches.prefix(limit).map(\.id)
                let read = try await store.onQueue { store in try store.fixOutcomes(takes: ids) }
                guard !Task.isCancelled else { return }
                outcomes.merge(Self.byTake(read)) { _, new in new }
                list(
                    matches.prefix(limit).map(HistoryRow.init), for: query,
                    hasOlder: matches.count > limit)
                if !foundHasOlder { everyMatch = (query, found) }
                // ADR 0011 D144
                let waits = endReached != nil && endReached == filteredRows.last?.id
                endReached = nil
                if waits, foundHasOlder {
                    loadOlder()
                    return
                }
            } catch {
                guard !Task.isCancelled else { return }
                narrow(to: query)
                fail("History could not be read", error)
            }
            slowSearch?.cancel()
            searchIsSlow = false
        }
        slowSearch = Task {
            try? await Task.sleep(for: Brand.Timing.searchIsSlow)
            guard !Task.isCancelled else { return }
            narrow(to: query)
            searchIsSlow = true
        }
    }

    private func narrow(to query: String) {
        list(found.filter { Self.holds($0, query) }, for: query)
    }

    // ADR 0011 D144
    private func list(_ matches: [HistoryRow], for query: String, hasOlder: Bool = false) {
        foundHasOlder = hasOlder
        guard query != listedQuery || matches != found else { return }
        listedQuery = query
        found = matches
        derive()
    }

    // ADR 0011 D144
    private func stillFound(
        in store: TakeStore, before oldest: Date?, restored: [HistoryRow.ID]
    ) throws -> [HistoryRow] {
        guard isSearching, hasOlder, let oldest else { return [] }
        return try store.takes(
            (rows + found).map(\.id) + restored, matching: listedQuery, before: oldest
        ).map(HistoryRow.init)
    }

    // ADR 0011 D151
    private func leaveADayOnlyTheSearchReached() {
        guard !isSearching, hasOlder, let newest = rows.first, let oldest = rows.last,
            shownDay < calendar.startOfDay(for: oldest.startedAt)
        else { return }
        show(day: newest.startedAt, scroll: true)
    }

    private func row(for id: HistoryRow.ID) -> HistoryRow? {
        rows.first { $0.id == id } ?? found.first { $0.id == id }
    }

    private func readStats(from store: TakeStore) throws {
        let now = AppClock.now
        func stats(of span: Calendar.Component) throws -> TakeStats? {
            try calendar.dateInterval(of: span, for: now).map {
                try store.stats(from: $0.start, to: $0.end, calendar: calendar)
            }
        }
        todayStats = try stats(of: .day)
        weekStats = try stats(of: .weekOfYear)
    }

    private func selectionChanged(from previous: Set<HistoryRow.ID>) {
        guard selection != previous, let selected else { return }
        show(day: selected.startedAt, scroll: false)
    }

    private static func matches(_ row: HistoryRow, _ query: String) -> Bool {
        query.isEmpty
            || [row.finalText, row.rawText, row.appLabel].contains {
                $0.localizedCaseInsensitiveContains(query)
            }
    }

    // ADR 0007 D99
    private static func holds(_ row: HistoryRow, _ query: String) -> Bool {
        [row.finalText, row.rawText, row.appName ?? ""].contains { TakeStore.holds($0, query) }
    }

    private static func byTake(_ outcomes: [FixOutcome]) -> [HistoryRow.ID: [FixOutcome]] {
        Dictionary(grouping: outcomes, by: \.takeID)
    }

    private func attempt(_ what: String, _ work: () throws -> Void) {
        do { try work() } catch { fail(what, error) }
    }

    private func fail(_ what: String, _ error: any Error) {
        self.error = "\(what): \(error)"
        Logger.app.error("\(what, privacy: .public): \(error)")
    }

    private func title(for day: Date) -> String {
        HistorySection.title(for: day, today: today, calendar: calendar)
    }
}
