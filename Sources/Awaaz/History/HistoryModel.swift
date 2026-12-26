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
        didSet { derive() }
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
    private(set) var found: [HistoryRow] = []
    private(set) var foundHasOlder = false
    @ObservationIgnored private var foundLimit = HistoryModel.limit
    private(set) var todayStats: TakeStats?
    private(set) var weekStats: TakeStats?
    private(set) var outcomes: [HistoryRow.ID: [FixOutcome]] = [:]
    private(set) var error: String?
    private(set) var isExportingAll = false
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
            find()
            derive()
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

    func reload() {
        guard let store else {
            hasStoredHistory = false
            found = []
            foundHasOlder = false
            hasOlder = false
            rows = []
            outcomes = [:]
            todayStats = nil
            weekStats = nil
            return
        }
        wholeReadDay = nil
        do {
            hasStoredHistory = try store.hasHistory()
            today = calendar.startOfDay(for: AppClock.now)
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
            wholeReadDay = today
        } catch {
            fail("History could not be read", error)
        }
    }

    // ADR 0011 D143
    static let mutant = ProcessInfo.processInfo.environment["AWAAZ_MUTANT"] ?? ""

    func reloadAfterTake() {
        if Self.mutant == "always" { return reload() }
        if (try? readNewest()) != true { reload() }
    }

    private func readNewest() throws -> Bool {
        guard let store, !isSearching, rows.count > Self.limit,
            Self.mutant == "day" || wholeReadDay == calendar.startOfDay(for: AppClock.now),
            let newest = rows.first?.startedAt, let oldest = rows.last?.startedAt
        else { return false }
        let records = try store.takes(since: newest)
        let known = rows.prefix { $0.startedAt >= newest }.count
        let counted = try store.countTakes(since: oldest)
        guard Self.mutant == "count" || counted == rows.count - known + records.count else {
            return false
        }
        let fixes = Dictionary(
            grouping: try store.fixOutcomes(takes: records.map(\.id)), by: \.takeID)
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
        do {
            try readStats(from: store)
        } catch {
            fail("History could not be read", error)
        }
    }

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

    var hasTakes: Bool {
        !rows.isEmpty
    }

    var shownRows: [HistoryRow] {
        rows.filter { calendar.isDate($0.startedAt, inSameDayAs: shownDay) }.reversed()
    }

    var stats: HistoryDayStats {
        HistoryDayStats(shownRows)
    }

    // ADR 0011 D145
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

    // ADR 0011 D146
    var missedTodayCount: Int {
        todayStats?.notLanded ?? 0
    }

    var shownDayTitle: String {
        let date = shownDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
        if isToday(shownDay) { return "Today, \(date)" }
        if isYesterday(shownDay) { return "Yesterday, \(date)" }
        return date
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
        let days = Set(rows.map { calendar.startOfDay(for: $0.startedAt) })
        return days.min {
            abs($0.timeIntervalSince(shownDay)) < abs($1.timeIntervalSince(shownDay))
        }
    }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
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

    func focusText(of id: HistoryRow.ID) {
        query = ""
        filter = .all
        select(id, scroll: true)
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
        do {
            // ADR 0011 D149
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

    func restore(_ removed: [RemovedTake]) {
        guard let store else { return }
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
            for take in removed {
                var record = take.record
                record.audioPath = nil
                try store.save(record, audioData: take.audio)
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

    func deleteAll() {
        guard let store, !isExportingAll else { return }
        // ADR 0007 D108
        let steps: [() throws -> Void] = [
            { try store.deleteAllTakes() },
            // ADR 0007 D14
            { try store.clearPendingFixes() },
            { _ = try store.deleteAllMeetings() },
        ]
        var failure: (any Error)?
        for step in steps {
            do { try step() } catch { failure = failure ?? error }
        }
        do {
            if let failure { throw failure }
            hasStoredHistory = false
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
            reload()
            fail("Not all history could be deleted", error)
        }
    }

    // ADR 0007 D15
    func audio(for id: HistoryRow.ID) throws -> Data {
        guard let store else { throw TakeStoreError.noAudio(id) }
        return try store.audio(for: id)
    }

    func export(ids: [HistoryRow.ID], to folder: URL) {
        guard let store else { return }
        do {
            let target = try Exporter(store: store).export(ids: ids, to: folder)
            error = nil
            Logger.app.info("exported \(ids.count) takes to \(target.path)")
        } catch {
            fail("The export failed", error)
        }
    }

    func setFinalText(id: HistoryRow.ID, text: String) {
        guard let store else { return }
        do {
            try store.update(id: id, finalText: text)
            error = nil
            // ADR 0011 D150
            reload()
        } catch {
            fail("The fix could not be saved", error)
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

    // ADR 0007 D108
    func exportAll(
        to folder: URL,
        using export: @escaping @Sendable (TakeStore, URL) throws -> URL = HistoryModel.writeArchive
    ) async {
        guard let store, !isExportingAll else { return }
        isExportingAll = true
        defer { isExportingAll = false }
        do {
            let target = try await Self.exportAll(from: store, to: folder, using: export)
            error = nil
            Logger.app.info("exported all history to \(target.path)")
        } catch {
            fail("The export failed", error)
        }
    }

    // ADR 0012 D75
    private static func exportAll(
        from store: TakeStore, to folder: URL,
        using export: @escaping @Sendable (TakeStore, URL) throws -> URL
    ) async throws -> URL {
        try await store.onQueue { store in try export(store, folder) }
    }

    private nonisolated static func writeArchive(
        from store: TakeStore, to folder: URL
    ) throws -> URL {
        try Exporter(store: store).exportAll(to: folder)
    }

    private func derive() {
        let query = query.trimmingCharacters(in: .whitespaces)
        let filtered =
            rows.prefix { $0.startedAt >= derivesFrom }
            .filter { filter.admits($0) && Self.matches($0, query) }
            + found.filter(filter.admits)
        let listed = filtered + filteredRows.drop { $0.startedAt >= derivesFrom }
        if listed != filteredRows {
            filteredRows = listed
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
        if query.isEmpty, shownDay >= derivesFrom, !days.contains(where: { $0.day == shownDay }) {
            let index = days.firstIndex { $0.day < shownDay } ?? days.endIndex
            days.insert((shownDay, []), at: index)
        }
        let derived = days.map {
            HistorySection(day: $0.day, title: title(for: $0.day), rows: $0.rows)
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
        todayStats = try calendar.dateInterval(of: .day, for: now).map {
            try store.stats(from: $0.start, to: $0.end, calendar: calendar)
        }
        weekStats = try calendar.dateInterval(of: .weekOfYear, for: now).map {
            try store.stats(from: $0.start, to: $0.end, calendar: calendar)
        }
    }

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

    private func title(for day: Date) -> String {
        HistorySection.title(for: day, today: today, calendar: calendar)
    }

    private func isToday(_ day: Date) -> Bool {
        calendar.isDate(day, inSameDayAs: today)
    }

    private func isYesterday(_ day: Date) -> Bool {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else {
            return false
        }
        return calendar.isDate(day, inSameDayAs: yesterday)
    }
}
