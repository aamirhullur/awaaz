# ADR 0020: Writer runtime

Status: accepted.

Context: How a small language model runs on the Mac behind the writer contract (ADR 0008 D133), for "select text, say how to change it" first and "reply to what is on screen" later. The model and the runtime come from a comparison measured on 2026-12-21: Gemma 4 E2B as a GGUF file of 2.62 GB (`gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf`), run by llama.cpp inside the app's own process through its C interface. The `AwaazWriter` library holds the runtime. Nothing calls it yet, no model file is in the repo or the app, and nothing downloads one. Each decision below carries a pointer, `ADR 0020 Dn`, beside the code it governs.

## Decisions

### D1. llama.cpp is a pinned prebuilt framework in a target of its own

Where: `Package.swift` (LlamaFramework, AwaazWriter)

`AwaazWriter` depends on `AwaazWriting` and on llama.cpp's own xcframework, a SwiftPM binary target pinned by url and checksum. Release b13368 is the same commit (7b923e60) as llama.cpp's stable tag v1.2.0, the version the model comparison measured, and that tag's own release carries no xcframework. The newest build when this was written, b13598, is marked a pre-release and is 230 commits later, so its speed, memory and output on this model are unmeasured. To move the pin, run the comparison's prompts again on the new build, then change the url and the checksum together.

The zip is 80 MB and unpacks to 277 MB in each build folder, since it also holds the iOS slices and debug symbols. The app target does not depend on `AwaazWriter` yet, so the app neither links nor carries the framework and its size does not change. Once it does, the app grows by the 15.5 MB of the arm64 slice, which D2 and ADR 0014 D50 leave of it. The framework links only Foundation, Metal, Accelerate and the C++ runtime, and imports no socket, connect or name lookup function, so it has no way to send a prompt anywhere.

### D2. The app carries only the frameworks it links

Where: `script/build.sh` (LINKED)

The bundling loop copied every framework in the build folder, linked or not. A folder that also built the tests, as the E2E run's does, now holds `llama.framework`, so the E2E app would have carried 15.5 MB it never loads. The loop now asks `otool -L` what the app, the relaunch helper and the command line tool link and copies only those. The day the app links `AwaazWriter` the framework comes along with no further change: thinned to arm64, stripped of headers, signed with the app's identity and the hardened runtime before the app is, and found through the bundle's rpath, the same way as GRDB. Upstream signs it ad hoc, so that signature must be replaced, and the loop does replace it.

### D3. One model and one answer at a time, on a queue of its own

Where: `Sources/AwaazWriter/WriterModel.swift` (WriterModel), `Sources/AwaazWriter/WriterEngine.swift` (WriterEngine), `Tests/AwaazWriterTests/ScriptedEngine.swift` (ScriptedEngine)

`WriterModel` is an actor whose executor is a serial Dispatch queue. A load takes a second and an answer up to several, all inside calls into C that do not suspend, so on the Swift pool they would hold a thread other work needs (ADR 0012 D65); on this queue they hold only their own. An answer never suspends between its first and last token, so actor calls that arrive meanwhile, a second prompt or a release, wait their turn, and two prompts can never mix in the model's one context. The engine holds raw C pointers and is not Sendable. It is made on the actor and never leaves it, so the target needs no `@unchecked Sendable` and no `assumeIsolated`, and adds nothing to the lists of ADR 0012 D45 and D46.

`WriterEngine` is the seam between the two: turn a prompt into tokens, forget, read tokens, give the next one. The loop that joins these is shared, so tests run the real loop and the real actor over `ScriptedEngine`, with no model.

### D4. The model loads when needed and goes a minute after its last use

Where: `Sources/AwaazWriter/WriterModel.swift` (keptFor, keepForNow)

Nothing loads at launch. The first `answer` loads the model, or `prepare` does ahead of it. Whoever wires the writer in should call `prepare` when the person starts to speak: a load took 1.0 s cold and 0.2 to 0.3 s with the file still cached by macOS, and the first one ever on a Mac took 7.6 s more, once, while macOS compiled the framework's Metal shaders, which is longer than the 4 to 9 s that `GuardedWriter` gives a write (ADR 0008 D134).

A minute after the last answer or `prepare` the model is freed. A minute covers a second try at the same edit, and coming back later costs only the cached load. Each use cancels the last timer and starts one sleep, so an idle Mac wakes once and not again. A load is never cut short: a write that times out while the model loads leaves it loaded, or a slow Mac would start over on every try and never finish. The file is looked up at every load, so a model that is added or removed later is noticed without a restart.

### D5. The model goes when the Mac runs short of memory

Where: `Sources/AwaazWriter/MemoryPressure.swift` (MemoryPressure)

While a model is loaded, a memory pressure source listens for macOS's warning and critical events, and either one frees the model at once instead of after the minute. An answer in hand ends first, since it lasts seconds and the person is waiting for it. The next request loads the model again. The source is an event from the kernel, not a poll, and ends with the model. Tests drive the release with a stream of their own; a real event cannot be raised on the CI runner, so that part is proven only as far as the source starting and stopping.

### D6. A cancelled answer stops within a token and gives no text

Where: `Sources/AwaazWriter/WriterEngine.swift` (answer, readAtOnce), `Sources/AwaazWriter/TextStream.swift` (TextStream)

The loop asks whether its task was cancelled before every token it writes and before every 512 prompt tokens it reads. One token took 15 to 20 ms and one part of a prompt about 0.1 s on the Mac the comparison ran on. A cancelled answer throws `CancellationError` rather than returning what it had, so half a sentence is never typed. llama.cpp's own abort callback is not used: its header says it works only for CPU runs, and setting it turns off a faster way of sending work to the GPU.

Text is handed over as it is written. One character can span several tokens, so bytes are held until the character is whole; bytes that never complete one are dropped. An answer that reaches its token limit says so (`isWhole` is false) and leaves the caller to decide.

### D7. Metal is set up so an idle Mac stays idle and quitting never crashes

Where: `Sources/AwaazWriter/LlamaEngine.swift` (quiet)

`GGML_METAL_NO_RESIDENCY=1` is set in the process before the first call into the framework. Without it llama.cpp keeps the model's memory resident with a thread that wakes every 5 ms until the process ends, even after the model is freed: 469 context switches in 3 idle seconds after a release, against 7 with it set. Worse, quitting with a model still loaded then aborts, `GGML_ASSERT([rsets->data count] == 0) failed`, which the relaunch helper would take for a crash. With it set, quitting with a model loaded ends cleanly, and the first words of an answer came as fast (0.09 to 0.10 s). Both were measured on the pinned build with the real model. The log callback is set at the same point, since llama.cpp otherwise writes to standard error; only its errors are kept, and as private values, because they name the model file's path.

### D8. What the model costs while it is loaded

Where: `Sources/AwaazWriter/LlamaEngine.swift` (LlamaEngine, lazy_mode)

Measured on the pinned build with the real model, a context of 4096 tokens and every layer on the GPU. Loaded, about 1.5 GB of memory is resident, most of it pages of the model file that macOS can drop and read again; 274 to 338 MB counts as the app's own footprint. Reading the per-layer embeddings from the file on demand (`lazy_mode` on) is what keeps it there: without it the comparison measured 2.75 GB, and up to 3 GB at most. Freed, the footprint falls to about 140 MB, which the framework and Metal keep until the process ends. An app run that never asks for the model starts none of this. An answer is almost all GPU work: 0.05 to 0.23 s of CPU time per short take, and 0.26 to 1.5 s from asking to the last word.

The file is mapped into memory, not copied, so whatever installs a model must write it elsewhere and move it into place whole. Writing over a file that is loaded would change the model under a running answer.

### D9. Text in a prompt can never act as a turn

Where: `Sources/AwaazWriter/PromptPiece.swift` (PromptPiece), `Sources/AwaazWriter/LlamaEngine.swift` (init)

Gemma 4 marks turns with two control tokens, `<|turn>` and `<turn|>`. A prompt is built as pieces, each either one of those or plain text, and only the control pieces are read with llama.cpp's special token parsing on. A selection or a window title that contains `<turn|>` and a made-up system turn is read as those letters. This is a second wall behind the nonce fences of ADR 0008 D139, which mark text as material but cannot stop a tokenizer from reading a control token in it. On the comparison's prompts the pieces gave exactly the tokens of the whole string. The layout belongs to this model, so a file whose vocabulary lacks either token is refused when it loads.

### D10. A wrong file is an error, not a crash

Where: `Sources/AwaazWriter/LlamaEngine.swift` (init), `Tests/AwaazWriterTests/LlamaEngineTests.swift` (LlamaEngineTests)

The file's header is read first with `gguf_init_from_file`, which takes under a millisecond on a wrong file and touches no Metal, so a missing, empty, cut short or unrelated file costs nothing. A file that passes, such as a GGUF with no model in it, is refused by the loader itself. Either way the caller gets `notLoaded`, llama.cpp's reason goes to the log, and the next request tries again. The tests give each kind to the real framework, which is also what proves it links and starts on CI. A real model never runs on CI: it is 2.6 GB, and its output was compared by hand with the comparison's.

### D11. The model is one more writer behind the guard

Where: `Sources/AwaazWriter/ModelWriter.swift` (ModelWriter)

`ModelWriter` builds the prompt with `PromptBuilder` and returns the text as a write, so callers wrap it in `GuardedWriter` as they would any writer, and its size cap, time budget, rules and one-at-a-time flag all hold (ADR 0008 D136, D137). Every failure here is an error, which the guard turns into the unchanged text: no model file, a wrong file, a prompt that leaves no room for its answer, a run that failed. So does an answer cut off at 700 tokens, the limit the comparison used: more than the longest time budget leaves room for at 15 to 20 ms a token, so it only stops a model that will not end. The errors hold counts and codes, no words, since the guard passes them on to be logged.

### D12. A run that failed takes the model with it

Where: `Sources/AwaazWriter/WriterModel.swift` (answer)

After one failed GPU command llama.cpp refuses every later one on the same context ("recreate the backend to recover"). So an answer that llama.cpp stopped frees the model, and the next request loads it afresh. A cancelled answer, a prompt that is too long and a cut off answer leave it loaded, since nothing is wrong with it.
