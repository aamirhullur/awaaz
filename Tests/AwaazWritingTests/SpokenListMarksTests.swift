import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D149
@Suite struct SpokenListMarksTests {
    static let testersOrdinary = [
        "Take two of these in the morning and one at night, and call me if the rash comes back.",
        "We won three one, Dagny scored twice in the second half.",
        "Go straight for two blocks, turn left at the first light, and it's the second house on the right.",
        "My number is five five five, zero one four two, call me after six.",
        "One of the two keys opens the shed, the other one I have no idea.",
        "First of all, happy birthday! Second, when are we getting cake?",
        "The point is that nobody told me about the meeting.",
        "At this point I think we should just bite the bullet and buy a new one.",
        "I'd like a table for two at one o'clock, or one thirty if that's full.",
        "Whisk two eggs with one cup of sugar, then fold in three spoons of flour and bake it for twenty minutes.",
        "One day I'm going to move to the coast and you can all come visit me.",
        "The bus comes at one, two and three fifteen, so pick whichever.",
        "It's the first time in two years that all three of us are in one room.",
        "She came first in the spelling contest and second in math, we're so proud.",
        "One more thing, can you bring the folding chairs?",
        "The meeting is on the second of March at one, not on the first.",
        "Number one fan here, I've seen the show eleven times.",
        "He's the number two at the bakery, number one is on holiday.",
        "Testing, one, two, three, can you hear me?",
        "Okay on my count. One, two, three, lift.",
        "I had one coffee, two croissants and three glasses of water and I'm still hungry.",
        "Give the puppy one scoop at seven and two scoops at noon.",
        "It's two against one so we're watching the documentary.",
        "The first one was better than the second one, but the third one was the worst.",
        "Can you read bullet point three again, I think there's a typo in it.",
        "There's a bullet point missing on slide four.",
        "I was the first to arrive and the last to leave, and finally I got to meet Ingeborg.",
        "First we drove to the lake, then we had lunch, and finally we took the ferry home.",
        "We got there at nine. One guy was asleep. Two others were playing cards. Three hours later nobody had fixed the boiler.",
        "One egg or two? I'm making breakfast.",
        "The score was two one at half time and four one at the end.",
        "My flight lands at 1.20 and the second one leaves at 3, so I've got time for one beer.",
        "Dial one for sales, two for support, and three to speak to a human.",
        "The dose is 2 milligrams twice a day for the first week, then 1 milligram for the second week.",
        "The address is 12 Larkspur Lane, flat 3, second floor, ring twice.",
        "I've read one and two but not three, is it any good?",
        "Second thoughts, let's do Thursday instead.",
        "In the first place I never said that, and you know it.",
        "Room one is taken, room two is free until four, and room three has no chairs.",
        "We have two kids, one is seven and the other one is ten.",
        "One of my students asked the best question today, and the first thing I thought was, I have no clue.",
        "Point taken. I'll rewrite the second paragraph.",
        "Four of the six plants died, one is fine and one is looking at me funny.",
        "He had two options and he picked neither one.",
        "Meet me at platform two, the first carriage, not the one at the back.",
        "Add one part vinegar to three parts oil, a pinch of salt and one clove of garlic, then shake it.",
        "I ran ten kilometers on Monday, five on Tuesday, and one on Wednesday before my knee gave up.",
        "Number three on the menu is great, number five is way too salty.",
        "The first half was boring. The second half was wild. Go see it.",
        "My blood pressure was 130 over 85 the first time and 121 over 79 the second time.",
        "We need one to two weeks for this, three at the most.",
        "One, maybe two people will show up, so don't cook for ten.",
        "First, thank you for having us over last night, the kids loved it.",
        "You're the one who said two was enough.",
        "The code for the door is one, nine, two, four.",
        "The wifi password is falcon one two three, all lower case.",
        "Step one is admitting you have a problem, haha.",
        "We're at step two of five, so still a while to go.",
        "Chapter one is fine, chapter two needs work, and chapter three doesn't exist yet.",
        "One minute he's laughing, the next he's crying, I can't keep up.",
        "I'll take the first shift, Benedikt takes the second, and Ursuline takes the third.",
        "At one point there were three of them in the kitchen and not one was cooking.",
        "Question one was easy, question two was a trap, and I skipped question three.",
        "They've got one in blue, two in grey and three in that awful green.",
        "The train was late, the first hotel lost our booking, and the second one had a parade outside. Best holiday ever.",
        "Grandpa dodged a bullet, the doctor says it's only a sprain.",
        "One sec. Two minutes max. Three if Hollis calls.",
        "The patient is a 61 year old man with two prior falls, one last week and one in May.",
        "Version one was slow. Version two was fast but ugly. Version three is the one we're shipping.",
        "For the quote, ten square meters at forty five each, plus one day of labor, comes to six hundred and fifty.",
        "On the one hand it's cheap, on the other hand it's two hours away.",
        "Remember when we had exactly one fork and two plates between four people? Good times.",
        "It's a one two punch, first the rent goes up and then the car breaks down.",
        "The kids are in grades one, two and five this year.",
        "Twenty one, twenty two, twenty three, wait, I lost count again.",
        "First base, second base, whatever, I don't understand baseball at all.",
        "Let me know if one or two works better, three is out because of the dentist.",
        "I finally finished the first draft. One chapter left to edit. Two if you count the epilogue.",
        "Three things happened today and I only liked one of them.",
        "Bus 1 goes to the harbor, bus 2 goes to the hospital, and bus 3 never shows up.",
    ]

    static let testersArguments = [
        "I don't think we should move the launch. First, nobody has tested the payment page. Second, half the team is on holiday. Third, the press release isn't even written.",
        "Honestly I'd keep the old logo. One, people know it. Two, it costs nothing. Three, the new one looks like a dentist's.",
        "I can't come on Friday. One, I have no babysitter. Two, I still have this cough. So have fun without me.",
        "The reason I'm against it is simple. First, it's expensive. Second, it doesn't solve the problem. And third, we tried it two years ago and it failed.",
        "You should take the job. One, the pay is better, two, it's closer to home, and three, you hate your boss.",
        "Why did we lose? First, we started too late. Second, we never asked the customer what they wanted. That's really all there is to it.",
        "I'm not angry, I'm just tired. First you cancel, then you don't call, and then you show up with a dog.",
        "Firstly, the contract says thirty days. Secondly, you signed it. So I don't see what there is to discuss.",
        "Dear Mrs. Penhaligon, I would like to object to the fine. First, the sign was covered by a tree. Second, I was parked for less than five minutes. Third, the machine was out of order. Please let me know how to proceed.",
        "Let me explain why the numbers look weird. One, the March data is missing. Two, we switched providers in April. So anything before May is basically a guess.",
        "No, because first of all it's my car, and second of all you don't have a license.",
        "I think the film fails for two reasons. The first is the script. The second is that nobody in it seems to like each other.",
        "My view on the merger. First, their customers overlap with ours. Second, their software is older than my daughter. Third, the founder wants to stay on as boss, and that never works.",
        "Here's the thing. One, you never asked me. Two, I would have said yes.",
        "Why is the sky blue? Well, first, sunlight is made of all the colors. Second, the air scatters blue more than red. That's why you see blue everywhere except at sunset.",
        "I'd vote no. The first reason is the cost, the second reason is the noise, and the third reason is that Barnaby wants it.",
        "Cats are better than dogs. One, they wash themselves. Two, they don't need walks. Three, they judge you in silence.",
        "We should hire Leocadia. First, she knows the industry. Second, everyone who interviewed her liked her. Third, she can start on Monday. I'll call her tonight unless somebody objects.",
        "Okay two things. One, the invoice was wrong. Two, nobody noticed for six months, which is worse.",
        "I disagree with the reviewer. First, the sample size is stated on page three. Second, we did control for age. I suggest we say so politely and move on.",
        "You can't blame the weather. One, the forecast was clear. Two, we had tents. The truth is we sold too few tickets.",
        "What annoys me is, one, that you lied, and two, that you lied badly.",
        "First, let me say that I respect what you've built. Second, I still think it's the wrong direction, and here's why. The market has changed and we haven't.",
        "The doctor said no running for now. First because of the knee, second because of my heart rate. So I'm swimming.",
        "We can't use the old bridge. One, it's closed to trucks. Two, the detour is only ten minutes longer. Tell the drivers tonight.",
        "My opinion on homework is that, first, it eats up family time, and second, the kids who need help at home don't have it.",
        "The theory has two flaws. First, it assumes prices never change. Second, it ignores anyone who rents. Both were pointed out back in 1987 by people much smarter than me.",
        "I told the council the same thing. First, children cross there every morning. Second, cars come round that corner at fifty. Third, somebody is going to get hurt, and then it will be too late.",
        "I believe you, but the others won't. One, there's no receipt. Two, you were seen at the pub. Three, your story keeps changing.",
        "The bug isn't in the app. First, it only happens on one network. Second, it goes away with a cable. Third, the router is ancient. I'd swap the router and see.",
        "If you ask me, the team played badly for two reasons. One, nobody was talking. Two, the coach changed the lineup at the last minute. The referee had nothing to do with it.",
        "Why you should back up your photos. Phones get stolen. Phones break. And, number three, you will delete the wrong album one day, trust me.",
        "The proposal is weak. 1. It has no budget. 2. It has no timeline. 3. It was clearly written the night before.",
        "Let's not paint it black. One, it shows dust, two, it gets hot, three, my mother will cry.",
        "There are really only three ways this ends. Either he pays, or we sue, or we let it go, and I vote for number one.",
        "I know you like the second flat, but think about it. First, there's no lift. Second, your mother can't do stairs. Third, the school is on the other side of town. Can we look at the first one again?",
        "Vaccinate the herd now. One, the outbreak is two valleys over. Two, the vet is here on Wednesday anyway. Waiting saves us nothing.",
        "Sorry but no. First, it's a school night. Second, you still owe me an essay. Third, I know what happened at Valentina's last party.",
        "The way I see it, first we lost trust, second we lost customers, and third we lost the good people. In that order.",
    ]

    static let nearOrdinary = [
        "Give number one a try and number two a miss.",
        "I like number one the most and number two the least.",
        "Send number one a reminder and number two an invoice.",
        "I'd pick number one today and number two tomorrow.",
        "Try number one first and number two later.",
        "He is number one, she is number two, and nobody cares.",
        "You're number one, he's number two, that's just how it is.",
        "Press number one, wait for the tone, then press number two, and hang up.",
        "Take number one, leave number two, and burn number three.",
        "Room number one, two beds. Room number two, a sofa.",
        "House number one is red, house number two is blue, and house number three is a ruin.",
        "The winner is number one, the runner up is number two, congratulations to both.",
        "We ordered number one twice and number two once.",
        "Swap number one and number two, then number three can stay.",
        "Is number one the good one and number two the bad one?",
        "Between number one and number two, I'd take number two.",
        "My number one, two and three picks are all gone.",
        "She sat in seat number one, a window seat, and I sat in seat number two, an aisle seat.",
        "I sold number one last week, number two yesterday, and number three this morning.",
        "Priority number one is sleep, priority number two is food.",
        "Enemy number one, the raccoon, came back. Enemy number two, the squirrel, watched.",
        "We'll be there at one, bring the drinks, two, or three at the latest.",
        "Of my three goals, one, the marathon, is done, two, the book, is not, and three, the move, is pending.",
        "Out of the lamps, one, the brass one, works, two, the glass ones, don't.",
        "I'll have one, she'll have two, he'll have three, and that's the bottle gone.",
        "Take one, leave two, burn three.",
        "I had one, Bram had two, Nell had three.",
        "He scored one, missed two, and saved three.",
        "On my count, one, two, three, push.",
        "Count with me, one, two, three, four, very good.",
        "I need one, two if you can spare them, three would be a dream.",
        "Give me one, please, two at most, three is too many.",
        "At one, lunch, at two, a walk, at three, a nap.",
        "In game one, a draw, in game two, a loss, in game three, a miracle.",
        "Lap one, slow, lap two, slower, lap three, I walked.",
        "Set one, six four. Set two, four six. Set three, seven five.",
        "Page one, a map. Page two, a poem. Page three, a stain.",
        "Day one, rain. Day two, more rain. Day three, a flood.",
        "Take one, quiet please. Take two, quiet please. Take three, that's lunch.",
        "Ages one, three and five, all girls.",
        "You get one, maybe two, three if she's in a good mood.",
        "Only one, honestly, two, tops, three, never.",
        "It went from one, to two, to three in a week.",
        "One in the morning, two in the afternoon, three at night, says the label.",
        "One left, two right, three straight on, and you're there.",
        "One for me, two for you, three for the dog.",
        "One is plenty, two is a party, three is a crowd.",
        "One went home, two stayed, three got lost.",
        "One by one, two by two, they all came in.",
        "I'd say one, the market is tired, two, the buyers are gone, three, we wait.",
        "The reason is, one, we were late, two, we were lost, three, we had no map.",
        "My theory. One, he forgot. Two, he lied about it. Three, he hoped nobody would ask.",
        "Sad story. One, their dog died. Two, their boiler froze. Three, their car vanished.",
        "Our summer. One, the tent flooded. Two, a goat ate the map. Three, everybody laughed about it later.",
        "The trouble with boats. One, they leak. Two, they rust. Three, they cost more each year.",
        "Life with twins. One, nobody sleeps. Two, somebody always cries. Three, you love it anyway.",
        "First, I woke up late. Next, I missed the bus. Finally, I gave up and went back to bed.",
        "First, the lights flicker. Next, the fan stops. Finally, the whole thing shuts down.",
        "To be honest, first, I panicked. Next, I called my sister. Finally, I calmed down.",
        "To my surprise, first, he smiled. Next, he paid the bill. Finally, he left a tip.",
        "First we ate. Next, we danced. Finally, the police came.",
        "First, my dad. Next, my uncle. Finally, me.",
        "To start with, the food was cold. Next, the waiter vanished. Finally, they charged us twice.",
        "Next, I'd like to talk about the budget. Finally, a word about parking.",
        "How to lose a friend? First, he borrowed money. Next, he moved away. Finally, he forgot my name.",
        "Too many bullet point slides, not enough bullet point answers.",
        "I'd like bullet point notes, please, not bullet point novels.",
        "That's a good bullet point, and that's a bad bullet point, and I can't say why.",
        "Remove bullet point four and add bullet point five.",
        "The best part is bullet point two, the worst part is bullet point six.",
        "Your slide needs a bullet point about rent and a bullet point about heating.",
        "He read every bullet point, one by one, two times.",
        "Two things. One, the dog is fine. Two, the sofa is not.",
        "Two problems. One, we have no key. Two, nobody answers the bell.",
        "Okay so two things. One, your mother called. Two, she knows.",
        "Just two things. First, I'm proud of you. Second, you still owe me ten euros.",
        "Two issues. First, the login page is down. Second, nobody told support.",
        "I fixed number one a week ago and number two yesterday.",
        "I painted number one a while back, number two last week, and number three just now.",
        "I have 1. He has 2. She has 3. That's six.",
        "The score in set 1. was close, in set 2. it wasn't, in set 3. they quit.",
        "We saw one chasing the dog, two chasing a cat, and three chasing their tails.",
        "We have three dogs, one chewing the sofa, two barking at the door, three asleep.",
        "Oh one more thing, two of the lamps are out.",
        "Oh, one, two, I lost count.",
        "Go to the store and get one, milk, two, eggs.",
        "First, wash the rice. Next, boil it. Last, let it rest.",
        "To be fair, first, we were late. Next, we were lost. Finally, we were rude.",
        "Room number one, room number two, and room number three are free.",
        "Two problems. One, the pump is loud. Two, the hose leaks.",
    ]

    private func laidOut(_ said: String) -> String? {
        SpokenLists.laidOut(ShapedText(heard: said), mode: .dictate, locale: Locales.english)?.text
    }

    @Test(
        "numbers that are not marks, and counted statements nobody asked to list, stay as said",
        arguments: testersOrdinary + testersArguments + nearOrdinary)
    func leavesAlone(said: String) {
        #expect(laidOut(said) == nil)
    }

    @Test(
        "number one and number two are a list wherever they stand",
        arguments: [
            (
                "Could you grab me number one a stapler number two a box of envelopes number three some blue ink cartridges",
                "Could you grab me:\n1. A stapler\n2. A box of envelopes\n3. Some blue ink cartridges"
            ),
            (
                "The plan for the essay is, number one, introduction, number two, the history of the canal, number three, the strike of 1911, number four, conclusion.",
                "The plan for the essay is:\n1. Introduction\n2. The history of the canal\n3. The strike of 1911\n4. Conclusion"
            ),
            (
                "Could you bring number one a torch number two some rope",
                "Could you bring:\n1. A torch\n2. Some rope"
            ),
            (
                "The agreement covers number one, parking, number two, storage.",
                "The agreement covers:\n1. Parking\n2. Storage"
            ),
            (
                "Go get number one, milk, number two, eggs.",
                "Go get:\n1. Milk\n2. Eggs"
            ),
            (
                "Two problems. Number one, the pump is loud. Number two, the hose leaks.",
                "Two problems:\n1. The pump is loud.\n2. The hose leaks."
            ),
        ])
    func numberOneAnywhere(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "number one and number two are a list for statements too",
        arguments: [
            (
                "Look, there are two problems with your plan. Number one, we can't afford it. Number two, Casimir will never agree to it.",
                "Look, there are two problems with your plan:\n1. We can't afford it.\n2. Casimir will never agree to it."
            ),
            (
                "Listen, number one, I never promised that. Number two, even if I had, it was ten years ago. So let it go.",
                "Listen:\n1. I never promised that.\n2. Even if I had, it was ten years ago.\nSo let it go."
            ),
            (
                "Honestly number one it's late and number two I'm tired",
                "Honestly:\n1. It's late\n2. I'm tired"
            ),
            (
                "I said no, number one, because it's illegal, and number two, because it's stupid.",
                "I said no:\n1. Because it's illegal\n2. Because it's stupid"
            ),
            (
                "Trust me, number one, she already knows, and number two, she doesn't mind.",
                "Trust me:\n1. She already knows\n2. She doesn't mind"
            ),
            (
                "Number one, I didn't break it, and number two, it was already broken.",
                "1. I didn't break it\n2. It was already broken"
            ),
            (
                "My brother is, number one, a liar, and number two, a thief.",
                "My brother is:\n1. A liar\n2. A thief"
            ),
            (
                "Because, number one, I'm tired. Number two, I'm broke. That's why.",
                "Because:\n1. I'm tired.\n2. I'm broke.\nThat's why."
            ),
            (
                "I can't come because, number one, the car is dead, and number two, so is my phone.",
                "I can't come because:\n1. The car is dead\n2. So is my phone"
            ),
            (
                "We can't use that venue because number one it's too small and number two they don't allow music after ten.",
                "We can't use that venue because:\n1. It's too small\n2. They don't allow music after ten"
            ),
            (
                "Here's the thing, number one, you didn't ask, number two, you knew I'd say no, and number three, you did it anyway.",
                "Here's the thing:\n1. You didn't ask\n2. You knew I'd say no\n3. You did it anyway"
            ),
            (
                "So the case for remote work is, number one, people save the commute, number two, we can hire anywhere, number three, the office lease is up in May. The case against is mostly habit.",
                "So the case for remote work is:\n1. People save the commute\n2. We can hire anywhere\n3. The office lease is up in May\nThe case against is mostly habit."
            ),
        ])
    func numberOneBeforeStatements(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "three things or to-dos that count up from one are a list after any words",
        arguments: [
            (
                "I need to go to the store and get one, milk, two, eggs, three, sourdough bread, four, butter.",
                "I need to go to the store and get:\n1. Milk\n2. Eggs\n3. Sourdough bread\n4. Butter"
            ),
            (
                "My to dos for tomorrow are one finish the budget sheet two email Priscilla about the venue three book the van",
                "My to dos for tomorrow are:\n1. Finish the budget sheet\n2. Email Priscilla about the venue\n3. Book the van"
            ),
            (
                "Ok so today I want to 1 clean the garage 2 return the ladder to Fitzgerald 3 fix the squeaky door.",
                "Ok so today I want to:\n1. Clean the garage\n2. Return the ladder to Fitzgerald\n3. Fix the squeaky door"
            ),
            (
                "For Sunday's menu I'm thinking one, tomato soup, two, roast chicken with potatoes, three, lemon tart. Does anybody have allergies?",
                "For Sunday's menu I'm thinking:\n1. Tomato soup\n2. Roast chicken with potatoes\n3. Lemon tart\nDoes anybody have allergies?"
            ),
            (
                "Please order one, two boxes of nitrile gloves, two, one box of masks, three, five bottles of hand sanitizer.",
                "Please order:\n1. Two boxes of nitrile gloves\n2. One box of masks\n3. Five bottles of hand sanitizer"
            ),
            (
                "Treatment plan. 1, physiotherapy twice a week. 2, heat pack in the evening. 3, review in six weeks.",
                "Treatment plan:\n1. Physiotherapy twice a week.\n2. Heat pack in the evening.\n3. Review in six weeks."
            ),
            (
                "Okay so the list is, um, one, batteries, two, light bulbs, three, uh, a mop.",
                "Okay so the list is, um:\n1. Batteries\n2. Light bulbs\n3. Uh, a mop"
            ),
            (
                "Thanks for signing up to volunteer. On the day, please, one, arrive by nine, two, wear closed shoes, three, check in with Marguerite at the blue tent. Lunch is on us.",
                "Thanks for signing up to volunteer. On the day, please:\n1. Arrive by nine\n2. Wear closed shoes\n3. Check in with Marguerite at the blue tent\nLunch is on us."
            ),
            (
                "Can you get me one, a new charger, two, some tape, three, a birthday card.",
                "Can you get me:\n1. A new charger\n2. Some tape\n3. A birthday card"
            ),
            (
                "tomorrow I need to one call the garage two pay the deposit three send Kit the photos",
                "tomorrow I need to:\n1. call the garage\n2. pay the deposit\n3. send Kit the photos"
            ),
            (
                "He asked for one, a refund, two, an apology, and three, a new lock.",
                "He asked for:\n1. A refund\n2. An apology\n3. A new lock"
            ),
            (
                "So what's left is one, the paint, two, the shelves, three, the lamp. Then we can move in.",
                "So what's left is:\n1. The paint\n2. The shelves\n3. The lamp\nThen we can move in."
            ),
        ])
    func threeInTheMiddleOfASentence(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "a list keeps an item that is unsure, begins with that, or is a statement among to-dos",
        arguments: [
            (
                "Here's who is coming on Saturday. One, Perpetua. Two, Leif and his wife. Three, the Marchbanks twins. Four, maybe Radomir.",
                "Here's who is coming on Saturday:\n1. Perpetua.\n2. Leif and his wife.\n3. The Marchbanks twins.\n4. Maybe Radomir."
            ),
            (
                "Morning routine for the new puppy sitter. One, let Biscuit out at seven. Two, half a cup of kibble. Three, the small white pill goes in the peanut butter. Four, a walk around the block. Her vet's number is on the fridge.",
                "Morning routine for the new puppy sitter:\n1. Let Biscuit out at seven.\n2. Half a cup of kibble.\n3. The small white pill goes in the peanut butter.\n4. A walk around the block.\nHer vet's number is on the fridge."
            ),
            (
                "Hey can you do me a favor and check three things before the demo. One, that the projector works. Two, that the wifi password is on the board. Three, that nobody booked the room over us. You're a star.",
                "Hey can you do me a favor and check three things before the demo.\n1. That the projector works.\n2. That the wifi password is on the board.\n3. That nobody booked the room over us.\nYou're a star."
            ),
            (
                "I'm making a list for the movers. One, the piano goes last. Two, the boxes marked red are fragile. Three, the bed frame stays here. They come at eight so be up by seven.",
                "I'm making a list for the movers:\n1. The piano goes last.\n2. The boxes marked red are fragile.\n3. The bed frame stays here.\nThey come at eight so be up by seven."
            ),
            (
                "Who sits where. One, Fenna. Two, Kit and his dad. Three, perhaps Hollis.",
                "Who sits where:\n1. Fenna.\n2. Kit and his dad.\n3. Perhaps Hollis."
            ),
            (
                "Three things. One, the dog is fine. Two, the sofa is not. Three, buy a new sofa.",
                "Three things:\n1. The dog is fine.\n2. The sofa is not.\n3. Buy a new sofa."
            ),
        ])
    func itemsOfEveryKind(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "bullet point is a mark in the middle of a sentence",
        arguments: [
            (
                "The pros are bullet point it's quiet bullet point it has a balcony bullet point the rent includes heating",
                "The pros are:\n- It's quiet\n- It has a balcony\n- The rent includes heating"
            ),
            (
                "Please send me bullet point the lease bullet point the floor plan",
                "Please send me:\n- The lease\n- The floor plan"
            ),
            (
                "We're out of bullet point, soap, bullet point, paper towels, bullet point, tea.",
                "We're out of:\n- Soap\n- Paper towels\n- Tea"
            ),
        ])
    func bulletPointAnywhere(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "finally right after the last bullet is the last item",
        arguments: [
            (
                "Outline for the pitch. Bullet point, everyone hates expense reports. Next bullet, ours take ten seconds. Next bullet, we already have thirty paying customers. Finally, we are asking for two hundred thousand.",
                "Outline for the pitch:\n- Everyone hates expense reports.\n- Ours take ten seconds.\n- We already have thirty paying customers.\n- We are asking for two hundred thousand."
            ),
            (
                "Wins this week. Bullet, the site is faster. Bullet, support is caught up. Finally, we signed the Larch deal.",
                "Wins this week.\n- The site is faster.\n- Support is caught up.\n- We signed the Larch deal."
            ),
            (
                "Packing. Bullet, tents. Bullet, lamps. Finally, a rope.",
                "Packing:\n- Tents.\n- Lamps.\n- A rope."
            ),
        ])
    func finallyIsTheLastBullet(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "first, next and finally are a list of steps when the words before them say so",
        arguments: [
            (
                "To assemble the crib, first, lay out all the panels. Next, attach the long rail with the short bolts. Finally, tighten everything with the hex key.",
                "To assemble the crib:\n1. Lay out all the panels.\n2. Attach the long rail with the short bolts.\n3. Tighten everything with the hex key."
            ),
            (
                "To clean the filter, first, switch off the pump. Next, take out the basket. Finally, rinse it under the tap.",
                "To clean the filter:\n1. Switch off the pump.\n2. Take out the basket.\n3. Rinse it under the tap."
            ),
            (
                "How to descale the kettle. First, fill it halfway. Next, add the vinegar. Then, turn it on. Finally, empty it and rinse it well.",
                "How to descale the kettle:\n1. Fill it halfway.\n2. Add the vinegar.\n3. Turn it on.\n4. Empty it and rinse it well."
            ),
            (
                "To cook rice, first, wash it. Next, boil it. Last, let it rest.",
                "To cook rice:\n1. Wash it.\n2. Boil it.\n3. Let it rest."
            ),
        ])
    func firstNextFinally(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }
}
