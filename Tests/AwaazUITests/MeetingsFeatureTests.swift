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
                #expect(model.openID == E2EFixture.namedMeetingID)
                let detail = world.environment(
                    MeetingDetailView(model: model, delete: {}, accept: { _ in }))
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
                var deleted = 0
                let detail = world.environment(
                    MeetingDetailView(model: model, delete: { deleted += 1 }, accept: { _ in }))
                let button = try detail.inspect().find(
                    viewWithAccessibilityIdentifier: "meetings.delete")
                #expect(button.isDisabled())
                model.open(E2EFixture.namedMeetingID)
                let ready = world.environment(
                    MeetingDetailView(model: model, delete: { deleted += 1 }, accept: { _ in }))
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
                Offscreen.host(
                    world.environment(
                        MeetingDetailView(model: model, delete: {}, accept: { _ in })),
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

        // ADR 0011 D366
        @Test(arguments: [MeetingRecord.State.ready, .recording])
        func aFoundLineLandsWhereASettledPageScrollsToIt(
            _ state: MeetingRecord.State
        )
            async throws
        {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                try Self.openLong(in: world, lines: 600, state: state)
                let detail = MeetingDetailView(model: model, delete: {}, accept: { _ in })
                try Offscreen.host(
                    world.environment(detail),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    for sixth in 0..<6 {
                        model.query = "pelican"
                        Self.pump(0.1)
                        let found = model.found
                        let line = try #require(found[sixth * found.count / 6].lines.first?.id)
                        model.reveal(line)
                        #expect(model.query.isEmpty)
                        Self.pump(0.3)
                        #expect(model.scrollRequest == nil)
                        let landed = try #require(Self.scrollView(in: host)).contentView.bounds
                        #expect(sixth == 0 || landed.minY > 0, "sixth \(sixth) left the start")
                        model.reveal(line)
                        Self.pump(0.3)
                        let settled = try #require(Self.scrollView(in: host)).contentView.bounds
                        #expect(
                            abs(landed.minY - settled.minY) <= 2,
                            "sixth \(sixth) landed at \(landed.minY), settled at \(settled.minY)")
                    }
                }
            }
        }

        // ADR 0011 D371
        @Test func aLineArrivingAfterAJumpLeavesTheReaderAtTheFoundLine() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                let meeting = try Self.openLong(in: world, lines: 300, state: .recording)
                let detail = MeetingDetailView(model: model, delete: {}, accept: { _ in })
                try Offscreen.host(
                    world.environment(detail),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    Self.pump(0.2)
                    let bottom = try #require(Self.scrollView(in: host)).contentView.bounds.minY
                    #expect(bottom > 0, "a recording opens at its newest line")
                    model.query = "pelican"
                    Self.pump(0.1)
                    try Self.append(300, to: meeting, in: world)
                    model.reload()
                    Self.pump(0.1)
                    let found = model.found
                    model.reveal(try #require(found[found.count / 2].lines.first?.id))
                    Self.pump(0.3)
                    let landed = try #require(Self.scrollView(in: host)).contentView.bounds.minY
                    #expect(landed > 0 && landed < bottom - 1000)
                    try Self.append(301, to: meeting, in: world)
                    model.reload()
                    Self.pump(0.3)
                    let after = try #require(Self.scrollView(in: host)).contentView.bounds.minY
                    #expect(abs(after - landed) <= 2, "\(landed) then \(after)")
                    model.query = "pelican"
                    Self.pump(0.1)
                    model.query = ""
                    Self.pump(0.3)
                    let cleared = try #require(Self.scrollView(in: host))
                    let height = cleared.documentView?.frame.height ?? 0
                    #expect(
                        cleared.contentView.bounds.maxY >= height - Brand.Meetings.followSlack,
                        "a cleared search shows a recording from its newest line")
                }
            }
        }

        // ADR 0011 D371
        @Test func aClearedSearchShowsAFinishedMeetingFromItsStart() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                try Self.openLong(in: world, lines: 300, state: .ready)
                let detail = MeetingDetailView(model: model, delete: {}, accept: { _ in })
                try Offscreen.host(
                    world.environment(detail),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    model.query = "pelican"
                    Self.pump(0.1)
                    model.reveal(try #require(model.found.last?.lines.first?.id))
                    Self.pump(0.3)
                    #expect(try #require(Self.scrollView(in: host)).contentView.bounds.minY > 0)
                    model.query = "pelican"
                    Self.pump(0.1)
                    model.query = ""
                    Self.pump(0.3)
                    #expect(try #require(Self.scrollView(in: host)).contentView.bounds.minY == 0)
                }
            }
        }

        // ADR 0011 D366
        @Test func aFarFoundLineCostsLittleMoreThanTheFirst() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                let meeting = MeetingRecord(
                    startedAt: UIWorld.now.addingTimeInterval(-40_000), endedAt: UIWorld.now,
                    appName: "Zoom", state: .ready, locale: "en_US")
                let lines = (0..<4000).map { index in
                    let text = index == 0 || index == 3200 ? "The pelican plan." : "Line \(index)."
                    return MeetingLineRecord(
                        id: Int64(1_000_000 + index), track: index.isMultiple(of: 2) ? .you : .call,
                        start: Double(index * 10), end: Double(index * 10 + 8), heard: text,
                        text: text)
                }
                try world.store.restore(
                    StoredMeeting(
                        meeting: meeting, speakers: [], lines: lines, names: [], marks: []))
                model.reload()
                model.open(meeting.id)
                let detail = MeetingDetailView(model: model, delete: {}, accept: { _ in })
                try Offscreen.host(
                    world.environment(detail),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    @MainActor func cost(of result: Int) throws -> UInt64 {
                        model.query = "pelican"
                        Self.pump(0.2)
                        let line = try #require(model.found[result].lines.first?.id)
                        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                        model.reveal(line)
                        Self.pump(0.3)
                        return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
                    }
                    _ = try cost(of: 0)
                    let near = try cost(of: 0)
                    let far = try cost(of: 1)
                    #expect(try #require(Self.scrollView(in: host)).contentView.bounds.minY > 0)
                    print("BENCH jump: near \(near / 1000) us, far \(far / 1000) us")
                    #expect(far < near * 8, "near took \(near) ns, far \(far) ns")
                }
            }
        }

        // ADR 0011 D373
        @Test func aVoiceRenamedWhileResultsShowKeepsTheJump() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                try Self.openLong(in: world, lines: 300, state: .ready)
                let detail = MeetingDetailView(model: model, delete: {}, accept: { _ in })
                try Offscreen.host(
                    world.environment(detail),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    model.query = "pelican"
                    Self.pump(0.1)
                    model.rename(.them, to: "Robin", undo: nil)
                    Self.pump(0.1)
                    let last = try #require(model.found.last { $0.speaker == "Robin" })
                    let line = try #require(last.lines.first?.id)
                    model.reveal(line)
                    Self.pump(0.3)
                    #expect(model.revealed == line)
                    let landed = try #require(Self.scrollView(in: host)).contentView.bounds.minY
                    #expect(landed > 0)
                    model.reveal(line)
                    Self.pump(0.3)
                    let settled = try #require(Self.scrollView(in: host)).contentView.bounds.minY
                    #expect(abs(landed - settled) <= 2, "\(landed) then \(settled)")
                }
            }
        }

        // ADR 0011 D366
        @Test func leavingRightAfterChoosingALineScrollsNothing() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                try Self.openLong(in: world, lines: 300, state: .ready)
                try Offscreen.host(
                    world.environment(MeetingsPage(model: model)),
                    size: .fixed(CGSize(width: 700, height: 420)), appearance: .light
                ) { host in
                    model.query = "pelican"
                    Self.pump(0.1)
                    model.reveal(try #require(model.found.last?.lines.first?.id))
                    host.layoutSubtreeIfNeeded()
                    model.open(E2EFixture.namedMeetingID)
                    Self.pump(0.3)
                    #expect(model.scrollRequest == nil)
                    #expect(try #require(Self.scrollView(in: host)).contentView.bounds.minY == 0)
                }
            }
        }

        @discardableResult
        private static func openLong(
            in world: UIWorld, lines: Int, state: MeetingRecord.State
        ) throws -> UUID {
            let meeting = MeetingRecord(
                startedAt: UIWorld.now.addingTimeInterval(-7200),
                endedAt: state == .recording ? nil : UIWorld.now, appName: "Zoom", state: state,
                locale: "en_US")
            try world.store.createMeeting(meeting)
            for index in 0..<lines {
                try append(index, to: meeting.id, in: world)
            }
            world.appState.transcripts.reload()
            world.appState.transcripts.open(meeting.id)
            return meeting.id
        }

        private static func append(_ index: Int, to meeting: UUID, in world: UIWorld) throws {
            let text =
                (index.isMultiple(of: 7) ? "The pelican plan, part \(index)." : "Line \(index).")
                + String(repeating: " It goes on for a while.", count: index % 5 * 2)
            try world.store.appendLine(
                to: meeting, track: index.isMultiple(of: 2) ? .you : .call,
                start: Double(index * 10), end: Double(index * 10 + 8), heard: text, text: text)
        }

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(scrollView(in:)).first
        }

        // ADR 0011 D421
        @Test func theReasonInTheRenamePopoverIsAButtonToItsLine() throws {
            var shown = 0
            var accepted = 0
            func popover(_ kind: SpeakerClue.Kind) -> SpeakerRenameView {
                let suggested = SpeakerRenameSnapshots.said(kind, "Thanks, Tom")
                return SpeakerRenameView(
                    name: "Speaker 3", lines: 6,
                    suggestion: SpeakerSuggestion(
                        suggested: suggested, accept: { accepted += 1 },
                        show: suggested.line == nil ? nil : { shown += 1 }),
                    rename: { _ in }, cancel: {})
            }
            try popover(.thanked).inspect()
                .find(viewWithAccessibilityIdentifier: "meetings.rename.reason").button().tap()
            #expect(shown == 1)
            #expect(accepted == 0, "looking at the line names nobody")
            try popover(.thanked).inspect()
                .find(viewWithAccessibilityIdentifier: "meetings.rename.suggestion").button().tap()
            #expect(accepted == 1)
            let last = try popover(.last).inspect()
                .find(viewWithAccessibilityIdentifier: "meetings.rename.reason")
            #expect(throws: (any Error).self, "no line of the talk names the last one left") {
                try last.button()
            }
        }

        @Test func deleteOnThePageRemovesTheOpenMeeting() async throws {
            try await UIWorld.run { world in
                let model = world.appState.transcripts
                model.open(E2EFixture.namedMeetingID)
                let page = try world.environment(MeetingsPage(model: model)).inspect()
                try page.find(viewWithAccessibilityIdentifier: "meetings.delete").button().tap()
                #expect(model.openID == nil)
                #expect(!model.rows.contains { $0.id == E2EFixture.namedMeetingID })
                #expect(try world.store.meeting(id: E2EFixture.namedMeetingID) == nil)
            }
        }
    }
}
