import AwaazCore
import AwaazWriting
import Foundation
import Testing

@testable import AwaazCuts

// ADR 0019 D16
@Suite struct CutReasonTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let marked: String
        let reason: CutReason?

        init(_ marked: String, _ reason: CutReason?) {
            self.marked = marked
            self.reason = reason
        }

        var testDescription: String { marked }

        var words: [String] {
            marked.replacing("[", with: "").replacing("]", with: "").split(separator: " ")
                .map(String.init)
        }

        var run: Range<Int>? {
            let words = marked.split(separator: " ")
            guard let first = words.firstIndex(where: { $0.hasPrefix("[") }),
                let last = words.firstIndex(where: { $0.hasSuffix("]") })
            else { return nil }
            return first..<(last + 1)
        }
    }

    @Test(
        "a cut with a reason runs",
        arguments: [
            Case("Meet [on Thursday, no wait,] on Friday.", .cue),
            Case("Book it [at 3 p.m. actually make it] 4 p.m.", .cue),
            Case("It opened in [2011 know] 2005.", .cue),
            Case("We have [50 weight] 60 seats.", .cue),
            Case("Ask [Dana, sari,] Omar.", .cue),
            Case("I need [um] two chairs.", .sound),
            Case("I need [a] two chairs.", .sound),
            Case("Send [the] a note.", .swapped),
            Case("Put it [in] on the shelf.", .swapped),
            Case("[We should,] we need to finish.", .saidAgain),
            Case("[There\u{2019}s a] there are two ways.", .saidAgain),
            Case("[Have you,] has anyone seen it?", .saidAgain),
            Case("Send it to the [design team,] the whole team.", .saidAgain),
            Case("I love it [I love it] so much.", .saidAgain),
            Case("[Could you,] would you close the door?", .openedAgain),
            Case("[If we,] when we get there, call me.", .openedAgain),
            Case("Open the [proj] project.", .cutShort),
            Case("[We want to go.] We want to go to the lake.", .saidAgain),
            Case("[I was thinking we could,] maybe Omar should drive.", .leftHanging),
            Case("[What is.] What are the options?", .saidAgain),
            Case("[Can we.] Can you send the file?", .saidAgain),
            Case("[What now?] What now for the garden?", .saidAgain),
            Case("Ask [Mr. Mr.] Mr. Abernathy.", .saidAgain),
            Case("[The bike.] The bikes are both there.", .saidAgain),
            // ADR 0019 D17
            Case("[Order the medium one. Wait.] Order the large one.", .cue),
            Case("[Should we wait, no.] Should we go ahead?", .cue),
            Case("There must [be a] I should ask for a cheaper one.", .leftHanging),
            Case("He wants [forty percent, or rather] thirty percent.", .cue),
            Case("Is this [the] the report?", .swapped),
            Case("[We went,] we went home, and then we slept.", .saidAgain),
            Case("[Let's,] let's keep the first one.", .saidAgain),
        ])
    func aCutWithAReasonRuns(example: Case) throws {
        let run = try #require(example.run)
        #expect(CutReason.find(for: run, in: example.words[...]) == example.reason)
        #expect(CutReason.reasoned(Set(run), in: example.words[...]) == Set(run))
    }

    @Test(
        "a cut with no reason keeps the words",
        arguments: [
            Case("We are open on Friday, [Saturday,] Sunday.", nil),
            Case("Ask [Dana,] Omar and Priya.", nil),
            Case("It runs in [June,] July, August.", nil),
            Case("We need [three,] four chairs.", nil),
            Case("It was [like] a party.", nil),
            Case("They did it, [you know,] in a day.", nil),
            Case("Send the report [today.]", nil),
            Case("Send it when you can, [no] rush.", nil),
            Case("Is it for managers [or] everyone?", nil),
            Case("Drive safely tonight, [I mean it.]", nil),
            Case("It is [kind of] late.", nil),
            Case("[We sold the boat.] We sold the trailer.", nil),
            Case("Okay, [what now?] What are the options?", nil),
            Case("[Why not?] Why would we wait?", nil),
            Case("[We won.] We are going out tonight.", nil),
            Case("[Why us?] Why not ask Priya instead?", nil),
            Case("[Who's here?] Who's got the spare key?", nil),
            Case("[Is it] windy? Is it cold enough for a coat?", nil),
            // ADR 0019 D17
            Case("[Should we wait?] Should we go ahead without them?", nil),
            Case("[Do I delete it?] Do I archive it?", nil),
            Case("[What does] this button do? What happens after that?", nil),
            Case("We added [about an] hour to the trip.", nil),
            Case("I missed you all, [and I mean that,] because it was long.", nil),
            Case("Go, [go,] go, the shop closes soon!", nil),
            Case("She read page [after page] after page.", nil),
            Case("Thank you [thank you] thank you.", nil),
            Case("[We're in.] We're staying until Sunday.", nil),
            Case("[Now] what? Now do we order lunch?", nil),
            Case("We need twelve chairs. [Actually make it] fifteen.", nil),
            Case("Meet by the gate, [no, make it] at seven.", nil),
            Case("He wants forty percent [up front, or rather] thirty percent.", nil),
            Case("It stops at [Selby,] Selby North and Goole.", nil),
            Case("He said, \"at [noon, no wait,] at one,\" and hung up.", nil),
            Case("[Never,] never leave it outside.", nil),
            Case("What he [is] is a patient teacher.", nil),
            Case("[I want the truth,] I want all of it, and I want it now.", nil),
        ])
    func aCutWithNoReasonKeepsTheWords(example: Case) throws {
        let run = try #require(example.run)
        #expect(CutReason.find(for: run, in: example.words[...]) == nil)
        #expect(CutReason.reasoned(Set(run), in: example.words[...]).isEmpty)
    }

    @Test func eachRunNeedsItsOwnReason() {
        let words = "Meet Friday, Saturday, or on Monday, no, on Tuesday.".split(separator: " ")
            .map(String.init)
        #expect(CutReason.runs(of: [1, 4, 5, 6]) == [1..<2, 4..<7])
        #expect(CutReason.reasoned([1, 4, 5, 6], in: words[...]) == [4, 5, 6])
    }

    @Test func aListTheModelWouldCutIsPastedWhole() async {
        let heard = ShapedText(heard: "We are open on Friday, Saturday, Sunday.")
        let tagger = CutTagger(locate: { URL(filePath: "/") }) { _ in
            let tokenizer = try Fixture.tokenizer()
            let first = tokenizer.line(CutWords(heard.text).words).firstTokens[5]
            return try Fixture.tagger { ids in ids.indices.map { $0 == first ? 1 : 0 } }
        }
        #expect(await tagger.cut(heard, by: .now + .seconds(60)) == .cut(heard))
    }
}
