import AppKit
import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Settings {
        static let tabs = ["General", "Keys", "Microphone", "Models", "Dictionary", "History"]

        /// One control on each tab, by its identifier.
        static let controls = [
            "General": "settings.general.showInDock", "Keys": "settings.keys.dictate",
            "Microphone": "settings.microphone.useSystemDefault",
            "Models": "settings.models.keepWriterWarm",
            "Dictionary": "settings.dictionary.learnFromFixes",
            "History": "settings.history.keepTakesFor",
        ]

        /// Shows the Settings tab titled `title` and waits for it to read as selected.
        static func show(_ title: String, in app: AppSession) async throws {
            let id = "settings.tab.\(title.lowercased())"
            let window = try await app.settingsPage()
            try await app.press(.id(id), in: window)
            try await Wait.until("the \(title) tab") {
                app.mainWindowNow?.first(.id(id))?.isSelected == true
            }
        }

        /// The switch of the setting row `id`; the row's identifier names the row, the switch
        /// is inside it.
        static func toggle(_ id: String, in app: AppSession) async throws -> AXElement {
            let window = try await app.settingsPage()
            let row = try await app.element(.id(id), in: window)
            return row.role == "AXCheckBox" ? row : try #require(row.first(.role("AXCheckBox")))
        }

        /// Cmd-comma is the app menu's Settings item, pressed through Accessibility: the main
        /// window on the Settings page, its sidebar row selected.
        @Test func opensFromTheAppMenu() async throws {
            try await withApp { app in
                let item = try app.mainMenuItem(["Awaaz E2E", "Settings"])
                try item.press()
                _ = try await app.settingsPage()
                #expect(try await app.sidebarRow(.settings).isSelected == true)
            }
        }

        @Test func opensFromTheMenuBarMenu() async throws {
            try await withApp { app in
                try await app.pressStatusMenuItem("Settings...")
                _ = try await app.settingsPage()
                #expect(try await app.sidebarRow(.settings).isSelected == true)
            }
        }

        /// Cmd-1 to Cmd-6 are the tab buttons' own shortcuts, so each tab is pressed through
        /// Accessibility instead.
        @Test func everyTabRenders() async throws {
            try await withApp { app in
                try await app.press(.id("sidebar.settings"))
                let window = try await app.settingsPage()
                for title in Self.tabs {
                    try await Self.show(title, in: app)
                    let tab = try await app.element(
                        .id("settings.tab.\(title.lowercased())"), in: window)
                    #expect(tab.isSelected == true)
                    let control = try await app.element(.id(Self.controls[title] ?? ""), in: window)
                    #expect(control.frame.map { !$0.isEmpty } == true)
                }
            }
        }

        @Test func showInDockSwitchesTheActivationPolicy() async throws {
            try await withApp { app in
                try await Wait.until("a Dock icon with the window open", timeout: .seconds(5)) {
                    app.activationPolicy == .regular
                }
                try await app.press(.id("sidebar.settings"))
                let toggle = try await Self.toggle("settings.general.showInDock", in: app)
                #expect(toggle.value == "1")
                try toggle.press()
                try await Wait.until("no Dock icon") { app.activationPolicy == .accessory }
                #expect(app.mainWindowNow != nil, "the window stays open")
                try await Self.toggle("settings.general.showInDock", in: app).press()
                try await Wait.until("the Dock icon back") { app.activationPolicy == .regular }
            }
        }

        @Test func showInMenuBarHidesTheIconAndTheAppStays() async throws {
            try await withApp { app in
                #expect(app.statusItem != nil)
                try await app.press(.id("sidebar.settings"))
                let window = try await app.settingsPage()
                try await Self.toggle("settings.general.showInMenuBar", in: app).press()
                try await Wait.until("the menu bar icon gone") { app.statusItem == nil }
                #expect(app.isRunning)
                // awaaz always keeps one place to live: with the menu bar icon off, the Dock
                // setting is held on.
                _ = try await app.element(
                    AXQuery.containing(SettingsGeneralSection.dockHeldNote), in: window)
                #expect(
                    try await Self.toggle("settings.general.showInDock", in: app).isEnabled
                        == false)
                try await Self.toggle("settings.general.showInMenuBar", in: app).press()
                try await Wait.until("the menu bar icon back") { app.statusItem != nil }
            }
        }

        @Test func launchAtLoginOnlyRemembersTheChoice() async throws {
            try await withApp { app in
                try await app.press(.id("sidebar.settings"))
                let window = try await app.settingsPage()
                let toggle = try await Self.toggle("settings.general.launchAtLogin", in: app)
                #expect(toggle.value == "0")
                try toggle.press()
                try await Wait.until("Launch at login on") {
                    (try? Self.toggleNow("settings.general.launchAtLogin", in: app))?.value == "1"
                }
                // E2E mode only remembers the choice: a real registration would show its error.
                // System Events is not asked for the login items: that would put an Automation
                // consent dialog in front of the person.
                #expect(window.first(.containing("Operation not permitted")) == nil)
                try await Self.toggle("settings.general.launchAtLogin", in: app).press()
            }
        }

        static func toggleNow(_ id: String, in app: AppSession) throws -> AXElement {
            guard let row = app.mainWindowNow?.first(.id(id)) else {
                throw E2EError("no \(id)")
            }
            return row.role == "AXCheckBox" ? row : (row.first(.role("AXCheckBox")) ?? row)
        }
    }

    @Suite @MainActor struct Window {
        @Test func closingTheWindowKeepsTheDockIconAndOpenBringsTheWindowBack() async throws {
            try await withApp { app in
                try await Wait.until("a Dock icon with the window open") {
                    app.activationPolicy == .regular
                }
                let window = try await app.mainWindow()
                try #require(window.first(AXQuery(role: "AXButton", subrole: "AXCloseButton")))
                    .press()
                try await Wait.until("the window closed") { app.mainWindowNow == nil }
                #expect(app.activationPolicy == .regular, "the Dock icon stays until Quit")
                #expect(app.isRunning, "closing the last window never quits")

                try await app.reopen()
                _ = try await app.mainWindow(timeout: .seconds(10))
                #expect(app.activationPolicy == .regular)
                #expect(
                    NSRunningApplication.runningApplications(
                        withBundleIdentifier: E2EEnvironment.bundleID
                    ).count == 1, "open reached the running app, it did not start another")
            }
        }

        @Test func theSmallestWindowKeepsEveryPagesControlsInside() async throws {
            try await withApp { app in
                let window = try await app.mainWindow()
                try window.set("AXSize", AXValue.size(CGSize(width: 200, height: 200)))
                // The width stops at the minimum; the height at the tallest page's own minimum.
                try await Wait.until("the window at its minimum size") {
                    guard let frame = app.mainWindowNow?.frame else { return false }
                    return abs(frame.width - Brand.Window.mainMinimumSize.width) < 2
                        && frame.height >= Brand.Window.mainMinimumSize.height - 1
                        && frame.height < Brand.Window.mainDefaultSize.height
                }
                for page in Page.allCases {
                    try await app.show(page)
                    try await VisualChecks.check(page, in: app, screen: "minimum-\(page.rawValue)")
                    try await app.screenshot(
                        "minimum-\(page.rawValue)", window: app.mainWindow(),
                        comparesWithReference: false)
                }
            }
        }
    }

    @Suite @MainActor struct Pill {
        @Test func pausesAndResumes() async throws {
            try await withApp { app in
                let pill = AXQuery.id("pill.mini")
                #expect(try await app.element(pill).label == "awaaz, Ready")
                #expect(try await app.element(pill).value == "Hold Right Option")
                try await app.press(pill)
                _ = try await app.element(pill.with(text: .exact("awaaz, Paused")))
                #expect(try await app.element(pill).value == "Click to listen again")
                #expect(app.statusMenuItems.contains { $0.title == "Resume Listening" })
                try await app.press(pill)
                _ = try await app.element(pill.with(text: .exact("awaaz, Ready")))
                try await Wait.until("the menu to offer Pause Listening again") {
                    app.statusMenuItems.contains { $0.title == "Pause Listening" }
                }
            }
        }
    }

    @Suite @MainActor struct MenuBar {
        @Test func menuHasEveryItem() async throws {
            try await withApp { app in
                let titles = app.statusMenuItems.compactMap(\.title).filter { !$0.isEmpty }
                let newest = HistoryRow(app.fixture.todayTakes[0])
                #expect(
                    titles == [
                        "Tap Right Option to dictate", "Pause Listening",
                        LastTakeSummary(newest).header, LastTakeSummary(newest).firstLine,
                        "Copy", "Undo Last Take", "Fix a Word...", "Takes...", "Settings...",
                        "Quit awaaz",
                    ])
                let undo = app.statusMenuItems.first { $0.title == "Undo Last Take" }
                #expect(undo?.isEnabled == false, "nothing pasted this session")
            }
        }

        @Test func pauseAndResumeListening() async throws {
            try await withApp { app in
                try await app.pressStatusMenuItem("Pause Listening")
                _ = try await app.element(
                    AXQuery.id("pill.mini").with(text: .exact("awaaz, Paused")))
                try await app.pressStatusMenuItem("Resume Listening")
                _ = try await app.element(
                    AXQuery.id("pill.mini").with(text: .exact("awaaz, Ready")))
            }
        }

        @Test func takesOpensTheWindowOnTakes() async throws {
            try await withApp { app in
                let window = try await app.mainWindow()
                try #require(window.first(AXQuery(role: "AXButton", subrole: "AXCloseButton")))
                    .press()
                try await Wait.until("the window closed") { app.mainWindowNow == nil }
                try await app.pressStatusMenuItem("Takes...")
                _ = try await app.mainWindow(timeout: .seconds(10))
                _ = try await app.element(AppSession.marker(of: .takes))
                #expect(try await app.sidebarRow(.takes).isSelected == true)
            }
        }

        @Test func copyPutsTheLastTakeOnTheClipboard() async throws {
            try await withApp { app in
                let clipboard = ClipboardGuard()
                defer { clipboard.restore(ifHolding: app.fixture.todayTakes[0].finalText) }
                try await app.pressStatusMenuItem("Copy")
                try await Wait.until("the last take on the clipboard") {
                    ClipboardGuard.string == app.fixture.todayTakes[0].finalText
                }
            }
        }

        @Test func fixAWordOpensTheLastTakeInTakes() async throws {
            try await withApp { app in
                try await app.pressStatusMenuItem("Fix a Word...")
                _ = try await app.element(AppSession.marker(of: .takes))
                try await Wait.until("the last take selected") {
                    app.mainWindowNow?.first(.id("takes.detail"))?.first(
                        .containing("Could we move the review")) != nil
                }
            }
        }

        @Test func quitEndsTheAppCleanly() async throws {
            try await withApp { app in
                let pid = app.pid
                try await app.pressStatusMenuItem("Quit awaaz")
                try await Wait.until("the app to quit", timeout: .seconds(10)) { !app.isRunning }
                #expect(NSRunningApplication(processIdentifier: pid) == nil || !app.isRunning)
                #expect(
                    NSRunningApplication.runningApplications(
                        withBundleIdentifier: E2EEnvironment.bundleID
                    ).isEmpty, "Quit leaves no E2E app, and no crash helper starts one again")
            }
        }
    }
}

extension AXValue {
    /// A size wrapped for an Accessibility write.
    static func size(_ size: CGSize) -> AXValue {
        var size = size
        return AXValueCreate(.cgSize, &size)!
    }
}
