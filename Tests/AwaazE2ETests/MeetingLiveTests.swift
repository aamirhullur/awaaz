import Foundation
import ImageIO
import ScreenCaptureKit
import Testing
import UniformTypeIdentifiers

@testable import Awaaz

extension E2E {
    // ADR 0011 D375
    @Suite @MainActor struct MeetingLive {
        static let heard = "hello there"

        static func withCall(
            _ name: String = #function, unheard: Bool = false,
            _ body: (AppSession) async throws -> Void
        ) async throws {
            try await withApp(
                name, opensWindow: !unheard,
                arguments: { root in
                    [
                        MeetingFixture.flag, E2EMode.heardFlag, heard, E2EMode.holdToTalkFlag,
                        E2EMode.exportFlag,
                        root.appending(path: "export").path(percentEncoded: false),
                    ] + (unheard ? [MeetingFixture.unheardFlag] : [])
                }
            ) { app in
                try #require(app.statusItem).press()
                try await app.pressStatusMenuItem(MeetingMenu.recordTitle(Self.parley))
                try await Wait.until("the recording item") {
                    Self.item(app).contains("recording a call, 0 minutes")
                }
                try await body(app)
            }
        }

        static let parley = CallApp(bundleID: MeetingFixture.bundleID, name: MeetingFixture.appName)

        static func item(_ app: AppSession) -> String {
            app.statusItem?.snapshot.texts.joined(separator: " ") ?? ""
        }

        static func window(_ app: AppSession, holding id: String) -> AXElement? {
            app.windows.first { $0.first(.id(id)) != nil }
        }

        static func openPanel(_ app: AppSession) async throws -> AXElement {
            try #require(app.statusItem).press()
            return try await Wait.value("the meeting panel") {
                window(app, holding: "meeting.panel")
            }
        }

        // ADR 0011 D382
        static func openPanelOnceTheTakeIsStored(_ app: AppSession) async throws -> AXElement {
            for _ in 0..<5 {
                try #require(app.statusItem).press()
                if let panel = try? await Wait.value(
                    "the meeting panel", timeout: .seconds(1),
                    {
                        window(app, holding: "meeting.panel")
                    })
                {
                    return panel
                }
            }
            return try #require(window(app, holding: "meeting.panel"), "the panel after the take")
        }

        static func holdsTheKeys(_ app: AppSession) -> Bool {
            app.app.focusedWindow?.first(.id("meeting.panel")) != nil
        }

        static func rows(_ panel: AXElement) -> [String] {
            panel.first(.id("meeting.lines"))?.children.compactMap(\.snapshot.text) ?? []
        }

        @Test func aCallLivesInTheMenuBarFromStartToEnd() async throws {
            try await Self.withCall { app in
                #expect(Self.window(app, holding: "meeting.panel") == nil, "nothing pops up")
                try await Self.shootItem(app, "meeting-item")

                let panel = try await Self.openPanel(app)
                let opened = try #require(panel.frame)
                try await Task.sleep(for: .seconds(1))
                let rested = try #require(panel.frame)
                #expect(
                    rested.minX == opened.minX && rested.width == opened.width,
                    "the panel opens where it rests, \(opened) then \(rested)")
                try await Self.shootItem(app, "meeting-item-open")
                _ = try await app.element(.containing(MeetingFixture.theirLines[0]), in: panel)
                _ = try await app.element(.containing(MeetingFixture.yourLines[0]), in: panel)
                for control in ["Mark", "Pause", "End"] {
                    _ = try await app.element(.button(control), in: panel)
                }
                try await app.screenshot(
                    "meeting-panel", window: panel, comparesWithReference: false)

                try await app.press(.button("Mark"), in: panel)
                let tag = try await Wait.value("the mark tag") {
                    Self.window(app, holding: "meeting.marked")
                }
                #expect(
                    Self.window(app, holding: "meeting.panel") == nil, "marking closes the panel")
                #expect(tag.first(.containing("Marked at 0m")) != nil)
                #expect(Self.item(app).contains("recording a call"), "the item stays as it was")
                try await app.screenshot(
                    "meeting-marked", window: tag, comparesWithReference: false)
                try await Wait.until("the mark tag to leave", timeout: .seconds(4)) {
                    Self.window(app, holding: "meeting.marked") == nil
                }

                let marked = try await Self.openPanel(app)
                _ = try await app.element(.containing(", marked"), in: marked)
                try await app.press(.button("Pause"), in: marked)
                _ = try await app.element(.containing("Paused"), in: marked)
                try await Wait.until("the paused item") { Self.item(app).contains("call paused") }
                #expect(try await app.element(.button("Mark"), in: marked).isEnabled == false)
                try await app.screenshot(
                    "meeting-panel-paused", window: marked, comparesWithReference: false)
                try await Self.shootItem(app, "meeting-item-paused")
                try await Task.sleep(for: MeetingFixture.every + .seconds(1))
                let paused = Self.rows(marked)
                try await Task.sleep(for: MeetingFixture.every * 2)
                #expect(Self.rows(marked) == paused, "nothing is written while paused")

                try await app.press(.button("Resume"), in: marked)
                try await Wait.until("the item recording again") {
                    Self.item(app).contains("recording a call")
                }
                try await Wait.until("a new line after resuming", timeout: .seconds(10)) {
                    Self.rows(marked) != paused
                }

                try await app.press(.button("Awaaz Menu"), in: marked)
                try await Wait.until("the Awaaz menu during the call") {
                    app.statusMenuItems.contains { $0.title == "Settings..." }
                }
                try await app.pressStatusMenuItem("Settings...")
                _ = try await app.settingsPage()
                #expect(Self.item(app).contains("recording a call"), "the call goes on")

                let ending = try await Self.openPanel(app)
                try await app.press(.button("End"), in: ending)
                try await Wait.until("the ordinary item and menu") {
                    !Self.item(app).contains("call")
                        && app.statusMenuItems.contains { $0.title == "Settings..." }
                }

                try await app.relaunch()
                let call = try await Self.exportedCall(app)
                #expect((call["bookmarks"] as? [Double])?.count == 1)
            }
        }

        @Test func aTakeMidCallLandsAndStaysOutOfTheMeeting() async throws {
            try await Self.withCall { app in
                let open = try await Self.openPanel(app)
                _ = try await app.element(.containing(MeetingFixture.yourLines[0]), in: open)
                try await Wait.until("the open panel to hold the keys") { Self.holdsTheKeys(app) }
                app.keys(.press)
                try await Wait.until("the panel to close as the take begins") {
                    Self.window(app, holding: "meeting.panel") == nil && !Self.holdsTheKeys(app)
                }
                try #require(app.statusItem).press()
                try await Task.sleep(for: .milliseconds(600))
                #expect(Self.window(app, holding: "meeting.panel") == nil, "no panel mid-take")
                app.keys(.release)
                try await Wait.until("the take to land", timeout: .seconds(10)) {
                    app.landings.count == 1
                }
                #expect(app.landings.first?.localizedCaseInsensitiveContains(Self.heard) == true)
                let panel = try await Self.openPanelOnceTheTakeIsStored(app)
                _ = try await app.element(.containing("Your dictation, not kept"), in: panel)
                try await app.screenshot(
                    "meeting-panel-dictation", window: panel, comparesWithReference: false)
                try await app.press(.button("End"), in: panel)
                try await Wait.until("the ordinary item") { !Self.item(app).contains("call") }
                let call = try await Self.exportedCall(app)
                let lines = try #require(call["lines"] as? [[String: Any]])
                #expect(!lines.isEmpty)
                #expect(!lines.contains { ($0["text"] as? String)?.contains(Self.heard) == true })
            }
        }

        // ADR 0017 D25
        @Test func aCallAwaazCannotHearSaysSoInThePanelAndMenu() async throws {
            try await Self.withCall(unheard: true) { app in
                let panel = try await Self.openPanel(app)
                let line = try await app.element(
                    .id("meeting.unheard"), in: panel, timeout: .seconds(15))
                #expect(line.label == "Awaaz can't hear the call. Turn on System Audio Recording")
                try await app.screenshot(
                    "meeting-panel-unheard", window: panel, comparesWithReference: false)
                try line.press()
                let opened = MeetingFixture.openedLog(in: app.root)
                let settings = MeetingCoordinator.audioSettings.absoluteString
                try await Wait.until("the settings pane asked for from the panel") {
                    (try? String(contentsOf: opened, encoding: .utf8)) == settings + "\n"
                }
                let again = try await Self.openPanel(app)
                try await app.press(.button("Awaaz Menu"), in: again)
                try await Wait.until("the line in the Awaaz menu") {
                    app.statusMenuItems.contains { $0.title == MeetingMenu.unheardLine }
                }
                try await app.pressStatusMenuItem(MeetingMenu.audioSettingsTitle)
                try await Wait.until("the settings pane asked for from the menu") {
                    (try? String(contentsOf: opened, encoding: .utf8))
                        == settings + "\n" + settings + "\n"
                }
                #expect(Self.item(app).contains("recording a call"), "the call goes on")
            }
        }

        // ADR 0011 D378
        @Test func aSecondClickAndEscapeCloseThePanel() async throws {
            try await Self.withCall { app in
                _ = try await Self.openPanel(app)
                try #require(app.statusItem).press()
                try await Wait.until("a second click to close the panel") {
                    Self.window(app, holding: "meeting.panel") == nil
                }
                _ = try await Self.openPanel(app)
                try await app.keysToProcess([Self.escape], expecting: "Escape to close the panel") {
                    Self.window(app, holding: "meeting.panel") == nil
                }
            }
        }

        static let escape: CGKeyCode = 53

        static func shootItem(_ app: AppSession, _ name: String) async throws {
            let frame = try #require(app.statusItem?.frame)
            let image = try await SCScreenshotManager.captureImage(in: frame)
            let url = app.artifacts.appending(path: "\(name)-\(app.appearance.rawValue).png")
            let destination = try #require(
                CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }

        static func exportedCall(_ app: AppSession) async throws -> [String: Any] {
            let calls = try await exported(app).filter {
                ($0["meeting"] as? [String: Any])?["appBundleID"] as? String
                    == MeetingFixture.bundleID
            }
            #expect(calls.count == 1, "one Parley call besides the fixture meetings")
            return try #require(calls.first)
        }

        static func exported(_ app: AppSession) async throws -> [[String: Any]] {
            try await app.show(.privacy)
            let folder = app.root.appending(path: "export", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await app.press(.id("privacy.exportAll"))
            let archive = try await Wait.value("the export folder") {
                try? FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil
                ).first { $0.lastPathComponent.hasSuffix("-awaaz-export") }
            }
            let file = archive.appending(path: "meetings.json")
            return try await Wait.value("the exported meetings") {
                guard let data = try? Data(contentsOf: file) else { return nil as [[String: Any]]? }
                return try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            }
        }
    }
}
