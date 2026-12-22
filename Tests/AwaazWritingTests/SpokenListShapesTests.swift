import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D149
@Suite struct SpokenListShapesTests {
    // ADR 0008 D149
    static let testersOrdinary = [
        "We have two cats and three dogs, and one of them is blind.",
        "First I thought she was joking, but then second thoughts crept in.",
        "The score was three to one at halftime and five to two at the end.",
        "My number is 555 0142, extension 3.",
        "One of the kids lost a tooth. Two of them lost their shoes. Three hours later we were finally in the car.",
        "First, let me say thank you for everything you did last weekend.",
        "She came in first, Dorian came in second, and I came in third, which is still a medal.",
        "Meet me at 14 Birch Lane, second floor, third door on the left.",
        "He made three good points in the meeting, but nobody wrote them down.",
        "One, two, three, testing, is this thing on?",
        "On March 1, 2 people from the agency will visit, and on March 3, 4 more will join.",
        "First we went to the museum, then we had lunch, and after that Sanna wanted ice cream.",
        "The first time I met Ludo he was selling umbrellas. The second time he had bought the shop.",
        "It takes one to two weeks, maybe three if the parts are late.",
        "She can count now! One, two, three, four, five, six, seven, eight, nine, ten.",
        "There is only one rule. Number one, no phones at the table.",
        "The meeting is at 1, 2 at the latest.",
        "Take one tablet in the morning and two at night, with food.",
        "Number one on my list is still sleep.",
        "We are number one, and everybody else is number two or lower.",
        "There are two things I love about this town. The river and the bakery.",
        "In the first half we played badly. In the second half we were worse.",
        "Version 2.1 fixes the crash, and 2.2 adds dark mode.",
        "The door code is 1, 2, 7, 9, and then the star key.",
        "Chapter one is slow. Chapter two is better. Chapter three made me cry.",
        "Sorry, I only read the bullet points, the rest was too long.",
        "I bit the bullet, called the tax office, and waited for an hour.",
        "Can you give me a second? First I need to find my glasses.",
        "One, two, buckle my shoe. Three, four, knock at the door. Juno sings it all day long.",
        "First things first, have you eaten? Second helpings are on the stove.",
        "The flight leaves at 6:10 and lands at 8:45, so we should be there by 10.",
        "Two of the three quotes came back, one for 1,400 and one for 2,100.",
        "I have one sister, two brothers, and three cousins who all live on the same street.",
        "One day you will laugh about this. Two days from now, probably.",
        "We had one, maybe two, glasses of wine.",
        "It was a real one two punch. First the car broke down, then the phone died.",
        "Happy first birthday to Otis! His second cake is in the fridge.",
        "Our first choice is the lake house, our second choice is the farm, and the third is just staying home.",
        "Row one has twelve seats, row two has fourteen, and row three has nine.",
        "The recipe says 1 egg, 2 cups of flour, and 3 spoons of sugar, but I always use 2 eggs.",
        "I told him once, I told him twice, and the third time I just hung up.",
        "Yesterday I first cleaned the garage, then I called Mom, and finally I fell asleep on the sofa at 8.",
        "Please change seat 2A to 14C, and seat 2B to 14D.",
        "The first thing she said was hello. The second thing she said was goodbye.",
        "There's one thing I need to ask you. Two people told me you're leaving. Is that true?",
        "It's one thing to be late. It's another to not call.",
        "Bus 1 goes to the harbor, bus 2 goes to the airport, and bus 3 never comes.",
        "We won the first set 6 to 4, lost the second 3 to 6, and the third went to a tiebreak.",
        "Just one, thanks. Two would keep me up all night.",
        "Go to the first light, turn left, and at the second light turn right. It's the third house.",
        "In 2019 we had 3 employees, in 2021 we had 14, and now we have 40.",
        "My points are about to expire, so I booked two nights in Tromso.",
        "There were two reasons he left, money and boredom, in that order.",
        "First, sorry for the late reply. I was traveling and only saw your message this morning.",
        "Of the two candidates, the first was better prepared, but the second asked smarter questions.",
        "The address is 2 Mill Road, flat 1, and the door code is 3 3 8 1.",
        "I'll take one, you take two, and Baxter can have the rest.",
        "Monday the first works for me, Tuesday the second does not, and Wednesday the third is a holiday.",
        "First Lieutenant Garrow and Second Lieutenant Moss will be at the ceremony at 11.",
        "The first week was awful. The second week was okay. By the third week I had made friends.",
    ]

    static let nearOrdinary = [
        "One, two people called while you were out. Then nobody did.",
        "One, 2 pounds is too much. I would buy one.",
        "One, two hundred, whatever the price is, just get it.",
        "One, 2, 3, go. We all jumped at once.",
        "Number one, two years running. That is how good she is.",
        "Number one, 3 points clear of number two, and still nervous.",
        "She was number one, two seconds ahead of the rest.",
        "Room one, two beds. Room two, three beds. Room three, a sofa.",
        "Flight 1, 2 stops. Flight 2, 3 stops. I would take the train.",
        "The answer is one, two at a push. Three is out of the question.",
        "We open at 1, 2 on Sundays. Three on holidays.",
        "Lap one, 2 minutes flat. Lap two, 3 minutes. Then he sat down.",
        "On the 1st, 2 people quit. On the 2nd, 3 more did.",
        "One, two of us can drive. The rest can walk.",
        "Two, three days at most. One, if we are lucky.",
        "One the next day would be fine.",
        "One the size of a fist. Two the size of a coin.",
        "He takes three pills. One the first day. Two the second day. Three the third day.",
        "We tasted six cakes. One the kids made. Two the teacher made. Three the parents bought.",
        "One the same as last year. Two the other way round.",
        "One this morning. Two this afternoon. Three this evening.",
        "One my sister kept. Two my brother sold.",
        "One a day. Two a day at most. Three a day is too many.",
        "One dog is mine. Two cats are his. Three birds are theirs.",
        "One day we left. Two days later we came back. Three weeks later we moved.",
        "One call was enough. Two calls were too many. Three calls were silly.",
        "One test run failed. Two test runs passed. Three test runs never started.",
        "One email Osric sent was rude. Two emails Maren sent were kind.",
        "One of the pipes burst. Two of the rooms flooded. Three of us cleaned up.",
        "One hour to pack. Two hours to drive. Three hours to unpack.",
        "Things got worse. One child cried. Two parents left. Three teachers resigned.",
        "Things to know about her. One brother, two sisters, three cats.",
        "Bullet wounds are rare here. The next bullet missed the wall.",
        "Bullet the dog is fast. The next bullet train leaves at 9.",
        "He bit the bullet. Next bullet train is at 6.",
        "The first bullet hit the sign. The next bullet hit the door.",
        "Bullet proof glass is heavy. The new bullet proof door is heavier.",
        "My talk has three parts, bullet points, charts, and photos.",
        "I like headings, bullet points, tables, charts, and pictures.",
        "Headings, bullet points, tables, charts, and pictures all help.",
        "She sent me her notes, bullet points: long, messy, and wrong.",
        "Fewer slides, bullet points, and jokes, please.",
        "No more essays, bullet points. Keep it short. Use plain words.",
        "He loves lists, bullet points, charts, tables, and arrows.",
        "Good notes have titles, bullet points, dates, names, and page numbers.",
        "We talked about fonts, bullet points, margins, colors, and page size.",
        "Skip the long plan, bullet points, tables, and footnotes are fine.",
        "The invoice says 1. the desk is broken, which is wrong and 2. months late.",
        "We need two things, one car and two drivers.",
        "There are two rules. One is easy and two is hard.",
        "I have two questions, one for you and two for Osric.",
        "We had two problems, one, and two, maybe three, are left.",
        "Two ideas came up, one from Maren and two from Odell.",
        "We ordered two parts, 1.5 inches wide and 2.5 inches long.",
        "He gave three reasons and one, the last, was a lie.",
        "I have three jobs, one in the morning and two at night.",
        "The two options, one and two, look the same to me.",
        "Two steps forward, one step back. That is how it goes.",
        "Of my two goals, one, the marathon, is done and two, the book, is not.",
        "First the bus was late. Second the train was full.",
        "First the storm, then the flood. Second time this year.",
        "The list has two items, one the lamp and two the rug, and both are sold.",
        "I counted one the first time and two the second time.",
        "Ask for Dr. Haldane first. Ask for Ms. Orrin second.",
        "Things are fine. One, maybe two, people still complain.",
        "Goals for the day are simple. One walk. Two meals. Three phone calls.",
        "Points one and two are fine, but point three needs work.",
        "Steps one, two, and three are done.",
        "Notes on the match. One goal in the first half. Two goals in the second half.",
        "We discussed three topics, bullet points, charts, photos, and videos.",
        "Things to avoid, bullet points, charts, jargon, and long slides.",
        "No plan, bullet points, slides, charts, and handouts.",
        "Counting in threes. One, two, three. Two, two, three. Three, two, three.",
        "One email I sent bounced. Two emails I got were spam.",
        "Take one, call Maren, then take two and call Odell.",
        "Steps one, two, and three are done, and step four starts on Monday.",
        "Questions one to four are easy. Questions five and six are not.",
        "Things one can do at home. Two people can do more.",
        "Number one, two years ago I had no idea.",
        "Goals. One would be enough. Two would be great. Three the club has never had.",
        "The score is one, two, nobody knows. Three, maybe.",
        "At table one, two guests left. At table two, three guests stayed.",
        "One, thanks. Two is too many.",
        "Bullet train tickets are 40 dollars. The next bullet train is at noon.",
        "I have two problems, 1.5 liters of milk and 2.5 kilos of rice.",
        "Two things happened, one good and two bad.",
        "Notes from the vet. One tablet a day. Two if she is in pain. Three is too many.",
        "Chores. One load of laundry. Two loads of dishes. Three bags of trash.",
        "Priorities change. One the week before, two the week after.",
        "Reasons vary. One man left for money. Two men left for love. Three men never said why.",
        "Questions came in. One call from Maren. Two calls from Odell. Three calls from the press.",
        "Changes are coming. One new desk. Two new chairs. Three new lamps.",
        "Issue one, two, and three are closed.",
        "My plan. One hour of reading. Two hours of writing. Three hours of sleep.",
        "The menu, bullet points and all, was a mess.",
        "I read the report, bullet points: none.",
        "Step one, two, step one, two, and turn.",
        "One the way there, two on the way back.",
    ]

    private func expectList(_ said: String, _ expected: String) {
        let list = SpokenLists.laidOut(
            ShapedText(heard: said), mode: .dictate, locale: Locales.english)
        #expect(list?.text == expected)
    }

    @Test(
        "ordinary speech close to a list stays as said", arguments: testersOrdinary + nearOrdinary)
    func leavesAlone(said: String) {
        let list = SpokenLists.laidOut(
            ShapedText(heard: said), mode: .dictate, locale: Locales.english)
        #expect(list?.text == nil)
    }

    // ADR 0008 D153
    @Test(
        "what is said after the last item goes under the list",
        arguments: [
            (
                "Hey team, quick summary of today. One, the migration is done. Two, the old server stays on until January 15. Three, Ansel is on call this weekend. Shout if anything looks off.",
                "Hey team, quick summary of today:\n1. The migration is done.\n2. The old server stays on until January 15.\n3. Ansel is on call this weekend.\nShout if anything looks off."
            ),
            (
                "Hi Percy, thanks for the call. As discussed, the next steps are, one, you send us the floor plan, two, we prepare a quote, and three, we meet on site on the 12th. Best, Imogen.",
                "Hi Percy, thanks for the call. As discussed, the next steps are:\n1. You send us the floor plan\n2. We prepare a quote\n3. We meet on site on the 12th\nBest, Imogen."
            ),
            (
                "There are two options here. Number one, we wait until spring. Number two, we do it now and pay more. I lean toward number two.",
                "There are two options here:\n1. We wait until spring.\n2. We do it now and pay more.\nI lean toward number two."
            ),
            (
                "Three things. One, call the plumber. Two, book the van. Three, tell Odell. I will be offline until noon.",
                "Three things:\n1. Call the plumber.\n2. Book the van.\n3. Tell Odell.\nI will be offline until noon."
            ),
            (
                "New bullet, wash the car. New bullet, fuel it up. I will be home by six.",
                "- Wash the car.\n- Fuel it up.\nI will be home by six."
            ),
            (
                "Notes on the office. One, the desk is broken. It wobbles. Two, the chair squeaks. It is old. Nobody sits there.",
                "Notes on the office:\n1. The desk is broken. It wobbles.\n2. The chair squeaks. It is old. Nobody sits there."
            ),
            (
                "Notes on the office. One, the desk is broken. It wobbles. Two, the chair squeaks. Thanks for looking.",
                "Notes on the office:\n1. The desk is broken. It wobbles.\n2. The chair squeaks.\nThanks for looking."
            ),
            (
                "Bullet points. Call the bank. Book the flights. Talk soon.",
                "- Call the bank.\n- Book the flights.\nTalk soon."
            ),
            (
                "Questions for today. One, where is the broom? Two, who has the key? Osric knows.",
                "Questions for today:\n1. Where is the broom?\n2. Who has the key?\nOsric knows."
            ),
            (
                "Three things. One, call the plumber. Two, book the van. Then we can go.",
                "Three things:\n1. Call the plumber.\n2. Book the van.\nThen we can go."
            ),
        ])
    func endsAfterTheLastItem(said: String, expected: String) {
        expectList(said, expected)
    }

    // ADR 0008 D153
    @Test(
        "a sentence after the last item goes under the list, whatever it starts with",
        arguments: [
            (
                "What the plumber should look at. Bullet point, the kitchen tap drips. Bullet point, no hot water upstairs. Bullet point, the boiler hums at night. It began after the storm.",
                "What the plumber should look at:\n- The kitchen tap drips.\n- No hot water upstairs.\n- The boiler hums at night.\nIt began after the storm."
            ),
            (
                "Jobs for Odette. One, sweep the porch. Two, call the glazier. They open at nine.",
                "Jobs for Odette:\n1. Sweep the porch.\n2. Call the glazier.\nThey open at nine."
            ),
            (
                "Jobs for Odette. One, sweep the porch. Two, call the glazier. That one can't wait.",
                "Jobs for Odette:\n1. Sweep the porch.\n2. Call the glazier.\nThat one can't wait."
            ),
            (
                "Jobs for Odette. One, sweep the porch. Two, call the glazier. Its number is on the fridge.",
                "Jobs for Odette:\n1. Sweep the porch.\n2. Call the glazier.\nIts number is on the fridge."
            ),
            (
                "New bullet, wash the car. It's filthy.",
                "- Wash the car.\nIt's filthy."
            ),
            (
                "First, sweep the hall. Second, lock the shed. It sticks a bit.",
                "1. Sweep the hall.\n2. Lock the shed.\nIt sticks a bit."
            ),
            (
                "Action items. One, write to Bram. Two, sign the lease. It has to go out Monday.",
                "Action items:\n1. Write to Bram.\n2. Sign the lease.\nIt has to go out Monday."
            ),
            (
                "Action items. One, write to Bram. Two, sign the lease. The other copy is for Odette.",
                "Action items:\n1. Write to Bram.\n2. Sign the lease.\nThe other copy is for Odette."
            ),
            (
                "Action items. One, write to Bram. Two, sign the lease. It would be great to finish early.",
                "Action items:\n1. Write to Bram.\n2. Sign the lease.\nIt would be great to finish early."
            ),
        ])
    func theLastItemSwallowsNoSentence(said: String, expected: String) {
        expectList(said, expected)
    }

    // ADR 0008 D153
    @Test(
        "a closing sentence goes under the list when items hold more than one sentence",
        arguments: [
            (
                "Notes on your speech. Number one, the start is strong. Keep the joke. Number two, the middle is long. I'd lose the bit about the ferry. Number three, end on a question. Overall I liked it a lot.",
                "Notes on your speech:\n1. The start is strong. Keep the joke.\n2. The middle is long. I'd lose the bit about the ferry.\n3. End on a question.\nOverall I liked it a lot."
            ),
            (
                "Notes on the flat. One, the hall is dark. It needs a lamp. Two, the oven is old. It still works. All in all, we should take it.",
                "Notes on the flat:\n1. The hall is dark. It needs a lamp.\n2. The oven is old. It still works.\nAll in all, we should take it."
            ),
            (
                "Notes on the flat. One, the hall is dark. It needs a lamp. Two, the oven is old. It still works. Okay, that's it.",
                "Notes on the flat:\n1. The hall is dark. It needs a lamp.\n2. The oven is old. It still works.\nOkay, that's it."
            ),
            (
                "Notes on the flat. One, the hall is dark. It needs a lamp. Two, the oven is old. It still works. So overall, a yes from me.",
                "Notes on the flat:\n1. The hall is dark. It needs a lamp.\n2. The oven is old. It still works.\nSo overall, a yes from me."
            ),
            (
                "Notes on the flat. One, the hall is dark. It needs a lamp. Two, the oven is old. It still works. Please let me know. Bram",
                "Notes on the flat:\n1. The hall is dark. It needs a lamp.\n2. The oven is old. It still works.\nPlease let me know. Bram"
            ),
            (
                "Notes on the flat. One, the hall is dark. It needs a lamp. Two, the oven is old. It still works. Talk soon.",
                "Notes on the flat:\n1. The hall is dark. It needs a lamp.\n2. The oven is old. It still works.\nTalk soon."
            ),
            (
                "Notes on the flat. One, the hall is dark. Overall it feels small. Two, the oven is old. It still works.",
                "Notes on the flat:\n1. The hall is dark. Overall it feels small.\n2. The oven is old. It still works."
            ),
            (
                "Bullet points. Call the bank. Book the flights. Overall, a quiet week.",
                "- Call the bank.\n- Book the flights.\nOverall, a quiet week."
            ),
        ])
    func aClosingSentenceEndsTheList(said: String, expected: String) {
        expectList(said, expected)
    }

    // ADR 0008 D153
    @Test(
        "a full stop inside a name or a time does not end the last item",
        arguments: [
            (
                "One, sweep the hall. Two, empty the bins. Three, ask for Dr. Haldane at the front desk.",
                "1. Sweep the hall.\n2. Empty the bins.\n3. Ask for Dr. Haldane at the front desk."
            ),
            (
                "One, sweep the hall. Two, meet Mr. Orrin. He has the key.",
                "1. Sweep the hall.\n2. Meet Mr. Orrin.\nHe has the key."
            ),
            (
                "One, sweep the hall. Two, be there by 5 p.m. on Friday.",
                "1. Sweep the hall.\n2. Be there by 5 p.m. on Friday."
            ),
            (
                "One, sweep the hall. Two, ask J. Orrin for the key.",
                "1. Sweep the hall.\n2. Ask J. Orrin for the key."
            ),
        ])
    func shortFormsEndNothing(said: String, expected: String) {
        expectList(said, expected)
    }

    @Test(
        "an item may begin with a number after a clear mark",
        arguments: [
            (
                "Shopping. Number one, 2 pounds of potatoes. Number two, 1 liter of cream. Number three, 3 cloves of garlic. Number four, thyme.",
                "Shopping:\n1. 2 pounds of potatoes.\n2. 1 liter of cream.\n3. 3 cloves of garlic.\n4. Thyme."
            ),
            (
                "Camping gear. One, tent. Two, stove. Three, two sleeping bags. Four, headlamps. Five, water filter. Six, the good knife.",
                "Camping gear:\n1. Tent.\n2. Stove.\n3. Two sleeping bags.\n4. Headlamps.\n5. Water filter.\n6. The good knife."
            ),
            (
                "My top five films this year. One, The Salt Road. Two, Paper Moons. Three, Nightjar. Four, One More Winter. Five, Two Left Feet.",
                "My top five films this year:\n1. The Salt Road.\n2. Paper Moons.\n3. Nightjar.\n4. One More Winter.\n5. Two Left Feet."
            ),
            (
                "We need four things, number one, 4 chairs, number two, 1 table, number three, 6 plates, number four, 2 lamps.",
                "We need four things:\n1. 4 chairs\n2. 1 table\n3. 6 plates\n4. 2 lamps"
            ),
            (
                "Notes on the office. One, call Maren. Two, two lamps are out. Three, four chairs are gone.",
                "Notes on the office:\n1. Call Maren.\n2. Two lamps are out.\n3. Four chairs are gone."
            ),
            (
                "Order for the party. One, one hundred paper cups. Two, forty plates. Three, two cakes.",
                "Order for the party:\n1. One hundred paper cups.\n2. Forty plates.\n3. Two cakes."
            ),
        ])
    func itemsBeginWithNumbers(said: String, expected: String) {
        expectList(said, expected)
    }

    @Test(
        "marks said without a pause count when the words after them make them marks",
        arguments: [
            (
                "Things to fix. One the gate. Two the back step. Three the leaky tap in the kitchen.",
                "Things to fix:\n1. The gate.\n2. The back step.\n3. The leaky tap in the kitchen."
            ),
            (
                "My chores. Number one the oven. Number two the windows. Number three the rug.",
                "My chores:\n1. The oven.\n2. The windows.\n3. The rug."
            ),
            (
                "Okay new list. Number one call the bank about the fee. Number two scan the receipts. Number three email Thaddeus.",
                "Okay new list:\n1. Call the bank about the fee.\n2. Scan the receipts.\n3. Email Thaddeus."
            ),
            (
                "One call Osric about the van. Two email Maren. Three text Odell.",
                "1. Call Osric about the van.\n2. Email Maren.\n3. Text Odell."
            ),
        ])
    func marksWithoutAPause(said: String, expected: String) {
        expectList(said, expected)
    }

    @Test(
        "written marks inside an announced sentence make a list",
        arguments: [
            (
                "Two things, 1. the invoice is wrong and 2. the address is missing.",
                "Two things:\n1. The invoice is wrong\n2. The address is missing"
            ),
            (
                "I have three jobs, 1. the lamp, 2. the rug, and 3. the oven.",
                "I have three jobs:\n1. The lamp\n2. The rug\n3. The oven"
            ),
        ])
    func writtenMarksInASentence(said: String, expected: String) {
        expectList(said, expected)
    }

    // ADR 0008 D151
    @Test(
        "a title and bullet points in one sentence make a list",
        arguments: [
            (
                "Packing list, bullet points: socks, underwear, two sweaters, rain jacket, hiking boots, toothbrush, sunglasses, book.",
                "Packing list:\n- Socks\n- Underwear\n- Two sweaters\n- Rain jacket\n- Hiking boots\n- Toothbrush\n- Sunglasses\n- Book"
            ),
            (
                "Pros of the new flat, bullet points: cheaper, closer to work, big garden.",
                "Pros of the new flat:\n- Cheaper\n- Closer to work\n- Big garden"
            ),
            (
                "Reasons to stay, bullet points: cheap, quiet, close to the sea.",
                "Reasons to stay:\n- Cheap\n- Quiet\n- Close to the sea"
            ),
        ])
    func aTitleAsksForBullets(said: String, expected: String) {
        expectList(said, expected)
    }

    // ADR 0008 D151
    @Test(
        "a first bullet before new and next ones is an item",
        arguments: [
            (
                "Bullet the roof needs work. Next bullet the heating is from 1988. Next bullet there is no parking.",
                "- The roof needs work.\n- The heating is from 1988.\n- There is no parking."
            ),
            (
                "Quick notes. Bullet milk is low. New bullet bread is gone. New bullet eggs are fine.",
                "Quick notes:\n- Milk is low.\n- Bread is gone.\n- Eggs are fine."
            ),
            (
                "Bullet, wash the car. Next bullet, fuel it up.",
                "- Wash the car.\n- Fuel it up."
            ),
        ])
    func theFirstBulletIsAnItem(said: String, expected: String) {
        expectList(said, expected)
    }
}
