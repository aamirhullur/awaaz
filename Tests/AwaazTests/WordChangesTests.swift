import AwaazCore
import Foundation
import Testing

@testable import Awaaz

@Suite struct WordChangesTests {
    private typealias Segment = WordChanges.Segment

    @Test func punctuationThatClosesAWordIsItsOwnToken() {
        #expect(
            WordChanges.tokens(in: "near the Dock? Look.")
                == [
                    .init(text: "near", spaced: true), .init(text: "the", spaced: true),
                    .init(text: "Dock", spaced: true), .init(text: "?", spaced: false),
                    .init(text: "Look", spaced: true), .init(text: ".", spaced: false),
                ])
    }

    @Test func aLonePunctuationMarkStaysAWord() {
        #expect(WordChanges.tokens(in: "a - b ?").map(\.text) == ["a", "-", "b", "?"])
    }

    @Test func theSameWordsAreOneKeptRun() {
        let changes = WordChanges(said: "check the pill", written: "check the pill")
        #expect(changes.segments == [Segment(kind: .kept, text: "check the pill", spaced: true)])
    }

    @Test func aCapitalTheWriterAddedIsNotAChange() {
        let changes = WordChanges(said: "can you", written: "Can you")
        #expect(changes.segments == [Segment(kind: .kept, text: "Can you", spaced: true)])
    }

    @Test func fillersAreRemovedAndPunctuationAdded() {
        let changes = WordChanges(said: "um so can you uh check", written: "Can you check?")
        #expect(
            changes.segments == [
                Segment(kind: .removed, text: "um so", spaced: true),
                Segment(kind: .kept, text: "Can you", spaced: true),
                Segment(kind: .removed, text: "uh", spaced: true),
                Segment(kind: .kept, text: "check", spaced: true),
                Segment(kind: .added, text: "?", spaced: false),
            ])
    }

    @Test func aSwapListsTheDroppedWordsBeforeTheWrittenOnes() {
        let changes = WordChanges(said: "look at it first", written: "start with it")
        #expect(
            changes.segments == [
                Segment(kind: .removed, text: "look at", spaced: true),
                Segment(kind: .added, text: "start with", spaced: true),
                Segment(kind: .kept, text: "it", spaced: true),
                Segment(kind: .removed, text: "first", spaced: true),
            ])
    }

    @Test func theResultLeavesOutTheRemovedRuns() {
        let changes = WordChanges(said: "um so can you uh check", written: "Can you check?")
        #expect(changes.result.allSatisfy { $0.kind != .removed })
        #expect(changes.resultText == "Can you check?")
        #expect(String(HistoryHeard.heard(changes).characters) == "um so Can you uh check")
    }

    @Test func emptyTextOnEitherSideIsAllOneChange() {
        #expect(
            WordChanges(said: "", written: "Hello.").segments
                == [Segment(kind: .added, text: "Hello.", spaced: true)])
        #expect(
            WordChanges(said: "um", written: "").segments
                == [Segment(kind: .removed, text: "um", spaced: true)])
        #expect(WordChanges(said: "", written: "").segments.isEmpty)
    }
}

@Suite struct LevelSampleTests {
    @Test(arguments: AppProfile.RewriteLevel.allCases)
    func everyLevelHasAnOutput(level: AppProfile.RewriteLevel) {
        #expect(LevelSample.fixed.written[level] != nil)
    }

    @Test(arguments: AppProfile.RewriteLevel.allCases)
    func theChangesPutBothSidesBackTogether(level: AppProfile.RewriteLevel) throws {
        let sample = LevelSample.fixed
        let changes = sample.changes(at: level)
        #expect(changes.resultText == (try #require(sample.written[level])))
        #expect(
            String(HistoryHeard.heard(changes).characters).lowercased() == sample.said.lowercased())
    }

    @Test func eachLevelChangesMoreThanTheOneBelow() {
        let changed = AppProfile.RewriteLevel.allCases.map { level in
            LevelSample.fixed.changes(at: level).segments
                .filter { $0.kind != .kept }
                .map { WordChanges.tokens(in: $0.text).count }
                .reduce(0, +)
        }
        #expect(changed == changed.sorted())
        #expect(Set(changed).count == changed.count)
    }

    @Test func lightOnlyDropsFillersAndRespellsTheDictionaryWord() {
        let removed = LevelSample.fixed.changes(at: .light).segments
            .filter { $0.kind == .removed }.map(\.text)
        #expect(removed == ["um so", "uh", "like", "fix bar placement"])
    }

    @Test func aLevelWithoutAnOutputChangesNothing() {
        let sample = LevelSample(said: "check the pill", written: [:])
        #expect(sample.changes(at: .full).segments.allSatisfy { $0.kind == .kept })
    }
}
