import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0012 D69
    @Suite @MainActor struct PanelMenu {
        static let held: Duration = .seconds(8)
        static let stallLimit = HangWatchdog.stallLimit

        struct Answer: Sendable {
            let took: Duration
            let finished: ContinuousClock.Instant
            let failure: String?
            let lines: Int?
        }

        struct Answers {
            var asked = 0
            var answered = 0
            var slowest: Duration = .zero
            var failures: [String] = []
            var linesDuringTheHold: Int?
            var elapsed: Duration = .zero
        }

        static func list(_ socket: String) async throws -> RemoteMeetings.Run {
            try await RemoteMeetings.awaaz(["--socket", socket, "meetings", "list", "--limit", "5"])
        }

        static func recordingLines(in output: String) -> Int? {
            let row = output.split(separator: "\n").first { $0.contains("  recording  ") }
            return row.flatMap { row in
                row.firstMatch(of: #/  (\d+) lines?  /#).flatMap { Int($0.1) }
            }
        }

        static func ask(_ socket: String, clock: ContinuousClock) async -> Answer {
            let asked = clock.now
            do {
                let run = try await list(socket)
                let ok = run.status == 0 && !run.output.isEmpty
                return Answer(
                    took: clock.now - asked, finished: clock.now,
                    failure: ok ? nil : "exit \(run.status): \(run.errors)",
                    lines: ok ? recordingLines(in: run.output) : nil)
            } catch {
                return Answer(
                    took: clock.now - asked, finished: clock.now, failure: "\(error)", lines: nil)
            }
        }

        static func answers(socket: String, until end: ContinuousClock.Instant) async -> Answers {
            let clock = ContinuousClock()
            let start = clock.now
            return await withTaskGroup(of: Answer.self) { group in
                var answers = Answers()
                while start + .seconds(answers.asked) < end {
                    try? await Task.sleep(until: start + .seconds(answers.asked), clock: clock)
                    group.addTask { await Self.ask(socket, clock: clock) }
                    answers.asked += 1
                }
                answers.elapsed = clock.now - start
                for await answer in group {
                    answers.slowest = max(answers.slowest, answer.took)
                    if let failure = answer.failure {
                        answers.failures.append(failure)
                    } else {
                        answers.answered += 1
                    }
                    if answer.finished <= end, let lines = answer.lines {
                        answers.linesDuringTheHold = max(answers.linesDuringTheHold ?? 0, lines)
                    }
                }
                return answers
            }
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
                let id = try await MeetingLive.windowID(of: panel, in: app)
                try await app.press(.button("Awaaz Menu"), in: panel)
                let menu = try await Wait.value("the menu opened from the panel") {
                    app.statusItem?.children.first { $0.role == "AXMenu" }
                }
                let first = try await Self.list(socket)
                let before = try #require(
                    Self.recordingLines(in: first.output), "the recording in the meeting list")
                let end = ContinuousClock.now + Self.held
                let asking = Task { await Self.answers(socket: socket, until: end) }
                try? await Task.sleep(until: end, clock: .continuous)
                try menu.perform("AXCancel")
                let answers = await asking.value
                #expect(answers.failures.isEmpty, "requests failed: \(answers.failures)")
                #expect(
                    answers.asked >= Int(answers.elapsed / .seconds(1)),
                    "\(answers.asked) requests started in \(answers.elapsed), one a second")
                #expect(answers.answered == answers.asked)
                #expect(
                    answers.slowest < Self.stallLimit,
                    "the app took \(answers.slowest) to answer while its menu was open; the installed app restarts after \(Self.stallLimit)"
                )
                #expect(
                    (answers.linesDuringTheHold ?? 0) > before,
                    "the call stored no line while the menu was open: \(before), then \(String(describing: answers.linesDuringTheHold)) in answers that came during the hold"
                )
                try await Wait.until(
                    "the focus to come back once the menu is cancelled, with the panel it closed gone"
                ) {
                    MeetingLive.panelClosed(app, window: id)
                }
            }
        }
    }
}
