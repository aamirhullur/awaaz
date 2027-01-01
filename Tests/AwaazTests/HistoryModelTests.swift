import AwaazCore
import AwaazTestSupport
import Foundation
import GRDB
import Testing

@testable import Awaaz
@testable import AwaazStore

@Suite struct HistoryModelTests {
    func withHistory(_ body: (HistoryModel, TakeStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let history = HistoryModel()
        history.store = store
        try body(history, store)
    }

    func withHistory(_ body: (HistoryModel, TakeStore) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let history = HistoryModel()
        history.store = store
        try await body(history, store)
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
            let history = HistoryModel(center: center)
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
            let history = HistoryModel(center: center)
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
            let history = HistoryModel(center: NotificationCenter())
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

    @Test func aSearchReachesTakesOlderThanTheList() async throws {
        try await withHistory { history, store in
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
            await history.search?.value
            #expect(history.filteredRows.map(\.id) == [old.id])
            history.select(old.id, scroll: false)
            #expect(history.selected?.id == old.id)
            history.reload()
            #expect(history.selected?.id == old.id)

            history.query = "100%"
            await history.search?.value
            #expect(history.filteredRows.map(\.id) == [old.id])
            history.query = "1%d"
            await history.search?.value
            #expect(history.filteredRows.isEmpty)

            history.query = ""
            #expect(history.found.isEmpty)
            #expect(history.selected == nil)
            #expect(AppClock.calendar.isDate(history.shownDay, inSameDayAs: yesterday))
        }
    }

    @Test func aSearchReadsItsOlderMatchesAPageAtATime() async throws {
        try await withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            try save(2 * HistoryModel.limit + 30, endingAt: yesterday, in: store)
            history.reload()
            history.query = "take"
            await history.search?.value
            #expect(history.filteredRows.count == 2 * HistoryModel.limit)
            #expect(history.foundHasOlder)
            history.loadOlder()
            #expect(history.filteredRows.count == 2 * HistoryModel.limit)
            await history.search?.value
            #expect(history.filteredRows.count == 2 * HistoryModel.limit + 30)
            #expect(!history.foundHasOlder)
            #expect(history.rows.count == HistoryModel.limit)
        }
    }

    func saveTrips(in store: TakeStore) throws -> [TakeRecord] {
        let yesterday = AppClock.calendar.startOfDay(for: AppClock.now).addingTimeInterval(-3600)
        try save(HistoryModel.limit + 30, endingAt: yesterday, in: store)
        let trips = ["Marrakesh in May", "Lisbon in May", "Marrakesh and Lisbon"].enumerated().map {
            TakeRecord(
                startedAt: yesterday.addingTimeInterval(-Double(90 + $0) * 86_400),
                durationMs: 2000, rawText: $1, finalText: $1, mode: .dictate, appBundleID: nil,
                appName: "Notes")
        }
        for trip in trips { try store.save(trip, audioData: nil) }
        return trips
    }

    // ADR 0011 D144
    @Test func thePageKeepsTheLastAnswerUntilTheNextOneOrASlowSearch() async throws {
        try await withHistory { history, store in
            let trips = try saveTrips(in: store)
            history.reload()
            let write = QuitTests.HeldWrite(in: store)
            await write.started()
            let sections = history.sections
            history.query = "take 19"
            history.loadOlder()
            #expect(history.sections == sections)
            #expect(history.rows.count == HistoryModel.limit)
            #expect(!history.isSearching)
            #expect(await eventually { history.searchIsSlow })
            #expect(history.isSearching)
            #expect(history.filteredRows.count == 11)
            history.query = "marrakesh"
            #expect(history.filteredRows.count == 11)
            #expect(!history.searchIsSlow)
            history.filter = .app("Notes")
            #expect(history.filteredRows.isEmpty)
            write.release()
            #expect(await write.failure() == nil)
            await history.search?.value
            #expect(history.filteredRows.map(\.id) == [trips[0].id, trips[2].id])
            #expect(!history.searchIsSlow)
            #expect(history.error == nil)
        }
    }

    // ADR 0011 D144
    @Test func aSearchTypedOverNeverShowsItsAnswer() async throws {
        try await withHistory { history, store in
            let trips = try saveTrips(in: store)
            history.reload()
            let write = QuitTests.HeldWrite(in: store)
            await write.started()
            history.query = "marrakesh"
            let first = try #require(history.search)
            history.query = "lisbon"
            let second = try #require(history.search)
            history.query = ""
            #expect(history.search == nil)
            write.release()
            await first.value
            await second.value
            #expect(history.found.isEmpty)
            #expect(!history.searchIsSlow)

            history.query = "marrakesh"
            let third = try #require(history.search)
            history.query = "lisbon"
            await third.value
            #expect(!history.found.contains { $0.id == trips[0].id })
            await history.search?.value
            #expect(history.found.map(\.id) == [trips[1].id, trips[2].id])
            history.query = "marrakesh"
            #expect(history.found.map(\.id) == [trips[1].id, trips[2].id])
            await history.search?.value
            #expect(history.found.map(\.id) == [trips[0].id, trips[2].id])
        }
    }

    // ADR 0011 D144
    @Test func aLongerWordNarrowsACompleteAnswerWithoutTheStore() async throws {
        try await withHistory { history, store in
            let trips = try saveTrips(in: store)
            history.reload()
            history.query = "marrakesh"
            await history.search?.value
            let write = QuitTests.HeldWrite(in: store)
            await write.started()
            history.query = "MARRAKESH and"
            #expect(history.search == nil)
            #expect(history.found.map(\.id) == [trips[2].id])
            history.query = "marrakesh and x"
            #expect(history.found.isEmpty)
            history.query = "marrakesh"
            #expect(history.search == nil)
            #expect(history.found.map(\.id) == [trips[0].id, trips[2].id])
            write.release()
            #expect(await write.failure() == nil)

            try store.update(id: trips[1].id, finalText: "Marrakesh and Rabat")
            history.reload()
            history.query = "marrakesh and"
            await history.search?.value
            #expect(history.found.map(\.id) == [trips[1].id, trips[2].id])
        }
    }

    // ADR 0011 D144
    @Test func aPageOfMatchesIsNotTakenForAllOfThem() async throws {
        try await withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            try save(3 * HistoryModel.limit, endingAt: yesterday, in: store)
            history.reload()
            history.query = "take"
            await history.search?.value
            #expect(history.foundHasOlder)
            history.query = "take 59"
            #expect(history.search != nil)
            await history.search?.value
            #expect(history.found.count == 10)
        }
    }

    // ADR 0011 D144
    @Test func theEndReachedDuringASearchStillReadsTheNextPage() async throws {
        try await withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            func take(_ app: String, minutesAgo: Double) -> TakeRecord {
                TakeRecord(
                    startedAt: yesterday.addingTimeInterval(-minutesAgo * 60), durationMs: 2000,
                    rawText: "take", finalText: "take", mode: .dictate, appBundleID: nil,
                    appName: app)
            }
            let listed = take("Notes", minutesAgo: 0)
            let old = take("Notes", minutesAgo: 1000)
            for record in [listed, old] { try store.save(record, audioData: nil) }
            for index in 1...(2 * HistoryModel.limit + 10) {
                try store.save(take("Mail", minutesAgo: Double(index)), audioData: nil)
            }
            history.reload()
            history.filter = .app("Notes")
            let write = QuitTests.HeldWrite(in: store)
            await write.started()
            history.query = "take"
            #expect(await eventually { history.searchIsSlow })
            #expect(history.filteredRows.map(\.id) == [listed.id])
            let first = try #require(history.search)
            history.loadOlder()
            write.release()
            #expect(await write.failure() == nil)
            await first.value
            await history.search?.value
            #expect(history.filteredRows.map(\.id) == [listed.id, old.id])
        }
    }

    // ADR 0011 D144
    @Test func aChangeToAFoundTakeShowsAtOnce() async throws {
        try await withHistory { history, store in
            let trips = try saveTrips(in: store)
            history.reload()
            history.query = "marrakesh"
            await history.search?.value
            history.select(trips[0].id, scroll: false)

            history.setFinalText(id: trips[0].id, text: "Marrakesh in June")
            #expect(history.found.map(\.finalText) == ["Marrakesh in June", trips[2].finalText])
            #expect(history.selected?.id == trips[0].id)

            let removed = history.delete(ids: [trips[0].id])
            #expect(history.filteredRows.map(\.id) == [trips[2].id])
            history.restore(removed)
            #expect(history.filteredRows.map(\.id) == [trips[0].id, trips[2].id])
            #expect(history.selected?.id == trips[0].id)
            await history.search?.value
            #expect(history.filteredRows.map(\.id) == [trips[0].id, trips[2].id])
            #expect(history.selected?.id == trips[0].id)

            history.deleteAll()
            #expect(history.search == nil)
            #expect(history.filteredRows.isEmpty)
        }
    }

    // ADR 0011 D144
    @Test func aTakeSavedDuringASearchLosesNoMatch() async throws {
        try await withHistory { history, store in
            let yesterday = AppClock.calendar.startOfDay(for: AppClock.now)
                .addingTimeInterval(-3600)
            try save(HistoryModel.limit + 30, endingAt: yesterday, in: store)
            history.reload()
            history.query = "take"
            await history.search?.value
            #expect(history.filteredRows.count == HistoryModel.limit + 30)
            try save(1, endingAt: yesterday.addingTimeInterval(60), in: store)
            history.reload()
            #expect(history.filteredRows.count == HistoryModel.limit + 31)
            await history.search?.value
            #expect(history.filteredRows.count == HistoryModel.limit + 31)
            #expect(Set(history.filteredRows.map(\.id)).count == HistoryModel.limit + 31)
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

    // ADR 0007 D118
    @Test func undoingADeleteRestoresTheTakesWords() throws {
        try withHistory { history, store in
            let words = [
                HeardWord(text: "plim", start: 0.2, end: 0.5, confidence: 0.41),
                HeardWord(
                    text: "vorrel", start: 0.6, end: 1.1, confidence: 0.98,
                    alternatives: [HeardWord.Alternative(text: "vorrels", score: 0.02)]),
            ]
            let take = TakeRecord(
                startedAt: .now, durationMs: 1500, rawText: "plim vorrel",
                finalText: "Plim vorrel.", mode: .dictate, appBundleID: nil, appName: nil,
                words: words)
            try store.save(take, audioData: nil)
            history.reload()
            let removed = history.delete(ids: [take.id])
            history.restore(removed)
            #expect(history.error == nil)
            #expect(try store.take(id: take.id)?.words == words)
        }
    }

    // ADR 0009 D122
    @Test func undoingADeleteRestoresWhatTheTakesFixesDid() throws {
        try withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 3000, rawText: "log into etme",
                finalText: "log into Etme", mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: nil)
            let outcome = FixOutcome(
                takeID: take.id, kind: .learned, pasted: "Etme", typed: "Aetme", spoken: "etme",
                written: "Aetme", range: 9..<13, noticed: true,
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
                startedAt: .now, durationMs: 3000, rawText: "log into etme",
                finalText: "log into Etme", mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: nil)
            let fix = PendingFix(
                heard: "etme", written: "Aetme", takeID: take.id,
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
                startedAt: .now, durationMs: 3000, rawText: "log into etme with post grass",
                finalText: "log into etme with post grass", mode: .dictate, appBundleID: nil,
                appName: nil)
            try store.save(take, audioData: nil)
            let before = Date(timeIntervalSinceReferenceDate: 800_000_000)
            try store.learnReplacement(
                Replacement(spoken: "avas", written: "Awaaz"), at: before)
            let respelled = PendingFix(
                heard: "avas", written: "Avaz", takeID: take.id, at: before.addingTimeInterval(1))
            let spent = PendingFix(
                heard: "etme", written: "Aetme", takeID: take.id, at: before.addingTimeInterval(2))
            let refused = PendingFix(
                heard: "post grass", written: "Postgres", takeID: take.id,
                at: before.addingTimeInterval(3))
            let open = PendingFix(
                heard: "jira", written: "Jira", takeID: take.id, at: before.addingTimeInterval(4))
            for fix in [respelled, spent, refused, open] { try store.recordPendingFix(fix) }
            history.reload()
            let removed = history.delete(ids: [take.id])
            try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            try store.addNeverLearn(NeverLearnPair(heard: "post grass", written: "Postgres"))
            history.restore(removed)
            #expect(history.error == nil)
            #expect(try store.pendingFixes() == [respelled, refused, open])
        }
    }

    @Test func retainedPendingFixesKeepPrivacyActionsAvailable() async throws {
        try await withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 2000, rawText: "take", finalText: "take",
                mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audio: nil)
            let retained = PendingFix(heard: "etme", written: "Aetme", takeID: take.id)
            try store.recordPendingFix(retained)
            #expect(try store.deleteTakes(startedBefore: take.startedAt.addingTimeInterval(1)) == 1)
            #expect(try store.pendingFixes() == [retained])

            history.reload()
            #expect(!history.hasTakes)
            #expect(history.hasStoredHistory)

            history.deleteAll()
            await history.audioRemoval?.value
            #expect(history.error == nil)
            #expect(try store.pendingFixes().isEmpty)
            #expect(!history.hasStoredHistory)
        }
    }

    func saveMeeting(in store: TakeStore) throws -> MeetingRecord {
        let meeting = MeetingRecord(startedAt: .now, title: "Standup", locale: "en-US")
        let speaker = MeetingSpeakerRecord(label: 1, name: "Priya", nameSource: .meet)
        try store.createMeeting(meeting, speakers: [speaker])
        try store.appendLine(
            to: meeting.id, track: .call, speakerID: speaker.id, start: 0, end: 2,
            heard: "ship it friday", text: "Ship it Friday.")
        try store.addMeetingNames([MeetingName(name: "Priya", source: .meet)], to: meeting.id)
        try store.addSpeakingMarks(
            [SpeakingMark(name: "Priya", start: 0, end: 2)], to: meeting.id)
        try store.addBookmark(at: 1, to: meeting.id)
        return meeting
    }

    @Test func deleteAllDeletesEveryMeetingToo() async throws {
        try await withHistory { history, store in
            try save(2, endingAt: .now, in: store)
            let meeting = try saveMeeting(in: store)
            history.reload()
            history.deleteAll()
            await history.audioRemoval?.value
            #expect(history.error == nil)
            #expect(try store.takes(limit: 10).isEmpty)
            #expect(try store.meetings(limit: 10).isEmpty)
            #expect(try store.meeting(id: meeting.id) == nil)
            #expect(try store.queue.read { try TakeStore.meetingNames(of: meeting.id, $0) }.isEmpty)
            #expect(
                try store.queue.read { try TakeStore.speakingMarks(of: meeting.id, $0) }.isEmpty)
            #expect(try store.bookmarks(of: meeting.id).isEmpty)
        }
    }

    @Test func deleteAllCanRemoveAnUnreadableTakeAndTheMeetings() async throws {
        try await withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 2000, rawText: "take", finalText: "take",
                mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: Data([1, 2, 3]))
            let path = try #require(try store.take(id: take.id)?.audioPath)
            let sealed = store.directory.appending(path: path).path(percentEncoded: false)
            #expect(FileManager.default.fileExists(atPath: sealed))
            let unrelated = store.directory.appending(path: "keep.txt")
            try Data([4, 5, 6]).write(to: unrelated)
            let meeting = try saveMeeting(in: store)
            history.reload()
            try await store.queue.write { db in
                try db.execute(
                    sql: "UPDATE takes SET mode = 'invalid JSON', audioPath = 'keep.txt'")
            }
            #expect(throws: TakeStoreError.self) { try store.takes(limit: 10) }

            history.deleteAll()
            await history.audioRemoval?.value

            #expect(history.error == nil)
            #expect(try store.meeting(id: meeting.id) == nil)
            #expect(!FileManager.default.fileExists(atPath: sealed))
            #expect(try Data(contentsOf: unrelated) == Data([4, 5, 6]))
            #expect(try store.takes(limit: 10).isEmpty)
        }
    }

    @Test func anUnreadableTakeAloneKeepsPrivacyActionsAvailable() async throws {
        try await withHistory { history, store in
            #expect(!history.hasStoredHistory)
            try save(1, endingAt: .now, in: store)
            try await store.queue.write { db in
                try db.execute(sql: "UPDATE takes SET mode = 'invalid JSON'")
            }

            history.reload()

            #expect(history.error?.hasPrefix("History could not be read") == true)
            #expect(!history.hasTakes)
            #expect(history.hasStoredHistory)

            history.deleteAll()
            await history.audioRemoval?.value

            #expect(history.error == nil)
            #expect(!history.hasStoredHistory)
            #expect(try store.takes(limit: 10).isEmpty)
        }
    }

    @Test func orphanedAudioAloneKeepsDeleteAllAvailableUntilItIsRemoved() async throws {
        try await withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 2000, rawText: "take", finalText: "take",
                mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: Data([1, 2, 3]))
            let path = try #require(try store.take(id: take.id)?.audioPath)
            let sealed = store.directory.appending(path: path)
            let folder = sealed.deletingLastPathComponent().path(percentEncoded: false)
            try await store.queue.write { db in try db.execute(sql: "DELETE FROM takes") }
            try #require(chmod(folder, 0o500) == 0)
            defer { chmod(folder, 0o700) }

            history.reload()
            #expect(!history.hasTakes)
            #expect(history.hasStoredHistory)

            history.deleteAll()
            await history.audioRemoval?.value
            #expect(history.error?.hasPrefix("Not all history could be deleted") == true)
            #expect(history.hasStoredHistory)
            #expect(FileManager.default.fileExists(atPath: sealed.path(percentEncoded: false)))

            try #require(chmod(folder, 0o700) == 0)
            history.deleteAll()
            await history.audioRemoval?.value
            #expect(history.error == nil)
            #expect(!history.hasStoredHistory)
            #expect(!FileManager.default.fileExists(atPath: sealed.path(percentEncoded: false)))
        }
    }

    @Test func deleteAllStillRemovesMeetingsAndFixesWhenAudioCannotGo() async throws {
        try await withHistory { history, store in
            let take = TakeRecord(
                startedAt: .now, durationMs: 2000, rawText: "take", finalText: "take",
                mode: .dictate, appBundleID: nil, appName: nil)
            try store.save(take, audioData: Data([1, 2, 3]))
            let path = try #require(try store.take(id: take.id)?.audioPath)
            let folder = store.directory.appending(path: path).deletingLastPathComponent()
                .path(percentEncoded: false)
            let meeting = try saveMeeting(in: store)
            try store.recordPendingFix(
                PendingFix(heard: "etme", written: "Aetme", takeID: UUID(), at: .now))
            try await store.queue.write { db in try db.execute(sql: "DELETE FROM takes") }
            try #require(chmod(folder, 0o500) == 0)
            defer { chmod(folder, 0o700) }

            history.deleteAll()
            await history.audioRemoval?.value

            #expect(history.error?.hasPrefix("Not all history could be deleted") == true)
            #expect(try store.meeting(id: meeting.id) == nil)
            #expect(try store.pendingFixes().isEmpty)
        }
    }

    @Test func aTakeStoredWhileTheAudioGoesIsKeptAndNothingElseStarts() async throws {
        try await withHistory { history, store in
            let old = QuitTests.take("old")
            try store.save(old, audioData: Data([1]))
            history.reload()
            history.selection = [old.id]

            history.deleteAll()

            #expect(history.isDeletingAll)
            #expect(!history.hasTakes)
            #expect(history.selection.isEmpty)
            #expect(try store.take(id: old.id) == nil)
            let new = QuitTests.take("new")
            try store.save(new, audioData: Data([2]))
            history.reload()
            #expect(history.rows.map(\.id) == [new.id])
            let removal = history.audioRemoval
            history.deleteAll()
            #expect(history.audioRemoval == removal)
            await history.exportAll(to: store.directory) { _, _ in
                Issue.record("exported while Delete All ran")
                return store.directory
            }
            await removal?.value

            #expect(!history.isDeletingAll)
            #expect(history.audioRemoval == nil)
            #expect(history.error == nil)
            #expect(history.hasStoredHistory)
            #expect(history.rows.map(\.id) == [new.id])
            #expect(try store.audio(for: new.id) == Data([2]))
            let gone = store.directory.appending(path: TakeStore.audioPath(for: old.id))
            #expect(!FileManager.default.fileExists(atPath: gone.path(percentEncoded: false)))
        }
    }

    @Test func aDeleteAllThatCannotCommitKeepsEverythingAndSaysSo() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let custody = InMemoryKeyCustody()
        let store = try TakeStore(directory: directory, custody: custody)
        let reader = try TakeStore(directory: directory, custody: custody, sweepsAudio: false)
        let take = QuitTests.take("kept")
        try store.save(take, audioData: Data([1]))
        _ = try saveMeeting(in: store)
        let history = HistoryModel()
        history.store = store
        try reader.queue.inTransaction(.deferred) { db in
            _ = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM takes")
            history.deleteAll()
            return .commit
        }
        await history.audioRemoval?.value
        #expect(history.error?.hasPrefix("Not all history could be deleted") == true)
        #expect(!history.isDeletingAll)
        #expect(history.rows.map(\.id) == [take.id])
        #expect(history.hasStoredHistory)
        #expect(try store.audio(for: take.id) == Data([1]))
        #expect(try store.meetings(limit: 5).count == 1)
    }

    @Test func exportAllRunsTheArchiveWorkOffTheMainThread() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = HistoryModel()
        history.store = try TakeStore(
            directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())

        await history.exportAll(to: directory.appending(path: "export")) { _, folder in
            #expect(!Thread.isMainThread)
            return folder
        }
        #expect(!history.isExportingAll)
    }

    @Test func exportAllWritesTheMeetingsBesideTheTakes() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(
            directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
        let history = HistoryModel()
        history.store = store
        let folder = directory.appending(path: "export")

        try save(1, endingAt: .now, in: store)
        let meeting = try saveMeeting(in: store)
        history.reload()
        await history.exportAll(to: folder)
        #expect(history.error == nil)
        let target = try #require(
            try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil
            ).first)
        let files = Set(
            try FileManager.default.contentsOfDirectory(
                atPath: target.path(percentEncoded: false)))
        #expect(files == ["takes.json", "dictionary.json", "fixes.json", "meetings.json"])
        let json = try JSONSerialization.jsonObject(
            with: Data(contentsOf: target.appending(path: "meetings.json")))
        let meetings = try #require(json as? [[String: Any]])
        #expect(meetings.count == 1)
        let record = try #require(meetings.first?["meeting"] as? [String: Any])
        #expect(record["id"] as? String == meeting.id.uuidString)
        let lines = try #require(meetings.first?["lines"] as? [[String: Any]])
        #expect(lines.map { $0["text"] as? String } == ["Ship it Friday."])
    }
}
