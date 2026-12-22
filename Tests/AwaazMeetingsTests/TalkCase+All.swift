import AwaazCore
import AwaazMeetings

// ADR 0017 D57
extension TalkCase {
    static let all: [TalkCase] = [
        naming, asked, thanked, wordNames, aboutSomeone, askedAbout, thankedBefore, answeredFor,
        otherAnswers, contrary, whoMayBeNamed, shortForms, twoPeople, lastLeft, leftOut,
    ].flatMap(\.self)

    private static let goesOn =
        "It took most of last week and the numbers look steady across every region we cover."

    // ADR 0017 D59
    private static let asked: [TalkCase] = [
        ("Can you give us a quick update Tom?", "Sure, sharing now."),
        ("Are you taking this one Tom?", "Yes, today."),
        ("What is it Tom?", "The build broke."),
        ("Tom could we get your numbers?", "Sure, one second."),
        ("What do you think Tom?", "I would wait a week."),
        ("What do you think, uh, Tom?", "I would wait a week."),
        ("Do you want to go next, um, Tom?", "Sure, two updates."),
        ("Over to you, uh, Tom.", "Thanks. Two updates from billing."),
        ("Thanks, Lena, and now over to you, Tom.", "Sure, two updates."),
        ("Go ahead, Tom.", "Sure, two updates."),
        ("Should Lena go first, Tom?", "Yes, I need a minute."),
        ("What are you saying, Tom?", "That we need a week."),
        ("How did it go with the client, Tom?", "Quite well."),
        ("Tom, our numbers look off, can you check?", "Sure, one second."),
        ("Tom, did Lena send her notes?", "Yes, this morning."),
    ].map { said, reply in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"], talk: ["Y: \(said)", "A: \(reply)"],
            answers: ["A": Answer("Tom Becker", by: .asked, line: 1, String(said.dropLast()))])
    }

    private static let askedAbout: [TalkCase] = [
        ("Who set that up, was it Tom?", "I think so, yes."),
        ("Is it Tom?", "Yes, it is."),
        ("Are you doing that, or is it Tom?", "That one is mine."),
        ("Is the second one Tom?", "I think so."),
        ("Was it Tom, do you know?", "I think so."),
        ("Is it you, Tom?", "No, wrong guess."),
        ("Tom, right?", "Yes."),
        ("Who set that up, Tom?", "I think so, yes."),
        ("Sorry, who, Tom?", "Yes."),
        ("And Tom, is he joining today?", "I think so."),
        ("No Tom?", "Not today."),
        ("Did you call Tom?", "Not yet."),
        ("Can you update Tom?", "I will."),
        ("Can you thank Tom?", "I will."),
        ("Tom will send you the notes, okay?", "Great, thanks."),
        ("Tom would have told you, right?", "I think so."),
        ("Lena, who is out today, sent her notes, right?", "Yes, I read them."),
        ("Next up is Lena, but she is out today.", "I can go then."),
        ("Have you met our new designer, Lena?", "Not yet."),
        ("Did you talk to your manager, Tom?", "Not yet."),
        ("Is the new guy, Tom, joining?", "I think so."),
        ("Did you talk to, um, Tom?", "Not yet."),
        ("And Tom, where is he today?", "No idea."),
        ("And Lena, does anyone know if she is coming?", "No."),
        ("Tom, our billing lead, is joining later, right?", "Yes."),
        ("I think Tom, can you check?", "Sure."),
        ("So the client keeps asking, Tom, where is my report?", "Classic."),
        ("Whose turn is it, Tom?", "No, mine."),
        ("Oh, Tom?", "Yes, I think so."),
        ("And, um, Tom?", "Yes, I think so."),
        ("Lena can go first, Tom, you're after that.", "Sure, two updates."),
        ("Lena will go first, um, Tom.", "Sure, two updates."),
    ].map { said, reply in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"], talk: ["Y: \(said)", "A: \(reply)"])
    }

    // ADR 0017 D70
    private static let thanked: [TalkCase] = [
        "Thanks for that, Tom.", "Got it Tom.", "Thanks for the update, Tom.",
        "Thanks for walking us through it, Tom.",
    ].map { said in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"],
            talk: ["A: The numbers are in the sheet now.", "Y: \(said)"],
            answers: ["A": Answer("Tom Becker", by: .thanked, line: 2, String(said.dropLast()))])
    }

    private static let thankedBefore: [TalkCase] = [
        "Thanks for the deck, Tom.", "Thanks for the notes, Tom.",
        "Thanks for sending the update, Tom.", "Thanks for sending that over, Tom.",
        "We should thank Tom.", "Thanks, I will call Tom.",
    ].map { said in
        TalkCase(said, invited: ["Tom Becker", "Lena Ruiz"], talk: ["B: Morning.", "Y: \(said)"])
    }

    // ADR 0017 D58
    private static let answeredFor: [TalkCase] = [
        ("Tom, what do you think?", "You're on mute."),
        ("Tom, can you hear us?", "We can't hear you."),
        ("Tom, can you share?", "I don't see him on the call."),
        ("Tom, are you with us?", "Let me ping him."),
        ("Tom, can you go first?", "His mic is off."),
        ("Tom, are you there?", "Not sure, I think he dropped."),
        ("Tom, can you give us an update?", "On vacation this week."),
        ("Tom, are you there? I guess not. Who wants to go first?", "I can go first."),
        ("Tom, do you want to start? He might be on mute.", "I can start."),
    ].map { said, reply in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"], talk: ["Y: \(said)", "B: \(reply)"])
    }

    private static let naming: [TalkCase] = [
        TalkCase(
            "thanks right after a voice stops",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green and the notes are out.",
                "Y: Thanks, Tom.",
                "B: I have one more thing.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thanks, Tom")
            ]),
        TalkCase(
            "a question to someone names who answers",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, what do you think?",
                "B: I would wait a week.",
            ],
            answers: [
                "B": Answer("Lena Ruiz", by: .asked, line: 1, "Lena, what do you think")
            ]),
        TalkCase(
            "a voice says who it is",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, this is Tom.",
                "B: Hello.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .introduced, line: 1, "this is Tom")
            ]),
        TalkCase(
            "I'm Lena, and my name is Tom",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "B: Hi everyone, I'm Lena, I run support.",
                "A: My name is Tom and I look after billing.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .introduced, line: 2, "My name is Tom"),
                "B": Answer("Lena Ruiz", by: .introduced, line: 1, "I'm Lena"),
            ]),
        TalkCase(
            "the name closes the question",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: How is the migration going, Tom?",
                "A: Slowly but well.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .asked, line: 1, "How is the migration going, Tom")
            ]),
        TalkCase(
            "no comma where the recognizer leaves it out",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Tom can you share the numbers?",
                "A: Sure, one second.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .asked, line: 1, "Tom can you share the numbers")
            ]),
        TalkCase(
            "thanks with no comma",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: That is all from me.",
                "Y: Great, thanks Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Great, thanks Tom")
            ]),
        TalkCase(
            "no capitals",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: lena, what do you think?",
                "B: i would wait a week.",
            ],
            answers: [
                "B": Answer("Lena Ruiz", by: .asked, line: 1, "lena, what do you think")
            ]),
        TalkCase(
            "the full name",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: That is the plan.",
                "Y: Thank you, Tom Becker.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thank you, Tom Becker")
            ]),
        TalkCase(
            "a hand-over",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: That is all I have. Over to you, Lena.",
                "B: Thanks. Two updates from support.",
            ],
            answers: [
                "B": Answer("Lena Ruiz", by: .asked, line: 1, "Over to you, Lena")
            ]),
        TalkCase(
            "a hand-over that speaks of the person",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Next up is Lena.",
                "B: Two updates from support.",
            ],
            answers: [
                "B": Answer("Lena Ruiz", by: .asked, line: 1, "Next up is Lena")
            ]),
        TalkCase(
            "credit for a point",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: We could ship it behind a flag.",
                "Y: That's a great point, Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "That's a great point, Tom")
            ]),
        TalkCase(
            "one turn thanks one voice and asks the next",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom. Lena, what about support?",
                "B: Quiet week.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thanks, Tom"),
                "B": Answer("Lena Ruiz", by: .asked, line: 2, "Lena, what about support"),
            ]),
        TalkCase(
            "a mm-hmm in between only weakens it, twice is enough",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "Y: Tom, how did it go?",
                "B: Mm-hmm.",
                "A: It went well.",
                "B: Right.",
                "Y: Thanks, Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .asked, line: 1, "Tom, how did it go")
            ]),
        TalkCase(
            "Tom here",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Tom here, sorry I'm late.",
                "Y: No problem at all.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .introduced, line: 1, "Tom here")
            ]),
        TalkCase(
            "Tom here, who is this?",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Tom here, who is this?",
                "Y: Hello.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .introduced, line: 1, "Tom here")
            ]),
        TalkCase(
            "Tom here from billing",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi all, Tom here from billing.",
                "Y: Hello.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .introduced, line: 1, "Tom here")
            ]),
        TalkCase(
            "a short answer to the one who thanks",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "C: Support is quiet, nothing new this week.",
                "Y: And what about billing?",
                "A: All done.",
                "Y: Thanks, Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 4, "Thanks, Tom")
            ]),
        TalkCase(
            "a short idea while someone else presents",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: So that is the whole billing move, and the numbers look steady.",
                "B: We could cache it.",
                "Y: Good idea, Tom.",
            ],
            answers: [
                "B": Answer("Tom Becker", by: .thanked, line: 3, "Good idea, Tom")
            ]),
        TalkCase(
            "taking care of something is no goodbye",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: I'll take care of it.",
                "Y: Thanks, Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thanks, Tom")
            ]),
        TalkCase(
            "see, you can filter is no goodbye",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: See, you can filter by week, and the numbers load at once. That is all from me.",
                "Y: Thanks, Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thanks, Tom")
            ]),
        TalkCase(
            "take care of the page is no goodbye",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Take care of the page first, the rest can wait.",
                "Y: Thanks, Tom.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thanks, Tom")
            ]),
        TalkCase(
            "an accent the recognizer drops",
            invited: ["Zo\u{EB} Lindqvist", "Tom Becker"],
            talk: [
                "Y: Zoe, can you take this one?",
                "A: Yes, I can.",
            ],
            answers: [
                "A": Answer("Zo\u{EB} Lindqvist", by: .asked, line: 1, "Zoe, can you take this one")
            ]),
        TalkCase(
            "letters with a stroke",
            invited: ["S\u{F8}ren Holm", "\u{141}ukasz Nowak"],
            talk: [
                "Y: Soren, can you take this one?",
                "A: Yes, I can.",
                "Y: Lukasz, can you take the next?",
                "B: Sure.",
            ],
            answers: [
                "A": Answer("S\u{F8}ren Holm", by: .asked, line: 1, "Soren, can you take this one"),
                "B": Answer(
                    "\u{141}ukasz Nowak", by: .asked, line: 3, "Lukasz, can you take the next"),
            ]),
        TalkCase(
            "a title after the name",
            invited: ["Tom Becker, PhD", "Lena Ruiz - Staff Engineer"],
            talk: [
                "Y: Tom, can you take this one?",
                "A: Yes, I can.",
                "Y: Lena, can you take the next?",
                "B: Sure.",
            ],
            answers: [
                "A": Answer("Tom Becker, PhD", by: .asked, line: 1, "Tom, can you take this one"),
                "B": Answer(
                    "Lena Ruiz - Staff Engineer", by: .asked, line: 3, "Lena, can you take the next"
                ),
            ]),
        TalkCase(
            "last name first, as some calendars write it",
            invited: ["Becker, Tom", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
            ],
            answers: [
                "A": Answer("Becker, Tom", by: .thanked, line: 2, "Thanks, Tom")
            ]),
        TalkCase(
            "the dictionary's spelling",
            invited: ["Siobhan Keane", "Tom Becker"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Shivon.",
            ],
            answers: [
                "A": Answer("Siobhan Keane", by: .thanked, line: 2, "Thanks, Shivon")
            ],
            dictionary: [Replacement(spoken: "Shivon", written: "Siobhan")]),
        TalkCase(
            "a voice of the call asks another",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "A: Raj, can you walk us through it?",
                "C: Sure, sharing now.",
            ],
            answers: [
                "C": Answer("Raj Patel", by: .asked, line: 1, "Raj, can you walk us through it")
            ]),
        TalkCase(
            "hey Tom, this is Lena",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "B: Hey Tom, this is Lena, can you hear me?",
                "A: Yes, loud and clear.",
                "B: Good.",
            ],
            answers: [
                "A": Answer(
                    "Tom Becker", by: .asked, line: 1, "Tom, this is Lena, can you hear me"),
                "B": Answer("Lena Ruiz", by: .introduced, line: 1, "this is Lena"),
            ]),
        TalkCase(
            "you're on mute",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Tom, you're on mute.",
                "A: Sorry, can you hear me now?",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .asked, line: 1, "Tom, you're on mute")
            ]),
        TalkCase(
            "the name comes before the thanks",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: That is all from me.",
                "Y: Okay, Tom, thank you.",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Okay, Tom, thank you")
            ]),
    ]

    private static let wordNames: [TalkCase] = [
        TalkCase(
            "Will is asked with a comma and a you",
            invited: ["Will Archer", "Lena Ruiz"],
            talk: [
                "Y: Will, can you take that?",
                "A: Yes, I can.",
            ],
            answers: [
                "A": Answer("Will Archer", by: .asked, line: 1, "Will, can you take that")
            ]),
        TalkCase(
            "thanks, Mark",
            invited: ["Mark Olsen", "Lena Ruiz"],
            talk: [
                "A: Shipped this morning.",
                "Y: Thanks, Mark.",
            ],
            answers: [
                "A": Answer("Mark Olsen", by: .thanked, line: 2, "Thanks, Mark")
            ]),
        TalkCase(
            "thanks, will do",
            invited: ["Will Archer", "Lena Ruiz"],
            talk: [
                "A: Please send it over.",
                "Y: Thanks, will do.",
                "B: Same here.",
            ]),
        TalkCase(
            "will as a verb",
            invited: ["Will Archer", "Lena Ruiz"],
            talk: [
                "Y: Will you send it?",
                "A: Yes, today.",
                "Y: Great, will that work for everyone?",
                "B: It will.",
            ]),
        TalkCase(
            "mark it down",
            invited: ["Mark Olsen", "Lena Ruiz"],
            talk: [
                "A: We are at ninety percent.",
                "Y: Great, mark that down.",
                "B: Okay.",
            ]),
        TalkCase(
            "grace period",
            invited: ["Grace Kim", "Lena Ruiz"],
            talk: [
                "Y: What about the grace period?",
                "A: Thirty days.",
                "Y: Okay, Grace period ends Friday.",
            ]),
        TalkCase(
            "Grace is asked after an um",
            invited: ["Grace Kim", "Lena Ruiz"],
            talk: [
                "Y: So, um, Grace, can you share?",
                "A: Sure.",
            ],
            answers: [
                "A": Answer("Grace Kim", by: .asked, line: 1, "Grace, can you share")
            ]),
        TalkCase(
            "the month of May",
            invited: ["May Lindgren", "Lena Ruiz"],
            talk: [
                "A: We ship in April or later.",
                "Y: So, May, right?",
                "B: Yes.",
                "Y: Perfect, May.",
                "A: May, I think, is when we are ready.",
            ]),
        TalkCase(
            "thanks, man",
            invited: ["Man Ho", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, man.",
            ]),
        TalkCase(
            "one min",
            invited: ["Min Park", "Lena Ruiz"],
            talk: [
                "Y: One min?",
                "A: Sure.",
            ]),
        TalkCase(
            "dev, staging and prod",
            invited: ["Dev Raman", "Lena Ruiz"],
            talk: [
                "Y: Okay, dev, staging and prod?",
                "A: Yes.",
            ]),
        TalkCase(
            "Dev is asked",
            invited: ["Dev Raman", "Lena Ruiz"],
            talk: [
                "Y: Dev, can you share?",
                "A: Yes, one second.",
            ],
            answers: [
                "A": Answer("Dev Raman", by: .asked, line: 1, "Dev, can you share")
            ]),
        TalkCase(
            "ah and yo are no names",
            invited: ["Ah Young Kim", "Yo Sato"],
            talk: [
                "Y: Ah, can you share that again?",
                "A: Sure.",
                "Y: Yo, can you hear me?",
                "B: Yes.",
            ]),
        TalkCase(
            "a place as the answer",
            invited: ["Austin Reyes", "Lena Ruiz"],
            talk: [
                "Y: Where are you based now, Austin?",
                "A: Yes, for a year.",
            ]),
        TalkCase(
            "a month as the answer",
            invited: ["April Stone", "Lena Ruiz"],
            talk: [
                "Y: When do you want to ship, April?",
                "A: Yes, or sooner.",
            ]),
        TalkCase(
            "Austin is asked what they think",
            invited: ["Austin Reyes", "Lena Ruiz"],
            talk: [
                "Y: What do you think, Austin?",
                "A: I would wait a week.",
            ],
            answers: [
                "A": Answer("Austin Reyes", by: .asked, line: 1, "What do you think, Austin")
            ]),
        TalkCase(
            "May is asked",
            invited: ["May Lindgren", "Lena Ruiz"],
            talk: [
                "Y: May, what do you think?",
                "A: I think we are ready.",
            ],
            answers: [
                "A": Answer("May Lindgren", by: .asked, line: 1, "May, what do you think")
            ]),
    ]

    private static let aboutSomeone: [TalkCase] = [
        TalkCase(
            "introduced, then spoken to",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi everyone, this is Tom from billing. Tom, do you want to say a few words?",
                "B: Sure. I started two weeks ago.",
            ],
            answers: [
                "B": Answer(
                    "Tom Becker", by: .asked, line: 1, "Tom, do you want to say a few words")
            ]),
        TalkCase(
            "introduced, greeted by the room, then spoken to",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi everyone, this is Tom Becker from billing.",
                "C: Hi all.",
                "A: Tom, do you want to say a few words?",
                "B: Sure. I started two weeks ago.",
            ],
            answers: [
                "B": Answer(
                    "Tom Becker", by: .asked, line: 3, "Tom, do you want to say a few words")
            ]),
        TalkCase(
            "introduced, then spoken of in the next sentence",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hello. It's Tom. I think he's joining from the train.",
                "Y: Okay.",
            ]),
        TalkCase(
            "introduced as him",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi Lena, this is Tom, I mentioned him last week.",
                "B: Nice to meet you.",
            ]),
        TalkCase(
            "Tom here will walk us through it",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: So Tom here from billing will walk us through it.",
                "Y: Great.",
            ]),
        TalkCase(
            "one voice calls the whole roll",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "A: Okay. Tom here, Lena here, Raj is out.",
                "Y: Great.",
            ]),
        TalkCase(
            "someone not invited at the same microphone",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, this is Tom and Dana from billing.",
                "Y: Hello both.",
            ]),
        TalkCase(
            "Tom and Lena's manager",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, I'm Tom and Lena's manager.",
                "Y: Hello.",
            ]),
        TalkCase(
            "Tom said yesterday",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Tom said yesterday that it slipped.",
                "Y: Right.",
                "B: I heard that too.",
            ]),
        TalkCase(
            "ask Tom",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Can you ask Tom?",
                "A: I will after this.",
            ]),
        TalkCase(
            "did you talk to Tom?",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Did you talk to Tom?",
                "A: Not yet.",
            ]),
        TalkCase(
            "thanks to Tom",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is fixed.",
                "Y: That is thanks to Tom.",
                "B: Agreed.",
            ]),
        TalkCase(
            "Tom's idea",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: We could cache it.",
                "Y: That was Tom's idea.",
                "Y: Is this Tom's laptop?",
                "B: I think so.",
            ]),
        TalkCase(
            "Lena, who is out today",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, who is out today, sent her notes.",
                "A: I read them.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 3, "Thanks, Tom")
            ]),
        TalkCase(
            "who is that?",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Who is that on the left?",
                "A: This is Tom.",
            ]),
        TalkCase(
            "is that you, Tom?",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Is that you, Tom?",
                "A: No, wrong guess.",
            ]),
        TalkCase(
            "hi, this is Tom?",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, this is Tom?",
                "Y: No, wrong number.",
            ]),
        TalkCase(
            "hi, this is Tom, right?",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, this is Tom, right?",
                "Y: No, wrong number.",
            ]),
        TalkCase(
            "the roll is called",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Is everyone on? Tom here?",
                "B: Yes, hi.",
            ]),
        TalkCase(
            "Tom here, who runs billing",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Tom here, who runs billing, will take it.",
                "Y: Great.",
            ]),
        TalkCase(
            "two people at one microphone",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, this is Tom and Lena from billing.",
                "Y: Hello both.",
            ]),
        TalkCase(
            "a question that wanders on after a name",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: And I agree with what you were saying, Tom, that the old report is hard to read, so does it not have a way to filter by week?",
                "B: It does.",
            ]),
        TalkCase(
            "an introduction of someone else",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi everyone, this is Tom, he joined on Monday.",
                "B: Welcome.",
            ]),
        TalkCase(
            "introduced, then named in the next sentence",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi all, this is Tom from billing. He joined on Monday.",
                "Y: Good to meet you.",
            ]),
        TalkCase(
            "a story with a greeting in it",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: So the man at the desk said hi, this is Tom, and hung up.",
                "Y: Odd.",
            ]),
        TalkCase(
            "a question told in a story",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: And she goes, Tom, can you fix it? And I said no.",
                "A: That was brave.",
            ]),
        TalkCase(
            "what would Tom say",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: What do you think Tom would say?",
                "A: He would wait.",
            ]),
        TalkCase(
            "a list of names",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "Y: Tom, Lena and Raj, can you all look at it?",
                "A: Yes.",
            ]),
    ]

    private static let otherAnswers: [TalkCase] = [
        TalkCase(
            "someone answers for the person asked",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, what do you think?",
                "A: She's on mute I think.",
            ]),
        TalkCase(
            "the answer names the person asked",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, what do you think?",
                "A: Lena dropped off a minute ago.",
            ]),
        TalkCase(
            "someone jumps in",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, can you start?",
                "A: Can I jump in before that?",
            ]),
        TalkCase(
            "nobody answers for a while",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, are you there?",
                "A: Let us start with the budget.",
            ],
            waits: [2: 20]),
        TalkCase(
            "the person answers a question to someone else",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Lena, what do you think?",
                "Y: I would wait a week.",
            ]),
        TalkCase(
            "a question asked long before the turn ends",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, did you see that? Anyway, the plan for this week is the same as the last one, and I will send the notes after the call.",
                "A: Sounds fine.",
            ]),
        TalkCase(
            "a short remark after the one who is thanked",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: So that is the whole billing move, and the numbers look steady.",
                "B: Awesome.",
                "Y: Thanks, Tom.",
            ]),
        TalkCase(
            "thanks after a goodbye",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "B: Great, see you all next week.",
                "Y: Thanks, Tom.",
            ]),
        TalkCase(
            "two people asked in one breath",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Lena, what do you think? And, uh, Tom?",
                "A: I would wait a week.",
            ]),
        TalkCase(
            "thanks after take care of yourselves",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "B: Okay, take care of yourselves, everyone.",
                "Y: Thanks, Tom.",
            ]),
        TalkCase(
            "thanks said long after the voice stopped",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: So the plan for this week is the same as the last one and I will send notes after the call. Thanks, Tom.",
                "B: Bye.",
            ]),
        TalkCase(
            "thanks for coming",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "B: See you next week.",
                "Y: Thanks for coming, Tom.",
            ]),
        TalkCase(
            "thanks for something done before",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "B: Morning.",
                "Y: Thanks Tom for the deck.",
            ]),
        TalkCase(
            "thanks for something done before, with commas",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "B: Morning.",
                "Y: Thanks, Tom, for the deck.",
            ]),
        TalkCase(
            "two clues of which one is weaker",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
                "A: One more thing.",
                "Y: Thanks Lena for the deck.",
            ]),
    ]

    private static let contrary: [TalkCase] = [
        TalkCase(
            "the voice says the name of another",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: I sent it.",
                "Y: Thanks, Tom.",
                "A: Tom sent the other one.",
            ]),
        TalkCase(
            "the same voice is called two names",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
                "Y: Lena, is that right?",
                "A: Yes.",
            ]),
        TalkCase(
            "one name points at two voices",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
                "B: Same here.",
                "Y: Thanks, Tom.",
            ]),
        TalkCase(
            "a voice says it is someone not invited",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Hi, this is Sam.",
                "Y: Tom, can you start?",
                "A: I think that is for someone else.",
            ]),
    ]

    private static let whoMayBeNamed: [TalkCase] = [
        TalkCase(
            "a person who declined",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
            ],
            declined: ["Tom Becker"]),
        TalkCase(
            "a name already given",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
                "B: Hello.",
            ],
            given: ["B": "Tom"]),
        TalkCase(
            "a name already given, spelled another way",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
                "B: Hello.",
            ],
            given: ["B": "Tommy Becker"]),
        TalkCase(
            "a name already given, with an initial",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Tom.",
                "C: Hello.",
            ],
            given: ["C": "Tom B"]),
        TalkCase(
            "a name already given, with one surname of two",
            invited: ["Maria Garcia Lopez", "Lena Ruiz"],
            talk: [
                "A: Done on my side.",
                "Y: Thanks, Maria.",
                "C: Hello.",
            ],
            given: ["C": "Maria Garcia"]),
        TalkCase(
            "a mailing list invited as a person",
            invited: ["All Staff", "Tom Becker"],
            talk: [
                "B: The build is green.",
                "Y: Thanks, all.",
            ]),
        TalkCase(
            "the person's own name",
            invited: ["Ines Duarte", "Lena Ruiz"],
            talk: [
                "A: Ines, what do you think?",
                "B: I would wait.",
            ]),
        TalkCase(
            "the person's own short form",
            you: "Christopher Dunn",
            invited: ["Chris Vale", "Lena Ruiz"],
            talk: [
                "A: Chris, can you share?",
                "B: Sure.",
            ]),
        TalkCase(
            "nobody is invited",
            invited: [],
            talk: [
                "A: Hi, this is Tom.",
                "Y: Thanks, Tom.",
            ]),
    ]

    // ADR 0017 D59
    private static let shortForms: [TalkCase] = [
        TalkCase(
            "Chris is the only Christopher",
            invited: ["Christopher Dunn", "Tom Becker"],
            talk: [
                "Y: Chris, can you share?",
                "A: Sure.",
            ],
            answers: [
                "A": Answer("Christopher Dunn", by: .asked, line: 1, "Chris, can you share")
            ]),
        TalkCase(
            "Chris is Christopher or Christina",
            invited: ["Christopher Dunn", "Christina Vale"],
            talk: [
                "Y: Chris, can you share?",
                "A: Sure.",
            ]),
        TalkCase(
            "Mark is not Markus",
            invited: ["Markus Holm", "Tom Becker"],
            talk: [
                "Y: Mark, can you share?",
                "A: Sure.",
            ]),
        TalkCase(
            "Will is William, will is not",
            invited: ["William Archer", "Tom Becker"],
            talk: [
                "A: Please send it over.",
                "Y: Thanks, will do.",
                "B: The build is green.",
                "Y: Thanks, Will.",
            ],
            answers: [
                "B": Answer("William Archer", by: .thanked, line: 4, "Thanks, Will")
            ]),
        TalkCase(
            "mic is not Michael",
            invited: ["Michael Holt", "Tom Becker"],
            talk: [
                "Y: Okay, mic, can you hear me?",
                "A: Yes.",
            ]),
        TalkCase(
            "the is not Theodore",
            invited: ["Theodore Lind", "Tom Becker"],
            talk: [
                "Y: The, what do you call it, dashboard?",
                "A: Yes.",
            ]),
    ]

    private static let twoPeople: [TalkCase] = [
        TalkCase(
            "two people share the first name",
            invited: ["Priya Raman", "Priya Nair", "Tom Becker"],
            talk: [
                "Y: Priya, can you share?",
                "A: Sure.",
            ],
            answers: [
                "A": Answer(
                    "Priya Raman", "Priya Nair", by: .asked, line: 1, "Priya, can you share")
            ]),
        TalkCase(
            "the full name settles which",
            invited: ["Priya Raman", "Priya Nair", "Tom Becker"],
            talk: [
                "Y: Priya, can you share?",
                "A: Sure.",
                "Y: Thank you, Priya Nair.",
            ],
            answers: [
                "A": Answer("Priya Nair", by: .thanked, line: 3, "Thank you, Priya Nair")
            ]),
        TalkCase(
            "one of the two is already named",
            invited: ["Priya Raman", "Priya Nair", "Tom Becker"],
            talk: [
                "Y: Priya, can you share?",
                "A: Sure.",
            ],
            answers: [
                "A": Answer("Priya Nair", by: .asked, line: 1, "Priya, can you share")
            ],
            given: ["B": "Priya Raman"]),
        TalkCase(
            "both of them are asked, one already named",
            invited: ["Priya Raman", "Priya Nair", "Tom Becker"],
            talk: [
                "Y: Priya, can you share?",
                "B: Sure.",
                "Y: Priya, can you go next?",
                "A: Yes.",
            ],
            answers: [
                "A": Answer("Priya Nair", by: .asked, line: 3, "Priya, can you go next")
            ],
            given: ["B": "Priya Raman"]),
        TalkCase(
            "Chris may be Christopher",
            invited: ["Chris Vale", "Christopher Dunn", "Tom Becker"],
            talk: [
                "Y: Chris, can you share?",
                "A: Sure.",
            ],
            answers: [
                "A": Answer(
                    "Chris Vale", "Christopher Dunn", by: .asked, line: 1, "Chris, can you share")
            ]),
        TalkCase(
            "Dan is not Dana",
            invited: ["Dana Cole", "Dan Ortiz", "Tom Becker"],
            talk: [
                "Y: Dan, can you share?",
                "A: Sure.",
            ],
            answers: [
                "A": Answer("Dan Ortiz", by: .asked, line: 1, "Dan, can you share")
            ]),
    ]

    private static let lastLeft: [TalkCase] = [
        TalkCase(
            "the last voice while another name is only offered",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            answers: [
                "A": Answer("Tom Becker", by: .thanked, line: 2, "Thanks, Tom")
            ]),
        TalkCase(
            "the last voice is the last person once every other has a name",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            answers: [
                "B": Answer("Lena Ruiz", by: .last, line: 2, "Thanks, Tom")
            ],
            given: ["A": "Tom Becker"]),
        TalkCase(
            "the last voice when someone else declined",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom Becker"], declined: ["Raj Patel"]),
        TalkCase(
            "the last voice when one name fits two people",
            invited: ["Tom Becker", "Tom Archer", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom"]),
        TalkCase(
            "the last voice when a no answers for the last person",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Lena. And, uh, Tom?",
                "A: No, not today.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Lena Ruiz"]),
        TalkCase(
            "no clue that the list fits the call",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Good.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom Becker"]),
        TalkCase(
            "a voice was given a name nobody invited has",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "C: Hello.",
                "Y: Thanks, Raj.",
                "B: Support is quiet. \(goesOn)",
                "D: Hello.",
            ],
            given: ["A": "Tom Becker", "C": "Raj Patel", "D": "Sam"]),
        TalkCase(
            "a group was invited too",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom Becker"], isWhole: false),
        TalkCase(
            "someone not invited is on the call",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
                "Y: Thanks, Sam.",
            ],
            given: ["A": "Tom Becker"]),
        TalkCase(
            "the last person is away",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green, and Lena's out today.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom Becker"]),
        TalkCase(
            "is Lena joining? No",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "Y: Is Lena joining?",
                "A: No, not today.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom Becker"]),
        TalkCase(
            "a last voice that said a word or two",
            invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Okay then.",
            ],
            given: ["A": "Tom Becker"]),
        TalkCase(
            "two voices and two people left",
            invited: ["Tom Becker", "Lena Ruiz", "Raj Patel"],
            talk: [
                "A: The build is green.",
                "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
                "C: Sales is quiet too. \(goesOn)",
            ],
            given: ["A": "Tom Becker"]),
    ]

    private static let leftOut: [TalkCase] = [
        "Lena's on PTO this week.", "Lena is not coming today.", "Lena is on parental leave.",
        "Lena had to drop.",
    ].map { said in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"],
            talk: [
                "A: The build is green. \(said)", "Y: Thanks, Tom.",
                "B: Support is quiet. \(goesOn)",
            ],
            given: ["A": "Tom Becker"])
    }
}
