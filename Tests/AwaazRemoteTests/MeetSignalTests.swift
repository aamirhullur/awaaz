import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

@Suite struct MeetSignalTests {
    static func message(_ json: String) -> MeetSignal? {
        MeetSignal(message: Array(json.utf8))
    }

    @Test func everyMessageTheExtensionSendsIsRead() {
        #expect(
            Self.message(#"{"type":"roster","code":"abc-defg-hij","names":["Rin Kato","Ada Ode"]}"#)
                == .roster(names: ["Ada Ode", "Rin Kato"], code: "abc-defg-hij"))
        #expect(Self.message(#"{"type":"roster","names":[]}"#) == .roster(names: [], code: nil))
        #expect(
            Self.message(#"{"type":"speaking","name":"Ada Ode","start":1796406303411}"#)
                == .speaking(name: "Ada Ode", start: 1_796_406_303_411))
        #expect(
            Self.message(#"{"type":"stopped","name":"Ada Ode","end":1796406304213}"#)
                == .stopped(name: "Ada Ode", end: 1_796_406_304_213))
        #expect(Self.message(#"{"type":"muted","value":true}"#) == .muted(true))
        #expect(Self.message(#"{"type":"left"}"#) == .left)
        #expect(Self.message(#"{"type":"left","extra":1}"#) == .left)
    }

    @Test(arguments: [
        "", "not json", "[]", #"{"names":["Ada"]}"#, #"{"type":"chat","text":"hi"}"#,
        #"{"type":"captions"}"#, #"{"type":7}"#, #"{"type":"roster"}"#,
        #"{"type":"roster","names":"Ada"}"#, #"{"type":"roster","names":[""]}"#,
        #"{"type":"roster","names":[" Ada"]}"#, #"{"type":"roster","names":["Ada\nOde"]}"#,
        #"{"type":"roster","names":["Ada\u202eOde"]}"#, #"{"type":"roster","names":[1]}"#,
        #"{"type":"roster","names":["Ada"],"code":"abc/../x"}"#,
        #"{"type":"roster","names":["Ada"],"code":""}"#, #"{"type":"speaking","name":"Ada"}"#,
        #"{"type":"speaking","start":5}"#, #"{"type":"speaking","name":"Ada","start":-1}"#,
        #"{"type":"speaking","name":"Ada","start":"5"}"#,
        #"{"type":"speaking","name":"Ada","start":1e300}"#, #"{"type":"stopped","name":"Ada"}"#,
        #"{"type":"muted"}"#, #"{"type":"muted","value":"yes"}"#,
    ])
    func aMalformedOrUnknownMessageIsDropped(json: String) {
        #expect(Self.message(json) == nil)
    }

    @Test func overlongNamesAndRostersAreDropped() {
        let long = String(repeating: "a", count: MeetSignal.nameLimit + 1)
        #expect(Self.message(#"{"type":"speaking","name":"\#(long)","start":1}"#) == nil)
        let names = (0...MeetSignal.rosterLimit).map { "\"Person \($0)\"" }.joined(separator: ",")
        #expect(Self.message(#"{"type":"roster","names":[\#(names)]}"#) == nil)
    }

    @Test func aMeetRequestCrossesTheWireWhole() {
        let signals: [MeetSignal] = [
            .roster(names: ["Ada Ode", "Rin Kato"], code: "abc-defg-hij"),
            .roster(names: [], code: nil), .speaking(name: "Rin Kato", start: 1_796_406_303_411),
            .stopped(name: "Rin Kato", end: 1_796_406_304_213), .muted(false), .left,
        ]
        for signal in signals {
            let line = Wire.line(.meet(signal))
            #expect(Wire.request(from: line.dropLast()) == .success(.meet(signal)))
        }
        #expect(
            String(decoding: Wire.line(.meet(.muted(true))), as: UTF8.self)
                == #"{"signal":"muted","type":"meet","v":1,"value":true}"# + "\n")
    }

    @Test func aMeetLineTheServerCannotTrustIsUnreadable() {
        for line in [
            #"{"v":1,"type":"meet"}"#, #"{"v":1,"type":"meet","signal":"chat"}"#,
            #"{"v":1,"type":"meet","signal":"roster","names":["\u0007"]}"#,
        ] {
            #expect(Wire.request(from: Array(line.utf8)) == .failure(.unreadableLine))
        }
    }

    @Test func onlyUTF8IsRead() {
        let roster = #"{"type":"roster","names":["Ada Ode"]}"#
        let line = #"{"v":1,"type":"meet","signal":"roster","names":["Ada Ode"]}"#
        for encoding in [String.Encoding.utf16, .utf16LittleEndian, .utf16BigEndian, .utf32] {
            #expect(MeetSignal(message: Array(roster.data(using: encoding)!)) == nil)
            #expect(
                Wire.request(from: Array(line.data(using: encoding)!)) == .failure(.unreadableLine))
        }
        #expect(
            MeetSignal(
                message: Array(#"{"type":"roster","names":["Ada "#.utf8) + [0xFF]
                    + Array(#""]}"#.utf8)) == nil)
        #expect(Self.message(roster) == .roster(names: ["Ada Ode"], code: nil))
    }

    struct Bytes: AsyncIteratorProtocol {
        var bytes: [UInt8]
        mutating func next() async throws -> UInt8? { bytes.isEmpty ? nil : bytes.removeFirst() }
    }

    @Test func framesAreReadByTheirLittleEndianLength() async throws {
        let big = [UInt8](repeating: 0x61, count: NativeFrames<Bytes>.limit + 1)
        let input =
            MeetHost.frame(Array("one".utf8)) + MeetHost.frame([]) + MeetHost.frame(big)
            + MeetHost.frame(Array("two".utf8)) + [9, 0, 0, 0] + Array("cut".utf8)
        var frames = NativeFrames(Bytes(bytes: input))
        #expect(try await frames.next() == .message(Array("one".utf8)))
        #expect(try await frames.next() == .message([]))
        #expect(try await frames.next() == .oversized)
        #expect(try await frames.next() == .message(Array("two".utf8)))
        #expect(try await frames.next() == nil)
        #expect(MeetHost.frame([1, 2]) == [2, 0, 0, 0, 1, 2])
        #expect(MeetHost.frame([UInt8](repeating: 0, count: 0x0102)).prefix(4) == [2, 1, 0, 0])
    }
}
