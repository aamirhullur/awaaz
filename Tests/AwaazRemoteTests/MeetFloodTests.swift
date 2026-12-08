import AwaazRemote
import Testing

@testable import AwaazRemote

extension SocketTests {
    @Suite(.timeLimit(.minutes(1))) struct MeetFloodTests {
        static func muted(_ index: Int) -> MeetSignal { .muted(index.isMultiple(of: 2)) }

        // ADR 0013 D400
        @Test func aBurstThatDrainsLeavesTheConnectionOpenForTheNextSignal() async throws {
            let gate = FakeHearing.Gate()
            let checked = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(gate: gate, askGate: checked), meetBacklog: 4)
            var signals = rig.hearing.signals.makeAsyncIterator()
            var entered = rig.hearing.entered.makeAsyncIterator()
            let connection = try rig.connect()
            connection.client.send(.meet(Self.muted(0)))
            #expect(try await connection.ask(.status) != nil)
            checked.open()
            #expect(await entered.next(isolation: #isolation) == Self.muted(0))
            for index in 1...4 { connection.client.send(.meet(Self.muted(index))) }
            #expect(try await connection.ask(.status) != nil)
            gate.open()
            for index in 0...4 {
                #expect(await signals.next(isolation: #isolation)?.signal == Self.muted(index))
            }
            connection.client.send(.meet(.speaking(name: "Rin Kato", start: 10)))
            #expect(
                await signals.next(isolation: #isolation)?.signal
                    == .speaking(name: "Rin Kato", start: 10))
            #expect(try await connection.ask(.status) != nil)
        }

        // ADR 0013 D400
        @Test func meetSignalsWaitingAcrossConnectionsShareOneBudget() async throws {
            let gate = FakeHearing.Gate()
            let checked = FakeHearing.Gate()
            let rig = try Rig(
                hearing: FakeHearing(gate: gate, askGate: checked), meetBacklog: 4, meetBudget: 6)
            var entered = rig.hearing.entered.makeAsyncIterator()
            let first = try rig.connect()
            first.client.send(.meet(Self.muted(0)))
            #expect(try await first.ask(.status) != nil)
            checked.open()
            #expect(await entered.next(isolation: #isolation) == Self.muted(0))
            for index in 1...4 { first.client.send(.meet(Self.muted(index))) }
            #expect(try await first.ask(.status) != nil)
            let second = try rig.connect()
            second.client.send(.meet(Self.muted(0)))
            #expect(await entered.next(isolation: #isolation) == Self.muted(0))
            for index in 1...2 { second.client.send(.meet(Self.muted(index))) }
            #expect(try await second.ask(.status) != nil)
            second.client.send(.meet(.muted(true)))
            #expect(try await second.ask(.status) == nil)
            #expect(try await first.ask(.status) != nil)
            gate.open()
        }
    }
}
