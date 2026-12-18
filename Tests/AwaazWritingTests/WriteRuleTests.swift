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

    private func rewritten(_ output: String, _ input: String) -> WriteRule? {
        broken(output, input, .rewrite(selection: input))
    }

    @Test("a blank write for a spoken take breaks the empty rule")
    func empty() {
        #expect(broken("  \n", "file the vosk ticket") == .empty)
        #expect(broken("", "   ") == nil)
    }

    @Test("a write past 1.25 times the input plus 10 characters breaks the length rule")
    func length() {
        let input = String(repeating: "brin ", count: 8)
        #expect(rewritten(String(repeating: "brin ", count: 12), input) == nil)
        #expect(rewritten(String(repeating: "brin ", count: 12) + "b", input) == .length)
        #expect(broken(String(repeating: "brin ", count: 12) + "b", input) == .length)
    }

    @Test(
        "in a rewrite, an added, dropped or changed number breaks the numbers rule",
        arguments: [
            ("ship 12 crates of trelk", "Ship 13 crates of trelk."),
            ("ship 12 crates of trelk", "Ship crates of trelk."),
            ("ship crates of trelk", "Ship 2 crates of trelk."),
        ])
    func numbers(input: String, output: String) {
        #expect(rewritten(output, input) == .numbers)
    }

    @Test("a rewrite may put the numbers in another order")
    func rewriteReordersNumbers() {
        #expect(rewritten("Rooms 5 and 7 on floor 2.", "rooms 7 and 5 on floor 2") == nil)
    }

    @Test(
        "in a rewrite, a dropped or added negation breaks the negations rule",
        arguments: [
            ("the plinth is not ready", "The plinth is ready."),
            ("we can't ship the morv", "We can ship the morv."),
            ("we can ship the morv", "We can never ship the morv."),
            ("go without the gorse", "Go with the gorse."),
        ])
    func negations(input: String, output: String) {
        #expect(rewritten(output, input) == .negations)
    }

    @Test("a rewrite may move a negation to another word")
    func rewriteMovesNegation() {
        let input = "we can go to the brindle fair but not tomorrow"
        #expect(rewritten("We can't go to the brindle fair, but tomorrow.", input) == nil)
    }

    @Test("a curly apostrophe counts as a negation like a straight one")
    func curlyNegation() {
        #expect(Spoken("we don\u{2019}t and won't").negations == 2)
    }

    @Test(
        "in a rewrite, a chat opener the input did not have breaks the opener rule",
        arguments: [
            "Sure, send the drell notes.", "Here is the drell notes.",
            "Okay. Send the drell notes.",
        ])
    func chatOpener(output: String) {
        #expect(rewritten(output, "send the drell notes") == .chatOpener)
    }

    @Test(
        "in a rewrite, an opener the input had, after any lead-in, is kept",
        arguments: [
            ("Sure, send the drell notes.", "sure send the drell notes"),
            ("Yeah, that works.", "uh yeah that works"),
            ("Sure, send the drell notes.", "um so sure send the drell notes"),
            ("Yeah, that works.", "all right yeah that works"),
        ])
    func spokenOpener(output: String, input: String) {
        #expect(rewritten(output, input) == nil)
    }

    @Test("a rewrite may change most words")
    func rewriteExempt() {
        #expect(
            rewritten(
                "Notify Brisa the oxle deploy slipped.", "tell vimsy the quarn build is late")
                == nil)
    }

    @Test(
        "a faithful cleanup passes every rule",
        arguments: [
            (
                "um so basically we need to ship it", "So basically we need to ship it.",
                "a sound filler goes; so and basically were not dropped, so they stay"
            ),
            ("we we should go", "We should go.", "a repeated word goes"),
            ("i think i think we're done", "I think we're done.", "a repeated phrase goes"),
            ("th- the plan works", "The plan works.", "a cut-off fragment ending in - goes"),
            ("green, no, yellow", "Yellow.", "a word corrected with no goes with its cue"),
            ("green, no, um, yellow", "Yellow.", "a filler between the cue and the repair goes"),
            ("meet at 3, no, 4", "Meet at 4.", "a number corrected by a number goes with its cue"),
            (
                "meet at 3, no, meet at 4", "Meet at 4.",
                "a corrected run said again with one word changed goes"
            ),
            (
                "we need two chairs, sorry, three chairs", "We need three chairs.",
                "the changed word may be the run's first"
            ),
            (
                "send it to the main office, sorry, to the office", "Send it to the office.",
                "a repair may leave one word out"
            ),
            ("meet at 3, no, at about 4", "Meet at about 4.", "a repair may add one word"),
            (
                "meet at noon, sorry, at one", "Meet at one.",
                "a time word corrected by a number goes"
            ),
            (
                "tell sam it's ready, sorry, it's not ready", "Tell Sam it's not ready.",
                "a corrected run goes with sorry, and the repair keeps its not"
            ),
            (
                "we ship monday, i mean we don't ship monday", "We don't ship Monday.",
                "a whole corrected clause goes with i mean"
            ),
            (
                "ping dana, sorry, i mean sam", "Ping Sam.",
                "two cues in a row go with the corrected name"
            ),
            ("okay, well, send it", "Send it.", "openers set off at the very start go"),
            ("so we ship it", "We ship it.", "so at the very start goes with no comma"),
            (
                "we just need to, you know, ship it", "We just need to ship it.",
                "you know set off by commas goes"
            ),
            ("You know, it works", "It works.", "you know at the start of the take goes"),
            (
                "number one milk number two eggs number three bread", "1. Milk\n2. Eggs\n3. Bread",
                "number one, number two become the list's markers"
            ),
            (
                "first call the vendor second send the deck",
                "1. Call the vendor\n2. Send the deck", "first, second become the list's markers"
            ),
            (
                "firstly call the vendor secondly send the deck",
                "1. Call the vendor\n2. Send the deck",
                "firstly, secondly become the list's markers"
            ),
            (
                "we need a follow up call", "We need a follow-up call.",
                "two said words joined by a hyphen are both kept"
            ),
            (
                "1, order 4 crates. 2, call drennick", "1. Order 4 crates.\n2. Call Drennick.",
                "digit cues become the list's markers and a number inside an item stays"
            ),
            ("buy milk", "- Buy milk", "a bullet is layout, not a word"),
            ("uh yeah that works", "Yeah, that works.", "yeah the person said is kept"),
            (
                "um move the zelk sync to 3 not 4 and uh don't tell prandor",
                "Move the zelk sync to 3, not 4, and don't tell Prandor.",
                "numbers and negations kept in place pass"
            ),
            (
                "we should leave at, uh, um, noon", "We should leave at noon.",
                "several fillers in a row go"
            ),
        ])
    func faithful(input: String, output: String, proves: String) {
        #expect(broken(output, input) == nil, "\(proves)")
    }

    @Test(
        "a cleanup that changes what was said breaks the said words rule",
        arguments: [
            ("it's okay not to reply", "It's not okay to reply.", "a moved not"),
            ("i'm sorry not to come", "I'm not sorry to come.", "a not moved past sorry"),
            (
                "buy 2 milk 3 eggs", "2. Buy milk.\n3. Eggs.",
                "spoken numbers turned into list markers not numbered from 1"
            ),
            ("order 3 crates", "3. Order crates.", "a quantity turned into a list marker"),
            ("give them one or two", "Give them five.", "an invented number"),
            ("i need one two maybe three days", "I need ten days.", "numbers merged into one"),
            (
                "ping dana, sorry, i mean sam", "Ping Dana.",
                "the repair dropped and the corrected word kept"
            ),
            (
                "send the money no wait don't send it", "Send the money.",
                "a cue with no repair kept after it"
            ),
            ("i said no", "I said.", "a no with nothing after it is not a cue"),
            (
                "do not pay alice and pay bob", "Do pay Alice and do not pay Bob.",
                "a not moved to the other payee"
            ),
            ("send 500 to account 1200", "Send 1200 to account 500.", "swapped numbers"),
            ("pick up the dry cleaning", "I will do that for you.", "a chat reply"),
            ("send the drell notes", "Sure, send the drell notes.", "an added chat opener"),
            ("i like pizza", "I pizza.", "like is a word, not a filler"),
            ("honestly i don't care", "I don't care.", "honestly is a word, not a filler"),
            ("we do not ship friday", "We ship Friday.", "a dropped not"),
            ("do you know the way", "Do the way.", "you know not set off by commas"),
            ("send it. no. keep it", "Send it. Keep it.", "a no in a sentence of its own"),
            ("um no i want it", "I want it.", "a no that corrects only a filler"),
            (
                "we ship today well maybe", "We ship today maybe.",
                "an opener that does not open the take"
            ),
            (
                "pack the tent the stove the rope the map the lamp the axe, no, the rug",
                "Pack the rug.", "a correction reaching back more than 10 words"
            ),
            (
                "do not notify the team", "Do notify the team.",
                "a word that starts the next one is kept unless it was cut off with -"
            ),
            (
                "th the plan works", "The plan works.",
                "a restart with no - looks like not before notify, so it is kept"
            ),
            ("i did not actually sign it", "I did sign it.", "a cue with no comma before it"),
            ("there is no budget for travel", "Budget for travel.", "a no inside a sentence"),
            ("we can wait until friday", "Until Friday.", "a wait inside a sentence"),
            ("i did not, actually, sign it", "I did sign it.", "a corrected run that holds a not"),
            ("i checked, no one came", "One came.", "a no with no punctuation after it"),
            (
                "i need one apple and two pears", "I need\n1. Apple and\n2. Pears.",
                "amounts turned into list markers"
            ),
            ("i said no. no one came", "I said, no one came.", "a repeat across a sentence end"),
            ("i said no, no one came", "I said no one came.", "a repeat across a comma"),
            ("well water is unsafe", "Water is unsafe.", "an opener with no comma after it"),
            (
                "i'll be late, sorry, traffic is bad", "Traffic is bad.",
                "a clause after an apology is not a repair"
            ),
            (
                "i'll be late, sorry, i'll call you", "I'll call you.",
                "a next clause that starts with the same word is not a repair"
            ),
            (
                "the build is green, actually, the deploy failed", "The deploy failed.",
                "a repair changes at most one word of the run"
            ),
            (
                "wait for dana, sorry, for sam", "For Sam.",
                "a cue word that starts the run is a word"
            ),
            (
                "go home, sorry, home is far", "Home is far.",
                "a shorter repair keeps the run's first word"
            ),
            ("yes, sorry, i was on mute", "I was on mute.", "an answer is not a corrected word"),
            (
                "maybe, actually, we should wait", "We should wait.",
                "a hedge is not a corrected word"
            ),
            ("it's not not working", "It's not working.", "a repeated not is not a stutter"),
            ("it costs half, sorry, it costs more", "It costs more.", "half is a number"),
            (
                "meeting moved to 3, sorry, the room was booked", "The room was booked.",
                "a clause with a number is not a corrected run"
            ),
            (
                "the total is 40, actually, i checked twice", "The total is, I checked twice.",
                "a number is corrected only by a number"
            ),
            ("the code is 7 7 3 1", "The code is 7 3 1.", "a repeated digit may be part of a code"),
            ("the results were so-so", "The results were so.", "a hyphenated word is not a repeat"),
            (
                "well-known people came", "Known people came.",
                "half a hyphenated word is not an opener"
            ),
        ])
    func unfaithful(input: String, output: String, proves: String) {
        #expect(broken(output, input) == .saidWords, "\(proves)")
    }
}
