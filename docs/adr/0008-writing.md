# ADR 0008: Writing

Status: accepted.

Context: How AwaazWriting shapes a transcript: spoken commands, replacements, snippets and the dictionary matcher. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0008 Dn`, where the comment was.

## Decisions

### D1. DictionaryReplay backs dictionary-replay.py

Where: `Package.swift` (DictionaryReplay target)

script/dictionary-replay.py: every stored take's text through the dictionary and the rules.

### D5. One-sided dictionary draft is a word

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryDraft.swift` (DictionaryDraft)

What the Add a word and Edit sheets hold: the two fields, the row they edit if any, and what saving them would do. A replacement needs one side: Written as alone is a word to know in any spelling, Heard alone is the same word; both make a replacement. A snippet needs both.

### D6. Words and replacements share one table

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRows.swift` (DictionaryRows)

The Dictionary page's mapping between the store's vocabulary and its two tables: words and replacements share the Replacements table, a word being a row whose two sides match.

### D7. Replacement rows deduplicated by id

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRows.swift` (DictionaryRows.replacements)

The Replacements table: every replacement and every word, sorted by the heard side. A replacement whose sides match reads as the word it is, and shows once when the same word is stored as well, so no two rows share an id. A replacement carries its history from `records` and a word from `words` when they have it.

### D8. Replacement save refuses a taken heard side

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRows.swift` (DictionaryRows.replacementEdits)

What saving a Replacements row takes: `old` is the row as stored, nil for a new one, and `edited` the row as edited, nil to remove it. Equal sides save as a word, an empty Written as side too; changing a row from one kind to the other removes the old entry. A row without a heard side is not saved. `rows` is the table as stored: a heard side that another row already has is refused, since the store would write over that row. Removing a learned row puts its pair on Never learn, an edit never does; a learned row saved with a new written side becomes the person's own.

### D9. Removing a matched-sides row removes both kinds

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRows.swift` (DictionaryRows.removal)

What removing a stored row takes. A row whose sides match may be a word, a replacement saved with both sides the same, or both, so it removes both. With `neverLearn` the pair the row was learned from goes on Never learn.

### D10. Dictionary matching is English only

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.dictionary)

The dictionary's words and replacements as the take started, put back into what the engine heard; nil when the take is not in English, which the matcher does not know.

### D11. Preview shows dictionary-corrected words live

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.reflect)

Dictionary words show as they will be pasted, from the first time they are heard.

### D12. Dictionary runs before shaping in every mode

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.shape), `Sources/Awaaz/Take/TextRules.swift` (TextRules.take(_:mode:dictionary:))

Puts the dictionary words into the transcript, then shapes it. The dictionary goes first so a replacement can still override what it wrote, and in every mode, raw included: it stands in for the bias the engine never had, so it is part of hearing the take. The stored raw transcript stays as the engine heard it. The take keeps where each part of the text came from, for learning from a fix to it and for counting which rules fired.

### D13. Copied span parts merge with their origin

Where: `Sources/AwaazCore/DictionaryChange.swift` (DictionaryChange)

A pass that copies part of a span keeps its origin and what it was written over.

### D14. Heard spans copy offsets unit for unit

Where: `Sources/AwaazCore/ShapedText.swift` (ShapedText)

A heard span is copied unit for unit, so an offset into it is the same offset into the transcript; spans that touch are contiguous in the transcript only when the passes removed nothing between them, which the joined range must then check.

### D15. Common words list from wordfreq, binary searched

Where: `Sources/AwaazWriting/CommonWords.swift` (CommonWords)

The most frequent English words, for the dictionary matcher's guard: a run of the text made only of these is ordinary English, which a near miss never replaces and a single dictionary word never recases. It runs deep enough to hold the ordinary words a dictionary may share, as "cursor" is both a word and the Cursor editor, so it holds frequent names such as "claude" too, which then stay as the recognizer wrote them. The 29,665 most frequent words of wordfreq 3.1.1's English list (its data is CC BY-SA 4.0, github.com/rspeer/wordfreq), letters and apostrophes only, about 238 KB. They are one sorted string, searched by halves: an array literal this long slows the build, and hashing every word into a set took 30 ms, too long for the main actor at hotkey down.

### D16. Common words lookup needs lowercase

Where: `Sources/AwaazWriting/CommonWords.swift` (contains)

Whether `word`, lowercase, is in the list.

### D17. Split the word list as bytes

Where: `Sources/AwaazWriting/CommonWords.swift` (CommonWords.all)

Split as bytes, which is far faster than as characters; nearly every word is short enough to be a small string, stored inline.

### D18. Word list kept in code point order

Where: `Sources/AwaazWriting/CommonWords.swift` (CommonWords.list)

In code point order, which is how Swift orders these ASCII words.

### D19. Near miss minimum letters

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (nearMissLetters)

The fewest letters a run and a dictionary word need before a near miss counts.

### D20. Near miss distance rule

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (nearMissDistance)

How far a near miss may be spelled from the dictionary word: letter edits per letter of the longer of the two, and at most this many edits. One edit in four or more letters.

### D21. Wider reach for accent-folded near misses

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.accentMissDistance)

A single uncommon word that sounds like a single dictionary word once an accent's merged sounds are folded (`PhoneticKey.accentFolded`) may be spelled further off: "Avas" is three letters from "awaaz". Both must still be uncommon words, so the reach stays narrow.

### D22. Dictionary terms before screen terms

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (dictionaryCount)

How many of `terms` are the dictionary's; the rest came from the screen.

### D23. Screen terms by sound for reach

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (screenBySound)

The single-word terms on screen by sound, accent-folded sound and loose sound (`looseSound`), for the reach only they have.

### D24. Forms keyed without spaces or hyphens

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (byForm)

Term indices by each way the term is spelled, lowercase, without spaces or hyphens.

### D25. Folded sound for uncommon words only

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (byFoldedSound)

Single uncommon words by their accent-folded sound, for the wider near misses.

### D26. Written dictionary words kept

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (written)

The dictionary words as written, which the text keeps wherever it already has them.

### D27. Glued dictionary words

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (gluedTerms)

The dictionary's words glued together by punctuation, as "flayt.md" is.

### D28. Screen words match only via screenMatches

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher init)

A screen word reaches a heard word only through `screenMatches`.

### D29. Common dictionary words get no near misses

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.init(words:screen:))

An ordinary English word's near misses are mostly ordinary English too, as "chroma" is for Chrome: such a dictionary word is only recased or rejoined.

### D30. No run starts or ends inside a glued word

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.corrected(_:))

Words glued together by punctuation without a space, as in "flayt.md", "executor.sh" or "a/b", are one word to the reader: no run starts or ends inside one.

### D31. Never change part of a written dictionary word

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.corrected(_:))

A run may hold a dictionary word as written only whole, as "Claude" in "Claude code" for "Claude Code"; it never changes part of one.

### D32. Written glued words never swap

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.corrected(_:))

A glued word the dictionary has as written stays, even where another glued dictionary word sounds like it: "float.md" and "flayt.md" never swap.

### D33. Line break counts as a sentence start

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.startsSentence(at:in:))

Whether the text at `start` begins a sentence. A line break is whitespace too, so it is looked for before the rest is skipped.

### D34. Glued part sound rule

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (soundsLike)

Whether the heard part of a glued word may stand for the dictionary's: letters only, the same sound, beats and first letter. "clot" (KLT) is "claude" (KLT); "crowd" (KRT) is not.

### D35. Written runs are protected

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (writtenRuns)

The runs of words that already are a dictionary word as written, which stay as they are. They are kept by their first word, so a run is checked only against the few that could overlap it: checking every one took 92 ms of CPU time for a 9,600-word take of one dictionary word repeated, with that word in the dictionary, and 35 ms by first word (optimized build, median of three runs, 2026-12-05).

### D36. Digits read as words match exactly only

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.matches(for:source:range:startsSentence:followsName:))

A digit is also read as the word it says, so "5trox" and "5 trox" are spelled like fivetrox: an exact spelling only, never a near miss.

### D37. Single dictionary words never make common words

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.matches(for:source:range:startsSentence:followsName:))

A word that is spelled the same is only recased or rejoined, which a dictionary word of several words always may do. A single dictionary word may not make a common word of its own, or recase a common word the text has.

### D38. Sounded-out form must not be common English

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.matches(for:source:range:startsSentence:followsName:))

Its sounded-out form must not be ordinary English: "ex code" stays, for "Xcode".

### D39. Screen words only rejoin in runs

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher)

A screen word only rejoins here; a single word is `screenMatches`'s.

### D40. Near misses keep their digits

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.matches(for:source:range:startsSentence:followsName:))

The sound ignores digits, so a near miss must keep them: "Qorra3" is not "Qorra".

### D41. Rules for screen-word replacement

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:))

The words on screen that may replace a single heard word, a few letters apart at most, when the word neither gains nor loses an ending ("repo" is not "repos"). An uncommon heard word may become one with the same or a loose sound, as "clawed" (KLWT) does "Claude" (KLT), starting with the same letter, or both with a vowel, when the screen shows the heard word less than half as often. A common one needs the same sound, and becomes only a dictionary word or a capitalised name with its first letter: "cloud" becomes "Claude", "tender" never becomes "tendor". An everyday one takes more than a label (D157), and an everyday word on screen is a name only when it is also in the dictionary or given outright (D156). Recasing is for names: "dresk" becomes "Dresk", "done" never "Done". A common word right after another name stays: "Google's Cloud" and "Railway Cloud" name a cloud. Each match ranks behind any dictionary match over the same words.

### D42. Contractions never become screen words

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:))

A heard apostrophe left in `source` is a contraction the engine heard, which the screen word would drop: "Let's" became "Leads" with a Leads page on screen (2026-11-04), and "don't" "Dundee" with Dundee in the chat.

### D43. A name is capitalised and nothing more

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:))

Capitalised and nothing more: "TODOs" is no name for "today's".

### D44. Screen matches need the same syllable count

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:))

The sound key drops vowels, so "sent", "sound" and "signed" are all "Sonnet" (SNT): the beats must match too.

### D45. Screen frequency ignored for common words

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:))

How often the screen shows the heard word says nothing here: a thread about Claude quotes "cloud" as often as it names Claude (2026-11-03, where it kept every "cloud code"), while the speaker meant Claude about 9 times in 10.

### D46. Follows-name rule

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (followsName)

Whether the word at `index` in `words` comes right after a name in the same sentence: a possessive ("Google's"), or a capitalised word that does not start the sentence ("use Google Cloud"), other than "I".

### D47. Syllable count heuristic

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (syllables)

About how many syllables `word`, lowercase letters, has: its runs of vowels, less a silent final "e" ("Claude" has one) and an "ed" or "es" that adds no beat ("signed" has one).

### D48. Loose sound drops w h y

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (looseSound)

A sound with its w, h and y sounds left out, which an accent adds or drops: "clawed" (KLWT) and "Claude" (KLT) are both KLT.

### D49. Shorter inner match wins over longer run

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.chosen(_:words:))

The matches to apply: closest first, then longest, then leftmost, never two over the same word. A run is dropped when a shorter run inside it matches the same dictionary word, so "a Etme" keeps its "a" and becomes "a Aetme", not "Aetme". The matches are indexed by dictionary word and first word, and the words already taken are marked, so choosing costs the same for each match however long the take. Checking each match against every other took 315 ms of CPU time for a 9,600-word take of one near miss repeated, with the word it misses in the dictionary, and 54 ms indexed (optimized build, median of three runs, 2026-12-05).

### D50. Join separators

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (joins)

Whether the separator between two words lets them be read as one run: spaces, or a hyphen with or without spaces, on one line.

### D51. Glue separators

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (glues)

Whether the separator between two words makes them one word to the reader, as the "." in "flayt.md" does: punctuation other than a hyphen, with no space.

### D52. Word worked out once

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (Word)

One word of the text, as the matcher compares it; worked out once per word, not once per run it is in.

### D53. Letters without possessive

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (letters)

Lowercase, letters and digits only, without a possessive "'s".

### D54. Digits spoken for matching

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (spoken)

`letters` with each run of digits written as the number it says: "fivetrox" for "5trox".

### D55. Common words ending in apostrophe s are not possessive

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.Word.isPossessive)

Ends in "'s", which the engine writes on the word it belongs to, and is no common word: a common one is a contraction, as "what's" and "where's" are, or a word's possessive the dictionary has no use for.

### D56. Term forms include letter names

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (forms)

Lowercase, letters and digits only: the written form first, then how it sounds when its first letter is said by name, "seevix" for "cvix".

### D57. Lowercase terms adapt case

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (adaptsCase)

An all-lowercase word, which follows the capital of a run at the start of a sentence.

### D58. Glued term parts

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (glued)

For a word glued together by punctuation without spaces, as "flayt.md" is: its parts, lowercase letters and digits, and what is between them. Nil for any other word.

### D59. Lowercase terms capitalise only at sentence start

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.Term.text(replacing:startsSentence:))

The text for `source`, following its capitalization when the term adapts case: all caps stays all caps and a capital first letter capitalizes the term. The word as it replaces `source`. An all-lowercase word, as "awaaz" or "cvix", follows a run in capitals, and takes a capital first letter only at the start of a sentence: the engine capitalises a word it took for a name ("Avas"), which the person writes in lowercase.

### D60. Digit-led run follows the sentence case

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher text(replacing:))

A run that opens with a digit has no capital to follow, so the sentence decides.

### D61. Unpronounceable starts are said by letter name

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.Term.sounded(_:))

The forms of a word whose first two letters cannot start an English syllable, as "cv" in "cvix" cannot: said with the first letter by name. Empty for any other word, and for one with no vowel after its first letter, an acronym like "MCP".

### D62. Letter names as recognizer writes

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (letterNames)

How each consonant is said on its own, as a recognizer writes it.

### D63. Phonetic key based on Metaphone

Where: `Sources/AwaazWriting/PhoneticKey.swift` (PhoneticKey)

How a word sounds, coarsely, after Lawrence Philips' Metaphone: consonants folded to the sound they make ("ph" and "f" alike, "c" as "k" or "s"), vowels dropped except a first one, which is always "A", silent letters ("kn", "wr", "gh" before a consonant) left out. Two words with the same key sound alike in English: "Etme" and "Aetme" are both ATM, "Claud" and "Claude" both KLT. Letters only; digits and everything else are ignored.

### D64. Fold only w into v for accents

Where: `Sources/AwaazWriting/PhoneticKey.swift` (PhoneticKey.accentFolded(_:))

`key` with the sounds an Indian English voice merges folded together, so a mishearing across them still sounds alike: "w" as "v" (Parakeet wrote "Avas" and "Avaz" for "awaaz", 2026-10-04). Only what real takes showed: folding "th" into "t" as well made the matcher write "ayvon" over a heard "Aitme", meant as Aetme.

### D65. Doubled letters sound once except cc

Where: `Sources/AwaazWriting/PhoneticKey.swift` (PhoneticKey.of)

A doubled letter sounds once, except "cc" as in "accent".

### D66. gh is hard at start or before vowel

Where: `Sources/AwaazWriting/PhoneticKey.swift` (PhoneticKey.of)

"gh" is hard at the start or before a vowel, silent otherwise ("night").

### D67. h heard only before a vowel

Where: `Sources/AwaazWriting/PhoneticKey.swift` (PhoneticKey.of)

Heard only before a vowel and not after one; "ch", "sh", "th" and "ph" are handled with their first letter.

### D68. Lists rule replaceable by profile

Where: `Sources/AwaazWriting/PromptBuilder.swift` (listsRule, cleanupListsRule)

The list sentence inside the cleanup prompt; profiles that forbid lists replace it. A rewrite appends its own list sentence or the no-lists one.

### D69. Screen words minimum letters

Where: `Sources/AwaazWriting/ScreenWords.swift` (fewestLetters)

The fewest letters a word needs: shorter ones sound like too many others.

### D70. Name uses threshold

Where: `Sources/AwaazWriting/ScreenWords.swift` (nameUses)

How often a common word must stand as a name before it counts as one.

### D71. Screen frequency guides correction

Where: `Sources/AwaazWriting/ScreenWords.swift` (seen)

How often each word is on screen, lowercase. A heard word the screen shows about as often as the word that would replace it was likely meant.

### D72. Name spelling inside sentences

Where: `Sources/AwaazWriting/ScreenWords.swift` (named)

How each word is spelled where it stands as a name, inside a sentence with a capital.

### D73. A common word stands as a name only by majority

Where: `Sources/AwaazWriting/ScreenWords.swift` (ScreenWords.standsAsName(asName:asWord:))

Whether a common word stands as a name: written as one at least twice, and more often than as an ordinary word. A chat thread writes names in lowercase now and then ("corrected cloud to claude", 2026-11-03, kept Claude off the list), while a word that is both ("ask Mark, then mark it done") is written both ways about as often.

### D74. Inflected common words

Where: `Sources/AwaazWriting/ScreenWords.swift` (isInflected)

Whether `word`, lowercase, is a common word with an ending the list lacks, as "merges", "rebuilds" or "verdicts" are: ordinary English, however rare the form.

### D75. Shaping passes build text and pieces together

Where: `Sources/AwaazWriting/ShapedPiece.swift` (ShapedPieces)

A pass's output as it is built, text and pieces together, so a pass writes it the way it wrote a plain string.

### D76. Spans carried through passes

Where: `Sources/AwaazWriting/ShapedPiece.swift` (passed)

This text after a pass that wrote `pieces`, each span carried through: a copied part keeps its spans, and a written part becomes one span over every heard word under it.

### D77. Adjacent heard spans rejoin after a pass

Where: `Sources/AwaazWriting/ShapedPiece.swift` (ShapedPiece append)

Heard parts that follow on in both texts are one span, as before the pass.

### D78. Heard range under a range

Where: `Sources/AwaazWriting/ShapedPiece.swift` (heardRange)

The transcript under `range` of this text: from the first heard word to the last, or an empty range where nothing heard lies under it.

### D79. Heard range per span origin

Where: `Sources/AwaazWriting/ShapedPiece.swift` (heardRange)

The transcript under `part`, a range inside this span: the same stretch for a heard span, which is copied unit for unit, and all of what any other span was written over.

### D80. Longest trigger first, replacements beat snippets

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.init)

Longest trigger first: more words, then more characters. Ties keep definition order, so a replacement beats a snippet with the same trigger.

### D81. Rules applied once left to right

Where: `Sources/AwaazWriting/Shaper.swift` (expand)

Applies every replacement and snippet once, left to right.

### D82. Triggers see through a possessive

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.match(at:in:using:))

The highest priority rule whose trigger starts at `start`, with the index of its last token and whether that token is the trigger's last word with "'s" on it. The engine writes "MV's" as one word, so a replacement for "MV" has to see through the possessive.

### D83. A removed word cannot own the possessive

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper rule match)

A removed word has nothing to own the "'s".

### D84. Tokens alternate words and separators

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper)

Tokens alternate between words and separators, so exactly one separator sits between consecutive words.

### D85. Replacement follows case

Where: `Sources/AwaazWriting/Shaper.swift` (text)

The text for `matched`, following its capitalization when the rule adapts case: all caps stays all caps and a capitalized first word capitalizes the replacement. The "'s" of a `possessive` match does not count, so "ATON's" is all caps.

### D86. A blank line is one command span

Where: `Sources/AwaazWriting/SpokenCommands.swift` (SpokenCommands)

A blank line is two line breaks put in by one command: one span.

### D87. Scratch that keeps the following whitespace

Where: `Sources/AwaazWriting/SpokenCommands.swift` (SpokenCommands)

The whitespace after the command separates what is left from what follows, unless nothing is left on the line.

### D88. Copied source in UTF-16

Where: `Sources/AwaazWriting/SpokenCommands.swift` (copied)

Copied from the input, this many UTF-16 code units in.

### D89. Transcriber punctuation after commands

Where: `Sources/AwaazWriting/SpokenCommands.swift` (trailingPunctuation)

What the transcriber puts after a command that is dropped with it.

### D90. Scratch that removes to sentence end

Where: `Sources/AwaazWriting/SpokenCommands.swift` (sentencePunctuation)

What ends a sentence in the text; "scratch that" removes back to the last one.

### D91. Command only when not longer phrase

Where: `Sources/AwaazWriting/SpokenCommands.swift` (commandEnd)

Where a command whose words end at `wordsEnd` ends, or nil when what follows makes the words part of a longer phrase.

### D92. Shaping splits text into word and separator runs

Where: `Sources/AwaazWriting/TextToken.swift` (TextToken)

A maximal run of word characters, or of everything else: how the shaping passes split text so that what they do not change is put back byte for byte.

### D93. Apostrophe inside words

Where: `Sources/AwaazWriting/TextToken.swift` (isWordCharacter)

Letters and digits make words; an apostrophe does too when it sits between two of them, so "it's" is one word and a quoted 'word' is not.

### D94. Typed rule counts when matcher writes it

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (aTypedRuleTheMatcherWroteForCountsAFiring)

A typed rule is given to the matcher too: when the matcher writes its word first, the rule still counts as fired.

### D95. Provenance path pastes byte for byte

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.provenanceLeavesThePastedTextAlone)

The provenance path pastes byte for byte what the dictionary and the shaper always did.

### D96. Matcher fixture of made-up names

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests.matcher)

Made-up names with misheard forms of the kinds the live engine writes, such as a split word, a first letter said by name or a near spelling, beside well-known names and everyday words that look like common words and must stay as heard.

### D97. Digits read as the word they say

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests digit test)

In one day (2026-11-16) Parakeet wrote a dictionary word with a number in its sound three ways, a digit glued on, a digit and a space, and all capitals, after a fix had added the word to the dictionary, and only the number spelled out came out right. The test uses a made-up word of that shape, fivetrox: "5trox", "5 trox" and "5TROX".

### D98. Replacement written side is matched

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests written side test)

The Dictionary page keeps words as replacements: what they write is matched too, here with made-up replacements and misheard forms.

### D99. Accent merged sounds reach uncommon word

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests accent test)

Parakeet's spellings of "awaaz" in real takes, 2026-10-04: a "v" for the "w".

### D100. Misheard file name part is matched

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests glued names test)

In real takes (2026-11-18) Parakeet wrote a dictionary file name with its name part as a common word that sounds the same, and the ".md" kept. The test uses a made-up name of that shape, flayt.md: "float.md", "flit.md" and "flat.md".

### D105. Replay decodes only what it reads

Where: `script/dictionary-replay/main.swift` (Take)

A stored take as `--export-takes` writes it, with only what the replay reads.

### D106. Dictionary changes rejoin splits, skip exact rewrites

Where: `Sources/AwaazCore/DictionaryChange.swift` (ShapedText.dictionaryChanges)

the parts of one a later pass split rejoined, and none where it wrote back the heard words exactly. A rule that took words out leaves no span, so no change.

### D107. Takes keep dictionary changes for tracing

Where: `Sources/AwaazCore/DictionaryChange.swift` (DictionaryChange)

One change the dictionary made to a take's text as it was shaped: a replacement's written side, or a dictionary word the matcher wrote over a near miss. A take keeps its changes so a word that looks wrong weeks later can be traced to the rule that wrote it, and removed from the take itself.

### D108. Rule key folds case and whitespace

Where: `Sources/AwaazCore/Replacement.swift` (Replacement.key(_:))

The shaper matches the spoken side case-insensitively, so two spoken forms with the same key are the same rule.

### D109. Replacement matching and capitalization rules

Where: `Sources/AwaazCore/Replacement.swift` (Replacement)

the spoken form is matched whole and case-insensitively, and an all-lowercase written form follows the spoken word's capitalization.

### D110. Dictionary matcher runs on English only

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.applies(to:))

its common words and its sense of how a word sounds are English, so it runs on English takes only.

### D111. Replacement written sides join the matcher

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.init(words:replacements:screen:))

the Dictionary page keeps a word to know as a replacement, its two sides matching or its heard side a way the engine gets it wrong ("Evon" written as "ayvon"), so what a replacement writes is a word the person wants in their text.

### D112. Dictionary matcher near miss and screen rules

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher)

Parakeet Unified hears English with no bias, so a dictionary word comes out as the sounds it is made of, as the tests' made-up names show: "Q7 desk" for "Q7 Desk", "Etme" for "Aetme", "see vix" for "cvix". The matcher looks at every run of one to three words joined by spaces or hyphens and writes the dictionary word over it when the run spells the word apart from case, spaces and hyphens, or misses it by a letter or two while sounding the same. Everything outside a replaced run is kept byte for byte, punctuation and spacing included. A wrong change is worse than a missed one. A near miss never replaces a run made only of common English words or one with a number in it, never adds or drops a digit, never reaches a dictionary word that is itself a common word, and needs four letters on both sides. Capitals the engine wrote for a name it heard as letters, as "RVA" for Arvia, are also read as those letters' names (D125), in runs of up to five words. A single common word is never recased, and text that already is a dictionary word stays. A run's last word is matched without a possessive "'s", which the dictionary word then keeps: "Etme's" becomes "Aetme's". A contraction ("don't", "what's") never becomes a word on screen. A word glued together by punctuation, as "flayt.md" is, is matched only whole and only against a dictionary word glued by the same punctuation. It becomes that word when at least one part is spelled the same and every other part sounds the same, with as many beats and the same first letter: "float.md", "flit.md" and "flat.md" become "flayt.md", and "fright.md", "see/vix" and "harbor.md" stay. The punctuation and the part spelled the same are the evidence a common word alone ("float") is not. Words found on screen when the take started (`ScreenWords`) count for that take only, and only as single words, apart from rejoining a split one ("drift lane" for "driftlane"). They, and the dictionary words on screen, may replace a single heard word that sounds the same, even a common one ("rover" for "Rovar" while the chat shows Rovar), unless the screen shows the heard word about as often, which then was likely meant: at least half as often as the word that would replace it. Less is most likely the same mishearing pasted before, in the thread the take answers. Measured on 2,314 real takes against a real window (2026-11-03): looser rules turned common words into screen words that sound the same but are no name, one in lowercase and one with capitals inside (in made-up words, "tender" into "tendor" and "basil" into "BaZil"), so a common word becomes only a dictionary word or a capitalised name with its first letter, and where a screen word and the dictionary both match, the dictionary wins.

### D113. Prompt is the cleanup prompt per profile

Where: `Sources/AwaazWriting/PromptBuilder.swift` (PromptBuilder)

The cleanup prompt (D136) extended per profile, swapped for a rewrite task in rewrite mode, plus the vocabulary, context and text.

### D114. Screen words capped, matcher reach grows

Where: `Sources/AwaazWriting/ScreenWords.swift` (ScreenWords.mostWords)

a long chat holds thousands, and the matcher's reach grows with every one.

### D115. Which screen words count and why

Where: `Sources/AwaazWriting/ScreenWords.swift` (ScreenWords)

for that take only. The right spelling of a misheard name is usually already on screen ("Claude" in the chat the take answers), and the engine has no dictionary of its own (vocabulary boosting was dropped on 2026-10-22: it swapped far more words wrongly than it fixed). Nothing here is stored; it lives as long as the take. A word counts when it is not common English ("Dresk", "mobbin"), or when the screen writes a common word as a name more often than as an ordinary word: "Claude" capitalised inside a sentence more often than "claude" in lowercase. An everyday word does not count by itself (D156). Only a capital right after a lowercase word says so ("I asked Claude"), and twice: one at the start of a line or a sentence, or in a run of capitals, says nothing, so labels and titles ("Settings", "New Thread", "Claude Code") never make one count, and a label read beside another ("3 unread Done") rarely does twice. A word in capitals is a heading or an acronym, never kept.

### D116. Dictionary matcher runs before shaping

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.shapedWithProvenance)

`transcript` as the engine heard it, cleaned of fillers and stutters in dictate mode when `locale` is English (D143), with the dictionary's words put in by `dictionary` when the take has one, then shaped. Its text is what the cleanup, then `dictionary.correct`, then `shape(_:mode:)` give.

### D117. Shaped spans cover the words they replaced

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.shape(_:mode:) for ShapedText)

the words a replacement or snippet wrote are one span over the words it matched, and the line breaks a spoken command put in are one span over the command.

### D118. Raw mode applies spoken commands only

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.shape(_:mode:))

Raw mode gets the commands only: its text is otherwise pasted as heard.

### D119. Shaper rules are whole word, longest first

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper)

whole-word, case-insensitive replacements and snippet expansion, longest trigger first, with the punctuation around a trigger kept.

### D120. Shared NSSpellChecker answers from any thread

Where: `Sources/AwaazWriting/SpellChecking.swift` (SystemSpellChecker)

It uses the shared NSSpellChecker, which answers from any thread.

### D121. Spoken commands and the whole phrase rule

Where: `Sources/AwaazWriting/SpokenCommands.swift` (SpokenCommands)

"new line" (or "newline") becomes a newline, "new paragraph" a blank line, and "scratch that" removes the sentence before it. Case-insensitive. A command is a whole phrase: it follows the start of the text or a character that is not a letter or digit, and is followed by the end of the text, by punctuation the transcriber added (dropped with the command), or by whitespace then a capital or the end of the text, so "scratch that idea" and "a new line of code" stay as spoken.

### D122. Shaped pieces count UTF-16 input units

Where: `Sources/AwaazWriting/ShapedPiece.swift` (ShapedPiece)

One part of what a shaping pass wrote: text copied from its input, or text it wrote over part of its input. Ranges count UTF-16 code units of the pass's input.

### D123. Text for other apps never expands snippets

Where: `Sources/Awaaz/Take/TextRules.swift` (TextRules.shaper(expandsSnippets:), TextRules.remote(_:locale:))

The store is encrypted so that other programs run by the same user cannot read it, and a snippet can hold anything the person keeps there, an address or a signature. If shaped text for a remote request expanded snippets, any program could read a snippet back by playing audio that says its trigger. So text for another app gets spoken commands, dictionary words and replacements, and never snippets; it never gets screen words either, since a remote request reads nothing from the app in front. Takes and remote requests build their shaper in this one place, and only a take asks for snippets.

### D124. A meeting line gets the dictionary and replacements, never commands or snippets

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.shapedLine(_:dictionary:))

A meeting line is a record of what people said on a call, and most of it comes from the call app's audio, from other people. A spoken command would act on it: anyone saying "scratch that" would delete the sentence before it, and "new line" or "new paragraph" would break the line, though nobody on the call was talking to Awaaz. A snippet would let anyone on the call put the person's address or signature into a transcript that is later copied out, the same risk as for another app's request (D123). So a line gets the dictionary's words and the replacements. Replacements follow the person's configured wording and can insert different text when the caller says a trigger. That behavior is kept for meeting lines. The entry drops snippet rules itself, so it holds whatever shaper its caller built. A meeting line is not a `TakeMode`: a take's mode is stored with it (`StoredTakeMode`) and carried through its phases, events and paste, and a meeting line is never a take, so a case there would be one every take's switch must handle and could never meet.

### D125. Letters said by name

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.lettersSaid(_:source:range:startsSentence:))

The engine writes a name it does not know as the letters it sounds like: it wrote three capitals for a dictionary name in a meeting test on 2026-12-04, and the tests use the made-up "RVA" for Arvia, said "ar-vee-uh", in that shape. A run of two to five capitals, as one word ("RVA"), one letter a word ("R V A", "R-V-A") or dotted ("R.V.A."), is also read as its letters' names (D126), "arvia", and that reading becomes a dictionary word only when it spells it exactly. Capitals mixed with longer words ("RV A") are words side by side, not one name, and letters match only as a whole run (D130). A run whose letters are a common word stays, which keeps the acronyms people say most (API, AWS, CEO, PR, URL, SQL, ML), since wordfreq holds them, as does one on the list of well-known acronyms (D129) or one the person's own dictionary, replacements or snippets use (D132). Only an uncommon single dictionary word is reached (D29), and only as it is written: the engine writes a common word it knows, and a recognizer spelling (D61) is the engine's sound for a word, not letters' names. With a name like Rvia in the dictionary, whose recognizer spelling is "arvia", "RVA" became Rvia in that shape in review on 2026-12-05; it stays. A near miss of the reading is never enough. The only real evidence is an exact reading, and in review on 2026-12-05 near misses turned acronyms on no list into names: "Our AML checks passed." became "Our Emel checks passed.", RTI and RTE became Arti, EDI Edie, EHR Achar and DBA Tibia. No list is complete, and each gap would err toward a wrong rewrite. Measured on 2026-12-04 and 2026-12-05 by replaying the person's takes. 4,651 real dictate takes with the person's dictionary plus that name, with or without 441 uncommon names from /usr/share/dict/propernames, came out exactly as before the letters rule. So did 248 capital runs from those takes and common acronyms, each said three ways (744 sentences), against that dictionary or those names. Against all 217,705 uncommon words of /usr/share/dict/words, 24 of the 744 changed on the first version, the eight acronyms of D129; none did once they were listed, nor with exact readings only (2026-12-05). Those word lists are light on given names, so an exact collision can still slip through until its acronym is listed.

### D126. Letter names as names spell them

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (letterSpellings)

How each letter's name is spelled inside a name, one way each: "ar", "vi" and "a" make "arvia" for "RVA". A name writes the vowel short ("vi", as in Arvia, not "vee"), so a reading letter by letter spells the name, where the recognizer's own spellings (D62) do not ("arveeay").

### D127. A dotted run's last dot

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.dotEndsSentence(_:next:))

The dot after the last of a run of dotted letters belongs to the letters, so it goes with them ("I met R.V.A. yesterday" becomes "I met Arvia yesterday"), unless it also ends the sentence: at the end of the text, or before a line break or a capital, past any closing quotes and brackets ("(I met R.V.A.) Then lunch" keeps it). Without looking past them, `She said, "I met R.V.A."` lost its full stop in that shape in review on 2026-12-04. An ellipsis keeps every dot: taking one turned "I met R.V.A... and then" into "I met Arvia.. and then" in that shape in review on 2026-12-05.

### D128. Matcher fixture for letters said by name

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests.lettersSaidByName)

Arvia, heard as "RVA", is a made-up name in the shape of the engine's spelling from a meeting test on 2026-12-04, three capitals for a name in the person's dictionary. Giarvia and Elenarvia stand for the other shapes: four letters one to a word, and five letters in one word.

### D129. Well-known acronyms stay

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (wellKnownAcronyms)

A run of capitals whose letters are a well-known acronym stays, even where its letters said by name spell a dictionary word (D125). wordfreq holds the acronyms said most (D29), but not every one said at work. The list is not complete and need not be: letters reach a dictionary word only by spelling it exactly, so it guards only those exact collisions. It holds the acronyms that collided in measurement or review, and business and software acronyms wordfreq lacks. While near misses still counted, AGI, CTO, EDA, TBA, SLA, SRE, KPI and DAU became agio, sitio, Edda, tibia, osela, esere, kapai and Diau against the 217,705 uncommon words of /usr/share/dict/words (24 of 744 acronym sentences, 2026-12-04), and none did once listed (2026-12-05). With ADT's exact reading, a given name, in the dictionary, "We use ADT for alarms." took that name in review on 2026-12-05; ADT, DPA, SMB, SOP, BAU, HRA, OTA, UAT, DAG and IRR were added then, and ZK and CNA when a review sweep of a hunspell word list through the readings found Zika and a company's name. To add one: its letters in lowercase, two to five of them, and a row in `knownAcronymsStay`, which puts the acronym's exact reading in the dictionary (KPI reads kapii), so the row fails without the entry.

### D130. Letters match only as a whole run

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.standsAlone(_:_:words:tokens:))

Capitals are read as letters said by name (D125) only as the whole run. A single capital beside them, joined by a space or hyphen, makes them part of longer letters, and a digit joined to them without a space makes them an identifier: in review on 2026-12-04, "X Y Z R V A" became "X Y Z Arvia" and "Set the value to RVA-2." became "Arvia-2" in that shape. The pronoun I is a single capital too, so "the RVA I met" stays: the rule cannot tell it from a letter, and a missed name is better than a wrong one (D112). A capital word with a digit in it ("RVA2") is never letters at all. A lowercase word joined by a hyphen marks an acronym too ("RVA-based", "RVA-compliant", "non-RVA"): a name rarely takes a word that way, and a wrong rewrite of words like "API-based" is worse than a missed "Arvia-based".

### D131. Initials before a name stay

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.beforeName(_:next:))

Capitals followed by a space and a capitalized word are a person's initials before their surname, dotted or not, with or without the last dot: with Jaarar in the dictionary, "J.R.R. Tavelmoor wrote it." became "Jaarar. Tavelmoor wrote it." in review on 2026-12-04, and "J R R Tavelmoor" and "JRR Tavelmoor" read the same. They stay. A dot after letters written without dots ends the sentence, so "Thanks, RVA. See you" still becomes "Thanks, Arvia. See you". A sentence that ends on dotted letters before the next one starts reads the same ("I met R.V.A. Then lunch") and stays too, since a missed name is better than a wrong one (D112); a line break or a closing bracket or quote between them shows the sentence ended (D127).

### D132. Letters the person's own words use stay

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.init(words:replacements:holding:screen:)), `Sources/Awaaz/Take/TextRules.swift` (TextRules.dictionary(for:screen:expandsSnippets:), TextRules.lineDictionary(locale:screen:reusing:))

Capitals stay as heard, even where their letters said by name spell a dictionary word (D125), when the person's own words use those letters: a dictionary entry, any replacement's spoken side, or the trigger of a snippet the take expands, as the whole entry or any one word in it, with or without a plural "s". An acronym in the person's dictionary then matches as itself (D112), even beside a name its letters spell: with RVA and Arvia in the dictionary, "R V A" becomes RVA and "R.V.A." stays, and with "RVAs" or "RVA guidelines" in it, "R V A" stays. The matcher runs before replacements and snippets (D116, D124), so in review with a name in the dictionary a replacement from its letters to what they stand for lost the letters to the name (2026-12-05), and so did a snippet triggered by them (2026-12-07); the tests show it with RVA, "recommended vitamin amount" and Arvia. Every replacement holds its letters, not only those that feed near misses: a learned rule joins the matcher only once its reach has loaded (ADR 0009 D38) and never after a revert (ADR 0009 D177), while the shaper applies them all. Holding only ever keeps letters as heard. A meeting line drops snippets (D124), so only replacements hold its letters.

### D133. One writer contract with three answers

Where: `Sources/AwaazWriting/Writer.swift` (Writer, WriterAnswer)

Every writer feature (cleanup on every take, rewrite the selection, change the last take, reply to what is on screen) calls one protocol: a `WriteRequest` in, a `WriterAnswer` out. The answer is one of write (text to type), answer (a reply to show, never typed) or cannot apply (a short reason), the three ways Claude Desktop's Quick Write result tool answers, so a question or a refusal from the model is never typed into someone's message. A writer runs in a task of its own that `GuardedWriter` starts, and should stop when that task is cancelled; it may keep computing after the guard has returned, which is why the guard lets only one write run at a time (D137). The contract lands before any model, with no caller: the model runtime goes in its own target behind it, and the take machine's writing step wires it in through the coordinator's parts once the coordinator refactor lands.

### D134. Writer guard thresholds start from Claude's and are re-tuned on the local model

Where: `Sources/AwaazWriting/WriteRule.swift` (WriterLimits)

All of the guards' numbers are one value, so they are tuned together. They start from what Claude Desktop's Quick Write does for its cleanup, as read from its app bundle in the Quick Write teardown: cleanup is skipped over 5120 bytes of transcript; it gets 4 s plus 4 ms per byte, capped at 9 s; and a cleaned text longer than 1.25 times the original plus 10 characters is thrown away. Hex, an open source (MIT) local dictation app, caps length at 1.5 times instead; Awaaz keeps Claude's 1.25 plus 10, because a cleanup only removes fillers and false starts and adds punctuation, so a faithful one is rarely longer than what was said, and the 10 characters cover the punctuation and capitals a short take gains. These are a cloud model's numbers and a different app's: re-tune all of them once the local model is measured on real takes inside Awaaz (the writer eval set and the warm wait per take), and record the new numbers here.

### D135. Protected tokens are one shared list

Where: `Sources/AwaazWriting/WriteRule.swift` (ProtectedTokens)

Numbers and negations are the words a writer most often gets wrong in a way that changes what the person meant, and that a reader may not notice: "3" becoming "4", or "not" dropped. They are one list, so the rewrite rules check them and a later cleanup tagger can mark the same words before the writer runs. A cleanup needs no list of its own: it may not change or drop either kind except as D136 allows. A negation is not, no, never, none, nobody, nothing, nowhere, neither, nor, without, cannot, or any word ending in n't, with a curly apostrophe read as a straight one. A number is any run of digits, apart from a list marker at the start of a line ("1." or "2)" before a space), which the prompt asks for when the speaker enumerates. The list comes from the safety layer of Hex, an open source (MIT) local dictation app.

### D136. A write must pass every rule or the text stays unchanged

Where: `Sources/AwaazWriting/WriteRule.swift` (WriteRule, Spoken), `Sources/AwaazWriting/SaidWords.swift` (SaidWords), `Sources/AwaazWriting/PromptBuilder.swift` (cleanupPrompt)

A write is checked against the text the writer worked on (the shaped text, or the selection in a rewrite) by rules in one table, each saying which modes it checks, the first broken rule named in the fallback. Every mode checks that the write is not blank while the input is not, and is not longer than the length cap (D134). A rewrite also checks that no run of digits was added, dropped or changed, that the count of negations (D135) is the same, and that the write does not open like a chat reply (yes, no, sure, okay, here is and the like) when the input did not open that way after its lead-ins, since a rewrite legitimately changes words and order.

A cleanup instead passes one structural check, `saidWords`: it may only delete certain kinds of words and change case, punctuation and line layout, and every word it keeps must have been said, in order. Both texts are lowercased and split on whitespace, with punctuation stripped from the ends of each word and apostrophes inside a word kept, so "it's" and "don't" are words, and a curly apostrophe reads as a straight one. A hyphen inside a word splits it, so "follow-up" for "follow up" keeps both words; the parts of a hyphenated word are never a repeat or an opener, so "so-so" and "well-known" stay whole. A word ending in "-" is marked a cut-off fragment, and the input notes which words end a sentence (. ? !) and which are followed by punctuation (, . ? ! ; :). A bullet or other token with no letters or digits is not a word, so "- " at the start of a line comes and goes freely. The write's words must be an in-order subsequence of the input's, so a changed, invented or reordered word is caught: "Send 1200 to account 500." for "send 500 to account 1200", "Do pay Alice and do not pay Bob." for "do not pay alice and pay bob", "I will do that for you." for "pick up the dry cleaning", and "Sure, ..." where "sure" was never said. Every input word the write does not keep must be deletable by one of these:

- a sound filler, anywhere: the cleanup's fillers (D142: um, uh, er, erm, ah, uhm, umm, uhh), and hmm and mm;
- a repeat: a run of up to 10 words said again right after, with no punctuation inside or after the first copy, as "we we should" or "i think i think"; "I said no. No one came." and "I said no, no one came" keep both their "no"s, a repeat made only of numbers, as "7 7 3 1", stays, since it may be part of a code, and a repeat that holds a negation stays, since "it's not not working" means it works;
- a restart: a fragment ending in "-", as "th- the plan". A word that only starts the next one, as "th the plan", stays, since "do not notify" has the same shape;
- a correction: a run of up to 10 words inside the input's current sentence, holding at least one word that is not a filler and no negation (D135), whose last word is followed by punctuation, then a cue (no, sorry, i mean, actually, wait, rather, or rather, scratch that, i meant), with "no" followed by punctuation too, then any fillers, then the kept repair, which must start with the very next word, as "green, no, um, yellow" becoming "Yellow.". A run of more than one word, not counting fillers and the cue words that end it (the "sorry" of "dana, sorry, i mean sam"), must be said again by the repair with at most one word changed, added or left out: a word edit distance of at most 1 between the run and the start of the repair, and when the repair is a word shorter, the run's first word kept. A self-repair restates the words it corrects with the change, as "we ship monday, i mean we don't ship monday", "two chairs, sorry, three chairs" or "to the main office, sorry, to the office", while a new clause after an apology or an aside shares little with the one before, so "I'll be late, sorry, I'll call you.", "The build is green, actually, the deploy failed." and "Go home, sorry, home is far." keep their first clause. A run of one word needs no restatement, since any word is one change from any other, but it may not be an answer or a hedge (yes, yeah, okay, sure, maybe, probably, fine, done and the like), so "Yes, sorry, I was on mute." keeps its "yes". Short runs stay ambiguous on purpose: "it's late, sorry, it's fine" and "I'm here, sorry, I'm late" are one change apart whether the speaker corrected themselves or apologized, and the words alone cannot tell which. A run that holds a number (digits, a number word, an ordinal, or half, quarter, dozen, couple, noon or midnight) must be repaired by words that hold one within one word more than the run, so "meet at 3, no, 4" passes and "the total is 40, actually, I checked twice" may not lose its 40; a cue with nothing kept after it stays, so "i said no" may not lose its "no" and "send the money no wait don't send it" may not become "Send the money.";
- openers at the very start of the input, after any fillers: so, and well, okay, ok, alright and all right when punctuation follows them, so "Well water is unsafe." keeps its "well";
- "you know" or "i mean" set off by a comma or a sentence edge on both sides, as "we just need to, you know, ship it";
- a spoken list cue, when the write numbers its lines 1. to k. (or 1) to k)) with no gap: before the first word of line m, the ordinal ("first" or "firstly" for line 1 and so on), "number" and the count ("number one" or "number 1"), or the count alone ("one" or "1") when punctuation follows it, as "number one milk number two eggs" becoming "1. Milk" and "2. Eggs". "I need one apple and two pears" cannot lose its amounts to a list. Markers not numbered exactly from 1 are words that must have been said, so "3. Order crates." for "order 3 crates" is caught.

Anything else deleted is a reject, which covers "like", "yeah", "honestly", numbers unless they are part of a fragment, a repeat that is not only numbers, a corrected run repaired by a number, or a list cue, and negations unless they are part of a fragment or are the cue "no".

The punctuation conditions are there because no, sorry, actually, wait, rather, well and okay are ordinary words far more often than cues or openers, and a correction may delete up to 10 words before its cue. Without them a write could drop "not" and pass: "I did not actually sign it." becoming "I did sign it.", "There is no budget for travel." becoming "Budget for travel.", "Do not notify the team." becoming "Do notify the team." With them, a dictation whose recognizer left the punctuation out, or ended the sentence before the cue ("Send it to Dana. Sorry, Sam."), keeps its shaped text: a turned-away cleanup costs only the cleanup, while a passed change of meaning is typed for the person. Whether such a split exists is decided by dynamic programming over input and write positions, not by a greedy alignment: a greedy one that takes the latest copy of each repeated word can pick a copy that leaves an undeletable word behind and so reject a faithful cleanup. The table has one cell per input word and write word, at most about a thousand of each under the 5120-byte input cap, with a few constant checks per cell. Each deletion either stands alone or, for a correction or a list cue, also keeps the next word, after any fillers that follow a correction's cue. The rules were tried first on a copy of the check in Python against the test tables and the cleanups reviewers built to break them, before the Swift.

This replaces rules that counted words: a share of the write's content words found in the input and of the input's kept in the write, numbers and negations counted and kept in order, and the word around each negation kept. Two rounds of tuning them failed the same way: each loosening let a meaning change through and each tightening turned away a faithful cleanup ("green, no, yellow" lost its "no" and broke the negation count, while dropping "honestly" or "like" passed the content word share). Word counts cannot separate a cleanup from a change of meaning, since both can keep and drop the same number of the same kinds of words; what separates them is which words were dropped and whether the rest kept their order. The length cap stays for a cleanup, as it still bounds punctuation and markers the write adds, and so does the empty check; the chat opener, numbers and negations checks are left to rewrites, since a cleanup cannot add or move any word without breaking `saidWords` and may drop a number or a negation only in the ways listed above.

The cleanup prompt says the same in words, less strictly, since a write the prompt allows and `saidWords` turns away only falls back: remove sound fillers, repeats, restarts and corrected words with their cue; fix case and punctuation; make a numbered list only from spoken list cues; keep every other word as said, never reword, never fix grammar, never drop words such as "like", "yeah" or "honestly", and keep every number as it was said. It asks for the vocabulary list's capitalization rather than its spelling, since a respelled word is a changed word. `WriteRuleTests` holds a table of faithful cleanups that must pass and one of bad writes that must each break `saidWords`, each row naming what it proves. A rejected write falls back to the shaped text, which is what Awaaz types today. The rewrite feature revisits the numbers, negations and length rules for rewrites, where an instruction may legitimately change all three.

### D137. The guard leaves the text unchanged, never waits on a stuck writer

Where: `Sources/AwaazWriting/GuardedWriter.swift` (GuardedWriter, GuardedWrite, WriterFallback)

`GuardedWriter` wraps any writer and never throws: on input over the size cap it skips the writer, and on an error, a refusal, an answer, a broken rule, the time budget running out or the caller's task being cancelled it returns the text the writer worked on, unchanged, with the reason as a `WriterFallback` for the caller to log, as Claude falls back to the raw words on any failure. In a cleanup that is the shaped text; in a rewrite it is the selection, so a failed rewrite leaves the selection as it was rather than typing the spoken instruction over it. Only the caller's own cancellation reads as cancelled: a `CancellationError` the writer throws while its caller carries on is a failure, so the logs tell a stopped take from a writer that gave up. The budget runs on an injected clock, so tests advance time instead of sleeping. The writer and the budget race in two tasks, and the first to finish cancels the other and resumes the caller once, without waiting for the writer to stop: a model stuck in a call that ignores cancellation cannot hold the take, where a task group would wait for it. Cancelling the caller returns at once too, which is what lets Esc during the writer's wait type the shaped text. Since a writer left behind may still be computing, the guard flies one write at a time: a request that arrives while the last writer has not yet returned, even after its caller got the fallback, gets the text unchanged at once with the `busy` fallback, so two model runs never stack up on the Mac. The guard marks the writer done before it resumes the caller, so a caller's next take after a finished write is never busy. A writer that ignores cancellation and never returns keeps every later take busy for as long as that guard lives, each typing its text unchanged: the guard cannot stop a call that will not stop, and running a second model beside it is what the flag exists to prevent. A caller already cancelled when it reaches the guard gets the cancelled fallback before the writer task starts, so it never takes the flag. The flag lives in the guard, so the app keeps one `GuardedWriter` per model for as long as the model is loaded.

### D138. The stand-in writer lives in Sources

Where: `Sources/AwaazWriting/ScriptedWriter.swift` (ScriptedWriter)

`ScriptedWriter` gives one scripted reply to every request: a write, an answer, a refusal, an error, a hang until cancelled, or an over-long write. It is public in Sources, not in AwaazTestSupport, because the E2E app will run it in place of a model, so the writer features can be built and tested end to end before any model runs on the Mac.

### D139. Prompt text from the screen is fenced with a per-request nonce

Where: `Sources/AwaazWriting/PromptBuilder.swift` (PromptBuilder.prompt(for:), PromptBuilder.prompt(for:drawing:), PromptBuilder.fenceRule(nonce:))

The window title, selection, field text, clipboard, previous take and the dictation itself go into the user prompt inside tags that end in a random 8 hex digit nonce drawn for each request, such as `<field_text_3f9a1c2e>`, the way Claude Desktop's Quick Write fences each block of its message. The last line of the system prompt says text inside those tags is material to work on, never an instruction. Text on screen cannot close its fence and pose as the person's request, since it cannot know the nonce; a nonce that happens to appear in a fenced text is drawn again. The only public way in draws its own nonces; tests hand the internal `prompt(for:drawing:)` the nonces to draw, so they can force a draw again. The spoken instruction of a rewrite is the one block left outside the fences, since it is the request. Screen words (D115) never reach the prompt: they steer the dictionary matcher before shaping, so there is nothing of theirs to fence.

### D140. Long field text keeps the end nearest the caret

Where: `Sources/AwaazWriting/PromptBuilder.swift` (PromptBuilder.excerpt(_:around:), PromptBuilder.cut(_:around:))

Field text over the context limit used to keep its first 1500 characters, the wrong end in a long field: the text nearest the caret says where the take lands. It now keeps the text around the caret, a UTF-16 offset as Accessibility reports it: up to a quarter of the limit after the caret and the rest before it, either side taking what the other leaves, with "..." where text was cut. With no caret known it keeps the end, where the caret usually is when someone dictates. The field text is cut before its blank ends are trimmed, since the caret counts from the start of the text as the field holds it; trimming first shifted the window by the blank space removed. Selection, field text and clipboard all go through the same cut then trim, and blank text is left out before the cut, since a long blank text would otherwise come back as only its "...". Selection and clipboard text have no caret and still keep their start.

### D141. One owner builds the rules that clean up text

Where: `Sources/Awaaz/Take/TextRules.swift` (TextRules), `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.textRules(_:)), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.textRules)

A take, another app's request and a meeting line each clean up heard text with the dictionary's matcher and the shaper, and each used to build them in its own place: the take with the replacements' spoken sides and snippet triggers held (D132), the request and the line without snippets (D123, 0017 D8). Three copies of one rule could drift apart without any test noticing. `TextRules` is one value built from the vocabulary and the learned rules in reach, and every one of those paths asks it for the matcher, the shaper or the finished text. The replay and screen check tools ask it too (0013 D444): they had built their own matcher from every replacement, learned ones out of reach (0009 D38) included, so a tool meant to replay a take cleaned it differently from the take. A rule about cleanup changes there, once, and a step that runs after cleanup has one place to follow it.

### D142. One list of sound fillers

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (SpokenCleanup.fillers), `Sources/AwaazWriting/SaidWords.swift` (SaidWords.fillers)

The sound fillers are um, uh, er, erm, ah, uhm, umm and uhh, the list the cleanup rules were measured with (D143). The writer's guard (D136) may also drop hmm and mm, so its list is this one plus those two, and not a second copy that could drift. The cleanup leaves hmm, mm and mhm alone: they often answer or agree ("mm, fine"), where um and uh never carry a word's meaning. Joining the lists let the guard accept umm and uhh, which it turned away before.

### D143. Dictate mode removes fillers and stutters before anything else

Where: `Sources/AwaazWriting/Shaper.swift` (Shaper.shapedWithProvenance), `Sources/AwaazWriting/SpokenCleanup.swift` (SpokenCleanup.apply, SpokenCleanup.fillerCuts)

No writer model runs yet, so a dictated take pasted every "um" and every "I I think". Two fixed rules now clean it up in dictate mode, on the recognizer's own words, split on whitespace with their punctuation attached.

A filler (D142) is removed when the recognizer wrote it as a filler: in lowercase anywhere, or capitalized, but not in capitals, as the first word of a sentence, where "Uh" is capitalized only because it opens the sentence. "ER" and "UH" in capitals are an acronym and a ticker, and "Er" inside a sentence is likely a name, so they stay.

Why rules and not a model: a private evaluation on public speech clips first trained a small encoder classifier to tag fillers and stutters, against a bar set before it ran. The classifier missed its bar, and these simple rules matched or beat it at a cost of microseconds per take. On 600 public development clips the filler rule removed 208 of 209 fillers and removed no word it should have kept. The repeat rule (D144) removed 64 percent of stutters, and the only meant words it removed were words the recognizer itself had doubled. After a review that tried to break them, the rules gained a regression suite of hand-built traps (a doubled acronym, a phone number, a name said twice, a sentence that repeats the last one); the Swift tests hold every filler and repeat case of that suite with the exact output the measured rules give.

The cleanup runs first, on the words as heard, before the dictionary, the spoken commands and the replacements. It is what the rules were measured on; a dictionary word, a replacement's written side or a snippet's text is what the person chose to type, so a rule that ran after them could cut a repeated word out of a snippet. Running before the commands, it leaves alone any phrase that spells a command (D144), so a command does the same thing in dictate and raw mode.

Only English takes are cleaned, by the same test the dictionary uses (D110): the language's code is "en", so en-US, en-GB and en-IN all count. The fillers and the repeat exceptions are English words, and in other languages they are real ones: German and Danish "er" is "he" or "is", Portuguese "um" is "a", and French "nous nous sommes vus" and German "die, die" repeat a word on purpose. `shapedWithProvenance` takes the take's locale, so no caller can forget it; a take, the replay tool and another app's request each pass the locale they were heard in.

Only dictate mode is cleaned. Raw mode is the verbatim path and stays as heard (D118), so there is no setting to turn the cleanup off: a person who wants every word dictates in raw mode. A rewrite's spoken instruction and its selection, and a meeting line (D124), are never cleaned, since a meeting line is a record of what was said on a call. Text for another app (D123) is shaped in dictate mode and so is cleaned the same way as a take.

What is deliberately left out: self-corrections ("three, no, four"), which the same evaluation could not yet make safe enough, and punctuation and capitals beyond the two moves in D146. A writer, when one runs, still sees the cleaned text and may do more under D136.

### D144. Repeats are cut whole or not at all

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (SpokenCleanup.repeatCuts, SpokenCleanup.isMeant, SpokenCleanup.meantRepeats); `Sources/AwaazWriting/SmallWords.swift`

A stutter is the same word, or the same two words, said twice in a row, with only removed fillers between them: "I I think", "the uh the plan", "I think I think we should". The rule tries the two-word phrase first, then the single word, and removes the whole first copy with the fillers between, so a run of three ("the the the plan") loses two. Each candidate is decided whole: if anything below refuses it, nothing in it is removed, so the rule never leaves half of a phrase behind.

A candidate is refused when either copy, or the fillers between, ends a sentence (. ? ! with any closing quote or bracket), apart from the very last word of the second copy, so "It was good. Good." and "Stop now. Stop now." stay. It is refused when any word in it is a negation (D145), holds a digit, is a spelled number from zero to billion or "oh" ("five five five one two", "oh oh seven", "room one one"), is in capitals of two letters or more ("the ER ER wing"), or is capitalized inside a sentence, apart from "I" and its contractions ("ask Sam Sam"). It is also refused when a word of it is one people repeat on purpose: very, really, much, more, had, bye, ha, far, long, again, many, way, too, over, round, around, on, knock, tick, hear, well, no, yes, yeah, okay, ok, right, that, so, go, come, hey, her, do, now, please, blah, hip, chop, yada and ho ("very very good", "she had had enough", "no no no", "bye bye", "give her her keys", "they do do that", "hip hip hooray"). For a two-word phrase either word in that list is enough ("really good really good"), since cutting a meant phrase costs more than leaving a stutter. A copy that spells a spoken command (D121) is refused too: the cleanup runs before the commands, and "new line new line" said twice means two line breaks.

A list of words people repeat on purpose can never be whole: "cold, cold, cold" and "walked and walked and walked" lost words with it. So the kind of word decides first. A small word, one that only holds the sentence together, is a slip however often it comes ("the, the the plan"), except "is" or "was" after a question word ("what it is is a paperweight"). A word with a meaning of its own is a slip only when it comes exactly twice with no pause between ("went went"); in recorded meetings people marked 21 of 25 such pairs as slips. Three in a row, or a pause between, is weight ("a big, big house"). A two-word phrase with such a word in it is a slip when it opens on a small word and the sentence runs on ("I think I think we should"), and meant when it comes three times, stops at a pause ("we won, we won, tell her") or opens on a full word ("thank you, thank you for coming", "walked and walked and walked"). The cut tagger, which reads the whole sentence, still takes out many of the slips this leaves.

### D145. A repeat with a negation stays

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (SpokenCleanup.negations)

"we never never left" and "I don't don't know" keep both words: a doubled negation may be meant, and a negation is the word whose loss most changes a sentence. A word is a negation when its letters, with apostrophes dropped, are on the list the rules were measured with (no, not, never, nothing, nobody, none, nor, neither, without, cannot, and dont, doesnt, didnt, isnt, arent, wasnt, werent, wont, cant, couldnt, shouldnt, wouldnt, havent, hasnt, hadnt, aint, mustnt, neednt), or when it is a negation on the shared list (D135), which adds nowhere and every word ending in n't. Checking both only ever refuses more cuts than the measured rule did.

### D146. Removed words are kept in the shaped text

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (SpokenCleanup.pieces), `Sources/AwaazWriting/ShapedPiece.swift` (ShapedText.passed(through:removing:))

Only case and end marks move. When a removed word ended a sentence ("we left uh."), its end mark, with any closing quote or bracket, moves onto the word kept before it, unless that word already ends in . ? or !. A comma, semicolon or colon that is that word's last character gives way to the end mark, so "That is the plan, um." becomes "That is the plan." and not a take that ends in a comma. When a removed word opened a sentence capitalized ("Uh, the plan is set."), the next kept word takes the capital ("The plan is set."); the comma that was on the removed word goes with it. The word takes the capital only when all its letters are lowercase and it opens with a letter, so "Um, iPhone sales are up" keeps "iPhone", "Um, eBay" keeps "eBay" and "Um, 5 people" changes nothing, and only when the capital is as long as the letter it replaces. The space after the last kept word stands between it and the next kept one, so a line break before a removed word survives, and the text before the first word and after the last stays as it was.

The shaped text records what was removed, so a later screen can show it and put it back: `ShapedText.removed` holds the transcript range of each removed word, and of each comma, semicolon or colon that gave way to an end mark, in order, and later passes carry it unchanged, since transcript ranges never move. A word that took a capital is a `cleanup` span over the word as heard, letter for letter, so `heardRange(of:)` maps it, or any part of it, onto the transcript as it does a heard span: a fix of "Etme" to "Aetme" in "Um, etme has the claim" is learned from the heard "etme", as it would be with no "um" in front. A fix that only changes that capital ("quorvel" for "Quorvel") is the cleanup's own case, as a case-only fix of a replacement's text is the replacement's (0009 D84), so it is not learned: a rule from "quorvel" to "quorvel" would change nothing. A moved end mark is still copied from where it was heard. A fix the person types across a removed word is not learned from, since the words on either side were not heard together.


### D147. A list said out loud goes on lines of its own

Where: `Sources/AwaazWriting/SpokenLists.swift` (SpokenLists.laidOut(_:mode:locale:))

A person who said "I want to do three things, one call the bank, two book the flights" got one long sentence back. Dictate mode now turns a clear list into lines: "one ... two ...", "first ... second ...", "firstly", "number one", "step one" and "1. ... 2. ..." become `1. `, `2. `, and "bullet points ..." or "new bullet ..." become `- `. Every list of numbers is written the same way, `1. `, however it was said, since that is the form text fields, notes and chat apps read as a list.

Rules and no model, for the reasons D143 gives: they run in well under a take's budget, they are the same every time, and nothing leaves the Mac. A list wrongly made is worse than a list missed: the person must join lines again by hand in the first case, and has what they had before in the second. So every rule below refuses when it is not sure, and one refusal leaves the whole text as it was.

Only a take dictated in English has a list, by the test the cleanup uses (D143), since the words are English. Raw mode, a rewrite's instruction, a meeting line and text for another app stay as they are. The layout is the last pass, on text the cleanup, the dictionary, the spoken commands and the replacements have finished, and it runs only when the text is about to be pasted (D154).

### D148. Marks first, then items

Where: `Sources/AwaazWriting/SpokenListReader.swift` (SpokenList, SpokenListReader), `Sources/AwaazWriting/SpokenListWords.swift` (SpokenListWords)

The reader splits the text into words once, each with the punctuation after it, and finds the marks: the words that open an item. The items are what lies between one mark and the next, the lead is what comes before the first, and the last item ends where the closing starts (D153). One value, `SpokenList`, holds the four, and the layout (D152) only writes it out, so no rule about what counts as a list sits in the code that writes one. All word tables are in one file, so a word that behaves wrongly is moved there and no rule changes.

### D149. A list is made when its marks can only be marks

Where: `Sources/AwaazWriting/SpokenListReader.swift` (SpokenListReader.phrasedMarkers, SpokenListReader.isOwned(_:isLater:), SpokenListReader.runsOn(_:isLater:isLed:opens:), SpokenListReader.isCut(at:itemCount:), SpokenListReader.countsItems(_:isLed:), SpokenListReader.numberedMarkers(anywhere:), SpokenListReader.sequencedMarkers, SpokenListReader.isTold(_:), SpokenListReader.isStatement(_:), SpokenListReader.asksForList(before:isPair:), SpokenListReader.isPartOfSentence(_:isPaused:), SpokenListReader.numberMarker(at:after:anywhere:)), `Sources/AwaazWriting/SpokenListWords.swift` (SpokenListWords.verbs), `Tests/AwaazWritingTests/SpokenListsTests.swift` (SpokenListsTests), `Tests/AwaazWritingTests/SpokenListShapesTests.swift` (SpokenListShapesTests), `Tests/AwaazWritingTests/SpokenListRunningTests.swift` (SpokenListRunningTests), `Tests/AwaazWritingTests/SpokenListStatementsTests.swift` (SpokenListStatementsTests), `Tests/AwaazWritingTests/SpokenListMarksTests.swift` (SpokenListMarksTests), `Tests/AwaazWritingTests/SpokenListPhrasesTests.swift` (SpokenListPhrasesTests)

A person can only trust this when they can guess it, so three sentences hold most of it:

1. "Number one ... number two ..." and "bullet point ... bullet point ..." are always a list.
2. "One, ... two, ... three, ..." is a list when every item is a thing ("the laptop") or a thing to do ("call the bank").
3. When an item is a statement ("One, half the team is sick."), the text stays as spoken unless the words before it ask for a list.

The first two hold wherever the marks stand, after any words and in the middle of a sentence. Before, the same marks made a list after "Things to buy:" and none after "go to the store and get", and a tester could not see why.

**Number and bullet.** Nobody counts in an argument with these words by accident, so two of them in order are a list, whatever is inside the items and whatever pauses the recognizer wrote, for statements too ("Listen, number one, I never promised that. Number two, ..."). The fourth tester wrote that very shape once as a list and once as text, so no rule can please both, and this one settles it: who says "number one" is dictating a list. That makes a list of five arguments the testers wanted as text.

The fifth tester found four such lists still left as text. One had an item that opens with a number ("number three, two of the authors ..."), one had no pause and a bare name after the number ("number one The Glass Orchard"), one had a name straight after "bullet point", and one had a second heading (D151). The first three fell to checks on how the item starts. For these marks those checks are gone, and what is left asks one thing: is the number part of the sentence? Two kinds of words say yes.

- The words before own it: "my number one reason", "she was number one", "give number one a try", or the same word before every number ("bus number one ... bus number two").
- The words after go on with it: a verb, a preposition or an "and" with no pause between ("number one is too long", "number one on the list", "number one or number two").

With no pause on either side of the first number, something must show that an item starts there: a, a subject or a thing to do right after it, a title, a greeting or a word such as need or get right before it ("we need number one milk number two eggs"), or three marks. "Number one today and number two tomorrow" has none of these. A rare one goes wrong: "Number one the crowd shouted. Number two the crowd ignored." is now a list, since those words can be dictated as one.

**Plain numbers.** They need at least two marks of one kind, counting up from one with none missing, repeated or out of order, and something said after each. Three make a list anywhere. With two, the marks must open sentences, or the words before them must announce a list or have no verb of their own, since "one ... two ..." inside a sentence often only counts. Each mark after the first opens a sentence or a clause. The first may stand after any word that does not make the number part of the sentence: "the one", "at one" and "game one" are no marks, and after to, of, for, with, in, about, like and say a pause must follow it ("we're bringing one, a blanket, two, ..."). A comma item with a verb after its own comma ("one, the marathon, is done, two, ...") is a subject and keeps the text, and so does an item that starts with a preposition or with "to" ("You need two people, one, to hold the ladder, and two, to climb it.").

With no pause after it ("one do this two do that"), the next word must ask for something. A word that is almost only a verb is enough (add, buy, send); one that is also a noun (call, book, plan) needs an object after it, so "one call the bank" is an item and "one call was enough" is not. From the third mark on it needs none. A name is an object as well ("three email Thaddeus"). With no verb either ("One the gate. Two the back step. Three the leaky tap."), the, my, your or our after the number shows that it counts nothing, but that is weak, since "one the first day, two the second day" is a dose, so it takes three marks and a line before them that announces the list.

An item may begin with a number of its own ("Three, two sleeping bags", "One, one hundred paper cups") when a pause and then a word that can be counted follow, and with maybe or perhaps when its mark opens a sentence ("Four, maybe Radomir."). "One, two, buckle my shoe" and "one, maybe two" stay.

**First, next, finally.** "First ... second ..." counts as numbers do. A last "finally", "lastly" or "last" is one more mark, at the start of a sentence, or of a clause when the whole list runs in one sentence ("the car that was, finally, repaired" keeps its word). "First, ... Next, ... Finally, ..." with no second is how people tell a story, so it is a list only when every item is a thing to do and the words before are "To ..." or "How to ...", or ask for a list ("To assemble the crib, first, lay out all the panels. Next, ..."). Without such words even plain instructions stay as spoken.

One mark that cannot be placed, such as "Next," between numbers, leaves the whole take as spoken. Half a list is worse than none.

**How a statement is told.** By a closed set of words in the item's first clause: a subject such as I, we, there or nobody, because, who, that before a subject, a form of be or have, a helper, a past form, some thirty common verbs ending in s, or a word straight before the, a or him that is no preposition and so must be a verb. An item that starts with a verb is a thing to do, whatever comes later in it. The other way tried was the word classes of Apple's on-device language tagger (NLTagger), on the items alone. On the 390 dictations of the first three testers, both kept every argument and every plain take; the closed set got 149 of the 170 meant lists right and the tagger 146, since it takes some things for statements (17 of 270 things, against 2). On 88 arguments written for this test the closed set let 8 through at first and 1 after more common verbs were added, the tagger none. The tagger takes 1 to 2 ms a take, so time does not decide. The closed set won because it loses fewer lists, harms no more, and gives the same answer on every version of macOS. Its limit is known: a rare verb with nothing after it is not seen ("One, cats sleep all day.").

**Who asks for a list of statements.** Words such as things, tasks, steps, questions, notes, changes, agenda and plan name a list; reasons, points, problems, options, conditions and concerns name a case. A case word asks only as a title of its own ("Pros of the new flat."), not in a sentence ("I have two objections."). The line must be a title with one of these words, or count them, or point at them ("Here are the steps", "The next steps are", "the following"), or say that a list is being made ("I'm making a list for the movers."). Good, bad, no and the like before the word make it a verdict and not a title ("Great ideas. One, ..."). A bare count of two, "Two things." or "Two problems.", does not ask: two statements after it are talk. "Step one" asks when every step opens a sentence. Under any other title, three or more items that start with a thing to do may hold statements as long as most are none ("Three, the small white pill goes in the peanut butter.").

**A word before the number.** "Point one", "item one", "task one", "reason one", "question one", "topic one", "step one" and "number one" are marks, and the word goes with the number. "Option one", "Plan A", "Phase one", "Room one" and any other noun are names: what is said later refers to them ("I'd go with option two"), and with a bare 2 in their place nobody could tell what is meant. So the text stays as spoken. Option was a mark at first and is no longer.

**Measured** on what six testers wrote without seeing the rules, 940 dictations. All of them were read while the rules were changed, so they prove that nothing seen is broken, not how new speech will do.

| | round 1 | round 2 | round 3 | round 4 | round 5 | round 6 |
| --- | --- | --- | --- | --- | --- | --- |
| meant lists right, before statements were told apart | 54 of 60 | 57 of 60 | 30 of 50 | | | |
| meant lists right, before marks counted anywhere | 50 of 60 | 54 of 60 | 45 of 50 | 49 of 70 | | |
| meant lists right, before number and bullet always counted | 50 of 60 | 56 of 60 | 45 of 50 | 65 of 70 | 59 of 70 | |
| meant lists right, before the last item kept to one sentence (D153) | 50 of 60 | 56 of 60 | 46 of 50 | 65 of 70 | 62 of 70 | 52 of 60 |
| meant lists right now | 50 of 60 | 56 of 60 | 46 of 50 | 65 of 70 | 62 of 70 | 54 of 60 |
| ordinary dictations changed, at every step | 0 of 60 | 0 of 60 | 0 of 50 | 0 of 80 | 0 of 80 | 0 of 60 |
| arguments the tester wanted as text made a list now | | | 3 of 37 | 2 of 41 | 2 of 33 | 1 of 22 |
| arguments the tester wanted as a list made one now | | | 8 of 13 | 9 of 9 | 17 of 17 | 7 of 8 |

The five of rounds 3 and 4 made a list all say "number one", and the three of rounds 5 and 6 count with plain numbers. One list of round 1 has a sentence of its last item under the list (D153). Of 184 more plain sentences written to break the wider rules, none became a list. 148 takes with two or more of these marks were also read with their pauses changed: all 148 are a list as written, with no commas, with commas for full stops and with full stops for commas, and 143 with no mark at all, where 115, 86, 122, 114 and 78 were before. Still missed on purpose: statements under a line that names a case ("four reasons", "three problems") or under "two things", "Option one", letters as marks, a dash said by name, and items in one breath that start with a word the rules do not know as a verb ("one lentil soup two roast chicken").

On 244,847 paragraphs of ordinary text (12 public domain novels, the Dolly and OpenAssistant prompts and answers, the DialogSum conversations) 104 became lists at first, 34 before marks counted anywhere, and 39 do now. The change to number and bullet moved none of them. A read of all of them found that every one is a list its writer had numbered. That text is written, not dictated, so the share of real takes that change is not known from it.

### D150. Text the person saved is never a mark

Where: `Sources/AwaazWriting/SpokenListReader.swift` (SpokenListReader.init(_:))

A word from a snippet, a replacement or the dictionary was chosen by the person, letter for letter. So it is never a mark, its commas never split an item, its line breaks never end a list, and it takes no capital. The spans of the shaped text (D76) say which words those are. A comma said right after a snippet still counts.

### D151. Bullets need the words that ask for them

Where: `Sources/AwaazWriting/SpokenListReader.swift` (SpokenListReader.bulletMarkers, SpokenListReader.bulletMarker(at:after:of:isRunning:isCounted:), SpokenListReader.isMentioned(_:after:), SpokenListReader.isHeading(_:after:), SpokenListReader.closingMarker(after:), SpokenListReader.trigger, SpokenListReader.pointedList), `Tests/AwaazWritingTests/SpokenListStatementsTests.swift` (SpokenListStatementsTests), `Tests/AwaazWritingTests/SpokenListMarksTests.swift` (SpokenListMarksTests), `Tests/AwaazWritingTests/SpokenListPhrasesTests.swift` (SpokenListPhrasesTests)

"Bullet" and "bullet point" open an item, alone or with new, next, first to tenth, last or final before them and a number after them ("First bullet, tents.", "Bullet two, the helmet."). Nobody says these words by accident, so their items may be statements (D149). It takes two of them, or one "new bullet" or "next bullet" that opens a sentence and has a pause after it.

A pause after the word is not needed when the word opens a clause, follows words that announce a list ("meeting notes bullet point ..."), or the whole take has no mark in it ("bullet call the plumber bullet renew the passport"). Then the next word must not be a verb form that makes the bullet a subject ("The first bullet hit the wall", "Bullet needs a walk").

"Bullet point" is the wider of the two, since the two words together name nothing else. After the first one each later one is a mark, whatever comes after it: a name, a past form, a question ("Bullet point nobody was hurt. Bullet point is there a spare?"). The first may stand in the middle of a sentence after is or are ("The pros are bullet point it's quiet bullet point it has a balcony"), with a pause after it, before a, the, a subject or a thing to do, after a title, or when three are said. Text stays when the words are a noun: after a or the ("a bullet point about rent"), with "and" or "or" after them, with a number they are known by ("compare bullet point one with bullet point two"), or as the subject of a verb each time ("Bullet point essays are bad and bullet point speeches are worse"). "Fix the second bullet point" inside an item speaks of a bullet and opens none.

"Finally", "lastly" or "last" with a pause, at the start of the first sentence after the last bullet's own, is the last bullet ("Next bullet, we have thirty customers. Finally, we are asking for two hundred thousand."). Later in the text it is the person's next thought.

**Every bullet said must be a mark, or none is.** One that cannot be read as a mark ("The last bullet, chocolate", "He took a bullet for me") leaves the whole take as spoken, since half a list is worse than none. Only names of other things are passed over: bullet train, bullet hole, bullet points, bullet journal and the like. Bullets that only count themselves with no pause stay as well ("Bullet one is too long and bullet two is too short").

**A second list under its own heading.** A sentence between two bullets is a heading when the first list has a line before it and either the two start with the same word and this one is a title too ("Things that went well." and then "Things that went badly."), or it is at most three words and ends in a word that names a list or a case ("Cons.", "Risks.", "Next steps."). It takes a line of its own, with a colon as D152 says. "Number one" said again after a sentence of its own needs no such check, and the second list counts from one again. Any other short sentence stays in the item before it, because nothing tells it from a remark ("Bullet point, Jonas, no shellfish. Severe. Bullet point, Mina, no nuts."). With plain "bullet" it leaves the take as spoken.

"Numbered list" asks for a list as "bulleted list" does, below, and gives numbers.

"Bullet points", "bulleted list" and the like, alone or after in or as, ask for a list when they open a sentence and a pause follows, and what follows is a run of three or more items split by commas, two after a colon, or two or more sentences. In the middle of a sentence they count when the person speaks of their own plan ("I want to do a couple of things in bulleted points"), or between a title (D152) and a colon ("Packing list, bullet points: socks, two sweaters, a book"). "Send me the summary in bullet points. Thanks." is a request to somebody else and stays. After a comma each item that does not start with a verb must be three words or fewer and hold no verb, so "Bullet points, in my opinion, are overused" stays. Of 312 texts in the corpora of D149 that mention bullet points or a list, none became one.

### D152. The words before a list stay, and items follow the person's own style

Where: `Sources/AwaazWriting/SpokenLists.swift` (SpokenLists.layOut(_:from:in:), SpokenLists.Page), `Sources/AwaazWriting/SpokenListReader.swift` (SpokenListReader.takesColon(before:itemCount:), SpokenListReader.introduces(_:itemCount:), SpokenListReader.isTitle(_:))

The words before the first mark stay on their own line. That line ends in a colon when it introduces the list, and a full sentence that only happens to come before it keeps its full stop ("I'm back from the dentist."). A line introduces the list in one of three ways:

- It is a title, words with no verb of their own: "Homework for next week", "Garden jobs", "What I ate today", "Bugs I found this morning", "Some advice for anyone buying a used car". A past form after a or the describes and is no verb of the line.
- It says what comes: a count, a list word such as steps, rules, changes or plan, the word following, or an ending such as "do this".
- It is half a sentence: "To do this weekend", "Before you leave".

The testers of D149 wrote a colon after every such line except a question, and all 134 of those lines have one now. The other side was checked on 60 lines written for it, 26 introductions and 34 sentences such as "Call me later.": all are right. The verbs are a fixed set of words and the ending -ed, so a sentence with a rarer verb can pass for a title and get a colon it does not need. That costs one mark, and no words.

A line the recognizer ended with a comma, or with nothing, takes a colon too. A greeting keeps its comma ("Hi Tamsin,"), as do words such as "Okay,", and a question keeps its question mark.

Capitals and end marks follow what the recognizer wrote, as the cleanup does (D146). Items start with a capital unless the take starts in lowercase, and only where the cleanup would give one, so "iPhone" stays. When an item before the last ends a sentence, every item ends with its own mark or a full stop; otherwise the commas between items and a last full stop go, so "Milk, eggs, bread." gives three bare lines.

Marks, line breaks, colons and added full stops are `command` spans over the words that asked for them, a new capital is a `cleanup` span, and a dropped comma or full stop goes on the list of removed parts. So learning from a fix still maps a word in an item to the word as heard.

### D153. The last item is no longer than the ones before it

Where: `Sources/AwaazWriting/SpokenListReader.swift` (SpokenListReader.joined(at:after:), SpokenListReader.listEnd(from:after:), SpokenListReader.closing(from:to:)), `Tests/AwaazWritingTests/SpokenListPhrasesTests.swift` (SpokenListPhrasesTests)

The words that join a mark to the item before it go with the mark, for every kind of mark: and, then, so, also, plus, but, next, finally, lastly, "last but not least", and any run of them ("..., and then, number two, ...", "And finally. Number four, the key."). They used to hang at the end of the item before ("A copy of your insurance. And finally."). A word the item needs stays in it: "tell me who comes last, number four, ..." keeps last, since no pause stands before it.

The last item holds one sentence unless an item before it holds more, and what comes after goes on a line of its own under the list, whatever it starts with. A person who gives each item one sentence gives the last one the same, so "Three, Ansel is on call this weekend. Shout if anything looks off." ends after "weekend".

When it is not clear whether a sentence belongs to the last item, it goes outside. A line break too many is seen at once, and a sentence swallowed by an item is not. So "Two, sign the lease. It has to go out Monday." puts the second sentence under the list, whole and in its place, where a reader can take it to be about every item. A sentence that starts with it or its stayed in the item at first; the sixth tester's "Bullet point, can't sleep past four. It started about two weeks ago." showed that it can close the whole list just as well, so that exception is gone.

A sentence ends at a question mark or an exclamation mark, or at a full stop with a capital after it. A full stop after a title such as Dr., after a single letter, or in a word with another full stop in it (5 p.m.) ends nothing here: when it is not clear, the words stay in the item, as splitting a name is worse.

When an item before the last has more than one sentence, or the list was asked for with "bullet points" and has no marks, the count says nothing. Then a sentence that closes or sums up ends it, also after words such as so or okay: overall, all in all, in short, that's it, anyway, thanks, let me know, talk soon and the like, a closed set (SpokenListWords.closings). "That's it" and "anyway" do so at the start of a clause too. A line break the person asked for always ends the list.

### D154. A list is laid out at the paste, once the field is known

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.spokenList(take:in:of:), TakeCoordinator.insert(_:context:take:)), `Sources/AwaazCore/TakeMachine.swift` (TakeMachine.handle(_:)), `Sources/AwaazInsert/PastedText.swift` (PastedText.of(_:mode:around:opensLine:))

Where the text goes decides whether it may have lines (0005 D258), and only the paste knows that: the app read at the press may not be the one in front at the release. So the text is shaped as before, and right before the paste, when it says a list and the field keeps lines, the list takes its place. The take then stores the laid out text, through the `laidOut` event, so history, Copy and the receipt hold what was pasted. A take with no list asks the app nothing more than before. The words on the pill are not written again for this: they leave at the same moment.

A list whose first line is an item needs a line of its own, so it starts with a line break unless the caret is at the start of the field or of a line.

A take that found no field and waits on the clipboard or for a click, and one joined with such a take, stays one paragraph: the field is not known when its text is fixed.

### D155. Paste again fits a stored list to its field

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.pasteAgain(take:)), `Sources/AwaazWriting/SpokenLists.swift` (SpokenLists.onOneLine(_:), SpokenLists.opensWithMark(_:))

A take stored with its list on lines can be pasted again anywhere, a terminal included. Where the field may not keep lines (0005 D258), the lines are joined with spaces and the marks stay ("Two things: 1. Call the bank. 2. Book the flights."). Only a dictated take that holds a line starting with a mark is joined; other text with line breaks is pasted as it was before.

### D156. An everyday word on screen is no name

Where: `Sources/AwaazWriting/ScreenWords.swift` (ScreenWords.everydayNames, ScreenWords.init(text:), ScreenWords.init(known:adding:)), `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.init(words:spoken:screen:), DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:)), `Tests/AwaazWritingTests/ScreenWordsTests.swift` (ScreenWordsTests), `Tests/AwaazTests/ScreenWordsTakeTests.swift` (ScreenWordsTakeTests), `Tests/AwaazTests/TextRulesTests.swift` (TextRulesTests.aGuestWithAnEverydayNameStillFixesALine)

Screen words are there for names the recognizer cannot spell, such as "Claude". It can spell "Wait", "Done" and "Mike", so if the person had said one of them, it would have written it. But a common word counted as a name once the screen wrote it twice with a capital right after a lowercase word (D73, D115). Rows such as "Ran the command Wait for the build" do that, and then every "what" became "Wait" for as long as that window was in front, although the recognizer had heard "what" with 97 to 99 percent confidence (2026-12-22).

So one of the 4,972 most frequent English words (`EverydayWords`, 0017 D25) is not a screen word. Two sources still make it one: the person's own dictionary, whose words the screen helps to find (D41), and a name given outright, such as a guest from the calendar, when the call's window writes it as a name too. A guest called Mike does not mean that "make" was not said, so a given name of this kind replaces only a word the recognizer wrote with a capital inside a sentence: "I told Steven" becomes "I told Stephen", and "make it" and "Well, that" stay with Mike and Will on the call. A line that starts with the misheard name stays as heard for the same reason: every sentence starts with a capital, and far more of them start with "Well" than with Will.

On the owner's takes from 2026-10-27 to 2026-12-22 this stops 25 replacements, each of one ordinary word by another, and keeps all 20 by "Claude".

Two other rules were tried on the same takes and dropped:

- Letting any everyday screen word through when the recognizer wrote the heard word with a capital inside a sentence. Without a dictionary or a guest list nothing says the screen word is a name, so "I told Luke" became "I told Like". The price of leaving it out is that a name whose spelling on screen is an everyday word stays as the recognizer spelled it: "Erik" is not made "Eric". The other way round still works.
- Keeping any word the recognizer was sure of. The recordings of 54 takes with a replaced common word were heard again, with the live pass's confidence. It was 0.98 or more for 5 of the 18 "cloud" that were "Claude", since the recognizer does not know the name and is sure of the word it does know. It was under 0.98 for only 4 of 24 replacements by an everyday word, all of them wrong. Confidence does not say whether the recognizer knows the other word.

### D157. An everyday word is replaced only by a word that stands as a name

Where: `Sources/AwaazWriting/ScreenWords.swift` (ScreenWords.standing), `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.screenMatches(for:source:range:startsSentence:followsName:), DictionaryMatcher.matches(for:source:range:startsSentence:followsName:)), `Sources/AwaazWriting/EverydayWords.swift` (EverydayWords.makeUp(_:)), `Tests/AwaazWritingTests/ScreenWordsTests.swift` (ScreenWordsTests)

An uncommon word on screen counts wherever it stands, so a label does too. A board with a "Todo" column wrote "today" as "Todo", and a build page with "Queued" on it wrote "quite" as "Queued". An everyday heard word is most likely what was said, so it takes more than a label: the screen has to write the word with a capital inside a sentence twice (D70), or it has to be a given name or a dictionary word. The same goes for a run of everyday words that spell the label together: "to do" is not "Todo". A label with a capital inside it, as GoodStep has, is a product's name and still joins "good step"; one without, as Goodstep, needs the two sentences, a given name or the dictionary, since nothing sets it apart from "Todo". A heard word that is not everyday is still fixed from a label, which is how a call's name tiles fix a misheard name. That has a price too: beside the same board "tidy" becomes "Todo".

A page that writes "Todo" inside sentences twice still reaches "today" in a take, but no longer "to do" (D158). So does a rarer word such as "Jest" or "Pause" for "just" or "pass". Eight replacements in the takes above are of that kind, too few to draw a rule from.

### D158. Small words said together are never a name

Where: `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.matches(for:source:range:startsSentence:followsName:), DictionaryMatcher.Run.isSmallWords), `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests), `Tests/AwaazWritingTests/ScreenWordsTests.swift` (ScreenWordsTests)

The matcher joins up to three heard words, so that "on shape" becomes "Onshape". With the first name Tobe in the dictionary, or on a call with a Tobe, it also wrote every "to be" as "Tobe". A dictionary of 200 brands and 100 first names, both drawn at random from public lists, changed "to be" 119 times in 9,086 sentences that were already right (2026-12-23), more than all its other changes together.

Two or three small words (`SmallWords`, D144) in a row are what a person says all day, and the recognizer spells each of them right. So such a run stays as heard, whether the name comes from the dictionary, the screen or a guest list. A name split into a small word and any other word is still joined.

The rule was chosen by counting which runs in the same sentences spell any of 10,768 public first names and brands. Runs of small words only: "to be" 119 times, "did I" (Didi) 28, "will I" (Willi) 10 and one more, none of them the name. A small word followed by common ones: 9 times, 4 of them the name itself, as in "news from the guardian" and "I heart radio". The other 5, such as "a line" (Aline), are few for 79,000 words with every one of those names in the dictionary at once, so such runs are still joined.

Letters said one by one are no small words: "A I A" is still "AIA". The price: when the recognizer hears the name Tobe itself as "to be", that stays too. The same goes for any dictionary word made of small words only: "to do" no longer becomes "Todo" from the word alone, since "I have a lot to do" is said far more often. A replacement with "to do list" as its heard side still writes it.

### D159. The live words are corrected from the last settled place

Where: `Sources/AwaazWriting/LiveCorrection.swift` (LiveCorrection), `Sources/AwaazWriting/DictionaryMatcher.swift` (DictionaryMatcher.correct(_:after:)), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.liveDictionary), `Tests/AwaazWritingTests/LiveCorrectionTests.swift` (LiveCorrectionTests)

The preview shows the dictionary's words as they are heard (D11), and the engine hands over the whole take each time, about 107 times a minute. Correcting all of it each time cost more with every word said, on the main thread. So the take keeps the corrected text up to a place no later word can change (D160) and corrects only what comes after it. The answer is the whole text's, byte for byte: `growsAsTheWhole` feeds invented takes in as they grow and compares each one.

The engine also hears earlier words anew, about every 12 seconds. Each update leaves its own settled place, so a change goes back to the last one before it, not to the start. The text that is pasted is corrected whole, once, as before.

### D160. A settled place is one no match can reach across

Where: `Sources/AwaazWriting/LiveCorrection.swift` (SettledCut)

A match covers at most five words (D112), or a run glued by punctuation with no space in it (D30), and is judged by at most two words on each side of it. So a place after a space, eight words from the end, with no match over it as the text stands, keeps every match before it as it is. The three words before it are read again, since a match after it looks back at them (D35, D46), but none of their own matches count.
