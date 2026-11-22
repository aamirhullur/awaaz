import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct HistoryModelTests {
    func withHistory(_ body: (HistoryModel, TakeStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let history = HistoryModel(profiles: ProfilesModel())
        history.store = store
        try body(history, store)
    }

    func save(_ count: Int, endingAt newest: Date, in store: TakeStore) throws {
        for index in 0..<count {
            try store.save(
                TakeRecord(
                    startedAt: newest.addingTimeInterval(-Double(index) * 60), durationMs: 2000,
                    rawText: "take \(index)", finalText: "take \(index)", mode: .dictate,
                    appBundleID: nil, appName: nil),
                audioData: nil)
        }
    }

    @Test func aNewDayReadsTheStatsOfTheNewDay() async throws {
        let calendar = Calendar.current
        let day = calendar.date(from: DateComponents(year: 2026, month: 10, day: 6))!
        let lateNight = day.addingTimeInterval(24 * 3600 - 60)
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try save(1, endingAt: lateNight.addingTimeInterval(-60), in: store)
        let center = NotificationCenter()
        let history = await AppClock.freeze(at: lateNight, calendar: calendar) {
            let history = HistoryModel(profiles: ProfilesModel(), center: center)
            history.store = store
            return history
        }
        #expect(history.todayStats?.takes == 1)
        let morning = lateNight.addingTimeInterval(120)
        await AppClock.freeze(at: morning, calendar: calendar) {
            center.post(name: .NSCalendarDayChanged, object: nil)
            #expect(history.todayStats?.covers(morning) == true)
            #expect(history.todayStats?.takes == 0)
            #expect(history.missedTodayCount == 0)
        }
    }

    @Test func aNewDayKeepsTheTakesListedAndTheSelection() async throws {
        let calendar = Calendar.current
        let day = calendar.date(from: DateComponents(year: 2026, month: 10, day: 6))!
        let lateNight = day.addingTimeInterval(24 * 3600 - 60)
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try save(HistoryModel.limit + 50, endingAt: lateNight.addingTimeInterval(-60), in: store)
        let center = NotificationCenter()
        let history = await AppClock.freeze(at: lateNight, calendar: calendar) {
            let history = HistoryModel(profiles: ProfilesModel(), center: center)
            history.store = store
            return history
        }
        let listed = history.rows.map(\.id)
        let oldest = try #require(history.rows.last)
        history.select(oldest.id, scroll: false)
        #expect(listed.count == HistoryModel.limit + 50)
        #expect(history.sections.first?.title == "Today")
        let morning = lateNight.addingTimeInterval(120)
        await AppClock.freeze(at: morning, calendar: calendar) {
            center.post(name: .NSCalendarDayChanged, object: nil)
            #expect(history.selected?.id == oldest.id)
            #expect(history.rows.map(\.id) == listed)
            #expect(history.todayStats?.covers(morning) == true)
            #expect(history.todayStats?.takes == 0)
            #expect(history.missedTodayCount == 0)
            #expect(history.sections.first?.title == "Yesterday")
            #expect(history.shownDayTitle.hasPrefix("Yesterday"))
            #expect(history.canShowNextDay)
        }
    }

    @Test func aReloadAfterAMissedMidnightNamesTheNewDay() async throws {
        let calendar = Calendar.current
        let day = calendar.date(from: DateComponents(year: 2026, month: 10, day: 6))!
        let lateNight = day.addingTimeInterval(24 * 3600 - 60)
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try save(3, endingAt: lateNight.addingTimeInterval(-60), in: store)
        let history = await AppClock.freeze(at: lateNight, calendar: calendar) {
            let history = HistoryModel(profiles: ProfilesModel(), center: NotificationCenter())
            history.store = store
            return history
        }
        #expect(history.sections.first?.title == "Today")
        await AppClock.freeze(at: lateNight.addingTimeInterval(120), calendar: calendar) {
            history.reload()
            #expect(history.sections.first?.title == "Yesterday")
            #expect(history.canShowNextDay)
        }
    }

    @Test func aLongDayIsListedWhole() throws {
        try withHistory { history, store in
            let calendar = AppClock.calendar
            let noon = calendar.startOfDay(for: AppClock.now).addingTimeInterval(12 * 3600)
            try save(HistoryModel.limit + 50, endingAt: noon, in: store)
            try save(3, endingAt: noon.addingTimeInterval(-24 * 3600), in: store)
            history.reload()
            #expect(history.rows.count == HistoryModel.limit + 50)
            #expect(history.hasOlder)
        }
    }

    @Test func theEndOfTheListReadsOlderTakesAndAReloadKeepsThem() throws {
        try withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            try save(HistoryModel.limit + 30, endingAt: yesterday, in: store)
            history.reload()
            #expect(history.rows.count == HistoryModel.limit)
            #expect(history.hasOlder)
            history.loadOlder()
            #expect(history.rows.count == HistoryModel.limit + 30)
            #expect(!history.hasOlder)
            history.reload()
            #expect(history.rows.count == HistoryModel.limit + 30)
        }
    }

    @Test func theHeaderReachesADayOlderThanTheList() throws {
        try withHistory { history, store in
            let midnight = AppClock.calendar.startOfDay(for: AppClock.now)
            try save(HistoryModel.limit, endingAt: midnight.addingTimeInterval(-3600), in: store)
            try save(2, endingAt: midnight.addingTimeInterval(-3 * 24 * 3600), in: store)
            history.reload()
            #expect(history.rows.count == HistoryModel.limit)
            history.show(day: midnight.addingTimeInterval(-3 * 24 * 3600 - 60), scroll: true)
            #expect(history.rows.count == HistoryModel.limit + 2)
        }
    }

    @Test func aSearchReachesTakesOlderThanTheList() throws {
        try withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            try save(HistoryModel.limit + 30, endingAt: yesterday, in: store)
            let old = TakeRecord(
                startedAt: yesterday.addingTimeInterval(-90 * 24 * 3600), durationMs: 2000,
                rawText: "the Marrakesh trip", finalText: "The Marrakesh trip, 100% booked.",
                mode: .dictate, appBundleID: nil, appName: "Notes")
            try store.save(old, audioData: nil)
            history.reload()
            #expect(history.rows.count == HistoryModel.limit)

            history.query = "marrakesh"
            #expect(history.filteredRows.map(\.id) == [old.id])
            history.select(old.id, scroll: false)
            #expect(history.selected?.id == old.id)
            history.reload()
            #expect(history.selected?.id == old.id)

            history.query = "100%"
            #expect(history.filteredRows.map(\.id) == [old.id])
            history.query = "1%d"
            #expect(history.filteredRows.isEmpty)

            history.query = ""
            #expect(history.found.isEmpty)
            #expect(history.selected == nil)
            #expect(AppClock.calendar.isDate(history.shownDay, inSameDayAs: yesterday))
        }
    }

    @Test func aSearchReadsItsOlderMatchesAPageAtATime() throws {
        try withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            try save(2 * HistoryModel.limit + 30, endingAt: yesterday, in: store)
            history.reload()
            history.query = "take"
            #expect(history.filteredRows.count == 2 * HistoryModel.limit)
            #expect(history.foundHasOlder)
            history.loadOlder()
            #expect(history.filteredRows.count == 2 * HistoryModel.limit + 30)
            #expect(!history.foundHasOlder)
            #expect(history.rows.count == HistoryModel.limit)
        }
    }

    @Test func aFailedFixStaysReported() throws {
        try withHistory { history, _ in
            history.setFinalText(id: UUID(), text: "tech debt")
            let error = try #require(history.error)
            #expect(error.hasPrefix("The fix could not be saved"))
        }
    }

    @Test func aSavedFixIsReadBack() throws {
        try withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 2000, rawText: "tech tips", finalText: "tech tips",
                mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: nil)
            history.reload()
            history.setFinalText(id: take.id, text: "tech debt")
            #expect(history.error == nil)
            #expect(history.rows.first?.finalText == "tech debt")
        }
    }

    @Test func undoingADeleteSelectsTheRestoredTake() throws {
        try withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 3000, rawText: "see you at four",
                finalText: "See you at four.", mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: nil)
            history.reload()
            history.select(take.id, scroll: false)
            let removed = history.delete(ids: [take.id])
            #expect(removed.map(\.record.id) == [take.id])
            #expect(history.selection.isEmpty)
            #expect(history.rows.isEmpty)
            history.restore(removed)
            #expect(history.error == nil)
            #expect(history.selection == [take.id])
            #expect(history.selected?.id == take.id)
            #expect(history.rows.map(\.id) == [take.id])
            #expect(history.filteredRows.map(\.id) == [take.id])
        }
    }

    // ADR 0009 D122
    @Test func undoingADeleteRestoresWhatTheTakesFixesDid() throws {
        try withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 3000, rawText: "log into edne",
                finalText: "log into Edne", mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: nil)
            let outcome = FixOutcome(
                takeID: take.id, kind: .learned, pasted: "Edne", typed: "Aedne", spoken: "edne",
                written: "Aedne", range: 9..<13, noticed: true,
                at: Date(timeIntervalSinceReferenceDate: 800_000_000))
            try store.recordFixOutcome(outcome)
            history.reload()
            let removed = history.delete(ids: [take.id])
            #expect(try store.fixOutcomes(takes: [take.id]).isEmpty)
            history.restore(removed)
            #expect(history.error == nil)
            #expect(try store.fixOutcomes(takes: [take.id]) == [outcome])
        }
    }

    @Test func deletingATakeDropsItsPendingFixesUntilAnUndo() throws {
        try withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 3000, rawText: "log into edne",
                finalText: "log into Edne", mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: nil)
            let fix = PendingFix(
                heard: "edne", written: "Aedne", takeID: take.id,
                at: Date(timeIntervalSinceReferenceDate: 800_000_000))
            try store.recordPendingFix(fix)
            history.reload()
            let removed = history.delete(ids: [take.id])
            #expect(history.error == nil)
            #expect(try store.pendingFixes().isEmpty)
            history.restore(removed)
            #expect(history.error == nil)
            #expect(try store.pendingFixes() == [fix])
        }
    }

    // ADR 0009 D123
    @Test func undoingADeleteLeavesOutOnlyPendingFixesALaterRuleSpent() throws {
        try withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 3000, rawText: "log into edne with post grass",
                finalText: "log into edne with post grass", mode: .dictate, appBundleID: nil,
                appName: nil)
            try store.save(take, audioData: nil)
            let before = Date(timeIntervalSinceReferenceDate: 800_000_000)
            try store.learnReplacement(
                Replacement(spoken: "avas", written: "Awaaz"), at: before)
            let respelled = PendingFix(
                heard: "avas", written: "Avaz", takeID: take.id, at: before.addingTimeInterval(1))
            let spent = PendingFix(
                heard: "edne", written: "Aedne", takeID: take.id, at: before.addingTimeInterval(2))
            let refused = PendingFix(
                heard: "post grass", written: "Postgres", takeID: take.id,
                at: before.addingTimeInterval(3))
            let open = PendingFix(
                heard: "jira", written: "Jira", takeID: take.id, at: before.addingTimeInterval(4))
            for fix in [respelled, spent, refused, open] { try store.recordPendingFix(fix) }
            history.reload()
            let removed = history.delete(ids: [take.id])
            try store.learnReplacement(Replacement(spoken: "edne", written: "Aedne"))
            try store.addNeverLearn(NeverLearnPair(heard: "post grass", written: "Postgres"))
            history.restore(removed)
            #expect(history.error == nil)
            #expect(try store.pendingFixes() == [respelled, refused, open])
        }
    }

    @Test func deleteAllDropsThePendingFixes() throws {
        try withHistory { history, store in
            try save(2, endingAt: .now, in: store)
            try store.recordPendingFix(
                PendingFix(heard: "edne", written: "Aedne", takeID: UUID()))
            history.reload()
            history.deleteAll()
            #expect(history.error == nil)
            #expect(try store.takes(limit: 10).isEmpty)
            #expect(try store.pendingFixes().isEmpty)
        }
    }
}
