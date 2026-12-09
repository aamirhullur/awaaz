import AwaazCore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D297
    @MainActor
    @Suite("Sheet snapshots")
    struct SheetSnapshots {
        @Test func addWordEmpty() async throws {
            try await UIWorld.run { world in
                captureSheet(wordSheet(world, draft: nil), named: "addWord-empty")
            }
        }

        @Test func addWordFilled() async throws {
            try await UIWorld.run { world in
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = "cloud code"
                draft.written = "Claude Code"
                captureSheet(wordSheet(world, draft: draft), named: "addWord-filled")
            }
        }

        @Test func addWordTaken() async throws {
            try await UIWorld.run { world in
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = E2EFixture.typed.spoken
                draft.written = "Awaaz"
                captureSheet(wordSheet(world, draft: draft), named: "addWord-taken")
            }
        }

        @Test func editWord() async throws {
            try await UIWorld.run { world in
                let row = try #require(world.replacements.first { $0.heard == "tail scale" })
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: row), rows: world.replacements,
                    save: { _ in })
                captureSheet(sheet, named: "editWord")
            }
        }

        @Test func addSnippet() async throws {
            try await UIWorld.run { world in
                let snippets = DictionaryRows.snippets(from: world.appState.vocabulary.vocabulary)
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .snippet, row: nil), rows: snippets, save: { _ in })
                captureSheet(sheet, named: "addSnippet")
            }
        }

        @Test func addApp() async throws {
            try await UIWorld.run { _ in
                let sheet = AppChooserSheet(
                    title: "Add an app",
                    message: "Give it a profile of its own, so dictation reads its way there.",
                    marked: [E2EFixture.textEdit.bundleID: "In TextEdit"],
                    identifier: "apps.addApp", catalog: UIWorld.catalog, choose: { _, _ in })
                captureSheet(sheet, named: "addApp", width: Brand.Sheet.wideWidth)
            }
        }

        @Test func addAppToProfile() async throws {
            try await UIWorld.run { _ in
                let sheet = AppChooserSheet(
                    title: "Add an app to this profile",
                    message: "Dictation in it then reads the way this profile says.",
                    excluded: Set(E2EFixture.textEditProfile.bundleIDs),
                    identifier: "apps.profileApps.addApp", catalog: UIWorld.catalog,
                    choose: { _, _ in })
                captureSheet(sheet, named: "addAppToProfile", width: Brand.Sheet.wideWidth)
            }
        }

        @Test func removeAllLearnedConfirm() async throws {
            try await UIWorld.run { world in
                let learned = world.replacements.filter(\.isLearned).count
                let sheet = AwaazConfirmSheet(
                    confirmation: DictionaryPage.removeAllLearnedConfirmation(
                        learnedCount: learned),
                    confirm: {})
                captureSheet(sheet, named: "removeAllLearned")
            }
        }

        @Test func deleteAllConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: PrivacyPage.deleteAllConfirmation, confirm: {})
                captureSheet(sheet, named: "deleteAll")
            }
        }

        @Test func deleteTakesConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: HistoryView.deleteConfirmation(count: 3), confirm: {})
                captureSheet(sheet, named: "deleteTakes")
            }
        }

        @Test func deleteProfileConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: AppsPage.deleteConfirmation(for: E2EFixture.textEditProfile),
                    confirm: {})
                captureSheet(sheet, named: "deleteProfile")
            }
        }

        @Test func keepTakesConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: KeepTakesQuestion(retention: .sevenDays, count: 128)
                        .confirmation, confirm: {})
                captureSheet(sheet, named: "keepTakes")
            }
        }

        @Test func keepTakesDontKeepConfirm() async throws {
            try await UIWorld.run { _ in
                let sheet = AwaazConfirmSheet(
                    confirmation: KeepTakesQuestion(retention: .dontKeep, count: 1).confirmation,
                    confirm: {})
                captureSheet(sheet, named: "keepTakes-dontKeep")
            }
        }

        private func wordSheet(_ world: UIWorld, draft: DictionaryDraft?) -> DictionaryWordSheet {
            DictionaryWordSheet(
                request: .init(kind: .replacement, row: nil), rows: world.replacements,
                draft: draft, save: { _ in })
        }

        private func captureSheet<V: View>(
            _ sheet: V, named name: String, width: CGFloat = Brand.Sheet.width,
            filePath: StaticString = #filePath, testName: String = #function,
            sourceLocation: SourceLocation = #_sourceLocation
        ) {
            Snapshots.captureScreens(
                sheet, size: .width(width), named: name, filePath: filePath,
                testName: testName, sourceLocation: sourceLocation)
        }
    }
}
