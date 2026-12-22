import AwaazCore
import AwaazStore
import CoreGraphics
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D404
@Suite struct LineGeometryTests {
    private func geometry(week: Double = 0, call: Double = 0, row: Double = 0) -> LineGeometry {
        LineGeometry(
            width: 1000, zoom: LineZoom(week: week, call: call, row: row), dayHours: 8...19,
            weekHours: 7...20, callHours: 14.5...15.25)
    }

    @Test func eachDistanceShowsItsOwnHours() {
        #expect(geometry().shown == 8...19)
        #expect(geometry(week: 1).shown == 7...20)
        let call = geometry(call: 1).shown
        #expect(abs(call.lowerBound - 14.5) < 0.0001)
        #expect(abs(call.upperBound - 15.25) < 0.0001)
    }

    @Test(arguments: stride(from: 0.0, through: 1, by: 0.05).map { $0 })
    func theCallStaysInSightOnTheWayIn(_ call: Double) {
        let shown = geometry(call: call).shown
        #expect(shown.lowerBound <= 14.5 + 0.0001)
        #expect(shown.upperBound >= 15.25 - 0.0001)
    }

    @Test func movingCloserNeverStepsBack() {
        let widths = stride(from: 0.0, through: 1, by: 0.02).map { call in
            let shown = geometry(call: call).shown
            return shown.upperBound - shown.lowerBound
        }
        #expect(zip(widths, widths.dropFirst()).allSatisfy { $0 > $1 })
    }

    @Test(arguments: [0.0, 0.4, 1])
    func aPointReadsBackAsItsHour(_ call: Double) {
        let geometry = geometry(call: call)
        for hour in [14.6, 14.9, 15.2] {
            #expect(abs(geometry.hour(at: geometry.x(hour)) - hour) < 0.0001)
        }
    }

    @Test func hoursGrowToHoldTheDay() {
        #expect(LineGeometry.hours(of: []) == 8...19)
        #expect(LineGeometry.hours(of: [6.4, 12]) == 6...19)
        #expect(LineGeometry.hours(of: [23.2]) == 8...24)
    }

    @Test func theWeeksRowsAreFoundByTheirHeight() {
        let geometry = geometry(week: 1)
        for row in 0..<5 {
            let middle = geometry.rowTop(row) + geometry.rowHeight / 2
            #expect(geometry.weekRow(at: middle, of: 5) == row)
        }
        #expect(geometry.weekRow(at: -20, of: 5) == 0)
        #expect(geometry.weekRow(at: 9000, of: 5) == 4)
    }

    @Test func aCallsBoxOpensUntilItHoldsEveryLane() {
        let geometry = geometry(call: 1)
        let closed = geometry.callEdges(base: 88, people: 3, near: 0)
        let half = geometry.callEdges(base: 88, people: 3, near: 0.5)
        let open = geometry.callEdges(base: 88, people: 3, near: 1)
        #expect(closed.lowerBound < 88 && closed.upperBound > 88)
        #expect(half.lowerBound < closed.lowerBound)
        #expect(open.lowerBound < LineGeometry.lane(0))
        #expect(open.upperBound > LineGeometry.lane(2))
    }

    // ADR 0011 D419
    @Test func theSideStaysInSightWhileThePageMoves() {
        func drop(_ scrolled: CGFloat, side: CGFloat = 300) -> CGFloat {
            LineGeometry.sideDrop(
                height: side, in: CGRect(x: 0, y: scrolled, width: 270, height: 520))
        }
        #expect(LineGeometry.sideDrop(height: 300, in: nil) == 0)
        #expect(drop(-120) == 0)
        #expect(drop(100) == 100 + Brand.Line.headTop)
        let long: CGFloat = 700
        #expect(drop(100, side: long) == 0)
        let end = long + drop(900, side: long) - 900
        #expect(end == 520 - Brand.Line.pageBottom)
    }

    @Test func aDayOfTheWeekIsDrawnOnlyWhereItFitsAboveTheHours() {
        let week = LineGeometry.weekHeight(days: 7)
        for row in 0..<7 { #expect(geometry(week: 1).room(forRow: row, height: week) == 1) }
        #expect(geometry(week: 0.5, row: 1).room(forRow: 3, height: 200) == 0)
        #expect(geometry().room(forRow: 1, height: 172) == 1)
    }
}

// ADR 0011 D405
@Suite struct LineDayTests {
    let midnight = Date(timeIntervalSinceReferenceDate: 0)

    private func take(_ minute: Int, _ app: String, landed: Bool = true) -> HistoryRow {
        HistoryRow(
            TakeRecord(
                startedAt: midnight.addingTimeInterval(Double(minute) * 60), durationMs: 4000,
                rawText: "At \(minute).", finalText: "At \(minute).", mode: .dictate, appName: app,
                receipt: landed ? Receipt(appName: app, text: "At \(minute).") : nil))
    }

    private func call(from start: Int, to end: Int) -> LineCall {
        LineCall(
            MeetingConversation(
                MeetingTranscript(
                    meeting: MeetingRecord(
                        startedAt: midnight.addingTimeInterval(Double(start) * 60),
                        endedAt: midnight.addingTimeInterval(Double(end) * 60),
                        appBundleID: nil, appName: nil, state: .ready, locale: "en_US"),
                    speakers: [], lines: [])))
    }

    private func groups(_ day: LineDay) -> [Int] {
        var counts: [Int] = []
        var isOpen = false
        for entry in day.entries {
            guard case .talk(_, let opens, let closes) = entry else {
                counts.append(0)
                continue
            }
            #expect(opens == !isOpen)
            if opens { counts.append(0) }
            counts[counts.count - 1] += 1
            isOpen = !closes
        }
        #expect(!isOpen)
        return counts.reversed()
    }

    @Test func oneLetterInFourTakesIsOneEntry() {
        let day = LineDay(
            day: midnight,
            talks: [take(9, "Mail"), take(2, "Mail"), take(5, "Mail"), take(0, "Mail")]
        )
        #expect(groups(day) == [4])
        #expect(
            day.entries.map(\.id)
                == day.talks.sorted { $0.startedAt < $1.startedAt }.map { .talk($0.id) })
    }

    @Test func anotherAppALongPauseOrAMissedTakeBeginsANewEntry() {
        let day = LineDay(
            day: midnight,
            talks: [
                take(0, "Mail"), take(2, "Notes"), take(4, "Notes"), take(30, "Notes"),
                take(31, "Notes", landed: false), take(32, "Notes"),
            ])
        #expect(groups(day) == [1, 2, 1, 1, 1])
    }

    @Test func aCallBetweenTwoTakesPartsThem() {
        let day = LineDay(
            day: midnight, talks: [take(0, "Mail"), take(12, "Mail")],
            calls: [call(from: 2, to: 10)])
        #expect(groups(day) == [1, 0, 1])
    }
}

// ADR 0011 D410
@Suite struct LineFinderTests {
    @Test func aSpokenQuestionFindsWhatWasSaid() {
        let finder = LineFinder("What did Tom say about signing?")
        #expect(finder.words == ["tom", "signing"])
        #expect(finder.matches("I can take the signing work this week.", by: "Tom"))
        #expect(finder.matches("Who signed it?", by: "Tom"))
        #expect(!finder.matches("I can take the signing work this week.", by: "Priya"))
        #expect(!finder.matches("The pictures are old.", by: "Tom"))
    }

    @Test func aNameAloneAsksForTalkAboutThePersonNotEveryLineTheySaid() {
        let finder = LineFinder("Marta")
        #expect(finder.matches("Marta says the matte paper folds better.", by: "You"))
        #expect(!finder.matches("I have three papers here.", by: "Marta"))
    }

    @Test func accentsAndCaseDoNotMatter() {
        #expect(LineFinder("CAF\u{C9}").matches("Meet me at the cafe.", by: nil))
    }

    @Test func onlySmallWordsAreSearchedAsTheyAre() {
        #expect(LineFinder("what about you").words == ["what", "about", "you"])
    }

    @Test func theStoreIsAskedForWhatItCanHold() {
        #expect(LineFinder("when does the beta go out").sought == ["beta", "go", "out"])
        #expect(LineFinder("what did you say about signing").sought == ["sign"])
        #expect(LineFinder("Speaker 3 and the papers").sought == ["paper"])
    }
}

// ADR 0011 D409
@Suite struct LineHeadlineTests {
    @Test func theWaitIsToldTheWayPeopleSayIt() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        #expect(LineModel.soon(now.addingTimeInterval(30), from: now) == "in a minute")
        #expect(LineModel.soon(now.addingTimeInterval(12 * 60), from: now) == "in 12 minutes")
        #expect(LineModel.soon(now.addingTimeInterval(80 * 60), from: now).hasPrefix("at "))
    }

    @Test func theDayIsCounted() {
        #expect(LineModel.count(calls: 0, takes: 0) == nil)
        #expect(LineModel.count(calls: 1, takes: 0) == "1 call.")
        #expect(LineModel.count(calls: 2, takes: 1) == "2 calls and 1 thing you dictated.")
    }

    @Test func aWeekIsNamedByItsEnds() throws {
        let calendar = Calendar.current
        func day(_ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        }
        let inside = LineCrumbs.weekTitle(
            from: try day(10, 5), to: try day(10, 9), calendar: calendar)
        #expect(inside.contains(" to "))
        #expect(inside.hasSuffix(try day(10, 9).formatted(.dateTime.day())))
        let across = LineCrumbs.weekTitle(
            from: try day(9, 28), to: try day(10, 2), calendar: calendar)
        #expect(across.hasSuffix(try day(10, 2).formatted(.dateTime.month(.wide).day())))
    }

    // ADR 0011 D404
    @Test func aLongTitleIsCutInTheBar() {
        #expect(LineCrumbs.short("Release planning") == "Release planning")
        let long = LineCrumbs.short(String(repeating: "Release planning, ", count: 9))
        #expect(long.count <= Brand.Line.titleCrumb)
        #expect(long.hasSuffix("..."))
    }

    // ADR 0011 D404
    @Test func theLastLaneHoldsEverybodyWhoDoesNotFit() {
        func people(_ count: Int) -> [MeetingConversation.Person] {
            (0..<count).map { .init(voice: .speaker(UUID()), name: "Speaker \($0)") }
        }
        #expect(LineLanes.named(of: people(6)).count == 6)
        #expect(LineLanes.named(of: people(9)).count == 5)
    }
}
