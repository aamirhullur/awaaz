import AwaazCore
import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite(.timeLimit(.minutes(1))) struct MeetSwitchTests {
        static let roster = MeetSignal.roster(names: ["Ada Ode", "Rin Kato"], code: "abc-defg-hij")

        @Test func turningNamesFromMeetOffClosesEveryMeetConnection() async throws {
            let rig = try Rig()
            var signals = rig.hearing.signals.makeAsyncIterator()
            let meet = try rig.connect()
            let other = try rig.connect()
            meet.client.send(.meet(Self.roster))
            #expect(await signals.next(isolation: #isolation)?.signal == Self.roster)
            rig.hearing.allowed.remove(.meetNames)
            rig.server.revoke([.meetNames])
            #expect(try await meet.ask(.status) == nil)
            #expect(await signals.next(isolation: #isolation)?.signal == .left)
            #expect(try await other.ask(.status) != nil)
            #expect(rig.hearing.asks.map(\.what) == [.meetCall])
        }

        @Test func theSwitchIsAskedOncePerMeetConnection() async throws {
            let rig = try Rig(hearing: FakeHearing(allowed: [.meetNames]))
            var signals = rig.hearing.signals.makeAsyncIterator()
            let marks: [MeetSignal] = [
                Self.roster, .muted(true), .speaking(name: "Ada Ode", start: 10),
                .stopped(name: "Ada Ode", end: 20),
            ]
            let allowed = try rig.connect()
            for mark in marks { allowed.client.send(.meet(mark)) }
            for mark in marks {
                #expect(await signals.next(isolation: #isolation)?.signal == mark)
            }
            rig.hearing.allowed = []
            let refused = try rig.connect()
            for mark in marks {
                #expect(try await refused.ask(.meet(mark)) == .failed(.off))
            }
            #expect(rig.hearing.asks.map(\.what) == [.meetCall, .meetCall])
        }

        @Test func aCheckThatComesBackAllowedAsTheSwitchTurnsOnKeepsItsCall() async throws {
            let held = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(allowed: [.meetNames], askGate: held))
            var signals = rig.hearing.signals.makeAsyncIterator()
            let connection = try rig.connect()
            connection.client.send(.meet(Self.roster))
            #expect(try await connection.ask(.status) != nil)
            rig.server.grant([.meetNames])
            #expect(try await connection.ask(.status) != nil)
            held.open()
            #expect(await signals.next(isolation: #isolation)?.signal == Self.roster)
            connection.client.send(.meet(.muted(true)))
            #expect(await signals.next(isolation: #isolation)?.signal == .muted(true))
            #expect(try await connection.ask(.status) != nil)
        }

        @Test func aCheckThatComesBackRefusedAfterTheSwitchTurnedOnIsClosed() async throws {
            let held = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(allowed: [], askGate: held))
            let connection = try rig.connect()
            connection.client.send(.meet(Self.roster))
            #expect(try await connection.ask(.status) != nil)
            rig.server.grant([.meetNames])
            #expect(try await connection.ask(.status) != nil)
            held.open()
            while try await connection.next() != nil {}
        }

        @Test func aSignalHandedOverAfterAQuickOffAndOnNeverReachesTheApp() async throws {
            let gate = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(gate: gate))
            var signals = rig.hearing.signals.makeAsyncIterator()
            let connection = try rig.connect()
            connection.client.send(.meet(Self.roster))
            connection.client.send(.meet(.speaking(name: "Ada Ode", start: 10)))
            #expect(try await connection.ask(.status) != nil)
            rig.hearing.allowed.remove(.meetNames)
            rig.server.revoke([.meetNames])
            #expect(try await connection.ask(.status) == nil)
            rig.hearing.allowed.insert(.meetNames)
            rig.server.grant([.meetNames])
            gate.open()
            #expect(await signals.next(isolation: #isolation)?.signal == Self.roster)
            #expect(await signals.next(isolation: #isolation)?.signal == .left)
        }

        @Test func forcedCheckAfterTheOff() async throws {
            let gate = FakeHearing.Gate()
            let held = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(gate: gate, askGate: held))
            var signals = rig.hearing.signals.makeAsyncIterator()
            let connection = try rig.connect()
            connection.client.send(.meet(Self.roster))
            connection.client.send(.meet(.speaking(name: "Ada Ode", start: 10)))
            #expect(try await connection.ask(.status) != nil)
            rig.hearing.allowed.remove(.meetNames)
            rig.server.revoke([.meetNames])
            #expect(try await connection.ask(.status) == nil)
            rig.hearing.allowed.insert(.meetNames)
            rig.server.grant([.meetNames])
            held.open()
            gate.open()
            #expect(await signals.next(isolation: #isolation)?.signal == Self.roster)
            #expect(await signals.next(isolation: #isolation)?.signal == .left)
        }

        @Test func turningItOnAgainBringsTheRosterAndMuteBackAtOnceAndLosesNoMark() async throws {
            let held = FakeHearing.Gate()
            let rig = try Rig(hearing: FakeHearing(allowed: [.hearFiles], askGate: held))
            var signals = rig.hearing.signals.makeAsyncIterator()
            var askings = rig.hearing.askings.makeAsyncIterator()
            let (chunks, input) = AsyncStream.makeStream(of: [UInt8].self)
            let (_, asks) = AsyncStream.makeStream(of: Void.self)
            let output = try #require(FileHandle(forWritingAtPath: "/dev/null"))
            let host = Task { [path = rig.path] in
                await MeetHost(socket: path, output: output).run(
                    MeetHostTests.Feed(chunks: chunks.makeAsyncIterator(), hungry: asks))
            }
            input.yield(
                MeetHostTests.frames(
                    #"{"type":"roster","code":"abc-defg-hij","names":["Rin Kato","Ada Ode"]}"#,
                    #"{"type":"muted","value":true}"#))
            #expect(await askings.next(isolation: #isolation)?.what == .meetCall)
            rig.hearing.allowed.insert(.meetNames)
            rig.server.grant([.meetNames])
            held.open()
            #expect(await signals.next(isolation: #isolation)?.signal == Self.roster)
            #expect(await signals.next(isolation: #isolation)?.signal == .muted(true))
            input.yield(MeetHostTests.frames(#"{"type":"speaking","name":"Ada Ode","start":30}"#))
            #expect(
                await signals.next(isolation: #isolation)?.signal
                    == .speaking(name: "Ada Ode", start: 30))
            input.yield(MeetHostTests.frames(#"{"type":"left"}"#))
            #expect(await signals.next(isolation: #isolation)?.signal == .left)
            #expect(await host.value == .done)
        }
    }
}
