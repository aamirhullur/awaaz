import AwaazCore
import Testing

@testable import AwaazWriting

@Suite struct WriteRuleTests {
    private func broken(
        _ output: String, _ input: String, _ mode: TakeMode = .dictate
    )
        -> WriteRule?
    {
        WriteRule.broken(by: output, input: input, mode: mode, limits: .standard)
    }

    @Test("a faithful cleanup passes every rule")
    func faithful() {
        #expect(
            broken(
                "Move the zelk sync to 3, not 4, and don't tell Prandor.",
                "um move the zelk sync to 3 not 4 and uh don't tell prandor") == nil)
    }

    @Test("a blank write for a spoken take breaks the empty rule")
    func empty() {
        #expect(broken("  \n", "file the vosk ticket") == .empty)
        #expect(broken("", "   ") == nil)
    }

    @Test("a write past 1.25 times the input plus 10 characters breaks the length rule")
    func length() {
        let input = String(repeating: "brin ", count: 8)
        #expect(broken(String(repeating: "brin ", count: 12), input) == nil)
        #expect(broken(String(repeating: "brin ", count: 12) + "b", input) == .length)
    }

    @Test(
        "an added, dropped or changed number breaks the numbers rule",
        arguments: [
            ("ship 12 crates of trelk", "Ship 13 crates of trelk."),
            ("ship 12 crates of trelk", "Ship crates of trelk."),
            ("ship crates of trelk", "Ship 2 crates of trelk."),
        ])
    func numbers(input: String, output: String) {
        #expect(broken(output, input) == .numbers)
    }

    @Test("swapped numbers break the number order rule in a cleanup")
    func numbersSwapped() {
        #expect(broken("Send 1200 to account 500.", "send 500 to account 1200") == .numberOrder)
    }

    @Test("a rewrite may put the numbers in another order")
    func rewriteReordersNumbers() {
        let input = "rooms 7 and 5 on floor 2"
        #expect(broken("Rooms 5 and 7 on floor 2.", input, .rewrite(selection: input)) == nil)
    }

    @Test("the markers of a numbered list are not added numbers")
    func numberedList() {
        #expect(
            broken(
                "1. Buy 2 tarns of plove.\n2. Call Wembick.",
                "first buy 2 tarns of plove second call wembick") == nil)
        #expect(
            broken(
                "1. Buy 3 tarns of plove.\n2. Call Wembick.",
                "first buy 2 tarns of plove second call wembick") == .numbers)
    }

    @Test(
        "a dropped or added negation breaks the negations rule",
        arguments: [
            ("the plinth is not ready", "The plinth is ready."),
            ("we can't ship the morv", "We can ship the morv."),
            ("we can ship the morv", "We can never ship the morv."),
            ("go without the gorse", "Go with the gorse."),
        ])
    func negations(input: String, output: String) {
        #expect(broken(output, input) == .negations)
    }

    @Test("a negation moved to another word breaks the negation place rule in a cleanup")
    func negationMoved() {
        let input = "we can go to the brindle fair but not tomorrow"
        #expect(broken("We can't go to the brindle fair, but tomorrow.", input) == .negationPlace)
        #expect(broken("We can go to the brindle fair, but not tomorrow.", input) == nil)
    }

    @Test("a rewrite may move a negation to another word")
    func rewriteMovesNegation() {
        let input = "we can go to the brindle fair but not tomorrow"
        let output = "We can't go to the brindle fair, but tomorrow."
        #expect(broken(output, input, .rewrite(selection: input)) == nil)
    }

    @Test("a curly apostrophe counts as a negation like a straight one")
    func curlyNegation() {
        #expect(ProtectedTokens.negationCount(in: "we don\u{2019}t and won't") == 2)
    }

    @Test(
        "a chat opener the input did not have breaks the opener rule",
        arguments: [
            "Sure, send the drell notes.", "Here is the drell notes.",
            "Okay. Send the drell notes.",
        ])
    func chatOpener(output: String) {
        #expect(broken(output, "send the drell notes") == .chatOpener)
    }

    @Test("an opener the person said is kept")
    func spokenOpener() {
        #expect(broken("Sure, send the drell notes.", "sure send the drell notes") == nil)
    }

    @Test(
        "an opener the person said after a filler is kept",
        arguments: [
            ("Yeah, that works.", "uh yeah that works"),
            ("Sure, send the drell notes.", "um so sure send the drell notes"),
            ("Okay, sure, send the drell notes.", "okay sure send the drell notes"),
        ])
    func openerAfterFiller(output: String, input: String) {
        #expect(broken(output, input) == nil)
    }

    @Test("a cleanup that shares under half its content words with the input is rejected")
    func sharedWords() {
        let input = "tell vimsy the quarn build is late"
        #expect(broken("Inform Vimsy the quarn build is late.", input) == nil)
        #expect(broken("Notify Brisa the oxle deploy slipped.", input) == .sharedWords)
    }

    @Test("a cleanup made only of common words is rejected")
    func onlyCommonWords() {
        #expect(broken("I will do that for you.", "pick up the dry cleaning") == .sharedWords)
    }

    @Test("a cleanup that keeps under half the input's content words is rejected")
    func keptWords() {
        let input =
            "um so i need to buy milk eggs and bread and also call the dentist about tuesday"
        #expect(broken("Buy milk.", input) == .keptWords)
        #expect(
            broken(
                "I need to buy milk, eggs and bread, and also call the dentist about Tuesday.",
                input) == nil)
    }

    @Test("a rewrite may change most words")
    func rewriteExempt() {
        let input = "tell vimsy the quarn build is late"
        let output = "Notify Brisa the oxle deploy slipped."
        #expect(broken(output, input, .rewrite(selection: input)) == nil)
    }
}
