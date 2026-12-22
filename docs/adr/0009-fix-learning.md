# ADR 0009: Learning from fixes

Status: accepted.

Context: How a fix the person makes after a paste becomes a dictionary rule, and when Awaaz asks, learns quietly or never learns. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0009 Dn`, where the comment was.

## Decisions

### D1. A fix covers words within one line

Where: `Sources/Awaaz/FixAWord/FixAWord.swift` (FixAWord.init)

Nil when the selection is empty, only whitespace, or runs across a line break: a fix is for words within one line of text.

### D2. Always needs written words that differ

Where: `Sources/Awaaz/FixAWord/FixAWord.swift` (FixAWord.canAlways)

Whether Always, and Once, may be pressed: there is something on one line to write, and it differs from the heard words. The field opens with the heard words and Always is the default button, so without that rule Return twice would save a replacement of the words by themselves.

### D3. Host isShown leads the model's the first time

Where: `Sources/Awaaz/FixAWord/FixBarHost.swift` (FixBarHost.isShown)

Up, or on its way up: it takes clicks. The model's `isShown` follows a moment later the first time.

### D4. FixLearning runs on main actor except weighing

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning)

Learning from fixes, the app's side: watches each paste with the field watcher, weighs what the person changed in it with `FixLearner`, saves what that teaches, and says so in the pill with a notice they can undo. The coordinator owns it and tells it when a take starts, pastes and is stored. Everything runs on the main actor but the weighing, which reads the store and replays a candidate rule over every past take.

### D5. Pasted takes kept only in memory

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.PastedTake)

What learning needs to know of a take it watches, kept in memory until its watch reports or newer takes push it out. Only the words the person swapped outlive it.

### D6. fromWritingMode means text changed before paste

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning take record fromWritingMode)

Whether a rewrite or the writer changed the shaped text before it was pasted.

### D7. Notices stay fresh for 10 seconds

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.freshFor)

How long after its message was sent, in seconds, a notice may still show; after that its words are learned quietly.

### D8. Notices go quiet after 3 in 10 minutes

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.noticesBeforeQuiet)

After this many notices within `quietWindow` seconds, learning goes quiet for all but a learned rule, which still counts toward it.

### D9. One notice per message, gathered across takes

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Queued)

The notice for one message, dictated in one take or several: gathered from the result of every take in it, then waiting for the pill.

### D10. Added words kept by take

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Queued.added)

The words its fixes added, by take, since the takes are weighed side by side.

### D11. Misfire asked only when no rule learned

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Queued.misfires)

The rule in question in each take, which the notice asks about only when no rule was learned.

### D12. Shown notice requeued when a take starts

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Queued.hasShown)

Whether it has shown, and was put back in the queue when a take started over it.

### D13. Rule notice then added words notice

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Queued.parts)

The notices it makes, in order: the rule in question, then the words added beside it, so neither hides the other. A word added beside a rule in question once went unsaid (a digit word, 2026-11-16). One notice when it has only one of them, or learned a rule, which its added notice says.

### D14. Dictionary words never hide a rule in question

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Queued.subject)

The words added in the order they were said, or else the first take's rule in question. Dictionary words alone never hide a rule in question.

### D15. Notice owns Control Option Z for its takes

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.Shown.takes)

The takes it covers: it owns Control Option Z while one of them is the newest paste.

### D16. Learning off stops the field watcher

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.isOn)

Whether learning is on; off stops the watcher, so nothing reads a field after a paste.

### D17. Watcher shares the paster's write relay

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.init)

`writes` is what the paster and the undoer were made with, so the watcher made here hears Awaaz's own writes; `replacer` (ADR 0005 D258), made from both, and `fieldEditor` serve Put back.

### D18. Watches read regions before next paste

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.takeWillStart)

The next take's hotkey went down: the watches read their regions before its paste lands, and a notice on screen makes way, queued to show again once the take is done.

### D19. Matcher writing a rule's word counts as firing

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.recordFirings)

A rule whose two sides sound alike, as a learned rule's always do, usually has its word written by the matcher, which runs first and knows the written side, before the rule can: that is the rule firing all the same.

### D20. Attributing a matcher word to one rule

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.rule(theMatcherWrote:over:rules:words:))

The rule the matcher wrote `term` for over the heard words: the one whose spoken side is what was heard, or is with a possessive "'s" aside, or else the one rule that writes `term` when no dictionary word of its own does, since the matcher then knew `term` only from that rule. It also writes a near miss of the heard words, so the spoken side need not match; a near miss of two rules writing the same word is neither's, and a word only recased, heard as it is written, is no rule's.

### D21. A message's watch results gathered before weighing

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.watched)

One watch's result: an edit the person made alone is weighed, off the main actor, and acted on; anything else is forgotten with the take. The watcher hands over the results of one message back to back, so all of them are gathered before the first is weighed, and the message's one notice is queued once the last is.

### D22. Only Dev logs the field text

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.learn)

Dev only, to trace a wrong or missed learn on the developer's Mac: the region before and after, as the watcher read it. Awaaz never logs field text.

### D23. Notice lists added words before a misfire

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.act)

Saves what the candidates teach: a rule, a pending fix, a revert against a rule, or a dictionary word, and what the take's line says of it; then adds to the message's notice, the words added before a rule in question.

### D24. Local word set guards a double fix

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.act)

The model reloads only after the loop, so a word fixed twice in one edit is added once.

### D25. Common words need repeated fixes before teaching

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning learn loop)

Common words wait for more fixes than most; until then the take's line says so, as it did when they never taught.

### D26. Two reverts in one edit count once

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.act)

One edit that changes a rule's words back in two places is one revert: counted twice, a single take removed the rule.

### D27. Revert marked only after it is counted

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.act)

Only once it is counted: a failed write leaves the next place to count it.

### D28. Added dictionary words shown with Undo

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.act)

Said in the pill with Undo, as a learned rule is: a word added unseen ("abaz", 2026-11-04) kept a mishearing in every take after it.

### D29. Take line keeps every added word

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.act)

The take's line keeps every added word, so one the notice never showed (a digit word, 2026-11-16) can still be found and undone.

### D30. Decision logs name words only in Dev

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.log)

Logs a candidate's decision code. The Dev build names the heard and written words, so a wrong learn or a missed one can be traced with `log show`; Awaaz keeps them private. A decision about the whole edit carries the whole region, which is the field's text, and is logged by its code alone.

### D31. Notices show only while fresh and in front

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.showWhenFree)

Shows the queued notices one at a time, each once no take is running and the pill is idle, while its message was sent under ten seconds ago and its app is still in front; otherwise its words are learned quietly. A take running meanwhile only delays it. The queue looks again only when a notice is queued, the pill goes idle, a take ends or a take starts over a shown notice, never on a tick, so freshness and the app in front are judged at the moment the pill is free. The words a cut took out are shown before anything queued (D201). It looks one main-actor turn after the event that woke it, never inside it (ADR 0011 D389).

### D32. A shown notice put back clears noticed

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning notice queue)

Shown, then put back by a take and never shown again: the line says it.

### D33. Notice owns Control Option Z only when newest

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.undoKeyPressed, FixLearning.take)

Control Option Z: the notice on screen takes it only when no paste is newer than the takes it covers, and its step is an undo or a put back, never a removal, nor the words of a cut, whose key the take coordinator answers (D201). Returns whether it did, so Undo Last Take runs otherwise. While the step it took still runs, deciding whether its word can be put back or putting it back, both of which wait on the field's app (ADR 0005 D254), the notice keeps the key and a press does nothing: the press is meant for the notice still on screen, and Undo Last Take there would act on the whole take under it. A take's start ends that hold (D18).

### D34. Notice undo leaves the text alone

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.undo)

Undo on the notice: removes each rule and dictionary word it added and puts back any learned rule one replaced; the store adds the pair to never learn on its second undo. The text is left alone; Put back is offered when the fixed word is provably still where it was.

### D35. Line Undo restores replaced rule, never learns twice

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.undoLearned)

Undo on a take's line, for a word learned with no notice: the notice's Undo for that one word, which puts back any learned rule it replaced and on a second undo of the pair never learns it. No pill follows; the line goes with the word.

### D36. Removing a learned rule adds never learn

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.remove)

Remove on the notice about a rule, as Remove on the Dictionary page: a learned rule's pair goes on never learn.

### D37. Take lines repeat only what no notice said

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.setNoticed)

Notes whether a notice said what the takes' fixes taught, so their lines say it only when it did not.

### D38. Learned rule reach read off the main actor

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.refreshReach), `Sources/Awaaz/Take/TextRules.swift` (TextRules.reach(_:))

Reads which learned rules feed the matcher, off the main actor.

### D39. Written side may carry a neighbouring word

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.written)

The written side a decision names, when it names one: a fix of common words is learned with a word beside it, which the typed words alone leave out.

### D40. Take text is a selectable, read-only NSTextView

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (FixableTextView)

A take's final text as AppKit draws it, selectable and not editable, so the selection can be read and anchored to: Return with words selected, or Always write as... in the context menu, asks for the fix popover through `onFix`. A selection made with the mouse snaps to whole words and, once the mouse is up, is offered to the Fix bar through `onMouseSelection`.

### D41. super.mouseDown tracks until mouse up

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (FixableTextView.mouseDown)

Tracks the mouse until it comes up, as NSTextView does, then snaps what was selected to whole words; a double-click has selected a word already.

### D42. Return key codes include keypad Enter

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (FixableTextView.returnKeys)

Return, and Enter on the numeric keypad.

### D43. Word snap widens to words, keeps punctuation

Where: `Sources/Awaaz/FixAWord/WordSnap.swift` (WordSnap)

A selection in a take's text snapped to whole words: an end that falls inside a word moves out to that word's edge, and whitespace at either end is dropped, so a drag that starts or stops mid-word still selects the words the fix is for. Punctuation beside a word is left as the selection has it.

### D44. Restore drops fixes older than their rule

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.restore)

Learning a rule spends the pending fixes of its heard words made before it, so a fix older than its heard words' learned rule stays gone: back, it would teach the rule again. A fix made after the rule, as one spelling it otherwise, comes back.

### D45. Take lines read the current dictionary

Where: `Sources/Awaaz/History/TakeLine.swift` (TakeLine)

One line under a take's text on the Takes page, in the hint style: what learning from fixes or the dictionary did to the take, with the one action that fits, and the words it refers to underlined in the text. A line reads the dictionary as it is now, so one whose word has since gone, or whose action was taken, goes.

### D46. Take lines skip what the notice already said

Where: `Sources/Awaaz/History/TakeLine.swift` (TakeLine.lines)

The lines for a take whose text is `text`: what its fixes did, oldest first, then one per rule or dictionary word that changed it, weighed against the rules and words there are now. A learned rule the notice already said, and a rule removed for being changed back, get no line of their own beyond the one saying so; an added word the notice said gets a short line that keeps Always write.

### D47. Same change twice makes one take line

Where: `Sources/Awaaz/History/TakeLine.swift` (TakeLine grouping)

The same words changed the same way twice make one line, both underlined.

### D48. Always write stays on the take line

Where: `Sources/Awaaz/History/TakeLine.swift` (TakeLine outcome text)

The notice said it was added; Always write is still only here.

### D49. A changed rule is not credited

Where: `Sources/Awaaz/History/TakeLine.swift` (TakeLine.line(for:records:words:))

A rule that writes something else now is not the one that changed the take.

### D50. Coordinator holds fix words until text updates

Where: `Sources/Awaaz/History/TakeTextView.swift` (TakeTextView.Coordinator)

Owns the popover and the highlight that marks the heard words while it is open, and remembers a fix's new words until the text view takes the fixed text.

### D51. Fixed range only matches the fix's own text

Where: `Sources/Awaaz/History/TakeTextView.swift` (TakeTextView.Coordinator.fixedRange)

Where the new words sit when `text` is the text the last fix made, once; any other text drops the fix, since the take changed another way.

### D52. No Add on the Never learn tab

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryHeader.swift` (DictionaryHeader.addButton)

Never learn only takes pairs off, so there Add is off.

### D53. Latest rule keeps heard side as saved

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryLearnSummary.swift` (DictionaryLearnSummary.Latest.heard)

The rule's spoken side, as it was saved, which undo is keyed by.

### D54. Learn strip counts come from the lists

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryLearnSummary.swift` (DictionaryLearnSummary.make)

The strip's state: the counts once learning has learned anything or a learned rule or never learn pair is there, and the how-to before then. Learned counts the rows the Learned tab lists and put back the pairs Never learn lists, the search aside, so the strip and the tabs never disagree; a word undone or removed leaves the first count for the second, or for the health line.

### D55. Strip counts come from lists, not health

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryLearnSummary.swift` (DictionaryLearnSummary.otherCounts)

The health counts for the line under the table, in the order the line reads them: what learning took back, and how often it fired. Learned and put back read in the strip, from the lists rather than these counts.

### D56. Dictionary reloads counts on appear

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage.body)

Learning saves rules while the page is closed; their counts are read again on the way in, with the sort picked last.

### D57. Remove All Learned is a clean slate

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage.removeAllLearnedButton)

Removes every learned rule after a confirmation: a clean slate, so none goes on Never learn and the same fixes can teach them again; rules typed by hand stay.

### D58. Removing a learned word blocks relearning it

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRows.swift` (DictionaryRows remove)

Removes a word a fix added and puts the pair it was learned from on Never learn.

### D59. Editing a learned replacement makes it typed

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRows.swift` (DictionaryRows.Edit.setReplacement)

Saved as typed: a learned replacement changed this way becomes the person's own.

### D60. Health line shows whether learning is guessing

Where: `Sources/Awaaz/Pages/Dictionary/LearnHealthLine.swift` (LearnHealthLine)

The line under the Dictionary's table counting what else learning from fixes has done since it came on, beside learned and put back in the strip above, so it is plain whether it helps: if undone, removed and reverted climb toward learned, it is guessing. One line when it fits, the counts under the lead when not.

### D61. Adding a pair by hand clears Never learn

Where: `Sources/Awaaz/Pages/Dictionary/NeverLearnTable.swift` (NeverLearnTable)

The Never learn list: the heard and written pairs learning from fixes never turns into a rule again, marked as the Dictionary marks them, and why. Remove takes a pair off, so it can be learned again; adding the pair by hand takes it off too, in the store.

### D62. Second undo of a pair means never learn

Where: `Sources/Awaaz/Pages/Dictionary/VocabularyModel.swift` (VocabularyModel.undoAddedWord)

Undoes a word a fix added for `heard`, as the notice's Undo does: the second undo of the same pair puts it on never learn.

### D63. Clean slate does not fill Never learn

Where: `Sources/Awaaz/Pages/Dictionary/VocabularyModel.swift` (VocabularyModel.removeAllLearned)

Removes every learned replacement and every word a fix added, a clean slate: none goes on never learn, so the same fixes can teach them again, and what the person typed stays.

### D64. Fixes privacy copy matches the first notice

Where: `Sources/Awaaz/Pages/PrivacyPage.swift` (PrivacyPage.fixesDetail)

What learning from fixes reads and keeps, in the first notice's words.

### D65. Learn from fixes off stops the watching

Where: `Sources/Awaaz/Pages/Settings/SettingsDictionarySection.swift` (SettingsDictionarySection)

The Dictionary group: whether Awaaz learns from the person's fixes to what it pasted (off stops the watching itself, not just the learning), and whether a take uses the words on screen.

### D66. First notice explains reading the field

Where: `Sources/Awaaz/Preview/PreviewNotice.swift` (PreviewNotice.firstTimeLines)

The one-time lines the first notice ever carries, since learning is on by default.

### D67. Undo keys belong to the newest paste

Where: `Sources/Awaaz/Preview/PreviewNotice.swift` (PreviewNotice.added)

Words were added to the dictionary from the fixes to one message, in one take or several (1A, 1B, 1C). `ownsKeys` is whether Control Option Z undoes them, which holds while no paste is newer than the message's takes and the shortcut is still that one (D202).

### D68. Rule removal is never one keystroke

Where: `Sources/Awaaz/Preview/PreviewNotice.swift` (PreviewNotice.misfire)

The person corrected what a rule wrote: the question whether to remove it (1J). No keys: removing a rule is never one keystroke away.

### D69. A new take ends watches outside the focus

Where: `Sources/Awaaz/Take/FieldWatching.swift` (FieldWatching.takeWillStart)

The next take's hotkey went down: the watches in the focused element go on, every other watch ends with what its region holds now.

### D70. Own writes go through a relay

Where: `Sources/Awaaz/Take/FieldWatching.swift` (OwnWriteRelay)

Hands Awaaz's own writes to whichever watcher runs now. The paster and the undoer are made once and hold this, while the watcher itself is made when learning is turned on and stopped when it is turned off; with no watcher the writes go nowhere.

### D71. Paster and undoer report Awaaz's own writes

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.paster)

The paster and the undoer, each made once with what tells the field watcher of Awaaz's own writes.

### D72. Notice owns Control Option Z for newest paste

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.latestPaste)

The take whose paste is the newest, kept past an undo: a notice owns Control Option Z only while its take is this one.

### D73. Watches judged before the next paste

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyDown)

The watches are judged before this take's paste lands, and a notice makes way.

### D74. Joined pastes are not watched

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

A paste that took carried takes along is not this take's text alone, so fixes to it teach nothing.

### D75. Fixes are aligned word by word

Where: `Sources/AwaazWriting/FixAlignment.swift` (FixAlignment)

The words of a region of text before and after the person edited it, lined up word by word, never character by character, and the runs of words that differ.

### D76. Alignment word offsets UTF-16

Where: `Sources/AwaazWriting/FixAlignment.swift` (Word)

One word of a text and where it sits, in UTF-16 code units.

### D77. Hunk definition

Where: `Sources/AwaazWriting/FixAlignment.swift` (Hunk)

One run of words that differ: the words of the text before in `before`, and of the text after in `after`, either possibly empty. Unchanged words or the edge of the text lie on both sides of it.

### D78. Cap the word comparison at a million cells

Where: `Sources/AwaazWriting/FixAlignment.swift` (FixAlignment.mostCells)

The most cells the word-by-word comparison fills; past it the edit rewrote too much to be a fix, and comparing would only cost time.

### D79. Hunks via LCS with cap

Where: `Sources/AwaazWriting/FixAlignment.swift` (hunks)

The runs of words that differ between `before` and `after`, in order, from a longest common subsequence of equal words; nil when the middle that differs is too long to compare.

### D80. Same words ignores minor forms

Where: `Sources/AwaazWriting/FixAlignment.swift` (sameWords)

Whether `before` and `after` say the same words, apart from punctuation, spacing, a contraction, hyphenation, a possessive or a plural: "its" and "it's", "it is" and "it's", "e-mail" and "email", "cache" and "caches", "Etme" and "Etme's".

### D81. Contraction expansion keeps case

Where: `Sources/AwaazWriting/FixAlignment.swift` (expansion)

A contraction written out, "don't" as "do not" and "Won't" as "Will not"; any other word as it is. Case is kept, so a contraction never hides a change of case.

### D82. Neighbour separated by space only

Where: `Sources/AwaazWriting/FixLearner.swift` (Neighbour)

The change and an unchanged word beside it, with only a space between them.

### D83. Neighbours never cross punctuation

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.neighbours(of:among:before:after:shaped:final:))

A word across punctuation belongs to another phrase.

### D84. Only words pasted as heard teach

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner)

Provenance: only words pasted as heard teach, with the heard words as the heard side.

### D85. Fixes with digits never become rules

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

Digits have no sound to compare, but a word added on never learn, or a typo, is as stray as a common one.

### D86. Case-only fixes need an uncommon written form

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

A case-only change is a rule only for a written form that is not ordinary English, or that has capitals inside a word: "Claude MD", not "Mark".

### D87. Offer common-heard fixes as dictionary words

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

Adding the written word is the answer once. When it already is a dictionary word, the matcher has had its chance and never rewrites common words ("Evan" for "ayvon"), so the fix counts toward a rule as other common heard words do. The word must sound like what was heard, at most one sound apart ("Abyss" for awaaz), and not be a typo: a dictionary word is kept wherever the engine writes it, so a stray one ("abaz", 2026-11-04) kept every "Abaz" heard for awaaz.

### D88. Resplits and common words need repeated fixes

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

Words run together or split differently each time, and common heard words, teach only when the same fix is made again and again.

### D89. Repeated fixes may be one sound apart

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

Fixes made again and again may be one sound apart: "march" for "merge".

### D90. Real English heard words need a second fix

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

A heard word that is real English, if not a common one, may have been meant: "gimbal" is the word for a camera mount as often as a mishearing of a tool called "gimbax". Only a heard word the spell checker does not know ("Avas", "Zersell") learns at once.

### D91. Common heard words learn only with a neighbour

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.decide(_:in:knowing:))

They teach only with a heard word beside them, and only once fixed again and again: "read" for "reed" would rewrite every "read", and "more jet" for "merge it" is a mishearing only after "squash".

### D92. Phrase with neighbour, case lowered

Where: `Sources/AwaazWriting/FixLearner.swift` (phrase)

The change with the first unchanged neighbour heard together with it, as heard and as written: "squash march" and "squash merge". A capital the rule brings back, as at a sentence start, is lowered on the written side, so the rule follows the words' case.

### D93. Repeated rules weigh against every take

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.weigh(heard:written:oneFixEnough:repeated:in:knowing:))

The conflicts, the blast radius and the evidence, for a candidate that passed every gate about its words. `oneFixEnough` says one fix is enough when nothing conflicts. `repeated` is the change alone when the candidate is common heard words with a word beside them, which need more fixes, a smaller radius, and their share against every take with the common words in it, in any phrase: "read" left as heard most of the time is never learned.

### D94. Typo detection differs for capitalised words

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.isTypo(_:heard:knowing:))

Whether the written side looks like a typo the person made while fixing. The spell checker flags a word, then suggests the heard word, or a common word one letter away, for a word without a capital (a lowercase name such as "awaaz" draws far suggestions, "awaits", which are no sign of a typo); a capitalised word it does not know is most often a name, which is what a fix teaches, so it is a typo only when a suggestion is a dictionary word or the same word with two neighbouring letters swapped, as "Aetem" is for "Aetme".

### D95. Sound alike rule

Where: `Sources/AwaazWriting/FixLearner.swift` (soundAlike)

Whether `a` and `b` sound alike: the same non-empty phonetic key, or spellings close enough, as name variants are. Nil when either has no sound to compare.

### D96. One sound apart rule

Where: `Sources/AwaazWriting/FixLearner.swift` (oneSoundApart)

Whether the phonetic keys of `a` and `b` differ by one sound, and the longer has three or more: MRX for "march" and MRJ for "merge", MRJT for "more jet".

### D97. Worth a dictionary word

Where: `Sources/AwaazWriting/FixLearner.swift` (worthAWord)

Whether the written words are worth a dictionary word: one of them is not common English, or has a capital inside it.

### D98. Resplit everyday words teach no rule

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.resplitsEverydayWords(_:heard:pasted:))

Whether a written side of two or more words holds an everyday word that was not heard: the engine ran words together or split them, as "unproductionalizing" for "and productionalizing", and what it writes for that run of sounds differs every time, so no rule fixes it. A capital of the word's own makes it part of a name, "Claude Code"; one it only took over from the pasted word, at a sentence start, does not.

### D99. Normalize browser characters at equal length

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.normalized(_:))

`text` with the characters a browser field swaps in put back, each for one of the same length so offsets still hold: curly apostrophes, non-breaking spaces, and the object marks that stand in for mentions and emoji.

### D100. Strip possessives but keep plurals

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.stripped(_:))

`text` without a possessive "'s" on its last word, so "Etme's" teaches "Etme". A plural "s" stays: only an apostrophe tells it from a word that ends in "s", as "Postgres" does, and a plural only changes how the rule is keyed, not whether it is right.

### D101. Removing a fix-added word goes to Never learn

Where: `Tests/AwaazE2ETests/DictionaryTests.swift` (aWordAFixAddedIsLearnedAndGoesOnNeverLearn)

A word a fix added reads where it was learned, and removing it puts its pair on Never learn, as a learned rule's does; a word the person typed reads Added by you.

### D102. Always write as saves a typed rule

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes.alwaysWriteAsFixesTheTakeAndSavesTheRule)

Fix a word on the open take: select the heard words, press Return for the Always write as popover, write them as they should be, and press Always. The take's text changes and the Dictionary gains the rule as one the person typed, not a learned one: learning weighs only edits made to pasted text in another app. Possibly flaky; see `.keysToProcess`.

### D103. Multi-take message reports together

Where: `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (threeTakesInOneFieldReportTogetherWhenSent)

One message dictated in three takes, each pasted after the last, a word in the first fixed after the third landed, then sent: every take reports, the first with the fix.

### D104. Typing over a word starts inside

Where: `Tests/AwaazInsertTests/WatchedRegionTests.swift` (WatchedRegionTests)

The last word selected and typed over: its first letter replaces it, the rest follow.

### D105. Undos count by the change

Where: `Tests/AwaazStoreTests/LearningStoreTests.swift` (LearningStoreTests.theSameChangeUndoneInTwoPhrasesIsNeverLearned)

Undos count by the change: one phrase undone once and another with the same change undone once is the change undone twice.

### D106. Editing a learned rule makes it typed

Where: `Tests/AwaazStoreTests/LearningStoreTests.swift` (LearningStoreTests.editingALearnedRuleMakesItTypedAndKeepsItsHistory)

Its firings and reverts stay; where and from which take it was learned go, since the person typed it now.

### D107. Relearned rule forgets earlier undo

Where: `Tests/AwaazStoreTests/LearningStoreTests.swift` (LearningStoreTests)

Nothing goes on never learn, and the earlier undo is forgotten: one more undo of the same rule, learned again, does not never learn it.

### D108. Pair let back starts from no undos

Where: `Tests/AwaazStoreTests/LearningStoreTests.swift` (LearningStoreTests.aPairLetBackInStartsFromNoUndos)

A pair taken off never learn starts over: its next single undo is one undo, not the third.

### D109. Deleted take drops its pending fixes

Where: `Tests/AwaazStoreTests/LearningStoreTests.swift` (LearningStoreTests.deletingATakeDropsItsPendingFixes)

A deleted take's pending fixes hold its words, so they go with it; another take's stay.

### D110. Strip counts what Learned lists

Where: `Tests/AwaazTests/DictionaryLearnSummaryTests.swift` (DictionaryLearnSummaryTests.theStripCountsWhatTheLearnedTabLists)

Learning learned four words and the person put one back, which left Learned for Never learn: the strip counts the three rows Learned lists and the one put back, not the four the health counts have seen.

### D111. Imported learned rule still learned

Where: `Tests/AwaazTests/DictionaryLearnSummaryTests.swift` (DictionaryLearnSummaryTests)

An imported learned rule is not in the health counts, but it is still learned.

### D112. Filter does not narrow snippets

Where: `Tests/AwaazTests/DictionaryListingTests.swift` (DictionaryListingTests)

Snippets and Never learn are not the filter's to narrow.

### D113. Equal or empty written side saves word

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

New rows: equal or empty Written as saves a word.

### D114. Matching sides turn rule into word

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

A replacement whose sides come to match becomes a word.

### D115. Removing a word removes matching rule

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

Removal. A word row removes a replacement saved with matching sides as well.

### D116. Word and rule may share heard side

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

A word and a replacement may share a heard side; editing either keeps it.

### D117. Words added by a fix say so

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests.aWordAFixAddedSaysSoAndListsAsLearned)

A word a fix added looked exactly like one the person typed, so "abaz" and a digit word sat in the dictionary unseen (2026-11-16).

### D118. Removing a learned word blocks relearning

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

Removing it puts its pair on Never learn; a typed word is only removed.

### D119. New written side keeps rule history

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

A new written side saves in place as typed, which keeps the rule's history.

### D120. Cell round trip saves nothing

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

The same sides, as a cell gives them back without the history, save nothing.

### D121. Remove all learned is a clean slate

Where: `Tests/AwaazTests/DictionaryRowsTests.swift` (DictionaryRowsTests)

Remove all learned words is a clean slate: kubectl goes, nothing joins Never learn.

### D122. Take delete undo restores its fixes

Where: `Tests/AwaazTests/HistoryModelTests.swift` (HistoryModelTests.undoingADeleteRestoresWhatTheTakesFixesDid)

A deleted take's fixes go from the store with it, and come back with it.

### D123. Undo omits fixes a later rule spent

Where: `Tests/AwaazTests/HistoryModelTests.swift` (HistoryModelTests.undoingADeleteLeavesOutOnlyPendingFixesALaterRuleSpent)

Undoing a take's delete leaves out only the pending fixes a rule learned since spent, as learning it clears them. A fix that conflicts with a rule learned before it, kept for a second fix to spell the rule again, comes back, and so does a fix whose pair went on never learn, which clears nothing.

### D124. Learning tests use fake watcher

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests)

Learning from fixes through the coordinator: whole takes with a fake microphone, recognizer, focus and pasteboard, and a fake field watcher whose results the tests hand over as the watcher thread would, so nothing touches Accessibility.

### D125. Fixed word learned and announced

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aFixedWordIsLearnedAndAnnounced)

The person fixes one uncommon word where it was pasted and sends it: the rule is saved as learned, from the app the fix was made in, and the pill says so with the keys, and with the one-time lines since it is the first notice ever.

### D126. Insufficient fix kept as quiet evidence

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aFirstFixThatIsNotEnoughIsKeptQuietly)

A case-only fix of words one fix is not enough for is kept as evidence, quietly.

### D127. Correcting a rule is a misfire

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.correctingARuleIsAMisfire)

Changing what a rule wrote back counts against the rule and asks whether to remove it; the reverse is never learned. Remove takes it out and puts the pair on never learn.

### D128. Common heard word never becomes rule

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aFixOfACommonWordAddsTheWrittenWord)

An everyday heard word never becomes a rule; the written word joins the dictionary as a word, and the pill says so with Undo, which takes it out again.

### D129. Word undone twice goes on never learn

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests)

A word undone from its notice twice goes on never learn, as a rule undone twice does: the same fix a third time adds nothing. A word added for common heard words and one added for a fix with digits are undone alike.

### D130. Phrase undone twice is never learned

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aPhraseUndoneTwiceIsNeverLearned)

A rule learned from common words with the word beside them, undone twice, is never learned again: not the same phrase, and not the same change beside another word.

### D131. Twenty prior fixes make a repeated fix

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (madeBefore)

Fixes from other takes, enough that this one is the fix made again and again.

### D132. Change undone in two phrases blocked

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aChangeUndoneOnceInEachOfTwoPhrasesIsNeverLearned)

The same change learned in two phrases and undone once in each is the change undone twice: the second undo says so, and a third phrase with the change is not learned.

### D133. Word fixed twice in one edit

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.theSameWordFixedTwiceInOneEditIsAddedOnce)

One word fixed twice in one edit is one word added: the pill says one word, and Undo takes it out once.

### D134. Added word never hides a misfire

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aWordAddedBesideAMisfireStillAsksAboutTheRule)

A message that changes a learned rule back and adds a word still asks about the rule: the word is no reason to keep a wrong rule unquestioned.

### D135. Misfire question once hid added word

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aWordAddedBesideAMisfireStillAsksAboutTheRule)

Then the word it added, which the question once hid (a digit word, 2026-11-16).

### D136. Digit fix traced to its take

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aWordAddedForADigitIsTracedToItsFix)

A fix with a digit adds the written word with where it came from, and keeps it on its take, so it can be found and undone when no notice showed.

### D137. Fallback-heard takes never teach

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aTakeTheFallbackHeardIsNotWatched)

Words Parakeet v3 heard after Unified heard nothing never teach, so their paste is not watched.

### D138. Notice waits for a running take

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.theNoticeWaitsThroughTheNextTakeAndShowsAfter)

A fix judged while a take runs waits for the take and the pill, then shows.

### D139. Undo key stays Undo Last Take

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests)

The newer take pasted, so Control Option Z stays Undo Last Take.

### D140. Take over notice requeues it

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aTakeStartedOverTheNoticeShowsItAgainAfter)

A take that starts while the notice shows puts it back in the queue: it shows again once the take is done, and the word stays learned throughout.

### D141. One notice for one message

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.twoWordsFromOneMessageMakeOneNotice)

One message dictated in two takes, a word fixed in each, then sent: one notice for both words, Control Option Z undoes them since no paste is newer, and Undo removes both.

### D142. Notice counts from the send

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.theNoticeIsFreshFromTheSend)

The notice counts from the send, not the fix: a word fixed long before the message went still gets one, and a message sent long ago is learned quietly.

### D143. Undo key belongs to newest notice

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.theUndoKeyIsTheNoticesWhileItsPasteIsTheNewest)

Control Option Z belongs to the notice while its paste is the newest: the press undoes the word, not the paste, and a second press puts the old word back where it is.

### D144. Undo with a newer paste

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (theUndoKeyStaysUndoLastTakeWhenANewerPasteExists)

With a newer paste, Control Option Z undoes that paste and leaves the word learned.

### D145. Undo restores the replaced rule

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.undoPutsBackTheLearnedRuleItReplaced)

Undo of a rule that replaced a learned one puts the earlier rule back and says which.

### D146. One-time lines show once

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.theOneTimeLinesShowOnce)

One notice per paste, and only the first notice ever carries the one-time lines.

### D147. Word notices go quiet after three

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aLearnedRuleIsAnnouncedAfterNoticesGoQuiet)

After three notices in ten minutes a fourth word is added quietly, but a learned rule still gets its notice.

### D148. Fix outcome kept on its take

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.whatAFixLearnedIsKeptOnItsTake)

What a fix did is kept on its take: a word learned with a notice is noted as said, and one learned quietly, its message sent long ago, is not, so its take's line says it.

### D149. Everyday word kept for Always write

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.anEverydayWordIsKeptOnItsTake)

An everyday heard word is kept on its take with the word added, for its line's Always write; everyday words on both sides are kept as nothing learned.

### D150. Removed rule kept for Add it back

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aRuleRemovedForRevertsIsKeptOnTheTake)

A learned rule changed back a second time is removed, and kept on the take that changed it back, for its line's Add it back.

### D151. Two reverts in one edit count one

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aRuleChangedBackTwiceInOneEditCountsOneRevert)

One edit that changes a rule's words back in two places is one revert, so a rule never changed back before is still there after it.

### D152. Matcher-written rule word counts firing

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aLearnedRuleTheMatcherWroteForCountsAFiring)

A learned rule whose word the matcher wrote first, as it does for most of them, still counts as fired.

### D153. Matcher rules read off main actor

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests)

The learned rules the matcher may use are read off the main actor.

### D154. Possessive or near miss is firing

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests)

A rule's word the matcher wrote over the heard words with "'s", or over a near miss of them, is the rule firing too: the matcher knew the word only from the rule.

### D155. Near miss of two rules fires neither

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aNearMissOfTwoRulesWritingTheWordCountsForNeither)

A near miss of two rules that write the same word is neither rule's firing; the one heard as said is.

### D156. Recased word is no rule firing

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aRecasedWordIsNoRulesFiring)

The matcher recases a word heard as written, "kubernetes" for "Kubernetes": a rule that writes the word, from words never heard, did not fire.

### D157. Possessive spoken rule counts firing

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aRuleSpokenWithItsOwnPossessiveCountsAFiring)

A rule whose spoken side ends in "'s" is its own heard words, even when its written side is also a dictionary word.

### D158. Stored take keeps dictionary changes

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aStoredTakeKeepsWhatTheDictionaryChanged)

A stored take keeps what the dictionary changed in it, for the line that traces a word to its rule.

### D159. Take lines weigh against current dictionary

Where: `Tests/AwaazTests/TakeLineTests.swift` (TakeLineTests)

The lines under a take's text: what its fixes did and what the dictionary changed in it, weighed against the dictionary as it is now.

### D160. Digit words keep a take line

Where: `Tests/AwaazTests/TakeLineTests.swift` (TakeLineTests.aWordAddedForADigitSaysSoWithUndo)

A word added for a digit kept no line, so when its notice never showed it was added without a trace (a digit word, 2026-11-16).

### D161. Learned count matches the Learned tab

Where: `Tests/AwaazUITests/FeatureTests.swift` (theStripCountsWhatTheLearnedTabLists)

The strip's learned count is the Learned tab's: a learned word put back (removed, so on Never learn) leaves both and is counted as put back, while the health counts still have it as learned.

### D162. Fake spell checker knows no words

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (known)

The words it knows; none by default, so a heard word counts as a mishearing.

### D163. Awaaz heard with a v

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (FixLearnerTests.fixesLikeTheFirstTryOfAwaaz)

Real fixes, 2026-10-04: the engine hears "awaaz" with a "v". The test's other two fixes use made-up words of the same shape.

### D164. Run together words learn nothing from one fix

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (FixLearnerTests.wordsRunTogetherTeachNothingFromOneFix)

A real fix, 2026-10-07: the engine ran an "and" into the next word, and the fix was learned as a rule and shown as "Added to your dictionary". Now it only waits, with a word beside it, for the engine to write the same run of sounds the same way again.

### D165. Squash merge learned on third take

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (FixLearnerTests.squashMergeIsLearnedInTheThirdTake)

Real takes, 2026-10-19: "squash merge it" comes up all the time, and the engine hears "merge" as words common English is full of.

### D166. Run in it goes back too

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (FixLearnerTests.squashMergeIsLearnedInTheThirdTake)

Real fixes, 2026-10-21 and 2026-10-22: the "it" the engine ran into the mishearing goes back too.

### D167. Common word fixed into dictionary word

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (FixLearnerTests.aCommonWordFixedIntoADictionaryWordIsLearnedInTheThirdTake)

Real takes, 2026-10-12 to 2026-10-26: the engine hears "ayvon" as the name Evan, the matcher never rewrites a common word, and each fix only offered "ayvon", already a dictionary word, so seventeen fixes taught nothing.

### D168. Read is never rewritten to reed

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (FixLearnerTests.readIsNeverRewrittenToReed)

The case the gate is for: "read" fixed to "reed" a few times, and "read" said and meant in takes all around them.

### D169. Candidate knows paste and heard sites

Where: `Tests/AwaazWritingTests/FixLearnerTests.swift` (aCandidateKnowsWhereItsWordsWerePastedAndHeard)

A candidate knows where its words were pasted and what was heard there: without a possessive, and not at all when a rule wrote them.

### D170. Never-learn pairs match by the change alone

Where: `Sources/AwaazCore/NeverLearnPair.swift` (NeverLearnPair.matches(heard:written:))

a pair undone as the phrase "squash march" to "squash merge" is also "please march" to "please merge", and a pair kept as the change is also the change in any phrase.

### D171. Never-learn pairs: cleared by hand, stored keyed

Where: `Sources/AwaazCore/NeverLearnPair.swift` (NeverLearnPair)

A heard and written pair that learning from fixes never turns into a rule again: the person removed the learned rule on the Dictionary page, or undid it twice. A replacement they add by hand for the same pair clears it. Both sides are stored as `Replacement.key` gives them.

### D172. Shaped text origins, ranges in UTF-16 units

Where: `Sources/AwaazCore/ShapedText.swift` (ShapedText)

the heard words themselves, a dictionary word the matcher wrote, a replacement, a snippet or a spoken command. Learning from a fix reads it so that only words pasted as heard teach a rule, with the heard words, not the pasted ones, as the rule's spoken side. Every range counts UTF-16 code units, as Accessibility and NSRange do.

### D173. Edits without own input rule out learning

Where: `Sources/AwaazInsert/FieldWatchResult.swift` (FieldWatchResult.isAllUser)

False means other software touched it, which rules out learning.

### D174. One message id across its takes

Where: `Sources/AwaazInsert/FieldWatchResult.swift` (FieldWatchResult.message)

one message dictated in several takes.

### D175. Fallback engine words never teach rules

Where: `Sources/AwaazSpeech/SpeechRecognizing.swift` (SpeechRecognizing.lastFinishUsedFallback)

learning from fixes never learns from them.

### D176. Undos nearing learns means learning guesses

Where: `Sources/AwaazStore/LearnHealth.swift` (LearnHealth)

if undone, removed and reverted climb toward learned, it is guessing.

### D177. Learned words reach near misses at once

Where: `Sources/AwaazStore/ReplacementRecord.swift` (ReplacementRecord.feedsMatcher)

and for a learned one until the person has changed its output back. A learned word reaching near misses at once is the point of learning it: in three takes (2026-10-04) Parakeet wrote a dictionary word three ways, each a sound or two off, and a rule per spelling fixed none of the next. The tests use a made-up word of that kind, Zercel, heard as "zersell", "zersel" and "zersal". Common words like "Edna" stay out of its reach anyway.

### D178. Learned rule reverts feed the health line

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.recordRevert)

the person changing what it wrote back. A learned rule's revert counts toward the health line too.

### D179. Learned rule firings feed the health line

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.recordFirings)

a learned rule's firing counts toward the health line too.

### D180. Noticed outcomes get shorter Takes lines

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.setFixOutcomesNoticed)

a learned rule or added word the notice showed gets a shorter line or none, and one whose notice never showed after all gets its full line.

### D181. Clearing learned rules is a clean slate

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.removeLearnedReplacements)

a clean slate, so none goes on never learn and their undos are forgotten, and the same fixes can teach them again. What the person typed, never learn and the pending fixes stay.

### D182. Removing a learned rule counts toward health

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.removeReplacement)

so a fix never teaches it again. Removing a learned rule that way counts toward the health line.

### D183. Added word undos count like rule undos

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.undoAddedWord)

removes it, and counts the undo against the pair as `undoLearned` does.

### D184. Second undo, not first, adds never learn

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.undoLearned)

The second undo of the same pair adds it to never learn; one undo alone does not.

### D185. Typed rules never overwritten, evidence spent

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.learnReplacement)

A typed rule for the same heard words, in any case, is never overwritten; a learned one is replaced, keeping its written side for undo. The pending fixes for the heard words were the evidence and are spent.

### D186. Second undo of a pair adds never learn

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (LearnUndoOutcome.undone)

`neverLearn` is true when this was the second undo of the same pair, which adds it to never learn.

### D187. Typed rules always win over learned ones

Where: `Sources/AwaazStore/TakeStore+Vocabulary.swift` (TakeStore.setReplacement)

Fix a word, the Dictionary page and an import all save this way. A typed rule always wins: it replaces a learned rule whose spoken form differs only in case, and clears the pair from never learn. Changing a typed rule keeps its history; changing a learned rule with the same spoken form makes it typed, added now, and keeps its firings and reverts; what only a learned rule has, the app and take it was learned from, goes.

### D188. Removing an added word blocks relearning

Where: `Sources/AwaazStore/TakeStore+Vocabulary.swift` (TakeStore.removeLearnedWord)

so the same fix never adds it again. A word with no learned pair is only removed.

### D189. Run together fixes need a heard neighbour

Where: `Sources/AwaazWriting/FixDecision.swift` (everydayWritten)

and no unchanged heard word beside it could make a phrase to learn from repeated fixes.

### D190. Added words: matcher only recases or rejoins

Where: `Sources/AwaazWriting/FixDecision.swift` (addWrittenAsWord)

which the matcher only recases or rejoins. Common heard words add one only when they sound like it; the pill says so, with Undo.

### D191. Repeated fix needs words rarely left as heard

Where: `Sources/AwaazWriting/FixDecision.swift` (repeatedFix)

and the words almost never left as they were.

### D192. Correcting a rule never teaches its inverse

Where: `Sources/AwaazWriting/FixDecision.swift` (FixCandidate.misfire)

which counts against that rule and never teaches the inverse.

### D193. Everyday word rules start from heard words

Where: `Sources/AwaazWriting/FixDecision.swift` (FixChange.heard)

the rule a person makes from an everyday word starts from them.

### D194. Common words learn only with a neighbour

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.repeatedFixes)

Such a fix is learned with an unchanged heard word beside it, "squash march" for "squash merge", never as the common words alone, which the person says and means far more often than not.

### D195. Words in many takes are said, not misheard

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.blastRadiusLimit)

Heard words already in more takes than this are more likely words the person says than a mishearing.

### D196. Two fixes and one untouched take fall short

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.fixShare)

two fixes and one take left as heard is not enough.

### D197. One edit in three admits name variants

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.closeSpelling)

One in three lets name variants through, as the made-up "Athlas" for "Atlas", and little else.

### D198. Single word pastes never teach

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.mostChanged)

A single-word paste changes all of itself, so it never teaches: too little context to tell a fix from a rewrite.

### D199. A mishearing spans at most a short phrase

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner.mostWords)

a mishearing spans a word or a short phrase ("a carrot" for "Acare"), never a clause.

### D200. Learner errs toward learning nothing, stays pure

Where: `Sources/AwaazWriting/FixLearner.swift` (FixLearner)

When in doubt it learns nothing: a wrong rule rewrites the person's text in every app from then on, while a missed one only costs another fix. It is pure: the field watcher supplies the text before and after, the take its provenance, and the store the dictionary and the evidence; the spell checker is the one outside party.

### D201. The words a cut took out are offered back by the same notice

Where: `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.tookOut, FixLearning.showQueued, FixLearning.Step.putWordsBack, FixLearning.putWordsBack, FixLearning.takeWillStart, FixLearning.undoKeyPressed); `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.tookOut); `Tests/AwaazTests/PutItBackTests.swift`

A take that lost words for good offers them back in the pill (ADR 0019 D19). That is the same thing a learned word's notice does: wait for the pill to be free, show for 4.5 seconds, hold while the pointer is on it, stay ten seconds for VoiceOver, take a click without taking the focus. So the offer goes through the same code, one more step beside undo, put back and remove, and there is no second timer, click target or announcement. It works with learning from fixes turned off, since it is about the cut and not about the dictionary.

It differs from a queued notice in three ways. It is shown first, since it is about the paste just made, and only then do queued notices follow. It is not weighed for freshness or the app in front (D31): it comes about half a second after its own paste. And a new take ends it for good rather than queueing it again (D18): by then the newest paste is about to be another one, and an offer about the one before would point at text the key no longer reaches. So a person who starts the next take within half a second never sees it; Takes still shows the take as it was heard.

The key is not the notice's. The offer leaves after 4.5 seconds but the key goes on putting the words back while the take is the newest paste, so the coordinator, which knows that, answers it (ADR 0019 D20), and the notice only answers its button.

### D202. The keys are drawn only while the shortcut is the one drawn

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.undoKeyIsDrawn); `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.show, FixLearning.showQueued); `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.aNoticeDrawsNoKeysOnceTheUndoShortcutIsAnother)

The notices draw Control, Option and Z, and VoiceOver reads "Control Option Z", but Undo Last Take can be set to another shortcut in Settings, or to none. Then the drawn keys did nothing, or something else. So both notices draw and read the keys only while the shortcut is Control Option Z; otherwise the button stands alone, and the shortcut the person chose works all the same. Drawing whichever shortcut is set was left out: the caps are three fixed glyphs, and a shortcut can hold keys with long names.
