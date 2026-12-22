# ADR 0020: Said lines

Status: accepted.

Context: The day page shows three kinds of lines from a call or a dictated take, always in the speaker's own words: a promise ("I will send the draft over by Friday afternoon."), a decision ("Then the beta goes out on the twentieth.") and a question that was left open ("Who tells support about the new help page?"). This record covers the rules that pick them. They get text and give back places in that text; they draw nothing, store nothing and call no model. The page that shows the lines comes in its own change. Each decision below carries a pointer, `ADR 0020 Dn`, beside the code it governs.

## Decisions

### D1. The lines are picked by rules about grammar, and a missed line is better than a wrong one

Where: `Sources/AwaazWriting/SaidLines.swift` (SaidLines), `Sources/AwaazWriting/SaidLexicon.swift` (SaidLexicon)

A wrong line on the page costs more trust than a missing one, so every rule asks for positive evidence and any doubt drops the line. The rules look at who the subject is, the form of the verb, whether the sentence is a main clause, and what follows it. The word lists hold only closed or slow-changing classes: helper verbs, hedges, verbs of feeling, verbs of talking, words for time. No list holds a topic, so a new subject of conversation needs no new word. The rules know English only, as the text cleanup does (ADR 0008 D143); in another language they find nothing or nearly nothing, and the caller decides whether to ask. The module is AwaazWriting because it already holds the text rules that need no engine, and nothing here needs Foundation or another module.

### D2. A sentence is the unit, and a line starts after the answer words

Where: `Sources/AwaazWriting/SaidSentence.swift` (SaidSentence, SaidSentence.all, shown)

A sentence ends at a line break, or at a stop followed by a space unless a small letter follows a period or the word is a title such as "Dr.". Contractions are taken apart ("I'll" is "I will"), and fillers and doubled words are dropped before the rules look, so a stumble does not hide a promise; the line shown keeps them, since it is never rewritten. Words that only answer the last speaker ("Okay, ...") are left off the front of the line when the next word is written with a capital. They stay when they carry the line ("Then the beta goes out") or when what follows has a small letter, which would read as a cut. A sentence of more than 32 words is never a line: in the meetings read for D9 those were several half sentences run together.

### D3. A promise needs something that outlives the talk

Where: `Sources/AwaazWriting/SaidSentence+Promise.swift` (promise), `Sources/AwaazWriting/SaidSentence.swift` (headsClause, plainForm), `Sources/AwaazWriting/SaidCall.swift` (question)

"I will" is said far more often about the talk itself than about work: "I will be honest", "I will start with the first page". So the subject and "will" are not enough. The sentence must be the speaker's own main clause, not reported ("she said I will"), not hedged ("maybe", "I think"), not denied, and not a condition. Then the verb decides what else is needed. A verb for what a person is or feels ("see", "remember") never counts. A verb for what is done in the talk ("say", "show", "start") counts only with a time after the talk, somebody who gets the thing, or a report back. Any other verb is work. After that the evidence is added up: a time after the talk is worth 3; reporting back, a phrase such as "look into", or sending something to somebody 2; naming who is contacted, two or more things, an answer to a request, or being dictated 1 each. A promise needs 2. "I can", "let me" and "then I ..." need a time as well, and "we" must promise something to "you", since "we will" otherwise tells a plan. In a call, "I will fix the gate" with neither a time nor a person is left out: in real meetings about 65% of such lines were good, in role-play about 15%. In a dictated take it counts, because a take is mostly a message to somebody.

### D4. A time counts only when it lies after the talk

Where: `Sources/AwaazWriting/SaidSentence+Time.swift` (holdsLaterTime), `Sources/AwaazWriting/SaidLexicon.swift` (the time words)

A time is a day, a date, an hour, or a point set by an event ("before lunch", "after this", "as soon as", "when we ..."). A number is an hour or a date only when nothing it could count follows it, so "by nine" is a time and "by nine people" is not. "In a minute", "now" and "here" say the thing happens in the talk, and block a promise that has no other time. The rules do not work out which day is meant; the caller has the date of the call.

### D5. A decision is said as settled, or is a plan the others take up

Where: `Sources/AwaazWriting/SaidSentence+Decision.swift` (decision)

Some sentences are decisions by themselves: "we decided to", "we agreed on", "that is final", or a plan right after a bare "Agreed.". The others are plans, and a plan is a decision only with help: "we are going with", "let us keep" after an answer word, "so we will" and "then we ..." when the next speaker approves, "then the ..." with a time. Hedges, "earlier", "already" and "last week" block it, since the sentence then retells an old decision. So does "then we decided", since "then" with a past verb tells a story; the promise rule treats "then I" the same way. "I decided to talk about" is about the talk and does not count.

### D6. The next speaker's first words tell a proposal from a decision

Where: `Sources/AwaazWriting/SaidCall.swift` (SaidReaction, reaction), `Sources/AwaazWriting/SaidLexicon.swift` (the reply words)

"Let us paint the whole van purple" is a decision only if nobody objects. The first real sentence somebody else says within three turns is read as an objection, silence, going along ("okay") or approval ("agreed", "sounds good", or a reply that builds on it with "then"). An objection drops every plan. "Okay" is weak, because people say it to show they are listening, so the vaguer plans need approval.

### D7. A question is left open only when somebody says nobody knows

Where: `Sources/AwaazWriting/SaidCall.swift` (leavesOpen, Reply), `Sources/AwaazWriting/SaidSentence+Question.swift` (asksOpenly)

The question must end its turn and ask about something with at least two content words. Questions to "you", tags ("right?") and questions that run the talk ("shall we start?") do not count. Then somebody else must say that it is not known or put it off ("no idea", "let me ask", "leave that for next week"). For six turns after the question, any other statement by somebody else counts as an answer, even one that shares no word with the question, since the rules cannot tell. The asker's own next statement counts as an answer only when it takes the question up again. A dictated take never gives an open question: its answer, if any, comes somewhere the app does not see.

What this cannot know: an answer given earlier, in the chat, on a shared screen, by a nod, or after the six turns; a question met with silence or a change of subject, which is missed on purpose because it looks the same as one nobody needed answered; whether "I don't know" was about this question or something else in the same reply; and a question mark the recognizer put in the wrong place or left out.

### D8. At most six lines a call, the clearest ones

Where: `Sources/AwaazWriting/SaidLines.swift` (most, best)

The page's design marks at most six lines in its fullest meeting. When there are more, those with the most evidence are kept, the earlier one on a tie, and they are given in the order they were said. In 246 real meetings (D9) the rules found 137 lines, and 151 meetings gave none, so the cap is a guard and rarely acts.

### D9. The rules were checked on made-up sentences written first, and on real meetings

Where: `Tests/AwaazWritingTests/SaidLinesSentences.swift` (SaidLinesSentences), `Tests/AwaazWritingTests/SaidLinesTests.swift` (SaidLinesTests)

The 150 cases of `writtenFirst` were written before any rule. The cases of `foundLater` repeat, in made-up words, the shape of mistakes found by reading real meetings. A line marked `?` is one a person would want and the rules miss; it is written down, not tested. Every other line must match to the letter, and a case with no line must give none. On the first set the finished rules find 27 of 29 promises, 17 of 18 decisions and 12 of 12 open questions, with nothing wrong. The same author wrote the sentences and the rules, so these numbers are high.

Real meetings give the honest number. A Python port of the same rules ran on 2026-12-22 over the AMI corpus (171 meetings, 139 of them annotated) and the ICSI corpus (75), both CC BY 4.0. The rules were tuned on part of the meetings. The first and only look at the 35 ICSI meetings kept aside gave 29 lines, and one reader agreed with 22 (76%): 18 of 20 promises, 3 of 6 decisions, 1 of 3 open questions. The rules were then tightened. Over all 246 meetings the finished rules give 137 lines, and the same reader agreed with 118 (86%): 80 of 88 promises, 34 of 44 decisions, 4 of 5 open questions; those meetings had been seen, so this number flatters too. Of 26 promises in the annotated AMI meetings, 23 sit on words the annotators marked as an offer.

The Swift was compared with the port on the same day, on GitHub's runner: over the 210,512 sentences of those 246 meetings both gave the same words, the same scores and the same 137 lines. An optimized build read all 1.78 million words in 5.5 s; the slowest meeting, 14,608 words, took 122 ms, and a take of 476 words 1.4 ms. That is too long for the main thread at the end of a long call, so the caller runs a call off it.

The rules miss most of what the annotators marked: 29 of 1,530 offers and 24 of 440 commitments. Most of those have no time, no person and no thing in them. A real call will often give nothing.
