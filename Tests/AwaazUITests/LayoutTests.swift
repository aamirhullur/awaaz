import AppKit
import AwaazCore
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// "The UI is fine" beyond the pixels: no label is cut short with an ellipsis on any page at
    /// the size the window opens at or the smallest it allows, on any Settings tab, or in any
    /// sheet. Read from the renders with Vision; light only, as dark lays out the same.
    @MainActor
    @Suite("Layout")
    struct Layout {
        @Test func designedEllipsesAreNotTruncation() {
            #expect(!TextCheck.isTruncated("Export All..."))
            #expect(!TextCheck.isTruncated("Remove All Learned Words..."))
            #expect(TextCheck.isTruncated("Remove All Learn..."))
            #expect(TextCheck.isTruncated("Not pasted. The focused field is a passw\u{2026}"))
        }

        @Test(arguments: Page.allCases)
        func noLabelIsCutShortOnAPage(page: Page) async throws {
            try await UIWorld.run { world in
                world.appState.page = page
                world.appState.history.select(E2EFixture.missedTodayID, scroll: false)
                world.appState.history.pasteAgainAction = { _ in .refused }
                await world.appState.history.pasteAgain(E2EFixture.missedTodayID)
                for size in Snapshots.WindowSize.allCases {
                    world.appState.appsProfileID = E2EFixture.textEditProfile.id
                    try expectNothingCutShort(
                        world.environment(MainWindow()), size: .fixed(size.size),
                        "\(page.rawValue) at \(size.rawValue)")
                }
            }
        }

        @Test(arguments: DictionaryRows.Tab.allCases)
        func noLabelIsCutShortOnADictionaryTab(tab: DictionaryRows.Tab) async throws {
            try await UIWorld.run { world in
                world.appState.page = .dictionary
                world.appState.vocabulary.tab = tab
                try expectNothingCutShort(
                    world.environment(MainWindow()),
                    size: .fixed(Brand.Window.mainMinimumSize), "dictionary \(tab.title)")
            }
        }

        @Test(arguments: SettingsTab.allCases)
        func noLabelIsCutShortInSettings(tab: SettingsTab) async throws {
            try await UIWorld.run { world in
                world.defaults.set(tab.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                try expectNothingCutShort(
                    world.environment(MainWindow()),
                    size: .fixed(Brand.Window.mainMinimumSize), "settings \(tab.title)")
            }
        }

        @Test func noLabelIsCutShortInASheet() async throws {
            try await UIWorld.run { world in
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = E2EFixture.typed.spoken
                draft.written = "Awaaz"
                let sheets: [(String, AnyView, CGFloat)] = [
                    (
                        "add a word, taken",
                        AnyView(
                            DictionaryWordSheet(
                                request: .init(kind: .replacement, row: nil),
                                rows: world.replacements, draft: draft, save: { _ in })),
                        Brand.Sheet.width
                    ),
                    (
                        "add an app",
                        AnyView(
                            AppChooserSheet(
                                title: "Add an app", message: "Give it a profile of its own.",
                                marked: [E2EFixture.textEdit.bundleID: "In TextEdit"],
                                identifier: "apps.addApp", catalog: UIWorld.catalog,
                                choose: { _, _ in })),
                        Brand.Sheet.wideWidth
                    ),
                    (
                        "remove all learned",
                        AnyView(
                            AwaazConfirmSheet(
                                confirmation: DictionaryPage.removeAllLearnedConfirmation(
                                    learnedCount: 3), confirm: {})),
                        Brand.Sheet.width
                    ),
                ]
                for (name, sheet, width) in sheets {
                    try expectNothingCutShort(sheet, size: .width(width), name)
                }
            }
        }

        private func expectNothingCutShort<V: View>(
            _ view: V, size: Offscreen.Size, _ screen: String,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws {
            let image = Offscreen.image(view, size: size, appearance: .light)
            let cut = try TextCheck.truncatedLines(in: image)
            #expect(cut.isEmpty, "cut short on \(screen): \(cut)", sourceLocation: sourceLocation)
        }
    }
}
