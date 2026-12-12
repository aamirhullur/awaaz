import AppKit
import AwaazCore
import CoreML
import Foundation
import SwiftUI
import Testing
import Vision

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D288
    @MainActor
    @Suite("Layout")
    struct Layout {
        @Test func designedEllipsesAreNotTruncation() {
            #expect(!TextCheck.isTruncated("Export All..."))
            #expect(!TextCheck.isTruncated("Remove All Learned Words..."))
            #expect(TextCheck.isTruncated("Remove All Learn..."))
            #expect(TextCheck.isTruncated("Not pasted. The focused field is a passw\u{2026}"))
        }

        @Test func textIsReadOnTheCPU() throws {
            let request = try TextCheck.request()
            let stages = try request.supportedComputeStageDevices.keys
            #expect(!stages.isEmpty)
            for stage in stages {
                let device = request.computeDevice(for: stage)
                #expect(
                    device.map { if case .cpu = $0 { true } else { false } } == true,
                    "\(stage.rawValue) runs on \(String(describing: device))")
            }
        }

        @Test(.readsText) func aCutLabelIsSeen() throws {
            let label = Text("Remove every learned word from the dictionary now").lineLimit(1)
                .frame(width: 160).padding()
            let image = Offscreen.image(label, size: .width(200), appearance: .light)
            #expect(try TextCheck.truncatedLines(in: image) == ["Remove every learned w..."])
        }

        @Test(.readsText, arguments: Page.allCases)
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

        @Test(.readsText, arguments: DictionaryRows.Tab.allCases)
        func noLabelIsCutShortOnADictionaryTab(tab: DictionaryRows.Tab) async throws {
            try await UIWorld.run { world in
                world.appState.page = .dictionary
                world.appState.vocabulary.tab = tab
                try expectNothingCutShort(
                    world.environment(MainWindow()),
                    size: .fixed(Brand.Window.mainMinimumSize), "dictionary \(tab.title)")
            }
        }

        @Test(.readsText, arguments: SettingsTab.allCases)
        func noLabelIsCutShortInSettings(tab: SettingsTab) async throws {
            try await UIWorld.run { world in
                world.defaults.set(tab.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                try expectNothingCutShort(
                    world.environment(MainWindow()),
                    size: .fixed(Brand.Window.mainMinimumSize), "settings \(tab.title)")
            }
        }

        @Test(.readsText) func noLabelIsCutShortInASheet() async throws {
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
