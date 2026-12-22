import AppKit
import AwaazCore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct RealCalendar {
        nonisolated static let probe = ProcessInfo.processInfo.environment["AWAAZ_PROBE"]
        nonisolated static let sync = "Delivery check-in"

        static var out: URL { E2EEnvironment.artifacts.appending(path: "proof") }

        @discardableResult
        static func run(_ command: String) async throws -> String {
            let process = Process()
            process.executableURL = URL(filePath: "/bin/bash")
            process.arguments = ["-c", command]
            process.currentDirectoryURL = URL(filePath: try #require(probe))
            let log = out.appending(path: "commands.txt")
            process.standardError = nil
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            while process.isRunning { try await Task.sleep(for: .milliseconds(100)) }
            let said = String(
                data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
            let earlier = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            try? (earlier + "$ \(command)\n\(said ?? "")\n").write(
                to: log, atomically: true, encoding: .utf8)
            return said ?? ""
        }

        static func note(_ text: String) {
            let log = out.appending(path: "seen.txt")
            let earlier = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let time = Date.now.formatted(date: .omitted, time: .standard)
            try? (earlier + "\(time)  \(text)\n").write(to: log, atomically: true, encoding: .utf8)
        }

        static func shot(_ name: String, _ app: AppSession) async throws {
            try await app.screenshot(
                name, window: try await app.mainWindow(), comparesWithReference: false)
        }

        static func screen(_ name: String) async throws {
            try await run("screencapture -x '\(out.path(percentEncoded: false))\(name).png'")
        }

        static func next(_ app: AppSession) -> String {
            app.elements(.id("settings.calendar.next")).flatMap { $0.snapshot.texts }
                .joined(separator: " ")
        }

        static func waitNext(
            _ words: String, _ app: AppSession, timeout: Duration = .seconds(90)
        ) async throws {
            let began = ContinuousClock.now
            try await Wait.until("the next meeting to be \(words)", timeout: timeout) {
                next(app).contains(words)
            }
            note("next meeting after \(ContinuousClock.now - began): \(next(app))")
        }

        static func calendars(_ app: AppSession) -> [AXElement] {
            app.elements(.idPrefix("settings.calendar.")).filter {
                $0.first(.role("AXCheckBox")) != nil
            }
        }

        static func flip(_ name: String, _ app: AppSession) async throws {
            let row = try await Wait.value("the \(name) calendar's row") {
                calendars(app).first { row in
                    row.descendants().contains { $0.snapshot.texts.contains(name) }
                }
            }
            try #require(row.first(.role("AXCheckBox"))).press()
            note("switched \(name)")
        }

        static func answer(_ words: String) async throws {
            let asks = "com.apple.UserNotificationCenter"
            let button = try await Wait.value("the system's question", timeout: .seconds(30)) {
                NSRunningApplication.runningApplications(withBundleIdentifier: asks).lazy
                    .compactMap { app in
                        AXElement.application(app.processIdentifier).descendants().first {
                            $0.role == "AXButton"
                                && $0.snapshot.texts.contains { $0.contains(words) }
                        }
                    }.first
            }
            try await Task.sleep(for: .seconds(1))
            try await screen("the-question")
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: asks) {
                note(
                    "macOS asks: "
                        + AXElement.application(app.processIdentifier).descendants()
                        .flatMap { $0.snapshot.texts }.joined(separator: " | "))
            }
            try button.press()
        }

        static func record(_ call: String, seconds: Double, _ app: AppSession) async throws {
            try await run("mkdir -p out/call && cp out/calls/\(call)/*.wav out/call/")
            try #require(app.statusItem).press()
            try await app.pressStatusMenuItem(MeetingMenu.recordTitle(MeetingLive.parley))
            try await Wait.until("the recording item") {
                MeetingLive.item(app).contains("recording a call")
            }
            let panel = try await MeetingLive.openPanel(app)
            try await Task.sleep(for: .seconds(seconds))
            try await app.screenshot(
                "\(call)-panel", window: panel, comparesWithReference: false)
            note("panel of the \(call) call: \(MeetingLive.rows(panel))")
            let id = try await MeetingLive.windowID(of: panel, in: app)
            try await app.press(.button("End"), in: panel)
            try await Wait.until("the panel to close as the call ends", timeout: .seconds(120)) {
                MeetingLive.panelClosed(app, window: id)
            }
            try await Wait.until("the ordinary item", timeout: .seconds(60)) {
                !MeetingLive.item(app).contains("call")
            }
        }

        static func people(_ app: AppSession) -> String {
            app.elements(.id("meetings.people")).flatMap { $0.snapshot.texts }
                .joined(separator: " ")
        }

        @Test(.enabled(if: probe != nil), .timeLimit(.minutes(20)))
        func aRealAccountNamesTwoRealCalls() async throws {
            let probe = URL(filePath: try #require(Self.probe), directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: Self.out, withIntermediateDirectories: true)
            try await withApp(
                "real-calendar",
                arguments: { root in
                    [
                        MeetingFixture.flag, "--e2e-real-calendar", RecordedCall.flag,
                        probe.appending(path: "out/call").path(percentEncoded: false),
                        E2EMode.heardFlag, MeetingLive.heard, E2EMode.holdToTalkFlag,
                        E2EMode.exportFlag,
                        root.appending(path: "export").path(percentEncoded: false),
                    ]
                }
            ) { app in
                try await app.show(.settings)
                try await E2E.Settings.show("Meetings", in: app)
                _ = try await app.element(.id("settings.calendar.use"))
                try await Self.shot("1-never-asked", app)
                try await app.press(.id("settings.calendar.use"))
                try await Self.answer("Full Access")

                _ = try await app.element(.id("settings.calendar.next"), timeout: .seconds(30))
                Self.note("allowed, no account yet: \(Self.next(app))")
                try await Self.shot("2-allowed-no-account", app)

                try await app.press(.id("settings.calendar.add"))
                try await app.press(.id("settings.calendar.accounts"))
                try await Task.sleep(for: .seconds(5))
                try await Self.screen("system-settings-from-the-card")
                try await Self.shot("3-waiting-for-the-account", app)
                try await Self.run("probe/account.sh open")
                try await Self.waitNext(Self.sync, app, timeout: .seconds(180))
                try await Task.sleep(for: .seconds(2))
                try await Self.shot("4-the-account-arrived", app)
                Self.note(
                    "calendars: "
                        + Self.calendars(app).map {
                            $0.descendants().flatMap { $0.snapshot.texts }.joined(separator: ", ")
                        }.joined(separator: " / "))

                try await Self.run("ps -p \(app.pid) -o cputime=")
                try await Task.sleep(for: .seconds(20))
                try await Self.run("ps -p \(app.pid) -o cputime=")

                try await Self.run("probe/event.sh Home kitchen-1 'Kitchen plans' +1")
                try await Self.run("probe/refresh.sh")
                try await Self.waitNext("Kitchen plans", app, timeout: .seconds(180))
                try await Self.shot("5-a-new-event-by-itself", app)

                try await Self.flip("Home", app)
                try await Self.waitNext(Self.sync, app)
                try await Self.shot("6-home-switched-off", app)

                try await Self.record("group", seconds: 72, app)
                try await Meetings.open(app, holding: Self.sync, title: Self.sync)
                try await Wait.until("a question for each voice", timeout: .seconds(120)) {
                    Meetings.questions(app).count == 2
                }
                Self.note("questions: \(Meetings.questions(app)), people: \(Self.people(app))")
                try await Self.shot("7-the-group-call-asks", app)
                let tom = try #require(Meetings.questions(app).first { $0.contains("Tom Becker") })
                let question = try await app.element(
                    AXQuery.id("meetings.suggestion").with(text: .exact(tom)))
                Self.note("why: \(question.help ?? "")")
                try await app.press(AXQuery.id("meetings.suggestion").with(text: .exact(tom)))
                try await Wait.until("Tom's lines to say so") {
                    Meetings.turns(app).filter { $0.contains("Tom Becker") }.count >= 2
                }
                Self.note("turns:\n" + Meetings.turns(app).joined(separator: "\n"))
                try await Self.shot("8-one-click-names-every-line", app)

                try await app.relaunch()
                try await Meetings.open(app, holding: Self.sync, title: Self.sync)
                try await Wait.until("only the other question after a relaunch") {
                    Meetings.questions(app).count == 1 && Self.people(app).contains("Tom Becker")
                }
                try await Self.shot("9-after-a-relaunch", app)

                try await app.show(.settings)
                try await E2E.Settings.show("Meetings", in: app)
                try await Self.waitNext(Self.sync, app)
                try await Self.flip("Work", app)
                try await Self.run(
                    ". probe/env.sh; curl -s -u \"$ME:x\" -X DELETE \"$U/Home/kitchen-1.ics\"")
                try await Self.run("probe/event.sh Home tom-1 'Catch up with Tom' -1 one")
                try await Self.run("probe/refresh.sh")
                try await Self.flip("Home", app)
                try await Self.waitNext("Catch up with Tom", app, timeout: .seconds(180))
                try await Self.shot("10-work-off-one-to-one-next", app)

                try await Self.record("one", seconds: 38, app)
                try await Meetings.open(
                    app, holding: "Catch up with Tom", title: "Catch up with Tom")
                try await Wait.until("Tom named with no question", timeout: .seconds(120)) {
                    Self.people(app).contains("Tom Becker") && Meetings.questions(app).isEmpty
                }
                Self.note("people: \(Self.people(app))")
                Self.note("turns:\n" + Meetings.turns(app).joined(separator: "\n"))
                try await Self.shot("11-the-one-to-one-is-named", app)

                let calls = try await MeetingLive.exported(app)
                let kept = try JSONSerialization.data(
                    withJSONObject: calls.filter {
                        let title = ($0["meeting"] as? [String: Any])?["title"] as? String
                        return title == Self.sync || title == "Catch up with Tom"
                    }, options: [.prettyPrinted, .sortedKeys])
                try kept.write(to: Self.out.appending(path: "calls.json"))
            }
        }
    }
}
