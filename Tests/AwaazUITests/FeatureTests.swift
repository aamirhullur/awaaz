import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazStore
import AwaazTestSupport
import Foundation
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D256
    @MainActor
    @Suite("Features")
    struct Features {

        // ADR 0010 D95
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

        @Test func eachOtherAppsSwitchTurnsOnItsOwnKind() async throws {
            try await UIWorld.run { world in
                #expect(world.appState.settings.otherAppsMay.isEmpty)
                let section = world.environment(SettingsGeneralSection())
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.general.otherApps.readTakes")
                    .find(ViewType.Toggle.self).tap()
                #expect(world.appState.settings.otherAppsMay == [.readTakes])
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.general.otherApps.hearFiles")
                    .find(ViewType.Toggle.self).tap()
                #expect(world.appState.settings.otherAppsMay == [.hearFiles, .readTakes])
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.general.otherApps.readTakes")
                    .find(ViewType.Toggle.self).tap()
                #expect(world.appState.settings.otherAppsMay == [.hearFiles])
            }
        }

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

        @Test func aTakesProfileOpensInApps() async throws {
            try await UIWorld.run { world in
                let row = try #require(world.take(4))
                world.appState.openProfile(of: row)
                #expect(world.appState.page == .apps)
                #expect(world.appState.appsProfileID == E2EFixture.textEditProfile.id)
            }
        }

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

        // ADR 0009 D161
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

        // ADR 0011 D345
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

        // ADR 0011 D346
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

        // ADR 0011 D347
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

        @Test func theRemoveAllLearnedSheetKeepsTheCountAskedAbout() async throws {
            try await UIWorld.run { world in
                let vocabulary = world.appState.vocabulary
                let learned = vocabulary.learnedCount
                try #require(learned > 0)
                let page = try world.environment(DictionaryPage(removingAllLearned: learned))
                    .inspect()
                try page.find(
                    viewWithAccessibilityIdentifier: "dictionary.removeAllLearned.sheet.confirm"
                )
                .button().tap()
                #expect(vocabulary.learnedCount == 0)
                let sheet = try page.find(AwaazConfirmSheet.self).actualView()
                #expect(
                    sheet.confirmation
                        == DictionaryPage.removeAllLearnedConfirmation(learnedCount: learned))
            }
        }

        @Test func theDeleteTakesSheetKeepsTheTakesAskedAbout() async throws {
            try await UIWorld.run { world in
                let history = world.appState.history
                let asked = Set(history.rows.prefix(3).map(\.id))
                history.selection = asked
                let takes = try world.environment(
                    HistoryView(model: history, deletingSelection: true)
                ).inspect()
                history.selection = []
                #expect(
                    try takes.find(AwaazConfirmSheet.self).actualView().confirmation.title
                        == "Delete 3 takes?")
                try takes.find(viewWithAccessibilityIdentifier: "takes.delete.sheet.confirm")
                    .button().tap()
                #expect(!history.rows.contains { asked.contains($0.id) })
                #expect(history.rows.count == world.fixture.takes.count - 3)
                #expect(
                    try takes.find(AwaazConfirmSheet.self).actualView().confirmation.title
                        == "Delete 3 takes?")
            }
        }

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

        @Test func theMenuBarIconShowsThePause() async throws {
            try await UIWorld.run { world in
                world.appState.isPaused = true
                #expect(AwaazStatusItem.Look(world.appState).status == .paused)
                world.appState.isPaused = false
                #expect(AwaazStatusItem.Look(world.appState).status == .idle)
            }
        }

        // ADR 0011 D348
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

        // ADR 0007 D74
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

        @Test func theKeepTakesSheetShowsTheQuestionAskedAndNoOther() async throws {
            try await UIWorld.run { world in
                let section = world.environment(SettingsHistorySection())
                #expect(throws: (any Error).self) {
                    try section.inspect().find(AwaazConfirmSheet.self)
                }
                world.appState.chooseKeepTakes(.oneDay)
                let sheet = try world.environment(SettingsHistorySection()).inspect()
                    .find(AwaazConfirmSheet.self).actualView()
                #expect(sheet.confirmation.title == "Delete 3 takes older than 24 hours?")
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
                await world.appState.pruner.pruning?.value
                #expect(world.appState.history.rows.count == remaining)
                #expect(try world.store.takes(limit: 20).count == remaining)
                #expect(try world.store.vocabulary() == vocabulary)
            }
        }

        // ADR 0007 D75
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

        // ADR 0007 D76
        @Test func dontKeepAsksForEveryTake() async throws {
            try await UIWorld.run { world in
                world.appState.chooseKeepTakes(.dontKeep)
                let question = try #require(world.appState.keepTakesQuestion)
                #expect(question.count == world.fixture.takes.count)
                #expect(question.confirmation.title == "Delete 9 takes?")
                world.appState.confirmKeepTakes(question)
                await world.appState.pruner.pruning?.value
                #expect(!world.appState.history.hasTakes)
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

        @Test func pasteAgainOnTodayRunsTheHistoryAction() async throws {
            try await UIWorld.run { world in
                let history = world.appState.history
                var asked: [UUID] = []
                history.pasteAgainAction = { id in
                    asked.append(id)
                    return .copied(focusReturned: false)
                }
                try world.environment(TodayPage()).inspect().find(button: "Paste again").tap()
                await history.pasteAgainTask?.value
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
                await history.pasteAgainTask?.value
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

        // ADR 0011 D359
        @Test func aCallIsRecordedAndStoppedFromTheMenu() async throws {
            try await UIWorld.run(seeded: false) { world in
                let appState = world.appState
                await appState.meetings.open(world.store)
                #expect(
                    throws: (any Error).self,
                    performing: {
                        try world.environment(MenuContent()).inspect().find(
                            button: "Record Zoom Call")
                    })
                world.microphone.post([UIWorld.callApp.bundleID])
                #expect(await eventually { appState.callApps == [UIWorld.callApp] })
                let offered = try world.environment(MenuContent()).inspect()
                    .find(button: "Record Zoom Call")
                #expect(throws: (any Error).self) { try offered.find(ViewType.Image.self) }
                world.microphone.post([])
                #expect(await eventually { appState.callApps.isEmpty })
                #expect(throws: (any Error).self) {
                    try world.environment(MenuContent()).inspect().find(button: "Record Zoom Call")
                }
                world.microphone.post([UIWorld.callApp.bundleID])
                #expect(await eventually { appState.callApps == [UIWorld.callApp] })
                try world.environment(MenuContent()).inspect().find(button: "Record Zoom Call")
                    .tap()
                #expect(
                    await eventually {
                        AwaazStatusItem.Look(appState).meeting == .recording(minute: 0)
                    })
                #expect(world.callTrack.isRunning && world.youTrack.isRunning)
                await AppClock.freeze(at: UIWorld.now.addingTimeInterval(65)) {
                    appState.menuOpened()
                }
                #expect(appState.callApps.isEmpty)
                let menu = try world.environment(MenuContent()).inspect()
                #expect(throws: Never.self) { try menu.find(text: "Recording Zoom call, 1:05") }
                #expect(throws: (any Error).self) { try menu.find(button: "Record Zoom Call") }
                #expect(throws: (any Error).self) {
                    try menu.find(button: "Stop Recording").find(ViewType.Image.self)
                }
                let pill = try world.environment(MiniPill()).inspect()
                    .find(viewWithAccessibilityIdentifier: "pill.mini")
                #expect(try pill.accessibilityLabel().string() == "awaaz, Recording")
                #expect(try pill.accessibilityValue().string() == "Zoom call")
                #expect(try pill.button().isDisabled())
                try menu.find(button: "Stop Recording").tap()
                #expect(await eventually { appState.meetings.phase == .idle })
                #expect(AwaazStatusItem.Look(appState).meeting == nil)
                #expect(AwaazStatusItem.Look(appState).status == .idle)
                #expect(!world.callTrack.isRunning && !world.youTrack.isRunning)
                #expect(try world.store.meetings(limit: 5).first?.meeting.state == .ready)
                #expect(appState.history.hasStoredHistory)
            }
        }

        // ADR 0011 D383
        @Test func theMenuOffersTheCalendarUntilChosenAndTheNextCallTakesItsEventName()
            async throws
        {
            try await UIWorld.run(
                seeded: false, calendar: MeetingFixture.Schedule(access: .undecided)
            ) { world in
                let appState = world.appState
                await appState.meetings.open(world.store)
                #expect(
                    throws: (any Error).self,
                    performing: {
                        try world.environment(MenuContent()).inspect().find(
                            button: MeetingMenu.calendarTitle)
                    })
                await appState.refreshCalendarAccess()
                appState.menuOpened()
                #expect(throws: (any Error).self, "no call app and no meeting yet") {
                    try world.environment(MenuContent()).inspect().find(
                        button: MeetingMenu.calendarTitle)
                }
                world.microphone.post([UIWorld.callApp.bundleID])
                #expect(await eventually { appState.callApps == [UIWorld.callApp] })
                appState.menuOpened()
                try world.environment(MenuContent()).inspect()
                    .find(button: MeetingMenu.calendarTitle).tap()
                #expect(await eventually { appState.calendarAccess == .granted })
                appState.menuOpened()
                #expect(throws: (any Error).self) {
                    try world.environment(MenuContent()).inspect().find(
                        button: MeetingMenu.calendarTitle)
                }
                await appState.record(UIWorld.callApp)
                await appState.stopRecording()
                let saved = try world.store.meetings(limit: 5).first?.meeting
                #expect(saved?.title == MeetingFixture.eventTitle)
            }
        }

        // ADR 0017 D29
        @Test func theMenuShowsTheKeptCalendarAnswerAndAsksTheSystemNothing() async throws {
            let calendar = CountingCalendar(access: .undecided)
            try await UIWorld.run(seeded: false, calendar: calendar) { world in
                let appState = world.appState
                world.microphone.post([UIWorld.callApp.bundleID])
                #expect(await eventually { appState.callApps == [UIWorld.callApp] })
                await appState.refreshCalendarAccess()
                let checked = calendar.checked
                for _ in 0..<3 { appState.menuOpened() }
                for _ in 0..<100 { await Task.yield() }
                #expect(calendar.checked == checked, "opening the menu reads no status")
                #expect(throws: Never.self) {
                    try world.environment(MenuContent()).inspect().find(
                        button: MeetingMenu.calendarTitle)
                }
                calendar.answer(.granted)
                appState.menuOpened()
                for _ in 0..<100 { await Task.yield() }
                #expect(throws: Never.self, "the kept answer until the next refresh") {
                    try world.environment(MenuContent()).inspect().find(
                        button: MeetingMenu.calendarTitle)
                }
                await appState.refreshCalendarAccess()
                appState.menuOpened()
                #expect(throws: (any Error).self) {
                    try world.environment(MenuContent()).inspect().find(
                        button: MeetingMenu.calendarTitle)
                }
            }
        }

        @Test func aRefusedCalendarIsNeverOfferedAndTheCallKeepsItsAppName() async throws {
            try await UIWorld.run(
                seeded: false, calendar: MeetingFixture.Schedule(access: .denied)
            ) { world in
                let appState = world.appState
                await appState.meetings.open(world.store)
                world.microphone.post([UIWorld.callApp.bundleID])
                #expect(await eventually { appState.callApps == [UIWorld.callApp] })
                appState.menuOpened()
                let menu = try world.environment(MenuContent()).inspect()
                #expect(throws: Never.self) { try menu.find(button: "Record Zoom Call") }
                #expect(throws: (any Error).self) {
                    try menu.find(button: MeetingMenu.calendarTitle)
                }
                await appState.record(UIWorld.callApp)
                await appState.stopRecording()
                let saved = try #require(try world.store.meetings(limit: 5).first?.meeting)
                #expect(saved.title == nil)
                #expect(MeetingListRow.title(of: saved) == "Zoom call")
            }
        }

        // ADR 0011 D388
        @Test func eachCallRuleCanBeSetBackToAskOrNever() async throws {
            var settings = UIWorld.settings
            settings.callRules = ["meet": .always, "us.zoom.xos": .always]
            try await UIWorld.run(settings: settings) { world in
                let section = world.environment(SettingsMeetingsSection())
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.meetings.meet")
                    .find(button: "Never").tap()
                try section.inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.meetings.us.zoom.xos")
                    .find(button: "Ask").tap()
                #expect(
                    world.appState.settings.callRules == [
                        "meet": .never, "us.zoom.xos": .ask,
                    ])
                #expect(try section.inspect().find(text: "Google Meet").string() == "Google Meet")
            }
        }

        // ADR 0011 D388
        @Test func addAppOffersOnlyCallAppsAndServices() async throws {
            try await UIWorld.run { world in
                let menu = try world.environment(SettingsMeetingsSection()).inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.meetings.add")
                #expect(throws: (any Error).self) { try menu.find(button: "Choose Other App...") }
                #expect(
                    try menu.find(button: "Google Meet").labelView().text().string()
                        == "Google Meet")
            }
        }

        // ADR 0011 D387
        @Test func theAskCardsButtonsGiveEachAnswer() throws {
            let ask = AskCard.Ask(
                bundleID: "com.example.parley", call: "Parley call", ruleName: "Parley")
            var kept: [Bool] = []
            var notNow = 0
            let card = AskCard(ask: ask, keep: { kept.append($0) }, notNow: { notNow += 1 })
            try card.inspect().find(button: "Keep").tap()
            try card.inspect().find(button: "Not now").tap()
            #expect(kept == [false] && notNow == 1)
            #expect(try card.inspect().find(text: "Keep this Parley call as text?").string() != "")
            #expect(
                try card.inspect().find(ViewType.Toggle.self).labelView().text().string()
                    == "Always for Parley")
        }

        // ADR 0011 D375
        @Test func theItemIsTheCallWhileItRecordsAndPausedShowsPlain() async throws {
            try await UIWorld.run(seeded: false) { world in
                let appState = world.appState
                await appState.meetings.open(world.store)
                appState.presence.showsInMenuBar = false
                #expect(!AwaazStatusItem.Look(appState).isVisible)
                await appState.record(UIWorld.callApp)
                var look = AwaazStatusItem.Look(appState)
                #expect(look.meeting == .recording(minute: 0) && look.isVisible)
                appState.isPaused = true
                #expect(AwaazStatusItem.Look(appState).meeting == .recording(minute: 0))
                appState.meetings.pause()
                look = AwaazStatusItem.Look(appState)
                #expect(look.meeting == .paused(minute: 0))
                #expect(look.meeting?.accessibilityLabel == "awaaz, call paused, 0 minutes")
                appState.meetings.resume()
                await appState.stopRecording()
                look = AwaazStatusItem.Look(appState)
                #expect(look.meeting == nil && !look.isVisible && look.status == .paused)
            }
        }

        // ADR 0011 D396
        @Test func aCallAwaazCannotHearShowsInTheMenuAndPanelAndOpensItsSetting() async throws {
            try await UIWorld.run(seeded: false) { world in
                let appState = world.appState
                await appState.meetings.open(world.store)
                world.systemAudio.set(false)
                await appState.record(UIWorld.callApp)
                var menu = try world.environment(MenuContent()).inspect()
                #expect(throws: (any Error).self) {
                    try menu.find(button: MeetingMenu.audioSettingsTitle)
                }
                for buffer in Self.call(seconds: 3, loudness: 0) {
                    world.callTrack.deliver(buffer)
                }
                #expect(await eventually { appState.meetings.callUnheard })
                menu = try world.environment(MenuContent()).inspect()
                #expect(throws: Never.self) { try menu.find(text: "Awaaz can't hear the call.") }
                try menu.find(button: MeetingMenu.audioSettingsTitle).tap()
                #expect(world.opened.urls == [MeetingCoordinator.audioSettings])
                #expect(
                    MeetingCoordinator.audioSettings.absoluteString
                        == "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
                )
                var chosen = 0
                let panel = try MeetingPanelContent(
                    appName: "Zoom", appIcon: nil, minute: 0, isPaused: false,
                    excerpt: MeetingExcerpt(), callUnheard: appState.meetings.callUnheard,
                    actions: MeetingPanelContent.Actions(audioSettings: { chosen += 1 })
                ).inspect()
                let line = try panel.find(viewWithAccessibilityIdentifier: "meeting.unheard")
                #expect(
                    try line.accessibilityLabel().string()
                        == "Awaaz can't hear the call. Turn on System Audio Recording")
                try line.button().tap()
                #expect(chosen == 1)
                for buffer in Self.call(seconds: 0.2, loudness: 0.2, from: 3) {
                    world.callTrack.deliver(buffer)
                }
                #expect(await eventually { !appState.meetings.callUnheard })
                menu = try world.environment(MenuContent()).inspect()
                #expect(throws: (any Error).self) {
                    try menu.find(text: "Awaaz can't hear the call.")
                }
                let heard = try MeetingPanelContent(
                    appName: "Zoom", appIcon: nil, minute: 0, isPaused: false,
                    excerpt: MeetingExcerpt(), callUnheard: appState.meetings.callUnheard
                ).inspect()
                #expect(throws: (any Error).self) {
                    try heard.find(viewWithAccessibilityIdentifier: "meeting.unheard")
                }
                await appState.stopRecording()
            }
        }

        static func call(
            seconds: Double, loudness: Float, from start: Double = 0
        )
            -> [CapturedBuffer]
        {
            let count = Int((seconds / 0.02).rounded())
            return (0..<count).compactMap { index in
                guard
                    let pcm = AVAudioPCMBuffer(pcmFormat: CaptureStream.format, frameCapacity: 320),
                    let data = pcm.floatChannelData?[0]
                else { return nil }
                pcm.frameLength = 320
                for frame in 0..<320 {
                    data[frame] = loudness * Float(sin(Double(frame) / 8))
                }
                let at = AVAudioTime.hostTime(forSeconds: 1_000 + start + Double(index) * 0.02)
                return CapturedBuffer(
                    buffer: pcm, time: AVAudioTime(hostTime: at), level: AudioLevel(measuring: pcm))
            }
        }

        // ADR 0011 D378
        @Test func thePanelShowsTheLinesAndItsControlsAct() async throws {
            var marked = 0
            var paused = 0
            var ended = 0
            var menus = 0
            var excerpt = MeetingExcerpt()
            excerpt.add([
                HeardLine(
                    track: .call, start: 2, end: 4, words: [],
                    text: "Offline mode ships for every plan on Monday.", level: 0.3),
                HeardLine(
                    track: .you, start: 6, end: 8, words: [], text: "Then the email leads with it.",
                    level: 0.3),
            ])
            excerpt.add(dictationAt: 9)
            excerpt.mark(at: 8)
            let actions = MeetingPanelContent.Actions(
                mark: { marked += 1 }, pause: { paused += 1 }, end: { ended += 1 },
                menu: { menus += 1 })
            let recording = try MeetingPanelContent(
                appName: "Parley", appIcon: nil, minute: 42, isPaused: false, excerpt: excerpt,
                actions: actions
            ).inspect()
            #expect(throws: Never.self) { try recording.find(text: "Parley call") }
            #expect(throws: Never.self) { try recording.find(text: "42m") }
            #expect(throws: Never.self) { try recording.find(text: "Your dictation, not kept") }
            #expect(throws: Never.self) {
                try recording.find(text: "Then the email leads with it.")
            }
            try recording.find(button: "Mark").tap()
            try recording.find(button: "Pause").tap()
            try recording.find(button: "End").tap()
            try recording.find(viewWithAccessibilityLabel: "Awaaz Menu").button().tap()
            #expect([marked, paused, ended, menus] == [Int](repeating: 1, count: 4))
            let pausedPanel = try MeetingPanelContent(
                appName: "Parley", appIcon: nil, minute: 42, isPaused: true, excerpt: excerpt,
                actions: actions
            ).inspect()
            #expect(throws: Never.self) { try pausedPanel.find(text: "Paused") }
            #expect(try pausedPanel.find(button: "Mark").isDisabled())
            try pausedPanel.find(button: "Resume").tap()
            #expect(paused == 2)
        }

        // ADR 0011 D386
        @Test func theSavedCardSaysWhatWasKeptAndOpensTheMeeting() throws {
            var opened = 0
            let card = try SavedCard(
                saved: SavedMeeting(id: UUID(), duration: 46 * 60, marks: 3),
                open: { opened += 1 }
            ).inspect()
            #expect(throws: Never.self) { try card.find(text: "Saved") }
            #expect(throws: Never.self) { try card.find(text: "46 min, 3 marked") }
            try card.find(button: "Open").tap()
            #expect(opened == 1)
        }

        // ADR 0011 D358
        @Test func deleteAllWaitsForACallBeingRecorded() async throws {
            try await UIWorld.run(seeded: false) { world in
                let appState = world.appState
                try world.store.createMeeting(
                    MeetingRecord(
                        startedAt: UIWorld.now.addingTimeInterval(-600), appBundleID: "us.zoom.xos",
                        appName: "Zoom", state: .ready, locale: "en_US"))
                appState.history.reload()
                await appState.meetings.open(world.store)
                await appState.record(UIWorld.callApp)
                #expect(AwaazStatusItem.Look(appState).meeting == .recording(minute: 0))
                var page = try world.environment(PrivacyPage()).inspect()
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "privacy.deleteAll").button()
                        .isDisabled())
                #expect(
                    try !page.find(viewWithAccessibilityIdentifier: "privacy.exportAll").button()
                        .isDisabled())
                #expect(throws: Never.self) { try page.find(text: PrivacyPage.deleteWaitsDetail) }
                appState.deleteEverything()
                #expect(try world.store.meetings(limit: 5).count == 2)
                await appState.stopRecording()
                page = try world.environment(PrivacyPage()).inspect()
                #expect(
                    try !page.find(viewWithAccessibilityIdentifier: "privacy.deleteAll").button()
                        .isDisabled())
                #expect(throws: (any Error).self) {
                    try page.find(text: PrivacyPage.deleteWaitsDetail)
                }
                appState.deleteEverything()
                #expect(try world.store.meetings(limit: 5).isEmpty)
            }
        }

        @Test func privacyActionsWaitForTakesOrMeetings() async throws {
            try await UIWorld.run(seeded: false) { world in
                let page = try world.environment(PrivacyPage()).inspect()
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "privacy.deleteAll").button()
                        .isDisabled())
                #expect(
                    try page.find(viewWithAccessibilityIdentifier: "privacy.exportAll").button()
                        .isDisabled())

                try world.store.createMeeting(MeetingRecord(startedAt: .now, locale: "en-US"))
                world.appState.history.reload()
                #expect(!world.appState.history.hasTakes)
                let withMeeting = try world.environment(PrivacyPage()).inspect()
                #expect(
                    try !withMeeting.find(viewWithAccessibilityIdentifier: "privacy.deleteAll")
                        .button().isDisabled())
                #expect(
                    try !withMeeting.find(viewWithAccessibilityIdentifier: "privacy.exportAll")
                        .button().isDisabled())
            }
        }
    }
}
