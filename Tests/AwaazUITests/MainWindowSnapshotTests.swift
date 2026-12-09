import AwaazCore
import AwaazStore
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Main window snapshots")
    struct MainWindowSnapshots {
        @Test func today() async throws {
            try await UIWorld.run { world in
                world.appState.page = .today
                Snapshots.captureWindow(world, named: "today")
            }
        }

        // ADR 0013 D289
        @Test(arguments: [AppFlavor.dev, .prod])
        func todayFlavor(flavor: AppFlavor) async throws {
            try await UIWorld.run { world in
                world.appState.page = .today
                Snapshots.captureScreens(
                    world.environment(MainWindow()).environment(\.appFlavor, flavor),
                    size: .fixed(Snapshots.WindowSize.standard.size),
                    named: "today-\(flavor == .dev ? "dev" : "prod")")
            }
        }

        @Test func todayEmpty() async throws {
            try await UIWorld.run(seeded: false) { world in
                world.appState.page = .today
                Snapshots.captureWindow(world, named: "today-empty")
            }
        }

        @Test func todayPasteAgainCaption() async throws {
            try await UIWorld.run { world in
                world.appState.page = .today
                let history = world.appState.history
                history.pasteAgainAction = { _ in .copied(focusReturned: false) }
                await history.pasteAgain(E2EFixture.missedTodayID)
                Snapshots.captureWindow(world, named: "today-pasteAgain")
            }
        }

        @Test func takes() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                Snapshots.captureWindow(world, named: "takes")
            }
        }

        @Test func takesSeveralSelected() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                let today = world.appState.history.rows.prefix(4).map(\.id)
                world.appState.history.selection = [today[1], today[2], today[3]]
                Snapshots.captureWindow(world, named: "takes-severalSelected")
            }
        }

        @Test func takesSelected() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                world.appState.history.select(E2EFixture.audioTakeID, scroll: false)
                Snapshots.captureWindow(world, named: "takes-selected")
            }
        }

        @Test func takesDidNotLand() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                let history = world.appState.history
                history.filter = .missed
                history.select(E2EFixture.missedTodayID, scroll: false)
                history.pasteAgainAction = { _ in .refused }
                await history.pasteAgain(E2EFixture.missedTodayID)
                Snapshots.captureWindow(world, named: "takes-didNotLand")
            }
        }

        @Test func meetings() async throws {
            try await UIWorld.run { world in
                world.appState.page = .meetings
                Snapshots.captureWindow(world, named: "meetings")
            }
        }

        @Test func meetingsEmpty() async throws {
            try await UIWorld.run(seeded: false) { world in
                world.appState.page = .meetings
                Snapshots.captureWindow(world, named: "meetings-empty")
            }
        }

        @Test func meetingsOpen() async throws {
            try await UIWorld.run { world in
                world.appState.openMeeting(E2EFixture.namedMeetingID)
                Snapshots.captureWindow(world, named: "meetings-open")
            }
        }

        // ADR 0011 D361
        @Test func meetingsParagraphs() async throws {
            try await UIWorld.run { world in
                world.appState.openMeeting(E2EFixture.unsortedMeetingID)
                Snapshots.captureWindow(world, named: "meetings-paragraphs")
            }
        }

        // ADR 0011 D373
        @Test func meetingsRenamed() async throws {
            try await UIWorld.run { world in
                world.appState.openMeeting(E2EFixture.namedMeetingID)
                let model = world.appState.transcripts
                let third = try #require(
                    model.conversation?.people.first { $0.name == "Speaker 3" }?.voice)
                model.rename(third, to: "Dev", undo: nil)
                model.rename(.you, to: "Robin", undo: nil)
                Snapshots.captureWindow(world, named: "meetings-renamed")
            }
        }

        @Test func meetingsSearched() async throws {
            try await UIWorld.run { world in
                world.appState.openMeeting(E2EFixture.namedMeetingID)
                world.appState.transcripts.query = "signing"
                Snapshots.captureWindow(world, named: "meetings-searched")
            }
        }

        @Test func meetingsInterrupted() async throws {
            try await UIWorld.run { world in
                world.appState.openMeeting(E2EFixture.interruptedMeetingID)
                Snapshots.captureWindow(world, named: "meetings-interrupted")
            }
        }

        @Test func meetingsRecording() async throws {
            try await UIWorld.run { world in
                let live = try MeetingsSnapshotCall.start(in: world)
                world.appState.page = .meetings
                Snapshots.captureWindow(world, named: "meetings-recording")
                world.appState.openMeeting(live)
                Snapshots.captureWindow(world, named: "meetings-recording-open")
            }
        }

        @Test(arguments: DictionaryRows.Tab.allCases)
        func dictionary(tab: DictionaryRows.Tab) async throws {
            try await UIWorld.run { world in
                world.appState.page = .dictionary
                world.appState.vocabulary.tab = tab
                Snapshots.captureWindow(world, named: "dictionary-\(tab.accessibilityKey)")
            }
        }

        @Test(arguments: AppProfile.RewriteLevel.allCases)
        func apps(level: AppProfile.RewriteLevel) async throws {
            try await UIWorld.run { world in
                var profile = E2EFixture.textEditProfile
                profile.rewriteLevel = level
                world.appState.profiles.save(profile)
                world.appState.page = .apps
                Snapshots.captureWindow(world, named: "apps-\(level.rawValue)") {
                    world.appState.appsProfileID = profile.id
                }
            }
        }

        @Test func appsDefault() async throws {
            try await UIWorld.run { world in
                world.appState.page = .apps
                Snapshots.captureWindow(world, named: "apps-default") {
                    world.appState.appsProfileID = AppProfile.default.id
                }
            }
        }

        @Test func privacy() async throws {
            try await UIWorld.run { world in
                world.appState.page = .privacy
                Snapshots.captureWindow(world, named: "privacy")
            }
        }
    }
}

@MainActor
enum MeetingsSnapshotCall {
    static func start(in world: UIWorld) throws -> UUID {
        let meeting = MeetingRecord(
            startedAt: UIWorld.now.addingTimeInterval(-12 * 60), appBundleID: "com.apple.FaceTime",
            appName: "FaceTime", locale: "en_US")
        try world.store.createMeeting(meeting)
        for (start, track, text) in [
            (2.0, MeetingLineRecord.Track.call, "Are you around for a quick one about the launch?"),
            (5.5, .you, "Sure, go ahead."),
            (690, .call, "The press kit is ready, we just need the final screenshots."),
        ] {
            try world.store.appendLine(
                to: meeting.id, track: track, start: start, end: start + 2, heard: text,
                text: text)
        }
        world.appState.transcripts.reload()
        return meeting.id
    }
}
