import AppKit
import AwaazStore
import AwaazTestSupport
import Foundation
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Meetings")
    struct MeetingsFeatures {

        // ADR 0011 D369
        @Test func theRouteOpensTheMeetingInTheWindowFromAnotherPage() async throws {
            try await UIWorld.run { world in
                world.appState.page = .today
                var opened = 0
                world.appState.openMainWindow = { opened += 1 }
                world.appState.openMeeting(E2EFixture.namedMeetingID)
                await world.appState.transcripts.reloadTask?.value
                #expect(world.appState.page == .meetings)
                #expect(world.appState.transcripts.openID == E2EFixture.namedMeetingID)
                #expect(world.appState.transcripts.conversation?.title == "Safari call")
                #expect(opened == 1)
                let window = world.environment(MainWindow())
                let title = try window.inspect().find(
                    viewWithAccessibilityIdentifier: "meetings.title")
                #expect(try title.text().string() == "Safari call")
            }
        }

        @Test func theRouteAsksForTheWindowWhenItIsNotOpenYet() async throws {
            try await UIWorld.run { world in
                world.appState.openMainWindow = nil
                world.appState.openMeeting(E2EFixture.unsortedMeetingID)
                await world.appState.transcripts.reloadTask?.value
                #expect(world.appState.windowRequest == WindowID.main)
                #expect(world.appState.transcripts.openID == E2EFixture.unsortedMeetingID)
            }
        }

        @Test func clickingAMeetingOpensItAndBackReturnsToTheList() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                let list = world.environment(MeetingsListView(model: model))
                let rows = try list.inspect().findAll(
                    where: { try $0.accessibilityIdentifier() == "meetings.row" })
                #expect(rows.count == 3)
                try #require(rows.first).button().tap()
                await model.reloadTask?.value
                #expect(model.openID == E2EFixture.namedMeetingID)
                let detail = world.environment(MeetingDetailView(model: model, delete: {}))
                try detail.inspect().find(viewWithAccessibilityIdentifier: "meetings.back")
                    .button().tap()
                #expect(model.openID == nil)
            }
        }

        // ADR 0011 D365
        @Test func deleteIsOffUntilTheCallStops() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                let live = MeetingRecord(
                    startedAt: UIWorld.now, appName: "FaceTime", locale: "en_US")
                try world.store.createMeeting(live)
                model.reload()
                model.open(live.id)
                await model.reloadTask?.value
                var deleted = 0
                let detail = world.environment(MeetingDetailView(model: model) { deleted += 1 })
                let button = try detail.inspect().find(
                    viewWithAccessibilityIdentifier: "meetings.delete")
                #expect(button.isDisabled())
                model.open(E2EFixture.namedMeetingID)
                await model.reloadTask?.value
                let ready = world.environment(MeetingDetailView(model: model) { deleted += 1 })
                let enabled = try ready.inspect().find(
                    viewWithAccessibilityIdentifier: "meetings.delete")
                #expect(!enabled.isDisabled())
                try enabled.button().tap()
                #expect(deleted == 1)
            }
        }

        // ADR 0011 D366
        @Test func choosingAFoundLineScrollsALongMeetingToIt() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                let meeting = MeetingRecord(
                    startedAt: UIWorld.now.addingTimeInterval(-3600),
                    endedAt: UIWorld.now, appName: "Zoom", state: .ready, locale: "en_US")
                try world.store.createMeeting(meeting)
                for index in 0..<200 {
                    try world.store.appendLine(
                        to: meeting.id, track: index.isMultiple(of: 2) ? .you : .call,
                        start: Double(index * 10), end: Double(index * 10 + 8),
                        heard: "line \(index)",
                        text: index == 190 ? "The pelican plan is final." : "Line \(index).")
                }
                model.reload()
                model.open(meeting.id)
                await model.reloadTask?.value
                Offscreen.host(
                    world.environment(MeetingDetailView(model: model, delete: {})),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    Self.pump(0.2)
                    model.query = "pelican"
                    Self.pump(0.2)
                    let line = try? #require(model.found.first?.lines.first?.id)
                    model.reveal(line ?? 0)
                    Self.pump(0.4)
                    let scroll = Self.scrollView(in: host)
                    let offset = scroll?.contentView.bounds.minY ?? 0
                    let height = scroll?.documentView?.frame.height ?? 0
                    #expect(
                        offset > height / 2,
                        "the found line, near the end, is scrolled into view (offset \(offset) of \(height))"
                    )
                }
            }
        }

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(scrollView(in:)).first
        }

        @Test func deleteOnThePageRemovesTheOpenMeeting() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                model.open(E2EFixture.namedMeetingID)
                await model.reloadTask?.value
                let page = try world.environment(MeetingsPage(model: model)).inspect()
                try page.find(viewWithAccessibilityIdentifier: "meetings.delete").button().tap()
                await model.reloadTask?.value
                #expect(model.openID == nil)
                #expect(!model.rows.contains { $0.id == E2EFixture.namedMeetingID })
                #expect(try world.store.meeting(id: E2EFixture.namedMeetingID) == nil)
            }
        }
    }
}
