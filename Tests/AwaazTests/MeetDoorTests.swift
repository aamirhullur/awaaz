import AwaazCore
import AwaazRemote
import AwaazTestSupport
import Darwin
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazMeetings

// ADR 0013 D354
@MainActor @Suite struct MeetDoorTests {
    final class Marker {}

    let folder = URL(filePath: NSTemporaryDirectory()).appending(
        path: "md-\(UUID().uuidString.prefix(8))")
    let defaults = TestDefaults()

    var socket: String { folder.appending(path: SocketPlace.fileName).path(percentEncoded: false) }

    // ADR 0013 D434
    func withApp(
        _ settings: Settings = Settings(), _ body: (AppState) async throws -> Void
    ) async throws {
        defer { clean() }
        let leftovers: Leftovers
        do {
            let app = AppState(
                offscreen: nil, settings: settings, defaults: defaults, storeDirectory: folder)
            leftovers = Leftovers(app, app.coordinator)
            try await body(app)
        }
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    func clean() {
        try? FileManager.default.removeItem(at: folder)
    }

    static func frame(_ json: String) -> [UInt8] {
        let bytes = Array(json.utf8)
        let length = UInt32(bytes.count)
        return (0..<4).map { UInt8(truncatingIfNeeded: length >> ($0 * 8)) } + bytes
    }

    @Test func theMeetSwitchIsOffByDefaultAndAloneOpensTheSocket() async throws {
        try await withApp { app in
            #expect(!app.settings.otherAppsMay.contains(.meetNames))
            #expect(await !AppHearing(app: app).allows(Ask(.meetCall, caller: nil)))
            let door = RemoteDoor(folder: folder, hearing: AppHearing(app: app))
            door.allowed = [.meetNames]
            await door.settled?.value
            #expect(FileManager.default.fileExists(atPath: socket))
            door.allowed = []
            await door.settled?.value
        }
    }

    @Test func withTheSwitchOffTheAppTakesNoSignalAndTurningItOffEndsTheCall() async throws {
        try await withApp { app in
            let calls = app.meetings.meet
            let hearing = AppHearing(app: app)
            hearing.meet(.roster(names: ["Ada Ode"], code: "abc-defg-hij"), call: 1)
            #expect(calls.meetings.isEmpty)
            app.settings.otherAppsMay = [.meetNames]
            hearing.meet(.roster(names: ["Ada Ode"], code: "abc-defg-hij"), call: 1)
            hearing.meet(.speaking(name: "Ada Ode", start: 1000), call: 1)
            #expect(calls.live?.turns.count == 1)
            app.settings.otherAppsMay = []
            #expect(calls.live == nil)
            #expect(calls.meetings.allSatisfy { $0.signals.turns.allSatisfy { $0.end != nil } })
            hearing.meet(.speaking(name: "Rin Kato", start: 2000), call: 1)
            #expect(calls.live == nil)
        }
    }

    @Test func theHelperHandsARosterAndSpeakingToTheMeetingWithOnlyNamesFromMeetOn() async throws {
        try await withApp(Settings(otherAppsMay: [.meetNames])) { app in
            let door = RemoteDoor(folder: folder, hearing: AppHearing(app: app))
            door.allowed = app.settings.otherAppsMay
            await door.settled?.value
            let client = try RemoteClient(path: socket)
            defer { client.close() }
            var events = client.events.makeAsyncIterator()
            let null = open("/dev/null", O_RDONLY)
            defer { close(null) }
            client.send(.transcribe(TranscribeRequest()), file: null)
            #expect(try await events.next(isolation: #isolation) == .failed(.off))
            #expect(await !AppHearing(app: app).allows(Ask(.listMeetings, caller: nil)))

            let helper = try ChildProcess(
                Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
                    .appending(path: "AwaazCommand"),
                ["chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/", "--socket", socket],
                input: true)
            try helper.write(
                Self.frame(
                    #"{"type":"roster","code":"abc-defg-hij","names":["Rin Kato","Ada Ode"]}"#)
                    + Self.frame(#"{"type":"muted","value":true}"#)
                    + Self.frame(#"{"type":"speaking","name":"Ada Ode","start":1796406303411}"#)
                    + Self.frame(#"{"type":"stopped","name":"Ada Ode","end":1796406304213}"#)
                    + Self.frame(#"{"type":"speaking","name":"Rin Kato","start":1796406305000}"#))
            let calls = app.meetings.meet
            #expect(await eventually { calls.live?.turns.count == 2 }, "\(helper.reportSoFar)")
            let live = try #require(calls.live, "\(helper.reportSoFar)")
            #expect(live.roster == ["Ada Ode", "Rin Kato"])
            #expect(live.code == "abc-defg-hij")
            #expect(live.muted == true)
            #expect(
                live.turns.first
                    == MeetSignals.Turn(
                        name: "Ada Ode", start: Date(timeIntervalSince1970: 1_796_406_303.411),
                        end: Date(timeIntervalSince1970: 1_796_406_304.213)))
            #expect(live.turns.last?.end == nil)
            try helper.write(Self.frame(#"{"type":"left"}"#))
            #expect(await eventually { calls.live == nil }, "\(helper.reportSoFar)")
            let ended = try #require(calls.meetings.first?.signals, "\(helper.reportSoFar)")
            #expect(ended.leftAt != nil)
            #expect(ended.turns.allSatisfy { $0.end != nil })
            #expect(await eventually { !helper.isRunning }, "\(helper.reportSoFar)")
            let exit = await helper.stop()
            #expect(exit.succeeded, "\(exit.report)")
            door.allowed = []
            await door.settled?.value
        }
    }
}

// ADR 0013 D421
@Suite(.scan) nonisolated struct MeetDoorScanTests {
    @Test func theMeetCodeLogsNoValues() throws {
        let meetFiles = [
            "Awaaz/Meetings/MeetCalls.swift", "AwaazMeetings/MeetSignals.swift",
            "AwaazRemote/MeetSignal.swift", "AwaazCommand/MeetHost.swift",
            "AwaazCommand/NativeFrames.swift",
        ]
        let logging = try SourceScan.count(
            Regex(#"Log\.|Logger\.|standardError"#), keeping: { $0.contains("\\(") })
        #expect(logging.filter { meetFiles.contains($0.key) }.isEmpty)
        let present = SourceScan.files()
        #expect(meetFiles.allSatisfy(present.contains))
    }

    @Test func noLogOnTheMeetPathNamesWhatItCarries() throws {
        let relay = [
            "AwaazRemote/RemoteServer.swift", "AwaazRemote/Wire.swift",
            "AwaazRemote/LineSocket.swift", "AwaazRemote/RemoteClient.swift",
            "AwaazRemote/MeetSignal.swift", "Awaaz/App/AppHearing.swift",
            "Awaaz/App/RemoteDoor.swift", "Awaaz/Meetings/MeetCalls.swift",
            "AwaazMeetings/MeetSignals.swift", "AwaazCommand/MeetHost.swift",
            "AwaazCommand/NativeFrames.swift", "AwaazCommand/main.swift",
        ]
        let carried = try Regex(
            #"\\\([^)]*(?i:name|roster|signal|code|turn|speak|meet|line|bytes|message|request|event|fields)"#
        )
        let logging = try SourceScan.count(
            Regex(#"Log\.|Logger\.|standardError|print\("#), keeping: { $0.contains(carried) })
        #expect(logging.filter { relay.contains($0.key) } == [:])
        #expect(relay.allSatisfy(SourceScan.files().contains))
    }
}
