import AppKit
import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct Today {
        @Test func headlineCountsTodaysWordsAndTopApp() async throws {
            try await withApp { app in
                let headline = try await app.element(.id("today.headline"))
                #expect(headline.label == "Today you said 52 words, the most to Mail")
            }
        }

        @Test func numbersLineMatchesTheFixture() async throws {
            try await withApp { app in
                // 52 words over 66 s of speech is 47 a minute.
                let figures = try await app.text(.id("page.subtitle"))
                #expect(figures == "6 takes, 47 wpm, 1 did not land, 2 words learned")
            }
        }

        @Test func dayTraceHasABurstForEveryTakeAndMarksTheMiss() async throws {
            try await withApp { app in
                let bursts = app.elements(.id("today.trace.burst"))
                let expected = app.fixture.todayTakes.map { take in
                    let row = HistoryRow(take)
                    return "Take at \(row.time), \(row.appLabel)"
                        + (row.didNotLand ? ", did not land" : "")
                }
                #expect(Set(bursts.compactMap(\.label)) == Set(expected))
                #expect(bursts.count == 6)
                #expect(bursts.filter { $0.label?.hasSuffix("did not land") == true }.count == 1)
            }
        }

        @Test func recentTakesListNewestFirst() async throws {
            try await withApp { app in
                let rows = app.elements(.id("today.take"))
                let texts = rows.compactMap { $0.snapshot.text }
                let expected = app.fixture.todayTakes.map(\.finalText)
                #expect(rows.count == expected.count)
                for (text, final) in zip(texts, expected) {
                    #expect(text.contains(final.prefix(40)), "\(text) should hold \(final)")
                }
            }
        }

        @Test func missedTakeShowsTheMarkerAndPasteAgain() async throws {
            try await withApp { app in
                let rows = app.elements(.id("today.take"))
                let missed = rows.filter { $0.snapshot.text?.contains("Did not land") == true }
                #expect(missed.count == 1)
                let row = try #require(missed.first)
                #expect(row.snapshot.text?.contains(E2EFixture.missedTodayText) == true)
                #expect(row.customActions.contains("Paste again"))
                for other in rows where other.snapshot.text?.contains("Did not land") != true {
                    #expect(!other.customActions.contains("Paste again"))
                }
                let badge = app.elements(.id("sidebar.today")).compactMap(\.value)
                #expect(badge.contains("1 take did not land"))
            }
        }

        /// The E2E bundle has no Accessibility grant of its own (it is a new bundle id, and a
        /// grant needs a person in System Settings), so Paste again cannot read a focused field
        /// and takes its clipboard fallback: the take's text on the general pasteboard, which
        /// the test only reads, and the caption under the take. No other app is opened or
        /// brought forward to paste into.
        @Test func pasteAgainFallsBackToTheClipboard() async throws {
            let clipboard = ClipboardGuard()
            defer { clipboard.restore(ifHolding: E2EFixture.missedTodayText) }
            try await withApp { app in
                let marker = ClipboardGuard.changeCount
                let row = try await app.element(
                    AXQuery.id("today.take").with(text: .contains("Did not land")))
                try row.perform(named: "Paste again")
                try await Wait.until("the take on the clipboard", timeout: .seconds(8)) {
                    ClipboardGuard.changeCount != marker
                        && ClipboardGuard.string == E2EFixture.missedTodayText
                }
                _ = try await app.element(
                    AXQuery.id("today.take").with(text: .contains("Copied, paste with Cmd-V")))
            }
        }

        @Test func learnedListShowsTodaysWordsNewestFirst() async throws {
            try await withApp { app in
                let words = app.elements(.id("today.learned.word")).compactMap(\.label)
                #expect(
                    words == [
                        "Heard flicker pro, now written Flickr Pro",
                        "Heard tail scale, now written Tailscale",
                    ])
                #expect(app.elements(.containing("From your fix in Notes")).count == 1)
            }
        }

        @Test func undoingALearnedWordRemovesIt() async throws {
            try await withApp { app in
                try await app.press(.id("today.learned.undo"))
                try await app.waitGone(
                    AXQuery.id("today.learned.word").with(text: .contains("flicker pro")))
                #expect(
                    try await app.text(.id("page.subtitle")).hasSuffix("1 word learned"))
            }
        }

        @Test func thisWeekMatchesTheFixture() async throws {
            try await withApp { app in
                let fixture = app.fixture
                let rows = fixture.takes.map(HistoryRow.init)
                let week = TodaySummary.week(
                    rows: rows, now: fixture.now, calendar: .current, locale: .autoupdatingCurrent)
                let words = fixture.weekTakes.reduce(0) {
                    $0 + $1.finalText.split(whereSeparator: \.isWhitespace).count
                }
                #expect(week.first { $0.label == "Words" }?.value == words.formatted())
                #expect(
                    try await app.text(.id("today.week.words")) == "Words, \(words.formatted())")
                #expect(
                    try await app.text(.id("today.week.takes"))
                        == "Takes, \(fixture.weekTakes.count)")
                let hour = try #require(week.first { $0.label == "Busiest hour" }?.value)
                #expect(
                    try await app.text(.id("today.week.busiest hour")) == "Busiest hour, \(hour)")
            }
        }

        @Test func allTakesLinkOpensTakes() async throws {
            try await withApp { app in
                try await app.press(.id("today.link.takes"))
                _ = try await app.element(AppSession.marker(of: .takes))
                #expect(try await app.sidebarRow(.takes).isSelected == true)
            }
        }

        @Test func dictionaryLinkOpensDictionary() async throws {
            try await withApp { app in
                try await app.press(.id("today.link.learned on its own"))
                _ = try await app.element(AppSession.marker(of: .dictionary))
            }
        }
    }
}
