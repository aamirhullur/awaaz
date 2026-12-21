# ADR 0019: Cut tagger

Status: accepted.

Context: How Awaaz takes out the words a speaker corrected, restarted or repeated in a dictation: "on Thursday, no wait, on Friday" becomes "on Friday", "we should, we need to finish" becomes "we need to finish". The `AwaazCuts` library runs a small token tagger, an 8-bit Core ML build of a model fine-tuned from the Ettin encoder 68M (a ModernBERT model, MIT), that marks each word keep or cut. It runs after the spoken cleanup of ADR 0008 D143 and before the spoken commands. This record covers the runtime; fetching the model and running it in takes come later, and until then nothing in a take calls it. The numbers below marked as eval results come from the training notes' evaluation sets, not from the app. Each decision below carries a pointer, `ADR 0019 Dn`, beside the code it governs.

## Decisions

### D1. A tagger that only cuts, in its own target

Where: `Package.swift` (AwaazCuts); `Sources/AwaazCuts/CutTagger.swift`; `Sources/AwaazWriting/WordCutting.swift`

The person says a sentence the way people talk, correcting themselves on the way, and gets the sentence they meant, with no word added or changed. A tagger can only keep or cut the words it is given, so it cannot invent a word, a number or a name. Local LLM proofreaders were measured for the same job and took 2 to 16 s per take and added words; the tagger takes a median 4.4 ms of CPU per take (eval result). On synthetic dictation it fixes 64% of self-corrections, against 26% for Hex's tagger, with the same safety on real speech: 4% of clean clips get a wrong cut and numbers are kept 100% (eval results). The Core ML code lives in `AwaazCuts`, which depends on `AwaazWriting`; the `WordCutting` protocol and its `CutText` answer live in `AwaazWriting`, so the take code can hold a cutter without importing Core ML, and tests can stand in for it.

### D2. A word is cut when its first token's score reaches the threshold

Where: `Sources/AwaazCuts/WordTagger.swift` (cuts in chunk)

The model scores every token with p_cut, the probability that the token's word should be cut. A word's decision is the score of its first token, and the word is cut when that score is at least the threshold in the model folder's runtime.json, 0.9 for the first model. The threshold was picked on the evaluation sets for the safety numbers in D1: a higher bar keeps more restarts, a lower one cuts words people meant. It ships with the model, so a new model can bring its own.

### D3. The tokenizer gives Hugging Face's ids for single-spaced text

Where: `Sources/AwaazCuts/CutTokenizer.swift` (init, encode, encodeText)

The model was trained on Hugging Face's byte-level BPE tokenizer for the Ettin encoder, read from the same tokenizer.json: NFC first, added tokens such as `[MASK]` taken out whole, the GPT-2 pre-tokenizer pattern with no prefix space, bytes mapped to the GPT-2 byte alphabet, and merges applied lowest rank first. The added tokens that are only spaces are runs of two or more spaces, which single-spaced text never holds, so they are skipped. The vocabulary has no token for the 13 bytes that never occur in UTF-8 (0xC0, 0xC1, 0xF5 to 0xFF), so only the others must be present. The pre-tokenizer never joins a piece across the space that starts a word, so each word is encoded on its own, after its space when it is not the first, and the tokens are the same as for the whole line. `CutTokenizerTests` checks the ids against the training notes' reference for 12 made-up sentences, and that encoding word by word equals encoding the line. The tokenizer.json in the tests is a subset of the Ettin encoder 68M's (MIT), as saved with the trained model: its settings and added tokens whole, and only the merges the tests' text uses, with the tokens they join and make, in their order. BPE applies the lowest ranked merge that fits at each step, so dropping merges that never fit those texts leaves their ids unchanged; the full file comes with the model.

### D4. Each token belongs to the word its offset starts in

Where: `Sources/AwaazCuts/CutTokenizer.swift` (line); `Sources/AwaazCuts/WordTagger.swift` (WordTagger, cuts in chunk)

Training mapped each token to a word by the character offset where the token starts, and Hugging Face does not trim the leading space from a token's offset with this tokenizer's post-processor. The space before a word belongs to the word before it, so a word's space-led first token counts for the word before: in "Let's meet on", the token " meet" is the third token of "Let's" and " on" is the first token of "meet". The model learned its labels on these tokens, so Swift maps them the same way, and `FirstTokenTests` checks the map against the reference's for all 12 sentences. A word no token starts in, such as the last word of a line when it has no mark after it, has no score and is kept.

### D5. Long text is tagged in chunks of whole sentences

Where: `Sources/AwaazCuts/WordTagger.swift` (chunks)

A line holds at most `maxTokens` tokens, 512 for the first model, `[CLS]` and `[SEP]` included, so 510 for words. Sentences, ended by a word whose last mark is a full stop, question mark or exclamation mark, are packed in order into lines while they fit, and each line is tagged on its own. A correction sits inside a sentence, so a chunk that ends at a sentence end keeps every correction whole. A sentence too long for one line is split between its words, and one word longer than a line keeps its first 510 tokens, since only its first token decides it.

### D6. Spoken commands and the text they act on are never shown to the tagger

Where: `Sources/AwaazWriting/CutWords.swift` (CutWords); `Sources/AwaazWriting/SpokenCommands.swift` (untouchedOffsets)

The cut runs before the spoken commands, so the text still holds "scratch that", "new line" and "new paragraph". The model saw "Scratch that." in training and would apply its own idea of what it removes, and then the command would remove more, so the text would lose words twice. The tagger reads only the runs of words that the commands copy through untouched, found by running the commands' own matcher and keeping the characters they copy: a command's words and the sentence a "scratch that" takes out are left out, and a command splits the text into separate runs, each tagged alone. Command behavior stays exactly as before: `CommandBoundaryTests` checks that the commands give the same text after the cut.

### D7. Cuts are applied as the spoken cleanup applies its own

Where: `Sources/AwaazWriting/SpokenCleanup.swift` (cutting); `Sources/AwaazWriting/CutWords.swift` (cutting); `Sources/AwaazCuts/WordTagger.swift` (cuts in text)

The words to cut go through the same pass the spoken cleanup uses for fillers and stutters (ADR 0008 D146), so the spacing, a full stop moved off a cut last word, the capital moved onto the new first word of a sentence, and where every kept character was heard, all come out the same way, and the removed words are kept in the shaped text. A run of words the model would cut whole keeps every word: a restart always has its repair after it, so a run with nothing left is a wrong cut, and losing a whole stretch of dictation is worse than leaving a restart in.

### D8. Core ML on the CPU, compiled once, off the caller

Where: `Sources/AwaazCuts/CutModel.swift` (CutScoring, CutModel, load); `Sources/AwaazCuts/CutTagger.swift` (queue)

The model runs with compute units `.cpuOnly`: the GPU gives wrong scores for this 8-bit package, and the Neural Engine was slower on takes of varied length, since each new length costs it a new plan. The package is compiled once and the compiled model is kept beside it as Tagger.mlmodelc; when loading the kept copy fails, it is removed and compiled again once. A load runs one short line through the model, so the first take does not pay for the first prediction. Loading and scoring run on a serial dispatch queue, never on the main actor or a thread of the concurrency pool, one take at a time.

### D9. The text comes back unchanged, with the reason, when the tagger cannot run

Where: `Sources/AwaazWriting/WordCutting.swift` (Fallback); `Sources/AwaazCuts/CutTagger.swift` (cut); `Sources/AwaazCuts/WordTagger.swift` (cuts in text)

The cut never stops a take. When the model is not installed, fails to load, fails on the text or returns scores of the wrong length, or the deadline passes, the take gets its text unchanged and the reason, which the caller can log. The deadline is checked before each chunk, so a long take stops between chunks and keeps every word rather than half its cuts. The model's load is not bounded by the deadline: the caller loads it ahead with `prepare()`.
