import AwaazCore
import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite struct MeetingsCommandTests {
        typealias Command = CommandTests.Command

        static let id = UUID(uuidString: "E2E00000-0000-4000-9000-000000000001")!
        static let meeting = MeetingInfo(
            id: id, started: Date(timeIntervalSince1970: 1_791_000_000),
            ended: Date(timeIntervalSince1970: 1_791_001_440), title: "Launch plan",
            app: "Parley", minutes: 24, state: .ready, lineCount: 2, people: ["Priya"],
            marks: [3])
        static let lines = [
            MeetingLine(
                start: 1, end: 4, track: .them, speaker: "Priya", speakerID: id,
                text: "Offline mode ships Monday.", marks: [3]),
            MeetingLine(
                start: 5, end: 7, track: .you, speaker: "You", speakerID: nil,
                text: "Then the email leads with it.", marks: []),
        ]

        static func answer(_ request: MeetingsRequest) throws(TranscribeFailure) -> Reply {
            var reply = Reply()
            switch request {
            case .list:
                reply.append(.meeting(meeting))
            case .show(.id(let asked), _) where asked != id:
                throw .notFound
            case .show(_, .markdown):
                reply.append(
                    text: "# Launch plan\n\n**Priya** (0:01): Offline mode ships Monday.\n")
            case .show(_, .lines):
                reply.append(.meeting(meeting))
                for line in lines { reply.append(.meetingLine(line)) }
            }
            return reply
        }

        func rig(allowed: Set<Access> = Set(Access.allCases)) throws -> Rig {
            try Rig(hearing: FakeHearing(allowed: allowed, answer: Self.answer))
        }

        @Test(arguments: [
            (["meetings", "list"], MeetingsRequest.list(limit: Invocation.listLimit)),
            (["meetings", "list", "--limit", "5", "--json"], .list(limit: 5)),
            (["meetings", "show", "last"], .show(.last, .markdown)),
            (["meetings", "show", "last", "--json"], .show(.last, .lines)),
            (["meetings", "show", id.uuidString.lowercased()], .show(.id(id), .markdown)),
        ])
        func meetingsParseNounThenVerb(arguments: [String], request: MeetingsRequest) throws {
            let invocation = try #require(
                Invocation.parse(arguments, directory: URL(filePath: "/tmp/")))
            #expect(invocation.action == .meetings(request))
        }

        @Test(arguments: [
            ["meetings"], ["meetings", "show"], ["meetings", "show", "yesterday"],
            ["meetings", "list", "extra"], ["meetings", "list", "--limit", "0"],
            ["meetings", "show", "last", "--limit", "2"], ["meetings", "show", "last", "--raw"],
            ["meeting", "last"], ["status", "--limit", "3"],
        ])
        func aWrongMeetingsInvocationIsUsage(arguments: [String]) {
            #expect(Invocation.parse(arguments, directory: URL(filePath: "/tmp/")) == nil)
        }

        @Test func listPrintsOneRowEachAndJSONPrintsOneArray() async throws {
            let rig = try rig()
            let run = try #require(await Command(["--socket", rig.path, "meetings", "list"]).run())
            #expect(run.status == 0)
            let when = Self.meeting.started.formatted(Answer.day)
            #expect(
                run.output
                    == "\(Self.id.uuidString)  \(when)  24 min  ready  2 lines  Launch plan\n")
            let json = try #require(
                await Command(["--socket", rig.path, "meetings", "list", "--json"]).run())
            #expect(json.status == 0)
            let decoded = try JSONDecoder().decode([MeetingInfo].self, from: Data(json.output.utf8))
            #expect(decoded == [Self.meeting])
        }

        @Test func showPrintsTheMarkdownAndJSONPrintsTheMeetingWithItsLines() async throws {
            let rig = try rig()
            let run = try #require(
                await Command(["--socket", rig.path, "meetings", "show", "last"]).run())
            #expect(run.status == 0)
            #expect(run.output == "# Launch plan\n\n**Priya** (0:01): Offline mode ships Monday.\n")
            let json = try #require(
                await Command(["--socket", rig.path, "meetings", "show", "last", "--json"]).run())
            #expect(json.status == 0)
            struct Shown: Decodable {
                let lines: [MeetingLine]
            }
            let data = Data(json.output.utf8)
            #expect(try JSONDecoder().decode(MeetingInfo.self, from: data) == Self.meeting)
            #expect(try JSONDecoder().decode(Shown.self, from: data).lines == Self.lines)
            #expect(json.output.hasSuffix("}\n"))
            #expect(json.output.dropLast().contains("\n") == false)
        }

        @Test func aMeetingTheStoreDoesNotHoldIsNamed() async throws {
            let rig = try rig()
            let other = UUID()
            let run = try #require(
                await Command(["--socket", rig.path, "meetings", "show", other.uuidString]).run())
            #expect(run.status == Outcome.failed.rawValue)
            #expect(run.output.isEmpty)
            #expect(run.errors == "Awaaz has no meeting \(other.uuidString).\n")
        }

        @Test func withTheSwitchOffTheReadIsRefusedNamingIt() async throws {
            let rig = try rig(allowed: [.hearFiles])
            let run = try #require(
                await Command(["--socket", rig.path, "meetings", "show", "last"]).run())
            #expect(run.status == Outcome.off.rawValue)
            #expect(run.output.isEmpty)
            #expect(
                run.errors
                    == "Read takes and meetings is off in Awaaz Settings, General, Other apps.\n")
        }

        @Test func withNoSocketTheCommandNamesTheSwitches() async throws {
            let folder = try Rig.makeFolder()
            defer { try? FileManager.default.removeItem(atPath: folder) }
            let run = try #require(
                await Command(["--socket", folder + "/remote.sock", "meetings", "list"]).run())
            #expect(run.status == Outcome.notRunning.rawValue)
            #expect(
                run.errors
                    == "Awaaz is not running, or every switch in its Settings, General, Other apps is off.\n"
            )
        }
    }
}
