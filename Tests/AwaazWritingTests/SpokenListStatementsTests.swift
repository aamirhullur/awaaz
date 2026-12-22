import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

// ADR 0008 D149
@Suite struct SpokenListStatementsTests {
    static let testersOrdinary = [
        "Take one tablet in the morning and two at night for the first three days, then one a day until the bottle is empty.",
        "We lost two to one but honestly the first half was the best we've played all season.",
        "Go past the first light, turn left at the second, and it's the third house on the right with the green door.",
        "My number is five five five, one two three, four nine eight seven. Call after three.",
        "One of the two keys works on the shed, I just can't remember which one.",
        "The first time I met Harlan he was up a ladder. The second time he was under a car. The third time we got married.",
        "Cook the onions first, then add two cloves of garlic, one can of tomatoes, and a pinch of sugar, and let it go for twenty minutes.",
        "That's a good point. I hadn't thought about the parking.",
        "The bullet train gets us from the airport to downtown in one hour and ten minutes.",
        "One, two, three, testing, is this thing on?",
        "On the count of three we all yell surprise. One, two, three!",
        "She came in second in the hundred meters and first in the long jump.",
        "The bus leaves at one, the museum opens at two, and dinner is at seven.",
        "Can you get me one or two of those little screwdrivers, the number two Phillips?",
        "At this point I think we bite the bullet and replace the whole furnace.",
        "The meeting is on the first, the deadline is on the second, and the party is on the third.",
        "I have one brother, two sisters, and about three hundred cousins.",
        "First of all, congratulations! Second, when do we get to meet her?",
        "Chapter one is fine. Chapter two drags. Chapter three made me cry on the train.",
        "The score was three two after ninety minutes, then four three in extra time.",
        "Room one is free until noon, room two has the projector, and room three is being painted.",
        "Give him 5 milliliters at eight, then another 5 at two, and call the clinic if the fever is over 102.",
        "We're number one! I can't believe it, number one out of forty schools.",
        "No one told me there were two entrances, so I stood at the wrong one for half an hour.",
        "The address is 1 Mill Lane, apartment 2, and the code for the gate is 3 1 4 7.",
        "One day you'll laugh about this. Two days from now, maybe not.",
        "The first week was awful, the second was okay, and by the third I didn't want to leave.",
        "Her point was that the second draft was better than the first.",
        "Twenty one, twenty two, twenty three, okay we have twenty three chairs, we need one more.",
        "Press one for billing, press two for technical support, or stay on the line.",
        "I'll be there in two, just parking. Grab me one of those almond things.",
        "Line one is delayed, line two is running fine, so take line two and change at Harbor Square.",
        "It takes two to tango and only one to ruin a party.",
        "He had one job. One! And he forgot the rings.",
        "The sheriff pulled one bullet out of the fence and said the second one was somewhere in the barn.",
        "Take the second exit at the roundabout, then the first left, and you'll see a bakery. We're two doors down.",
        "Finally! I've been waiting for that email for two weeks.",
        "On March first we signed, on March second they called to renegotiate, and on March third I stopped answering.",
        "If I had to pick one, I'd pick the blue. Two, the blue and the grey. Three, I'd just take the whole rack.",
        "Player one picks a card, player two guesses, and then you swap.",
        "Version one shipped without sound, version two had sound but no volume control, and version three finally got it right.",
        "There were three of us in the car. One was asleep, one was singing, and one was me, trying to read the map.",
        "Put the first coat on thin, wait two hours, then do the second coat. You probably won't need a third.",
        "I'd rate it a one for service, a two for the food, and a ten for the view.",
        "Section two, paragraph one says the tenant pays for water, so it's on them.",
        "Okay so one more thing, the second box is fragile, so please carry that one first.",
        "Two teas, one coffee, and one of those lemon things, please.",
        "It was one thing after another today. First the car, then the dentist, then the dog got out.",
        "The steps go one, two, three, turn, one, two, three, back, and you keep your left hand on her shoulder.",
        "At one the nurse came by, at two the doctor, at three nobody, and at four they sent me home.",
    ]

    static let testersArguments = [
        "I don't think we should move because, one, the rent is higher, and two, I'd lose my garden.",
        "Look, first of all he was late, second he didn't apologize, and third he ate my sandwich.",
        "I'm against the merger for three reasons. One, their books are a mess. Two, we'd lose half our senior people. Three, nobody has explained what we get out of it.",
        "We can't use that venue because number one it's too small and number two they don't allow music after ten.",
        "Honestly, one, it's expensive, two, it's ugly, and three, it doesn't even fit in the hallway, so no.",
        "There are two problems with that. One, we don't have the budget. Two, Philippa already said no.",
        "The reason I keep bringing it up is, first, it's a safety issue, and second, we promised the families we'd fix it.",
        "His story falls apart on two points. First, he says he was home at nine. Second, his card was used at the station at nine fifteen. Both cannot be true.",
        "Why am I voting for her? One, she answers her phone. Two, she fixed the bridge. That's it, that's the whole argument.",
        "My argument is simple. First, kids learn by touching things. Second, screens take that away. So no, I don't want tablets in kindergarten.",
        "You can't just fire him because, a, he has a contract, and b, he's the only one who knows the old system.",
        "I love him, but one, he's never on time, two, he never calls, and three, my sister can't stand him.",
        "Let me explain why the bread didn't rise. One, your yeast was old. Two, the kitchen was cold. Three, you didn't wait long enough. Try again tomorrow and it'll be fine.",
        "It's the wrong trade for us. He's thirty four, that's one. He's coming off a knee injury, that's two. And number three, he wants four years.",
        "The first reason is cost, the second is time, and the third is that I simply don't want to.",
        "Here's the thing, number one, you didn't ask, number two, you knew I'd say no, and number three, you did it anyway.",
        "I recommend we go with the smaller vendor. First, their support team answers within an hour. Second, the contract is month to month. Third, their price is fixed until 2028. I can walk you through the numbers on Thursday.",
        "We should postpone. One, half the team is sick. Two, the client hasn't signed. I'll tell them this afternoon.",
        "So the way I see it there are two kinds of customers, one, the ones who read the manual, and two, the ones who call me at dinner.",
        "Okay so why did the app crash? First the phone lost signal, then the retry kicked in, and second, we had no limit on retries, so it ate all the memory.",
        "I have two objections, Your Honor. One, the question was already answered. Two, it calls for speculation.",
        "I trust Ingrid because one she's been here twenty years and two she's never once lied to me",
        "No, and I'll tell you why. One, it's illegal. Two, it's stupid. Three, it's my truck.",
        "The study has limits. First, the sample was small. Second, everyone lived in the same town. Third, we relied on memory. These limits should be kept in mind when reading the results.",
        "I'm not mad, I just think, first, you should have called, and second, you should have said sorry before today.",
        "Option one, we rent the hall for the full day. Option two, we split it with the choir. I'd go with option two because it's half the price.",
        "The way a heat pump works is, one, it pulls warmth from outside, two, it squeezes it, and three, it blows it into your house.",
        "My point is that one bad review doesn't matter, two is a pattern, and three means we have a problem in the kitchen.",
        "If you ask me the goalie is the problem. One, he's slow off his line, two, he can't kick, and that's before we talk about his attitude.",
        "I'd keep the old logo. People know it, for one. And two, changing every sign in forty stores costs a fortune.",
        "She said there were two conditions, one, that we finish before Easter, and two, that nobody touches the piano.",
        "First, I want to say thank you. Second, I want to say that what happened on Friday can't happen again. We're better than that.",
        "So the case for remote work is, number one, people save the commute, number two, we can hire anywhere, number three, the office lease is up in May. The case against is mostly habit.",
        "I said no for two reasons, first because it was late and second because you were driving.",
        "Point one, nobody asked for this feature. Point two, the people who did ask wanted something else. So can we please stop?",
        "The therapist gave me a good way to think about it. First you notice the feeling. Second you name it. Third you let it sit there. It sounds silly but it works.",
        "My proposal rests on three facts. First, the river floods every spring. Second, the wall was built in 1962. Third, the pumps are older than the wall. We cannot wait another year.",
        "Guys, one, stop replying all, two, stop replying all, and three, I mean it.",
        "The dog can't come because one my brother is allergic two the hotel says no pets and three he barks at elevators",
        "I believe in this town. One, because my grandparents built half of it. Two, because people here show up. And three, because I've seen what happens when we work together.",
        "There's a simple reason I don't eat there. Two, actually. The first is the smell. The second is that my cousin works in that kitchen.",
        "If we cut the night bus, one, the cleaners can't get home, two, the hospital loses its evening staff, and for what, forty thousand a year?",
    ]

    static let nearOrdinary = [
        "This town needs a second bridge. One, traffic backs up to the church every morning. Two, ambulances lose ten minutes.",
        "Cancel the picnic. One, rain starts at noon. Two, half the guests dropped out.",
        "The coach should go. One, the team stopped running. Two, attendance fell by a third.",
        "I don't buy his excuse. First, trains run every ten minutes. Second, his phone works fine.",
        "The landlord is wrong. One, the lease says sixty days. Two, the heating broke in October.",
        "Two things bother me about the plan. One, the money runs out in March. Two, nobody wants to say it.",
        "Skip the ferry. One, tickets cost a fortune. Two, the crossing takes four hours.",
        "I like the smaller venue. First, the sound carries better. Second, parking comes free.",
        "Our bread is better. One, the flour comes from down the road. Two, the oven runs all night.",
        "The bill is a mistake. One, the meter froze in January. Two, the house stood empty.",
        "Here's why the garden failed. One, slugs ate the lettuce. Two, the hose leaked for a week.",
        "That song deserved to win. One, the chorus sticks. Two, the crowd sang along.",
        "Let me tell you what happened. One, the lights went out. Two, the dog barked. Three, somebody screamed.",
        "It was a bad idea. First, the paint never dried. Second, the colour looked awful in daylight.",
        "Winter tires matter. One, summer rubber hardens in the cold. Two, the hill road gets icy.",
        "I have two complaints. One, the soup came cold. Two, the waiter shouted at my mother.",
        "We lost for two reasons. One, the keeper froze. Two, their winger ran past everyone.",
        "Bad idea. One, it's raining. Two, we have no car.",
        "Absolutely not. One, the ladder wobbles. Two, you hate heights.",
        "Great movie. One, the cast was perfect. Two, the ending surprised me.",
        "Terrible plan. One, the bridge is closed. Two, Hollis can't swim.",
        "Look at the facts. One, he had a key. Two, he left at nine.",
        "Here's the thing. One, you're late. Two, you never called.",
        "Here's why. One, it's cheap. Two, it's close.",
        "Here's what I think. One, the park is too small. Two, the lake is too far.",
        "I don't like this plan. One, it's slow. Two, it costs too much.",
        "My plan failed. One, nobody came. Two, it rained.",
        "The rules are unfair. One, they only apply to us. Two, nobody voted on them.",
        "There are two kinds of neighbours, one, the ones who wave, and two, the ones who measure the hedge.",
        "There were two rules, one, that we stay off the ice, and two, that somebody always carries a phone.",
        "You asked why I quit. One, my boss lied to me. Two, my boss lied to everybody else.",
        "We should sell. One, the market peaked. Two, my knees hate the stairs.",
        "The answer is no. One, that road floods. Two, the insurance lapsed.",
        "I trust her. One, because she kept her word. Two, because she had every reason not to.",
        "He deserves the job. First, clients ask for him. Second, he trained half the staff.",
        "Think about it. One, the shop closes at five. Two, the bus stops at six.",
        "Don't blame the software. One, somebody pulled the plug. Two, the backup ran fine.",
        "We can't open on Monday. One, the permit is stuck. Two, the floor is wet.",
        "First, I want to thank my parents. Second, I want to say that this was never my idea.",
        "First, the good news is that she's home. Second, the doctors want her to rest.",
        "Smoking kills. One, it hurts your lungs. Two, it hurts everyone around you.",
        "Kids need rest. One, they learn while they sleep. Two, tired kids shout.",
        "Option one, we paint it ourselves. Option two, we pay somebody. I'd go with option one.",
        "Option one, the lake house. Option two, the cabin. Let me know which option you prefer.",
        "There are two options. Option one, stay the night. Option two, drive home in the dark. Option two scares me.",
        "Plan A, we meet at the station. Plan B, we meet at the hotel.",
        "Phase one, the kitchen. Phase two, the bathroom. We're in phase one until May.",
        "We have two rooms left. Room one, a double with a view. Room two, a single by the stairs. I'd take room two.",
        "Door one, a car. Door two, a goat.",
        "Team one, Marlow and Fenna. Team two, Odette and Kit. Team one serves first.",
        "Point one, nobody read the memo. Point two, the memo was wrong anyway.",
        "Point one, the price doubled. Point two, the quality dropped.",
        "The bullet train leaves at nine. The bullet train back leaves at six.",
        "Bullet trains are fast. Bullet trains are also expensive.",
        "The first bullet hit the wall. The second bullet missed.",
        "The first bullet is too long and the last bullet is a repeat.",
        "Bullet casings were found by the door. Bullet fragments were sent to the lab.",
        "Can you turn the bullet points into full sentences? The bullet points read badly.",
        "I bit the bullet and called him. Then I bit the bullet again and apologised.",
        "Move the second bullet up, and delete the last bullet.",
        "Bullet one is too long and bullet two is too short.",
        "Swap bullet one and bullet two, then send it.",
        "He dodged a bullet, she dodged a bullet, we all dodged a bullet.",
        "Bullet proof vests are heavy. Bullet proof glass is heavier.",
        "A bullet, a knife, and a rope were on the table.",
        "The slide has one bullet. The next bullet is mine, so leave room.",
        "We're number one in sales and number two in service.",
        "Bus number one goes to the lake. Bus number two goes to town.",
        "She was number one, he was number two, and I was number three in the queue.",
        "My brother is, number one, a liar, and number two, a thief.",
        "Because, number one, I'm tired. Number two, I'm broke. That's why.",
        "I can't come because, number one, the car is dead, and number two, so is my phone.",
        "First the roof leaked. Second the pump died. I'm moving out.",
        "First the egg, then the flour, then the milk.",
        "On the second try, first the door jammed and then the key snapped.",
        "Mixed feelings, honestly. One, the food was great. Two, the service was awful.",
        "Congratulations. One, you earned it. Two, you waited long enough.",
        "No way. One, it's illegal. Two, it's stupid.",
        "Good question. One, nobody knows. Two, nobody asked before.",
        "Fair enough. One, the timing was bad. Two, I should have called.",
        "How can I say this. One, you were late. Two, you were rude.",
        "Why would I lie? One, there's nothing in it for me. Two, everybody saw it.",
        "What are you afraid of? One, the dog is friendly. Two, the gate is shut.",
        "On the one hand, one, it's cheap, two, it's close, but I still don't want it.",
        "In my opinion, one, the film drags, and two, the music saves it.",
        "For me, one, it was too loud, and two, the food took ages.",
        "At the end of the day, one, people want honesty, and two, people want to be left alone.",
        "My knee hurts, one, the run, and two, the fall.",
        "It was one, two, three and done.",
        "He hit number one, then number two, then number three.",
        "First the good news. Second the bad news.",
        "First the rain. Second the wind. Third the power cut. What a weekend.",
        "First the lights, second the sound, third the doors.",
        "Track number one is slow, number two is fast, number three is just noise.",
        "Player number one serves, player number two waits.",
        "Apartments number one, number two, and number three are empty.",
        "Dial number one for sales, number two for support, number three for billing.",
        "We need number one pencils and number two pencils.",
        "I'm number one, baby. Number two, try harder.",
        "My number one rule is sleep. My number two rule is coffee.",
        "Bullet needs a walk. Bullet needs his pills.",
        "Bullet ran off again. Bullet came back at noon.",
        "Silver bullet, magic bullet, call it what you like.",
        "Bullet wounds, bullet holes, and broken glass everywhere.",
        "Bullet wounds, bullet fragments, and broken glass.",
        "New bullet train routes open in May. The next bullet train leaves at nine.",
        "He took a bullet for me. Next bullet, same story.",
        "Bullet proof doors, bullet proof windows, the lot.",
        "Two people heard it. The bullet, a brass one, was in the wall. The next bullet, the one from the door, was never found.",
        "The first bullet, the one about pay, has a typo. The second bullet, the one about leave, is fine.",
        "Is the second bullet, the long one, still needed? The third bullet, maybe.",
        "Bullet point summaries are fine. Bullet point essays are not.",
        "Same old excuses. One, the train was late. Two, the alarm broke.",
        "Typical Monday. One, the coffee machine died. Two, the lift is stuck.",
        "No excuses. One, you knew. Two, you had time.",
        "Great ideas. One, the mural is cheap. Two, the kids will love it.",
        "Good questions. One, the answer is no. Two, the answer is also no.",
        "Teenagers. One, they sleep till noon. Two, they eat everything.",
        "Neighbours from hell. One, they shout. Two, they park on the lawn.",
        "The changes scare me. One, my desk is gone. Two, my team is gone.",
        "The questions were unfair. One, half of them had no answer. Two, the other half had three.",
        "The list is a mess. One, the names are wrong. Two, the dates are missing.",
        "I never got the agenda. One, my inbox is full. Two, nobody calls me.",
        "Don't touch the list. One, it's not yours. Two, it's not finished.",
        "Your feedback was harsh. One, the kid is nine. Two, he tried.",
        "First, congratulations, and second, good luck.",
        "First, sorry for the late reply. Second, yes to Friday.",
        "One, thanks. Two, no.",
        "One, ouch. Two, rude.",
        "How rude. One, you never called. Two, you never wrote.",
        "What nonsense. One, he was at home. Two, he can't drive.",
        "What a day. One, the car died. Two, the bus never came.",
        "What bothers me is, one, nobody asked, and two, nobody apologised.",
        "Who cares. One, it's over. Two, it was never ours.",
        "Which is fine. One, we have time. Two, we have cake.",
        "The problem with the plan is, one, it's slow, and two, it's dear.",
        "I love lists. One, they calm me down. Two, they fit in a pocket.",
        "Rules are rules. One, he signed it. Two, he read it out loud.",
        "We talked about the goals. One, they are vague. Two, they are late.",
        "That's my list of reasons, and I stand by it. One, he lied. Two, he left.",
        "Let's stop here. One, it's late. Two, the goals keep moving.",
        "Remember what we said. One, nobody drives alone. Two, nobody drives tired.",
        "Trust the process. One, bread needs time. Two, so do you.",
        "The first question is easy, the second question is hard, and the last question is a trap.",
        "First, eggs. Second, milk. Next, I want to talk about Saturday.",
        "First, wash the rice. Next, boil it. Last, let it rest.",
        "You need two people, one, to hold the ladder, and two, to climb it.",
        "He said two words, one, no, and two, never.",
        "Traffic is bad. One, traffic this week is the worst in years. Two, the ring road is shut.",
        "Skip it. One, costs the earth. Two, takes a year.",
        "Bullet, eggs. Bullet, bite the bullet and call her.",
        "Bullet one the laptop, bullet two the camera bag.",
        "Pros. Bullet, cheap. Bullet, quiet. Cons. Bullet, far. Bullet, damp.",
        "Look, I get it, but the numbers don't work. One, rent went up nine percent. Two, foot traffic fell off a cliff after the roadworks started.",
        "The jury should believe Miss Okoro. First, her story never changed. Second, the phone records back her up.",
        "I'd skip the seafood place. One, the kitchen closes early. Two, they add the tip themselves.",
        "People ask me why I still write letters. One, a letter lasts. Two, nobody can forward it to the whole office by accident.",
        "We shouldn't merge this today. One, the tests on main are red. Two, Kit is away and nobody else knows that module.",
        "Honestly the refund makes sense. First, the zip broke on day one. Second, the seller admitted it.",
        "My position hasn't changed, one, the field belongs to the school, and two, the school needs it.",
        "Homework doesn't help young children. One, tired kids don't learn. Two, parents end up doing it.",
        "You want to know what I'd change? One, meetings would end at four. Two, nobody would send email on Sundays.",
        "She made two points, one, that the roof is older than the lease, and two, that nobody told the tenants.",
        "It's not about money. One, he lied about the hours. Two, he asked Fenna to cover for him.",
        "The book has problems. First, the middle sags. Second, every villain talks the same way.",
        "I'm voting yes. One, the library needs a lift. Two, my mum can't do the stairs any more.",
        "There are two reasons to stay. One, the schools are good. Two, your mother lives here.",
        "We have three concerns. First, the timeline slipped twice. Second, the vendor went quiet. Third, legal hasn't seen the draft.",
        "Doctor, two things worry me. One, the headaches come at night. Two, my left hand goes numb.",
        "Here's my problem with the proposal. One, it assumes growth. Two, it ignores the debt.",
        "That's a no from me. One, the font is unreadable. Two, the logo looks like a duck.",
        "Let me be clear. One, nobody is losing their job. Two, nobody is moving to Leeds.",
        "Tell him I said no. One, the car isn't his. Two, he still hasn't paid for the last dent.",
        "Whales are mammals. One, they breathe air. Two, they feed their young milk.",
        "So why did we lose? One, our keeper was injured. Two, theirs wasn't.",
        "I've decided to retire. One, my back hurts. Two, the grandchildren are only small once.",
        "The study doesn't prove much. First, forty people took part. Second, half of them dropped out.",
        "In short, one, the bridge is safe, and two, the paint is ugly.",
        "Option one was cheaper, option two was faster, and we went with neither.",
        "Your options are simple. Option one, you apologise. Option two, you walk home.",
        "Option A, a refund. Option B, store credit. Most people take option B.",
        "Version one, the short one, went to print. Version two, the long one, is on my desk.",
        "The magic bullet doesn't exist. The next bullet point on my slide says exactly that.",
        "Can you make the third bullet bold and drop the last bullet?",
        "Put a bullet before each name, and a bullet before each date.",
        "The bullet missed him by an inch, and the second bullet hit the door.",
        "Kids, one, shoes off, two, hands washed, and three, whoever ate my cake is in trouble.",
        "So there are three options for the fair. Option one, we rent the hall again. Option two, we use the school gym. Option three, we do it outside and pray for no rain.",
        "Option 1, we paint it. Option 2, we leave it as it is. Let me know.",
        "We have three rooms. Room one, two beds. Room two, a sofa. Room three, a desk.",
        "I see three problems. First, nobody owns the calendar. Second, meetings start late. Finally, we never write anything down.",
        "We have two reasons, first, it costs less, second, it is faster, and finally, everybody likes it.",
        "Firstly, the lamp is broken. Secondly, the desk is old. Finally the chair fell apart.",
        "One, the desk is broken. It wobbles. Two, the chair squeaks. It is old. Nobody sits there.",
    ]

    private func laidOut(_ said: String) -> String? {
        SpokenLists.laidOut(ShapedText(heard: said), mode: .dictate, locale: Locales.english)?.text
    }

    @Test(
        "counted statements, named choices and other plain speech stay as said",
        arguments: testersOrdinary + testersArguments + nearOrdinary)
    func leavesAlone(said: String) {
        #expect(laidOut(said) == nil)
    }

    @Test(
        "things and things to do are a list, two are enough",
        arguments: [
            (
                "One, call the bank, two, book the flights.",
                "1. Call the bank\n2. Book the flights"
            ),
            (
                "One, milk. Two, eggs.",
                "1. Milk.\n2. Eggs."
            ),
            (
                "We need two things. One, a ladder. Two, a longer hose.",
                "We need two things:\n1. A ladder.\n2. A longer hose."
            ),
            (
                "Before you leave. One, water the ferns. Two, lock the shed.",
                "Before you leave:\n1. Water the ferns.\n2. Lock the shed."
            ),
            (
                "Bring two things. First, your passport. Second, a printed ticket.",
                "Bring two things:\n1. Your passport.\n2. A printed ticket."
            ),
            (
                "Groceries for tonight. One, tomatoes. Two, basil. Three, that soft cheese Nell likes.",
                "Groceries for tonight:\n1. Tomatoes.\n2. Basil.\n3. That soft cheese Nell likes."
            ),
        ])
    func thingsAndThingsToDo(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "statements are a list when the person asks for one",
        arguments: [
            (
                "Three things we need. One, the van has to be back by six. Two, the keys go to Odette. Three, somebody feeds the cat.",
                "Three things we need:\n1. The van has to be back by six.\n2. The keys go to Odette.\n3. Somebody feeds the cat."
            ),
            (
                "Here is the agenda. One, the roof is leaking. Two, the budget is late.",
                "Here is the agenda:\n1. The roof is leaking.\n2. The budget is late."
            ),
            (
                "Steps. One, you boil the water. Two, you add the salt.",
                "Steps:\n1. You boil the water.\n2. You add the salt."
            ),
            (
                "To do. One, the car needs gas. Two, the dog needs a walk.",
                "To do:\n1. The car needs gas.\n2. The dog needs a walk."
            ),
            (
                "Decisions from today. One, we close on Fridays. Two, the van gets a new battery.",
                "Decisions from today:\n1. We close on Fridays.\n2. The van gets a new battery."
            ),
            (
                "Two questions. One, is the pool open? Two, do we need towels?",
                "Two questions:\n1. Is the pool open?\n2. Do we need towels?"
            ),
            (
                "Number one, the server is down. Number two, the backup is a week old. I'm on it.",
                "1. The server is down.\n2. The backup is a week old.\nI'm on it."
            ),
            (
                "Bullet, the server is down. Bullet, the backup is a week old.",
                "- The server is down.\n- The backup is a week old."
            ),
        ])
    func statementsAskedFor(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    @Test(
        "a list may start inside the sentence that leads to it",
        arguments: [
            (
                "We still have to, number one, sign the lease. Number two, book the movers. Number three, cancel the gym.",
                "We still have to:\n1. Sign the lease.\n2. Book the movers.\n3. Cancel the gym."
            ),
            (
                "The kitchen needs, number one, a new tap, number two, two shelves, and number three, a coat of paint.",
                "The kitchen needs:\n1. A new tap\n2. Two shelves\n3. A coat of paint"
            ),
            (
                "What I want from the plumber is, one, a price, two, a date, and three, a receipt.",
                "What I want from the plumber is:\n1. A price\n2. A date\n3. A receipt"
            ),
            (
                "Before the trip, one, check the tires, two, fill the tank, three, print the map.",
                "Before the trip:\n1. Check the tires\n2. Fill the tank\n3. Print the map"
            ),
            (
                "We need, number one, 4 chairs, number two, 1 table, number three, 6 plates.",
                "We need:\n1. 4 chairs\n2. 1 table\n3. 6 plates"
            ),
            (
                "For the talk, ask about, one, the budget, two, the venue, and three, the date.",
                "For the talk, ask about:\n1. The budget\n2. The venue\n3. The date"
            ),
        ])
    func startsInsideItsLead(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "first bullet and last bullet open items as next bullet does",
        arguments: [
            (
                "First bullet, tents. Next bullet, lamps. Last bullet, chocolate.",
                "- Tents.\n- Lamps.\n- Chocolate."
            ),
            (
                "Incident notes. First bullet, the pump failed at two. Second bullet, nobody was hurt. Third bullet, the pump is back on.",
                "Incident notes:\n- The pump failed at two.\n- Nobody was hurt.\n- The pump is back on."
            ),
        ])
    func placedBullets(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "bullet needs no pause and may have a number",
        arguments: [
            (
                "Bullet call the plumber, bullet renew the passport, bullet pick up the cake.",
                "- Call the plumber\n- Renew the passport\n- Pick up the cake"
            ),
            (
                "bullet call the plumber bullet renew the passport bullet pick up the cake",
                "- call the plumber\n- renew the passport\n- pick up the cake"
            ),
            (
                "Shopping list. Bullet point rice. Bullet point beans. Bullet point two limes.",
                "Shopping list:\n- Rice.\n- Beans.\n- Two limes."
            ),
            (
                "Packing, bullet passport, bullet charger, bullet two books.",
                "Packing:\n- Passport\n- Charger\n- Two books"
            ),
            (
                "Items for the claim. Bullet one, the bike. Bullet two, the helmet.",
                "Items for the claim:\n- The bike.\n- The helmet."
            ),
        ])
    func bulletsWithoutAPause(said: String, expected: String) {
        #expect(laidOut(said) == expected)
    }

    // ADR 0008 D151
    @Test(
        "one mark that cannot be read leaves the whole take as said",
        arguments: [
            "First bullet, tents. Next bullet, lamps. The last bullet, chocolate.",
            "First bullet, tents. Second bullet lamps, and a bullet for the rope.",
            "Bullet, tents. Bullet, lamps. The bullet I forgot was rope.",
            "New bullet, tents. New bullet, lamps. He took a bullet for me.",
            "Pros, bullet cheap, bullet quiet. Cons, bullet far, bullet damp.",
            "One, tents. Two, lamps. Next, the rope. Three, chocolate.",
        ])
    func neverHalfAList(said: String) {
        #expect(laidOut(said) == nil)
    }
}
