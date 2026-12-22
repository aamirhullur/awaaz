import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D149
@Suite struct SpokenListPhrasesTests {
    static let testersOrdinary = [
        "Take one tablet in the morning and two at night, with food.",
        "She's had two doses of the vaccine and the third one is in March.",
        "Give him five mils every four hours, no more than four times a day.",
        "The doctor said one in the morning, one at lunch, and two before bed.",
        "We won three two in extra time, can you believe it?",
        "They were up two nil, then it went two one, two two, and we lost three two.",
        "First set six four, second set three six, third set went to a tie break.",
        "It was one all at half time and then Bastian scored two in ten minutes.",
        "Take the first left, then the second right, and it's the third house on the corner with a red door.",
        "Go past two roundabouts, at the third take exit one, and park behind the bakery.",
        "Turn left at the lights, go about one mile, then two blocks east.",
        "My number is five five five, zero one two three, call me after six.",
        "The code for the gate is one, two, three, four, then the hash key.",
        "It's oh seven nine, one one two, three four four, extension two.",
        "The flight is BT 1 2 3 from gate 4, boarding at 1.",
        "The reference is one, two, seven, nine, and the postcode is on the letter.",
        "First we missed the train, then the second one was cancelled, and by the third we just laughed.",
        "When I was one my parents moved, and when I was two they moved again.",
        "The first time I met Gideon he spilled coffee on me. The second time he brought me a new shirt.",
        "One day we walked to the lighthouse, and two hours later it started pouring.",
        "One moment he was fine, the next he was on the floor, and it took two of us to lift him.",
        "One of the two keys is bent, so try the other one first.",
        "Only one of the three printers works and nobody knows which one.",
        "Pick one or two, I really don't mind.",
        "One is blue, two are green, and the last one is missing.",
        "The first of May doesn't work, what about the second or third of June?",
        "Let's meet on the second, if not then the third, but not before ten.",
        "Due dates are March first, April second and May third.",
        "Between one and two on Tuesday works, or first thing Wednesday.",
        "First I fry the onions, then I add one tin of tomatoes and two cloves of garlic, and let it cook for an hour.",
        "You need one onion, two carrots and three sticks of celery, chopped small.",
        "Mix two eggs with one cup of sugar, add three spoons of flour, and bake at one eighty.",
        "We dodged a bullet there, honestly.",
        "The point is, nobody asked her first.",
        "At this point I'd rather bite the bullet and pay for it.",
        "Good point, and number two on your list was spot on too.",
        "He makes a good point about the first draft, but the second one reads better.",
        "The bullet train takes two hours with one stop.",
        "Can you turn the second bullet point into a heading?",
        "I removed the last bullet point because it repeated the first bullet point.",
        "The bullet points on slide three are too long. Can we cut each bullet to one line?",
        "On the one hand it's cheap, on the other hand it takes two weeks.",
        "Number one fan right here, see you at the show.",
        "He finished number one in his class and number two in the region.",
        "We're number one in Norway, number two in Sweden, and number three in Denmark, which is wild.",
        "Room number one is free until noon, room number two is booked all day.",
        "One more thing, the second monitor needs a cable.",
        "One thing I forgot, can you lock the back door?",
        "First of all, congratulations! I heard about the new job.",
        "First things first, coffee.",
        "Firstly, sorry for the late reply.",
        "Step one is admitting it. I'm still working on that.",
        "Step two took longer than I thought, so I'm only starting step three now.",
        "Chapter one is slow, chapter two picks up, and chapter three is where I cried.",
        "Track one is my favourite. Track two, not so much.",
        "One, two, three, testing, testing.",
        "Testing, one two three, can you hear me?",
        "On three. One, two, three, go!",
        "Count to three with me. One. Two. Three. Good, now breathe out slowly.",
        "Team one plays team two at four, and the winner plays team three.",
        "The kids are one, four and seven, and the oldest just lost her first tooth.",
        "Option two is fine with me, option one is too expensive.",
        "I'd go with number two. Number one looks dated.",
        "My first choice is Porto, my second is Valencia.",
        "Two people quit, one went on leave, and three are sick, so yeah, it's quiet.",
        "The meeting is at one. Two of us will be late. Three if Fabian's train is delayed.",
        "The first of the three reports is done, the second needs numbers from Ottoline.",
        "One by one they left, and by two in the morning it was just me and Casimir.",
        "One for you, two for me, three for the road.",
        "I ordered one large, two mediums and a small, and they sent three larges.",
        "Invoice 1, invoice 2 and invoice 4 are paid. 3 is still open.",
        "He ran the first lap in sixty two, the second in sixty five, and fell apart on the third.",
        "Paragraph two, line three, there's a typo.",
        "She has two kids, one dog and about three hundred plants.",
        "Ten, nine, eight, seven, six, five, four, three, two, one, happy new year!",
        "First floor is the kitchen, second floor is bedrooms, third floor is my office.",
        "We need milk, eggs and bread, nothing fancy.",
        "Round one went to Ilse, round two to me, and round three got cancelled because of rain.",
        "When you call, press one for English, two for Spanish, three to speak to a person.",
        "In the race Solveig came first, I came second, and third was a guy dressed as a banana.",
        "I don't think we should move the launch. First, the ads are already paid for. Second, the press has the date. Third, moving it won't fix the bugs.",
        "Two reasons. One, it's too far, and two, I hate camping.",
        "There are two problems with that. One, we don't have the staff. Two, the permit expires in May.",
        "I love the idea but, one, it's expensive, two, it's late, and three, Rufus will hate it.",
        "First of all, I never agreed to this. Second of all, you didn't even ask. And third, it's my car.",
        "The reason I'm leaving is simple. First, the pay hasn't moved in three years. Second, my manager doesn't talk to me. That's it, really.",
        "Why the bus is better than the car: one, you can read, two, no parking, three, it's cheaper.",
        "Firstly, the data is from a single clinic. Secondly, the follow up was only six weeks. So I wouldn't read too much into it.",
        "I think we should keep the old logo. For one, people recognise it. For another, the new one looks like a bank.",
        "My argument is simple. One, the bridge was never inspected. Two, the city knew. Three, nobody acted until it was in the paper. That's negligence in my book.",
        "Honestly the first problem is trust and the second problem is money.",
        "First, let me say I respect the work. Second, I think the conclusion is wrong, and here's why, the sample is tiny.",
        "The way I see it there are three kinds of managers. The first kind never asks. The second kind asks too much. The third kind asks once and listens.",
        "Let me explain how the deposit works. First you pay a hundred to hold the date. Then, a month before, you pay half. Finally, the rest is due on the day.",
        "It failed for three reasons: first, the glue was cold, second, the wood was damp, and third, I was in a hurry.",
        "I disagree, and for two reasons. First, the survey only went to existing customers, so of course they like it. Second, the question was leading. Can we rerun it before we decide?",
        "Why did the server fall over? First, the disk filled up. Second, the alert went to someone who left in August. Third, the backup job was holding a lock. We've fixed the first two and are working on the third.",
        "One, you're wrong. Two, you know you're wrong. Three, dinner's on you.",
        "Point one, the tenant gave notice in writing. Point two, the agent confirmed it by email. So the deposit has to come back.",
        "In my opinion dogs beat cats. First, they're happy to see you. Second, they get you out of the house. And finally, no dog has ever judged me.",
        "The contract is unclear on two points. First, it doesn't say who insures the goods in transit. Second, it says nothing about delays. I'd ask Leopold to fix both before we sign.",
        "If you ask me, the first mistake was hiring too fast, the second was not writing anything down.",
        "Two things bother me here. One is the tone, the other is the timing.",
        "Look, 1. it's not your fault, and 2. nobody noticed. Go to sleep.",
        "So the theory goes like this. First, prices rise because fuel is expensive. Second, wages follow. Third, prices rise again because of the wages. Economists call it a spiral.",
        "I would not fire him. One, he's honest. Two, the clients adore him. And three, who's going to do the payroll?",
        "There are a couple of reasons I'd wait. One, rates might drop in spring. Two, we haven't sold ours yet. Anyway, talk to Henrike first, she knows the market better than I do.",
        "First, thank you for the honest feedback. Second, I hear you on the deadlines. Third, I'd like a week to come back with a plan.",
        "Reason one is money, reason two is time, and reason three is that I just don't want to.",
        "The jury should remember two facts. One, the door was locked. Two, only the defendant had a key.",
        "Nobody reads the newsletter, and I can prove it. One, the open rate is four percent. Two, I put a typo in the headline and not a single person wrote back. Let's kill it.",
    ]

    static let nearOrdinary = [
        "Hand me number one today and number two tomorrow.",
        "I want number one fixed and number two replaced.",
        "Get number one ready and number two packed.",
        "Paint number one blue and number two green.",
        "Keep number one dry and number two warm.",
        "Bus number one to the station and number two to the zoo.",
        "The old bus number one left and bus number two stayed.",
        "Flight number one leaves at nine and number two leaves at ten.",
        "My mom is number one, my dad number two, my dog number three, sorry guys.",
        "She came in number one, her sister number two, and her brother number three, as always.",
        "He finished number one in his class and number two in the region.",
        "Is it number one or number two?",
        "Number one or number two, it doesn't matter to me.",
        "Number one, or number two, or both?",
        "I liked number one, hated number two, and slept through number three, the long one.",
        "He lives at number one, she lives at number two, and I live at number three, by the park.",
        "Deliver these to number one Elm Street and number two Oak Street.",
        "The number one reason is money and the number two reason is time.",
        "Our number one, the goalkeeper, is hurt, and our number two, the kid, is scared.",
        "Number one on my list is Rome, number two on my list is Oslo.",
        "Number one son called. Number two son didn't.",
        "Number one priority, sleep. Number two priority, food.",
        "Number one broke yesterday and number two is leaking.",
        "Number one works, number two doesn't.",
        "Number one needs paint, number two needs a new door.",
        "We're number one, they're number two, end of story.",
        "I am number one, you are number two, deal with it.",
        "I'd rate number one a nine and number two a six.",
        "Lend number one a hand and number two an ear.",
        "Call number one a liar and number two a fool.",
        "I voted for number one, not for number two.",
        "Which is better, number one or number two?",
        "Swap number one, the red one, with number two, the blue one.",
        "Number one and number two are done, number three is next.",
        "Between us, number one, no. Not a chance.",
        "There is only one rule. Number one, no phones.",
        "Take number one home and number two back.",
        "Put number one here and number two there.",
        "Skip to number one, the intro, then back to number two, the ending.",
        "We start with number one, then we do number two, and we stop.",
        "Room number one is free, room number two is not.",
        "Gate number one, the old one, is shut, and gate number two, the new one, is stuck.",
        "Compare bullet point one with bullet point two.",
        "Merge bullet point one and bullet point two.",
        "Bullet point one is too long and bullet point two is too short.",
        "The first bullet point, about pay, is fine. The second bullet point, about leave, is not.",
        "I want bullet point notes and bullet point slides.",
        "We like bullet point lists, not bullet point walls.",
        "Your last bullet point, the one on cost, contradicts your first bullet point, the one on savings.",
        "Turn that into a bullet point, and that into a bullet point, and we're done.",
        "Every slide has a bullet point, a picture, and another bullet point, so it's busy.",
        "Is this a bullet point or is that a bullet point?",
        "Use one bullet point, two at most.",
        "He took a bullet for me, and she took a bullet for him.",
        "Bullet point essays are bad and bullet point speeches are worse.",
        "We got there finally. Number two on the list was closed.",
        "And finally, number one, the best of all, my mother.",
        "Last but not least, number three, honestly.",
        "Also, number two, honestly, was a mess.",
        "Pros and cons. The kit is cheap. The kit is loud.",
        "The pros are clear. The cons are not.",
        "Number five, please come forward. Number six, wait there.",
        "Number two, call Kit. Number three, buy milk.",
        "Number one, breathe. That's all there is to it.",
        "I put number one in the oven and number two in the fridge.",
        "I'd choose number one if it rains and number two if it doesn't.",
        "We played number one, then number two, then we went home.",
        "My dog is number one, my cat is number two, and my husband knows it.",
        "In my book number one is honesty and number two is patience.",
        "The guy from number one waved, and the lady from number two didn't.",
        "They live next to number one, and we live across from number two.",
        "Apartment number one has a balcony. Apartment number two has a garden.",
        "She picked number one because it's green, he picked number two because it's cheap.",
        "Question number one was easy. Question number two was a mess.",
        "Rule number one, don't panic. Rule number two, see rule number one.",
        "Door number one or door number two?",
        "Behind door number one, a goat. Behind door number two, a car.",
        "Your number one fan and your number two fan are both here.",
        "I got number one right and number two wrong on the quiz.",
        "On the test I missed number one, guessed number two, and skipped number three.",
        "He's still number one in my heart, number two is pizza.",
        "Number one hundred was the last ticket they sold.",
        "Number one, as I said, is off the table, and number two is not much better.",
        "Our team was number one last year and number two this year.",
        "Kit was number one, Fenna was number two, and nobody else showed up.",
        "Number one looks good to me, number two I'm not sure about.",
        "There's a number one on the box and a number two on the lid.",
        "I dialed number one, waited, then dialed number two.",
        "He read bullet point one twice and bullet point two not at all.",
        "Please move bullet point three above bullet point two.",
        "My first bullet point is about rent, my second bullet point is about heating.",
        "I need a bullet point for the lease and a bullet point for the keys.",
        "These bullet point slides are boring, and those bullet point handouts are worse.",
        "Bullet point after bullet point, he just kept reading.",
        "What does bullet point four mean, and is bullet point five a joke?",
        "Drop the bullet point, keep the sentence, and move the other bullet point down.",
        "The bullet point version is shorter. The other version has no bullet points at all.",
        "And finally, the last one, that was number two of three.",
        "Next, please. Number four, you're up. Number five, get ready.",
    ]

    private func laidOut(_ said: String) -> String? {
        SpokenLists.laidOut(ShapedText(heard: said), mode: .dictate, locale: Locales.english)?.text
    }

    @Test(
        "a number one or a bullet point that is part of the sentence stays as said",
        arguments: testersOrdinary + nearOrdinary)
    func leavesAlone(said: String) {
        #expect(laidOut(said) == nil)
    }

    // ADR 0008 D153
    @Test(
        "the words that join a mark to the item before go with the mark",
        arguments: [
            (
                "Here's what I need from you before the audit. Number one, the signed lease. Number two, bank statements for the last six months. Number three, a copy of your insurance. And finally, number four, the key to the storage unit.",
                "Here's what I need from you before the audit:\n1. The signed lease.\n2. Bank statements for the last six months.\n3. A copy of your insurance.\n4. The key to the storage unit."
            ),
            (
                "Why I think remote work is fine. Number one, people get more done. Number two, we save on rent. And finally, number three, nobody misses the commute.",
                "Why I think remote work is fine:\n1. People get more done.\n2. We save on rent.\n3. Nobody misses the commute."
            ),
            (
                "Number one, sweep the hall, and then, number two, empty the bins, and lastly, number three, lock up.",
                "1. Sweep the hall\n2. Empty the bins\n3. Lock up"
            ),
            (
                "Number one, sweep the hall. Also, number two, empty the bins. Then number three, lock up.",
                "1. Sweep the hall.\n2. Empty the bins.\n3. Lock up."
            ),
            (
                "Number one, the rent. Next, number two, the lease. And finally. Number three. The keys.",
                "1. The rent.\n2. The lease.\n3. The keys."
            ),
            (
                "Number one, the rent. Number two, the lease. Last but not least, number three, the keys.",
                "1. The rent.\n2. The lease.\n3. The keys."
            ),
            (
                "Number one, it's cheap, but number two, it's ugly.",
                "1. It's cheap\n2. It's ugly"
            ),
            (
                "Step one, boil the water. Step two, add the rice. And finally, step three, let it rest.",
                "1. Boil the water.\n2. Add the rice.\n3. Let it rest."
            ),
            (
                "One, milk. Two, eggs. And finally, three, bread.",
                "1. Milk.\n2. Eggs.\n3. Bread."
            ),
            (
                "Three things. First, milk. Second, eggs. And lastly, third, bread.",
                "Three things:\n1. Milk.\n2. Eggs.\n3. Bread."
            ),
            (
                "Bullet point, milk. Bullet point, eggs. And finally, bullet point, bread.",
                "- Milk.\n- Eggs.\n- Bread."
            ),
            (
                "Bullet, milk. Next bullet, eggs. And then finally, last bullet, bread.",
                "- Milk.\n- Eggs.\n- Bread."
            ),
            (
                "bullet point call the plumber and then bullet point renew the passport and finally bullet point pick up the cake",
                "- call the plumber\n- renew the passport\n- pick up the cake"
            ),
            (
                "Packing. Bullet point, tents. Also, bullet point, lamps. And finally, next bullet, a rope.",
                "Packing:\n- Tents.\n- Lamps.\n- A rope."
            ),
            (
                "Number one, who came last? Number two, tell me who goes next, number three, tell me who comes last, number four, go home.",
                "1. Who came last?\n2. Tell me who goes next.\n3. Tell me who comes last.\n4. Go home."
            ),
            (
                "number one the rent number two the lease last but not least number three the keys",
                "1. the rent\n2. the lease\n3. the keys"
            ),
        ])
    func joiningWordsGoWithTheMark(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "number one and number two are a list whatever the pauses and the items",
        arguments: [
            (
                "The committee should reject the proposal for the following reasons. Number one, it was submitted after the deadline. Number two, the costs are not broken down. Number three, two of the authors have a conflict of interest. I ask that this be recorded in the minutes.",
                "The committee should reject the proposal for the following reasons:\n1. It was submitted after the deadline.\n2. The costs are not broken down.\n3. Two of the authors have a conflict of interest.\nI ask that this be recorded in the minutes."
            ),
            (
                "Reading list for the summer number one The Glass Orchard number two anything by Petra Lund number three that essay collection Yusuf keeps talking about",
                "Reading list for the summer:\n1. The Glass Orchard\n2. Anything by Petra Lund\n3. That essay collection Yusuf keeps talking about"
            ),
            (
                "so for the party we need number one balloons number two candles number three paper plates",
                "so for the party we need:\n1. balloons\n2. candles\n3. paper plates"
            ),
            (
                "We need number one milk number two eggs.",
                "We need:\n1. Milk\n2. Eggs"
            ),
            (
                "What I did today. Number one fixed the login bug. Number two wrote the docs. Number three answered the mail.",
                "What I did today:\n1. Fixed the login bug.\n2. Wrote the docs.\n3. Answered the mail."
            ),
            (
                "My reasons. Number one. It is too far. Number two. Two of us can't drive. Number three. One of us hates boats.",
                "My reasons:\n1. It is too far.\n2. Two of us can't drive.\n3. One of us hates boats."
            ),
            (
                "Number one, two towels. Number two, three times the usual amount of soap. Number three, one hundred napkins.",
                "1. Two towels.\n2. Three times the usual amount of soap.\n3. One hundred napkins."
            ),
            (
                "Number one, I told you so, number two, you never listen.",
                "1. I told you so\n2. You never listen"
            ),
            (
                "I think number one it's too late and number two nobody will come and number three it might rain",
                "I think:\n1. It's too late\n2. Nobody will come\n3. It might rain"
            ),
            (
                "The jury should know number one that the door was locked and number two that only Kit had a key.",
                "The jury should know:\n1. That the door was locked\n2. That only Kit had a key"
            ),
            (
                "Our goals are number one to sleep more number two to eat better",
                "Our goals are:\n1. To sleep more\n2. To eat better"
            ),
            (
                "Number one, plus we'd save money. Number two, percent signs are missing.",
                "1. Plus we'd save money.\n2. Percent signs are missing."
            ),
            (
                "The order is number one, soup, number two, fish, and last, number three, cake.",
                "The order is:\n1. Soup\n2. Fish\n3. Cake"
            ),
            (
                "Number one the crowd shouted. Number two the crowd ignored.",
                "1. The crowd shouted.\n2. The crowd ignored."
            ),
        ])
    func numberPhrasesAlwaysCount(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "bullet points are a list whatever the pauses and the items",
        arguments: [
            (
                "What worries me about the plan: bullet point we only have one supplier, bullet point nobody has tested it below freezing, bullet point Casper is the only one who knows the code.",
                "What worries me about the plan:\n- We only have one supplier\n- Nobody has tested it below freezing\n- Casper is the only one who knows the code"
            ),
            (
                "Bullet point nobody was hurt. Bullet point the pump is broken. Bullet point is there a spare?",
                "- Nobody was hurt.\n- The pump is broken.\n- Is there a spare?"
            ),
            (
                "Status. Bullet point fixed the login. Bullet point wrote the docs. Bullet point Kit is out sick.",
                "Status:\n- Fixed the login.\n- Wrote the docs.\n- Kit is out sick."
            ),
            (
                "We need bullet point milk bullet point eggs bullet point bread",
                "We need:\n- Milk\n- Eggs\n- Bread"
            ),
            (
                "Notes for Fenna. First bullet point the pump. Second bullet point the hose. Third bullet point the bill.",
                "Notes for Fenna:\n- The pump.\n- The hose.\n- The bill."
            ),
            (
                "Bullet point, fix the second bullet point on slide two. Bullet point, call Kit.",
                "- Fix the second bullet point on slide two.\n- Call Kit."
            ),
            (
                "Bullet point, call Kit. He's in the office until five, bullet point, buy milk.",
                "- Call Kit. He's in the office until five\n- Buy milk"
            ),
            (
                "Bullet point one the lamp bullet point two the rug",
                "- The lamp\n- The rug"
            ),
            (
                "My notes bullet point rent is due on Friday bullet point the boiler man comes at nine bullet point Odell has the key",
                "My notes:\n- Rent is due on Friday\n- The boiler man comes at nine\n- Odell has the key"
            ),
            (
                "Bullet point. Rent is due. Bullet point. In June we move. Bullet point. If it rains we wait.",
                "- Rent is due.\n- In June we move.\n- If it rains we wait."
            ),
            (
                "First bullet point the roof leaks second bullet point the drains smell",
                "- The roof leaks\n- The drains smell"
            ),
        ])
    func bulletPointsAlwaysCount(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "a line between two lists is the heading of the second",
        arguments: [
            (
                "Pros of the smaller van. Bullet point, it fits in the garage. Bullet point, it's cheaper to insure. Cons. Bullet point, only three seats. Bullet point, no room for the drum kit.",
                "Pros of the smaller van:\n- It fits in the garage.\n- It's cheaper to insure.\nCons:\n- Only three seats.\n- No room for the drum kit."
            ),
            (
                "Things that went well this sprint. Bullet point, zero rollbacks. Bullet point, the new onboarding flow. Things that went badly. Bullet point, two people out sick. Bullet point, we underestimated the migration.",
                "Things that went well this sprint:\n- Zero rollbacks.\n- The new onboarding flow.\nThings that went badly:\n- Two people out sick.\n- We underestimated the migration."
            ),
            (
                "The pros. Number one, cheap. Number two, close. The cons. Number one, loud. Number two, damp.",
                "The pros:\n1. Cheap.\n2. Close.\nThe cons:\n1. Loud.\n2. Damp."
            ),
            (
                "What went well. Number one, we shipped search. Number two, nobody worked late. What didn't go well. Number one, the server died twice. Number two, we forgot the demo.",
                "What went well:\n1. We shipped search.\n2. Nobody worked late.\nWhat didn't go well:\n1. The server died twice.\n2. We forgot the demo."
            ),
            (
                "Questions. Bullet point, who pays? Bullet point, who drives? Next steps. Bullet point, book the van. Bullet point, call Odell.",
                "Questions:\n- Who pays?\n- Who drives?\nNext steps:\n- Book the van.\n- Call Odell."
            ),
            (
                "Allergies. Bullet point, Jonas, no shellfish. Severe. Bullet point, Mina, no nuts.",
                "Allergies:\n- Jonas, no shellfish. Severe.\n- Mina, no nuts."
            ),
            (
                "Pros, bullet cheap, bullet quiet. Cons, bullet far, bullet damp.",
                "Pros:\n- Cheap.\n- Quiet.\nCons:\n- Far.\n- Damp."
            ),
            (
                "Pros. Bullet, cheap. Bullet, quiet. Cons. Bullet, far. Bullet, damp.",
                "Pros:\n- Cheap.\n- Quiet.\nCons:\n- Far.\n- Damp."
            ),
            (
                "Numbered list. Number one, milk. Number two, eggs. For the shed. Number one, nails. Number two, glue.",
                "1. Milk.\n2. Eggs.\nFor the shed:\n1. Nails.\n2. Glue."
            ),
        ])
    func secondListHasItsOwnHeading(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }
}
