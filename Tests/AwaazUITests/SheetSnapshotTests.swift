import AwaazCore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// Every sheet on its own, at its own width and the height it asks for, in light and dark:
    /// a sheet is presented by a window, which an offscreen render has none of, so each is
    /// rendered as the page would present it.
    @MainActor
    @Suite("Sheet snapshots")
    struct SheetSnapshots {
        @Test func addWordEmpty() async throws {
            try await UIWorld.run { world in
                assertSheet(wordSheet(world, draft: nil), named: "addWord-empty")
            }
        }

        @Test func addWordFilled() async throws {
            try await UIWorld.run { world in
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = "cloud code"
                draft.written = "Claude Code"
                assertSheet(wordSheet(world, draft: draft), named: "addWord-filled")
            }
        }

        /// Heard is the typed replacement's, so the sheet says it is taken and Add stays off.
        @Test func addWordTaken() async throws {
            try await UIWorld.run { world in
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = E2EFixture.typed.spoken
                draft.written = "Awaaz"
                assertSheet(wordSheet(world, draft: draft), named: "addWord-taken")
            }
        }

        @Test func editWord() async throws {
            try await UIWorld.run { world in
                let row = try #require(world.replacements.first { $0.heard == "tail scale" })
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: row), rows: world.replacements,
                    save: { _ in })
                assertSheet(sheet, named: "editWord")
            }
        }

        @Test func addSnippet() async throws {
            try await UIWorld.run { world in
                let snippets = DictionaryRows.snippets(from: world.appState.vocabulary.vocabulary)
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .snippet, row: nil), rows: snippets, save: { _ in })
                assertSheet(sheet, named: "addSnippet")
            }
        }

        /// Add an app from the Apps page header, TextEdit marked as having a profile.
        @Test func addApp() async throws {
            try await UIWorld.run { _ in
                let sheet = AppChooserSheet(
                    title: "Add an app",
                    message: "Give it a profile of its own, so dictation reads its way there.",
                    marked: [E2EFixture.textEdit.bundleID: "In TextEdit"],
                    identifier: "apps.addApp", catalog: UIWorld.catalog, choose: { _, _ in })
                assertSheet(sheet, named: "addApp", width: Brand.Sheet.wideWidth)
            }
        }

        /// Add an app to a profile, the apps it lists already marked Added.
        @Test func addAppToProfile() async throws {
            try await UIWorld.run { _ in
                let sheet = AppChooserSheet(
                    title: "Add an app to this profile",
                    message: "Dictation in it then reads the way this profile says.",
                    excluded: Set(E2EFixture.textEditProfile.bundleIDs),
                    identifier: "apps.profileApps.addApp", catalog: UIWorld.catalog,
                    choose: { _, _ in })
                assertSheet(sheet, named: "addAppToProfile", width: Brand.Sheet.wideWidth)
            }
        }

        @Test func removeAllLearnedConfirm() async throws {
            try await UIWorld.run { world in
                let learned = world.replacements.filter(\.isLearned).count
                let sheet = AwaazConfirmSheet(
                    confirmation: DictionaryPage.removeAllLearnedConfirmation(
                        learnedCount: learned),
                    confirm: {})
                assertSheet(sheet, named: "removeAllLearned")
            }
        }

        @Test func deleteAllConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: PrivacyPage.deleteAllConfirmation, confirm: {})
                assertSheet(sheet, named: "deleteAll")
            }
        }

        @Test func deleteTakesConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: HistoryView.deleteConfirmation(count: 3), confirm: {})
                assertSheet(sheet, named: "deleteTakes")
            }
        }

        @Test func deleteProfileConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: AppsPage.deleteConfirmation(for: E2EFixture.textEditProfile),
                    confirm: {})
                assertSheet(sheet, named: "deleteProfile")
            }
        }

        /// Keep takes for, switched to a shorter window that would delete takes.
        @Test func keepTakesConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: KeepTakesQuestion(retention: .sevenDays, count: 128)
                        .confirmation, confirm: {})
                assertSheet(sheet, named: "keepTakes")
            }
        }

        /// Keep takes for, switched to Don't keep.
        @Test func keepTakesDontKeepConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: KeepTakesQuestion(retention: .dontKeep, count: 1).confirmation,
                    confirm: {})
                assertSheet(sheet, named: "keepTakes-dontKeep")
            }
        }

        private func wordSheet(_ world: UIWorld, draft: DictionaryDraft?) -> DictionaryWordSheet {
            DictionaryWordSheet(
                request: .init(kind: .replacement, row: nil), rows: world.replacements,
                draft: draft, save: { _ in })
        }

        private func assertSheet<V: View>(
            _ sheet: V, named name: String, width: CGFloat = Brand.Sheet.width,
            fileID: StaticString = #fileID,
            filePath: StaticString = #filePath, testName: String = #function,
            line: UInt = #line, column: UInt = #column
        ) {
            Snapshots.assertScreens(
                sheet, size: .width(width), named: name, fileID: fileID,
                filePath: filePath, testName: testName, line: line, column: column)
        }
    }
}
