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
                AXQuery(role: "AXHeading", text: .contains("edits in \(name)")))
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
                #expect(Self.row(app, "textedit") == "TextEdit, Light")
                #expect(Self.row(app, "default") == "Everything else, Standard")
            }
        }

        @Test func levelChangesTheSampleAndPersists() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                let light = try await app.element(.id("apps.sample")).label ?? ""
                try await app.element(.id("apps.level")).perform("AXIncrement")
                try await Wait.until("Standard") {
                    Self.row(app, "textedit") == "TextEdit, Standard"
                }
                try await Wait.until("the sample to change") {
                    (app.mainWindowNow?.first(.id("apps.sample"))?.label ?? light) != light
                }
                try await app.element(.id("apps.level")).perform("AXIncrement")
                try await Wait.until("Full") { Self.row(app, "textedit") == "TextEdit, Full" }

                try await app.show(.today)
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                try await Wait.until("Full after leaving the page") {
                    Self.row(app, "textedit") == "TextEdit, Full"
                }

                try await app.relaunch()
                try await app.show(.apps)
                try await Wait.until("Full after a relaunch") {
                    Self.row(app, "textedit") == "TextEdit, Full"
                }
            }
        }

        @Test func showAndHideChanges() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "mail")
                let toggle = AXQuery.id("apps.sample.toggle")
                #expect(try await app.text(toggle) == "Hide changes")
                #expect(
                    try await app.element(.id("apps.sample")).label?.contains("removed:") == true)
                try await app.press(toggle)
                _ = try await app.element(toggle.with(text: .exact("Show changes")))
                try await Wait.until("the plain result") {
                    app.mainWindowNow?.first(.id("apps.sample"))?.label?.contains("removed:")
                        == false
                }
                try await app.press(toggle)
                _ = try await app.element(toggle.with(text: .exact("Hide changes")))
            }
        }

        @Test func toneSwitches() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                let tone = try await app.element(.id("apps.profile.tone"))
                let casual = try #require(tone.first(.button("Casual")))
                #expect(casual.isSelected == true)
                try #require(tone.first(.button("Professional"))).press()
                try await Wait.until("Professional on") {
                    app.mainWindowNow?.first(.id("apps.profile.tone"))?.first(
                        .button("Professional"))?.isSelected == true
                }
                #expect(
                    app.mainWindowNow?.first(.id("apps.profile.tone"))?.first(.button("Casual"))?
                        .isSelected != true)
            }
        }

        @Test func listsToggle() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                #expect(try await app.element(.id("apps.profile.lists")).value == "1")
                try await app.press(.id("apps.profile.lists"))
                try await Wait.until("lists off") {
                    app.mainWindowNow?.first(.id("apps.profile.lists"))?.value == "0"
                }
            }
        }

        @Test func extraInstructionIsKept() async throws {
            try await withApp { app in
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                let field = try await app.element(.id("apps.profile.instruction"))
                try app.enter("Keep product names as I spell them.", into: field)
                try await Wait.until("the instruction saved") {
                    app.mainWindowNow?.first(.id("apps.profile.instruction"))?.value
                        == "Keep product names as I spell them."
                }
                try await app.show(.privacy)
                try await app.show(.apps)
                try await Self.select(app, profile: "textedit")
                #expect(
                    try await app.element(.id("apps.profile.instruction")).value
                        == "Keep product names as I spell them.")
            }
        }

        /// Picks `bundleID` in the app chooser `prefix` (`apps.addApp` or
        /// `apps.profileApps.addApp`): the name into its search field, a press on the app's row,
        /// then Add. Choose Other..., which opens the system's file panel, is never pressed.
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

        /// Adds Calculator through the Add an app sheet: search, pick its row, Add.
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

        /// Adds Calculator to the TextEdit profile through its own chooser, then removes it
        /// with the row's Remove.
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

        // MARK: Keys

        /// The arrow keys move the selection through the profile list. Possibly flaky; see
        /// `.keysToProcess`.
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

        /// The arrow keys in the chooser's search field move the selection through its rows.
        /// Possibly flaky; see `.keysToProcess`.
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

        /// The arrow keys move the selection through a profile's apps. Possibly flaky; see
        /// `.keysToProcess`.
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
