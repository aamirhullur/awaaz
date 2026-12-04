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
                try await Wait.until("its five turns back") { Self.turns(app).count == 5 }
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
