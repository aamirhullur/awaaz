import AwaazCore
import AwaazTestSupport
import Foundation
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    // ADR 0017 D62
    @MainActor
    @Suite("Calendar card")
    struct CalendarCard {
        static func shows(_ text: String, in world: UIWorld) -> Bool {
            let section = world.environment(SettingsMeetingsSection())
            return (try? section.inspect().find(text: text)) != nil
        }

        static func press(_ button: String, in world: UIWorld) throws {
            try world.environment(SettingsMeetingsSection()).inspect().find(button: button).tap()
        }

        static func turn(_ calendarID: String, in world: UIWorld) throws {
            try world.environment(SettingsMeetingsSection()).inspect()
                .find(viewWithAccessibilityIdentifier: "settings.calendar.\(calendarID)")
                .find(ViewType.Toggle.self).tap()
        }

        // ADR 0017 D60
        // ADR 0017 D61
        @Test func turningACalendarOffChangesTheNextMeetingAndWhatACallIsNamedFrom()
            async throws
        {
            try await UIWorld.run(calendar: CalendarStage.allowed.calendar) { world in
                let appState = world.appState
                await appState.refreshCalendarAccess()
                await appState.calendars.read()
                #expect(Self.shows("Roadmap review", in: world))
                #expect(Self.shows("With Nora Lindqvist, Tom Okafor, and Lena Brandt", in: world))
                #expect(Self.shows("in 25 min", in: world))
                #expect(
                    Self.shows(
                        "Awaaz will give this call its title, and can suggest who is who after it.",
                        in: world))
                #expect(Self.shows("6 meetings, next 7 days", in: world))
                #expect(Self.shows("1 meeting, next 7 days", in: world))
                try Self.turn("work", in: world)
                #expect(appState.settings.calendarsOff == ["work"])
                #expect(appState.meetings.settings.calendarsOff == ["work"])
                #expect(appState.callWatcher.calendarsOff() == ["work"])
                #expect(AwaazCore.Settings.load(from: world.defaults).calendarsOff == ["work"])
                #expect(!Self.shows("Roadmap review", in: world))
                #expect(Self.shows("Design critique", in: world))
                #expect(Self.shows("tomorrow", in: world))
                try Self.turn("design", in: world)
                #expect(Self.shows("Kitchen plans", in: world))
                #expect(
                    Self.shows(
                        "Awaaz will give this call its title and Nadia Frost's name.", in: world))
                try Self.turn("home", in: world)
                #expect(Self.shows("Every calendar is off", in: world))
                try Self.turn("work", in: world)
                #expect(appState.settings.calendarsOff == ["design", "home"])
                #expect(Self.shows("Roadmap review", in: world))
            }
        }

        // ADR 0017 D61
        @Test func meetingsThatOverlapAreSaidToUntilOneCalendarIsOff() async throws {
            try await UIWorld.run(calendar: CalendarStage.overlapping.calendar) { world in
                await world.appState.refreshCalendarAccess()
                await world.appState.calendars.read()
                #expect(Self.shows("Your next meetings overlap", in: world))
                #expect(Self.shows("1 meeting, next 7 days", in: world))
                try Self.turn("design", in: world)
                #expect(!Self.shows("Your next meetings overlap", in: world))
                #expect(Self.shows("Roadmap review", in: world))
            }
        }

        // ADR 0017 D64
        // ADR 0017 D65
        @Test func addingAnAccountOpensItsSettingsAndTheCardShowsTheAccountByItself()
            async throws
        {
            let calendar = CalendarStage.onlyICloud.calendar
            try await UIWorld.run(calendar: calendar) { world in
                let appState = world.appState
                await appState.refreshCalendarAccess()
                await appState.calendars.read()
                #expect(Self.shows("Are your meetings in another account?", in: world))
                try Self.press("Add Account...", in: world)
                #expect(Self.shows("Add an account in two steps", in: world))
                try Self.press("Cancel", in: world)
                #expect(Self.shows("Are your meetings in another account?", in: world))
                try Self.press("Add Account...", in: world)
                try Self.press("Open Internet Accounts", in: world)
                #expect(world.opened.urls == [CalendarModel.accountsSettings])
                let waits = "Waiting for the new account. It shows here by itself."
                #expect(Self.shows(waits, in: world))
                await appState.calendars.read()
                #expect(Self.shows(waits, in: world), "nothing new yet")
                #expect(Self.shows("Kitchen plans", in: world))
                calendar.add(CalendarStage.google)
                await appState.calendars.read()
                #expect(!Self.shows(waits, in: world))
                #expect(Self.shows("Design team", in: world))
                #expect(Self.shows("Missing a calendar?", in: world))
                #expect(Self.shows("Roadmap review", in: world))
            }
        }

        // ADR 0017 D67
        @Test func theCardAsksForTheCalendarOnceAndThenShowsWhatItReads() async throws {
            let calendar = CountingCalendar(
                access: .undecided, accounts: [CalendarStage.google, CalendarStage.iCloud],
                events: CalendarStage.week)
            try await UIWorld.run(calendar: calendar) { world in
                let appState = world.appState
                await appState.refreshCalendarAccess()
                try Self.press("Use My Calendar", in: world)
                #expect(await eventually { appState.calendarAccess == .granted })
                await appState.calendars.read()
                #expect(Self.shows("Roadmap review", in: world))
                #expect(Self.shows("Design team", in: world))
                #expect(world.opened.urls.isEmpty)
            }
        }

        // ADR 0017 D65
        @Test(arguments: [
            (CalendarStage.refused, "turn on Awaaz under Calendars."),
            (.addOnly, "choose Full Access for Awaaz under Calendars."),
        ])
        func aRefusalSaysWhatToChangeAndLeadsToTheCalendarsPartOfPrivacySettings(
            stage: CalendarStage, change: String
        ) async throws {
            try await UIWorld.run(calendar: stage.calendar) { world in
                await world.appState.refreshCalendarAccess()
                let why =
                    stage == .refused ? SettingsCalendarCard.refusal : SettingsCalendarCard.addOnly
                #expect(why.hasSuffix(change))
                #expect(Self.shows(why, in: world))
                try Self.press("Open System Settings", in: world)
                #expect(world.opened.urls == [CalendarModel.privacySettings])
            }
        }

        // ADR 0017 D68
        @Test func aMeetingLeadsToTheCardOnlyWhileTheCalendarWasNeverAsked() async throws {
            let calendar = CountingCalendar(access: .undecided)
            try await UIWorld.run(calendar: calendar) { world in
                let appState = world.appState
                await appState.refreshCalendarAccess()
                appState.openMeeting(E2EFixture.namedMeetingID)
                let page = world.environment(MeetingsPage(model: appState.transcripts))
                let door = "Name your next calls from your calendar"
                try page.inspect().find(button: door).tap()
                #expect(appState.page == .settings)
                #expect(
                    world.defaults.string(forKey: SettingsKey.settingsTab)
                        == SettingsTab.meetings.rawValue)
                calendar.answer(.denied)
                await appState.refreshCalendarAccess()
                #expect((try? page.inspect().find(button: door)) == nil)
            }
        }

        // ADR 0017 D68
        @Test func aMeetingWithEveryVoiceNamedDoesNotLeadToTheCard() async throws {
            try await UIWorld.run(calendar: CountingCalendar(access: .undecided)) { world in
                let appState = world.appState
                await appState.refreshCalendarAccess()
                appState.openMeeting(E2EFixture.namedMeetingID)
                let third = try #require(
                    appState.transcripts.conversation?.people.first { $0.name == "Speaker 3" })
                appState.transcripts.rename(third.voice, to: "Dev", undo: nil)
                let page = world.environment(MeetingsPage(model: appState.transcripts))
                let door = "Name your next calls from your calendar"
                #expect((try? page.inspect().find(button: door)) == nil)
            }
        }

        // ADR 0017 D62
        @Test func theListIsSearchedByCalendarAndByAccount() {
            let few = [CalendarStage.google, CalendarStage.iCloud]
            let accounts = few + [CalendarStage.crowd]
            func found(_ query: String) -> [String] {
                CalendarList.matching(query, in: accounts).flatMap(\.calendars).map(\.name)
            }
            #expect(found("  ").count == 16)
            #expect(found("design team") == ["Design team"])
            #expect(found("icloud") == ["Home"])
            #expect(found("choir").isEmpty)
            #expect(
                CalendarList.matching("choir", in: few) == few, "no field shows, so nothing hides")
        }

        // ADR 0017 D66
        @Test func theLastRowAsksAboutAnotherAccountOnlyWhenNoneIsThere() {
            let asks = "Are your meetings in another account?"
            #expect(CalendarAddRows.offer([.iCloud]).title == asks)
            #expect(CalendarAddRows.offer([.iCloud]).detail.contains("Only iCloud"))
            #expect(CalendarAddRows.offer([.iCloud, .onMyMac]).title == asks)
            #expect(!CalendarAddRows.offer([.iCloud, .onMyMac]).detail.contains("iCloud"))
            #expect(CalendarAddRows.offer([.onMyMac]).title == asks)
            #expect(CalendarAddRows.offer([.other, .iCloud]).title == "Missing a calendar?")
            #expect(CalendarAddRows.offer([]).title == "Missing a calendar?")
            for kinds: Set<CalendarAccount.Kind> in [[], [.iCloud], [.onMyMac], [.other]] {
                #expect(CalendarAddRows.offer(kinds).detail.contains("Google, Microsoft 365"))
            }
        }
    }
}
