import Foundation
import Testing

@testable import Awaaz

@Suite struct HistoryDayChangeTests {
    let calendar = Calendar.current

    @Test func theEarlierDayIsPreviousAndTheLaterOneNext() {
        let day = calendar.startOfDay(for: .now)
        let before = calendar.date(byAdding: .day, value: -1, to: day)!
        #expect(HistoryDayDirection(from: day, to: before) == .previous)
        #expect(HistoryDayDirection(from: before, to: day) == .next)
        #expect(HistoryDayDirection(from: day, to: day) == nil)
    }

    @Test func previousArrivesFromTheLeftAndNextFromTheRight() {
        #expect(HistoryDayDirection.previous.sign == -1)
        #expect(HistoryDayDirection.next.sign == 1)
    }

    @Test func theArrowsRecordWhichWayTheDayMoved() {
        let history = HistoryModel(profiles: ProfilesModel())
        history.showDay(offsetBy: -1)
        #expect(history.dayDirection == .previous)
        history.showDay(offsetBy: -3)
        #expect(history.dayDirection == .previous)
        history.showDay(offsetBy: 1)
        #expect(history.dayDirection == .next)
    }

    @Test func stayingOnTheDayKeepsTheLastDirection() {
        let history = HistoryModel(profiles: ProfilesModel())
        history.showDay(offsetBy: -2)
        let later = calendar.date(byAdding: .hour, value: 5, to: history.shownDay)!
        history.show(day: later, scroll: true)
        #expect(history.dayDirection == .previous)
    }

    @Test func nextAtTodayStaysOnTodayAndMovesNothing() {
        let history = HistoryModel(profiles: ProfilesModel())
        let today = history.shownDay
        history.showDay(offsetBy: -1)
        history.showDay(offsetBy: 5)
        #expect(history.shownDay == today)
        #expect(history.dayDirection == .next)
    }

    @Test(arguments: [0, 12, 40, -40] as [CGFloat])
    func aShortSwipeMovesNoDay(travel: CGFloat) {
        #expect(DaySwipe.step(forTravel: travel) == nil)
    }

    @Test func fingersMovingLeftShowTheNextDay() {
        #expect(DaySwipe.step(forTravel: -41) == 1)
        #expect(DaySwipe.step(forTravel: -300) == 1)
    }

    @Test func fingersMovingRightShowThePreviousDay() {
        #expect(DaySwipe.step(forTravel: 41) == -1)
        #expect(DaySwipe.step(forTravel: 300) == -1)
    }
}
