# ADR 0016: Speakers

Status: accepted.

Context: How Awaaz sorts the voices on a call track while the call goes on, keeping no audio: the `AwaazSpeakers` library, its copy of FluidAudio's offline diarizer, the speaker models, and how a voice is matched against saved voiceprints. D14 to D19 cover how a meeting feeds it and stores what it sorts; the meeting itself is in ADR 0017. Each decision below carries a pointer, `ADR 0016 Dn`, beside the code it governs.

## Decisions

### D1. Its own target and its own copy of FluidAudio

Where: `Package.swift` (AwaazSpeakers)

The speaker pass is the `AwaazSpeakers` target, with no C++ target. It copies the parts of FluidAudio 0.18.5's offline diarizer it runs into `Sources/AwaazSpeakers/FluidAudio`, each file naming the file it comes from, with local changes marked `Awaaz:`, as `Sources/AwaazParakeet/FluidAudio` does for 0.17.5. The two copies stand apart: neither imports the other, and moving the English engine to a newer FluidAudio, or this pass to an older one, touches one copy only. The target depends on `AwaazParakeet` only to find and settle its models the same way (D9). The comment rule admits both copies as copied code.

### D2. No call audio in any file, ever

Where: `Sources/AwaazSpeakers/FluidAudio/AudioSampleSource.swift`, `OfflineDiarizerManager.swift` (cluster), `OfflineDiarizerTypes.swift` (OfflineDiarizerConfig); `Tests/AwaazSpeakersTests/NoAudioFileTests.swift`; `script/build.sh` (resource bundles)

Meeting audio is never stored, not even as a temporary file. The copy leaves out upstream's disk-backed and memory-mapped WAV sources, the embedding export to a file and the manager's bulk span embedding entry point, so the only audio source is an array in memory. Upstream's internal zero-vote re-embedding stays off (its default): it reads a span of the call's audio after clustering, which the pass no longer has. The prepared diarization it clusters carries an empty source. `NoAudioFileTests` checks the module's source for direct file-writing APIs. The app bundle excludes the speaker tests' resource bundle, which contains synthetic test audio.

### D3. Windows over the audio as it arrives, keeping masks and embeddings

Where: `Sources/AwaazSpeakers/WindowFeed.swift`, `FeedAudio.swift`, `Findings.swift`, `WindowAnalysis.swift`; `Sources/AwaazSpeakers/FluidAudio/OfflineSegmentationProcessor.swift` (process windowOffsets)

The offline diarizer reads the whole file in 10 s windows 2 s apart, then clusters. The pass runs the same windows at the same offsets as soon as each is fully received, over a rolling tail of audio, and keeps only what clustering reads: each window's speaker masks and its embeddings with their times. The segmentation processor takes the offsets to run, so a call of one window or a few is the same code as the whole file. Masks are kept as one byte per frame (a bit per speaker), since the weights clustering and reconstruction read are 0 or 1; embeddings drop their frame weights, which nothing after segmentation reads. On the synth fixture the pass matches the whole-file pass exactly (DER 0.00, `SpeakerPassTests`), and the bench found the same over an hour of real speech. In a release build on an Apple M5, an hour made by looping the synth fixture cost 48.6 s of work spread over the call and 3.4 s after it, with the test process at 318 MB resident at its peak.

### D4. fastcluster's centroid linkage, ported to Swift to the bit

Where: `Sources/AwaazSpeakers/FluidAudio/CentroidLinkage.swift`, `AHCClustering.swift` (cluster)

Upstream links fastcluster's C++ through a wrapper target. The pass ports the one path it runs, centroid linkage on Euclidean distances, to Swift, so the package needs no C++ target. The sums run in the C++ order with the same fused multiply-adds, so every row matches fastcluster's to the bit: `CentroidLinkageTests` compares against rows from the C++ built at -Os and -O0 for the synth embeddings, a random set and a set full of ties. On 4,000 points of 256 values the port and the C++ took the same 4.2 s and wrote identical rows. A value that is not finite returns nil, which AHC treats as the wrapper's error: each embedding its own cluster.

### D5. Pieces land by their start, once

Where: `Sources/AwaazSpeakers/WindowFeed.swift` (slices, append)

A piece says where it starts in the call. A gap before it is filled with silence; the part of a piece before what has already arrived is dropped, so a repeated or overlapping piece lands once. A piece is cut into slices of at most one window, and the windows ready before a slice run before it is appended, so the retained tail stays under 20 s (`theFeedHoldsUnderTwoWindows`, and the pass's `mostHeldSeconds`). Models can also hold temporary copies of the windows they run. A piece that starts before the call, stamped a moment before the meeting's start, keeps only its part from the start on, by the same rule (`aPieceThatStartsBeforeTheCallKeepsOnlyItsPartAfter`), so a clock edge never stops the app. A piece whose call is cancelled can be sent again: the slices it appended are dropped as already arrived, and the windows left waiting run first (`aPieceRetriedAfterAStopLandsOnce` checks this in the feed). `aPrecancelledPieceCanBeSentAgain` checks the result of replaying a piece on the real models after cancellation at entry.

### D6. Windows deep in silence are skipped

Where: `Sources/AwaazSpeakers/WindowFeed.swift` (skippable)

A window of zeros hears no one (`silenceHearsNoOne` checks it on the models), and a frame's speakers are averaged over the windows that cover it. A window is skipped only when every window that shares a frame with it is all zeros too: the samples from one window less a step before it to two windows less a step after its start lie in one gap. Then each frame it covers averages to nobody either way, and the result is the whole-file pass's (`aLongSilenceSkipsWindowsAndChangesNothing`). An interior gap shorter than 26 s skips nothing; at the start of the call a gap of 18 s can skip the first window because there are no earlier windows. The gap before a piece is known to be silent up to the piece's start as soon as the piece arrives, so the decision reads that far ahead. A skip uses at most 8 s of lookahead beyond its window, and no cancellation point interrupts a skip before the next gap slice commits that lookahead.

### D7. One clustering at the end, over the same windows

Where: `Sources/AwaazSpeakers/WindowFeed.swift` (ready), `SpeakerPass.swift` (cluster), `SpeakerSorting.swift` (init)

At the finish, the windows that start before the end of the call and run past it are run with the missing samples read as zeros, as the whole-file pass pads its last windows. The findings are clustered once, by upstream's own code. Spans are clipped to the call's end, and speakers are numbered by when each first speaks, so the numbers read in order down a transcript.

### D8. Heavy work off the caller; one call at a time

Where: `Sources/AwaazSpeakers/SpeakerPass.swift` (analyze, run, begin)

The models, unpacking the masks, clustering and sorting run off the caller in `@concurrent` methods that take values. The feed and findings stay with the caller and change only between awaits. A pass is not Sendable and takes one call at a time, checked on entry. Add and finish check for cancellation before changing the pass. Each add runs only the windows its piece completes, five for a 10 s piece: over the looped hour the longest call took 0.26 s.

### D9. The models: one folder, loaded on first use, let go at the finish

Where: `Sources/AwaazSpeakers/SpeakerModels.swift` (load), `Sources/AwaazSpeakers/FluidAudio/OfflineDiarizerModels.swift` (load), `SpeakerPass.swift` (loaded, finish)

The four compiled models and `plda-parameters.json` come from one folder named `speaker-diarization`, found in the bundle's `Resources/Models` like the English model and settled outside the bundle the same way (ADR 0014 D26 to D34), so CoreML can reuse its compiled copy. Calls in one process settle the folder one at a time, before loading the models (ADR 0014 D28). Segmentation, embedding and PLDA run on the CPU and Neural Engine, as the bench ran them, and the filter bank on the CPU only, where upstream pins it. A pass loads them at its first window, not when it is made, and drops them, and its findings, when it finishes.

### D10. Matching a voice to a voiceprint

Where: `Sources/AwaazSpeakers/VoiceprintMatch.swift` (match)

A voice is compared with each saved voiceprint by cosine distance. It is named when the nearest is within 0.40 and the next is at least 0.25 farther; asked about when the nearest is within 0.65; unknown beyond. A voice with under 30 s of speech is not judged, since a short centroid is noisy.

### D11. Bundled only beside the English model

Where: `script/build.sh`, `script/model-layout.sh` (stage_speakers)

The speaker models are fetched and staged into `Contents/Resources/Models/speaker-diarization` only when the English model is bundled. Staging copies the pinned manifest's files and checks their sizes and sums again before signing, since another build can replace the shared cache during compilation. `AWAAZ_NO_MODELS=1` and `AWAAZ_BUNDLE_MODELS=0` builds carry neither.

### D12. Pinned files, not a listing

Where: `script/fetch-models.sh` (speakers), `script/speakers.manifest`

`fetch-models.sh speakers` reads `FluidInference/speaker-diarization-coreml` at one commit, and takes the files, sizes and SHA-256 sums from `script/speakers.manifest` rather than from the Hugging Face listing, so every file is checked, the LFS weights and the small files alike, and it works offline from FluidAudio's own cache. The installed files are checked against the pinned sizes and sums on every fetch, including when the installed manifest already matches. Fetches of the same speaker cache hold one file lock from the first check through publication. A retry keeps staging files whose sizes and sums match. If a resumed file reaches its expected size but fails its checksum, the fetch retries that one file once from byte zero.

### D13. Model tests run only when pointed at the models

Where: `Tests/AwaazSpeakersTests/Fixture.swift` (models), `SpeakerPassTests.swift`, `script/verify.py` (Bundles)

`SpeakerPassTests` runs the real models only with `AWAAZ_SPEAKER_MODELS` set to their folder, and skips otherwise, so an explicit `swift test` can run them. `verify.py` clears the variable for its test bundles so its content cache and CI never depend on what this Mac has. The fixture is 33 s cut from the bench's synthetic four-voice file, with its script.

### D14. A bounded worker takes the call's final stretches

Where: `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.hearPhrases(_:))

The hearing loop offers the audio of each stretch of a call phrase as it turns final, in order, including stretches that made no line (ADR 0002 D185). The You track is never offered. An independent utility-priority task owns the pass and loads the bundled models off the main actor at the first window (D9). Stretches wait in a backlog bounded in seconds, not stretches, besides the one the worker is feeding and the pass's rolling tail (D3); a full backlog drops its oldest stretches and the pass goes on (D21). A timed-out pass that still has not returned occupies the worker slot, so subsequent meetings record and stay unsorted without accumulating model work.

### D15. A call line takes the voice that covers most of its span

Where: `Sources/AwaazSpeakers/SpeakerSorting.swift` (SpeakerSorting.speaker(from:to:)), `Sources/Awaaz/Meetings/SpeakerAssignment.swift` (SpeakerAssignment)

A call line's span is the stretch of its phrase that turned final, start to end; the words' own times run late (ADR 0002 D182), so the stretch is the surer span. The voice whose spans overlap it the longest wins, the first-numbered on a tie. A line no voice overlaps keeps no speaker and reads Them: on the real standup the 7 such pieces of 68 were noise or near silence (RMS 0.002 to 0.07) that a stand-in recognizer had turned into lines. Only voices that own a line are stored, labelled 1 to N in the order their first lines begin, so Speaker 1 is the first speaker the transcript shows. You lines are never assigned: the You track is the person.

### D16. Stop gives speaker sorting five seconds after the transcript drains

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.stop()), `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker.awaitSorting(on:)), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.completeSpeakerSorting(of:speakers:lines:))

After the transcript drain (ADR 0017 D13), a meeting with a running pass is stored with its end as `sorting`, then publishes that phase for the open Meetings page (ADR 0011 D367). Closing the worker's input lets its pending pieces drain, followed by the last windows and clustering (D7). An absolute deadline is captured on the injected clock when the transcript drains, before the sorting state is stored. A one-shot sleep closes the result stream at that deadline, and accepting a result checks the clock again even if the sleeping task has not run. The stopping coordinator marks the worker discarded, closes the streams immediately and requests task cancellation on a utility dispatch queue. The worker checks the discard flag before opening the models, feeding another piece or starting final clustering, even if task cancellation has yet to run. Swift runs cancellation handlers synchronously in the caller of cancel(), so a stuck handler cannot hold the main actor or delay ready. The worker still occupies its slot until it exits. Only the stopping coordinator can write the result. A late result has no path to the store. The store replaces the speakers and sets the meeting ready in one transaction guarded by `sorting`. If assignment fails, a separate state-only write makes the transcript ready where the store is still writable. Both writes require the stored state to remain sorting. A rejected initial sorting write falls back to one state-only write from recording to ready with the same end time. If the store also rejects that write, the saved lines remain for launch recovery. Quit abandons any result the coordinator has yet to hand off to the store. If the assignment transaction is already underway when Quit begins, SQLite either commits the assignments and ready state together or leaves the saved lines in sorting for launch recovery to mark interrupted (ADR 0017 D14). A name given after ready cannot be replaced by the sorting pass.

Optimized benchmarks on a 10-core Apple M5 timed assignment plus ready, including the encrypted SQLite commit, in batches of 21 synthetic one-hour meetings with 640 call lines and four speakers. The previous implementation took 7.2 ms median and 48.1 ms worst in the higher-load batch (1-minute load average 5.63 to 5.37). The version without the Quit commit observer took 7.9 ms median and 35.0 ms worst with a release build running alongside it (1-minute load average 4.33 to 4.19). A second batch on that version measured 7.1 ms median and 10.4 ms worst (1-minute load average 3.65 at the end). At these measured durations the single transaction shares the store queue with the existing synchronous Meetings reads and edits. The page keeps the same selection, rename and undo semantics as main. Moving app-wide store calls off the main actor is separate work.

### D17. Speaker work is independent of the recognizer line

Where: `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker.sort(_:voices:)), `Tests/AwaazTests/MeetingSpeakersTests.swift`

Only hearing the meeting's pieces uses the recognizer line (ADR 0001 D71 and D72). Model loading, live speaker inference and final clustering all run independently. The recognizer never waits for cancellation or completion of the speaker task. Model settlement takes turns only within each destination (ADR 0014 D28), so a reload of the English engine does not wait on the speaker model cache either. Core ML still schedules both models on shared hardware. Each regression holds one step, the synchronous step that makes the pass (blocking its thread), the first feed or a later feed, and requires a real coordinator take to start recognition and post a paste stroke through the test pasteboard before the step is released. A startup on the main actor would block the take, so the fake records it as a failure at once instead of blocking, and the shared main actor never freezes for other tests.

### D18. A missing or failed pass costs the speakers, never a line

Where: `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker), `Sources/Awaaz/Meetings/MeetingCoordinator+Speakers.swift` (MeetingCoordinator.completeSorting(of:with:in:))

Missing models, a pass failure or the sorting deadline leave the saved call lines as Them; a full backlog leaves only the lines of the pieces it dropped as Them (D21). A failed pass stops receiving audio and releases its state when its task returns. The transcript is stored as it is heard, and speaker work has no way to delay its drain. A quit or crash before the assignment transaction commits keeps the saved lines unsorted, and launch recovery marks a meeting left in recording or sorting interrupted (ADR 0017 D14, ADR 0007 D107).

### D19. Real-call tests run only when pointed at a call

Where: `Tests/AwaazTestSupport/CallRecording.swift` (CallRecording.folder), `Tests/AwaazTests/MeetingStandupTests.swift`, `Tests/AwaazSpeakersTests/RealCallTests.swift`

A real call's audio is personal, so it is never committed: the tests read a folder of `.wav` files named by `AWAAZ_CALL_AUDIO`, with a reference `transcript-speakers.md` beside it, and skip without it or without `AWAAZ_SPEAKER_MODELS`. `MeetingStandupTests` plays the call through the real coordinator, cutter, worker and pass with a stand-in recognizer and checks each line's speaker against the reference. `RealCallTests` loops the call to an hour and measures the pass in isolation. The unit tests with a held worker cover the queue, deadline and paste ordering independently of model performance. verify.py clears the recording and model variables, as with the meetings soak (ADR 0017 D18, D13).

### D20. CI runs the speaker models, and a Neural Engine sets the score

Where: `.github/workflows/models.yml` (gate, speakers), `Tests/AwaazSpeakersTests/Fixture.swift` (hasNeuralEngine), `SpeakerPassTests.swift` (theFourVoicesOfTheScriptAreHeard, withoutANeuralEngineTheScriptKeepsMostOfItsVoices)

A separate workflow runs `AwaazSpeakersTests` with `AWAAZ_SPEAKER_MODELS` set, on the same free hosted runner as ci.yml. It fetches the models with `script/fetch-models.sh speakers`, as a fresh clone does, and caches the 18 MB folder under a key made from `script/speakers.manifest`, so only a change to the pinned files fetches again. Only non-PR runs save the models, as ci.yml saves its build (ADR 0014 D4). The job reads main's build cache without saving one. It runs on PRs and pushes to main that touch the whole build of the speaker tests (`AwaazSpeakers`, `AwaazParakeet`, `AwaazSpeech`, `AwaazAudio`, `AwaazTestSupport`, the speaker tests), the fetch script, the manifest, the mtime script or the package, and on main every Monday and Thursday: GitHub evicts a cache unused for 7 days, a weekly run that starts late can lose to that, and a Hugging Face fetch per PR would meet its anonymous rate limits. The job runs only once the repo is public, checked by a gate job as the sanitizers do (ADR 0014 D6), since a schedule payload may carry no repository. It fails unless `SpeakerPassTests` reports passed, so a suite that skips for want of the models never shows green. The models load for the Neural Engine, which the runner lacks: it lists only a CPU and a paravirtual GPU. There, the CPU only, CPU and GPU, and CPU and Neural Engine settings all hear 3 voices in the synthetic call, with a DER of 0.226 against its script, and every setting matches the whole-track pass exactly (DER 0.0). The pass's own property, that uneven pieces sort as the whole track does, runs everywhere. The score against the script (4 voices, DER under 0.1) was tuned on Neural Engine output, and every Mac Awaaz runs on has one; that test skips, with its reason in the log, on a machine without one. Without a Neural Engine a floor takes its place: 3 or 4 voices and a DER under 0.3. The equivalence alone stays green when shared code collapses both passes to fewer voices: capping the clustering at 2 voices kept the pass equal to the whole track and failed only the floor. `RealCallTests`, `MeetingStandupTests` and the meetings soak stay on the Mac: they need a real call's audio, which is never committed (D19).

### D21. The speaker backlog holds what the call's take can hold, and a full one drops its oldest stretches

Where: `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker.Backlog, SpeakerWorker.offer(_:)), `Sources/AwaazMeetings/PieceQueue.swift` (PieceQueue), `Tests/AwaazTests/SpeakerWorkerTests.swift`

Stretches reach the worker only once heard, so whenever the recognizer was busy (a long dictation mid-call, the English engine still loading) the hearing loop releases what the call's take held all at once, and the first of them waits while the speaker models load (D9). That burst is at most the take's 300 s (ADR 0017 D2), so the backlog is a `PieceQueue` with the same bound, about 19 MB of 16 kHz floats at most. Past the bound the backlog drops its oldest stretches, as the take does, and logs as an error, like the take's overflow, once per run of drops: the seconds dropped and the span of the call they covered, when the next stretch fits or the backlog closes. Closing it at stop logs the seconds still waiting. In a release build on a 10-core Apple M5 with the real models, a full 300 s backlog of a real call fed and finished in 1.9 s to 2.0 s (1.9 s of CPU, three runs, 2026-12-07), inside the 5 s given at stop (D16). The pass goes on: a dropped span reads as silence (D5), so the lines in it overlap no voice and read Them (D15), and every other line is still sorted. The backlog never makes the hearing loop wait, since speaker work must not delay the transcript (D17, D18), and never writes audio to a file (D2). Until 2026-12-05 it held eight pieces, a heard 10 s piece each then, and a full one discarded the whole pass: two minutes of call heard at once while the models loaded left the whole call unsorted, and `MeetingStandupTests`, which plays its call a minute at a time, failed that way.

### D22. The pass keeps a running sort of the voices while the call goes on

Where: `Sources/AwaazSpeakers/LiveVoices.swift` (LiveVoices), `Sources/AwaazSpeakers/SpeakerPass.swift` (SpeakerPass.voicesSoFar()), `Sources/AwaazSpeakers/VoiceSorting.swift` (VoiceSorting.voicesSoFar()), `Tests/AwaazSpeakersTests/LiveVoicesTests.swift`, `Tests/AwaazSpeakersTests/LiveVoicesBenchTests.swift`, `.github/workflows/models.yml` (Live voices bench)

The sorting at the end (D7) clusters every window at once, so it cannot say who said a line while the call goes on. The pass also keeps `LiveVoices`, a running sort it updates as each window runs, for the meeting panel to label lines before the call ends. Each voice a window hears joins the nearest voice heard so far when it is within a cosine distance of 0.4 of the sum of that voice's unit embeddings, or starts a voice of its own when it holds at least 1 s of speech; the window's longest voice is placed first, and two voices of one window never join one voice. A voice is never merged or renumbered, so a voice's number never changes under a line, and one person can split in two where the sorting at the end would not. A line takes the voice that covers most of its span, as at the end (D15). Who spoke when is kept for the last 300 s; each voice keeps the sum of its unit embeddings and its seconds of speech, each moment counted once however many windows cover it, so a voice with 30 s of speech can be compared with saved voiceprints as D10 says; the bench below shows D10 alone is not enough to name a voice live. The running sort is let go with the findings at the finish (D9). It adds a few vector sums per window to the pass's work, measured below, and keeps well under a megabyte however long the call: who spoke when for 300 s and 256 numbers a voice (inferred from those sizes, not measured).

`LiveVoicesBenchTests` chose the rule by measuring. It makes calls of made-up people from the Mac's own voices (`say -o`, never played aloud, no audio kept after the run), plays each through the pass's windows on a clock where a line's audio arrives once the line is heard and the silence the cutter has settled arrives every half second, never past a line not yet heard. A line shows 0.9 s after it ends, 0.6 s of pause for its phrase to turn final and 0.3 s to hear it, and turns less than 0.6 s apart make one line, as one phrase stays open across a shorter pause. The rules are joining within 0.3, 0.4 and 0.5, and running the sorting at the end again over the windows so far, every 15 windows or each time they grow by a quarter, with joining between runs and each run taking over the numbers the lines already show. Each rule is read three ways: a shown line follows the voice its windows hear most while it is among the latest 30 lines, keeps the first voice it shows, or follows its windows in the call's first minute and then keeps its first voice. The bench scores each against the sorting at the end: lines given the same person under the best one to one map, lines that would keep their label at the end, how long a shown line waits for a label, how often a shown label changes, and the rule's own time, its elapsed time apart from the pass's windows. It runs only with AWAAZ_LIVE_BENCH=1 and the speaker models, as a step of the Models workflow started by hand, so pull requests do not pay for it.

Measured on 2026-12-08 in Models run 48183168358 on GitHub's runner, which has no Neural Engine, so the models ran on the CPU. The run was at this change's first commit; the commit after it changed only the bench's comments, how it waits for `say` and where its clock is kept, not what it measures. There are four made-up calls: two people (Ana, Bo, 180 s), four (Ana, Bo, Cy, Dee, 300 s), six (Ana, Bo, Cy, Dee, Eli, Fay, 360 s), and four where Jo joins at 150 s (Gil, Hal, Ivy, Jo, 300 s). Right counts the lines whose label when the call ends gives the person who said most of the line, under the best one to one map from voices to people; same as the end counts the lines labelled as the sorting at the end labels them, under the best one to one map; label changes count each time a shown line's label changed. The live columns use the reading where a shown line follows its windows while it is among the latest 30 lines:

| Call (lines) | End sort: right | Join within 0.4: right, same as the end, label changes, rule time | End sort run again every 15 windows: right, same as the end, label changes, rule time |
|---|---|---|---|
| Two people (33) | 31 | 32, 32, 3, 0.04 s | 32, 32, 3, 1.53 s |
| Four people (46) | 37 | 39, 41, 13, 0.10 s | 36, 40, 18, 5.75 s |
| Six people (60) | 44 | 47, 48, 21, 0.11 s | 45, 54, 28, 6.66 s |
| Four, Jo joining at 150 s (49) | 43 | 42, 47, 7, 0.07 s | 43, 48, 13, 4.91 s |

Running the end sort again each time the windows grow by a quarter got the same lines right as every 15 windows on all four calls, in 1.6 to 6.2 s (measured). Join within 0.4 is kept. Measured: it labels as many lines right as running the end sort again, or more, on three calls and one fewer on the fourth, in 1/35 to 1/67 of the time, about 1/60 on the calls of four or more people, and its time is 0.3 to 0.6 percent of the pass's own window work on the same calls (15.7 to 22.7 s a call). Within 0.3 starts extra voices, 5 for the four people of each four-person call and 8 for six people, and gets 37 of 46 and 46 of 60 right where 0.4 gets 39 and 47 (measured). Within 0.5 finds 6 voices for six people but gets 40 of 60 right (measured); some people's windows then join another person's voice (inferred from the lower count with the right number of voices). On the two-person and the late-joiner calls all three distances score the same (measured).

The two readings that hold a label lose accuracy (measured, join within 0.4, lines right when the line follows its windows, keeps the first voice it shows, or follows them only in the call's first minute): two people 32, 31 and 30 of 33; four 39, 28 and 29 of 46; six 47, 38 and 40 of 60; the late joiner 42, 39 and 40 of 49. Keeping the first voice never changes a label and following only in the first minute changes at most 2, while following changes labels 3, 13, 21 and 7 times, 2, 12, 19 and 6 of them after the first minute (measured). The first voice a line shows often comes from the first windows over it, before the windows that cover the rest of it have run (inferred). So the panel cannot use either holding rule as tested: its change picks another, such as following a line's windows until every window over it has run and then holding, and measures it on this bench.

The wait from when a line shows to its first label (measured, join within 0.4, the same for every distance and reading): two people median 0.38 s, 90th percentile 5.23 s, longest 13.38 s, 4 lines over 3 s; four people 0.44, 1.05 and 19.14 s, 2 lines over 3 s; six people 0.38, 1.21 and 6.98 s, 4 lines over 3 s and 1 line never labelled; the late joiner 0.35, 0.83 and 14.40 s, 2 lines over 3 s. Most lines are labelled within 3 s, but 2 to 4 lines a call are not, so the 3 s target is not met yet. Since the longest wait on each call is the same under every rule tested, it comes from when the windows run, not from the rule (inferred); the bench already feeds the settled silence the panel's change will add, so that change has to find the rest of the delay before it can promise 3 s.

Naming (measured): Cy's voiceprint is the voice the end sort gives Cy in a 90 s made-up call of Cy and Gus, and each live voice is matched against it with D10's rule as the call goes on. On the two-person call nobody is named, the nearest being Ana at 0.42, which is right since Cy is not in it. On the four-person call Cy's voice is named Cy at 260 s at a distance of 0.03, but Ana's voice is named Cy first, at 95 s at 0.32: one voiceprint names two voices. On the six-person call Cy's voice is named only at 349 s of the 360 s call (Cy's lines reach 30 s of speech at 337 s). On the late-joiner call, where Cy is not present, Gil's voice is named Cy at 143 s at 0.39. With one saved voiceprint there is no second one for D10's margin to compare against, so any voice within 0.40 is named (read in `VoiceprintMatch.match`); the Mac voices behind Ana, Gil and Cy may also be closer than real people are (inferred). So the panel's change lets one voiceprint name at most one live voice, the nearest, which would have kept Ana's voice unnamed on the four-person call; it would still have named Gil's voice on the late-joiner call, the nearest there, so the change also needs a tighter bar for a live name and measures it here (inferred). The sorting at the end keeps D10 as it is.
