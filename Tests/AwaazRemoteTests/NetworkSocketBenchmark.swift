import AwaazCore
import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct NetworkSocketBenchmark {
    static let sizes = [900, 1800, 3600, 14400]
    static let words = "the plan is to move the release to monday and tell the team before lunch"

    static func ms(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }

    static func say(_ name: String, _ times: [Duration]) {
        let sorted = times.map(ms).sorted()
        print(
            "BENCH \(name): median \(String(format: "%.3f", sorted[sorted.count / 2])) ms worst \(String(format: "%.3f", sorted.last ?? 0)) ms"
        )
    }

    static func rounds(_ name: String, _ count: Int = 7, _ body: () throws -> Void) rethrows {
        let clock = ContinuousClock()
        var times: [Duration] = []
        for _ in 0..<count { times.append(try clock.measure(body)) }
        say(name, times)
    }

    static func lines(_ count: Int) -> [MeetingLine] {
        let ids = (0..<5).map { _ in UUID() }
        return (0..<count).map { index in
            MeetingLine(
                start: Double(index) * 4, end: Double(index) * 4 + 3.5,
                track: index.isMultiple(of: 3) ? .you : .them, speaker: "Speaker \(index % 5)",
                speakerID: ids[index % 5], text: "\(words) \(index)", marks: [])
        }
    }

    static let info = MeetingInfo(
        id: UUID(), started: Date(timeIntervalSince1970: 1_791_000_000), ended: nil,
        title: "Call", app: "Parley", minutes: 60, state: .ready, lineCount: 1,
        people: ["Priya", "Tomas"], marks: [])

    static func rig(_ lines: [MeetingLine], text: String) throws -> Rig {
        var whole = Reply()
        whole.append(.meeting(info))
        for line in lines { whole.append(.meetingLine(line)) }
        var markdown = Reply()
        markdown.append(text: text)
        let (shown, copied) = (whole, markdown)
        return try Rig(
            hearing: FakeHearing { request in
                if case .show(_, .markdown) = request { return copied }
                return shown
            })
    }

    static func read(_ connection: Connection, _ format: MeetingFormat) async throws -> Int {
        connection.client.send(.meetings(.show(.last, format)))
        var count = 0
        while let event = try await connection.next(), event != .done { count += 1 }
        return count
    }

    @Test func stagesOfALongRead() throws {
        for count in Self.sizes {
            let events = Self.lines(count).map(Event.meetingLine)
            var sent: [[UInt8]] = []
            Self.rounds("\(count) lines, server encodes") { sent = events.map(Wire.line) }
            let bytes = Array(sent.joined())
            print("BENCH \(count) lines are \(bytes.count) bytes")
            Self.rounds("\(count) lines, LineBuffer in 16 KB reads") {
                var buffer = LineBuffer(limit: LineSocket.eventLineLimit)
                var found = 0
                for start in stride(from: 0, to: bytes.count, by: 16 * 1024) {
                    found += buffer.append(bytes[start..<min(start + 16 * 1024, bytes.count)]).count
                }
                #expect(found == count)
            }
            var answer = Answer()
            Self.rounds("\(count) lines, client decodes") {
                answer = Answer()
                for line in sent {
                    if case .success(let event) = Wire.event(from: line.dropLast()) {
                        answer.append(event)
                    }
                }
            }
            #expect(answer.lines.count == count)
            Self.rounds("\(count) lines, client writes JSON") {
                _ = Answer.jsonLine(
                    Answer.json(Answer.Shown(meeting: Self.info, lines: answer.lines)))
            }
            let lines = answer.lines
            var whole = Data()
            try Self.rounds("\(count) lines, candidate: one encoder for all") {
                whole = try JSONEncoder().encode(lines)
            }
            try Self.rounds("\(count) lines, candidate: one decode for all") {
                _ = try JSONDecoder().decode([MeetingLine].self, from: whole)
            }
        }
    }

    @Test func longLinesAndTexts() {
        for size in [1 << 20, 2 << 20, 4 << 20] {
            let bytes = [UInt8](repeating: 97, count: size - 1) + [10]
            Self.rounds("one line of \(size >> 20) MB in 16 KB reads") {
                var buffer = LineBuffer(limit: LineSocket.eventLineLimit)
                for start in stride(from: 0, to: bytes.count, by: 16 * 1024) {
                    _ = buffer.append(bytes[start..<min(start + 16 * 1024, bytes.count)])
                }
            }
        }
        for count in Self.sizes {
            let text = String(repeating: "**Priya** 0:01\n\(Self.words)\n\n", count: count)
            Self.rounds("Markdown of \(text.utf8.count) bytes cut into pieces") {
                var reply = Reply()
                reply.append(text: text)
            }
        }
    }

    @Test func aReadOverTheSocket() async throws {
        let clock = ContinuousClock()
        for count in Self.sizes {
            let text = String(repeating: "**Priya** 0:01\n\(Self.words)\n\n", count: count)
            let rig = try Self.rig(Self.lines(count), text: text)
            for format in [MeetingFormat.lines, .markdown] {
                let connection = try rig.connect()
                var times: [Duration] = []
                for _ in 0..<7 {
                    let began = clock.now
                    #expect(try await Self.read(connection, format) > 0)
                    times.append(clock.now - began)
                }
                Self.say("\(count) lines read over the socket as \(format)", times)
            }
            let slow = Connection(try RemoteClient(path: rig.path, heldEvents: 4))
            var times: [Duration] = []
            for _ in 0..<5 {
                let began = clock.now
                #expect(try await Self.read(slow, .lines) == count + 1)
                times.append(clock.now - began)
            }
            Self.say("\(count) lines read by a client holding 4 events", times)

            let path = rig.path
            let reading = Task {
                let busy = Connection(try RemoteClient(path: path))
                for _ in 0..<5 { _ = try await Self.read(busy, .lines) }
            }
            let other = try rig.connect()
            var waits: [Duration] = []
            for _ in 0..<200 {
                let began = clock.now
                _ = try await other.ask(.status)
                waits.append(clock.now - began)
            }
            try await reading.value
            Self.say("status on another connection during a \(count) line read", waits)
        }
    }

    @Test func theCommandItself() async throws {
        typealias Command = SocketTests.CommandTests.Command
        let clock = ContinuousClock()
        for count in Self.sizes {
            let text = String(repeating: "**Priya** 0:01\n\(Self.words)\n\n", count: count)
            let rig = try Self.rig(Self.lines(count), text: text)
            for arguments in [
                ["status"], ["meetings", "show", "last", "--json"], ["meetings", "show", "last"],
            ] {
                var times: [Duration] = []
                for _ in 0..<7 {
                    let began = clock.now
                    let run = try #require(
                        await Command(["--socket", rig.path] + arguments).run())
                    times.append(clock.now - began)
                    #expect(run.status == 0)
                }
                Self.say("awaaz \(arguments.joined(separator: " ")), \(count) lines", times)
            }
        }
    }

    @Test func liveUpdates() {
        for count in [500, 1000, 6000, 12000, 24000] {
            let text = Array(repeating: "words", count: count).joined(separator: " ")
            let event = Event.update(TranscriptUpdate(text: text))
            var line: [UInt8] = []
            Self.rounds("update of \(count) words, server encodes", 21) { line = Wire.line(event) }
            Self.rounds("update of \(count) words, client decodes", 21) {
                _ = Wire.event(from: line.dropLast())
            }
            Self.rounds("update of \(count) words, terminal line", 21) {
                _ = LiveLine.fitting(Printable.cleaned(text, keepingLines: false), columns: 120)
            }
            Self.rounds("update of \(count) words, candidate terminal line of the tail", 21) {
                _ = LiveLine.fitting(
                    Printable.cleaned(String(text.suffix(121)), keepingLines: false), columns: 120)
            }
        }
    }

    @Test func meetMessages() throws {
        for count in [5, 50, 500] {
            let names = (0..<count).map { "\"Person Number \($0)\"" }.joined(separator: ",")
            let roster = Array(#"{"type":"roster","code":"abc-defg-hij","names":[\#(names)]}"#.utf8)
            Self.rounds("Meet roster of \(count), helper checks", 21) {
                _ = MeetSignal(message: roster)
            }
        }
        let speaking = Array(#"{"type":"speaking","name":"Person One","start":1791000000000}"#.utf8)
        Self.rounds("1000 Meet speaking messages, helper checks") {
            for _ in 0..<1000 { _ = MeetSignal(message: speaking) }
        }
    }
}
