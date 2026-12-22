# ADR 0019: Cut tagger

Status: accepted.

Context: How Awaaz takes out the words a speaker corrected, restarted or repeated in a dictation: "on Thursday, no wait, on Friday" becomes "on Friday", "we should, we need to finish" becomes "we need to finish". The `AwaazCuts` library runs a small token tagger, an 8-bit Core ML build of a model fine-tuned from the Ettin encoder 68M (a ModernBERT model, MIT), that marks each word keep or cut. It runs after the spoken cleanup of ADR 0008 D143 and before the spoken commands. This record covers the runtime; fetching the model and running it in takes come later, and until then nothing in a take calls it. The numbers below marked as eval results come from the training notes' evaluation sets, not from the app. Each decision below carries a pointer, `ADR 0019 Dn`, beside the code it governs.

## Decisions

### D1. A tagger that only cuts, in its own target

Where: `Package.swift` (AwaazCuts); `Sources/AwaazCuts/CutTagger.swift`; `Sources/AwaazWriting/WordCutting.swift`

The person says a sentence the way people talk, correcting themselves on the way, and gets the sentence they meant, with no word added or changed. A tagger can only keep or cut the words it is given, so it cannot invent a word, a number or a name. Local LLM proofreaders were measured for the same job and took 2 to 16 s per take and added words; the tagger takes a median 4.4 ms of CPU per take (eval result). On 397 clips of synthetic dictation it fixes 67% of self-corrections, against 26% for Hex's tagger, and on 600 clips of real speech it wrongly cuts 3% of clean clips, against 4% for Hex's, and keeps numbers 100% (eval results). The Core ML code lives in `AwaazCuts`, which depends on `AwaazWriting`; the `WordCutting` protocol and its `CutText` answer live in `AwaazWriting`, so the take code can hold a cutter without importing Core ML, and tests can stand in for it.

### D2. A word is cut when its first token's score reaches the threshold

Where: `Sources/AwaazCuts/WordTagger.swift` (cuts in chunk)

The model scores every token with p_cut, the probability that the token's word should be cut. A word's decision is the score of its first token, and the word is cut when that score is at least the threshold in the model folder's runtime.json, 0.9 for the first model. The threshold was picked on the evaluation sets for the safety numbers in D1: a higher bar keeps more restarts, a lower one cuts words people meant. It ships with the model, so a new model can bring its own.

### D3. The tokenizer gives Hugging Face's ids for single-spaced text

Where: `Sources/AwaazCuts/CutTokenizer.swift` (init, encode, encodeText)

The model was trained on Hugging Face's byte-level BPE tokenizer for the Ettin encoder, read from the same tokenizer.json: NFC first, added tokens such as `[MASK]` taken out whole, the GPT-2 pre-tokenizer pattern with no prefix space, bytes mapped to the GPT-2 byte alphabet, and merges applied lowest rank first. The added tokens that are only spaces are runs of two or more spaces, which single-spaced text never holds, so they are skipped. The vocabulary has no token for the 13 bytes that never occur in UTF-8 (0xC0, 0xC1, 0xF5 to 0xFF), so only the others must be present. The pre-tokenizer never joins a piece across the space that starts a word, so each word is encoded on its own, after its space when it is not the first, and the tokens are the same as for the whole line. `CutTokenizerTests` checks the ids against the training notes' reference for 14 made-up sentences, one with Japanese and one with an emoji, and that encoding word by word equals encoding the line. The tokenizer.json in the tests is a subset of the Ettin encoder 68M's (MIT), as saved with the trained model: its settings and added tokens whole, and only the merges the tests' text uses, with the tokens they join and make, in their order. BPE applies the lowest ranked merge that fits at each step, so dropping merges that never fit those texts leaves their ids unchanged; the full file comes with the model.

### D4. Each token belongs to the word that holds its first letter

Where: `Sources/AwaazCuts/CutTokenizer.swift` (line); `Sources/AwaazCuts/WordTagger.swift` (WordTagger, cuts in chunk)

A token belongs to the word that holds its first character that is not a space, so a word's space-led first token, " meet" in "Let's meet", is that word's own, and every word, the last of a line included, has a first token and a score. Training mapped tokens to words by the same rule. Hugging Face's offsets with this tokenizer keep the leading space, so a mapping by where an offset starts would give " meet" to the word before; an earlier model was trained that way and was retrained with this rule. Since each word is encoded on its own (D3), a word's first token is the first token of its encoding that holds a character other than the space. Before some text, Japanese for one, the space is a token of its own; training skipped that token and scored the next, and so does the tagger. `FirstTokenTests` checks the map against the reference's for all 14 sentences.

### D5. Long text is tagged in chunks of whole sentences

Where: `Sources/AwaazCuts/WordTagger.swift` (chunks)

A line holds at most `maxTokens` tokens, 512 for the first model, `[CLS]` and `[SEP]` included, so 510 for words. Sentences, ended by a word whose last mark is a full stop, question mark or exclamation mark, are packed in order into lines while they fit, and each line is tagged on its own. A correction sits inside a sentence, so a chunk that ends at a sentence end keeps every correction whole. A sentence too long for one line is split between its words, and one word longer than a line keeps its first 510 tokens, since only its first token decides it.

### D6. Spoken commands and the text they act on are never shown to the tagger

Where: `Sources/AwaazWriting/CutWords.swift` (CutWords); `Sources/AwaazWriting/SpokenCommands.swift` (untouchedOffsets, commands); `Sources/AwaazCuts/CutTagger.swift` (cut)

The cut runs before the spoken commands, so the text still holds "scratch that", "new line" and "new paragraph". The model saw "Scratch that." in training and would apply its own idea of what it removes, and then the command would remove more, so the text would lose words twice. The tagger reads only the runs of words that the commands copy through untouched, found by running the commands' own matcher and keeping the characters they copy: a command's words and the sentence a "scratch that" takes out are left out, and a command splits the text into separate runs, each tagged alone. Hiding the commands is not enough on its own, since the matcher also reads the words around a command: "new paragraph" with no punctuation after it counts only when the next word is capitalized, and that word is the tagger's to cut, and a cut word between "new" and "line" would make a command nobody gave. So after the cuts the matcher runs over the text before and after them, and when the commands it finds differ in any way, in their kind, their number or the text a "scratch that" takes out, the take keeps every word and the reason is logged. Command behavior stays exactly as before: `CommandBoundaryTests` checks that the commands give the same text after the cut, and `CommandInvariantTests` checks a cut restart after "new paragraph" and a cut word inside "new long line".

### D7. Cuts are applied as the spoken cleanup applies its own

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (cutting); `Sources/AwaazWriting/CutWords.swift` (cutting); `Sources/AwaazCuts/WordTagger.swift` (cuts in text)

The words to cut go through the same pass the spoken cleanup uses for fillers and stutters (ADR 0008 D146), so the spacing, a full stop moved off a cut last word (when the sentence ends there, D15), the capital moved onto the new first word of a sentence, and where every kept character was heard, all come out the same way, and the removed words are kept in the shaped text. A run of words the model would cut whole, a stretch between spoken commands or one chunk of a long one, keeps every word: a restart always has its repair after it, so a run with nothing left is a wrong cut, and losing a whole stretch of dictation is worse than leaving a restart in.

### D8. Core ML on the CPU, compiled once, off the caller

Where: `Sources/AwaazCuts/CutModel.swift` (CutScoring, CutModel, load); `Sources/AwaazCuts/CutTagger.swift` (queue)

The model runs with compute units `.cpuOnly`: the GPU gives wrong scores for this 8-bit package, and the Neural Engine was slower on takes of varied length, since each new length costs it a new plan. The package is compiled once and the compiled model is kept beside it as Tagger.mlmodelc; when loading the kept copy fails, it is removed and compiled again once. A load runs one short line through the model, so the first take does not pay for the first prediction. Loading and scoring run on a serial dispatch queue, never on the main actor or a thread of the concurrency pool, one take at a time.

### D9. The text comes back unchanged, with the reason, when the tagger cannot run

Where: `Sources/AwaazWriting/WordCutting.swift` (Fallback); `Sources/AwaazCuts/CutTagger.swift` (cut); `Sources/AwaazCuts/WordTagger.swift` (cuts in text)

The cut never stops a take. When the model is not installed, fails to load, fails on the text or returns scores of the wrong length, or the deadline passes, the take gets its text unchanged and the reason, which the caller can log. The deadline is checked before and after each chunk, so a long take stops between chunks and keeps every word rather than half its cuts, and a chunk whose scores come back after the deadline is dropped with the rest: past the deadline the text is always unchanged. A model still loading when the deadline passes also gives the text back unchanged (D14).

### D10. The model is installed by hand into the app's models folder

Where: `Sources/AwaazCuts/CutTagger.swift` (folderName, installed); `script/install-cuts-model.sh`

The cut model is not downloaded yet: the maintainer uses it on their own Mac before anything is published. It lives in a folder named `cleanup-cuts-1` inside the app's models folder, the one the English model downloads into (ADR 0014 D12), in the flavor's data folder, never Caches, which macOS purges. The settled copies of bundled models in Caches are no place for it either: settling removes every folder there that the bundle does not ship (ADR 0014 D31). The English downloader's clean-up removes only older folders of its own name. The model counts as installed when its folder holds Tagger.mlpackage, tokenizer.json and runtime.json; the tagger compiles the package beside them on first use (D8). `script/install-cuts-model.sh` takes the .aar or a model folder, builds the new folder beside the old one under a temporary name, checks the three files, and renames it into place, so a take never sees a half-copied model; if that last rename fails, it puts the old model back and says so; `--remove` renames the folder away and deletes it, and `--dry-run` only says what it would do. `--dev` installs into the Awaaz Dev app's folder.

### D11. The real model runs in an opt-in test

Where: `Tests/AwaazCutsTests/RealCutModelTests.swift`; `script/verify.py` (environment)

CI has no model, so the test that runs the real one is opt-in: `RealCutModelTests` runs only when `AWAAZ_CUTS_MODEL` names a model folder, and skips otherwise. It checks that the full tokenizer gives the reference's ids for all 14 sentences, that the takes of D16 come out right, lists whole and corrections gone, and, when the model folder holds a `tagger-reference.json` of its own, that every score is within 0.01 of the scores in it, Core ML's on the CPU when the model was converted, and that the cuts are the reference's with a reason (D16). Scores belong to one model, so each model brings its own reference: the copy in the tests is an older model's, and holding a newer one to it failed. The maintainer runs it after installing the model, from the repo, with `AWAAZ_CUTS_MODEL="$HOME/Library/Application Support/Awaaz/models/cleanup-cuts-1" swift test --filter RealCutModelTests`, which `script/ci_only.py` allows as one unit suite. The test compiles the package beside it, as the app would. `script/verify.py` clears the variable for its test bundles, so CI and its content cache never depend on what one Mac has.

### D12. Dictation cuts after the spoken cleanup and before the dictionary

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (Parts.cutter, cutBudget, cutWords, shape); `Sources/AwaazWriting/Shaper.swift` (cleans, cleaned, shapedWithProvenance with cleaned text); `Sources/Awaaz/Take/TextRules.swift` (take with cleaned text); `Sources/Awaaz/App/EnglishModels.swift` (cutter); `Sources/Awaaz/App/AppState.swift`; `Sources/AwaazWriting/WordCutting.swift` (isInstalled); `Sources/AwaazCuts/CutTagger.swift` (isInstalled)

A dictate take in English runs in this order: the spoken cleanup, the cut, the dictionary, then the shaping with spoken commands. The cut reads what the cleanup left, as the model was trained on, and the dictionary then corrects only the words that stay, so a word the speaker took back is never corrected or counted as a correction. Every other take, a rewrite, raw mode or another language, never reaches the cut; the test is the one that decides the cleanup, `Shaper.cleans`. The shaping is synchronous, so the take coordinator splits it where it awaits the cut: it cleans, awaits the cut on the tagger's actor, whose work runs on the tagger's own queue (D8), and then shapes. The main actor is free while the model scores. The cut gets 150 ms per take, counted from the moment the take is shaped; past it the text passes through unchanged (D9) and the take logs the reason with the time it took. The app's coordinator gets one shared tagger for the models folder (D10). A coordinator with no cutter, as in the offscreen app and the tests that do not set one, shapes exactly as before, and so does the app while the model folder is missing: the coordinator asks the tagger whether its model is installed and, when it is not, never calls it, so the take does not even hop to the tagger's actor. A take that ends while its cut runs is handled as one that ends while the screen is read. The remote transcribe and the replay tool keep the shaping without the cut.

### D13. The model loads when an English dictate take starts and unloads after five minutes idle

Where: `Sources/AwaazCuts/CutTagger.swift` (idleLimit, retryAfter, prepare, refresh, stayLoaded, retryLater); `Sources/AwaazWriting/WordCutting.swift` (prepare); `Sources/Awaaz/Take/TakeCoordinator.swift` (take start)

The model is not loaded at launch, so a person who never dictates in English never pays its memory. A take that will reach the cut calls `prepare()` when it starts, while the person is still speaking, so the load is usually done before the take is shaped. A successful load and every cut the model runs restart a five minute timer on the injected clock; when it runs out, the tagger drops the model and the next take loads it again. A prepare alone does not restart it. A model that failed to load is not tried again on every take, but not for long either: it is tried again 60 seconds after the failure, or as soon as the model folder is a different folder, whichever comes first, so a one-off failure or a take that started while the model was being copied in costs at most a minute of uncut takes. The same check tells the tagger the model was installed again while an old one is loaded: the old one is dropped and the next take loads the new one, so `script/install-cuts-model.sh` needs no restart of the app. The folder is known by its file number and creation date, not its modification date: the install script builds a new folder and renames it into place, which changes both, while the first load writes the compiled model into the folder, which changes only the modification date and would make every new install load twice.

### D14. A model still loading at the deadline does not hold up the take

Where: `Sources/AwaazCuts/CutTagger.swift` (ready, first)

The first take after a launch or an unload can be shaped before the model has loaded, since loading and compiling take longer than a short take. The cut then waits for the load only until the deadline: whichever comes first, the loaded model or the deadline, decides, and at the deadline the text passes through unchanged while the load goes on, so the next take finds the model ready.

### D15. A cut inside a sentence leaves the sentence open

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (pieces, closesSentence)

The recognizer often puts a full stop inside a correction, where the person paused ("Let's meet on Thursday. No, wait on Friday"), and an abbreviation brings its own ("at 3 p.m. actually make it 4 p.m."). When the model cuts the wrong part and the cue, the full stop on a cut word moved onto the kept word before the cut, as a removed filler's does (ADR 0008 D146), so the take read "Let's meet. Wait on Friday" and "at. make it 4 p.m.". A cut now hands its full stop to the word before it only when the words kept after the cut open a new sentence: the cut ends at a sentence end and the next kept word is not a word in lower case. A lower case word after a full stop shows the recognizer did not end the sentence there, as after "p.m.", and a capitalized word after a comma (a name, a weekday) continues the sentence the cut sits in. When nothing is kept after the cut, the full stop still moves, so "we left uh." stays "we left.". The capital of a cut first word moves onto the next kept word only when that word now opens a sentence: nothing is kept before it, or the kept word before it ends one. A cut that ends at a full stop before a capitalized word still hands the full stop on, so "Let's meet on Thursday. No, wait. On Friday" still reads "Let's meet. On Friday": the text alone does not say whether the person went on with the same sentence or began a new one.

### D16. Words are cut only when what follows takes their place

Where: `Sources/AwaazCuts/CutReason.swift`; `Sources/AwaazCuts/WordTagger.swift` (cuts in text)

The tagger scores each word on its own and can be sure and wrong: it read two days side by side as a correction and "on Friday, Saturday, Sunday" lost its Saturday at a score of 0.99, so no threshold helps. A wrong cut silently loses something the person said, while a missed one leaves a word they can see and delete. So the rule refuses a cut unless the sentence bears it out, and in doubt the words stay. A cut takes the whole of what was taken back or nothing, so the rule may add words to it, but only words the model stopped in the middle of. The cut starts where the replacement starts ("on [Monday, no,] on Tuesday" becomes "[on Monday, no,] on Tuesday"), takes in the number in front when the two end the same ("ten [minutes, uh,] twenty minutes", "half [a tablet, no,] a quarter tablet"), and ends where its cue ends ("[the ninth, hang] on, the tenth", "[the ninth, no] wait, the tenth"). A run of marked words is cut for one of three reasons.

- Sound: it holds only filler sounds, or a sound the recognizer wrote as a letter ("I need [a] two chairs").
- Taken back: it is something said and then words that take it back, at its end ("on Thursday, no wait,"), and what follows takes its place. It does when it starts with the same word or the same kind of small word ("[on the shelf, no,] under the shelf"), when it ends the same at the same length ("[created at, no wait,] updated at"), or when both are a number, a day, a month or a name; a small word before a day or a number is looked through ("[on Monday, no,] Tuesday"). One full word takes the place of another when it closes its clause, or after a cue that is hardly anything else ("sorry", "or rather") when an article or a preposition stands before the pair ("out of [iron, sorry,] ferrite"). What follows must also say something else: "steep, and I mean steep" changes nothing. A whole sentence goes only with a firm cue. Words that name what they erase ("scratch that") take a whole sentence with them, unless the next words lean on it with an "it" or a "they".
- Said again: nothing takes it back, but it is small words said twice ("[the] the"), one small word swapped for its like ("[the] a"), a word cut short ("[proj] project", "[the proj] the project"), or a start that breaks off on a word no clause ends on and starts over ("[We should,] we need", "[What is.] What are the options?").

A whole sentence is never cut because the next one is like it. The cues include what the recognizer writes when it mishears one: "weight" for "wait", "sari" for "sorry" and "know" for "no". The same rule scores and filters the training labels, in Python, and 138,456 runs of words give the same answer in both. It runs in under a tenth of a millisecond on a take, and needs no model.

### D17. One rule replaced a list of exceptions

Where: `Sources/AwaazCuts/CutReason.swift` (isQuoted, isUnchanged, leavesNumber, isTalkedAbout, isDenial, isInsideNumber, isBrokenSentence, isSlip)

The first rule asked for less: a cue anywhere in the run, or any words shared with what follows, was reason enough. Three people who had not seen it each wrote made-up sentences and ran them once. Each time some sentences with nothing to fix lost words (6 of 120, then 8 of 160), each time the shapes behind it became exceptions, and the third time, with ten exceptions in place, 21 of 160 lost words: "Invite Ferdinand and Beatriz, no, not Beatriz, Belen" became "Invite Ferdinand and Beatriz, Belen". Exceptions were chasing sentences, so the question was turned around, from "is there a sign of a correction" to "does what follows stand where these words stood", and the exceptions went.

A few things are still said out loud because they look like a correction and are not. Inside quotation marks everything stays as somebody said it. "Tea, no sugar" denies the next word rather than the last one. "The thing I mean, the little one" says what is meant, "blue, no, seriously, blue" insists, and "the talk with the mayor, no, the mayor was boring" goes on about the mayor. "Four four seven, no" starts inside a number, and a part of a number is never cut on its own, since "half [an onion, no,] a quarter leek" would leave an amount nobody said. "Walnuts, sorry, not walnuts, cashews" denies the word again and names the right one only after that, and "I will not, I repeat, will not" says itself that the repeat is meant. "Go, go, the shop closes" and "waited and waited and waited" are said for weight, and so is "so, so". "We're in." and "Why not?" are whole though they end on a word that seldom ends a clause.

A fourth person tried the new rule on 160 fresh sentences: 4 lost words instead of 21, three of them where a cut took only part of a slip or read "the thing I mean" as a cue. A fifth wrote 200: again 4 lost words, one here ("I will not, I repeat, will not") and three in the repeats the first cleanup removes (ADR 0008 D144), none of them among the 60 ordinary sentences and none in the 20 long takes. The rule above includes what both showed.

Measured on the same saved scores of the same model, so only the rule differs. On the 908 sentences of the blind sets so far, all of them seen by now, 4 come out changed and still wrong instead of 74, each with one of its two slips left in and no meant word lost, and 306 corrections come out right instead of 326. On 1,000 hand-written sentences with nothing to take out it harms none instead of 49; on 1,000 hard ones with a correction it gets 171 instead of 239 right and spoils 59 instead of 319. On recordings of real talk it wrongly cuts 0.3% of clean clips instead of 2.4%, as few as with no model at all, finds 71% of the slips instead of 75%, and 97% of what it cuts is right instead of 91%. The price is in public dictation, where it finds 62% of the slips instead of 83%: the rest are swaps with no cue, which read the same as a list or a second thought, and whole sentences said twice.

### D18. Words are lost when they do not come again right after

Where: `Sources/AwaazWriting/LostWords.swift` (ShapedText.lostWords); `Tests/AwaazWritingTests/LostWordsTests.swift`

A wrong cut loses words without a trace, and people who tried the cut would keep it only if every cut were shown. Showing every word that goes would be noise: most takes lose an "um" or a stutter, and nothing is lost with those. So a stretch of removed words counts only when its words are gone from the text. Sound fillers at its edges are left out of it, and a stretch of only fillers is nothing. A stretch that is said again right after, once or several times over ("the the the box", "I think I think we"), is nothing either. A stretch that comes again only in part, or later, is lost: "So what next? What do you think" loses "what next?".

It is worked out from what the take already keeps, the transcript and the ranges the passes removed from it (`ShapedText.heard`, `ShapedText.removed`), so nothing new is stored and it cannot disagree with what was cut. Words are shown as heard, not as the dictionary would write them. It does not ask which pass removed a stretch. The spoken cleanup takes out only fillers and repeats, so on its own it loses none. A broken-off start the recognizer wrote as a word of its own ("proj project") is taken out only by the model, and is offered, since it does not come again.

### D19. A take that lost words offers them back

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.tookOut, TakeCoordinator.CutPaste, TakeCoordinator.Session.asHeard, TakeCoordinator.shape, TakeCoordinator.insert); `Tests/AwaazTests/PutItBackTests.swift`

Right after the paste, never before it, the coordinator looks at what the take lost. If anything, the pill offers it back once Inserted has left (ADR 0009 D201, ADR 0011 D403), and the coordinator keeps what putting back needs: the paste's receipt, the mode, what stood around the caret, and how to write the take as heard. That last one is the same shaping the take had, with the same dictionary and the same rules, over the transcript instead of the text after the cleanup and the cut, so names, commands and capitals come out as they would have. It is worked out only when asked for. Every word said comes back, fillers and stutters too: the pill promises "word for word", and a person who distrusts one cut should not have to wonder about another.

One take is kept, the newest paste, in memory only. Nothing is offered for a take that was not pasted by Awaaz into a field (left on the clipboard, carried, dropped, refused by a password field), since there is no paste to replace, nor for one that joined a carried take, whose paste holds more than its own words. Only a count of stretches is logged.

A take with an offer does not fly to its field (ADR 0011 D392): the pill would leave and come back in the same place half a second later.

### D20. The key puts the words back first, then removes the take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.undoLastTake, TakeCoordinator.putWordsBack, TakeCoordinator.isPuttingBack); `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.putBackRefusedCaption, PreviewPhase.putBackWaitsCaption); `Tests/AwaazTests/PutItBackTests.swift`

Control Option Z already undoes the last thing Awaaz did, so it takes the newest step back each time. While a dictionary notice is on screen the press is the notice's, as before (ADR 0009 D33): it is what the person is looking at, and it came after the cut. Otherwise, while the newest paste is a take that lost words, the press puts them back. The next press removes the paste, as it does today for any take. A take that lost nothing is untouched by this: its first press removes it. The key works after the offer has left the pill, for as long as that take is the newest paste; the button only while it is shown.

The words go back by replacing the paste (ADR 0005 D258), so they stand where they were said, in the same field. The field's text around the paste may have changed; the paste itself may not. When it has, or the app or the field is another, nothing is touched and the pill says "Not put back, the text has changed. Your words are in Takes." A refusal keeps the offer for the key, so going back to the field and pressing again works. When the focus leaves between the removal and the paste, the whole take is on the clipboard and the pill says that, as it does for a take. While a take is still on its way the press is refused, as every undo is (ADR 0001 D78), with "Not put back. A take is still running."

Putting back waits on the field's app, so a second press can come meanwhile. It does nothing: it was meant for the same offer, and removing the take under it would undo what the first press is doing. The offer leaves the queue as putting back starts, so it is never shown for words already on their way.

### D21. The take in Takes says what is in the field

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.wentBack, TakeCoordinator.keep, TakeCoordinator.PutBack, TakeCoordinator.store); `Tests/AwaazTests/PutItBackTests.swift`

Once the words are back, the stored take's final text and receipt are replaced with the ones now in the field, so Takes, Copy Last Take and a later undo speak of the same text. The columns are the ones a take has; nothing is added. When the take is still being saved, the change waits on its session and is written right after the save. If the text ended on the clipboard instead, the final text is still the one with the words, and the take has no paste left to undo. The list of dictionary corrections stays as the take was first written: a name inside the words put back is corrected in the text but not added to that list.
