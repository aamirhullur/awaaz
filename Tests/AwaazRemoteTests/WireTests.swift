import Foundation
import Testing

@testable import AwaazRemote

@Suite struct WireTests {
    static let requests: [Request] = [
        .status, .cancel,
        .transcribe(TranscribeRequest(path: "/a/b.m4a")),
        .transcribe(TranscribeRequest(path: "/a.wav", locale: "hi-IN", shaped: false, live: true)),
    ]

    static let events: [Event] = [
        .status(RemoteStatus(appVersion: "1.2.3", english: .preparing, takeRunning: true)),
        .update(TranscriptUpdate(committed: "Hello", tentative: " wor")),
        .finished(
            Transcript(text: "Line one\nline \"two\"", heard: .milliseconds(1250), engine: .apple)),
        .failed(.internal), .failed(.modelsPreparing), .rejected(.newerProtocol),
    ]

    func body(_ line: [UInt8]) -> ArraySlice<UInt8> {
        #expect(line.last == UInt8(ascii: "\n"))
        #expect(line.dropLast().contains(UInt8(ascii: "\n")) == false)
        return line.dropLast()
    }

    @Test(arguments: requests) func aRequestSurvivesOneLine(request: Request) {
        #expect(Wire.request(from: body(Wire.line(request))) == .success(request))
    }

    @Test(arguments: events) func anEventSurvivesOneLine(event: Event) {
        #expect(Wire.event(from: body(Wire.line(event))) == .success(event))
    }

    @Test func aLineReadsAsAPersonWouldTypeIt() {
        let line = String(
            decoding: Wire.line(.transcribe(TranscribeRequest(path: "/a/b.wav"))), as: UTF8.self)
        #expect(
            line == #"{"live":false,"path":"/a/b.wav","shaped":true,"type":"transcribe","v":1}"#
                + "\n")
        let typed = Array(#"{"v":1,"type":"transcribe","path":"/a/b.wav"}"#.utf8)
        #expect(
            Wire.request(from: typed) == .success(.transcribe(TranscribeRequest(path: "/a/b.wav"))))
    }

    @Test(arguments: [
        #"{"type":"status"}"#, #"{"v":0,"type":"status"}"#, #"{"v":"1","type":"status"}"#,
        #"{"v":1,"type":"sing"}"#, #"{"v":1,"type":"transcribe"}"#,
        #"{"v":1,"type":"transcribe","path":"relative.wav"}"#,
        #"{"v":1,"type":"update","committed":"a","tentative":"b"}"#, "[]", "",
    ])
    func aLineThatIsNoRequestIsUnreadable(line: String) {
        #expect(Wire.request(from: Array(line.utf8)) == .failure(.unreadableLine))
    }

    @Test func aNewerVersionIsNamedWhateverItCarries() {
        let line = Array(#"{"v":7,"shape":"unknown"}"#.utf8)
        #expect(Wire.request(from: line) == .failure(.newerProtocol))
        #expect(Wire.event(from: line) == .failure(.newerProtocol))
    }

    @Test func linesSplitOnNewlinesAndRefuseALongOne() {
        var buffer = LineBuffer(limit: 4)
        #expect(buffer.append(Array("ab".utf8)) == [])
        #expect(buffer.append(Array("c\nd\n".utf8)) == [.text(Array("abc".utf8)), .text([100])])
        #expect(buffer.append(Array("toolong".utf8)) == [.tooLong])
        #expect(buffer.append(Array("still\nok\n".utf8)) == [.text(Array("ok".utf8))])
    }
}
