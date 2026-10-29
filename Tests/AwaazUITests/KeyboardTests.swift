import AwaazCore
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    /// The keys, offscreen: no key event is posted. Each check reads the shortcut a control
    /// carries, or calls the command handler a key would reach (Escape, the arrow keys), as
    /// ViewInspector finds them on the view.
    @MainActor
    @Suite("Keyboard")
    struct Keyboard {
        /// Return adds and Escape cancels in Add a word: Add is the default action and Cancel
        /// the cancel action.
        @Test func aSheetsPrimaryActionTakesReturnAndCancelTakesEscape() async throws {
            try await UIWorld.run { world in
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: nil), rows: world.replacements,
                    save: { _ in })
                let view = try sheet.inspect()
                let add = try view.find(
                    viewWithAccessibilityIdentifier: "dictionary.addWord.confirm")
                let cancel = try view.find(
                    viewWithAccessibilityIdentifier: "dictionary.addWord.sheet.cancel")
                #expect(add.keyboardShortcut() == .defaultAction)
                #expect(cancel.keyboardShortcut() == .cancelAction)
            }
        }

        /// Return never deletes: a confirmation's destructive button has no shortcut, and Cancel
        /// keeps Escape.
        @Test func returnNeverConfirmsADeletion() throws {
            let confirmations = [
                PrivacyPage.deleteAllConfirmation,
                DictionaryPage.removeAllLearnedConfirmation(learnedCount: 2),
                HistoryView.deleteConfirmation(count: 2),
                AppsPage.deleteConfirmation(for: E2EFixture.textEditProfile),
                KeepTakesQuestion(retention: .sevenDays, count: 2).confirmation,
            ]
            for confirmation in confirmations {
                let view = try AwaazConfirmSheet(confirmation: confirmation, confirm: {}).inspect()
                let confirm = try view.find(
                    viewWithAccessibilityIdentifier: "\(confirmation.identifier).confirm")
                let cancel = try view.find(
                    viewWithAccessibilityIdentifier: "\(confirmation.identifier).cancel")
                #expect(confirm.keyboardShortcut() == nil, "\(confirmation.identifier)")
                #expect(cancel.keyboardShortcut() == .cancelAction, "\(confirmation.identifier)")
            }
        }

        /// Escape on a sheet runs its cancel, whichever control has the focus.
        @Test func escapeCancelsASheet() throws {
            var cancelled = false
            let sheet = AwaazSheet(
                title: "Add a word", identifier: "test.sheet",
                action: .init(title: "Add", identifier: "test.confirm", perform: {}),
                cancel: { cancelled = true }
            ) {
                EmptyView()
            }
            try sheet.inspect().vStack().callOnExitCommand()
            #expect(cancelled)
        }

        /// Command 1 to 6 pick the Settings tabs in order.
        @Test func commandNumberPicksASettingsTab() throws {
            var selection = SettingsTab.general
            let tabs = SettingsTab.allCases
            let strip = SettingsTabBar(
                tabs: tabs, selection: Binding(get: { selection }, set: { selection = $0 }))
            let view = try strip.inspect()
            for (index, tab) in tabs.enumerated() {
                let button = try view.find(
                    viewWithAccessibilityIdentifier: "settings.tab.\(tab.rawValue)")
                #expect(
                    button.keyboardShortcut()
                        == KeyboardShortcut(
                            KeyEquivalent(Character("\(index + 1)")), modifiers: .command),
                    "\(tab)")
                try button.button().tap()
                #expect(selection == tab)
            }
        }

        /// Command C copies the open take on the Takes page.
        @Test func commandCCopiesTheSelectedTake() async throws {
            try await UIWorld.run { world in
                let row = try #require(world.take(6))
                let detail = world.environment(
                    HistoryDetailView(
                        row: row, model: world.appState.history, playback: AudioPlayback()))
                let copy = try detail.inspect()
                    .find(viewWithAccessibilityIdentifier: "takes.copy")
                #expect(copy.keyboardShortcut() == KeyboardShortcut("c"))
            }
        }

        /// Command F, carried by the search field's glass, puts the focus in the Dictionary's
        /// search.
        @Test func commandFFocusesTheDictionarySearch() async throws {
            try await UIWorld.run { world in
                let page = try world.environment(DictionaryPage()).inspect()
                let focus = try page.find(
                    viewWithAccessibilityIdentifier: "dictionary.search.focus")
                #expect(focus.keyboardShortcut() == KeyboardShortcut("f"))
                try focus.button().tap()
            }
        }

        /// Escape in the Dictionary's search empties it.
        @Test func escapeClearsTheDictionarySearch() throws {
            var query = "scale"
            let field = PageSearchField(
                query: Binding(get: { query }, set: { query = $0 }))
            try field.inspect().find(ViewType.HStack.self).callOnExitCommand()
            #expect(query.isEmpty)
        }

        /// Space plays the selected take.
        @Test func spacePlaysTheTake() async throws {
            try await UIWorld.run { world in
                let row = try #require(world.take(6))
                let detail = world.environment(
                    HistoryDetailView(
                        row: row, model: world.appState.history, playback: AudioPlayback()))
                let play = try detail.inspect().find(viewWithAccessibilityIdentifier: "takes.play")
                #expect(play.keyboardShortcut() == KeyboardShortcut(.space, modifiers: []))
            }
        }

        /// The arrow keys step the level slider and save the profile at each stop, never past
        /// either end.
        @Test func arrowKeysStepTheLevel() throws {
            var level = AppProfile.RewriteLevel.light
            let slider = LevelSlider(level: Binding(get: { level }, set: { level = $0 }))
            try slider.inspect().vStack().callOnMoveCommand(.right)
            #expect(level == .standard)
            try LevelSlider(level: Binding(get: { level }, set: { level = $0 })).inspect().vStack()
                .callOnMoveCommand(.right)
            #expect(level == .full)
            try LevelSlider(level: Binding(get: { level }, set: { level = $0 })).inspect().vStack()
                .callOnMoveCommand(.right)
            #expect(level == .full)
            try LevelSlider(level: Binding(get: { level }, set: { level = $0 })).inspect().vStack()
                .callOnMoveCommand(.left)
            #expect(level == .standard)
        }
    }
}
