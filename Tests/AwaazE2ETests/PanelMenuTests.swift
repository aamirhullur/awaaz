import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0012 D69
    @Suite @MainActor struct PanelMenu {
        static let held: Duration = .seconds(8)
        static let stallLimit: Duration = .seconds(5)

        static func slowestAnswer(
            socket: String, until end: ContinuousClock.Instant
        ) async
            -> Duration
        {
            let clock = ContinuousClock()
            var slowest: Duration = .zero
            while clock.now < end {
                let asked = clock.now
                _ = try? await RemoteMeetings.awaaz(
                    ["--socket", socket, "meetings", "list", "--limit", "1"])
                slowest = max(slowest, clock.now - asked)
                try? await Task.sleep(until: asked + .seconds(1), clock: clock)
            }
            return slowest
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
                let end = ContinuousClock.now + Self.held
                let asking = Task { await Self.slowestAnswer(socket: socket, until: end) }
                try? await Task.sleep(until: end, clock: .continuous)
                try menu.perform("AXCancel")
                let slowest = await asking.value
                #expect(
                    slowest < Self.stallLimit,
                    "the app took \(slowest) to answer while its menu was open; the installed app restarts after \(Self.stallLimit)"
                )
                #expect(
                    MeetingLive.item(app).contains("recording a call"), "the call still records")
            }
        }
    }
}
