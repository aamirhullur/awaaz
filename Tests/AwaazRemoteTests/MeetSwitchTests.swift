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

        @Test func turningItOnAgainBringsTheRosterAndMuteBackMidCall() async throws {
            let rig = try Rig(hearing: FakeHearing(allowed: [.hearFiles]))
            var signals = rig.hearing.signals.makeAsyncIterator()
            let (chunks, input) = AsyncStream.makeStream(of: [UInt8].self)
            let (_, asks) = AsyncStream.makeStream(of: Void.self)
            let replies = Pipe()
            let host = Task { [path = rig.path] in
                await MeetHost(socket: path, output: replies.fileHandleForWriting).run(
                    MeetHostTests.Feed(chunks: chunks.makeAsyncIterator(), hungry: asks))
            }
            input.yield(
                MeetHostTests.frames(
                    #"{"type":"roster","code":"abc-defg-hij","names":["Rin Kato","Ada Ode"]}"#,
                    #"{"type":"muted","value":true}"#))
            let refused = MeetHost.frame(Wire.line(.failed(.off)).dropLast())
            var read: [UInt8] = []
            while read.count < 2 * refused.count {
                let more = replies.fileHandleForReading.availableData
                if more.isEmpty { break }
                read += more
            }
            #expect(read == refused + refused)
            rig.hearing.allowed.insert(.meetNames)
            rig.server.grant([.meetNames])
            input.yield(MeetHostTests.frames(#"{"type":"speaking","name":"Ada Ode","start":30}"#))
            input.yield(MeetHostTests.frames(#"{"type":"speaking","name":"Rin Kato","start":40}"#))
            #expect(await signals.next(isolation: #isolation)?.signal == Self.roster)
            #expect(await signals.next(isolation: #isolation)?.signal == .muted(true))
            let speaking = await signals.next(isolation: #isolation)?.signal
            #expect(
                speaking == .speaking(name: "Ada Ode", start: 30)
                    || speaking == .speaking(name: "Rin Kato", start: 40))
            input.yield(MeetHostTests.frames(#"{"type":"left"}"#))
            #expect(await host.value == .done)
        }
    }
}
