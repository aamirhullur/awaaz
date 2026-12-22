import AwaazCore
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@Suite struct E2EModeTests {
    let folder = ["--e2e", "/tmp/awaaz-e2e-run"]

    @Test func onlyTheE2EBundleHonoursTheFlag() {
        #expect(
            E2EMode.root(bundleID: E2EMode.bundleID, arguments: folder)
                == URL(filePath: "/tmp/awaaz-e2e-run", directoryHint: .isDirectory))
        #expect(E2EMode.root(bundleID: "com.razah.awaaz.dev", arguments: folder) == nil)
        #expect(E2EMode.root(bundleID: AppFlavor.prodBundleID, arguments: folder) == nil)
        #expect(E2EMode.root(bundleID: nil, arguments: folder) == nil)
    }

    @Test func theE2EBundleIsADevBuild() {
        #expect(AppFlavor(bundleID: E2EMode.bundleID) == .dev)
    }

    @Test(arguments: [[], ["--e2e"], ["--e2e", "relative/folder"], ["--e2e", "/"]])
    func aMissingOrRelativeFolderIsNoE2ERun(arguments: [String]) {
        #expect(E2EMode.root(bundleID: E2EMode.bundleID, arguments: arguments) == nil)
    }

    @Test func theExportFolderNeedsAnE2ERun() {
        let export = folder + ["--e2e-export", "/tmp/awaaz-e2e-run/export"]
        #expect(
            E2EMode.exportFolder(bundleID: E2EMode.bundleID, arguments: export)
                == URL(filePath: "/tmp/awaaz-e2e-run/export", directoryHint: .isDirectory))
        #expect(E2EMode.exportFolder(bundleID: "com.razah.awaaz.dev", arguments: export) == nil)
        #expect(E2EMode.exportFolder(bundleID: AppFlavor.prodBundleID, arguments: export) == nil)
        #expect(
            E2EMode.exportFolder(
                bundleID: E2EMode.bundleID, arguments: ["--e2e-export", "/tmp/export"]) == nil)
    }

    @Test(arguments: [
        ["--e2e-export"], ["--e2e-export", "relative/folder"], ["--e2e-export", "/"],
    ])
    func aMissingOrRelativeExportFolderIsIgnored(arguments: [String]) {
        #expect(
            E2EMode.exportFolder(bundleID: E2EMode.bundleID, arguments: folder + arguments) == nil)
    }

    @Test func theStoreLivesInTheThrowawayFolder() {
        let root = URL(filePath: "/tmp/run", directoryHint: .isDirectory)
        #expect(E2EMode.storeDirectory(in: root).path(percentEncoded: false) == "/tmp/run/store/")
    }

    @Test func theFixtureMomentComesFromTheFlag() {
        #expect(
            E2EMode.fixtureNow(arguments: ["--e2e-now", "1000"])
                == Date(timeIntervalSince1970: 1000))
    }

    @Test func theKeyIsKeptForARelaunchOnTheSameFolder() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-e2e-key-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try E2EMode.custody(in: root).loadOrCreate()
        let second = try E2EMode.custody(in: root).loadOrCreate()
        #expect(first == second)
    }
}

@Suite struct E2EFixtureTests {
    // ADR 0013 D228
    let now: Date
    let calendar: Calendar
    let fixture: E2EFixture

    init() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 1
        self.calendar = calendar
        now = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 10, day: 6, hour: 18)))
        fixture = E2EFixture(now: now, calendar: calendar)
    }

    @Test func todayHasSixTakesInFourApps() {
        #expect(fixture.todayTakes.count == 6)
        #expect(Set(fixture.todayTakes.compactMap(\.appName)).count == 4)
        #expect(fixture.todayTakes.first?.finalText.hasPrefix("Could we move") == true)
    }

    @Test func oneOfTodaysTakesDidNotLand() {
        let missed = fixture.todayTakes.filter(MissedTake.didNotLand)
        #expect(missed.map(\.id) == [E2EFixture.missedTodayID])
        #expect(missed.first?.finalText == E2EFixture.missedTodayText)
    }

    @Test func theHeadlineCountsFiftyTwoWords() {
        #expect(fixture.todayWords == 52)
        let summary = TodaySummary(
            rows: fixture.todayTakes.map(HistoryRow.init), now: now, calendar: calendar)
        #expect(summary.headline.tail == ", the most to Mail")
    }

    @Test func earlierDaysHoldThreeTakes() {
        let earlier = fixture.takes.filter { !calendar.isDate($0.startedAt, inSameDayAs: now) }
        #expect(earlier.count == 3)
        #expect(fixture.weekTakes.count == 8)
    }

    @Test func twoWordsWereLearnedToday() {
        #expect(fixture.learnedToday.map(\.replacement.written) == ["Tidefield", "Flickr Pro"])
        #expect(fixture.learned.count == 3)
    }

    @Test func theIdentifiersAreStable() {
        let again = E2EFixture(now: now, calendar: calendar)
        #expect(again.takes.map(\.id) == fixture.takes.map(\.id))
        #expect(fixture.takes.contains { $0.id == E2EFixture.audioTakeID })
    }

    // ADR 0013 D455
    @Test func theMeetingThatAsksNamesPointsAtLinesThatSayThem() throws {
        #expect(fixture.meetings.count == 3)
        let asking = try #require(
            E2EFixture(now: now, calendar: calendar, asksNames: true).meetings.last)
        #expect(asking.meeting.id == E2EFixture.askingMeetingID)
        let clues = asking.speakers.compactMap(\.clue)
        #expect(clues.map(\.name) == ["Tom Becker", "Nadia Ruiz"])
        for clue in clues {
            let line = try #require(asking.lines.first { $0.id == clue.line })
            #expect(line.text.contains(clue.words))
        }
    }

    @Test func seedingFillsAThrowawayStore() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-e2e-seed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try TakeStore(
            directory: root.appending(path: "store"), custody: InMemoryKeyCustody())
        try fixture.seed(into: store, scratch: root.appending(path: "seed"))
        #expect(try store.takes(limit: 100).count == 9)
        let vocabulary = try store.vocabulary()
        #expect(vocabulary.words.sorted() == E2EFixture.words)
        #expect(vocabulary.learned.count == 3)
        #expect(vocabulary.typedReplacements == [E2EFixture.typed])
        #expect(vocabulary.snippets.count == 2)
        #expect(vocabulary.neverLearn.count == 1)
        #expect(try store.audio(for: E2EFixture.audioTakeID).count > 0)
    }

    @Test func freshDefaultsSkipTheFirstLaunchWindow() throws {
        let defaults = TestDefaults()
        E2EFixture.seedDefaults(defaults)
        #expect(defaults.bool(forKey: SettingsKey.onboardingCompleted))
        #expect(Page.load(from: defaults) == .today)
    }
}
