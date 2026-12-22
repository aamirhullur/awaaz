import AwaazCore
import Foundation
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0017 D62
    @MainActor
    @Suite("Calendar card snapshots")
    struct CalendarCardSnapshots {
        @Test(arguments: CalendarStage.allCases)
        func calendar(stage: CalendarStage) async throws {
            var settings = UIWorld.settings
            settings.calendarsOff = stage.off
            try await UIWorld.run(settings: settings, calendar: stage.calendar) { world in
                let appState = world.appState
                world.defaults.set(SettingsTab.meetings.rawValue, forKey: SettingsKey.settingsTab)
                appState.page = .settings
                await appState.refreshCalendarAccess()
                await appState.calendars.read()
                for size in stage.sizes {
                    for appearance in Offscreen.Appearance.allCases {
                        // ADR 0017 D63
                        for _ in 0..<20 { await Task.yield() }
                        stage.prepare(appState.calendars)
                        Snapshots.assertScreens(
                            world.environment(MainWindow()), size: .fixed(size.size),
                            named: "\(stage.rawValue)-\(size.rawValue)", appearances: [appearance])
                    }
                }
            }
        }

        // ADR 0017 D68
        @Test func meetingBeforeTheCalendarWasAsked() async throws {
            try await UIWorld.run(calendar: CountingCalendar(access: .undecided)) { world in
                await world.appState.refreshCalendarAccess()
                world.appState.openMeeting(E2EFixture.namedMeetingID)
                Snapshots.assertScreens(
                    world.environment(MainWindow()),
                    size: .fixed(Snapshots.WindowSize.standard.size), named: "meeting")
            }
        }
    }
}
