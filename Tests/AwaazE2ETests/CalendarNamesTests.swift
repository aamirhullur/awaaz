import Foundation
import ImageIO
import ScreenCaptureKit
import Testing
import UniformTypeIdentifiers

@testable import Awaaz

extension E2E {
    // ADR 0011 D383
    @Suite @MainActor struct CalendarNames {
        static func withMenuCall(
            calendar: String, _ name: String = #function, _ body: (AppSession) async throws -> Void
        ) async throws {
            try await withApp(
                name,
                arguments: { root in
                    [
                        MeetingFixture.flag, MeetingFixture.calendarFlag, calendar,
                        E2EMode.heardFlag, MeetingLive.heard, E2EMode.holdToTalkFlag,
                        E2EMode.exportFlag,
                        root.appending(path: "export").path(percentEncoded: false),
                    ]
                }, body)
        }

        static func openMenu(_ app: AppSession) async throws {
            try #require(app.statusItem).press()
            try await Wait.until("the Awaaz menu") {
                app.statusMenuItems.contains { $0.title == "Settings..." }
            }
        }

        static func offers(_ app: AppSession) -> Bool {
            app.statusMenuItems.contains { $0.title == MeetingMenu.calendarTitle }
        }

        // ADR 0013 D415
        static func recordAndEnd(_ app: AppSession, titled title: String) async throws {
            try await app.pressStatusMenuItem(MeetingMenu.recordTitle(MeetingLive.parley))
            try await Wait.until("the recording item") {
                MeetingLive.item(app).contains("recording a call")
            }
            let panel = try await MeetingLive.openPanel(app)
            try await MeetingLive.lineFromThem(in: panel)
            // ADR 0011 D423
            try await Wait.until("the panel to say \(title)") {
                panel.first(.containing(title)) != nil
            }
            let id = try await MeetingLive.windowID(of: panel, in: app)
            try await app.press(.button("End"), in: panel)
            try await Wait.until("the panel to close as the call ends") {
                MeetingLive.panelClosed(app, window: id)
            }
            try await Wait.until("the ordinary item") { !MeetingLive.item(app).contains("call") }
        }

        static func title(_ call: [String: Any]) -> String? {
            (call["meeting"] as? [String: Any])?["title"] as? String
        }

        // ADR 0011 D423
        static func openCall(
            _ app: AppSession, holding text: String, titled title: String
        ) async throws {
            try await Meetings.open(app, holding: text, title: title)
        }

        @Test func theMenuAsksOnceAndTheNextCallIsNamedForItsEvent() async throws {
            try await Self.withMenuCall(calendar: "undecided") { app in
                try await Self.openMenu(app)
                #expect(Self.offers(app), "the offer while undecided")
                try await Self.shootMenu(app, "calendar-offer")
                try await app.pressStatusMenuItem(MeetingMenu.calendarTitle)
                try await Wait.until("the offer to go once chosen") { !Self.offers(app) }
                // ADR 0017 D68
                let next = AXQuery.id("settings.calendar.next")
                    .with(text: .contains(MeetingFixture.eventTitle))
                _ = try await app.element(next, in: try await app.mainWindow())
                try await app.screenshot(
                    "calendar-settings", window: try await app.mainWindow(),
                    comparesWithReference: false)
                try await Self.openMenu(app)
                #expect(!Self.offers(app), "asked once, the offer is gone")
                try await Self.shootMenu(app, "calendar-decided")
                try await Self.recordAndEnd(app, titled: MeetingFixture.eventTitle)
                try await Self.openCall(
                    app, holding: MeetingFixture.eventTitle, titled: MeetingFixture.eventTitle)
                try await app.screenshot(
                    "calendar-named-meeting", window: try await app.mainWindow(),
                    comparesWithReference: false)
                let call = try await MeetingLive.exportedCall(app)
                #expect(Self.title(call) == MeetingFixture.eventTitle)
            }
        }

        @Test func deniedTheMenuAndTheCallAreAsBefore() async throws {
            try await Self.withMenuCall(calendar: "denied") { app in
                try await Self.openMenu(app)
                #expect(!Self.offers(app))
                try await Self.recordAndEnd(app, titled: "\(MeetingFixture.appName) call")
                try await Self.openCall(
                    app, holding: MeetingFixture.appName,
                    titled: "\(MeetingFixture.appName) call")
                let call = try await MeetingLive.exportedCall(app)
                #expect(Self.title(call) == nil)
            }
        }

        static func shootMenu(_ app: AppSession, _ name: String) async throws {
            let menu = try #require(app.statusItem?.children.first { $0.role == "AXMenu" })
            try await shoot(try #require(menu.frame), name, for: app)
        }

        static func shoot(_ frame: CGRect, _ name: String, for app: AppSession) async throws {
            let image = try await SCScreenshotManager.captureImage(in: frame)
            let url = app.artifacts.appending(path: "\(name)-\(app.appearance.rawValue).png")
            let destination = try #require(
                CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
    }
}
