import Foundation
import Testing

@testable import AwaazRemote

extension SocketTests {
    @Suite struct ReplyTests {
        @Test func textGoesInPiecesCutOnlyBetweenCharacters() {
            let text = String(repeating: "naive caf\u{E9} \u{1F44B}\u{1F3FD} ", count: 4000)
            var reply = Reply()
            reply.append(text: text)
            var joined = ""
            for event in reply.events {
                guard case .text(let piece) = event else {
                    Issue.record("expected text, got \(event)")
                    return
                }
                #expect(piece.utf8.count <= Reply.pieceLimit)
                joined += piece
            }
            #expect(reply.events.count > 1)
            #expect(joined == text)
        }

        @Test func noTextMakesNoEvent() {
            var reply = Reply()
            reply.append(text: "")
            #expect(reply.events.isEmpty)
        }

        @Test func aLongReadArrivesWholeInOrderThroughASmallOutboxToASlowCaller() async throws {
            let count = 20_000
            let lines = (0..<count).map { index in
                MeetingLine(
                    start: Double(index), end: Double(index) + 0.5,
                    track: index.isMultiple(of: 2) ? .you : .them,
                    speaker: "Speaker \(index % 3)", speakerID: nil,
                    text: String(repeating: "word ", count: 40) + "\(index)", marks: [])
            }
            let hearing = FakeHearing { _ in
                var reply = Reply()
                for line in lines { reply.append(.meetingLine(line)) }
                return reply
            }
            let rig = try Rig(hearing: hearing, outboxLimit: 64 * 1024)
            let connection = Connection(try RemoteClient(path: rig.path, heldEvents: 4))
            connection.client.send(.meetings(.show(.last, .lines)))
            var received: [MeetingLine] = []
            while let event = try await connection.next() {
                if case .meetingLine(let line) = event {
                    received.append(line)
                    continue
                }
                #expect(event == .done)
                break
            }
            #expect(received == lines)
        }

        @Test func aReadTheSwitchForbidsIsRefusedAsOff() async throws {
            let rig = try Rig(hearing: FakeHearing(readsAllowed: false))
            let connection = try rig.connect()
            #expect(try await connection.ask(.meetings(.list(limit: 3))) == .failed(.off))
        }

        @Test func aFailedReadSendsNoDone() async throws {
            let rig = try Rig(
                hearing: FakeHearing { _ throws(TranscribeFailure) in throw .notFound })
            let connection = try rig.connect()
            #expect(
                try await connection.ask(.meetings(.show(.last, .markdown))) == .failed(.notFound))
            connection.client.send(.status)
            guard case .status = try await connection.next() else {
                Issue.record("the connection should still answer")
                return
            }
        }
    }
}
