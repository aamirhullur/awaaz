import Foundation
import Testing

@testable import AwaazRemote

@Suite struct WireTests {
    static let requests: [Request] = [
        .status, .cancel,
        .transcribe(TranscribeRequest()),
        .transcribe(TranscribeRequest(locale: "hi-IN", shaped: false, live: true)),
        .meetings(.list(limit: 20)), .meetings(.show(.last, .markdown)),
        .meetings(.show(.id(UUID(uuidString: "E2E00000-0000-4000-9000-000000000001")!), .lines)),
    ]

    static let events: [Event] = [
        .status(RemoteStatus(appVersion: "1.2.3", english: .preparing, takeRunning: true)),
        .update(TranscriptUpdate(text: "Hello wor")),
        .finished(
            Transcript(text: "Line one\nline \"two\"", heard: .milliseconds(1250), engine: .apple)),
        .failed(.internal), .failed(.modelsPreparing), .failed(.unsupportedLocale),
        .failed(.tooLong), .failed(.notFound), .rejected(.newerProtocol),
        .meeting(
            MeetingInfo(
                id: UUID(uuidString: "E2E00000-0000-4000-9000-000000000001")!,
                started: Date(timeIntervalSince1970: 1_791_000_000), ended: nil,
                title: "Parley call", app: "Parley", minutes: 0, state: .recording, lineCount: 0,
                people: [])),
        .meetingLine(
            MeetingLine(
                start: 1.25, end: 2.5, track: .them, speaker: "Speaker 2", speakerID: UUID(),
                text: "Line \"one\"", marks: [2])),
        .text("# Title\n\n**You** (0:01): Hi.\n"), .done,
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
        let line = String(decoding: Wire.line(.transcribe(TranscribeRequest())), as: UTF8.self)
        #expect(line == #"{"live":false,"shaped":true,"type":"transcribe","v":1}"# + "\n")
        let typed = Array(#"{"v":1,"type":"transcribe"}"#.utf8)
        #expect(Wire.request(from: typed) == .success(.transcribe(TranscribeRequest())))
    }

    @Test(arguments: [
        #"{"type":"status"}"#, #"{"v":0,"type":"status"}"#, #"{"v":"1","type":"status"}"#,
        #"{"v":1,"type":"sing"}"#, #"{"v":1,"type":"transcribe","shaped":"yes"}"#,
        #"{"v":1,"type":"update","text":"a"}"#, "[]", "",
        #"{"v":1,"type":"meetings.show","id":"yesterday"}"#,
        #"{"v":1,"type":"meetings.list","limit":0}"#, #"{"v":1,"type":"meetings.list"}"#,
    ])
    func aLineThatIsNoRequestIsUnreadable(line: String) {
        #expect(Wire.request(from: Array(line.utf8)) == .failure(.unreadableLine))
    }

    @Test func aNewerVersionIsNamedWhateverItCarries() {
        let line = Array(#"{"v":7,"shape":"unknown"}"#.utf8)
        #expect(Wire.request(from: line) == .failure(.newerProtocol))
        #expect(Wire.event(from: line) == .failure(.newerProtocol))
    }

    @Test func aFileTooLongIsNamedOnTheWire() {
        #expect(
            String(decoding: Wire.line(.failed(.tooLong)), as: UTF8.self)
                == #"{"reason":"tooLong","type":"failed","v":1}"# + "\n")
    }

    @Test func aReasonFromANewerAppReadsAsInternal() {
        let line = Array(#"{"v":1,"type":"failed","reason":"tooLoud"}"#.utf8)
        #expect(Wire.event(from: line) == .success(.failed(.internal)))
    }

    @Test func linesSplitOnNewlinesAndRefuseALongOne() {
        var buffer = LineBuffer(limit: 4)
        #expect(buffer.append(Array("ab".utf8)) == [])
        #expect(buffer.append(Array("c\nd\n".utf8)) == [.text(Array("abc".utf8)), .text([100])])
        #expect(buffer.append(Array("toolong".utf8)) == [.tooLong])
        #expect(buffer.append(Array("still\nok\n".utf8)) == [.text(Array("ok".utf8))])
    }
}
