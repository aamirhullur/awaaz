import AwaazCore
import AwaazWriting
import Foundation
import Testing

@testable import AwaazCuts

// ADR 0019 D5
@Suite struct ChunkTests {
    private let text = CutWords(
        "The first point is short. The second point runs a little longer than that. Done.")

    @Test func chunksEndAtSentenceEndsAndFitTheLine() throws {
        let tagger = try Fixture.tagger(maxTokens: 12) { _ in [] }
        let segment = try #require(text.segments.first)
        let chunks = try tagger.chunks(of: segment, in: text, by: .now + .seconds(60))
        #expect(chunks.map(\.words) == [0..<5, 5..<14, 14..<15])
        for chunk in chunks {
            #expect(text.endsSentence[chunk.words.upperBound - 1])
            #expect(tagger.tokenizer.line(encoded: chunk.tokens).ids.count <= 12)
        }
    }

    @Test func sentencesShareALineWhileTheyFit() throws {
        let tagger = try Fixture.tagger(maxTokens: 512) { _ in [] }
        let segment = try #require(text.segments.first)
        let chunks = try tagger.chunks(of: segment, in: text, by: .now + .seconds(60))
        #expect(chunks.map(\.words) == [0..<15])
        #expect(
            tagger.tokenizer.line(encoded: chunks[0].tokens) == tagger.tokenizer.line(text.words))
    }

    @Test func aSentenceTooLongForOneLineIsSplitBetweenWords() throws {
        let tagger = try Fixture.tagger(maxTokens: 8) { _ in [] }
        let long = CutWords("one two three four five six seven eight nine ten.")
        let chunks = try tagger.chunks(of: 0..<10, in: long, by: .now + .seconds(60))
        #expect(chunks.map(\.words) == [0..<6, 6..<10])
        #expect(chunks.allSatisfy { tagger.tokenizer.line(encoded: $0.tokens).ids.count <= 8 })
    }

    @Test func everyChunkIsTaggedAndItsCutsLandOnTheirWords() throws {
        let seen = SeenLines()
        let tagger = try Fixture.tagger(maxTokens: 12) { ids in
            seen.record(ids)
            return ids.map { _ in 0 }
        }
        _ = try tagger.cuts(in: text, by: .now + .seconds(60))
        #expect(seen.all.count == 3)
        #expect(seen.all[1] == tagger.tokenizer.line(Array(text.words[5..<14])).ids)
    }
}

// ADR 0019 D6
@Suite struct CommandBoundaryTests {
    @Test func commandsAndTheSentenceScratchedAreNeverTagged() {
        let text = CutWords("Send it today. Send it maybe Friday. Scratch that. Send it Monday.")
        #expect(text.segments == [0..<3, 9..<12])
    }

    @Test func aNewLineSplitsTheTextIntoTwoSegments() {
        let text = CutWords("We should, we need to go. New line. Then lunch.")
        #expect(text.segments == [0..<6, 8..<10])
    }

    @Test func aScratchRightAfterAScratchReachesBackAWholeSentence() {
        let text = CutWords("Keep this. Drop this. Scratch that. Scratch that. Last one.")
        #expect(text.segments == [8..<10])
    }

    @Test func textWithNoCommandIsOneSegment() {
        #expect(CutWords("Let's meet on Thursday, no wait, on Friday.").segments == [0..<8])
    }

    @Test func theModelSeesOnlyTheSegmentsAndTheCommandsStayAsToday() async throws {
        let seen = SeenLines()
        let tokenizer = try Fixture.tokenizer()
        let twice = tokenizer.encode("the", spaced: true) + tokenizer.encode("the", spaced: true)
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger { ids in
                seen.record(ids)
                return ids.indices.map { ids[$0...].starts(with: twice) ? Float(1) : 0 }
            }
        }
        let heard = "Send the the report. Send it the Friday. Scratch that. Send it Monday."
        let answer = await tagger.cut(ShapedText(heard: heard), by: .now + .seconds(60))
        #expect(answer.fallback == nil)
        #expect(
            answer.text.text == "Send the report. Send it the Friday. Scratch that. Send it Monday."
        )
        #expect(
            seen.all == [
                tokenizer.line(["Send", "the", "the", "report."]).ids,
                tokenizer.line(["Send", "it", "Monday."]).ids,
            ])
        let shaper = Shaper(replacements: [], snippets: [])
        #expect(
            shaper.shape(answer.text, mode: .dictate).text == "Send the report. Send it Monday.")
    }
}

// ADR 0019 D7
@Suite struct ApplyCutsTests {
    @Test func aCorrectionLeavesTheRepairWithItsSpacingAndMarks() {
        let heard = ShapedText(heard: "Let's meet on Thursday, no wait, on Friday at 3 pm.")
        let cut = heard.cutting(words: [2, 3, 4, 5])
        #expect(cut.text == "Let's meet on Friday at 3 pm.")
        #expect(cut.spans.allSatisfy { $0.origin == .heard })
        let repair = (cut.text as NSString).range(of: "on Friday")
        #expect(
            cut.heardRange(of: repair.location..<(repair.location + repair.length))
                == 33..<42)
        #expect(cut.removed == [11..<13, 14..<23, 24..<26, 27..<32])
    }

    @Test func aRestartAtTheStartCapitalizesTheWordThatOpensTheSentence() {
        let cut = ShapedText(heard: "We should, we need to finish.").cutting(words: [0, 1])
        #expect(cut.text == "We need to finish.")
        #expect(cut.spans.first?.origin == .cleanup)
        #expect(cut.spans.first?.heardRange == 11..<13)
    }

    @Test func aCutLastWordHandsItsFullStopToTheWordBefore() {
        let cut = ShapedText(heard: "I will call you tomorrow, today.").cutting(words: [5])
        #expect(cut.text == "I will call you tomorrow.")
    }

    // ADR 0019 D15
    @Test(
        "a cut the sentence goes on after keeps the sentence open",
        arguments: [
            (
                "Let's meet on Thursday. No, wait on Friday at 3 p.m.", [2, 3, 4, 5],
                "Let's meet on Friday at 3 p.m."
            ),
            (
                "Let's meet on Thursday. No, wait on Friday at 3 p.m.", [2, 3, 4],
                "Let's meet wait on Friday at 3 p.m."
            ),
            ("Book it at 3 p.m. actually make it 4 p.m.", [3, 4, 5, 6, 7], "Book it at 4 p.m."),
            ("Book it at 3 p.m. actually make it 4 p.m.", [3, 4, 5], "Book it at make it 4 p.m."),
            ("Send it to Sam. No, Alex.", [3, 4], "Send it to Alex."),
        ])
    func aCutInsideASentenceKeepsItOpen(heard: String, words: [Int], expected: String) {
        #expect(ShapedText(heard: heard).cutting(words: Set(words)).text == expected)
    }

    // ADR 0019 D15
    @Test func aCutBeforeANewSentenceStillHandsOnItsFullStop() {
        let cut = ShapedText(heard: "We ship on Friday, um. Then we rest.").cutting(words: [4])
        #expect(cut.text == "We ship on Friday. Then we rest.")
    }

    @Test func noCutsGivesTheTextBack() {
        let heard = ShapedText(heard: "Nothing to cut here.")
        #expect(heard.cutting(words: []) == heard)
    }

    @Test func aSegmentTheModelWouldEmptyKeepsEveryWord() throws {
        let tagger = try Fixture.tagger { ids in ids.map { _ in 1 } }
        #expect(try tagger.cuts(in: CutWords("We should."), by: .now + .seconds(60)).isEmpty)
    }
}

// ADR 0019 D9
@Suite struct FallbackTests {
    private let heard = ShapedText(heard: "We should, we need to finish the report.")

    @Test func noModelInstalledKeepsTheText() async {
        let tagger = CutTagger(locate: { nil }) { _ in throw FakeFailure() }
        let answer = await tagger.cut(heard, by: .now + .seconds(60))
        #expect(answer == .unchanged(heard, .notInstalled))
    }

    @Test func aModelThatFailsToLoadKeepsTheText() async {
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in throw FakeFailure() }
        let answer = await tagger.cut(heard, by: .now + .seconds(60))
        #expect(answer == .unchanged(heard, .loadFailed))
    }

    @Test func aModelThatFailsOnTheTextKeepsTheText() async {
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger { _ in throw FakeFailure() }
        }
        let answer = await tagger.cut(heard, by: .now + .seconds(60))
        #expect(answer == .unchanged(heard, .failed))
    }

    @Test func scoresOfTheWrongLengthKeepTheText() async {
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger { _ in [1] }
        }
        let answer = await tagger.cut(heard, by: .now + .seconds(60))
        #expect(answer == .unchanged(heard, .failed))
    }

    @Test func aDeadlineAlreadyPastKeepsTheText() async {
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger { ids in ids.map { _ in 0 } }
        }
        let answer = await tagger.cut(heard, by: .now - .seconds(1))
        #expect(answer == .unchanged(heard, .deadline))
    }

    @Test func aDeadlineThatPassesBetweenChunksKeepsTheWholeText() async {
        let seen = SeenLines()
        let clock = FakeNow(.now)
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger(maxTokens: 12, now: { clock.now }) { ids in
                seen.record(ids)
                clock.advance(by: .seconds(1))
                return ids.map { _ in 1 }
            }
        }
        let long = ShapedText(heard: "The first part is here. The second part is here.")
        let answer = await tagger.cut(long, by: clock.now + .milliseconds(500))
        #expect(answer == .unchanged(long, .deadline))
        #expect(seen.all.count == 1)
    }

    @Test func textWithNoWordsIsGivenBackWithoutTheModel() async {
        let tagger = CutTagger(locate: { nil }) { _ in throw FakeFailure() }
        let empty = ShapedText(heard: "  ")
        #expect(await tagger.cut(empty, by: .now + .seconds(60)) == .cut(empty))
    }

    @Test func aRunningModelCutsTheRestart() async {
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger { ids in
                ids.indices.map { [1, 2].contains($0) ? 1 : 0 }
            }
        }
        let answer = await tagger.cut(heard, by: .now + .seconds(60))
        #expect(answer.fallback == nil)
        #expect(answer.text.text == "We need to finish the report.")
    }
}

// ADR 0019 D6
@Suite struct CommandInvariantTests {
    private func tagger(cutting word: Int, of words: [String]) throws -> CutTagger {
        let line = try Fixture.tokenizer().line(words)
        let target = try #require(line.firstTokens[word])
        return CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger { ids in
                ids.indices.map { ids == line.ids && $0 == target ? 1 : 0 }
            }
        }
    }

    @Test func aCutThatWouldTurnANewParagraphIntoWordsKeepsTheText() async throws {
        let heard = ShapedText(heard: "First point new paragraph We, we need to ship it")
        #expect(CutWords(heard.text).segments == [0..<2, 4..<10])
        #expect(heard.cutting(words: [4]).text == "First point new paragraph we need to ship it")
        let cutter = try tagger(cutting: 0, of: ["We,", "we", "need", "to", "ship", "it"])
        let answer = await cutter.cut(heard, by: .now + .seconds(60))
        #expect(answer == .unchanged(heard, .changesCommands))
    }

    @Test func aCutThatWouldMakeANewLineKeepsTheText() async throws {
        let heard = ShapedText(heard: "Draw the new um, line. Then stop.")
        #expect(SpokenCommands.commands(in: heard.text).isEmpty)
        #expect(SpokenCommands.commands(in: heard.cutting(words: [3]).text) == ["newLine"])
        let cutter = try tagger(
            cutting: 3, of: ["Draw", "the", "new", "um,", "line.", "Then", "stop."])
        let answer = await cutter.cut(heard, by: .now + .seconds(60))
        #expect(answer == .unchanged(heard, .changesCommands))
    }

    @Test func aCutAwayFromTheCommandsStillRuns() async throws {
        let heard = ShapedText(heard: "Draw the big um, line. New line. Then stop.")
        let cutter = try tagger(cutting: 3, of: ["Draw", "the", "big", "um,", "line."])
        let answer = await cutter.cut(heard, by: .now + .seconds(60))
        #expect(answer.fallback == nil)
        #expect(answer.text.text == "Draw the big line. New line. Then stop.")
    }
}

// ADR 0019 D7
@Suite struct QuotedPauseTests {
    @Test func aCutLastWordHandsItsFullStopPastAClosingQuote() {
        let heard = ShapedText(heard: "She said \"yes,\" okay. Book Friday. Scratch that.")
        let cut = heard.cutting(words: [3])
        #expect(cut.text == "She said \"yes.\" Book Friday. Scratch that.")
    }

    @Test func aChunkTheModelWouldEmptyKeepsEveryWord() throws {
        let seen = SeenLines()
        let tagger = try Fixture.tagger(maxTokens: 12) { ids in
            seen.record(ids)
            return ids.map { _ in seen.all.count == 1 ? 1 : 0 }
        }
        let text = CutWords("The first part is here. The second part is here.")
        let chunks = try tagger.chunks(of: 0..<10, in: text, by: .now + .seconds(60))
        #expect(chunks.map(\.words) == [0..<5, 5..<10])
        #expect(try tagger.cuts(in: text, by: .now + .seconds(60)).isEmpty)
    }
}

// ADR 0019 D9
@Suite struct LateSplittingTests {
    @Test(
        "splitting stops at the first word past the deadline, before the model runs",
        arguments: [("word", 150), ("word", 1_500), ("word.", 2_500)])
    func splittingStopsAtTheDeadline(word: String, budget: Int) throws {
        let start = ContinuousClock.Instant.now
        let clock = FakeNow(start)
        let seen = SeenLines()
        let tagger = try Fixture.tagger(
            now: {
                clock.advance(by: .milliseconds(1))
                return clock.now
            }
        ) { ids in
            seen.record(ids)
            return ids.map { _ in 0 }
        }
        let text = CutWords(Array(repeating: word, count: 2_000).joined(separator: " "))
        #expect(throws: WordTagger.Stop.deadline) {
            try tagger.cuts(in: text, by: start + .milliseconds(budget))
        }
        #expect(seen.all.isEmpty)
        #expect(clock.now == start + .milliseconds(budget))
    }
}

// ADR 0019 D9
@Suite struct LateScoresTests {
    @Test func scoresThatArriveAfterTheDeadlineAreDropped() throws {
        let clock = FakeNow(.now)
        let tagger = try Fixture.tagger(now: { clock.now }) { ids in
            clock.advance(by: .seconds(1))
            return ids.indices.map { [1, 2].contains($0) ? 1 : 0 }
        }
        let text = CutWords("We should, we need to finish the report.")
        #expect(throws: WordTagger.Stop.deadline) {
            try tagger.cuts(in: text, by: clock.now + .milliseconds(150))
        }
    }

    @Test func aLateResultGivesTheTextBackUnchanged() async {
        let clock = FakeNow(.now)
        let heard = ShapedText(heard: "We should, we need to finish the report.")
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            try Fixture.tagger(now: { clock.now }) { ids in
                clock.advance(by: .seconds(1))
                return ids.indices.map { [1, 2].contains($0) ? 1 : 0 }
            }
        }
        let answer = await tagger.cut(heard, by: clock.now + .milliseconds(150))
        #expect(answer == .unchanged(heard, .deadline))
    }
}
