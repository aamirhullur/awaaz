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
            Case("Meet [on Thursday, no wait,] on Friday.", .takenBack),
            Case("Book it [at 3 p.m. actually make it] 4 p.m.", .takenBack),
            Case("Meet [on Monday, no,] Tuesday.", .takenBack),
            Case("It opened in [2011 know] 2005.", .takenBack),
            Case("We have [50 weight] 60 seats.", .takenBack),
            Case("Ask [Dana, sari,] Omar.", .takenBack),
            Case("He wants [forty percent, or rather] thirty percent.", .takenBack),
            Case("It is sorted by [created at, no wait,] updated at.", .takenBack),
            Case("It is made out of [iron, sorry,] ferrite and glue.", .takenBack),
            Case("Put it [on the shelf, no,] under the shelf.", .takenBack),
            Case("[Order the medium one. Wait.] Order the large one.", .takenBack),
            Case("Meet outside [the museum, no] the library, at seven.", .takenBack),
            Case("[It was Ingrid who called, no] it was Tobiah who called.", .takenBack),
            Case("Move it [to the shed no] to the garage.", .takenBack),
            Case(
                "[The hive on the right has, sorry,] the hive on the right has no queen.",
                .takenBack),
            Case("[The door is open. Scratch that.] We can go home now.", .takenBack),
            Case("I need [um] two chairs.", .sound),
            Case("I need [a] two chairs.", .sound),
            Case("Send [the] a note.", .saidAgain),
            Case("Put it [in] on the shelf.", .saidAgain),
            Case("Is this [the] the report?", .saidAgain),
            Case("[We should,] we need to finish.", .saidAgain),
            Case("[There\u{2019}s a] there are two ways.", .saidAgain),
            Case("[Have you,] has anyone seen it?", .saidAgain),
            Case("[Could you,] would you close the door?", .saidAgain),
            Case("[If we,] when we get there, call me.", .saidAgain),
            Case("[Who is.] Who was at the door?", .saidAgain),
            Case("[What is.] What are the options?", .saidAgain),
            Case("[Can we.] Can you send the file?", .saidAgain),
            Case("[Let's,] let's keep the first one.", .saidAgain),
            Case("Open the [proj] project.", .saidAgain),
            Case("Open [the proj] the project first.", .saidAgain),
            Case("So [the main reason,] the main reason I came is the noise.", .saidAgain),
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
            Case("Invite Dana and [Priya, no, not] Priya, Omar.", nil),
            Case("I will have [tea, no] sugar.", nil),
            Case("The hill is [steep, and I mean] steep.", nil),
            Case("Call [four four seven, no,] on Monday.", nil),
            Case("I was [late, sorry,] traffic was bad.", nil),
            Case("It should [be blue, no,] seriously, blue is best.", nil),
            Case("You know [the thing I mean,] the little one on the side.", nil),
            Case("Add half [an onion, no,] a quarter leek.", nil),
            Case("I am allergic to [walnuts, sorry,] not walnuts, cashews.", nil),
            Case("[I will not,] I repeat, will not be there.", nil),
            Case("Call five five [one two, no,] three four.", nil),
            Case("It is a talk with [the old mayor, no,] the mayor was boring.", nil),
            Case("Say yes [to the soup, no] to the salad.", nil),
            Case("We land on [the Wednesday no] the flight is overnight.", nil),
            Case("It is not the printer, it is [the cable,] the cable behind it.", nil),
            Case("Send it to the [design team,] the whole team.", nil),
            Case("[There are rules, and] there are rules.", nil),
            Case("[I was thinking we could,] maybe Omar should drive.", nil),
            Case("Drive safely tonight, [I mean it.]", nil),
            Case("It is [kind of] late.", nil),
            Case("[We sold the boat.] We sold the trailer.", nil),
            Case("Okay, [what now?] What are the options?", nil),
            Case("[Why not?] Why would we wait?", nil),
            Case("[We won.] We are going out tonight.", nil),
            Case("[Why us?] Why not ask Priya instead?", nil),
            Case("[Who's here?] Who's got the spare key?", nil),
            Case("[Is it] windy? Is it cold enough for a coat?", nil),
            Case("[Should we wait?] Should we go ahead without them?", nil),
            Case("[Do I delete it?] Do I archive it?", nil),
            Case("[What does] this button do? What happens after that?", nil),
            Case("We added [about an] hour to the trip.", nil),
            Case("I missed you all, [and I mean that,] because it was long.", nil),
            Case("Go, [go,] go, the shop closes soon!", nil),
            Case("She read page [after page] after page.", nil),
            Case("Thank you [thank you] thank you.", nil),
            Case("[Thank you,] thank you for the soup.", nil),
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

    @Test func aCutReachesBackToWhereItsReplacementStarts() {
        let words = "Meet on Monday, no, on Tuesday, um, at noon.".split(separator: " ")
            .map(String.init)
        #expect(CutReason.reasoned([2, 3, 6], in: words[...]) == [1, 2, 3, 6])
    }

    @Test(
        "a cut takes the whole of what was taken back",
        arguments: [
            ("In ten [minutes, uh,] twenty minutes.", "In twenty minutes."),
            ("Give him half [a tablet, no,] a quarter tablet.", "Give him a quarter tablet."),
            ("It is on [the ninth, hang] on, the tenth.", "It is on the tenth."),
            ("It is on [the ninth, no] wait, the tenth.", "It is on the tenth."),
        ])
    func aCutTakesTheWholeOfWhatWasTakenBack(marked: String, left: String) throws {
        let example = Case(marked, .takenBack)
        let cut = CutReason.reasoned(Set(try #require(example.run)), in: example.words[...])
        let kept = example.words.indices.filter { !cut.contains($0) }.map { example.words[$0] }
        #expect(kept.joined(separator: " ") == left)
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
