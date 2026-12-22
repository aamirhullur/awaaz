import AwaazCore
import AwaazMeetings

// ADR 0017 D57
extension TalkCase {
    static let all: [TalkCase] = [
        naming, asked, thanked, wordNames, aboutSomeone, askedAbout, thankedBefore, otherAnswers,
        contrary, whoMayBeNamed, twoPeople, lastLeft,
    ].flatMap(\.self)

    private static let goesOn =
        "It took most of last week and the numbers look steady across every region we cover."

    // ADR 0017 D59
    private static let asked: [TalkCase] = [
        ("Can you give us a quick update Tom?", "Sure, sharing now."),
        ("Are you taking this one Tom?", "Yes, today."),
        ("What is it Tom?", "The build broke."),
        ("Tom could we get your numbers?", "Sure, one second."),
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
    ].map { said, reply in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"], talk: ["Y: \(said)", "A: \(reply)"])
    }

    // ADR 0017 D70
    private static let thanked: [TalkCase] = ["Thanks for that, Tom.", "Got it Tom."].map { said in
        TalkCase(
            said, invited: ["Tom Becker", "Lena Ruiz"],
            talk: ["A: The numbers are in the sheet now.", "Y: \(said)"],
            answers: ["A": Answer("Tom Becker", by: .thanked, line: 2, String(said.dropLast()))])
    }

    private static let thankedBefore: [TalkCase] = [
        "Thanks for the deck, Tom.", "Thanks for sending that over, Tom.", "We should thank Tom.",
        "Thanks, I will call Tom.",
    ].map { said in
        TalkCase(said, invited: ["Tom Becker", "Lena Ruiz"], talk: ["B: Morning.", "Y: \(said)"])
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
            "nobody is invited",
            invited: [],
            talk: [
                "A: Hi, this is Tom.",
                "Y: Thanks, Tom.",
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
}
