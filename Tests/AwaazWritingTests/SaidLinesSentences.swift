// ADR 0020 D9
enum SaidLinesSentences {
    static let writtenFirst = """
        # promises (single sentences)
        take: I will send the signed lease back on Monday.
        = will | I will send the signed lease back on Monday.

        take: Thanks for waiting. I'll call the plumber first thing tomorrow.
        = will | I'll call the plumber first thing tomorrow.

        take: I'm going to rewrite the opening chapter this weekend.
        = will | I'm going to rewrite the opening chapter this weekend.

        take: I'll have the seating plan with you by noon.
        = will | I'll have the seating plan with you by noon.

        take: Sorry about the mix-up, I will refund the second ticket today.
        = will | Sorry about the mix-up, I will refund the second ticket today.

        take: We will ship the replacement lamp on Tuesday.
        = will | We will ship the replacement lamp on Tuesday.

        take: I'll ask Renata about the parking permits and let you know.
        = will | I'll ask Renata about the parking permits and let you know.

        take: I will bring the projector and two spare cables to the hall.
        = will | I will bring the projector and two spare cables to the hall.

        take: I'll book the smaller room for the ninth.
        = will | I'll book the smaller room for the ninth.

        take: I am going to talk to the landlord about the boiler tonight.
        = will | I am going to talk to the landlord about the boiler tonight.

        take: I'll fix the broken link on the pricing page.
        = will | I'll fix the broken link on the pricing page.

        take: Okay, I'll pick up the keys on my way home.
        = will | I'll pick up the keys on my way home.

        take: We'll get the revised quote to you before the end of the week.
        = will | We'll get the revised quote to you before the end of the week.

        take: I will definitely review your essay tonight.
        = will | I will definitely review your essay tonight.

        take: If the rain stops, I will paint the fence on Saturday.
        = will | If the rain stops, I will paint the fence on Saturday.

        take: Once the invoice clears, I'll forward the receipt to your accountant.
        = will | Once the invoice clears, I'll forward the receipt to your accountant.

        take: I will also order more filters for the coffee machine.
        = will | I will also order more filters for the coffee machine.

        take: I promise to return the drill before Sunday.
        = will | I promise to return the drill before Sunday.

        # promises in talk
        0: Could somebody get the figures from the warehouse?
        1: I can get them this afternoon.
        = will | I can get them this afternoon.

        0: The logo still looks blurry on the poster.
        1: I'll redraw it tonight and send you both sizes.
        = will | I'll redraw it tonight and send you both sizes.

        1: Can you share the recipe with the kitchen team?
        0: Yes, I'll email it to them after lunch.
        = will | I'll email it to them after lunch.

        0: Who is driving on Thursday?
        2: I can drive, and I'll pick you up at seven.
        = will | I can drive, and I'll pick you up at seven.

        1: The test numbers look odd to me.
        0: Then I run them again tomorrow morning.
        = will | Then I run them again tomorrow morning.

        2: I'll take the minutes this time.
        1: Thank you.
        ? will | I'll take the minutes this time.

        1: I'm going to order the tiles this evening, so they come before the holidays.
        = will | I'm going to order the tiles this evening, so they come before the holidays.

        0: Somebody has to tell the caterer.
        1: Let me call them after this and I'll text you what they say.
        = will | Let me call them after this and I'll text you what they say.

        1: I will put together a list of the open repairs and share it with everyone.
        = will | I will put together a list of the open repairs and share it with everyone.

        2: We'll have the first sample ready for you next Wednesday.
        = will | We'll have the first sample ready for you next Wednesday.

        1: I could send you the old drawings tonight if that helps.
        0: That would be great.

        0: You'll get the contract from me by Friday.
        ? will | You'll get the contract from me by Friday.

        # not promises: talk about the talk, the self, the moment
        take: I will say this once and then drop it.
        take: I will be honest, the second half dragged.
        take: I'll see.
        take: I'll see how it goes.
        take: Will it rain on Sunday?
        take: I would send it if I had the address.
        take: He said I will never finish that marathon.
        take: She told me I'll love the new office.
        take: I'll be there in five minutes.
        take: I'll admit the green one looks better.
        take: I will never understand how that printer works.
        take: I'll bet you ten dollars the bus is late.
        take: I will probably regret this haircut.
        take: I'll have the soup, please.
        take: I won't be able to join tonight.
        take: I'll be fine, do not worry about me.
        take: I'll just say that the lighting was strange.
        take: I will always remember that summer.
        take: Maybe I'll repaint the hallway someday.
        take: I think I'll go to bed early.
        take: If you keep singing like that I'll throw the radio out of the window.
        take: I'll eat my hat if they finish on time.
        take: I'll take that as a compliment.
        take: The manual says you will hear two beeps.
        take: The bakery will open at six tomorrow.
        take: I might send them a card.
        take: I was going to send you the photos last week.
        take: I wish I could send you the whole archive.
        take: I'll leave it at that.
        take: I'll miss you all next week.

        1: I'll start with the first slide.
        0: Go ahead.

        1: I'll share my screen, can you see it?
        0: Yes.

        0: Okay, I'll go next, my week was quiet.

        1: I'll wait until everybody is here.

        1: Can I send you the photos later?
        0: Sure.

        2: I'll get back to that point in a minute.

        1: I can hear you now.
        0: Good.

        1: I can understand why they left.

        1: I'll tell you what happened, the pump failed twice.

        0: My sister said I'll send the parcel, and then nothing came.

        # decisions, said as decisions
        take: We decided to keep the old name for the bakery.
        = decided | We decided to keep the old name for the bakery.

        take: We agreed that the deposit is paid in two parts.
        = decided | We agreed that the deposit is paid in two parts.

        take: We are going with the oak table instead of the pine one.
        = decided | We are going with the oak table instead of the pine one.

        take: We have settled on the second week of June for the wedding.
        = decided | We have settled on the second week of June for the wedding.

        take: I have decided to take the job in Lisbon.
        = decided | I have decided to take the job in Lisbon.

        0: The blue tiles are cheaper and we have enough of them.
        1: Okay, then we go with the blue tiles.
        = decided | Okay, then we go with the blue tiles.

        1: So the clinic opens at eight on weekdays, and that is final.
        0: Good.
        = decided | So the clinic opens at eight on weekdays, and that is final.

        0: Two of the five songs are too long for the evening.
        1: Let's drop the last one then.
        0: Agreed.
        = decided | Let's drop the last one then.

        1: Shall we move the rehearsal to Wednesday?
        0: Yes, let's do Wednesday.
        = decided | Yes, let's do Wednesday.

        2: I like the round one more.
        0: Agreed. The round sign goes above the door.
        = decided | The round sign goes above the door.

        0: So we'll launch in March and skip the winter fair.
        1: Sounds good.
        = decided | So we'll launch in March and skip the winter fair.

        1: Then the tour starts at the lighthouse and ends at the market.
        0: Perfect.
        ? decided | Then the tour starts at the lighthouse and ends at the market.

        0: Nobody used the second login screen in the test.
        1: All right, so we're removing it from the first version.
        0: Fine with me.
        = decided | All right, so we're removing it from the first version.

        1: Let us pay the invoice in euros, that is simpler for both of us.
        0: Yes, that works.
        = decided | Let us pay the invoice in euros, that is simpler for both of us.

        0: Decision made, the summer party is on the roof.
        = decided | Decision made, the summer party is on the roof.

        2: We're not going to translate the guide this year.
        1: Okay.
        = decided | We're not going to translate the guide this year.

        1: We'll stick with the paper forms until the summer.
        0: Fine.
        = decided | We'll stick with the paper forms until the summer.

        0: It's decided, the choir sings outside.
        = decided | It's decided, the choir sings outside.

        # not decisions
        0: Let's start with the budget.
        1: Sure.

        0: Let's see what the others think.
        1: Okay.

        1: Let's go through the list of guests.
        0: Okay.

        0: Let's say the hall costs four hundred.
        1: Okay.

        1: Let's paint the whole van purple.
        0: No, that is too loud.

        0: Let's take a short break.
        1: Good idea.

        1: Let's talk about the heating.
        0: Yes.

        0: We decided nothing last time.
        1: True.

        1: Have we decided on a date?
        0: The fourth of May.

        1: We haven't decided on the color yet.

        2: We should decide on a venue soon.

        1: They decided to close the old bridge last year.

        0: Then the dog ran into the lake.
        1: No way.

        0: Then what happened?
        1: The alarm went off.

        1: So the museum was closed when we got there.
        0: Oh no.

        1: Let's hope the paint dries in time.
        0: Yes.

        1: If we go with the big tent, we need another permit.

        1: Maybe we go with the smaller van.
        0: Hmm.

        take: Let's see if the oven still works.
        take: So we went to the harbor and had lunch.

        # questions nobody answered
        0: Who has the key to the storage room?
        1: No idea.
        2: I don't know either.
        0: Okay, next point.
        = open | Who has the key to the storage room?

        1: How long does the permit take?
        0: I'm not sure, let me find out.
        1: Okay.
        = open | How long does the permit take?

        0: Does the insurance cover the rental van?
        1: Good question.
        0: Anyway, let's move on to the food.
        = open | Does the insurance cover the rental van?

        2: What do we do if the ferry is cancelled?
        0: We would have to think about that.
        2: Yeah.
        = open | What do we do if the ferry is cancelled?

        1: Are the old members still on the mailing list?
        0: I would have to check.
        = open | Are the old members still on the mailing list?

        0: Which of the two contracts did they sign?
        1: Hmm, I can't remember.
        = open | Which of the two contracts did they sign?

        1: When does the new teacher start?
        2: Didn't they say January?
        1: Maybe, I don't know.
        = open | When does the new teacher start?

        0: Can the old boiler run on the new gas?
        2: We need to ask the engineer about that.
        0: Okay.
        = open | Can the old boiler run on the new gas?

        1: Is the stage strong enough for the piano?
        0: Let me ask the hall and come back to you.
        1: Thanks.
        = open | Is the stage strong enough for the piano?

        0: How many people are coming from the Oslo office?
        1: Nobody has told me yet.
        = open | How many people are coming from the Oslo office?

        2: Why did the second pump fail?
        1: We don't know yet.
        0: Right.
        = open | Why did the second pump fail?

        1: Should the brochure be in French as well?
        0: Let's leave that for next week.
        1: Fine.
        = open | Should the brochure be in French as well?

        # questions that were answered, or are not real ones
        0: Who has the key to the storage room?
        1: Peter has it.

        1: How long does the permit take?
        0: About three weeks.
        1: Okay.

        0: Does the insurance cover the rental van?
        1: Yes.

        2: Can you hear me?
        0: Hmm, I don't know, you are very quiet.

        1: How are you?
        0: Not sure yet, it is early.

        0: That was the last item, right?
        1: I don't know.

        1: Sorry, what?
        0: I'm not sure.

        0: Shall we start?
        1: I don't know if everybody is here.

        1: Could you pass me the salt?
        0: Let me see where it is.

        0: Is the museum open on Mondays?
        1: I don't know, let me look. Yes, from ten to four.

        1: Where did you park?
        0: Not sure what the street is called, but it is behind the station.

        0: Who cares about the font?
        1: I don't know.

        0: What time is the train? Oh, here it is, nine forty.
        1: I didn't know that.

        1: Do you want tea?
        0: I'm not sure, maybe later.

        0: Which paint did you use?
        1: The matte one from the corner shop.

        2: Is it raining?
        1: I don't know, I have not looked outside.

        1: You know what I mean?
        0: Not really, no.

        1: What is the budget for the garden?
        0: We don't know yet.
        2: Actually it is six hundred, I just got the letter.

        take: Who tells the neighbors about the scaffolding?
        take: Could you send me the opening times for the museum?

        # plain talk
        take: The ferns need water twice a week.
        take: Running late, start without me.
        take: The soup was too salty but the bread was great.
        take: Please send the figures to Omar before lunch.
        take: Remember to buy stamps.

        0: I sent the letter yesterday.
        1: Great, thank you.

        1: The trees on the north side grow slower.
        0: Because of the shade?
        1: Yes, mostly.

        0: It costs a little more than last year.
        1: Everything does.

        1: My brother will drive the truck.
        0: Nice of him.

        2: We finished the roof in two days.
        """

    static let foundLater = """
        2: Okay.

        take: Then I decided to talk about the garden.

        1: We decided to talk about the roof first.
        2: Okay.

        1: I decided that you should drive.
        2: Okay.

        1: I will explain the seating plan now.
        2: Okay.

        1: I will show you the new map in a minute.
        2: Okay.

        1: I can send you the floor plan tonight.
        2: Thanks.
        = will | I can send you the floor plan tonight.

        1: I can just send you the floor plan tonight.
        2: Thanks.

        1: Let me get back to you on the catering tomorrow.
        2: Thanks.
        = will | Let me get back to you on the catering tomorrow.

        1: I will I will send you the um floor plan on Monday.
        2: Thanks.
        = will | I will I will send you the um floor plan on Monday.

        1: Someone has to water the ferns, and I will do it every other day until the ninth.
        2: Thanks.
        = will | Someone has to water the ferns, and I will do it every other day until the ninth.

        1: I will be painting the hallway on Thursday.
        2: Okay.
        = will | I will be painting the hallway on Thursday.

        1: I will be at the lake on Thursday.
        2: Okay.

        1: Could you check the gas meter?
        2: Sure, I will read the gas meter tonight.
        = will | I will read the gas meter tonight.

        1: She thinks I will repair the gate by Monday.
        2: Okay.

        1: Maybe I will repair the gate by Monday.
        2: Okay.

        1: I will repair the gate by Monday, I think.
        2: Okay.

        1: I will repair the gate before you know it.
        2: Okay.

        1: So we will print the menu on thick paper.
        2: Great.
        = decided | So we will print the menu on thick paper.

        1: So we will print the menu on thick paper.
        2: No, thin paper is cheaper.

        1: So we will print the menu on thick paper.
        2: What about the ink?

        1: Let's go with the round tables.
        2: Sounds good.
        = decided | Let's go with the round tables.

        1: Let's go with the round tables.
        2: But they do not fit.

        1: Let's go home.
        2: Sounds good.

        1: Let's skip to the last page.
        2: Okay.

        1: We are not going to paint the ceiling.
        2: Fine.
        = decided | We are not going to paint the ceiling.

        1: We decided against the blue carpet last week.
        2: Right.

        1: We already agreed on the blue carpet.
        2: Right.

        1: We decided against the blue carpet.
        2: Right.
        = decided | We decided against the blue carpet.

        1: And then the ferry leaves at nine.
        2: Great.

        1: Then the ferry leaves at nine.
        2: Great.
        = decided | Then the ferry leaves at nine.

        1: Who waters the ferns in August?
        2: I don't know.
        1: Okay, moving on.
        = open | Who waters the ferns in August?

        1: Who waters the ferns in August?
        2: I don't know. Maybe Tobias.

        1: Who waters the ferns in August?
        2: I don't know.
        3: Tobias waters the ferns.

        1: Who waters the ferns in August?
        2: I don't know.
        3: Yes, it was on the list.

        1: Who waters the ferns in August?
        2: I don't know.
        3: The shed has a tap.

        1: Who waters the ferns in August?
        2: I don't know.
        1: The shed has a tap.
        = open | Who waters the ferns in August?

        1: Who waters the ferns in August?
        2: I don't know.
        1: It was Tobias last year.

        1: And then we decided that the ferns looked thirsty.
        2: Okay.

        1: Who waters the ferns in August?
        2: Next page, please.

        1: Who waters the ferns in August?

        1: The ferns need water in August, right?
        2: I don't know.

        1: What does the plumber want, when the pipes are new, yeah?
        2: I don't know.

        1: Did you bring the ladder from the shed?
        2: I don't know.

        1: Do we know if the ladder fits the shed?
        2: Good question.
        = open | Do we know if the ladder fits the shed?

        1: Who waters the ferns in August? I love ferns.
        2: I don't know.

        # A whole call
        0: Morning both. Can you hear me?
        1: Yes, loud and clear. The last test build has been fine for a week.
        0: Good. Then the beta goes out on the twentieth.
        2: Perfect. I still need the text for the help page.
        0: I will send the draft over by Friday afternoon.
        1: Who tells support about the new help page?
        2: No idea, to be honest.
        0: Let's look at the numbers.
        1: They are up a little.
        = decided | Then the beta goes out on the twentieth.
        = will | I will send the draft over by Friday afternoon.
        = open | Who tells support about the new help page?
        """
}
