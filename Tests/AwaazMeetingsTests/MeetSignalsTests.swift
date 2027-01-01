import Foundation
import Testing

@testable import AwaazMeetings

@Suite struct MeetSignalsTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    @Test func turnsOpenAndCloseOncePerName() {
        var signals = MeetSignals()
        signals.speaking("Ada Ode", at: at(0))
        signals.speaking("Ada Ode", at: at(1))
        signals.speaking("Rin Kato", at: at(2))
        signals.stopped("Ada Ode", at: at(3))
        signals.stopped("Ada Ode", at: at(4))
        signals.stopped("Lee Moss", at: at(4))
        signals.speaking("Ada Ode", at: at(5))
        #expect(
            signals.turns == [
                .init(name: "Ada Ode", start: at(0), end: at(3)),
                .init(name: "Rin Kato", start: at(2)),
                .init(name: "Ada Ode", start: at(5)),
            ])
    }

    @Test func anEndBeforeItsStartIsIgnored() {
        var signals = MeetSignals()
        signals.speaking("Ada Ode", at: at(5))
        signals.stopped("Ada Ode", at: at(4))
        #expect(signals.turns == [.init(name: "Ada Ode", start: at(5))])
    }

    @Test func theRosterIsSortedWithoutRepeatsAndKeepsItsCode() {
        var signals = MeetSignals()
        signals.list(["Rin Kato", "Ada Ode", "Rin Kato"], code: "abc-defg-hij")
        signals.list(["Lee Moss"], code: nil)
        #expect(signals.roster == ["Lee Moss"])
        #expect(signals.code == "abc-defg-hij")
    }

    // ADR 0017 D44
    @Test func everyoneKeepsTheNamesThatLeftTheRosterOrOnlySpoke() {
        var signals = MeetSignals()
        signals.list(["Rin Kato", "Ada Ode"], code: nil)
        signals.list(["Ada Ode"], code: nil)
        signals.speaking("Lee Moss", at: at(1))
        var other = MeetSignals()
        other.speaking("Bo Lind", at: at(2))
        signals.merge(other)
        #expect(signals.roster == ["Ada Ode"])
        #expect(signals.everyone == ["Ada Ode", "Bo Lind", "Lee Moss", "Rin Kato"])
    }

    @Test func leavingClosesOpenTurnsAndEndsTheRecord() {
        var signals = MeetSignals()
        signals.mute(true)
        signals.speaking("Ada Ode", at: at(0))
        signals.leave(at: at(10))
        signals.speaking("Rin Kato", at: at(11))
        signals.mute(false)
        signals.list(["Lee Moss"], code: nil)
        signals.leave(at: at(12))
        #expect(signals.leftAt == at(10))
        #expect(signals.turns == [.init(name: "Ada Ode", start: at(0), end: at(10))])
        #expect(signals.muted == true)
        #expect(signals.roster.isEmpty)
    }

    @Test func turnsStopAtTheLimit() {
        var signals = MeetSignals()
        for index in 0...MeetSignals.turnLimit {
            signals.speaking("Ada Ode", at: at(Double(index)))
            signals.stopped("Ada Ode", at: at(Double(index)))
        }
        #expect(signals.turns.count == MeetSignals.turnLimit)
    }
}
