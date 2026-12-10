import Testing

@testable import Awaaz

// ADR 0006 D46
@Suite nonisolated struct PressGivesWayTests {
    @Test func aPressWithThePanelOpenAndNoKeyWindowGivesWay() {
        #expect(OwnWindows.pressGivesWay(panelOpen: true, keyWindow: .none))
    }

    @Test func aPressWhileThePanelIsKeyGivesWay() {
        #expect(OwnWindows.pressGivesWay(panelOpen: true, keyWindow: .meetingPanel))
    }

    @Test func aPressIntoAnAwaazWindowIsReadAtOnce() {
        #expect(!OwnWindows.pressGivesWay(panelOpen: false, keyWindow: .other))
        #expect(!OwnWindows.pressGivesWay(panelOpen: true, keyWindow: .other))
    }

    @Test func aPressWithNoAwaazWindowIsReadAtOnce() {
        #expect(!OwnWindows.pressGivesWay(panelOpen: false, keyWindow: .none))
    }
}
