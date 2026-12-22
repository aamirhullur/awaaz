import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D149
@Suite struct SpokenListsTests {
    static let lists: [(String, String)] = [
        (
            "Three things. One, call the bank. Two, book the flights. Three, water the plants.",
            "Three things:\n1. Call the bank.\n2. Book the flights.\n3. Water the plants."
        ),
        (
            "Three things: one, call the bank, two, book the flights, three, water the plants.",
            "Three things:\n1. Call the bank\n2. Book the flights\n3. Water the plants"
        ),
        (
            "one do this two do that",
            "1. do this\n2. do that"
        ),
        (
            "One do this, two do that.",
            "1. Do this\n2. Do that"
        ),
        (
            "One call the bank two book the flights three water the plants",
            "1. Call the bank\n2. Book the flights\n3. Water the plants"
        ),
        (
            "I have three things to do today one call the bank two book the flights and three water the plants",
            "I have three things to do today:\n1. Call the bank\n2. Book the flights\n3. Water the plants"
        ),
        (
            "One, call the bank. Two, book the flights. Three, water the plants. That's it, thanks.",
            "1. Call the bank.\n2. Book the flights.\n3. Water the plants.\nThat's it, thanks."
        ),
        (
            "One, call the bank, two, book the flights, and three, water the plants, that's it.",
            "1. Call the bank\n2. Book the flights\n3. Water the plants\nThat's it."
        ),
        (
            "Here is the plan. One, we ship on Monday. Two, we write the notes. Anyway, call me later.",
            "Here is the plan:\n1. We ship on Monday.\n2. We write the notes.\nAnyway, call me later."
        ),
        (
            "First, call the bank. Second, book the flights. Third, water the plants.",
            "1. Call the bank.\n2. Book the flights.\n3. Water the plants."
        ),
        (
            "First call the bank, second book the flights, third water the plants.",
            "1. Call the bank\n2. Book the flights\n3. Water the plants"
        ),
        (
            "Notes from the meeting. First we need more time. Second we need more people.",
            "Notes from the meeting:\n1. We need more time.\n2. We need more people."
        ),
        (
            "Feedback on the dinner. Firstly, the room was cold. Secondly, the food was late. Thirdly, nobody said sorry.",
            "Feedback on the dinner:\n1. The room was cold.\n2. The food was late.\n3. Nobody said sorry."
        ),
        (
            "First, call the bank. Second, book the flights. Finally, water the plants.",
            "1. Call the bank.\n2. Book the flights.\n3. Water the plants."
        ),
        (
            "Number one, the food was cold. Number two, the room was loud.",
            "1. The food was cold.\n2. The room was loud."
        ),
        (
            "We have two options, number one, stay here, number two, move to the coast.",
            "We have two options:\n1. Stay here\n2. Move to the coast"
        ),
        (
            "Step one, open the box. Step two, read the card. Step three, call me.",
            "1. Open the box.\n2. Read the card.\n3. Call me."
        ),
        (
            "1, call the bank. 2, book the flights.",
            "1. Call the bank.\n2. Book the flights."
        ),
        (
            "Hi Tamsin, one, send me the draft. Two, tell Osric about the room. Thanks for your help.",
            "Hi Tamsin,\n1. Send me the draft.\n2. Tell Osric about the room.\nThanks for your help."
        ),
        (
            "What do we need? One, a bigger room. Two, more chairs.",
            "What do we need?\n1. A bigger room.\n2. More chairs."
        ),
        (
            "Suggestions for the trip: one, leave early. Two, take the coast road.",
            "Suggestions for the trip:\n1. Leave early.\n2. Take the coast road."
        ),
        (
            "One, ask about the lease. It ends in May. Two, pay the deposit.",
            "1. Ask about the lease. It ends in May.\n2. Pay the deposit."
        ),
        (
            "Two reasons to go. One, it costs less. Two, it is faster. We tried it in June.",
            "Two reasons to go:\n1. It costs less.\n2. It is faster.\nWe tried it in June."
        ),
        (
            "Questions for the caretaker. One, is the room free? Two, who has the key?",
            "Questions for the caretaker:\n1. Is the room free?\n2. Who has the key?"
        ),
        (
            "So one, fix the login. Two, tell the team.",
            "1. Fix the login.\n2. Tell the team."
        ),
        (
            "Two things.\nOne, call the bank.\nTwo, book the flights.\n\nSee you on Monday.",
            "Two things:\n1. Call the bank.\n2. Book the flights.\n\nSee you on Monday."
        ),
        (
            "Bullet points: milk, eggs, bread.",
            "- Milk\n- Eggs\n- Bread"
        ),
        (
            "Bullet points, milk, eggs, and bread.",
            "- Milk\n- Eggs\n- Bread"
        ),
        (
            "Bullet points. Call the bank. Book the flights. Water the plants. That's all.",
            "- Call the bank.\n- Book the flights.\n- Water the plants.\nThat's all."
        ),
        (
            "In bullet points, milk, eggs and bread.",
            "- Milk\n- Eggs\n- Bread"
        ),
        (
            "I want to do a couple of things in bulleted points. Call the bank, book the flights, and water the plants.",
            "I want to do a couple of things:\n- Call the bank\n- Book the flights\n- Water the plants"
        ),
        (
            "For the trip we need a few things. Bullet points: tent, stove, rope. See you at noon.",
            "For the trip we need a few things:\n- Tent\n- Stove\n- Rope\nSee you at noon."
        ),
        (
            "New bullet, call the bank. New bullet, book the flights.",
            "- Call the bank.\n- Book the flights."
        ),
        (
            "Groceries new bullet milk new bullet eggs new bullet bread",
            "Groceries:\n- Milk\n- Eggs\n- Bread"
        ),
        (
            "New bullet, call the bank.",
            "- Call the bank."
        ),
        (
            "Bullet point, the launch went well. Bullet point, we sold out.",
            "- The launch went well.\n- We sold out."
        ),
        (
            "Bullet points. One, milk. Two, eggs.",
            "- Milk.\n- Eggs."
        ),
    ]

    static let ordinary = [
        "One of them called two times.",
        "I have one or two ideas.",
        "First of all, thanks.",
        "First of all, thanks for coming. Second place was a surprise.",
        "The first one is better, the second one is cheaper.",
        "From one to three.",
        "Call me at 555 201 3344, extension 2.",
        "Version 1.2 is out, and 2.0 is next.",
        "One, two, three, go!",
        "One, two, or three people will come.",
        "I need one, two, or three more days.",
        "One day we left. Two days later we were back.",
        "One call was enough, two calls were too many.",
        "Two of the three rooms are free, and one is ours.",
        "Meet me at one. Two of us will drive.",
        "He came first, second was Osric, third was Tamsin.",
        "First, second, and third graders eat at noon.",
        "First place goes to Tamsin. Second place goes to Osric.",
        "First call the bank, then book the flights.",
        "Give me a second, first I need my keys.",
        "You are number one, number two is far behind.",
        "Number one is milk. Number two is eggs.",
        "The score was three to one, two goals came late.",
        "At one, call the bank. At two, book the flights.",
        "Room one, two, and three are free.",
        "Chapter one, the storm. Chapter two, the calm.",
        "One milk two eggs three bread",
        "One, please. Two, if you have them.",
        "Two, call the bank. One, book the flights.",
        "One, call the bank. Three, water the plants.",
        "Twenty one, two hundred, whatever it takes.",
        "And one, and two, and three, and breathe.",
        "One water bottle. Two water bottles.",
        "My number is five five five, one, four four, two, three.",
        "Bullet points are overused.",
        "Bullet points, in my opinion, are overused.",
        "Bullet points, headings, and short sentences help readers.",
        "Give me the answer in bullet points. Keep it short, simple, and clear.",
        "In bullet points, summarize the meeting, the decisions, and the next steps.",
        "Please send the summary in bullet points. Thanks.",
        "I put the main points in bullet points. The doc is shared. Have a look.",
        "A new bullet train opened, and the new bullet trains are fast.",
        "Add a new bullet, then save the page.",
        "Every bullet point matters, so keep each bullet point short.",
        "He dodged one bullet, two bullets, and a third.",
        "I agree. One, I like is red.",
        "My list for Friday: 1. Milk 2. Eggs 3. Bread",
    ]

    // ADR 0008 D149
    static let heldBackLists: [(String, String)] = [
        (
            "A couple of things for the call. One, ask Maren about the budget. Two, agree on a date.",
            "A couple of things for the call:\n1. Ask Maren about the budget.\n2. Agree on a date."
        ),
        (
            "Okay, so one, print the labels, two, pack the boxes, and three, drop them at the office.",
            "1. Print the labels\n2. Pack the boxes\n3. Drop them at the office"
        ),
        (
            "Today I need to do three things. First, finish the slides. Second, send them to Orla. Third, book a room for Friday.",
            "Today I need to do three things:\n1. Finish the slides.\n2. Send them to Orla.\n3. Book a room for Friday."
        ),
        (
            "Number one buy paint number two buy brushes number three clean the wall",
            "1. Buy paint\n2. Buy brushes\n3. Clean the wall"
        ),
        (
            "Two questions. One, when does it open? Two, can we bring the dog?",
            "Two questions:\n1. When does it open?\n2. Can we bring the dog?"
        ),
        (
            "I have a few errands: one, post the parcel; two, pick up the keys; three, return the drill.",
            "I have a few errands:\n1. Post the parcel\n2. Pick up the keys\n3. Return the drill"
        ),
        (
            "Bulleted list: tent, stove, two lamps, and rope.",
            "- Tent\n- Stove\n- Two lamps\n- Rope"
        ),
        (
            "Shopping list. New bullet, oat milk. New bullet, a dozen eggs. New bullet, rye bread. Anyway, see you at six.",
            "Shopping list:\n- Oat milk.\n- A dozen eggs.\n- Rye bread.\nAnyway, see you at six."
        ),
        (
            "In bullet points. We hit the target. We hired two people. We moved the office.",
            "- We hit the target.\n- We hired two people.\n- We moved the office."
        ),
        (
            "We need to cover three topics in bullet points: pricing, hiring, and travel.",
            "We need to cover three topics:\n- Pricing\n- Hiring\n- Travel"
        ),
        (
            "One, call Priyan. Two, tell him that's it for the year.",
            "1. Call Priyan.\n2. Tell him that's it for the year."
        ),
        (
            "One, email the venue. Two, order the cake. Let me know if that works.",
            "1. Email the venue.\n2. Order the cake.\nLet me know if that works."
        ),
        (
            "First of the month. One, pay the rent. Two, check the meter.",
            "First of the month:\n1. Pay the rent.\n2. Check the meter."
        ),
    ]

    // ADR 0008 D149
    static let heldBackOrdinary = [
        "I counted one, maybe two, mistakes in the draft.",
        "One more thing, two people asked about parking.",
        "Two for one, one for two, it all costs the same.",
        "There is one bus at nine and two at ten.",
        "The one on the left is mine, the two on the right are yours.",
        "She has one brother and two sisters.",
        "One is broken and two are missing.",
        "It took one, two, three tries to get in.",
        "One of us should go, two of us should stay.",
        "Take one, leave two.",
        "Buy one, get one free.",
        "First impressions matter. Second chances are rare.",
        "On the first day it rained, on the second it snowed, on the third we left.",
        "At first, I hated it. A second later, I loved it.",
        "First things first, we need a plan.",
        "Second, I would like to add that the room is too small.",
        "One second, let me check. Two minutes, tops.",
        "First thing tomorrow, call the bank.",
        "The first, the second, and the third all failed.",
        "We finished first, second, and fourth.",
        "Phase one is done. Phase two starts on Monday.",
        "Step one is easy. Step two is not.",
        "Press one for sales, press two for support.",
        "Dial 1, then 2, then wait.",
        "Room 1, call the desk. Room 2, wait.",
        "The code is 1, 2, 3, 4.",
        "Open version 2.1, then 2.2, then 3.",
        "Send it at 1. 2 people are waiting.",
        "One, two, buckle my shoe. Three, four, shut the door.",
        "Half past one, call me. Quarter to two, leave.",
        "One hundred dollars. Two hundred dollars.",
        "One time I went alone, two times I went with Osric.",
        "One book is on the desk, two books are on the shelf.",
        "The first call was short, the second call was long, and the third call never came.",
        "First call this morning was from Osric, second call this afternoon was from Tamsin.",
        "First draft was rough, second draft was better.",
        "There's London, one; Lisbon, two; and Oslo, three.",
        "I like bullet points, tables and charts.",
        "Can you turn this into bullet points? I need it by Friday. Add a title.",
        "Write three ideas in bullet points. Keep it short. Use plain words.",
        "I need three ideas in bullet points. Keep it short. Use plain words.",
        "In bullet points, tell me what happened and why.",
        "Use bullet points, headings, and short paragraphs.",
        "The bullet points are too long, too vague, and too many.",
        "Bullets, guns, and knives were found.",
        "He made two points, and one was wrong.",
        "My first point is cost, my second point is time.",
        "We bought new bullet journals.",
        "The next bullet says we are late.",
        "First, I am sorry.",
        "And two, please, if there is time.",
        "That makes one, and that makes two.",
        "One day at a time, two steps forward.",
        "I will be there in one, two at most.",
        "He won one, lost two, and drew three.",
        "Only one, or two, or three of them came.",
        "The two of us, one car, no map.",
        "Plan one, we drive. Plan two, we fly.",
        "On one hand it is cheap, on the other hand it is slow.",
        "One plus one, two plus two.",
        "firstly the price is high secondly the wait is long",
    ]

    private func laidOut(_ said: String) -> ShapedText? {
        SpokenLists.laidOut(ShapedText(heard: said), mode: .dictate, locale: Locales.english)
    }

    @Test("a list said out loud goes on lines of its own", arguments: lists + heldBackLists)
    func laysOut(said: String, expected: String) throws {
        let list = try #require(laidOut(said))
        #expect(list.text == expected)
        #expect(list.heard == said)
        expectWellFormed(list)
    }

    @Test("numbers and bullets in ordinary speech stay", arguments: ordinary + heldBackOrdinary)
    func leavesAlone(said: String) {
        #expect(laidOut(said)?.text == nil)
    }

    // ADR 0008 D147
    @Test("only a take dictated in English has a list")
    func onlyEnglishDictation() {
        let said = ShapedText(heard: "One, call the bank. Two, book the flights.")
        let german = Locale(identifier: "de_DE")
        #expect(SpokenLists.laidOut(said, mode: .raw, locale: Locales.english) == nil)
        let rewrite = TakeMode.rewrite(selection: "words")
        #expect(SpokenLists.laidOut(said, mode: rewrite, locale: Locales.english) == nil)
        #expect(SpokenLists.laidOut(said, mode: .dictate, locale: german) == nil)
        #expect(SpokenLists.laidOut(said, mode: .dictate, locale: Locales.english) != nil)
    }

    // ADR 0008 D150
    @Test("text a snippet wrote is neither a mark nor split at its commas")
    func snippetsStayWhole() throws {
        let shaper = Shaper(
            replacements: [],
            snippets: [
                Snippet(trigger: "my steps", text: "One, rest. Two, eat."),
                Snippet(trigger: "my address", text: "12 Fern Road, Oakby"),
            ])
        func said(_ words: String) -> ShapedText? {
            let shaped = shaper.shapedWithProvenance(
                words, mode: .dictate, locale: Locales.english, dictionary: nil)
            return SpokenLists.laidOut(shaped, mode: .dictate, locale: Locales.english)
        }
        #expect(said("my steps") == nil)
        let list = try #require(said("Bullet points: milk, my address, bread."))
        #expect(list.text == "- Milk\n- 12 Fern Road, Oakby\n- Bread")
        expectWellFormed(list)
    }

    // ADR 0008 D152
    @Test("each mark points at the words that asked for it")
    func marksKeepTheirWords() throws {
        let list = try #require(
            laidOut("Two things. One, call the bank. Two, book the flights."))
        let marks = list.spans.filter { $0.origin == .command }
        #expect(marks.map { list.text(in: $0.range) } == [":", "\n", "1. ", "\n2. "])
        #expect(marks.map { list.heardText(in: $0.heardRange) } == [".", " ", "One, ", " Two, "])
        let capitals = list.spans.filter { $0.origin == .cleanup }
        #expect(capitals.map { list.text(in: $0.range) } == ["Call", "Book"])
        #expect(capitals.map { list.heardText(in: $0.heardRange) } == ["call", "book"])
    }

    // ADR 0008 D152
    @Test("a comma between items is kept as a removed part")
    func commasAreRemoved() throws {
        let list = try #require(laidOut("One, call the bank, two, book the flights"))
        #expect(list.text == "1. Call the bank\n2. Book the flights")
        #expect(list.removed.map { list.heardText(in: $0) } == [","])
    }

    // ADR 0008 D155
    @Test(
        "a list goes back on one line, and other text keeps its lines",
        arguments: [
            (
                "Two things:\n1. Call the bank.\n2. Book the flights.\nThanks.",
                "Two things: 1. Call the bank. 2. Book the flights. Thanks."
            ),
            ("- Milk\n- Eggs", "- Milk - Eggs"),
            ("First line\nsecond line", "First line\nsecond line"),
            ("It ends in\n1.5 days", "It ends in\n1.5 days"),
            ("One line", "One line"),
            ("", ""),
        ])
    func onOneLine(text: String, expected: String) {
        #expect(SpokenLists.onOneLine(text) == expected)
    }

    // ADR 0008 D155
    @Test(arguments: [
        ("1. Milk", true), ("12. Milk", true), ("- Milk", true), ("123. Milk", false),
        ("1.5 litres", false), ("-5 degrees", false), ("Two things:\n1. Milk", false), ("", false),
    ])
    func onlyAMarkOpensAList(text: String, opens: Bool) {
        #expect(SpokenLists.opensWithMark(text) == opens)
    }

    private func expectWellFormed(_ shaped: ShapedText) {
        var offset = 0
        for span in shaped.spans {
            #expect(span.range.lowerBound == offset)
            #expect(!span.range.isEmpty)
            #expect(span.heardRange.upperBound <= shaped.heard.utf16.count)
            if span.origin == .heard {
                #expect(shaped.text(in: span.range) == shaped.heardText(in: span.heardRange))
            }
            offset = span.range.upperBound
        }
        #expect(offset == shaped.text.utf16.count)
    }
}
