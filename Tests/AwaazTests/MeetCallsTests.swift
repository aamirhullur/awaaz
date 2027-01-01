import AwaazRemote
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazMeetings

@MainActor @Suite struct MeetCallsTests {
    static func at(_ milliseconds: Int) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    static func roster(_ names: [String], code: String? = "abc-defg-hij") -> MeetSignal {
        .roster(names: names, code: code)
    }

    @Test func twoTabsOnOneCallFeedOneRecord() throws {
        let calls = MeetCalls()
        calls.receive(Self.roster(["Ada Ode", "Rin Kato"]), call: 1)
        calls.receive(Self.roster(["Ada Ode", "Rin Kato", "Tomas Vel"]), call: 2)
        calls.receive(.speaking(name: "Ada Ode", start: 1000), call: 1)
        calls.receive(.speaking(name: "Ada Ode", start: 1250), call: 2)
        calls.receive(.speaking(name: "Rin Kato", start: 1500), call: 2)
        calls.receive(.stopped(name: "Ada Ode", end: 2000), call: 1)
        calls.receive(.stopped(name: "Ada Ode", end: 2250), call: 2)
        calls.receive(.speaking(name: "Rin Kato", start: 900), call: 1)
        calls.receive(.stopped(name: "Rin Kato", end: 1800), call: 2)
        let live = try #require(calls.live)
        #expect(live.roster == ["Ada Ode", "Rin Kato", "Tomas Vel"])
        #expect(
            live.turns == [
                MeetSignals.Turn(name: "Ada Ode", start: Self.at(1000), end: Self.at(2000)),
                MeetSignals.Turn(name: "Rin Kato", start: Self.at(1500), end: Self.at(1800)),
            ])
        #expect(calls.meetings.count == 1)
    }

    @Test func aPeerThatSpeaksBeforeItsRosterJoinsTheCallWhenTheRosterComes() throws {
        let calls = MeetCalls()
        calls.receive(Self.roster(["Ada Ode", "Rin Kato"]), call: 1)
        calls.receive(.speaking(name: "Ada Ode", start: 1000), call: 1)
        calls.receive(.muted(true), call: 2)
        calls.receive(.speaking(name: "Rin Kato", start: 3000), call: 2)
        calls.receive(Self.roster(["Ada Ode", "Rin Kato", "Tomas Vel"]), call: 2)
        let live = try #require(calls.live)
        #expect(calls.meetings.count == 1)
        #expect(live.muted == true)
        #expect(live.roster == ["Ada Ode", "Rin Kato", "Tomas Vel"])
        #expect(live.turns.map(\.name) == ["Ada Ode", "Rin Kato"])
    }

    @Test func theCallEndsWhenTheLastPeerLeaves() throws {
        let calls = MeetCalls()
        calls.now = { Self.at(5000) }
        calls.receive(Self.roster(["Ada Ode"]), call: 1)
        calls.receive(Self.roster(["Ada Ode"]), call: 2)
        calls.receive(.speaking(name: "Ada Ode", start: 1000), call: 1)
        calls.receive(.left, call: 1)
        #expect(
            try #require(calls.live).turns == [
                MeetSignals.Turn(name: "Ada Ode", start: Self.at(1000))
            ])
        calls.receive(.left, call: 2)
        #expect(calls.live == nil)
        #expect(
            calls.meetings.first?.signals.turns == [
                MeetSignals.Turn(name: "Ada Ode", start: Self.at(1000), end: Self.at(5000))
            ])
    }

    @Test func differentCodesStaySeparateAndALeftFromNobodyIsIgnored() {
        let calls = MeetCalls()
        calls.receive(.left, call: 7)
        #expect(calls.meetings.isEmpty)
        calls.receive(Self.roster(["Ada Ode"], code: "abc-defg-hij"), call: 1)
        calls.receive(Self.roster(["Rin Kato"], code: "xyz-wvut-srq"), call: 2)
        #expect(calls.meetings.count == 2)
        #expect(calls.live?.roster == ["Rin Kato"])
    }

    @Test func turningNamesFromMeetOffEndsEveryCallAtOnce() {
        let calls = MeetCalls()
        calls.now = { Self.at(5000) }
        calls.receive(Self.roster(["Ada Ode"], code: "abc-defg-hij"), call: 1)
        calls.receive(.speaking(name: "Ada Ode", start: 1000), call: 1)
        calls.receive(Self.roster(["Rin Kato"], code: "xyz-wvut-srq"), call: 2)
        calls.receive(.speaking(name: "Rin Kato", start: 2000), call: 2)
        calls.end()
        #expect(calls.live == nil)
        #expect(calls.meetings.allSatisfy { $0.signals.leftAt == Self.at(5000) })
        #expect(
            calls.meetings.allSatisfy { $0.signals.turns.allSatisfy { $0.end == Self.at(5000) } })
    }
}
