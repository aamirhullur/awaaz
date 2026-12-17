import AppKit
import ApplicationServices
import AwaazCore
import AwaazStore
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
            _ name: String = #function, opensWindow: Bool = true, unheard: Bool = false,
            readsFocus: Bool = false, _ body: (AppSession) async throws -> Void
        ) async throws {
            try await withApp(
                name, opensWindow: opensWindow,
                arguments: { root in
                    [
                        MeetingFixture.flag, E2EMode.heardFlag, heard, E2EMode.holdToTalkFlag,
                        E2EMode.exportFlag,
                        root.appending(path: "export").path(percentEncoded: false),
                    ] + (unheard ? [MeetingFixture.unheardFlag] : [])
                        + (readsFocus ? [E2EMode.readsFocusFlag] : [])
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

        // ADR 0013 D415
        static func openPanel(_ app: AppSession) async throws -> AXElement {
            if let open = window(app, holding: "meeting.panel") { return open }
            try #require(app.statusItem).press()
            return try await Wait.value("the meeting panel") {
                window(app, holding: "meeting.panel")
            }
        }

        static func holdsTheKeys(_ app: AppSession) -> Bool {
            app.app.focusedWindow?.first(.id("meeting.panel")) != nil
        }

        // ADR 0013 D415
        static func windowID(of panel: AXElement, in app: AppSession) async throws -> CGWindowID {
            try await Wait.value("the window server's id for the open panel") {
                () -> CGWindowID? in
                guard let frame = panel.frame, let shown = Screenshot.onScreenWindows(pid: app.pid)
                else { return nil }
                let matching = shown.filter { Screenshot.matches($0.bounds, frame) }
                return matching.count == 1 ? matching[0].id : nil
            }
        }

        // ADR 0013 D415
        static func panelClosed(_ app: AppSession, window id: CGWindowID) -> Bool {
            window(app, holding: "meeting.panel") == nil
                && Screenshot.onScreenWindows(pid: app.pid)?.contains { $0.id == id } == false
                && SystemFocus.frontPID != app.pid
        }

        // ADR 0011 D377
        static func element(at point: CGPoint, in app: AppSession) -> AXElement? {
            var found: AXUIElement?
            guard
                AXUIElementCopyElementAtPosition(
                    app.app.raw, Float(point.x), Float(point.y), &found) == .success,
                let found
            else { return nil }
            return AXElement(raw: found)
        }

        static func lies(_ element: AXElement?, in panel: AXElement, at end: AXElement) -> Bool {
            var current = element
            for _ in 0..<32 {
                guard let here = current else { return false }
                if CFEqual(here.raw, panel.raw) || CFEqual(here.raw, end.raw)
                    || here.identifier == "meeting.panel"
                {
                    return true
                }
                current = here.parent
            }
            return false
        }

        // ADR 0013 D415
        static let lineTimeout: Duration = .seconds(20)

        static func rows(_ panel: AXElement) -> [String] {
            panel.first(.id("meeting.lines")).map(Self.lineElements)?.compactMap(\.text) ?? []
        }

        static func lineElements(_ lines: AXElement) -> [AXSnapshot] {
            var found: [AXSnapshot] = []
            func walk(_ element: AXElement, _ depth: Int) {
                for child in element.children {
                    let snapshot = child.snapshot
                    guard snapshot.role != "AXScrollBar", depth < 6 else { continue }
                    if snapshot.text != nil {
                        found.append(snapshot)
                    } else {
                        walk(child, depth + 1)
                    }
                }
            }
            walk(lines, 0)
            return found
        }

        // ADR 0017 D50
        // ADR 0013 D415
        @Test func aMeetingStartedByHandFromTheMenuRecordsEverythingAndEnds() async throws {
            try await withApp(
                #function,
                arguments: { root in
                    [
                        MeetingFixture.flag, E2EMode.heardFlag, Self.heard, E2EMode.holdToTalkFlag,
                        E2EMode.exportFlag,
                        root.appending(path: "export").path(percentEncoded: false),
                    ]
                }
            ) { app in
                try #require(app.statusItem).press()
                try await Wait.until("the start by hand beside the found call") {
                    app.statusMenuItems.contains {
                        $0.title == MeetingMenu.recordTitle(Self.parley)
                    }
                        && app.statusMenuItems.contains {
                            $0.title == MeetingMenu.recordTitle(.everyApp)
                        }
                }
                try await app.pressStatusMenuItem(MeetingMenu.recordTitle(.everyApp))
                try await Wait.until("the recording item") {
                    Self.item(app).contains("recording a call, 0 minutes")
                }
                let panel = try await Self.openPanel(app)
                _ = try await app.element(.containing("Meeting"), in: panel)
                _ = try await app.element(
                    .containing(MeetingFixture.theirLines[0]), in: panel,
                    timeout: Self.lineTimeout)
                try await app.screenshot(
                    "meeting-panel-by-hand", window: panel, comparesWithReference: false)
                let id = try await Self.windowID(of: panel, in: app)
                try await app.press(.button("End"), in: panel)
                try await Wait.until("the panel to close as the meeting ends") {
                    Self.panelClosed(app, window: id)
                }
                try await Wait.until("the ordinary item") { !Self.item(app).contains("call") }
                let byHand = try await Self.exported(app).filter { call in
                    let meeting = call["meeting"] as? [String: Any]
                    let lines = call["lines"] as? [[String: Any]] ?? []
                    return meeting?["appBundleID"] == nil && meeting?["appName"] == nil
                        && lines.contains {
                            ($0["text"] as? String)?.contains("Offline mode") == true
                        }
                }
                #expect(byHand.count == 1, "one meeting with no app, holding the call's lines")
            }
        }

        // ADR 0011 D398
        @Test func aMeetingStartsAndStopsFromTheMeetingsPage() async throws {
            try await withApp(
                #function,
                arguments: { root in
                    [
                        MeetingFixture.flag, E2EMode.heardFlag, Self.heard, E2EMode.holdToTalkFlag,
                        E2EMode.exportFlag,
                        root.appending(path: "export").path(percentEncoded: false),
                    ]
                }
            ) { app in
                try await app.show(.meetings)
                let record = AXQuery.id("meetings.record")
                _ = try await app.element(
                    record.with(text: .exact(MeetingMenu.recordTitle(Self.parley))))
                #expect(
                    try await app.text(.id("meetings.recordLine"))
                        == "Records Parley and your microphone")
                #expect(try await app.element(record).help == "Records Parley and your microphone")
                // ADR 0017 D50
                let byHand = AXQuery.id("meetings.recordByHand")
                _ = try await app.element(
                    byHand.with(text: .exact(MeetingMenu.recordTitle(ManualStart.everyApp))))
                #expect(
                    try await app.element(byHand).help
                        == "Records all sound on this Mac and your microphone")
                try await app.screenshot(
                    "meetings-page-record", window: try await app.mainWindow(),
                    comparesWithReference: false)
                try await app.press(record)
                _ = try await app.element(record.with(text: .exact(MeetingMenu.stopTitle)))
                try await Wait.until("the recording item") {
                    Self.item(app).contains("recording a call, 0 minutes")
                }
                _ = try await app.element(
                    AXQuery.id("meetings.recordLine").with(text: .exact("Recording Parley call")))
                let panel = try await Self.openPanel(app)
                _ = try await app.element(.containing(MeetingFixture.theirLines[0]), in: panel)
                let id = try await Self.windowID(of: panel, in: app)
                try #require(app.statusItem).press()
                try await Wait.until("the panel to close") {
                    Self.panelClosed(app, window: id)
                }
                try await app.screenshot(
                    "meetings-page-recording", window: try await app.mainWindow(),
                    comparesWithReference: false)
                try await app.press(record)
                try await Wait.until("the ordinary item") { !Self.item(app).contains("call") }
                try await Wait.until("the page offers a start again") {
                    let title = app.elements(.id("meetings.record")).first?.snapshot.text
                    return title?.hasPrefix("Record ") == true
                }
                let call = try await Self.exportedCall(app)
                let lines = call["lines"] as? [[String: Any]] ?? []
                #expect(
                    lines.contains {
                        ($0["text"] as? String)?.contains("Offline mode") == true
                    }, "the call's lines, stopped from the page")
            }
        }

        // ADR 0011 D398
        @Test func theNarrowestPageKeepsALongAppNameAndAFailedStartInside() async throws {
            try await withApp(
                #function,
                arguments: { _ in
                    [MeetingFixture.flag, MeetingFixture.frontFlag, MeetingFixture.refusedFlag]
                }
            ) { app in
                let window = try await app.mainWindow()
                try window.set("AXSize", AXValue.size(CGSize(width: 200, height: 200)))
                try await Wait.until("the window at its minimum width") {
                    guard let frame = app.mainWindowNow?.frame else { return false }
                    return abs(frame.width - Brand.Window.mainMinimumSize.width) < 2
                }
                try await app.show(.meetings)
                let byHand = AXQuery.id("meetings.recordByHand")
                _ = try await app.element(
                    byHand.with(text: .exact("Record Meeting in \(MeetingFixture.frontName)")))
                #expect(
                    try await app.element(byHand).help
                        == "Records \(MeetingFixture.frontName) and your microphone")
                let record = AXQuery.id("meetings.record")
                _ = try await app.element(
                    record.with(text: .exact(MeetingMenu.recordTitle(Self.parley))))
                try await app.press(record)
                let failure = AXQuery.id("meetings.recordFailure")
                _ = try await app.element(
                    failure.with(text: .exact("Awaaz can't use the microphone.")))
                #expect(
                    try await app.text(.id("meetings.recordLine"))
                        == "Records Parley and your microphone")
                try await VisualChecks.layout(
                    of: .meetings, in: app, screen: "minimum-meetings-start",
                    also: [byHand, failure, .id("meetings.microphoneSettings")])
                try await app.screenshot(
                    "meetings-page-narrow", window: try await app.mainWindow(),
                    comparesWithReference: false)
            }
        }

        // ADR 0011 D398
        @Test func theNarrowestPageKeepsTheTitleWholeBesideAWideAppName() async throws {
            try await withApp(
                #function, arguments: { _ in [MeetingFixture.wideFrontFlag] }
            ) { app in
                try await app.show(.meetings)
                let title = AXQuery.role("AXHeading", "Meetings")
                let record = AXQuery.id("meetings.record")
                _ = try await app.element(
                    record.with(text: .exact("Record Meeting in \(MeetingFixture.wideFrontName)")))
                let whole = try #require(try await app.element(title).frame)
                let window = try await app.mainWindow()
                try window.set("AXSize", AXValue.size(CGSize(width: 200, height: 200)))
                try await Wait.until("the window at its minimum width") {
                    guard let frame = app.mainWindowNow?.frame else { return false }
                    return abs(frame.width - Brand.Window.mainMinimumSize.width) < 2
                }
                try await VisualChecks.layout(
                    of: .meetings, in: app, screen: "minimum-meetings-wide-name")
                let narrow = try #require(try await app.element(title).frame)
                #expect(
                    narrow.width >= whole.width - 1 && narrow.height <= whole.height + 1,
                    "the title keeps its room: \(narrow.size) at 760 pt, \(whole.size) at 980 pt")
                try await app.screenshot(
                    "meetings-page-narrow-wide-name", window: try await app.mainWindow(),
                    comparesWithReference: false)
            }
        }

        // ADR 0011 D398
        @Test func aFailedStartSaysWhyUnderTheStartThatFailed() async throws {
            try await withApp(
                #function, arguments: { _ in [MeetingFixture.flag, MeetingFixture.refusedFlag] }
            ) { app in
                try await app.show(.meetings)
                let record = AXQuery.id("meetings.record")
                let byHand = AXQuery.id("meetings.recordByHand")
                _ = try await app.element(
                    record.with(text: .exact(MeetingMenu.recordTitle(Self.parley))))
                try await app.press(
                    byHand.with(text: .exact(MeetingMenu.recordTitle(ManualStart.everyApp))))
                let reason = try await app.element(
                    AXQuery.id("meetings.recordByHandFailure").with(
                        text: .exact("Awaaz can't use the microphone.")))
                #expect(
                    app.mainWindowNow?.first(.id("meetings.recordFailure")) == nil,
                    "the found call did not fail")
                let failed = try #require(try await app.element(byHand).frame)
                let found = try #require(try await app.element(record).frame)
                let under = try #require(reason.frame)
                #expect(under.minY >= failed.maxY - 1, "the reason is under the start that failed")
                #expect(
                    under.maxX <= failed.maxX + 1 || under.maxY <= found.minY + 1,
                    "the reason is not under the found call: \(under), \(failed), \(found)")
                try await VisualChecks.layout(
                    of: .meetings, in: app, screen: "meetings-start-by-hand-failed",
                    also: [byHand, .id("meetings.recordByHandFailure")])
            }
        }

        // ADR 0013 D415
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
                _ = try await app.element(
                    .containing(MeetingFixture.theirLines[0]), in: panel,
                    timeout: Self.lineTimeout)
                _ = try await app.element(
                    .containing(MeetingFixture.yourLines[0]), in: panel, timeout: Self.lineTimeout)
                for control in ["Mark", "Pause", "End"] {
                    _ = try await app.element(.button(control), in: panel)
                }
                try await app.screenshot(
                    "meeting-panel", window: panel, comparesWithReference: false)

                let marking = try await Self.windowID(of: panel, in: app)
                try await app.press(.button("Mark"), in: panel)
                try await Wait.until("marking to close the panel") {
                    Self.panelClosed(app, window: marking)
                }
                #expect(Self.item(app).contains("recording a call"), "the item stays as it was")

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
                let id = try await Self.windowID(of: ending, in: app)
                try await app.press(.button("End"), in: ending)
                try await Wait.until("the panel to close as the call ends") {
                    Self.panelClosed(app, window: id)
                }
                try await Wait.until("the ordinary item and menu") {
                    !Self.item(app).contains("call")
                        && app.statusMenuItems.contains { $0.title == "Settings..." }
                }

                try await app.relaunch()
                let call = try await Self.exportedCall(app)
                #expect((call["bookmarks"] as? [Double])?.count == 1)
            }
        }

        // ADR 0017 D14
        @Test func quittingMidCallFromThePanelsMenuKeepsTheCallEndedAfterARelaunch() async throws {
            try await Self.withCall { app in
                let panel = try await Self.openPanel(app)
                for line in [MeetingFixture.theirLines[0], MeetingFixture.yourLines[0]] {
                    _ = try await app.element(
                        .containing(line), in: panel, timeout: Self.lineTimeout)
                }
                try await app.press(.button("Awaaz Menu"), in: panel)
                try await app.pressStatusMenuItem("Quit awaaz")
                try await Wait.until("the app to quit mid-call", timeout: .seconds(10)) {
                    !app.isRunning
                }

                try await app.relaunch()
                #expect(!Self.item(app).contains("call"), "the relaunched app records nothing")
                let call = try await Self.exportedCall(app)
                let meeting = try #require(call["meeting"] as? [String: Any])
                #expect(meeting["state"] as? String == "interrupted")
                #expect(
                    meeting["endedAt"] != nil,
                    "Quit ends the call when it quits; only a call the app died in has no end")
                let texts = try #require(call["lines"] as? [[String: Any]]).compactMap {
                    $0["text"] as? String
                }
                for line in [MeetingFixture.theirLines[0], MeetingFixture.yourLines[0]] {
                    #expect(
                        texts.contains { $0.contains(line) },
                        "the line shown before Quit is kept: \(line) in \(texts)")
                }
            }
        }

        // ADR 0017 D19
        @Test func aTakeWhilePausedLandsAndTheCallStaysPausedAndQuiet() async throws {
            try await Self.withCall { app in
                let panel = try await Self.openPanel(app)
                _ = try await app.element(
                    .containing(MeetingFixture.yourLines[0]), in: panel, timeout: Self.lineTimeout)
                try await app.press(.button("Pause"), in: panel)
                _ = try await app.element(.containing("Paused"), in: panel)
                try await Wait.until("the paused item") { Self.item(app).contains("call paused") }
                try await Task.sleep(for: MeetingFixture.every + .seconds(1))
                let paused = Self.rows(panel)

                try await Wait.until("the open panel to hold the keys") { Self.holdsTheKeys(app) }
                let stored = try await Wait.value("the count of stored takes") { app.storedTakes }
                app.keys(.press)
                try await Wait.until("the panel to close as the take begins") {
                    Self.window(app, holding: "meeting.panel") == nil && !Self.holdsTheKeys(app)
                }
                try await Task.sleep(for: .seconds(2))
                app.keys(.release)
                try await Wait.until("the take to be stored", timeout: .seconds(10)) {
                    app.storedTakes == stored + 1
                }
                #expect(app.landings.count == 1)
                #expect(app.landings.first?.localizedCaseInsensitiveContains(Self.heard) == true)
                #expect(Self.item(app).contains("call paused"), "the take leaves the call paused")

                try await Task.sleep(for: MeetingFixture.every * 2)
                let reopened = try await Self.openPanel(app)
                _ = try await app.element(.containing("Paused"), in: reopened)
                #expect(
                    Self.rows(reopened) == paused,
                    "nothing is written while paused, before or after the take")

                try await app.press(.button("Resume"), in: reopened)
                try await Wait.until("a new line after resuming", timeout: .seconds(10)) {
                    Self.rows(reopened) != paused
                }
                let id = try await Self.windowID(of: reopened, in: app)
                try await app.press(.button("End"), in: reopened)
                try await Wait.until("the panel to close as the call ends") {
                    Self.panelClosed(app, window: id)
                }
                try await Wait.until("the ordinary item") { !Self.item(app).contains("call") }
                let call = try await Self.exportedCall(app)
                let lines = try #require(call["lines"] as? [[String: Any]])
                #expect(!lines.contains { ($0["text"] as? String)?.contains(Self.heard) == true })
            }
        }

        // ADR 0013 D415
        @Test func aTakeMidCallLandsAndStaysOutOfTheMeeting() async throws {
            try await Self.withCall { app in
                let open = try await Self.openPanel(app)
                _ = try await app.element(
                    .containing(MeetingFixture.yourLines[0]), in: open, timeout: Self.lineTimeout)
                try await Wait.until("the open panel to hold the keys") { Self.holdsTheKeys(app) }
                let stored = try await Wait.value("the count of stored takes") { app.storedTakes }
                app.keys(.press)
                try await Wait.until("the panel to close as the take begins") {
                    Self.window(app, holding: "meeting.panel") == nil && !Self.holdsTheKeys(app)
                }
                try #require(app.statusItem).press()
                try await Task.sleep(for: .milliseconds(600))
                #expect(Self.window(app, holding: "meeting.panel") == nil, "no panel mid-take")
                app.keys(.release)
                try await Wait.until("the take to be stored", timeout: .seconds(10)) {
                    app.storedTakes == stored + 1
                }
                let panel = try await Self.openPanel(app)
                #expect(app.landings.count == 1)
                #expect(app.landings.first?.localizedCaseInsensitiveContains(Self.heard) == true)
                _ = try await app.element(.containing("Your dictation, not kept"), in: panel)
                try await app.screenshot(
                    "meeting-panel-dictation", window: panel, comparesWithReference: false)
                let id = try await Self.windowID(of: panel, in: app)
                try await app.press(.button("End"), in: panel)
                try await Wait.until("the panel to close as the call ends") {
                    Self.panelClosed(app, window: id)
                }
                try await Wait.until("the ordinary item") { !Self.item(app).contains("call") }
                let call = try await Self.exportedCall(app)
                let lines = try #require(call["lines"] as? [[String: Any]])
                #expect(!lines.isEmpty)
                #expect(!lines.contains { ($0["text"] as? String)?.contains(Self.heard) == true })
            }
        }

        static let selected = "Move the review to Thursday"

        // ADR 0013 D416
        @Test func aTakeWithThePanelOpenGivesWayBeforeReadingTheAppInFront() async throws {
            try Skip.unlessThePersonIsAway()
            var quit: AppSession?
            var seeded = Set<UUID>()
            let pressed = Date.now
            var seen = ""
            try await FrontStandIn.inFront(field: Self.selected) {
                let standIn = try #require(SystemFocus.frontPID, "the stand-in in front")
                try await Wait.until("the stand-in's words selected in its field") {
                    Self.selection(in: standIn)
                        == Self.selected
                }
                try await Self.withCall(opensWindow: false, readsFocus: true) { app in
                    _ = try await Self.openPanel(app)
                    try await Wait.until("the open panel to hold the keys") {
                        Self.holdsTheKeys(app)
                    }
                    let focused = Self.name(of: SystemFocus.frontPID, app: app, standIn: standIn)
                    quit = app
                    seeded = Set(app.fixture.takes.map(\.id))
                    let stored = try await Wait.value("the count of stored takes") {
                        app.storedTakes
                    }
                    let timeline = FocusTimeline(app: app, standIn: standIn)
                    timeline.note("press")
                    app.keys(.press)
                    try await Wait.until("the panel to give way to the take") {
                        timeline.sample()
                        return Self.window(app, holding: "meeting.panel") == nil
                            && !Self.holdsTheKeys(app)
                    }
                    timeline.note("release")
                    app.keys(.release)
                    do {
                        // ADR 0013 D420
                        try await Wait.until("the take in the store", timeout: .seconds(10)) {
                            timeline.sample()
                            return app.storedTakes == stored + 1
                        }
                    } catch {
                        // ADR 0013 D420
                        throw E2EError(
                            "\(error); the test saw: \(timeline.lines.joined(separator: "; ")); the app wrote: \(Self.pressReads(of: app))"
                        )
                    }
                    timeline.note("stored")
                    let after = Self.name(of: SystemFocus.frontPID, app: app, standIn: standIn)
                    let field = Self.focusedField(of: standIn) == nil ? "had no" : "had its"
                    seen =
                        "while the panel held the keys, Accessibility named \(focused) as the focused app; once it gave way it named \(after), and the stand-in \(field) focused field; the test saw: \(timeline.lines.joined(separator: "; ")); the app wrote: \(Self.pressReads(of: app))"
                    let notes = Self.pressReadLines(of: app)
                    let gives = notes.firstIndex { $0.hasSuffix("press, gives way: true") }
                    let gave = notes.firstIndex { $0.hasSuffix("press, gave way") }
                    let front = notes.firstIndex { $0.contains(": front app \(standIn), after") }
                    #expect(gives != nil, "the press gives way while the panel is open; \(seen)")
                    #expect(
                        gave != nil && front != nil && gave! < front!,
                        "once the panel gave way Awaaz names the stand-in as the app in front; \(seen)"
                    )
                    #expect(
                        notes.contains { $0.hasSuffix("transcript waits for the read") },
                        "the transcript waits for the read; \(seen)")
                }
            }
            let store = try Self.store(of: try #require(quit))
            let take = try #require(
                try store.takes(since: pressed).first { !seeded.contains($0.id) })
            #expect(
                take.appBundleID == FrontStandIn.bundleID,
                "the take names the app in front; \(seen)")
        }

        // ADR 0013 D446
        @Test func escapeWhileAPressWaitsForTheKeysReadsNothingOnceAnAppComesToTheFront()
            async throws
        {
            try Skip.unlessThePersonIsAway()
            try await Self.withCall(opensWindow: false, readsFocus: true) { app in
                _ = try await Self.openPanel(app)
                try await Wait.until("the open panel to hold the keys") {
                    Self.holdsTheKeys(app)
                }
                if let front = SystemFocus.frontPID, front != app.pid {
                    try Skip.becauseAnAppIsInFront(front)
                }
                let stored = try await Wait.value("the count of stored takes") {
                    app.storedTakes
                }
                app.keys(.press, .escape, .release)
                try await Wait.until("the press read to stop: \(Self.pressReads(of: app))") {
                    Self.pressReadLines(of: app).contains {
                        $0.hasSuffix(": press read stopped, the take is over")
                    }
                }
                try await FrontStandIn.inFront(field: Self.selected) {
                    let standIn = try #require(SystemFocus.frontPID, "the stand-in in front")
                    try await Wait.until("the stand-in's words selected in its field") {
                        Self.selection(in: standIn)
                            == Self.selected
                    }
                    try await Task.sleep(for: TakeCoordinator.keysBackLimit + .seconds(1))
                    #expect(
                        Self.selection(in: standIn)
                            == Self.selected,
                        "nothing landed in the app that came to the front")
                }
                let notes = Self.pressReadLines(of: app)
                #expect(
                    !notes.contains {
                        $0.contains(": front app ") || $0.contains(": keys back")
                            || $0.contains(": read: ")
                    },
                    "the cancelled press read nothing; the app wrote: \(Self.pressReads(of: app))")
                #expect(app.storedTakes == stored, "the cancelled take stored nothing")
            }
        }

        // ADR 0013 D416
        @MainActor final class FocusTimeline {
            let app: AppSession
            let standIn: pid_t
            private(set) var lines: [String] = []
            private var last: String?

            init(app: AppSession, standIn: pid_t) {
                self.app = app
                self.standIn = standIn
            }

            func note(_ line: String) {
                lines.append("\(Int(ProcessInfo.processInfo.systemUptime * 1000)) ms \(line)")
            }

            func sample() {
                let focused = MeetingLive.name(of: SystemFocus.frontPID, app: app, standIn: standIn)
                let field = MeetingLive.focusedField(of: standIn) == nil ? "no field" : "its field"
                let now = "focused app \(focused), stand-in \(field)"
                guard now != last else { return }
                last = now
                note(now)
            }
        }

        static func pressReadLines(of app: AppSession) -> [String] {
            let text = try? String(
                contentsOf: E2EMode.pressReadLog(in: app.root), encoding: .utf8)
            return text.map { $0.split(separator: "\n").map(String.init) } ?? []
        }

        static func pressReads(of app: AppSession) -> String {
            let lines = pressReadLines(of: app)
            return lines.isEmpty ? "nothing" : lines.joined(separator: "; ")
        }

        static func selection(in pid: pid_t) -> String? {
            focusedField(of: pid)?.attribute("AXSelectedText") as? String
        }

        static func focusedField(of pid: pid_t) -> AXElement? {
            guard let value = AXElement.application(pid).attribute("AXFocusedUIElement"),
                CFGetTypeID(value) == AXUIElementGetTypeID()
            else { return nil }
            return AXElement(raw: value as! AXUIElement)
        }

        static func name(of pid: pid_t?, app: AppSession, standIn: pid_t) -> String {
            guard let pid else { return "no app" }
            if pid == app.pid { return "Awaaz" }
            if pid == standIn { return "the stand-in" }
            return "process \(pid)"
        }

        // ADR 0013 D420
        static func store(of app: AppSession) throws -> TakeStore {
            try #require(
                !app.isRunning, "the test opens the app's store only once the app has quit")
            return try TakeStore(
                directory: E2EMode.storeDirectory(in: app.root),
                custody: try E2EMode.custody(in: app.root), sweepsAudio: false)
        }

        // ADR 0017 D46
        // ADR 0013 D415
        @Test func aCallAwaazCannotHearSaysSoInThePanelAndMenu() async throws {
            try await Self.withCall(opensWindow: false, unheard: true) { app in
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
                let id = try await Self.windowID(of: again, in: app)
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
                try await Wait.until("the panel the menu closed to be gone") {
                    Self.panelClosed(app, window: id)
                }
            }
        }

        // ADR 0011 D378
        @Test(.tags(.keysToProcess)) func aSecondClickAndEscapeCloseThePanel() async throws {
            try await Self.withCall { app in
                let clicked = try await Self.openPanel(app)
                let first = try await Self.windowID(of: clicked, in: app)
                try #require(app.statusItem).press()
                try await Wait.until("a second click to close the panel") {
                    Self.panelClosed(app, window: first)
                }
                let escaped = try await Self.openPanel(app)
                let second = try await Self.windowID(of: escaped, in: app)
                try await app.keysToProcess([Self.escape], expecting: "Escape to close the panel") {
                    Self.window(app, holding: "meeting.panel") == nil
                }
                try await Wait.until("the panel Escape closed to be gone") {
                    Self.panelClosed(app, window: second)
                }
            }
        }

        // ADR 0013 D415
        @Test func openingThePanelWhileItIsOpenKeepsItOpen() async throws {
            try await Self.withCall(opensWindow: false) { app in
                let first = try await Self.openPanel(app)
                let second = try await Self.openPanel(app)
                #expect(CFEqual(first.raw, second.raw), "the same panel")
                try await Wait.until("the open panel to hold the keys") { Self.holdsTheKeys(app) }
                let still = Self.window(app, holding: "meeting.panel")
                #expect(
                    still.map { CFEqual($0.raw, first.raw) } == true,
                    "the first panel is still open after the second open")
                let id = try await Self.windowID(of: first, in: app)
                try #require(app.statusItem).press()
                try await Wait.until("a click to close the panel") {
                    Self.panelClosed(app, window: id)
                }
            }
        }

        // ADR 0011 D377
        @Test func aClosingPanelLeavesAccessibilityAsItStartsToFade() async throws {
            try await Self.withCall(opensWindow: false) { app in
                let panel = try await Self.openPanel(app)
                try await Wait.until("the open panel to hold the keys") { Self.holdsTheKeys(app) }
                let id = try await Self.windowID(of: panel, in: app)
                let end = try await app.element(.button("End"), in: panel)
                let button = try #require(end.frame)
                let spot = CGPoint(x: button.midX, y: button.midY)
                #expect(
                    Self.lies(Self.element(at: spot, in: app), in: panel, at: end),
                    "hit testing at End finds the open panel")
                try #require(app.statusItem).press()
                #expect(
                    Self.window(app, holding: "meeting.panel") == nil,
                    "no window holds the panel once the click that closes it returns")
                #expect(
                    !app.windows.contains { CFEqual($0.raw, panel.raw) },
                    "the fading panel is not among the app's windows")
                #expect(!Self.holdsTheKeys(app), "the focused window no longer holds the panel")
                #expect(
                    !Self.lies(Self.element(at: spot, in: app), in: panel, at: end),
                    "hit testing where End was finds nothing in the fading panel")
                try await Wait.until("the focus to leave Awaaz as the fade ends") {
                    Self.panelClosed(app, window: id)
                }
            }
        }

        static let escape: CGKeyCode = 53

        // ADR 0013 D415
        static func endWithAMark(_ app: AppSession) async throws -> AXElement {
            let panel = try await Self.openPanel(app)
            try await Self.lineFromThem(in: panel)
            let marking = try await Self.windowID(of: panel, in: app)
            try await app.press(.button("Mark"), in: panel)
            try await Wait.until("marking to close the panel") {
                Self.panelClosed(app, window: marking)
            }
            let ending = try await Self.openPanel(app)
            _ = try await app.element(.containing(", marked"), in: ending)
            let id = try await Self.windowID(of: ending, in: app)
            try await app.press(.button("End"), in: ending)
            try await Wait.until("the panel to close as the call ends") {
                Self.panelClosed(app, window: id)
            }
            return try await Wait.value("the saved card", timeout: .seconds(20)) {
                Self.window(app, holding: "meeting.saved")
            }
        }

        // ADR 0013 D415
        static func lineFromThem(in panel: AXElement) async throws {
            try await Wait.until("a line from them in this meeting", timeout: Self.lineTimeout) {
                MeetingFixture.theirLines.contains { panel.first(.containing($0)) != nil }
            }
        }

        static var leftOfTheMainScreen: CGPoint {
            let screen = CGDisplayBounds(CGMainDisplayID())
            return CGPoint(x: screen.minX + 40, y: screen.midY)
        }

        static var focusedElement: AXElement? {
            let system = AXElement(raw: AXUIElementCreateSystemWide())
            guard let value = system.attribute("AXFocusedUIElement"),
                CFGetTypeID(value) == AXUIElementGetTypeID()
            else { return nil }
            return AXElement(raw: value as! AXUIElement)
        }

        static func same(_ one: AXElement?, _ other: AXElement?) -> Bool {
            switch (one, other) {
            case (nil, nil): true
            case (let one?, let other?): CFEqual(one.raw, other.raw)
            default: false
            }
        }

        static func withAsk(
            _ name: String = #function, _ body: (AppSession, AXElement) async throws -> Void
        ) async throws {
            try await withApp(
                name,
                arguments: { _ in
                    [MeetingFixture.flag, MeetingFixture.askFlag, E2EMode.heardFlag, heard]
                }
            ) { app in
                let card = try await Wait.value("the ask card", timeout: .seconds(20)) {
                    Self.window(app, holding: "meeting.ask")
                }
                try await body(app, card)
            }
        }

        // ADR 0017 D56
        @Test func theAskCardKeepsTheCallAndNeverTakesTheKeys() async throws {
            try await Self.withAsk { app, card in
                let front = SystemFocus.frontPID
                let title = try await app.text(.id("meeting.ask.title"), in: card)
                #expect(title == "Keep this Google Meet call as text?")
                #expect(card.first(.containing("Later Google Meet calls are kept too")) != nil)
                #expect(app.app.focusedWindow?.first(.id("meeting.ask")) == nil)
                #expect(SystemFocus.frontPID == front, "the app in front keeps the focus")
                app.expectInBackground("while the ask card shows")
                try await app.screenshot("meeting-ask", window: card, comparesWithReference: false)
                try await app.press(.button("Keep"), in: card)
                try await Wait.until("the recording item") {
                    Self.item(app).contains("recording a call, 0 minutes")
                }
                try await Wait.until("the ask card to lift after Keep") {
                    Self.window(app, holding: "meeting.ask") == nil
                }
            }
        }

        // ADR 0011 D387
        @Test func notNowLiftsTheAskAndRecordsNothing() async throws {
            try await Self.withAsk { app, card in
                try await app.press(.id("meeting.ask.notNow"), in: card)
                try await Wait.until("the ask card to lift") {
                    Self.window(app, holding: "meeting.ask") == nil
                }
                try await Task.sleep(for: .seconds(1))
                #expect(!Self.item(app).contains("call"), "nothing records")
            }
        }

        // ADR 0011 D387
        @Test func theAskGoesAwayAfterFifteenSeconds() async throws {
            try await Self.withAsk { app, _ in
                try await Wait.until("the ask card to go", timeout: .seconds(20)) {
                    Self.window(app, holding: "meeting.ask") == nil
                }
                #expect(!Self.item(app).contains("call"), "nothing records")
            }
        }

        // ADR 0011 D386
        @Test func theSavedCardOpensTheMeetingAndNeverTakesTheKeys() async throws {
            try await Self.withCall { app in
                let front = SystemFocus.frontPID
                let card = try await Self.endWithAMark(app)
                #expect(card.first(.containing("Saved")) != nil)
                let summary = try await app.text(.id("meeting.saved.summary"), in: card)
                #expect(
                    summary.contains("Under a minute, 1 marked"), "the numbers kept: \(summary)")
                #expect(!Self.item(app).contains("call"), "the item is plain again")
                #expect(app.app.focusedWindow?.first(.id("meeting.saved")) == nil)
                #expect(SystemFocus.frontPID == front, "the app in front keeps the focus")
                app.expectInBackground("while the Saved card shows")
                let item = try #require(app.statusItem?.frame)
                let hung = try #require(card.frame)
                let screen = NSScreen.screens.first?.frame.width ?? 0
                let clamped = hung.maxX >= screen - Brand.Meeting.screenMargin - 1
                #expect(hung.minY >= item.maxY, "the card hangs under the item, \(hung) \(item)")
                #expect(
                    clamped || abs(hung.midX - item.midX) < 1,
                    "centred under the plain item, \(hung.midX) vs \(item.midX)")
                try await app.screenshot(
                    "meeting-saved", window: card, comparesWithReference: false)

                try await app.press(.button("Open"), in: card)
                let window = try await app.mainWindow()
                _ = try await app.element(.id("meetings.title"), in: window)
                _ = try await app.element(.containing(MeetingFixture.theirLines[0]), in: window)
                try await Wait.until("the card to lift once Open is pressed") {
                    Self.window(app, holding: "meeting.saved") == nil
                }
            }
        }

        // ADR 0011 D385
        @Test func realClicksOnTheSavedCardLeaveTheFocusWhereItWas() async throws {
            try Skip.unlessThePersonIsAway()
            try await Self.withCall { app in
                let back = try #require(Pointer.location)
                defer { Pointer.moveBackIfAllowed(to: back) }
                try Pointer.move(to: Self.leftOfTheMainScreen)
                // ADR 0013 D352
                let card = try await FrontStandIn.inFront {
                    let card = try await Self.endWithAMark(app)
                    let front = try #require(SystemFocus.frontPID, "an app in front")
                    #expect(front != app.pid)
                    let focused = Self.focusedElement
                    let body = try #require(card.frame)
                    try Pointer.click(at: CGPoint(x: body.minX + 60, y: body.midY))
                    try await Task.sleep(for: .milliseconds(500))
                    try Pointer.stillAllowed()
                    #expect(
                        SystemFocus.frontPID == front, "a click on the card keeps the app in front")
                    #expect(
                        Self.same(Self.focusedElement, focused), "and its focused field")
                    return card
                }
                #expect(Self.window(app, holding: "meeting.saved") != nil)
                let open = try #require(card.first(.button("Open"))?.frame)
                try Pointer.click(at: CGPoint(x: open.midX, y: open.midY))
                let window = try await app.mainWindow()
                _ = try await app.element(.id("meetings.title"), in: window)
                _ = try await app.element(.containing(MeetingFixture.theirLines[0]), in: window)
                try await Wait.until("the card to lift on the first click on Open") {
                    Self.window(app, holding: "meeting.saved") == nil
                }
            }
        }

        // ADR 0011 D385
        // ADR 0013 D415
        @Test func theSavedCardLeavesAfterEightSecondsButNotWhileThePointerIsOnIt() async throws {
            try Skip.unlessThePersonIsAway()
            try await Self.withCall { app in
                let back = try #require(Pointer.location)
                defer { Pointer.moveBackIfAllowed(to: back) }
                try Pointer.move(to: Self.leftOfTheMainScreen)
                _ = try await Self.endWithAMark(app)
                let shown = ContinuousClock.now
                try await Wait.until("the card to leave by itself", timeout: .seconds(12)) {
                    Self.window(app, holding: "meeting.saved") == nil
                }
                let held = ContinuousClock.now - shown
                try Pointer.stillAllowed()
                #expect(held > .seconds(7) && held < .seconds(10), "held \(held)")

                try await Self.recordAgain(app)
                let again = try await Self.endWithAMark(app)
                let frame = try #require(again.frame)
                let on = CGPoint(x: frame.midX, y: frame.midY)
                try Pointer.move(to: on)
                try await Task.sleep(for: .seconds(11))
                try Pointer.stillAllowed()
                let still = try #require(Pointer.location)
                try #require(
                    hypot(still.x - on.x, still.y - on.y) < 1,
                    "nobody moved the pointer off the card")
                #expect(Self.window(app, holding: "meeting.saved") != nil, "held under the pointer")
                try Pointer.move(to: Self.leftOfTheMainScreen)
                try await Wait.until("the card to leave after the pointer", timeout: .seconds(12)) {
                    Self.window(app, holding: "meeting.saved") == nil
                }
            }
        }

        // ADR 0011 D386
        @Test func clickingTheItemLiftsTheSavedCardAndRecordingAgainKeepsItGone() async throws {
            try await Self.withCall { app in
                _ = try await Self.endWithAMark(app)
                try #require(app.statusItem).press()
                let pressed = ContinuousClock.now
                try await Wait.until("the card to lift as the menu opens", timeout: .seconds(1)) {
                    Self.window(app, holding: "meeting.saved") == nil
                }
                #expect(ContinuousClock.now - pressed < .seconds(1))
                try await app.pressStatusMenuItem(MeetingMenu.recordTitle(Self.parley))
                try await Wait.until("the recording item again") {
                    Self.item(app).contains("recording a call")
                }
                #expect(Self.window(app, holding: "meeting.saved") == nil)
            }
        }

        static func recordAgain(_ app: AppSession) async throws {
            try #require(app.statusItem).press()
            try await Wait.until("the menu to lift any Saved card", timeout: .seconds(1)) {
                Self.window(app, holding: "meeting.saved") == nil
            }
            try await app.pressStatusMenuItem(MeetingMenu.recordTitle(Self.parley))
            try await Wait.until("the recording item again") {
                Self.item(app).contains("recording a call")
            }
        }

        // ADR 0011 D384
        @Test func theLinesScrollBackAndLatestFollowsAgain() async throws {
            try Skip.unlessThePersonIsAway()
            try await Self.withCall(opensWindow: false) { app in
                let panel = try await Self.openPanel(app)
                let lines = try #require(panel.first(.id("meeting.lines")))
                let bar = try await Wait.value(
                    "the lines to outgrow the panel", timeout: .seconds(60)
                ) {
                    Self.scrollBar(lines)
                }
                _ = try await app.element(
                    .containing(MeetingFixture.theirLines[2]), in: panel, timeout: .seconds(30))
                try await Wait.until("the panel to follow the newest line") {
                    Self.position(bar) > 0.99
                }
                #expect(panel.first(.id("meeting.latest")) == nil, "no Latest at the bottom")
                try await app.screenshot(
                    "meeting-panel-following", window: panel, comparesWithReference: false)

                try await Self.pause(app, panel)
                let newest = Self.rows(panel).last
                try bar.set("AXValue", 0 as NSNumber)
                let latest = try await app.element(.id("meeting.latest"), in: panel)
                try await Wait.until("the first line in view") { Self.position(bar) < 0.01 }
                let held = Self.shown(lines)
                try await app.press(.button("Resume"), in: panel)
                try await Wait.until("the item recording again") {
                    Self.item(app).contains("recording a call")
                }
                try await Task.sleep(for: MeetingFixture.every * 2 + .seconds(1))
                #expect(Self.shown(lines) == held, "new lines never move what is being read")
                #expect(Self.position(bar) < 0.01, "the panel stays at the first line")
                try await app.screenshot(
                    "meeting-panel-scrolled-up", window: panel, comparesWithReference: false)

                try latest.press()
                try await app.waitGone(.id("meeting.latest"), in: panel)
                try await Wait.until("the newest line in view") { Self.position(bar) > 0.99 }
                #expect(Self.rows(panel).last != newest, "lines came while it was scrolled up")
                let caught = Self.rows(panel).last
                try await Wait.until("another line", timeout: .seconds(10)) {
                    Self.rows(panel).last != caught
                }
                try await Wait.until("the panel to follow it") { Self.position(bar) > 0.99 }
                #expect(panel.first(.id("meeting.latest")) == nil)
                try await app.screenshot(
                    "meeting-panel-latest", window: panel, comparesWithReference: false)

                try await Self.pause(app, panel)
                let followed = Self.rows(panel).last
                try bar.set("AXValue", 0.5 as NSNumber)
                let again = try await app.element(.id("meeting.latest"), in: panel)
                try again.press()
                try await app.waitGone(.id("meeting.latest"), in: panel)
                try await Wait.until(
                    "the newest line in view with no new line", timeout: .seconds(2)
                ) {
                    Self.position(bar) > 0.99
                }
                #expect(
                    Self.rows(panel).last == followed, "Latest moved with no new line to follow")

                let id = try await Self.windowID(of: panel, in: app)
                try #require(app.statusItem).press()
                try await Wait.until("a second click to close the panel") {
                    Self.panelClosed(app, window: id)
                }
            }
        }

        // ADR 0011 D384
        static func pause(_ app: AppSession, _ panel: AXElement) async throws {
            try await app.press(.button("Pause"), in: panel)
            try await Wait.until("the paused item") { Self.item(app).contains("call paused") }
            try await Task.sleep(for: MeetingFixture.every + .seconds(1))
        }

        static func scrollBar(_ lines: AXElement) -> AXElement? {
            guard let bar = lines.attribute("AXVerticalScrollBar"),
                CFGetTypeID(bar) == AXUIElementGetTypeID()
            else { return nil }
            return AXElement(raw: bar as! AXUIElement)
        }

        static func position(_ bar: AXElement) -> Double {
            (bar.attribute("AXValue") as? NSNumber)?.doubleValue ?? -1
        }

        static func shown(_ lines: AXElement) -> [String] {
            let area = lines.frame ?? .zero
            return Self.lineElements(lines).compactMap { row in
                guard let text = row.text, let frame = row.frame, frame.intersects(area) else {
                    return nil
                }
                return "\(text) at \(Int(frame.minY))"
            }
        }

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
