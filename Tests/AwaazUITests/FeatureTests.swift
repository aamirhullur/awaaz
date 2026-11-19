import AwaazCore
import AwaazStore
import Foundation
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    /// The windows' controls driven through their views with ViewInspector, which reads a view's
    /// body without rendering it: find a button by identifier or title, tap it, and check what
    /// the models and the store did. Nothing that copies to the clipboard, opens a window or a
    /// panel, or registers a login item is tapped.
    @MainActor
    @Suite("Features")
    struct Features {
        // MARK: Menu

        /// Show Pill in Screenshots stays on across a relaunch until it is turned off; it used
        /// to switch itself off at every launch, so each release hid the pill again (2026-11-12).
        @Test func showPillInScreenshotsIsKeptAcrossLaunches() async throws {
            try await UIWorld.run { world in
                #expect(!world.appState.pillInScreenshots)
                world.appState.pillInScreenshots = true
                let relaunched = AppState(
                    offscreen: world.store, defaults: world.defaults,
                    storeDirectory: UIWorld.shownStoreDirectory)
                #expect(relaunched.pillInScreenshots, "on stays on after a relaunch")
                relaunched.pillInScreenshots = false
                let again = AppState(
                    offscreen: world.store, defaults: world.defaults,
                    storeDirectory: UIWorld.shownStoreDirectory)
                #expect(!again.pillInScreenshots, "off stays off after a relaunch")
            }
        }

        // MARK: Navigation

        @Test func allTakesOnTodayOpensTakes() async throws {
            try await UIWorld.run { world in
                let page = world.environment(TodayPage())
                try page.inspect().find(viewWithAccessibilityIdentifier: "today.link.takes")
                    .button().tap()
                #expect(world.appState.page == .takes)
            }
        }

        @Test func dictionaryOnTodayOpensTheDictionary() async throws {
            try await UIWorld.run { world in
                let page = world.environment(TodayPage())
                try page.inspect()
                    .find(viewWithAccessibilityIdentifier: "today.link.learned on its own")
                    .button().tap()
                #expect(world.appState.page == .dictionary)
            }
        }

        /// A take's profile chip opens Apps on that take's profile.
        @Test func aTakesProfileOpensInApps() async throws {
            try await UIWorld.run { world in
                let row = try #require(world.take(4))
                world.appState.openProfile(of: row)
                #expect(world.appState.page == .apps)
                #expect(world.appState.appsProfileID == E2EFixture.textEditProfile.id)
            }
        }

        // MARK: Dictionary

        @Test func addAWordStaysOffUntilSomethingIsTyped() async throws {
            try await UIWorld.run { world in
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: nil), rows: world.replacements,
                    save: { _ in Issue.record("an empty sheet saved") })
                let add = try sheet.inspect()
                    .find(viewWithAccessibilityIdentifier: "dictionary.addWord.confirm").button()
                #expect(add.isDisabled())
            }
        }

        @Test func addAWordAddsItToTheDictionary() async throws {
            try await UIWorld.run { world in
                let vocabulary = world.appState.vocabulary
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = "cloud code"
                draft.written = "Claude Code"
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: nil), rows: world.replacements,
                    draft: draft, save: vocabulary.apply)
                let add = try sheet.inspect()
                    .find(viewWithAccessibilityIdentifier: "dictionary.addWord.confirm").button()
                #expect(!add.isDisabled())
                try add.tap()
                #expect(
                    vocabulary.vocabulary.typedReplacements.contains(
                        Replacement(spoken: "cloud code", written: "Claude Code")))
                #expect(world.replacements.contains { $0.heard == "cloud code" })
            }
        }

        /// A heard side another row has: the sheet says so and Add stays off.
        @Test func addAWordRefusesATakenHeardSide() async throws {
            try await UIWorld.run { world in
                var draft = DictionaryDraft(kind: .replacement)
                draft.heard = E2EFixture.typed.spoken
                draft.written = "Awaaz"
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: nil), rows: world.replacements,
                    draft: draft, save: { _ in Issue.record("a taken pair saved") })
                let view = try sheet.inspect()
                let problem = try view.find(
                    viewWithAccessibilityIdentifier: "dictionary.addWord.problem")
                #expect(try problem.text().string().contains(E2EFixture.typed.spoken))
                #expect(
                    try view.find(viewWithAccessibilityIdentifier: "dictionary.addWord.confirm")
                        .button().isDisabled())
            }
        }

        @Test func editWordSavesTheNewWrittenSide() async throws {
            try await UIWorld.run { world in
                let vocabulary = world.appState.vocabulary
                let row = try #require(world.replacements.first { $0.heard == "get hub" })
                var draft = DictionaryDraft(kind: .replacement, editing: row)
                draft.written = "GitHub Enterprise"
                let sheet = DictionaryWordSheet(
                    request: .init(kind: .replacement, row: row), rows: world.replacements,
                    draft: draft, save: vocabulary.apply)
                try sheet.inspect()
                    .find(viewWithAccessibilityIdentifier: "dictionary.editWord.confirm")
                    .button().tap()
                #expect(world.replacements.contains { $0.written == "GitHub Enterprise" })
                #expect(!world.replacements.contains { $0.written == "GitHub" })
            }
        }

        @Test func aTabPicksItsList() async throws {
            var tab = DictionaryRows.Tab.all
            let bar = DictionaryTabBar(
                selection: Binding(get: { tab }, set: { tab = $0 }), count: { _ in 1 }
            ) { EmptyView() }
            try bar.inspect().find(viewWithAccessibilityIdentifier: "dictionary.tab.snippets")
                .button().tap()
            #expect(tab == .snippets)
            try bar.inspect().find(viewWithAccessibilityIdentifier: "dictionary.tab.neverLearn")
                .button().tap()
            #expect(tab == .neverLearn)
        }

        /// Each tab lists its own rows: Learned only what was learned, Snippets and Never learn
        /// their own lists.
        @Test(arguments: [
            (DictionaryRows.Tab.all, "dictionary.replacements", 6),
            (.learned, "dictionary.replacements", 4),
            (.snippets, "dictionary.snippets", 2),
            (.neverLearn, "dictionary.neverLearn", 1),
        ])
        func aTabFiltersTheRows(tab: DictionaryRows.Tab, list: String, rows: Int) async throws {
            try await UIWorld.run { world in
                world.appState.vocabulary.tab = tab
                let page = try world.environment(DictionaryPage()).inspect()
                let prefix = "\(list).row."
                let found = page.findAll(where: { view in
                    guard let id = try? view.accessibilityIdentifier() else { return false }
                    return id.hasPrefix(prefix) && !id.hasSuffix(".edit")
                        && !id.hasSuffix(".remove")
                })
                #expect(found.count == rows)
                let others = [
                    "dictionary.replacements", "dictionary.snippets", "dictionary.neverLearn",
                ]
                for other in others where other != list {
                    #expect(throws: (any Error).self) {
                        try page.find(viewWithAccessibilityIdentifier: other)
                    }
                }
            }
        }

        /// The strip's learned count is the Learned tab's: a learned word put back (removed, so
        /// on Never learn) leaves both and is counted as put back, while the health counts
        /// still have it as learned.
        @Test func theStripCountsWhatTheLearnedTabLists() async throws {
            try await UIWorld.run { world in
                let vocabulary = world.appState.vocabulary
                let row = try #require(world.replacements.first { $0.heard == "tail scale" })
                vocabulary.apply(try DictionaryRows.replacementEdits(from: row, to: nil, among: []))
                vocabulary.reload()
                #expect(vocabulary.health.learned == 3)
                vocabulary.tab = .learned
                let page = try world.environment(DictionaryPage()).inspect()
                let rows = page.findAll(where: { view in
                    guard let id = try? view.accessibilityIdentifier() else { return false }
                    return id.hasPrefix("dictionary.replacements.row.") && !id.hasSuffix(".edit")
                        && !id.hasSuffix(".remove")
                })
                #expect(rows.count == 3)
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "dictionary.tab.learned")
                        .accessibilityLabel().string() == "Learned, \(rows.count)")
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "dictionary.learnStrip.counts")
                        .accessibilityLabel().string()
                        == "\(rows.count) learned from your fixes, 2 put back by you")
            }
        }

        /// The header's search filters whichever tab is in front, and every tab's count.
        @Test(arguments: [
            (DictionaryRows.Tab.all, "dictionary.replacements", "scale", 1),
            (.learned, "dictionary.replacements", "hub", 1),
            (.snippets, "dictionary.snippets", "sam", 1),
            (.neverLearn, "dictionary.neverLearn", "there", 1),
            (.all, "dictionary.replacements", "sam", 0),
        ])
        func theSearchFiltersEveryTab(
            tab: DictionaryRows.Tab, list: String, query: String, rows: Int
        ) async throws {
            try await UIWorld.run { world in
                world.appState.vocabulary.tab = tab
                world.appState.vocabulary.query = query
                let page = try world.environment(DictionaryPage()).inspect()
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "dictionary.search")
                        .textField().input() == query)
                let prefix = "\(list).row."
                let found = page.findAll(where: { view in
                    guard let id = try? view.accessibilityIdentifier() else { return false }
                    return id.hasPrefix(prefix) && !id.hasSuffix(".edit")
                        && !id.hasSuffix(".remove")
                })
                #expect(found.count == rows)
                #expect(
                    try page.find(
                        viewWithAccessibilityIdentifier: "dictionary.tab.\(tab.accessibilityKey)"
                    )
                    .accessibilityLabel().string() == "\(tab.title), \(rows)")
            }
        }

        /// The header's filter narrows the Replacements rows and the tabs that list them.
        @Test(arguments: [
            (DictionaryFilter.words, ["word:Parakeet", "word:SwiftUI"]),
            (
                .replacements,
                [
                    "replacement:awaz", "replacement:flicker pro", "replacement:get hub",
                    "replacement:tail scale",
                ]
            ),
        ])
        func theFilterNarrowsTheReplacements(
            filter: DictionaryFilter, keys: [String]
        ) async throws {
            try await UIWorld.run { world in
                world.appState.vocabulary.filter = filter
                let page = try world.environment(DictionaryPage()).inspect()
                #expect(
                    Self.dictionaryRows(in: page)
                        == keys.map { "dictionary.replacements.row." + $0 })
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "dictionary.tab.all")
                        .accessibilityLabel().string() == "All, \(keys.count)")
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "dictionary.filter")
                        .accessibilityValue().string() == filter.title)
            }
        }

        /// The header's sort orders the rows: newest first by when a row was added, any saved
        /// before awaaz kept track, which have no date, after them.
        @Test func theSortOrdersTheReplacements() async throws {
            try await UIWorld.run { world in
                let model = world.appState.vocabulary
                model.sort = .newest
                let page = try world.environment(DictionaryPage()).inspect()
                let dated = model.replacementRows.filter { $0.history?.createdAt != nil }
                    .sorted {
                        ($0.history?.createdAt ?? .distantPast)
                            > ($1.history?.createdAt ?? .distantPast)
                    }
                let undated = model.replacementRows.filter { $0.history?.createdAt == nil }
                #expect(!dated.isEmpty)
                #expect(
                    Self.dictionaryRows(in: page)
                        == (dated + undated).map { "dictionary.replacements.row." + $0.id })
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "dictionary.sort")
                        .accessibilityValue().string() == "Newest added")
            }
        }

        /// The filter is the Replacements rows' alone, and a tab offers only the sorts its rows
        /// can take: Snippets has neither to pick from.
        @Test func theFilterAndTheSortAreOffWhereATabHasNoneToPick() async throws {
            try await UIWorld.run { world in
                let model = world.appState.vocabulary
                model.filter = .words
                model.sort = .mostUsed
                model.tab = .snippets
                let page = try world.environment(DictionaryPage()).inspect()
                let filter = try page.find(viewWithAccessibilityIdentifier: "dictionary.filter")
                let sort = try page.find(viewWithAccessibilityIdentifier: "dictionary.sort")
                #expect(filter.isDisabled())
                #expect(try filter.accessibilityValue().string() == "All kinds")
                #expect(sort.isDisabled())
                #expect(try sort.accessibilityValue().string() == "A to Z")
                #expect(Self.dictionaryRows(in: page, list: "dictionary.snippets").count == 2)
                model.tab = .neverLearn
                let neverLearn = try world.environment(DictionaryPage()).inspect()
                #expect(
                    try !neverLearn.find(viewWithAccessibilityIdentifier: "dictionary.sort")
                        .isDisabled())
            }
        }

        /// The sort picked last is the one the page opens with.
        @Test func thePageOpensWithTheSortPickedLast() async throws {
            try await UIWorld.run { world in
                DictionarySort.mostUsed.save(to: world.defaults)
                #expect(world.appState.vocabulary.sort == .name)
                Offscreen.host(
                    world.environment(DictionaryPage()),
                    size: .fixed(Brand.Window.mainMinimumSize), appearance: .light
                ) { _ in
                    #expect(world.appState.vocabulary.sort == .mostUsed)
                }
            }
        }

        /// The identifiers of a Dictionary list's rows, top to bottom.
        private static func dictionaryRows(
            in page: InspectableView<ViewType.ClassifiedView>,
            list: String = "dictionary.replacements"
        ) -> [String] {
            page.findAll(where: { view in
                guard let id = try? view.accessibilityIdentifier() else { return false }
                return id.hasPrefix("\(list).row.") && !id.hasSuffix(".edit")
                    && !id.hasSuffix(".remove")
            })
            .compactMap { try? $0.accessibilityIdentifier() }
        }

        /// The search is on the page, in the header of Dictionary and of Takes, never in the
        /// toolbar.
        @Test func searchIsOnThePageNotInTheToolbar() async throws {
            try await UIWorld.run { world in
                let dictionary = try world.environment(DictionaryPage()).inspect()
                _ = try dictionary.find(viewWithAccessibilityIdentifier: "dictionary.search")
                #expect(!dictionary.hasSearchable())
                let takes = try world.environment(HistoryView(model: world.appState.history))
                    .inspect()
                _ = try takes.find(viewWithAccessibilityIdentifier: "takes.search")
                for page in [
                    AnyView(HistoryView(model: world.appState.history)), AnyView(TodayPage()),
                    AnyView(AppsPage()), AnyView(PrivacyPage()),
                ] {
                    #expect(try !world.environment(page).inspect().hasSearchable())
                }
            }
        }

        @Test func removeAllLearnedKeepsTheTypedWords() async throws {
            try await UIWorld.run { world in
                let vocabulary = world.appState.vocabulary
                let sheet = AwaazConfirmSheet(
                    confirmation: DictionaryPage.removeAllLearnedConfirmation(learnedCount: 3),
                    confirm: vocabulary.removeAllLearned)
                try sheet.inspect()
                    .find(
                        viewWithAccessibilityIdentifier: "dictionary.removeAllLearned.sheet.confirm"
                    )
                    .button().tap()
                #expect(!world.replacements.contains { $0.isLearned })
                #expect(world.replacements.contains { $0.heard == E2EFixture.typed.spoken })
                #expect(vocabulary.vocabulary.neverLearn.count == 1)
            }
        }

        // MARK: Apps

        @Test(arguments: AppProfile.RewriteLevel.allCases)
        func aLevelStopSavesTheProfile(level: AppProfile.RewriteLevel) async throws {
            try await UIWorld.run { world in
                let profiles = world.appState.profiles
                var profile = E2EFixture.textEditProfile
                profile.rewriteLevel = level == .full ? .light : .full
                profiles.save(profile)
                let editor = ProfileEditor(profile: profile, save: profiles.save, delete: nil)
                try editor.inspect().find(button: level.title).tap()
                let saved = try #require(profiles.profiles.first { $0.id == profile.id })
                #expect(saved.rewriteLevel == level)
            }
        }

        @Test func listsTurnsOffForTheProfile() async throws {
            try await UIWorld.run { world in
                let profiles = world.appState.profiles
                let profile = E2EFixture.textEditProfile
                let editor = ProfileEditor(profile: profile, save: profiles.save, delete: nil)
                try editor.inspect().find(viewWithAccessibilityIdentifier: "apps.profile.lists")
                    .toggle().tap()
                let saved = try #require(profiles.profiles.first { $0.id == profile.id })
                #expect(!saved.allowsLists)
            }
        }

        /// Delete Profile... and the Delete key on the list ask first: the profile stays until
        /// the confirmation's Delete.
        @Test func deleteProfileAsksFirst() async throws {
            try await UIWorld.run { world in
                let profiles = world.appState.profiles
                let added = E2EFixture.textEditProfile
                let page = try world.environment(AppsPage(selection: added.id)).inspect()
                #expect(throws: (any Error).self) {
                    try page.find(viewWithAccessibilityIdentifier: "apps.profile.delete.sheet")
                }
                try page.find(viewWithAccessibilityIdentifier: "apps.profile.delete").button()
                    .tap()
                try page.find(viewWithAccessibilityIdentifier: "apps.profileList")
                    .callOnDeleteCommand()
                #expect(profiles.profiles.contains { $0.id == added.id })
            }
        }

        /// The confirmation names the profile, and Cancel keeps it.
        @Test func cancellingDeleteProfileKeepsIt() async throws {
            try await UIWorld.run { world in
                let profiles = world.appState.profiles
                let added = E2EFixture.textEditProfile
                let page = try world.environment(AppsPage(selection: added.id, deleting: added))
                    .inspect()
                let sheet = try page.find(AwaazConfirmSheet.self).actualView()
                #expect(sheet.confirmation.title == "Delete the TextEdit profile?")
                try page.find(viewWithAccessibilityIdentifier: "apps.profile.delete.sheet.cancel")
                    .button().tap()
                #expect(profiles.profiles.contains { $0.id == added.id })
                #expect(try world.store.profiles().contains { $0.id == added.id })
            }
        }

        @Test func confirmingDeleteProfileRemovesIt() async throws {
            try await UIWorld.run { world in
                let profiles = world.appState.profiles
                let added = E2EFixture.textEditProfile
                let page = try world.environment(AppsPage(selection: added.id, deleting: added))
                    .inspect()
                try page.find(viewWithAccessibilityIdentifier: "apps.profile.delete.sheet.confirm")
                    .button().tap()
                #expect(!profiles.profiles.contains { $0.id == added.id })
                #expect(try !world.store.profiles().contains { $0.id == added.id })
            }
        }

        /// Delete Profile... on a profile the person added runs its delete; a built-in one has
        /// none.
        @Test func deleteProfileIsOnlyOnAnAddedProfile() async throws {
            try await UIWorld.run { world in
                let profiles = world.appState.profiles
                let added = E2EFixture.textEditProfile
                let editor = ProfileEditor(
                    profile: added, save: profiles.save,
                    delete: { profiles.delete(id: added.id) })
                try editor.inspect().find(viewWithAccessibilityIdentifier: "apps.profile.delete")
                    .button().tap()
                #expect(!profiles.profiles.contains { $0.id == added.id })
                let builtIn = ProfileEditor(profile: .default, save: profiles.save, delete: nil)
                #expect(throws: (any Error).self) {
                    try builtIn.inspect().find(
                        viewWithAccessibilityIdentifier: "apps.profile.delete")
                }
            }
        }

        // MARK: Settings and the pill

        @Test func showInDockWritesTheSetting() async throws {
            try await UIWorld.run { world in
                let section = world.environment(SettingsGeneralSection())
                #expect(world.appState.presence.showsInDock)
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.general.showInDock")
                    .find(ViewType.Toggle.self).tap()
                #expect(!world.appState.presence.showsInDock)
                #expect(world.defaults.object(forKey: SettingsKey.showsInDock) as? Bool == false)
            }
        }

        @Test func showInMenuBarIsHeldOnWhileTheDockIsOff() async throws {
            try await UIWorld.run { world in
                world.appState.presence.showsInDock = false
                let section = try world.environment(SettingsGeneralSection()).inspect()
                let menuBar = try section.find(
                    viewWithAccessibilityIdentifier: "settings.general.showInMenuBar")
                #expect(try menuBar.find(ViewType.Toggle.self).isDisabled())
                _ = try menuBar.find(text: SettingsGeneralSection.menuBarHeldNote)
                let dock = try section.find(
                    viewWithAccessibilityIdentifier: "settings.general.showInDock")
                #expect(try !dock.find(ViewType.Toggle.self).isDisabled())
                #expect(world.appState.presence.showsInMenuBar)
            }
        }

        @Test func showInDockIsHeldOnWhileTheMenuBarIsOff() async throws {
            try await UIWorld.run { world in
                world.appState.presence.showsInMenuBar = false
                let section = try world.environment(SettingsGeneralSection()).inspect()
                let dock = try section.find(
                    viewWithAccessibilityIdentifier: "settings.general.showInDock")
                #expect(try dock.find(ViewType.Toggle.self).isDisabled())
                _ = try dock.find(text: SettingsGeneralSection.dockHeldNote)
                let menuBar = try section.find(
                    viewWithAccessibilityIdentifier: "settings.general.showInMenuBar")
                #expect(try !menuBar.find(ViewType.Toggle.self).isDisabled())
                #expect(world.appState.presence.showsInDock)
            }
        }

        @Test func bothTogglesAreFreeWhileBothAreOn() async throws {
            try await UIWorld.run { world in
                let section = try world.environment(SettingsGeneralSection()).inspect()
                for id in ["settings.general.showInMenuBar", "settings.general.showInDock"] {
                    let toggle = try section.find(viewWithAccessibilityIdentifier: id)
                        .find(ViewType.Toggle.self)
                    #expect(!toggle.isDisabled())
                }
                #expect(throws: (any Error).self) {
                    try section.find(text: SettingsGeneralSection.menuBarHeldNote)
                }
            }
        }

        /// Pause Listening turns the menu bar icon to its paused look; resuming brings idle back.
        @Test func theMenuBarIconShowsThePause() async throws {
            try await UIWorld.run { world in
                world.appState.isPaused = true
                let paused = try MenuBarLabel(appState: world.appState).inspect()
                    .find(MenuBarStatusIcon.self).actualView()
                #expect(paused.status == .paused)
                world.appState.isPaused = false
                let resumed = try MenuBarLabel(appState: world.appState).inspect()
                    .find(MenuBarStatusIcon.self).actualView()
                #expect(resumed.status == .idle)
            }
        }

        /// A carried take's Done sits in the caption row in place of the hint, so it fades with
        /// the card and arrives with the caption; while listening the row shows the hint.
        @Test func aCarriedTakesDoneIsInTheCaptionRow() async throws {
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.autoHides = false
                model.phase = .listening
                model.setTranscript(committed: "Paste this somewhere", volatile: "")
                let row = {
                    PreviewCaptionRow(
                        model: model, slotWidth: Brand.Panel.traceSlotMaxWidth, isRunning: false,
                        rowWidth: Brand.Panel.cardWidth, showsHint: true)
                }
                let listening = try row().inspect()
                _ = try listening.find(viewWithAccessibilityIdentifier: "pill.hint")
                #expect(throws: (any Error).self) {
                    try listening.find(viewWithAccessibilityIdentifier: "pill.carryDone")
                }
                model.phase = .carrying
                let carrying = try row().inspect()
                _ = try carrying.find(viewWithAccessibilityIdentifier: "pill.carryDone")
                #expect(throws: (any Error).self) {
                    try carrying.find(viewWithAccessibilityIdentifier: "pill.hint")
                }
            }
        }

        @Test func saveAudioWritesTheSetting() async throws {
            try await UIWorld.run { world in
                let section = world.environment(SettingsHistorySection())
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.history.saveAudio")
                    .find(ViewType.Toggle.self).tap()
                #expect(!world.appState.settings.saveAudio)
                let stored = AwaazCore.Settings.load(from: world.defaults)
                #expect(!stored.saveAudio)
            }
        }

        // MARK: Keep takes for

        /// 24 hours would delete the three fixture takes from before yesterday evening, so it
        /// asks, with that count, and the setting holds until the answer.
        @Test func aShorterKeepTakesForAsksWithTheCount() async throws {
            try await UIWorld.run { world in
                try world.environment(SettingsHistorySection()).inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.history.keepTakesFor")
                    .find(button: "24 hours").tap()
                let question = try #require(world.appState.keepTakesQuestion)
                #expect(question == KeepTakesQuestion(retention: .oneDay, count: 3))
                #expect(question.confirmation.title == "Delete 3 takes older than 24 hours?")
                #expect(world.appState.settings.keepTakes == .forever)
                #expect(try world.store.takes(limit: 20).count == world.fixture.takes.count)
            }
        }

        @Test func cancellingKeepTakesForKeepsTheSettingAndTheTakes() async throws {
            try await UIWorld.run { world in
                world.appState.chooseKeepTakes(.oneDay)
                let question = try #require(world.appState.keepTakesQuestion)
                let sheet = AwaazConfirmSheet(confirmation: question.confirmation) {
                    world.appState.confirmKeepTakes(question)
                }
                try sheet.inspect()
                    .find(
                        viewWithAccessibilityIdentifier:
                            "settings.history.keepTakesFor.sheet.cancel"
                    )
                    .button().tap()
                #expect(world.appState.settings.keepTakes == .forever)
                #expect(AwaazCore.Settings.load(from: world.defaults).keepTakes == .forever)
                #expect(try world.store.takes(limit: 20).count == world.fixture.takes.count)
            }
        }

        @Test func confirmingKeepTakesForDeletesTheOlderTakes() async throws {
            try await UIWorld.run { world in
                let vocabulary = try world.store.vocabulary()
                world.appState.chooseKeepTakes(.oneDay)
                let question = try #require(world.appState.keepTakesQuestion)
                let sheet = AwaazConfirmSheet(confirmation: question.confirmation) {
                    world.appState.confirmKeepTakes(question)
                }
                try sheet.inspect()
                    .find(
                        viewWithAccessibilityIdentifier:
                            "settings.history.keepTakesFor.sheet.confirm"
                    )
                    .button().tap()
                #expect(world.appState.settings.keepTakes == .oneDay)
                #expect(world.appState.keepTakesQuestion == nil)
                #expect(AwaazCore.Settings.load(from: world.defaults).keepTakes == .oneDay)
                let remaining = world.fixture.takes.count - 3
                #expect(await eventually { world.appState.history.rows.count == remaining })
                #expect(try world.store.takes(limit: 20).count == remaining)
                #expect(try world.store.vocabulary() == vocabulary)
            }
        }

        /// A longer window never asks, and nor does a shorter one with nothing to delete: the
        /// fixture's oldest take is three days old.
        @Test func keepTakesForAsksOnlyWhenTakesWouldGo() async throws {
            try await UIWorld.run { world in
                let section = try world.environment(SettingsHistorySection()).inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.history.keepTakesFor")
                try section.find(button: "7 days").tap()
                #expect(world.appState.keepTakesQuestion == nil)
                #expect(world.appState.settings.keepTakes == .sevenDays)
                try section.find(button: "Forever").tap()
                #expect(world.appState.keepTakesQuestion == nil)
                #expect(world.appState.settings.keepTakes == .forever)
                #expect(try world.store.takes(limit: 20).count == world.fixture.takes.count)
            }
        }

        /// Don't keep counts every take, and once on, only the take stored last stays.
        @Test func dontKeepAsksForEveryTake() async throws {
            try await UIWorld.run { world in
                world.appState.chooseKeepTakes(.dontKeep)
                let question = try #require(world.appState.keepTakesQuestion)
                #expect(question.count == world.fixture.takes.count)
                #expect(question.confirmation.title == "Delete 9 takes?")
                world.appState.confirmKeepTakes(question)
                #expect(await eventually { !world.appState.history.hasTakes })
                #expect(try world.store.takes(limit: 20).isEmpty)
            }
        }

        @Test func thePillPausesAndResumesListening() async throws {
            try await UIWorld.run { world in
                try world.environment(MiniPill()).inspect()
                    .find(viewWithAccessibilityIdentifier: "pill.mini").button().tap()
                #expect(world.appState.isPaused)
                #expect(world.appState.coordinator.isPaused)
                try world.environment(MiniPill()).inspect()
                    .find(viewWithAccessibilityIdentifier: "pill.mini").button().tap()
                #expect(!world.appState.isPaused)
            }
        }

        // MARK: Paste again and Delete all

        /// Paste again on Today runs the history's action on the take, and its caption shows.
        @Test func pasteAgainOnTodayRunsTheHistoryAction() async throws {
            try await UIWorld.run { world in
                let history = world.appState.history
                var asked: [UUID] = []
                history.pasteAgainAction = { id in
                    asked.append(id)
                    return .copied(focusReturned: false)
                }
                try world.environment(TodayPage()).inspect().find(button: "Paste again").tap()
                #expect(await eventually { history.pasteAgainNote != nil })
                #expect(asked == [E2EFixture.missedTodayID])
                #expect(history.pasteAgainNote?.caption == "Copied, paste with Cmd-V")
            }
        }

        @Test func pasteAgainInATakesDetailRunsTheHistoryAction() async throws {
            try await UIWorld.run { world in
                let history = world.appState.history
                var asked: [UUID] = []
                history.pasteAgainAction = { id in
                    asked.append(id)
                    return .refused
                }
                let row = try #require(world.take(4))
                try HistoryMissedMarker(row: row, model: history).inspect()
                    .find(viewWithAccessibilityIdentifier: "takes.pasteAgain").button().tap()
                #expect(await eventually { history.pasteAgainNote != nil })
                #expect(asked == [row.id])
                #expect(history.pasteAgainNote?.caption == PasteAgainOutcome.refused.caption)
            }
        }

        @Test func deleteAllEmptiesTheStore() async throws {
            try await UIWorld.run { world in
                let history = world.appState.history
                #expect(history.hasTakes)
                let sheet = AwaazConfirmSheet(
                    confirmation: PrivacyPage.deleteAllConfirmation, confirm: history.deleteAll)
                try sheet.inspect()
                    .find(viewWithAccessibilityIdentifier: "privacy.deleteAll.sheet.confirm")
                    .button().tap()
                #expect(!history.hasTakes)
                #expect(try world.store.takes(limit: 10).isEmpty)
            }
        }

        @Test func cancellingDeleteAllKeepsEveryTake() async throws {
            try await UIWorld.run { world in
                let history = world.appState.history
                let sheet = AwaazConfirmSheet(
                    confirmation: PrivacyPage.deleteAllConfirmation, confirm: history.deleteAll)
                try sheet.inspect()
                    .find(viewWithAccessibilityIdentifier: "privacy.deleteAll.sheet.cancel")
                    .button().tap()
                #expect(try world.store.takes(limit: 20).count == world.fixture.takes.count)
            }
        }

        /// Delete All... and Export All... are off with nothing to delete or export.
        @Test func privacyActionsWaitForTakes() async throws {
            try await UIWorld.run(seeded: false) { world in
                let page = try world.environment(PrivacyPage()).inspect()
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "privacy.deleteAll").button()
                        .isDisabled())
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "privacy.exportAll").button()
                        .isDisabled())
            }
        }
    }
}
