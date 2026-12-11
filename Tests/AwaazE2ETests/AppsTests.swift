import AppKit
import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Apps {
        static func select(_ app: AppSession, profile id: String) async throws {
            let label = try await app.element(.id("apps.profileList.\(id)"))
            let name = label.value?.split(separator: ",").first.map(String.init) ?? id
            try #require(label.ancestor(role: "AXRow")).setSelected()
            _ = try await app.element(
                id == "default"
                    ? AXQuery.role("AXStaticText", "Every app without a profile of its own.")
                    : AXQuery(role: "AXHeading", text: .contains("Apps in \(name)")))
        }

        static func row(_ app: AppSession, _ id: String) -> String {
            app.mainWindowNow?.first(.id("apps.profileList.\(id)"))?.value ?? ""
        }

        @Test func profileListHasTheBuiltInsAndTheAddedApp() async throws {
            try await withApp { app in
                try await app.show(.apps)
                let rows = app.elements(.idPrefix("apps.profileList.")).compactMap(\.identifier)
                #expect(
                    rows == [
                        "apps.profileList.terminal", "apps.profileList.chat",
                        "apps.profileList.mail",
                        "apps.profileList.docs", "apps.profileList.textedit",
                        "apps.profileList.default",
                    ])
                #expect(Self.row(app, "textedit") == "TextEdit, 1 app")
                #expect(Self.row(app, "default") == "Everything else")
            }
        }

        static let hidden = [
            "apps.level", "apps.sample", "apps.sample.toggle", "apps.profile.tone",
            "apps.profile.lists", "apps.profile.instruction",
        ]

        static let hiddenTexts = [
            "How much awaaz edits", "Lists when you count things out", "Extra instruction",
        ]

        static func expectNothingHidden(_ app: AppSession, on id: String) {
            for gone in hidden {
                #expect(app.mainWindowNow?.first(.id(gone)) == nil, "\(gone) shows on \(id)")
            }
            for text in hiddenTexts {
                #expect(
                    app.mainWindowNow?.first(.containing(text)) == nil, "\(text) shows on \(id)")
            }
        }

        // ADR 0006 D47
        @Test(arguments: [AppSession.Appearance.light, .dark])
        func theEditorShowsNoSettingThatChangesNothing(
            appearance: AppSession.Appearance
        ) async throws {
            try await withApp(appearance: appearance) { app in
                try await app.show(.apps)
                for id in ["terminal", "default", "textedit"] {
                    try await Self.select(app, profile: id)
                    Self.expectNothingHidden(app, on: id)
                }
                _ = try await app.element(.id("apps.profile.name"))
                _ = try await app.element(.id("apps.profile.delete"))
                _ = try await app.element(.id("apps.profileApps.row.com.apple.TextEdit"))
                try await app.screenshot(
                    "apps-added-profile", window: app.mainWindow(), comparesWithReference: false)

                let window = try await app.mainWindow()
                try window.set("AXSize", AXValue.size(CGSize(width: 200, height: 200)))
                try await Wait.until("the window at its minimum size") {
                    guard let frame = app.mainWindowNow?.frame else { return false }
                    return abs(frame.width - Brand.Window.mainMinimumSize.width) < 2
                }
                try await VisualChecks.check(
                    .apps, in: app, screen: "minimum-apps-added-profile")
                Self.expectNothingHidden(app, on: "textedit at the minimum size")
                try await app.screenshot(
                    "minimum-apps-added-profile", window: app.mainWindow(),
                    comparesWithReference: false)
            }
        }

        // ADR 0013 D109
        static func choose(
            _ app: AppSession, _ prefix: String, search name: String, bundleID: String
        ) async throws {
            let sheet = try await app.sheet("\(prefix).sheet")
            try app.enter(name, into: try await app.element(.id("\(prefix).search"), in: sheet))
            let row = try await app.element(
                .id("\(prefix).row.\(bundleID)"), in: sheet, timeout: .seconds(10))
            try row.press()
            try await app.confirmSheet("\(prefix).sheet", button: "\(prefix).confirm")
        }

        @Test func addAnApp() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await app.press(.id("apps.addApp"))
                try await Self.choose(
                    app, "apps.addApp", search: "Calculator", bundleID: "com.apple.calculator")
                _ = try await app.element(.id("apps.profileList.calculator"), timeout: .seconds(10))
                #expect(Self.row(app, "calculator").hasPrefix("Calculator, "))
            }
        }

        @Test func cancellingAddAnAppAddsNothing() async throws {
            try await withApp { app in
                try await app.show(.apps)
                let before = app.elements(.idPrefix("apps.profileList.")).count
                try await app.press(.id("apps.addApp"))
                let sheet = try await app.sheet("apps.addApp.sheet")
                _ = try await app.element(.id("apps.addApp.list"), in: sheet)
                #expect(sheet.first(.id("apps.addApp.confirm"))?.isEnabled == false)
                try await app.cancelSheet("apps.addApp.sheet")
                #expect(app.elements(.idPrefix("apps.profileList.")).count == before)
            }
        }

        @Test func aProfileListsItsApps() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                let row = try await app.element(.id("apps.profileApps.row.com.apple.TextEdit"))
                #expect(row.label == "TextEdit, com.apple.TextEdit")
            }
        }

        @Test func addAndRemoveAnAppOfAProfile() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                try await app.press(.id("apps.profileApps.add"))
                try await Self.choose(
                    app, "apps.profileApps.addApp", search: "Calculator",
                    bundleID: "com.apple.calculator")
                let row = try await app.element(.id("apps.profileApps.row.com.apple.calculator"))
                try row.perform(named: "Remove")
                try await app.waitGone(.id("apps.profileApps.row.com.apple.calculator"))
                _ = try await app.element(.id("apps.profileApps.row.com.apple.TextEdit"))
            }
        }

        @Test func renameAProfile() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                try app.enter(
                    "Notes to self", into: try await app.element(.id("apps.profile.name")))
                try await Wait.until("the list to read the new name") {
                    Self.row(app, "textedit").hasPrefix("Notes to self, ")
                }
            }
        }

        @Test func deleteAProfile() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                try await app.press(.id("apps.profile.delete"))
                try await app.confirmSheet(
                    "apps.profile.delete.sheet", button: "apps.profile.delete.sheet.confirm")
                try await app.waitGone(.id("apps.profileList.textedit"))
                #expect(app.elements(.id("apps.profile.delete")).isEmpty, "the built-ins stay")
            }
        }

        @Test(.tags(.keysToProcess)) func arrowsMoveThroughTheProfileList() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "terminal")
                let list = try await app.element(.id("apps.profileList"))
                try await app.keysToProcess(
                    [Keyboard.downArrow], focusing: list, expecting: "the next profile on Down"
                ) {
                    app.mainWindowNow?.first(.id("apps.profileList.chat"))?.ancestor(role: "AXRow")?
                        .isSelected == true
                }
            }
        }

        @Test(.tags(.keysToProcess)) func arrowsMoveThroughTheAppChooser() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await app.press(.id("apps.addApp"))
                let sheet = try await app.sheet("apps.addApp.sheet")
                let search = try await app.element(.id("apps.addApp.search"), in: sheet)
                _ = try await app.element(
                    .idPrefix("apps.addApp.row."), in: sheet, timeout: .seconds(10))
                try await app.keysToProcess(
                    [Keyboard.downArrow], focusing: search, expecting: "an app selected by Down"
                ) { sheet.first(.id("apps.addApp.confirm"))?.isEnabled == true }
                try await app.cancelSheet("apps.addApp.sheet")
            }
        }

        @Test(.tags(.keysToProcess)) func arrowsMoveThroughAProfilesApps() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                let apps = try await app.element(.id("apps.profileApps"))
                try await app.keysToProcess(
                    [Keyboard.downArrow], focusing: apps, expecting: "TextEdit selected by Down"
                ) {
                    app.mainWindowNow?.first(.id("apps.profileApps.row.com.apple.TextEdit"))?
                        .isSelected == true
                }
            }
        }
    }
}
