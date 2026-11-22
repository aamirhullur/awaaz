import AwaazCore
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
                Snapshots.assertWindow(world, named: "today")
            }
        }

        // ADR 0013 D289
        @Test(arguments: [AppFlavor.dev, .prod])
        func todayFlavor(flavor: AppFlavor) async throws {
            try await UIWorld.run { world in
                world.appState.page = .today
                Snapshots.assertScreens(
                    world.environment(MainWindow()).environment(\.appFlavor, flavor),
                    size: .fixed(Snapshots.WindowSize.standard.size),
                    named: "today-\(flavor == .dev ? "dev" : "prod")")
            }
        }

        @Test func todayEmpty() async throws {
            try await UIWorld.run(seeded: false) { world in
                world.appState.page = .today
                Snapshots.assertWindow(world, named: "today-empty")
            }
        }

        @Test func todayPasteAgainCaption() async throws {
            try await UIWorld.run { world in
                world.appState.page = .today
                let history = world.appState.history
                history.pasteAgainAction = { _ in .copied(focusReturned: false) }
                await history.pasteAgain(E2EFixture.missedTodayID)
                Snapshots.assertWindow(world, named: "today-pasteAgain")
            }
        }

        @Test func takes() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                Snapshots.assertWindow(world, named: "takes")
            }
        }

        @Test func takesSeveralSelected() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                let today = world.appState.history.rows.prefix(4).map(\.id)
                world.appState.history.selection = [today[1], today[2], today[3]]
                Snapshots.assertWindow(world, named: "takes-severalSelected")
            }
        }

        @Test func takesSelected() async throws {
            try await UIWorld.run { world in
                world.appState.page = .takes
                world.appState.history.select(E2EFixture.audioTakeID, scroll: false)
                Snapshots.assertWindow(world, named: "takes-selected")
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
                Snapshots.assertWindow(world, named: "takes-didNotLand")
            }
        }

        @Test(arguments: DictionaryRows.Tab.allCases)
        func dictionary(tab: DictionaryRows.Tab) async throws {
            try await UIWorld.run { world in
                world.appState.page = .dictionary
                world.appState.vocabulary.tab = tab
                Snapshots.assertWindow(world, named: "dictionary-\(tab.accessibilityKey)")
            }
        }

        @Test(arguments: AppProfile.RewriteLevel.allCases)
        func apps(level: AppProfile.RewriteLevel) async throws {
            try await UIWorld.run { world in
                var profile = E2EFixture.textEditProfile
                profile.rewriteLevel = level
                world.appState.profiles.save(profile)
                world.appState.page = .apps
                Snapshots.assertWindow(world, named: "apps-\(level.rawValue)") {
                    world.appState.appsProfileID = profile.id
                }
            }
        }

        @Test func appsDefault() async throws {
            try await UIWorld.run { world in
                world.appState.page = .apps
                Snapshots.assertWindow(world, named: "apps-default") {
                    world.appState.appsProfileID = AppProfile.default.id
                }
            }
        }

        @Test func privacy() async throws {
            try await UIWorld.run { world in
                world.appState.page = .privacy
                Snapshots.assertWindow(world, named: "privacy")
            }
        }
    }
}
