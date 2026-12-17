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

    @Test("numbers in another order still pass")
    func numbersReordered() {
        #expect(broken("Rooms 5 and 7 on floor 2.", "rooms 7 and 5 on floor 2") == nil)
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

    @Test("a cleanup that shares under half its content words with the input is rejected")
    func sharedWords() {
        let input = "tell vimsy the quarn build is late"
        #expect(broken("Inform Vimsy the quarn build is late.", input) == nil)
        #expect(broken("Notify Brisa the oxle deploy slipped.", input) == .sharedWords)
    }

    @Test("a rewrite may change most words")
    func rewriteExempt() {
        let input = "tell vimsy the quarn build is late"
        let output = "Notify Brisa the oxle deploy slipped."
        #expect(broken(output, input, .rewrite(selection: input)) == nil)
    }
}
