import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Dictionary {
        /// The fixture's All tab: four replacements (one typed, three learned) and two words.
        static let allCount = 6

        static func tab(_ app: AppSession, _ key: String) async throws -> String {
            try await app.text(.id("dictionary.tab.\(key)"))
        }

        /// The rows of the list `list` (`replacements`, `snippets`, `neverLearn`) now, top to
        /// bottom, by their labels: "heard, written as written. source".
        static func rows(_ app: AppSession, _ list: String = "replacements") -> [String] {
            app.elements(AXQuery.idPrefix("dictionary.\(list).row.").with(role: "AXButton"))
                .compactMap(\.label)
        }

        /// The row of `list` whose key is `key`, such as `replacement:awaz` or `word:Parakeet`.
        static func row(
            _ app: AppSession, _ key: String, in list: String = "replacements"
        )
            async throws -> AXElement
        {
            try await app.element(.id("dictionary.\(list).row.\(key)"))
        }

        /// Confirms the confirmation sheet `sheet` (an AwaazConfirmSheet) with its destructive
        /// button, `<sheet>.confirm`.
        static func confirm(_ app: AppSession, _ sheet: String) async throws {
            try await app.confirmSheet(sheet, button: "\(sheet).confirm")
        }

        /// The search field in the page header.
        static func searchField(_ app: AppSession) async throws -> AXElement {
            try await app.element(.id("dictionary.search"), in: try await app.mainWindow())
        }

        /// Opens Add a word and returns its sheet.
        static func openAddWord(_ app: AppSession) async throws -> AXElement {
            try await app.press(.id("dictionary.addWord"))
            return try await app.sheet("dictionary.addWord.sheet")
        }

        @Test func summaryStripMatchesTheFixture() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                #expect(try await app.text(.id("page.subtitle")) == "\(Self.allCount) words")
                #expect(
                    try await app.text(.id("dictionary.learnStrip.counts"))
                        == "4 learned from your fixes, 1 put back by you")
                _ = try await app.element(.containing("flicker pro, written as Flickr Pro"))
            }
        }

        @Test func undoLatestLearnedTakesItOut() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await app.press(.id("dictionary.learnStrip.undo"))
                try await Wait.until("the latest to move to tail scale") {
                    app.mainWindowNow?.first(
                        AXQuery(role: "AXUnknown", text: .exact("tail scale, written as Tailscale"))
                    )
                        != nil
                }
                #expect(try await Self.tab(app, "learned") == "Learned, 3")
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount - 1)")
            }
        }

        @Test func tabsShowTheirCountsAndLists() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount)")
                #expect(try await Self.tab(app, "learned") == "Learned, 4")
                #expect(try await Self.tab(app, "snippets") == "Snippets, 2")
                #expect(try await Self.tab(app, "neverLearn") == "Never learn, 1")
                #expect(Self.rows(app).count == Self.allCount)

                try await app.press(.id("dictionary.tab.learned"))
                try await Wait.until("four learned rows") { Self.rows(app).count == 4 }
                #expect(try await app.element(.id("dictionary.tab.learned")).isSelected == true)

                try await app.press(.id("dictionary.tab.snippets"))
                try await Wait.until("the two snippets") {
                    Self.rows(app, "snippets").map { $0.components(separatedBy: ",")[0] }
                        == ["my address", "sign off"]
                }
                _ = try await app.element(.id("dictionary.addSnippet"))

                try await app.press(.id("dictionary.tab.neverLearn"))
                try await Wait.until("the never learn pair") {
                    Self.rows(app, "neverLearn").first?.hasPrefix("their, written as there") == true
                }
                #expect(try await app.element(.id("dictionary.addWord")).isEnabled == false)
            }
        }

        @Test func searchFiltersTheRowsAndCounts() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let field = try await Self.searchField(app)
                try app.enter("scale", into: field)
                try await Wait.until("one match") {
                    Self.rows(app).count == 1 && Self.rows(app)[0].hasPrefix("tail scale")
                }
                #expect(try await Self.tab(app, "all") == "All, 1")
                try app.enter("", into: field)
                try await Wait.until("every row back") { Self.rows(app).count == Self.allCount }
            }
        }

        /// A word to simply know: Written as alone, which reads Any spelling. Return is the
        /// sheet's primary button, pressed through Accessibility.
        @Test func addAWordThroughTheSheet() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                #expect(sheet.first(.id("dictionary.addWord.confirm"))?.isEnabled == false)
                try app.enter(
                    "Kubernetes",
                    into: try await app.element(.id("dictionary.addWord.written"), in: sheet))
                try await Wait.until("the preview to show the word") {
                    sheet.first(.id("dictionary.addWord.preview"))?.label
                        == "Any spelling, written as Kubernetes"
                }
                try await app.confirmSheet(
                    "dictionary.addWord.sheet", button: "dictionary.addWord.confirm")
                _ = try await Self.row(app, "word:Kubernetes")
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount + 1)")
                #expect(try await app.text(.id("page.subtitle")) == "\(Self.allCount + 1) words")
                try await app.screenshot(
                    "dictionary-added-word", window: try await app.mainWindow(),
                    comparesWithReference: false)
            }
        }

        @Test func addAReplacementThroughTheSheet() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                try app.enter(
                    "cube control",
                    into: try await app.element(.id("dictionary.addWord.heard"), in: sheet))
                try app.enter(
                    "kubectl",
                    into: try await app.element(.id("dictionary.addWord.written"), in: sheet))
                try await Wait.until("the preview to show the pair") {
                    sheet.first(.id("dictionary.addWord.preview"))?.label
                        == "cube control, written as kubectl"
                }
                try await app.confirmSheet(
                    "dictionary.addWord.sheet", button: "dictionary.addWord.confirm")
                _ = try await Self.row(app, "replacement:cube control")
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount + 1)")
            }
        }

        /// A heard side another row has: the sheet says so and Add stays off.
        @Test func aTakenHeardSideIsRefused() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                try app.enter(
                    "awaz", into: try await app.element(.id("dictionary.addWord.heard"), in: sheet))
                try app.enter(
                    "Awaaz",
                    into: try await app.element(.id("dictionary.addWord.written"), in: sheet))
                _ = try await app.element(.id("dictionary.addWord.problem"), in: sheet)
                #expect(sheet.first(.id("dictionary.addWord.confirm"))?.isEnabled == false)
                try await app.cancelSheet("dictionary.addWord.sheet")
                #expect(Self.rows(app).count == Self.allCount)
            }
        }

        /// Escape is the sheet's Cancel button, pressed through Accessibility.
        @Test func cancellingTheSheetAddsNothing() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                try app.enter(
                    "Nothing",
                    into: try await app.element(.id("dictionary.addWord.written"), in: sheet))
                try await app.cancelSheet("dictionary.addWord.sheet")
                #expect(Self.rows(app).count == Self.allCount)
            }
        }

        @Test func addASnippetThroughTheSheet() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await app.press(.id("dictionary.tab.snippets"))
                try await app.press(.id("dictionary.addSnippet"))
                let sheet = try await app.sheet("dictionary.addSnippet.sheet")
                try app.enter(
                    "my site",
                    into: try await app.element(.id("dictionary.addSnippet.heard"), in: sheet))
                try app.enter(
                    "https://example.com",
                    into: try await app.element(.id("dictionary.addSnippet.written"), in: sheet))
                try await app.confirmSheet(
                    "dictionary.addSnippet.sheet", button: "dictionary.addSnippet.confirm")
                try await Wait.until("three snippets") {
                    (try? Self.tabNow(app, "snippets")) == "Snippets, 3"
                }
                #expect(
                    Self.rows(app, "snippets").contains {
                        $0.hasPrefix("my site, written as https://example.com")
                    })
            }
        }

        @Test func editAWordsWrittenSideThroughTheSheet() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await Self.row(app, "replacement:awaz").perform(named: "Edit")
                let sheet = try await app.sheet("dictionary.editWord.sheet")
                let written = try await app.element(.id("dictionary.editWord.written"), in: sheet)
                #expect(written.value == "awaaz")
                try app.enter("Awaaz", into: written)
                try await app.confirmSheet(
                    "dictionary.editWord.sheet", button: "dictionary.editWord.confirm")
                try await Wait.until("the edit saved") {
                    app.mainWindowNow?.first(.id("dictionary.replacements.row.replacement:awaz"))?
                        .label?.hasPrefix("awaz, written as Awaaz.") == true
                }
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount)")
            }
        }

        @Test func removeARow() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await Self.row(app, "word:Parakeet").perform(named: "Remove")
                try await app.waitGone(.id("dictionary.replacements.row.word:Parakeet"))
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount - 1)")
            }
        }

        @Test func removingALearnedRowPutsItOnNeverLearn() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await Self.row(app, "replacement:get hub").perform(
                    named: "Remove and Never Learn")
                try await app.waitGone(.id("dictionary.replacements.row.replacement:get hub"))
                try await Wait.until("two never learn pairs") {
                    (try? E2E.Dictionary.tabNow(app, "neverLearn")) == "Never learn, 2"
                }
            }
        }

        /// A word a fix added reads where it was learned, and removing it puts its pair on
        /// Never learn, as a learned rule's does; a word the person typed reads Added by you.
        @Test func aWordAFixAddedIsLearnedAndGoesOnNeverLearn() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let learned = try await Self.row(app, "word:SwiftUI")
                #expect(learned.label?.contains("Learned in Notes") == true)
                #expect(
                    try await Self.row(app, "word:Parakeet").label?.contains("Added by you")
                        == true)
                try await learned.perform(named: "Remove and Never Learn")
                try await app.waitGone(.id("dictionary.replacements.row.word:SwiftUI"))
                try await Wait.until("two never learn pairs") {
                    (try? E2E.Dictionary.tabNow(app, "neverLearn")) == "Never learn, 2"
                }
            }
        }

        static func tabNow(_ app: AppSession, _ key: String) throws -> String {
            guard let text = app.mainWindowNow?.first(.id("dictionary.tab.\(key)"))?.label else {
                throw E2EError("no \(key) tab")
            }
            return text
        }

        @Test func removeAllLearnedAsksFirst() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await app.press(.id("dictionary.removeAllLearned"))
                _ = try await app.element(.id("dictionary.removeAllLearned.sheet"), in: app.app)
                try await Self.confirm(app, "dictionary.removeAllLearned.sheet")
                try await Wait.until("no learned rows") {
                    (try? Self.tabNow(app, "learned")) == "Learned, 0"
                }
                #expect(try await Self.tab(app, "all") == "All, \(Self.allCount - 4)")
                #expect(
                    try await app.element(.id("dictionary.removeAllLearned")).isEnabled == false)
            }
        }

        @Test func cancellingRemoveAllLearnedKeepsThem() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                try await app.press(.id("dictionary.removeAllLearned"))
                try await app.cancelSheet("dictionary.removeAllLearned.sheet")
                #expect(try await Self.tab(app, "learned") == "Learned, 4")
            }
        }

        // MARK: Keys

        /// Return on the sheet, as a key: adds the word. Possibly flaky; see `.keysToProcess`.
        @Test(.tags(.keysToProcess)) func returnAddsFromTheSheet() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                let written = try await app.element(.id("dictionary.addWord.written"), in: sheet)
                try app.enter("Kubernetes", into: written)
                try await Wait.until("Add to turn on") {
                    sheet.first(.id("dictionary.addWord.confirm"))?.isEnabled == true
                }
                try await app.keysToProcess(
                    [Keyboard.returnKey], focusing: written,
                    expecting: "the sheet to close on Return"
                ) { app.app.first(.id("dictionary.addWord.sheet")) == nil }
                _ = try await Self.row(app, "word:Kubernetes")
            }
        }

        /// Escape on the sheet, as a key: closes it and adds nothing. Possibly flaky; see
        /// `.keysToProcess`.
        @Test(.tags(.keysToProcess)) func escapeClosesTheSheet() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                let written = try await app.element(.id("dictionary.addWord.written"), in: sheet)
                try app.enter("Nothing", into: written)
                try await app.keysToProcess(
                    [Keyboard.escape], focusing: written, expecting: "the sheet to close on Escape"
                ) { app.app.first(.id("dictionary.addWord.sheet")) == nil }
                #expect(Self.rows(app).count == Self.allCount)
            }
        }

        /// Tab in Add a word moves from Heard to Written as. Possibly flaky; see
        /// `.keysToProcess`.
        @Test(.tags(.keysToProcess)) func tabMovesFromHeardToWritten() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let sheet = try await Self.openAddWord(app)
                let heard = try await app.element(.id("dictionary.addWord.heard"), in: sheet)
                try await app.keysToProcess(
                    [Keyboard.tab], focusing: heard, expecting: "the focus on Written as after Tab"
                ) {
                    sheet.first(.id("dictionary.addWord.written"))?.attribute("AXFocused")
                        as? Bool == true
                }
                try await app.cancelSheet("dictionary.addWord.sheet")
            }
        }

        /// The arrow keys move the selection through the card list and Return edits the
        /// selected row. Possibly flaky; see `.keysToProcess`.
        @Test(.tags(.keysToProcess)) func arrowsSelectARowAndReturnEditsIt() async throws {
            try await withApp { app in
                try await app.show(.dictionary)
                let first = try await app.element(.idPrefix("dictionary.replacements.row."))
                try await app.keysToProcess(
                    [Keyboard.downArrow], focusing: first, expecting: "a row selected by Down"
                ) {
                    app.elements(
                        AXQuery.idPrefix("dictionary.replacements.row.").with(role: "AXButton")
                    )
                    .contains { $0.isSelected == true }
                }
                try await app.keysToProcess(
                    [Keyboard.returnKey], expecting: "the edit sheet on Return"
                ) { app.app.first(.id("dictionary.editWord.sheet")) != nil }
                try await app.cancelSheet("dictionary.editWord.sheet")
            }
        }
    }
}
