import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct DictionaryLearnSummaryTests {
    /// 9:41 on Sunday 4 October 2026, UTC.
    private static let now = Date(timeIntervalSince1970: 1_791_106_860)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
    private static let locale = Locale(identifier: "en_US")

    private static func record(
        _ spoken: String, _ written: String, _ origin: ReplacementOrigin, at: Date?
    ) -> ReplacementRecord {
        ReplacementRecord(
            replacement: Replacement(spoken: spoken, written: written), origin: origin,
            createdAt: at)
    }

    private static let records = [
        record("flicker", "Flickr", .learned, at: now.addingTimeInterval(-2 * 3600)),
        record("see mux", "cmux", .learned, at: now.addingTimeInterval(-3 * 86_400)),
        // Typed after the newest learned rule, so not the latest learned.
        record("T three", "T3", .typed, at: now.addingTimeInterval(-60)),
        // Learned before awaaz kept the date.
        record("Marjet", "merge it", .learned, at: nil),
    ]

    /// The page's lists for `records` and `neverLearn`, as the Dictionary page reads them.
    private static func lists(
        _ records: [ReplacementRecord], neverLearn: [NeverLearnPair]
    ) -> (replacements: [DictionaryRow], neverLearn: [NeverLearnPair]) {
        let vocabulary = Vocabulary(
            replacements: records.map(\.replacement), neverLearn: neverLearn)
        return (
            DictionaryRows.replacements(from: vocabulary, records: records),
            DictionaryRows.neverLearn(from: vocabulary)
        )
    }

    /// The strip over those lists.
    private static func make(
        health: LearnHealth, records: [ReplacementRecord], neverLearn: [NeverLearnPair] = []
    ) -> DictionaryLearnSummary {
        let lists = lists(records, neverLearn: neverLearn)
        return DictionaryLearnSummary.make(
            health: health, records: records, replacements: lists.replacements,
            neverLearn: lists.neverLearn)
    }

    @Test func theLatestIsTheNewestDatedLearnedRule() throws {
        let latest = try #require(DictionaryLearnSummary.latest(in: Self.records))
        #expect(latest.heard == "flicker")
        #expect(latest.written == "Flickr")
        #expect(latest.at == Self.now.addingTimeInterval(-2 * 3600))
        #expect(DictionaryLearnSummary.latest(in: [Self.records[2], Self.records[3]]) == nil)
        #expect(DictionaryLearnSummary.latest(in: []) == nil)
    }

    /// Learning learned four words and the person put one back, which left Learned for Never
    /// learn: the strip counts the three rows Learned lists and the one put back, not the four
    /// the health counts have seen.
    @Test func theStripCountsWhatTheLearnedTabLists() {
        let health = LearnHealth(learned: 4, removed: 1, fired: 9)
        let putBack = [NeverLearnPair(heard: "tech tips", written: "tech debt")]
        let lists = Self.lists(Self.records, neverLearn: putBack)
        let learnedTab = lists.replacements.filter(DictionaryRows.Tab.learned.includes)
        let summary = Self.make(health: health, records: Self.records, neverLearn: putBack)
        #expect(learnedTab.count == 3)
        #expect(
            summary
                == .learned(
                    count: learnedTab.count, putBack: lists.neverLearn.count,
                    latest: DictionaryLearnSummary.latest(in: Self.records)))
        #expect(summary.countPhrases?.learned == "3 learned")
        #expect(summary.countPhrases?.putBack == "1 put back")
        #expect(summary.countsLine == "3 learned from your fixes, 1 put back by you")
        #expect(summary.latest?.heard == "flicker")
    }

    @Test func oneOfEachReadsInTheSingular() {
        let summary = Self.make(
            health: LearnHealth(learned: 2, removed: 1), records: [Self.records[0]],
            neverLearn: [NeverLearnPair(heard: "four", written: "for")])
        #expect(summary.countsLine == "1 learned from your fixes, 1 put back by you")
    }

    @Test func undoneRulesLeaveTheCountsWithoutALatest() {
        let summary = Self.make(health: LearnHealth(learned: 2, undone: 2), records: [])
        #expect(summary == .learned(count: 0, putBack: 0, latest: nil))
        #expect(summary.latest == nil)
        #expect(summary.countsLine == "0 learned from your fixes, 0 put back by you")
    }

    @Test func aLearnedRuleShowsTheStripBeforeAnyCount() {
        // An imported learned rule is not in the health counts, but it is still learned.
        let summary = Self.make(health: LearnHealth(), records: Self.records)
        #expect(summary.latest?.written == "Flickr")
        #expect(summary.countPhrases?.learned == "3 learned")
    }

    @Test func nothingLearnedYetShowsTheHowTo() {
        let summary = Self.make(health: LearnHealth(), records: [Self.records[2]])
        #expect(summary == .howTo)
        #expect(summary.countPhrases == nil)
        #expect(summary.countsLine == nil)
        #expect(summary.latest == nil)
        #expect(
            DictionaryLearnSummary.howToLine
                == "Fix a word where it landed, or in Takes. When you fix the same word twice, awaaz learns it."
        )
    }

    @Test(arguments: [
        (30.0, "just now"),
        (2 * 3600.0, "2 hours ago"),
        (5 * 60.0, "5 minutes ago"),
        (3 * 86_400.0, "3 days ago"),
    ])
    func whenReadsHowLongAgo(ago: TimeInterval, expected: String) {
        #expect(
            DictionaryLearnSummary.when(
                Self.now.addingTimeInterval(-ago), now: Self.now, locale: Self.locale,
                calendar: Self.calendar) == expected)
    }

    @Test func theCopyIsPlainASCII() {
        let copy = [
            DictionaryLearnSummary.howToLine,
            DictionaryLearnSummary.howToExample.heard,
            DictionaryLearnSummary.howToExample.written,
        ]
        #expect(copy.allSatisfy { $0.allSatisfy(\.isASCII) })
    }
}
