import AppKit
import AwaazCore
import AwaazStore
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Navigation {
        @Test func sidebarShowsEveryPageAndSelectsItsRow() async throws {
            try await withApp { app in
                for page in [
                    Page.takes, .meetings, .dictionary, .privacy, .settings, .today,
                ] {
                    try await app.show(page)
                    for other in Page.allCases {
                        let row = try await app.sidebarRow(other)
                        #expect(
                            row.isSelected == (other == page),
                            "the \(other) row while \(page) is in front")
                    }
                    let window = try await app.mainWindow()
                    let title = window.title ?? ""
                    if page == .takes {
                        #expect(title.hasPrefix("Today, "), "the Takes window title, \(title)")
                    } else {
                        #expect(title == page.title)
                    }
                }
            }
        }

        @Test func menuSettingsShowsTheSettingsPageInTheSameWindow() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await app.pressStatusMenuItem("Settings...")
                _ = try await app.settingsPage()
                #expect(try await app.sidebarRow(.settings).isSelected == true)
                #expect(try await app.sidebarRow(.dictionary).isSelected == false)
                #expect(app.windows.count == 1, "no Settings window of its own")
            }
        }

        @Test func theWindowReopensOnTheLastPage() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await app.relaunch()
                _ = try await app.element(
                    AppSession.marker(of: .dictionary), timeout: .seconds(20))
                #expect(try await app.sidebarRow(.dictionary).isSelected == true)
            }
        }
    }
}
