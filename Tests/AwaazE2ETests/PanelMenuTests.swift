import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0012 D69
    @Suite @MainActor struct PanelMenu {
        static let held: Duration = .seconds(8)
        static let stallLimit: Duration = .seconds(5)

        struct Answers {
            var count = 0
            var slowest: Duration = .zero
            var failures: [String] = []
        }

        static func list(_ socket: String) async throws -> RemoteMeetings.Run {
            try await RemoteMeetings.awaaz(["--socket", socket, "meetings", "list", "--limit", "5"])
        }

        static func recordedLines(_ socket: String) async throws -> Int? {
            let run = try await list(socket)
            guard run.status == 0 else { return nil }
            let row = run.output.split(separator: "\n").first { $0.contains("  recording  ") }
            return row.flatMap { row in
                row.firstMatch(of: #/  (\d+) lines?  /#).flatMap { Int($0.1) }
            }
        }

        static func answers(socket: String, until end: ContinuousClock.Instant) async -> Answers {
            let clock = ContinuousClock()
            var answers = Answers()
            while clock.now < end {
                let asked = clock.now
                do {
                    let run = try await list(socket)
                    answers.slowest = max(answers.slowest, clock.now - asked)
                    if run.status == 0, !run.output.isEmpty {
                        answers.count += 1
                    } else {
                        answers.failures.append("exit \(run.status): \(run.errors)")
                    }
                } catch {
                    answers.failures.append("\(error)")
                }
                try? await Task.sleep(until: asked + .seconds(1), clock: clock)
            }
            return answers
        }

        @Test func thePanelsMenuHeldOpenPastTheStallLimitLeavesTheAppAnswering() async throws {
            let root = RemoteMeetings.shortRoot()
            defer { try? FileManager.default.removeItem(at: root) }
            try await withApp(
                opensWindow: false, root: root,
                arguments: { _ in [MeetingFixture.flag, E2EMode.answersOtherAppsFlag] }
            ) { app in
                let socket = RemoteMeetings.socket(in: root)
                try await Wait.until("the socket", timeout: .seconds(10)) {
                    FileManager.default.fileExists(atPath: socket)
                }
                try #require(app.statusItem).press()
                try await app.pressStatusMenuItem(MeetingMenu.recordTitle(MeetingLive.parley))
                try await Wait.until("the recording item") {
                    MeetingLive.item(app).contains("recording a call, 0 minutes")
                }
                let panel = try await MeetingLive.openPanel(app)
                try await app.press(.button("Awaaz Menu"), in: panel)
                let menu = try await Wait.value("the menu opened from the panel") {
                    app.statusItem?.children.first { $0.role == "AXMenu" }
                }
                let before = try #require(
                    try await Self.recordedLines(socket), "the recording in the meeting list")
                let end = ContinuousClock.now + Self.held
                let asking = Task { await Self.answers(socket: socket, until: end) }
                try? await Task.sleep(until: end, clock: .continuous)
                let after = try await Self.recordedLines(socket)
                try menu.perform("AXCancel")
                let answers = await asking.value
                #expect(answers.failures.isEmpty, "requests failed: \(answers.failures)")
                #expect(answers.count >= 7, "only \(answers.count) answers in \(Self.held)")
                #expect(
                    answers.slowest < Self.stallLimit,
                    "the app took \(answers.slowest) to answer while its menu was open; the installed app restarts after \(Self.stallLimit)"
                )
                #expect(
                    (after ?? 0) > before,
                    "the call stored no line while the menu was open: \(before) then \(String(describing: after))"
                )
            }
        }
    }
}
