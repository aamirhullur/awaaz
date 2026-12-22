import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D403
@MainActor @Suite struct LineModelTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }()

    static let now = at(6, 16, 0)

    static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(
            from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))
            ?? .distantPast
    }

    @MainActor struct Desk {
        let line: LineModel
        let history: HistoryModel
        let meetings: MeetingsModel
        let store: TakeStore

        func save(
            _ text: String, at date: Date, in app: String = "Mail", landed: Bool = true
        )
            throws
        {
            let receipt =
                landed ? Receipt(appName: app, bundleID: "com.example.\(app)", text: text) : nil
            try store.save(
                TakeRecord(
                    startedAt: date, durationMs: 4000, rawText: text, finalText: text,
                    mode: .dictate, appBundleID: "com.example.\(app)", appName: app,
                    receipt: receipt),
                audioData: nil)
        }

        func hold(
            _ title: String, at date: Date, with name: String, lines: [(track: Bool, text: String)]
        ) throws -> UUID {
            let you = MeetingSpeakerRecord(label: 1, name: "You", nameSource: .you)
            let other = MeetingSpeakerRecord(label: 2, name: name, nameSource: .person)
            let id = UUID()
            try store.restore(
                StoredMeeting(
                    meeting: MeetingRecord(
                        id: id, startedAt: date, endedAt: date.addingTimeInterval(1800),
                        title: title, state: .ready, locale: "en_US"),
                    speakers: [you, other],
                    lines: lines.enumerated().map { index, line in
                        MeetingLineRecord(
                            id: Int64(date.timeIntervalSinceReferenceDate) + Int64(index),
                            track: line.track ? .you : .call,
                            speakerID: line.track ? you.id : other.id,
                            start: Double(index) * 60, end: Double(index) * 60 + 10,
                            heard: line.text, text: line.text)
                    }, names: [], marks: []))
            return id
        }

        func read() async {
            history.reload()
            meetings.reload()
            line.follow(history, meetings)
            await line.reading?.value
        }

        func ask(_ question: String) async {
            line.query = question
            await line.finding?.value
        }
    }

    private func withDesk(
        at now: Date = LineModelTests.now, _ body: (Desk) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-line-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = "awaaz-line-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try await AppClock.freeze(at: now, calendar: Self.calendar) {
            let history = HistoryModel(center: NotificationCenter())
            let meetings = MeetingsModel(center: NotificationCenter())
            history.store = store
            meetings.store = store
            let line = LineModel(defaults: defaults)
            try await body(Desk(line: line, history: history, meetings: meetings, store: store))
        }
    }

    // ADR 0011 D416
    @Test func aWeekHoldsItsFirstMidnightAndNotItsLast() async throws {
        try await withDesk { desk in
            #expect(desk.line.holds(Self.at(5, 0, 0)))
            #expect(desk.line.holds(Self.at(11, 23, 59)))
            #expect(!desk.line.holds(Self.at(12, 0, 0)))
        }
    }

    // ADR 0011 D416
    @Test func turningPastTheWeeksEndReadsTheOtherWeek() async throws {
        try await withDesk { desk in
            try desk.save("The sunday words.", at: Self.at(4, 9, 0))
            try desk.save("The monday words.", at: Self.at(5, 9, 0))
            await desk.read()
            let line = desk.line
            line.turn(by: -2)
            #expect(line.shown.talks.map(\.finalText) == ["The sunday words."])
            line.turn(by: 1)
            #expect(line.shown.talks.map(\.finalText) == ["The monday words."])
            #expect(line.canTurnForward)
            line.turn(by: 1)
            #expect(line.shownDay == line.today)
            #expect(!line.canTurnForward)
        }
    }

    // ADR 0011 D416
    @Test func aWindowLeftOpenOnTodayIsOnTheNewDayAfterMidnight() async throws {
        try await withDesk { desk in
            await desk.read()
            let line = desk.line
            let wednesday = Self.at(7, 0, 0)
            await AppClock.freeze(at: Self.at(7, 0, 1), calendar: Self.calendar) {
                line.dayChanged()
            }
            #expect(line.shownDay == wednesday)
            line.go(to: .day, day: Self.at(5, 0, 0))
            await AppClock.freeze(at: Self.at(8, 0, 1), calendar: Self.calendar) {
                line.dayChanged()
            }
            #expect(line.today == Self.at(8, 0, 0))
            #expect(line.shownDay == Self.at(5, 0, 0))
        }
    }

    // ADR 0011 D416
    @Test func leavingPutsTheLineBackOnToday() async throws {
        try await withDesk { desk in
            let call = try desk.hold(
                "Paper", at: Self.at(5, 10, 0), with: "Marta", lines: [(false, "Two sheets.")])
            await desk.read()
            let line = desk.line
            line.open(.call(call))
            #expect(line.place == .call(call))
            line.query = "sheets"
            line.leave()
            #expect(line.place == .day)
            #expect(line.shownDay == line.today)
            #expect(line.query.isEmpty)
            #expect(line.lit == nil)
        }
    }

    // ADR 0011 D410
    @Test func anOlderCallIsFoundWithTheLineBeforeIt() async throws {
        try await withDesk { desk in
            let call = try desk.hold(
                "Paper", at: Self.at(1, 10, 0), with: "Marta",
                lines: [
                    (true, "How thick is it?"), (false, "The matte paper is thinner."),
                    (true, "Good."),
                ])
            await desk.read()
            await desk.ask("what did Marta say about matte paper")
            let hit = try #require(desk.line.hits.first)
            #expect(desk.line.hits.count == 1)
            #expect(desk.line.search == .done)
            #expect(hit.before == "You: How thick is it?")
            desk.line.open(hit)
            await desk.line.reading?.value
            #expect(desk.line.place == .call(call))
            let focused = try #require(desk.line.focused)
            #expect(focused.turns.contains { hit.spot == .turn(call, $0.id) })
        }
    }

    // ADR 0011 D410
    @Test func everyWordIsLookedForInTheWholeHistory() async throws {
        try await withDesk { desk in
            for index in 0..<(LineSearch.talksAtOnce + 20) {
                try desk.save(
                    "The harbour list, part \(index).",
                    at: Self.at(1, 12, 0).addingTimeInterval(Double(-index) * 60))
            }
            try desk.save("The harbour needs a new crane.", at: Self.at(1, 1, 0))
            await desk.read()
            await desk.ask("who said the harbour needs a crane")
            #expect(desk.line.hits.map(\.text) == ["The harbour needs a new crane."])
            #expect(desk.line.search == .done)
            await desk.ask("harbour")
            #expect(desk.line.search == .full)
            #expect(desk.line.hits.count >= Brand.Line.mostFound)
        }
    }

    // ADR 0011 D410
    @Test func aQuestionAskedInAwaazIsNotOnTheLine() async throws {
        try await withDesk { desk in
            try desk.save("The harbour is quiet.", at: Self.at(6, 9, 0))
            try desk.store.save(
                TakeRecord(
                    startedAt: Self.at(6, 9, 5), durationMs: 2000, rawText: "Who said harbour?",
                    finalText: "Who said harbour?", mode: .dictate,
                    appBundleID: AppFlavor.prodBundleID, appName: "Awaaz",
                    receipt: Receipt(appName: "Awaaz", text: "Who said harbour?")),
                audioData: nil)
            await desk.read()
            #expect(desk.line.shown.talks.map(\.finalText) == ["The harbour is quiet."])
            await desk.ask("harbour")
            #expect(desk.line.hits.count == 1)
        }
    }

    // ADR 0011 D407
    @Test func aPromiseStaysOnTodaysPageUntilItIsTicked() async throws {
        try await withDesk { desk in
            try desk.save("I will send you the file tomorrow morning.", at: Self.at(5, 9, 0))
            try desk.save("I will write to the port office today.", at: Self.at(6, 9, 0))
            await desk.read()
            let line = desk.line
            #expect(line.owed.map(\.at) == [Self.at(6, 9, 0), Self.at(5, 9, 0)])
            for promise in line.owed { line.setDone(promise, true) }
            #expect(line.owed.count == 2)
            line.leave()
            #expect(line.owed.map(\.at) == [Self.at(6, 9, 0)])
        }
    }

    // ADR 0011 D417
    @Test func theArrowsStepThroughTheDay() async throws {
        try await withDesk { desk in
            try desk.save("The first words.", at: Self.at(6, 9, 0))
            try desk.save("The last words.", at: Self.at(6, 11, 0), in: "Notes")
            await desk.read()
            let line = desk.line
            let spots = line.shown.entries.map(\.id)
            #expect(spots.count == 2)
            #expect(line.step(by: 1))
            #expect(line.lit == spots.first)
            #expect(line.scroll?.isAtOnce == true)
            #expect(line.step(by: 1))
            #expect(line.step(by: 1))
            #expect(line.lit == spots.last)
            line.go(to: .week)
            #expect(!line.step(by: 1))
        }
    }

    // ADR 0011 D403
    @Test func everyReadOfTheHistoryIsCounted() async throws {
        try await withDesk { desk in
            await desk.read()
            let before = desk.history.revision
            desk.history.reload()
            #expect(desk.history.revision > before)
        }
    }
}
