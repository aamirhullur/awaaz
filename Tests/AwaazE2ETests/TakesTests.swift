import AppKit
import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Takes {
        /// The row in the Takes list holding `text`, and its selectable outline row.
        static func row(_ app: AppSession, holding text: String) async throws -> AXElement {
            let label = try await app.element(
                AXQuery.id("takes.row").with(text: .contains(text)))
            // SwiftUI's parent links can name the day header's row for the first take, so the
            // row is the one whose frame holds the text.
            let list = try await app.element(.id("takes.list"))
            let middle = try #require(label.frame.map { CGPoint(x: $0.midX, y: $0.midY) })
            return try #require(
                list.children.first { $0.role == "AXRow" && $0.frame?.contains(middle) == true },
                "the row of \(text)")
        }

        /// Makes the take holding `text` the only selection, as a click does, which opens it
        /// in its row, and waits for the open take.
        static func select(_ app: AppSession, holding text: String) async throws {
            let row = try await row(app, holding: text)
            let list = try await app.element(.id("takes.list"))
            func shown() -> Bool {
                app.mainWindowNow?.first(.id("takes.detail"))?.first(.containing(text)) != nil
            }
            // The page scrolls to the newest day as it opens; a selection made in that same
            // moment may not hold, so it is made again until it does.
            try await Wait.until("the detail of \(text)", timeout: .seconds(8)) {
                if shown() { return true }
                try list.set("AXSelectedRows", [row.raw] as CFArray)
                return false
            }
        }

        /// How many takes the list holds: its rows, less the day headers and the quiet rules
        /// between takes. A row scrolled out of sight can lack its text, so the rows are
        /// counted, not the texts.
        static func listedTakes(_ app: AppSession) -> Int {
            guard let list = app.mainWindowNow?.first(.id("takes.list")) else { return 0 }
            return list.children.filter { row in
                row.role == "AXRow" && (row.frame?.height ?? 0) > Self.dayHeaderHeight
            }.count
        }

        /// The day headings' rows and the quiet rules are shorter than any take's.
        static let dayHeaderHeight: CGFloat = 40

        /// The line under the day: its take count leads it.
        static func dayLine(_ app: AppSession) async throws -> String {
            try await app.text(.id("page.subtitle"))
        }

        @Test func theDayGoesBackAndForward() async throws {
            try await withApp { app in
                try await app.show(.takes)
                let calendar = Calendar.current
                func title(daysBack: Int) -> String {
                    let day = calendar.date(byAdding: .day, value: -daysBack, to: app.now)!
                    let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                    switch daysBack {
                    case 0: return "Today, \(date)"
                    case 1: return "Yesterday, \(date)"
                    default: return date
                    }
                }
                let dayTitle = AXQuery.id("takes.dayTitle")
                #expect(try await app.element(dayTitle).label == title(daysBack: 0))
                #expect(try await app.element(.id("takes.nextDay")).isEnabled == false)
                try await app.press(.id("takes.previousDay"))
                _ = try await app.element(dayTitle.with(text: .exact(title(daysBack: 1))))
                #expect(try await Self.dayLine(app).hasPrefix("2 takes, "))
                try await app.press(.id("takes.previousDay"))
                _ = try await app.element(dayTitle.with(text: .exact(title(daysBack: 2))))
                try await app.press(.id("takes.previousDay"))
                _ = try await app.element(dayTitle.with(text: .exact(title(daysBack: 3))))
                #expect(try await Self.dayLine(app).hasPrefix("1 take, "))
                for _ in 0..<3 {
                    try await app.press(.id("takes.nextDay"))
                }
                _ = try await app.element(dayTitle.with(text: .exact(title(daysBack: 0))))
                try await Wait.until("Next day to be off on today") {
                    app.mainWindowNow?.first(.id("takes.nextDay"))?.isEnabled == false
                }
            }
        }

        /// The filter is a pop-up, whose menu a background app cannot be made to open through
        /// Accessibility; what it lists and how it narrows the list are the model's, covered
        /// by `MissedTakeTests`. Here: it is there, on All apps, over every take.
        @Test func theFilterStartsOnAllApps() async throws {
            try await withApp { app in
                try await app.show(.takes)
                let filter = try await app.element(.id("takes.filter"))
                #expect(filter.value == "All apps")
                #expect(Self.listedTakes(app) == 9)
                #expect(try await Self.dayLine(app).hasPrefix("6 takes, "))
            }
        }

        @Test func searchNarrowsTheList() async throws {
            try await withApp { app in
                try await app.show(.takes)
                let field = try await app.element(.id("takes.search"))
                try app.enter("oat milk", into: field)
                try await Wait.until("one result") {
                    Self.listedTakes(app) == 1
                }
                #expect(try await app.text(.id("page.subtitle")) == "1 result")
                try app.enter("", into: field)
                // Rows the list puts back below the window keep an estimated height until
                // they scroll in, so only the day in view can be counted by height here.
                try await Wait.until("the day's takes back") {
                    Self.listedTakes(app) >= 6
                }
                #expect(try await Self.dayLine(app).hasPrefix("6 takes, "))
            }
        }

        @Test func selectingATakeShowsItsDetail() async throws {
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: "Buy oat milk")
                try await Wait.until("the detail of the oat milk take") {
                    app.mainWindowNow?.first(.id("takes.detail.app"))?.value == "Notes"
                }
                let detail = try await app.element(.id("takes.detail"))
                #expect(detail.first(.containing("Buy oat milk, coffee beans")) != nil)
                #expect(try await app.text(.id("takes.dayTitle")).hasPrefix("Today, "))
            }
        }

        /// What it heard shows only where the words differ from what was written; this take
        /// was written as heard, so the open take has none. The words struck through for a
        /// take that differs are `HistoryHeard`'s, covered offscreen.
        @Test func aTakeWrittenAsHeardShowsNoWhatItHeard() async throws {
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: "Remember to water the ferns")
                let detail = try await app.element(.id("takes.detail"))
                #expect(detail.first(.id("takes.heard")) == nil)
            }
        }

        @Test func copyPutsTheTextOnTheClipboard() async throws {
            let clipboard = ClipboardGuard()
            defer { clipboard.restore(ifHolding: "On my way, see you soon.") }
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: "On my way")
                try await app.press(.id("takes.copy"))
                try await Wait.until("the take on the clipboard") {
                    ClipboardGuard.string == "On my way, see you soon."
                }
                _ = try await app.element(AXQuery.id("takes.copy").with(text: .exact("Copied")))
            }
        }

        /// Delete on the open take removes it at once; Undo (Cmd-Z) is the Edit menu's item,
        /// pressed through Accessibility. Undo acts on the key window, which an app in the background may not
        /// have, so that half skips when the take does not come back.
        @Test func deleteRemovesATakeAndUndoPutsItBack() async throws {
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: "On my way")
                try await app.press(.id("takes.delete"))
                try await Wait.until("the take gone from the day's count") {
                    app.mainWindowNow?.first(.id("page.subtitle"))?.snapshot.text?
                        .hasPrefix("5 takes, ") == true
                }
                #expect(Self.listedTakes(app) == 8)
                try await app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                try await app.waitOrSkip(
                    "the take back after Edit > Undo",
                    because:
                        "Undo acts on the key window, and an app in the background may have none"
                ) {
                    app.mainWindowNow?.first(.id("takes.detail"))?.first(
                        .containing("On my way")) != nil
                }
                #expect(try await Self.dayLine(app).hasPrefix("6 takes, "))
            }
        }

        /// The Delete key is the Edit menu's Delete, which reaches the list's delete command when
        /// the list is the key window's focus, and deletes the open take at once. Skips when an
        /// app in the background does not route it there.
        @Test func editDeleteDeletesTheOpenTake() async throws {
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: "On my way")
                try? await app.element(.id("takes.list")).setFocused()
                try await app.pressMenuItem(["Edit", "Delete"], identifier: "delete:")
                try await app.waitOrSkip(
                    "the take gone after Edit > Delete",
                    because:
                        "Delete acts on the key window's focus, and an app in the background may have none"
                ) { Self.listedTakes(app) == 8 }
            }
        }

        @Test func playIsThereForATakeWithAudioOnly() async throws {
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: "Could we move the review")
                try await Wait.until("play on for the take with audio") {
                    app.mainWindowNow?.first(.id("takes.play"))?.isEnabled == true
                }
                try await Self.select(app, holding: "On my way")
                try await Wait.until("play off for a take without audio") {
                    app.mainWindowNow?.first(.id("takes.play"))?.isEnabled == false
                }
            }
        }

        /// Fix a word on the open take: select the heard words, press Return for the Always
        /// write as popover, write them as they should be, and press Always. The take's text
        /// changes and the Dictionary gains the rule as one the person typed, not a learned one:
        /// learning weighs only edits made to pasted text in another app. Possibly flaky; see
        /// `.keysToProcess`.
        @Test(.tags(.keysToProcess)) func alwaysWriteAsFixesTheTakeAndSavesTheRule() async throws {
            let before = "Buy oat milk, coffee beans and a new notebook."
            let after = "Buy Avenly, coffee beans and a new notebook."
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: before)
                let detail = try await app.element(.id("takes.detail"))
                try await app.press(.id("takes.fix"), in: detail)
                _ = try await app.element(.containing("Select the words to fix."), in: detail)
                let text = try await app.element(
                    AXQuery.role("AXTextArea").with(text: .contains(before)), in: detail)
                var heard = CFRange(
                    location: (before as NSString).range(of: "oat milk").location,
                    length: "oat milk".utf16.count)
                try text.set("AXSelectedTextRange", try #require(AXValueCreate(.cfRange, &heard)))
                #expect(text.attribute("AXSelectedText") as? String == "oat milk")
                try await app.keysToProcess(
                    [Keyboard.returnKey], focusing: text, expecting: "the Always write as popover"
                ) { app.app.first(.id("takes.fix.writeAs")) != nil }
                let field = try await app.element(.id("takes.fix.writeAs"), in: app.app)
                #expect(field.value == "oat milk")
                try app.enter("Avenly", into: field)
                let always = try await Wait.value("Always to turn on") {
                    app.app.first(.id("takes.fix.always")).flatMap {
                        $0.isEnabled == true ? $0 : nil
                    }
                }
                try always.press()
                try await app.waitGone(.id("takes.fix.writeAs"), in: app.app)
                _ = try await app.element(.containing(after), in: detail)

                try await app.show(.dictionary)
                _ = try await E2E.Dictionary.row(app, "replacement:oat milk")
                #expect(
                    E2E.Dictionary.rows(app).contains { $0.hasPrefix("oat milk, written as Avenly") }
                )
                #expect(
                    try await app.text(.id("page.subtitle"))
                        == "\(E2E.Dictionary.allCount + 1) words")
                #expect(
                    try await E2E.Dictionary.tab(app, "all")
                        == "All, \(E2E.Dictionary.allCount + 1)")
                #expect(try await E2E.Dictionary.tab(app, "learned") == "Learned, 3")
                try await app.screenshot(
                    "fix-always-dictionary", window: try await app.mainWindow(),
                    comparesWithReference: false)

                try await app.relaunch()
                try await app.show(.dictionary)
                _ = try await E2E.Dictionary.row(app, "replacement:oat milk")
                try await app.show(.takes)
                try await Self.select(app, holding: after)
            }
        }

        @Test func anOpenMissedTakeOffersPasteAgain() async throws {
            try await withApp { app in
                try await app.show(.takes)
                try await Self.select(app, holding: E2EFixture.missedTodayText)
                let detail = try await app.element(.id("takes.detail"))
                let button = try await app.element(.id("takes.pasteAgain"), in: detail)
                #expect(button.isEnabled == true)
                #expect(detail.first(.containing("Did not land")) != nil)
            }
        }
    }
}
