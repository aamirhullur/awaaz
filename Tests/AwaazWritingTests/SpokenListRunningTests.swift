import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D149
@Suite struct SpokenListRunningTests {
    static let testersOrdinary = [
        "Take one tablet in the morning and two at night, and come back in three weeks if it hasn't improved.",
        "First I went to the bakery, then I ran into Casimir, and then we ended up having lunch together.",
        "One of the two printers is broken, so please use the one by the window.",
        "The final score was three to one, and the second goal was a beauty.",
        "My number is 555 0142, extension 3. Call me after two.",
        "Go down the hill, take the second left, then the first right, and the house is number four.",
        "The bullet went straight through the door and lodged in the frame.",
        "I was born on the first of May 1983, and my brother came two years later.",
        "One, two, three, testing. Can you hear me?",
        "First of all, thank you for coming on such short notice. Second, sorry about the coffee, the machine is broken again.",
        "At one point I thought about quitting, but then a second offer came in.",
        "That's a good point, and one I hadn't considered.",
        "We bit the bullet and bought the new van. Two weeks later the old one died.",
        "I'll have one coffee, two croissants and three of those little tarts, please.",
        "Melt the butter first, then add two onions and one clove of garlic, and let it all cook for three minutes.",
        "Honestly, one, I'm tired, and two, it's raining, so I'm staying home tonight.",
        "She came first in the hundred metres and second in the long jump.",
        "The ferry leaves at one, two at the latest, so don't be late.",
        "One more mistake like that and he's out. Two warnings is more than most people get.",
        "The first time I saw it I laughed, the second time I cried, and the third time I fell asleep.",
        "There are two sides to this. On the one hand it's cheap, on the other hand it's miles away.",
        "Bullet trains in Japan are incredible. We got from Tokyo to Kyoto in just over two hours.",
        "His blood pressure was 130 over 85 at the first reading and 124 over 80 at the second.",
        "Flight 218 boards at gate 4. Rows 20 to 31 go first, then rows 1 to 19.",
        "We have three kids. One is in college, two are still at home.",
        "Give me one second. Two people just walked in.",
        "In the first half we were terrible. In the second half we were worse.",
        "Chapter one is slow, chapter two is better, and by chapter three I couldn't put it down.",
        "Number one fan right here. I've seen them live eleven times.",
        "First things first, how is your mother doing?",
        "The code for the gate is 4, 7, 1, 9. Don't write it down anywhere.",
        "Please add bullet points to slide four, the text is far too dense.",
        "Can you send me the bullet points from yesterday's meeting?",
        "First, second, third, I don't care where we finish as long as we have fun.",
        "Room one is free until noon, room two is booked all day, and room three has no projector.",
        "So first he says he's coming, then he says he isn't, and now he's standing at the door.",
        "We need 2 metres of the blue fabric and 1 of the white, or 3 if it's on sale.",
        "Version 2.1 fixed the crash, but version 2.2 broke the search again.",
        "Step one was easy. Step two nearly killed me. I still can't feel my arms.",
        "The dog ate one, two, maybe three of the sausages before anyone noticed.",
        "Happy birthday, Leontine! One year older, two years wiser, three more grey hairs.",
        "I have one question about the second invoice. Why is it dated the first of June?",
        "Three, two, one, happy new year, everybody!",
        "The lawyer said the first draft was fine, the second had errors, and the third one was never sent.",
        "Two things can be true at once. He's a good doctor and a terrible listener.",
        "There are three things I love about this town, and the weather isn't one of them.",
        "Let's meet at one. Two is too late for me, and three is when I pick up the kids.",
        "For one, that's not what I said, and for another, you weren't even there.",
        "On Monday we're in Lisbon, on Tuesday in Porto, and on Wednesday we fly home at 6:40.",
        "Give her 5 millilitres at 8, another 5 at 2, and the last 5 before bed. No more than 3 doses a day.",
        "My first job was in a shoe shop. My second was on a ferry. My third lasted exactly one day.",
        "Point taken. Next time I'll ask you first.",
        "The next bullet in the magazine was jammed, so the range officer stopped the drill.",
        "First, let me say how sorry I am for your loss. Elspeth was a wonderful colleague and we will all miss her.",
        "The bullet point about pricing is wrong. Please fix it before you send the deck to Mr. Okonjo-Reyes.",
        "It was a long day. First the school called, second the washing machine flooded, and to top it off the cat ran away.",
        "The dentist can see you at 2. 3 would also work, but 4 is already gone.",
        "We won two, lost one and drew three, which puts us second behind Nordhaven.",
        "Lane one was closed, lane two was full of learners, so I swam in lane three with the club.",
        "I called twice. The first time nobody picked up. The second time a man told me to try again on the 3rd of January.",
    ]

    // ADR 0008 D149
    static let reasons = [
        "Honestly, one, I'm hungry, and two, the kitchen is closed, so let's just order something.",
        "Look, one, we don't have the money, and two, we don't have the time, so the answer is no.",
        "I'm not going, one, because it's far, and two, because I have to work the next day.",
        "Well, one, he never asked, and two, he knew I would say no, which is why I'm annoyed.",
        "I like her, one, she's funny, two, she's kind, and three, she can cook.",
        "You can't just leave, one, it's rude, two, you're the one who drove us here.",
        "One, I never said that, and two, even if I did, it was a joke.",
        "One, it's late, two, I'm tired, so good night.",
        "No, because one, that's my chair, and two, you were sitting over there a minute ago.",
        "The thing is, one, nobody reads those emails, and two, the people who do never answer.",
        "It's a bad idea because, one, the roof is wet, two, it's dark, and three, you don't own a ladder.",
        "Buying it makes no sense, first, it's overpriced, second, we already have one.",
        "First, I don't trust him, and second, he still owes me money, so I'd rather not.",
        "Firstly, it isn't my dog, and secondly, he started it, so please talk to him instead.",
        "I said no, number one, because it's illegal, and number two, because it's stupid.",
        "Trust me, number one, she already knows, and number two, she doesn't mind.",
        "Honestly, one, that film is too long, two, the ending makes no sense, but I still cried.",
        "So, one, congratulations, and two, why am I only hearing about this now?",
        "Okay, one, ouch, and two, you could at least say sorry.",
        "I mean, one, it's free, and two, there's cake, so of course I'm coming.",
        "We should wait, one, the price will drop, two, the new model comes out in spring, and then we can decide.",
        "I was late because, one, the bus broke down, and two, I had left my phone at home.",
        "He's wrong, one, the shop is open on Sundays, and two, they do take cards.",
        "My feeling is, one, she's bored, and two, she's looking for something else, but I could be wrong.",
        "They won't sell, one, it's been in the family forever, and two, they don't need the cash.",
        "Please don't, one, it's loud, and two, the baby just fell asleep.",
        "You should come, one, the food is great, two, everybody would love to see you, and three, it's on me.",
        "I love this place, 1, the coffee, 2, the view, and 3, nobody bothers you.",
        "Sure, but first, the car needs petrol, and second, I need a shower, so give me half an hour.",
        "First, sorry for the late reply, second, yes, I'd love to come.",
        "It didn't work out, first, we lived too far apart, second, neither of us wanted to move, and third, we argued a lot.",
        "One, wow, two, how, and three, can I have one too?",
        "Don't worry about it, one, it was cheap, and two, I never liked that vase anyway.",
        "Hey Ottilie, one, thank you, and two, where did you find it?",
        "To be fair, one, she did warn us, and two, we didn't listen, so that's on us.",
        "I can't lend you the van, one, it's in the garage, two, you still have my drill.",
        "My knee hurts, one, from the run, and two, from falling down the stairs afterwards.",
        "There's no point in arguing, one, he won't listen, and two, he's your boss.",
        "The reason I'm asking is, one, my sister is allergic, and two, I'd like to get it right this time.",
        "I'd say the blue one, one, it matches the sofa, and two, it was half the price of the other.",
        "We didn't win but, one, we had fun, and two, nobody got hurt, so I call that a good day.",
        "Yes, one, I'm sure, and two, I checked it twice.",
        "Things are bad, one, I lost my keys, and two, the car won't start, so I'm staying in.",
        "I said it two weeks ago, one, I'm broke, and two, I hate camping, so no.",
        "Here's the thing, one, I'm broke, and two, I hate camping, so count me out.",
        "Here's the deal: one, he never asked, and two, he knew I'd say no.",
        "Honestly, one, I'm tired. And two, it's raining, so I'm staying home tonight.",
        "Well, first, you were late. Second, you didn't even call.",
        "We've been here three days, one, it's cold, two, it's wet, and three, there's nothing to eat.",
        "Things got weird, first, he cried, second, she laughed, and then we all went home.",
        "I like the changes, one, it's cleaner, and two, it loads faster, so let's merge it.",
        "The plan fell through, one, the van broke down, and two, nobody had the keys.",
        "He asked good questions, one, about the price, and two, about the garden, and then he left.",
        "Look, first, breathe, second, drink some water, and then we'll talk.",
        "My point is, one, she tried, and two, that's more than you did.",
        "The problem is, one, it's heavy, and two, it doesn't fit through the door.",
        "The question is, one, can we afford it, and two, do we even want it.",
        "Osric is out, one, his back hurts, and two, he hates bowling.",
        "Let's not, one, it's Monday, and two, I have no cash.",
        "I'd rather walk, 1, it's sunny, and 2, the bus smells.",
        "If you ask me, one, it's too salty, and two, it's cold, but the kids like it.",
        "She said, one, she's not coming, and two, we should start without her.",
        "You know what, one, that's not fair, and two, it's not even true.",
        "Not today, first, I'm in Oakmere, and second, my phone is dying.",
        "It works, one, on the tablet, and two, on the old laptop, but not on my phone.",
        "Number one, I didn't break it, and number two, it was already broken.",
        "Yes, firstly, it's cheaper, secondly, it's closer, so we said yes on the spot.",
        "We need, number one, 4 chairs, number two, 1 table, number three, 6 plates.",
        "I have two questions, one, is the pool open and two, can we park there?",
        "For the talk, ask about, one, the budget, two, the venue, and three, the date.",
        "Look, one, call your mother, and two, stop the car, I'm getting out.",
        "Please, one, turn that down, and two, close the door behind you.",
        "Between the two of us, one, I'm right, and two, you know it.",
        "We slept there two nights, one, it's loud, and two, the bed is broken, so never again.",
        "No problems here, one, it's paid for, and two, it's insured.",
        "We met a few weeks ago, one, he's funny, and two, he cooks, so yes, I like him.",
        "I've told you several times, one, I'm not going, and two, I never said I would.",
        "He has few friends, one, he's rude, and two, he never calls anybody back.",
    ]

    static let nearOrdinary = [
        "Option one is cheaper. Option two is faster. I don't mind either way.",
        "Option one, the blue one, is my favourite. Option two is too dark.",
        "We talked about option one, and then option two came up, and nobody liked it.",
        "I prefer option one, but if you want option two, that's fine too.",
        "Point one was fair. Point two was just rude.",
        "At this point one, maybe two people still care.",
        "Point one million into the fund and we're done.",
        "Room one, that's yours. Room two, that's for the kids.",
        "Chapter one, the storm. Chapter two, the calm. I stopped reading after that.",
        "Part one, he leaves. Part two, he comes back. That's the whole film.",
        "Day one, I was scared. Day two, I was bored. By the end of the week I didn't want to go home.",
        "Week one, nobody spoke to me. Week two, they asked me to lunch.",
        "Take one, she forgot her line. Take two, he sneezed.",
        "Table one, you can order now. Table two, five more minutes please.",
        "Group one, follow me. Group two, wait here with Leopold.",
        "Round one, we lost. Round two, we lost again.",
        "Lane one, swim on the left. Lane two, swim on the right.",
        "Season one, brilliant. Season two, not so much.",
        "Player one, ready. Player two, press start.",
        "Gate one, closed. Gate two, open until eight.",
        "Team one, you're with Ferdinand. Team two, you're with me.",
        "Year one, we lost money. Year two, we broke even.",
        "Attempt one, the glue didn't hold. Attempt two, it held for an hour.",
        "Mistake one, I trusted him. Mistake two, I trusted him again.",
        "Test one, two. Test one, two. Can you hear me?",
        "The numbered list on page two is wrong.",
        "Numbered list or bullet points, which do you prefer?",
        "Can you turn this into a numbered list? The bullets are confusing.",
        "A numbered list. That's all I wanted.",
        "Numbered lists are easier to read. Bullets look nicer.",
        "I asked for a numbered list, and he sent me a drawing.",
        "Is there a bullet point for the budget or did we lose the bullet point about costs?",
        "The first bullet point is fine but the last bullet point needs a date.",
        "Move the bullet point about parking above the bullet point about lunch.",
        "One bullet point per slide, and never let a bullet point run over two lines.",
        "Every bullet point should start with a verb and no bullet point should end with a full stop.",
        "I'd cut this bullet point and merge that bullet point into the intro.",
        "Which bullet point did you mean, the bullet point on hiring?",
        "She read out bullet point after bullet point and nobody listened.",
        "From bullet point one to bullet point six it all makes sense.",
        "A bullet point is not a sentence, and a bullet point without a verb is just a word.",
        "Bullet point three contradicts bullet point five.",
        "Slide two has a bullet point missing and the bullet point below it has a typo.",
        "First she cried. Then she laughed. Finally she fell asleep.",
        "Lastly, thank you all for coming.",
        "Use bullet point styling and bullet point spacing from the template.",
        "Too much bullet point talk and not enough bullet point action.",
        "Bullet point styling matters and bullet point spacing matters too.",
        "The red bullet point says stop and the blue bullet point says go.",
        "She likes bullet point summaries but he hates bullet point summaries.",
        "Bullet point summaries are fine. Bullet point essays are not.",
        "Room one, that's yours. Room two, that's for the kids. Thanks for tidying the rooms.",
        "We have rooms. Room one, the attic. Room two, the cellar. Both are cold.",
        "We played three rounds. Round one, we lost. Round two, we lost again.",
        "Question one was easy. Question two, not so much.",
        "Rule one of the house, no shoes. Rule two, see rule one.",
        "Second, the lamp that was, finally, fixed. First, the desk.",
        "I wrote the numbered list. He read it out loud. Nobody laughed.",
        "No numbered list, please. Just text.",
        "My numbered list. It has six items.",
    ]

    // ADR 0008 D152
    static let introductions = [
        "Garden jobs.",
        "Homework for next week.",
        "Action items.",
        "Recipe steps.",
        "Two updates.",
        "Shopping.",
        "Packing list.",
        "Books I want to read.",
        "People we still have to call.",
        "What went wrong yesterday.",
        "How to feed the cat.",
        "Why I love this town.",
        "Where we stand.",
        "The rules are simple.",
        "My plan for the weekend.",
        "Please do the following.",
        "When you get in, do this.",
        "The steps are as follows.",
        "I need you to do three things.",
        "Hey team, a few quick updates.",
        "Hi Ottilie, notes from the call.",
        "We talked about the next steps.",
        "Decisions from today's meeting.",
        "Dear all, the agenda for Friday.",
    ]

    // ADR 0008 D152
    static let sentencesBefore = [
        "Osric called this morning.",
        "I'm back from the dentist.",
        "It was a long day.",
        "We got home around nine.",
        "Thanks for the call today.",
        "Thanks for the notes.",
        "Thank you for this.",
        "See you on Monday.",
        "Call me later.",
        "Good morning.",
        "Hi Maren.",
        "Hello everyone.",
        "Okay.",
        "Right.",
        "Let me know by Friday.",
        "The kitchen is a mess.",
        "My flight got cancelled again.",
        "Maren left early.",
        "The landlord finally answered.",
        "Today I went to the bank.",
        "Sometimes I forget.",
        "I hope you slept well.",
        "Hi Tamsin, hope the move went well.",
        "Sorry I missed you yesterday.",
        "That was a great show last night.",
        "The weather turned overnight.",
        "Please read this before the call.",
        "He never wrote back.",
        "Nobody told me.",
        "You were right about the oven.",
        "The meeting ran over by an hour.",
        "I love this.",
    ]

    private func laidOut(_ said: String) -> String? {
        SpokenLists.laidOut(ShapedText(heard: said), mode: .dictate, locale: Locales.english)?.text
    }

    @Test(
        "reasons counted inside one sentence, and other plain speech, stay as said",
        arguments: testersOrdinary + reasons + nearOrdinary)
    func leavesAlone(said: String) {
        #expect(laidOut(said) == nil)
    }

    @Test(
        "one running sentence is a list when its words announce one",
        arguments: [
            (
                "Please bring three things to the workshop, one, a laptop, two, a charger, and three, a notebook.",
                "Please bring three things to the workshop:\n1. A laptop\n2. A charger\n3. A notebook"
            ),
            (
                "For the roof, the crew should do three jobs, one, clear the gutters, two, replace the cracked tiles on the west side, three, check the flashing around the chimney. Text me when it's done.",
                "For the roof, the crew should do three jobs:\n1. Clear the gutters\n2. Replace the cracked tiles on the west side\n3. Check the flashing around the chimney\nText me when it's done."
            ),
            (
                "Goals for the quarter, 1, hire two nurses, 2, cut the waiting time to twenty minutes, 3, open the Saturday clinic.",
                "Goals for the quarter:\n1. Hire two nurses\n2. Cut the waiting time to twenty minutes\n3. Open the Saturday clinic"
            ),
            (
                "Hi Percy, thanks for the call. As discussed, the next steps are, one, you send us the floor plan, two, we prepare a quote, and three, we meet on site on the 12th. Best, Imogen.",
                "Hi Percy, thanks for the call. As discussed, the next steps are:\n1. You send us the floor plan\n2. We prepare a quote\n3. We meet on site on the 12th\nBest, Imogen."
            ),
            (
                "My goals for the week are one, finish the draft, two, run twice, and three, call my brother.",
                "My goals for the week are:\n1. Finish the draft\n2. Run twice\n3. Call my brother"
            ),
            (
                "I need a few things from the shop, one, stamps, two, tape, and three, a card.",
                "I need a few things from the shop:\n1. Stamps\n2. Tape\n3. A card"
            ),
            (
                "The plumber wants three photos, one, the sink, two, the boiler, three, the meter.",
                "The plumber wants three photos:\n1. The sink\n2. The boiler\n3. The meter"
            ),
            (
                "I have a few concerns, one, the price, two, the support, and three, the contract.",
                "I have a few concerns:\n1. The price\n2. The support\n3. The contract"
            ),
            (
                "Here's the agenda, one, the budget, two, the office move, three, lunch.",
                "Here's the agenda:\n1. The budget\n2. The office move\n3. Lunch"
            ),
        ])
    func announcedInOneSentence(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "one running sentence of requests alone is a list",
        arguments: [
            (
                "One, call the bank, two, book the flights, and three, water the plants.",
                "1. Call the bank\n2. Book the flights\n3. Water the plants"
            ),
            (
                "Hi Maren, one, send the quote, two, book the room, and three, call Odell.",
                "Hi Maren,\n1. Send the quote\n2. Book the room\n3. Call Odell"
            ),
            (
                "To do today, 1, water the plants, 2, call Grandma, 3, fix the bike light, 4, pay the electricity bill.",
                "To do today:\n1. Water the plants\n2. Call Grandma\n3. Fix the bike light\n4. Pay the electricity bill"
            ),
            (
                "Here is what is left to do on the house: first, paint the skirting boards, second, hang the curtains, third, get the chimney swept.",
                "Here is what is left to do on the house:\n1. Paint the skirting boards\n2. Hang the curtains\n3. Get the chimney swept"
            ),
        ])
    func requestsInOneSentence(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "a word for an item goes with its number",
        arguments: [
            (
                "So there are three options for the fair. Option one, we rent the hall again. Option two, we use the school gym. Option three, we do it outside and pray for no rain.",
                "So there are three options for the fair:\n1. We rent the hall again.\n2. We use the school gym.\n3. We do it outside and pray for no rain."
            ),
            (
                "Action items. Point one, Greta updates the forecast. Point two, Oskar calls the auditors. Point three, I book the room.",
                "Action items:\n1. Greta updates the forecast.\n2. Oskar calls the auditors.\n3. I book the room."
            ),
            (
                "Option 1, we paint it. Option 2, we leave it as it is. Let me know.",
                "1. We paint it.\n2. We leave it as it is.\nLet me know."
            ),
            (
                "Questions for Maren. Question one, who has the key? And question two, where do we park?",
                "Questions for Maren:\n1. Who has the key?\n2. Where do we park?"
            ),
            (
                "We have three rooms. Room one, two beds. Room two, a sofa. Room three, a desk.",
                "We have three rooms:\n1. Two beds.\n2. A sofa.\n3. A desk."
            ),
        ])
    func namedEntries(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "a numbered list can be asked for",
        arguments: [
            (
                "Numbered list. Sand the door. Prime it. Let it dry overnight. Paint two coats.",
                "1. Sand the door.\n2. Prime it.\n3. Let it dry overnight.\n4. Paint two coats."
            ),
            (
                "Numbered list: rinse the rice, boil it, let it rest.",
                "1. Rinse the rice\n2. Boil it\n3. Let it rest"
            ),
            (
                "How to cook rice, numbered list: rinse it, boil it, let it rest.",
                "How to cook rice:\n1. Rinse it\n2. Boil it\n3. Let it rest"
            ),
            (
                "Numbered list. One, milk. Two, eggs.",
                "1. Milk.\n2. Eggs."
            ),
        ])
    func numberedOnRequest(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "bullet point said again and again needs no marks",
        arguments: [
            (
                "bullet point call the bank bullet point renew the passport bullet point find the spare key",
                "- call the bank\n- renew the passport\n- find the spare key"
            ),
            (
                "meeting notes bullet point marketing wants a new banner bullet point sales needs the price sheet by noon bullet point the next meeting is on the ninth",
                "meeting notes:\n- marketing wants a new banner\n- sales needs the price sheet by noon\n- the next meeting is on the ninth"
            ),
            (
                "Bullet point wash the car bullet point fill it up bullet point park it outside.",
                "- Wash the car\n- Fill it up\n- Park it outside"
            ),
            (
                "packing list bullet point socks bullet point a warm coat bullet point the blue tent",
                "packing list:\n- socks\n- a warm coat\n- the blue tent"
            ),
        ])
    func unmarkedBulletPoints(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "a last finally or lastly goes as the number words do",
        arguments: [
            (
                "Feedback on the draft. Firstly, the intro is too long. Secondly, the chart on page three has no labels. Lastly, the ending is great, don't touch it.",
                "Feedback on the draft:\n1. The intro is too long.\n2. The chart on page three has no labels.\n3. The ending is great, don't touch it."
            ),
            (
                "The process is simple. First, fill in the form. Second, upload a photo. Finally, press submit and wait for the email.",
                "The process is simple:\n1. Fill in the form.\n2. Upload a photo.\n3. Press submit and wait for the email."
            ),
            (
                "I see three problems. First, nobody owns the calendar. Second, meetings start late. Finally, we never write anything down.",
                "I see three problems:\n1. Nobody owns the calendar.\n2. Meetings start late.\n3. We never write anything down."
            ),
            (
                "First, sweep the hall. Second, empty the bins. And lastly, lock the door. Thanks for helping.",
                "1. Sweep the hall.\n2. Empty the bins.\n3. Lock the door.\nThanks for helping."
            ),
            (
                "We have two reasons, first, it costs less, second, it is faster, and finally, everybody likes it.",
                "We have two reasons:\n1. It costs less\n2. It is faster\n3. Everybody likes it"
            ),
            (
                "Firstly, the lamp is broken. Secondly, the desk is old. Finally the chair fell apart.",
                "1. The lamp is broken.\n2. The desk is old.\n3. The chair fell apart."
            ),
            (
                "First, we got lost. Second, the car that was, finally, repaired broke down again.",
                "1. We got lost.\n2. The car that was, finally, repaired broke down again."
            ),
        ])
    func theLastWordGoes(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D152
    @Test("a line that introduces the list ends in a colon", arguments: introductions)
    func introductionsTakeAColon(line: String) {
        let list = laidOut(line + " One, the lamp is broken. Two, the desk is fine.")
        #expect(list == "\(line.dropLast()):\n1. The lamp is broken.\n2. The desk is fine.")
    }

    // ADR 0008 D152
    @Test("a sentence that only comes before the list keeps its stop", arguments: sentencesBefore)
    func otherSentencesKeepTheirStop(line: String) {
        let list = laidOut(line + " One, the lamp is broken. Two, the desk is fine.")
        #expect(list == line + "\n1. The lamp is broken.\n2. The desk is fine.")
    }
}
