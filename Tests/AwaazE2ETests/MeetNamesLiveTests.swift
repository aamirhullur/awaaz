import AppKit
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

extension E2E.MeetingLive {
    @MainActor final class MeetFrames {
        static let origin = "chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/"
        private let helper: ChildProcess
        private var inputOpen = true

        init(socket: String) throws {
            helper = try ChildProcess(
                E2E.RemoteMeetings.command, [Self.origin, "--socket", socket], input: true)
        }

        func send(_ message: [String: Any]) throws {
            let body = try JSONSerialization.data(withJSONObject: message)
            let length = UInt32(body.count)
            var frame = Data((0..<4).map { UInt8(truncatingIfNeeded: length >> ($0 * 8)) })
            frame.append(body)
            try helper.write(frame)
        }

        // ADR 0013 D405
        func shown(
            _ query: AXQuery, in panel: AXElement, timeout: Duration
        ) async throws
            -> AXElement
        {
            try await Wait.value(
                "\(query), the Meet helper: \(helper.reportSoFar)", timeout: timeout
            ) {
                panel.first(query)
            }
        }

        func endInput() {
            guard inputOpen else { return }
            inputOpen = false
            try? helper.closeInput()
        }

        func close() async {
            endInput()
            _ = await helper.finished()
        }

        static var now: Double { Date.now.timeIntervalSince1970 * 1000 }
    }

    // ADR 0017 D45
    // ADR 0011 D397
    @Test func aMeetCallShowsWhoSaidEachLineLiveAndInTheSavedMeeting() async throws {
        let root = E2E.RemoteMeetings.shortRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try await withApp(
            root: root,
            arguments: { _ in
                [
                    MeetingFixture.flag, MeetingFixture.askFlag, E2EMode.heardFlag, Self.heard,
                    E2EMode.meetNamesFlag,
                ]
            }
        ) { app in
            let card = try await Wait.value("the ask card", timeout: .seconds(20)) {
                Self.window(app, holding: "meeting.ask")
            }
            try await app.press(.button("Keep"), in: card)
            try await Wait.until("the recording item") {
                Self.item(app).contains("recording a call")
            }
            let panel = try await Self.openPanel(app)
            _ = try await app.element(
                .containing(MeetingFixture.theirLines[0]), in: panel, timeout: .seconds(20))
            let before = try #require(panel.frame)
            #expect(
                panel.first(.id("meeting.people")) == nil, "no one is listed before Meet's roster")

            let socket = E2E.RemoteMeetings.socket(in: root)
            try await Wait.until("the socket", timeout: .seconds(10)) {
                FileManager.default.fileExists(atPath: socket)
            }
            let meet = try MeetFrames(socket: socket)
            defer { meet.endInput() }
            try meet.send([
                "type": "roster", "names": ["Mira Castellanos", "Odile Fenwick", "Tamsin Rook"],
                "code": "abc-defg-hij",
            ])
            try meet.send(
                ["type": "speaking", "name": "Tamsin Rook", "start": MeetFrames.now - 60_000])
            let people = try await meet.shown(
                .id("meeting.people"), in: panel, timeout: .seconds(10))
            let with = people.snapshot.text ?? ""
            #expect(
                ["Mira Castellanos", "Odile Fenwick", "Tamsin Rook"].allSatisfy(with.contains),
                "the people line: \(with)")

            // ADR 0011 D380
            try await Wait.until("the open panel grows to hold the people line") {
                guard let frame = panel.frame,
                    let top = panel.first(.id("meeting.state"))?.frame,
                    let end = panel.first(.button("End"))?.frame
                else { return false }
                let inside = frame.insetBy(dx: -1, dy: -1)
                return frame.height > before.height + 4 && inside.contains(top)
                    && inside.contains(end)
            }
            let after = try #require(panel.frame)
            #expect(
                abs(after.minY - before.minY) < 1,
                "it hangs from the same spot: \(before) then \(after)")
            try await app.screenshot(
                "meeting-meet-people", window: panel, comparesWithReference: false)

            _ = try await meet.shown(
                .containing("Tamsin Rook: "), in: panel, timeout: .seconds(20))
            let switched = MeetFrames.now
            try meet.send(["type": "stopped", "name": "Tamsin Rook", "end": switched])
            try meet.send(["type": "speaking", "name": "Odile Fenwick", "start": switched])
            _ = try await meet.shown(
                .containing("Odile Fenwick: "), in: panel, timeout: .seconds(20))
            let rows = Self.rows(panel)
            #expect(rows.contains { $0.hasPrefix("Tamsin Rook: ") }, "\(rows)")
            #expect(rows.contains { $0.hasPrefix("You: ") }, "your own lines stay You: \(rows)")
            try await app.screenshot(
                "meeting-meet-names", window: panel, comparesWithReference: false)

            let id = try await Self.windowID(of: panel, in: app)
            try await app.press(.button("End"), in: panel)
            try await Wait.until("the panel to close as the call ends") {
                Self.panelClosed(app, window: id)
            }
            let saved = try await Wait.value("the saved card", timeout: .seconds(20)) {
                Self.window(app, holding: "meeting.saved")
            }
            try await app.press(.button("Open"), in: saved)
            let window = try await app.mainWindow()
            _ = try await app.element(.containing("Tamsin Rook"), in: window, timeout: .seconds(20))
            _ = try await app.element(.containing("Odile Fenwick"), in: window)
            try await app.screenshot(
                "meeting-meet-names-saved", window: window, comparesWithReference: false)
            await meet.close()
        }
    }
}
