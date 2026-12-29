import AppKit
import AwaazCore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Meetings {
        static let named = "Hi both, can you hear me all right?"
        static let unsorted = "Morning! Did the parcel arrive?"

        static func open(_ app: AppSession, holding text: String, title: String) async throws {
            try await app.show(.meetings)
            try await app.press(AXQuery.id("meetings.row").with(text: .contains(text)))
            _ = try await app.element(AXQuery.id("meetings.title").with(text: .exact(title)))
        }

        static func turns(_ app: AppSession) -> [String] {
            app.elements(.id("meetings.turn")).map { $0.snapshot.texts.joined(separator: " ") }
        }

        @Test func theListShowsEachMeetingByDayNewestFirst() async throws {
            try await withApp { app in
                try await app.show(.meetings)
                #expect(try await app.text(.id("page.subtitle")) == "3 meetings")
                let rows = app.elements(.id("meetings.row")).compactMap { $0.snapshot.text }
                #expect(rows.count == 3)
                #expect(rows.first?.contains(Self.named) == true)
                #expect(rows.first?.contains("Priya") == true)
                #expect(rows.dropFirst().first?.contains(Self.unsorted) == true)
                #expect(rows.last?.contains("Interrupted") == true)
                let list = try await app.element(.id("meetings.list"))
                for heading in ["Today", "Yesterday"] {
                    #expect(list.first(.containing(heading)) != nil, "the \(heading) heading")
                }
            }
        }

        @Test func aMeetingReadsWhoSaidWhatAndWhen() async throws {
            try await withApp { app in
                try await Self.open(app, holding: Self.named, title: "Safari call")
                #expect(
                    try await app.text(.id("meetings.people")) == "With You, Priya, and Speaker 3")
                try await Wait.until("the meeting's seven turns") { Self.turns(app).count == 7 }
                let turns = Self.turns(app)
                #expect(turns.first?.contains("0:04") == true)
                #expect(turns.first?.contains("You") == true)
                #expect(turns[3].contains("Speaker 3") == true)
                #expect(turns[3].contains("I can take the signing work this week.") == true)
                try await app.press(.id("meetings.back"))
                _ = try await app.element(.id("meetings.list"))
            }
        }

        @Test func searchFindsTheLineInTheMeeting() async throws {
            try await withApp { app in
                try await Self.open(app, holding: Self.named, title: "Safari call")
                let field = try await app.element(.id("meetings.search"))
                try app.enter("signing", into: field)
                try await Wait.until("two lines found") {
                    app.elements(.id("meetings.result")).count == 2
                }
                #expect(try await app.text(.id("page.subtitle")) == "2 results")
                // ADR 0011 D366
                #expect(Self.turns(app).isEmpty, "the results stand in place of the transcript")
                #expect(app.elements(.id("meetings.transcript")).isEmpty)
                try await app.press(
                    AXQuery.id("meetings.result").with(text: .contains("this week")))
                try await app.waitGone(.id("meetings.results"))
                _ = try await app.element(
                    AXQuery.id("meetings.turn").with(text: .contains("signing work")))
                #expect(field.value?.isEmpty != false)
            }
        }

        @Test func copyAsMarkdownPutsTheMeetingOnTheClipboard() async throws {
            let clipboard = ClipboardGuard()
            var copied = ""
            defer { clipboard.restore(ifHolding: copied) }
            try await withApp { app in
                try await Self.open(app, holding: Self.named, title: "Safari call")
                try await app.press(.id("meetings.copy"))
                copied = try await Wait.value("the meeting on the clipboard") {
                    ClipboardGuard.string.flatMap { $0.hasPrefix("# Safari call") ? $0 : nil }
                }
                #expect(copied.contains("With You, Priya, and Speaker 3."))
                #expect(copied.contains("**Priya** (0:08): Loud and clear."))
                #expect(copied.contains("**Speaker 3** (3:26): I can take the signing work"))
                _ = try await app.element(
                    AXQuery.id("meetings.copy").with(text: .exact("Copied")))
            }
        }

        // ADR 0011 D361
        @Test func aLongStretchFromThemReadsAsParagraphsEachWithItsTime() async throws {
            let clipboard = ClipboardGuard()
            var copied = ""
            defer { clipboard.restore(ifHolding: copied) }
            try await withApp { app in
                try await Self.open(app, holding: Self.unsorted, title: "FaceTime call")
                try await Wait.until("the call's eight turns") { Self.turns(app).count == 8 }
                let turns = Self.turns(app)
                #expect(
                    turns.map { $0.components(separatedBy: ", ").prefix(2).joined(separator: " ") }
                        == [
                            "Them 0:03", "You 0:06", "Them 0:11", "You 0:15", "Them 0:18",
                            "Them 1:03", "You 1:23", "Them 7:50",
                        ])
                #expect(turns[3].contains("Saturday works. Seven o'clock?"))
                #expect(
                    turns[4].contains("Seven is perfect")
                        && turns[4].contains(
                            "for the market, so park by the library instead, it is a short walk from there."
                        ))
                #expect(turns[5].contains("bring a coat") && turns[5].contains("lemon tart"))
                _ = try await app.element(
                    AXQuery.id("meetings.turn").with(text: .contains("bring a coat")))
                try await app.screenshot(
                    "meeting-paragraphs", window: try await app.mainWindow(),
                    comparesWithReference: false)

                try await app.press(.id("meetings.copy"))
                copied = try await Wait.value("the meeting on the clipboard") {
                    ClipboardGuard.string.flatMap { $0.hasPrefix("# FaceTime call") ? $0 : nil }
                }
                let paragraphs = copied.components(separatedBy: "\n\n")
                #expect(
                    paragraphs.filter { $0.hasPrefix("**Them** (") }.map { $0.prefix(16) } == [
                        "**Them** (0:03):", "**Them** (0:11):", "**Them** (0:18):",
                        "**Them** (1:03):", "**Them** (7:50):",
                    ])
                #expect(copied.contains("**You** (0:15): Saturday works. Seven o'clock?"))
                #expect(
                    copied.contains(
                        "**Them** (1:03): Oh, and bring a coat, it gets cold in the garden. Last time everyone was shivering by nine. Now, what was I going to ask you? Oh yes, dessert. Could you make the lemon tart again?"
                    ))
            }
        }

        // ADR 0011 D365
        @Test func deleteRemovesAMeetingAndUndoPutsItBack() async throws {
            try await withApp { app in
                try await Self.open(app, holding: Self.unsorted, title: "FaceTime call")
                try await app.press(.id("meetings.delete"))
                _ = try await app.element(
                    AXQuery.id("page.subtitle").with(text: .exact("2 meetings")))
                #expect(app.elements(.id("meetings.row")).count == 2)
                try await app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                try await app.waitOrSkip(
                    "the meeting back after Edit > Undo",
                    because:
                        "Undo acts on the key window, and an app in the background may have none"
                ) {
                    app.mainWindowNow?.first(
                        AXQuery.id("meetings.title").with(text: .exact("FaceTime call"))) != nil
                }
                try await Wait.until("its eight turns back") { Self.turns(app).count == 8 }
            }
        }

        static func rename(_ app: AppSession, to name: String) async throws {
            let popover = try await app.element(.id("meetings.rename"), in: app.app)
            let field = try await app.element(.id("meetings.rename.field"), in: popover)
            try app.enter(name, into: field)
            try await Wait.until("Rename to be on for \(name)") {
                popover.first(.id("meetings.rename.save"))?.isEnabled == true
            }
            try await app.press(.id("meetings.rename.save"), in: popover)
            try await app.waitGone(.id("meetings.rename"), in: app.app)
        }

        // ADR 0011 D373
        @Test func renamingASpeakerNamesEveryLineAndKeepsTheNameAfterARelaunch() async throws {
            let clipboard = ClipboardGuard()
            var copied = ""
            defer { clipboard.restore(ifHolding: copied) }
            try await withApp { app in
                try await Self.open(app, holding: Self.named, title: "Safari call")
                try await app.press(AXQuery.id("meetings.person").with(text: .exact("Speaker 3")))
                try await Self.rename(app, to: "Dev")
                try await Wait.until("both of Speaker 3's turns say Dev") {
                    let turns = Self.turns(app)
                    return turns.count == 7 && turns[3].contains("Dev")
                        && turns[5].contains("Dev") && !turns.contains { $0.contains("Speaker 3") }
                }
                #expect(try await app.text(.id("meetings.people")) == "With You, Priya, and Dev")
                try await app.screenshot(
                    "meeting-renamed", window: try await app.mainWindow(),
                    comparesWithReference: false)

                try await app.press(.id("meetings.copy"))
                copied = try await Wait.value("the meeting on the clipboard") {
                    ClipboardGuard.string.flatMap { $0.hasPrefix("# Safari call") ? $0 : nil }
                }
                #expect(copied.contains("With You, Priya, and Dev."))
                #expect(copied.contains("**Dev** (3:26): I can take the signing work"))
                #expect(copied.contains("**Dev** (12:36): Should we send the notes"))
                #expect(!copied.contains("Speaker 3"))

                try await app.relaunch()
                try await Self.open(app, holding: Self.named, title: "Safari call")
                #expect(try await app.text(.id("meetings.people")) == "With You, Priya, and Dev")
                try await Wait.until("Dev's turns after the relaunch") {
                    let turns = Self.turns(app)
                    return turns.count == 7 && turns[3].contains("Dev") && turns[5].contains("Dev")
                }
            }
        }

        // ADR 0011 D373
        @Test func youAreRenamedFromATurnAndUndoBringsYouBack() async throws {
            try await withApp { app in
                try await Self.open(app, holding: Self.unsorted, title: "FaceTime call")
                let mine = try await app.element(
                    AXQuery.id("meetings.turn").with(text: .contains("The lamp is lovely")))
                try mine.perform(named: "Rename You")
                try await Self.rename(app, to: "Robin")
                try await Wait.until("my turns say Robin") {
                    Self.turns(app).filter { $0.contains("Robin") }.count == 3
                }
                #expect(try await app.text(.id("meetings.people")) == "With Robin and Them")

                try await app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                try await app.waitOrSkip(
                    "You back after Edit > Undo",
                    because:
                        "Undo acts on the key window, and an app in the background may have none"
                ) {
                    app.mainWindowNow?.first(
                        AXQuery.id("meetings.people").with(text: .exact("With You and Them")))
                        != nil
                }
                #expect(!Self.turns(app).contains { $0.contains("Robin") })
            }
        }

        static let asking = "Morning, everyone. Shall we start with the boxes?"
        static let asks = [
            "Name Speaker 3 as Tom Becker", "Name Speaker 4 as Nadia Ruiz",
        ]

        static func questions(_ app: AppSession) -> [String] {
            app.elements(.id("meetings.suggestion")).compactMap { $0.snapshot.text }
        }

        static func openAsking(_ app: AppSession) async throws {
            try await open(app, holding: asking, title: "Kestrel weekly sync")
        }

        // ADR 0011 D421
        @Test func aVoiceTheTalkPointsAtAsksAndOneClickNamesIt() async throws {
            try await withApp(arguments: { _ in [E2EFixture.asksNamesFlag] }) { app in
                try await Self.openAsking(app)
                try await Wait.until("both questions") { Self.questions(app) == Self.asks }
                let question = try await app.element(
                    AXQuery.id("meetings.suggestion").with(text: .exact(Self.asks[0])))
                let help = question.help ?? ""
                #expect(
                    help.contains("Lena said \"Thanks, Tom\" right after this voice."), "\(help)")
                try await app.screenshot(
                    "meeting-asks", window: try await app.mainWindow(),
                    comparesWithReference: false)

                try await app.relaunch()
                try await Self.openAsking(app)
                try await Wait.until("both questions after the relaunch") {
                    Self.questions(app) == Self.asks
                }
                try await app.press(
                    AXQuery.id("meetings.suggestion").with(text: .exact(Self.asks[0])))
                try await Wait.until("only the other question left") {
                    Self.questions(app) == [Self.asks[1]]
                }
                #expect(
                    try await app.text(.id("meetings.people"))
                        == "With You, Lena, Tom Becker, and Speaker 4")
                try await Wait.until("the voice's turns to say Tom Becker") {
                    let turns = Self.turns(app)
                    return turns.contains { $0.contains("Tom Becker") }
                        && !turns.contains { $0.contains("Speaker 3") }
                }
                try await app.screenshot(
                    "meeting-answered", window: try await app.mainWindow(),
                    comparesWithReference: false)

                try await app.relaunch()
                try await Self.openAsking(app)
                try await Wait.until("the answered question gone for good") {
                    Self.questions(app) == [Self.asks[1]]
                }
                #expect(
                    try await app.text(.id("meetings.people"))
                        == "With You, Lena, Tom Becker, and Speaker 4")
            }
        }

        // ADR 0011 D421
        @Test func theReasonInTheRenamePopoverGoesToItsLine() async throws {
            try await withApp(arguments: { _ in [E2EFixture.asksNamesFlag] }) { app in
                try await Self.openAsking(app)
                let line = AXQuery.id("meetings.turn").with(text: .contains("That settles the"))
                try await Wait.until("both questions") { Self.questions(app) == Self.asks }
                #expect(app.elements(line).isEmpty, "the line is far below the first turns")
                try await app.press(AXQuery.id("meetings.person").with(text: .exact("Speaker 3")))
                let popover = try await app.element(.id("meetings.rename"), in: app.app)
                let reason = try await app.element(.id("meetings.rename.reason"), in: popover)
                #expect(
                    reason.snapshot.text == "Lena said \"Thanks, Tom\" right after this voice.")
                let window = try #require(try await app.mainWindow().frame)
                try await CalendarNames.shoot(window, "meeting-asks-why", for: app)
                let renames = try await app.element(
                    AXQuery.role("AXStaticText").with(text: .prefix("Renames all")), in: popover)
                let oneLine = try #require(renames.frame).height
                let drawn = try #require(reason.frame).height
                #expect(
                    drawn >= 2 * oneLine - 1,
                    "the reason is cut to one line: \(drawn) pt beside a line of \(oneLine) pt")
                try await app.press(.id("meetings.rename.reason"), in: popover)
                try await app.waitGone(.id("meetings.rename"), in: app.app)
                _ = try await app.element(line)
                try await app.screenshot(
                    "meeting-asks-line", window: try await app.mainWindow(),
                    comparesWithReference: false)
            }
        }

        // ADR 0011 D421
        @Test func undoingAnAnswerBringsTheQuestionBack() async throws {
            try await withApp(arguments: { _ in [E2EFixture.asksNamesFlag] }) { app in
                try await Self.openAsking(app)
                try await Wait.until("both questions") { Self.questions(app) == Self.asks }
                try await app.press(
                    AXQuery.id("meetings.suggestion").with(text: .exact(Self.asks[0])))
                try await Wait.until("only the other question left") {
                    Self.questions(app) == [Self.asks[1]]
                }
                try await app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                try await app.waitOrSkip(
                    "the question back after Edit > Undo",
                    because:
                        "Undo acts on the key window, and an app in the background may have none"
                ) {
                    Self.questions(app) == Self.asks
                }
                #expect(
                    try await app.text(.id("meetings.people"))
                        == "With You, Lena, Speaker 3, and Speaker 4")
            }
        }

        @Test func anInterruptedMeetingSaysSoAndKeepsItsLines() async throws {
            try await withApp { app in
                try await app.show(.meetings)
                try await app.press(
                    AXQuery.id("meetings.row").with(text: .contains("interrupted")))
                let note = try await app.text(.id("meetings.note"))
                #expect(note.contains("awaaz stopped 5 min in."))
                try await Wait.until("its three turns") { Self.turns(app).count == 3 }
            }
        }
    }
}
