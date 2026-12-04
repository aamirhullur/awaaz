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

### D14. A meeting feeds each heard call piece to its pass, on the recognizer line

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.Parts.voices, MeetingCoordinator.feedVoices(_:in:))

A meeting makes one pass from the bundled models when it starts; the pass loads them at its first window (D9) and drops them when it finishes. Each call piece, once heard, is fed to the pass before the next piece is heard, so pieces land in call order (D5), and its audio is let go once it is heard and fed. Every heard call piece is fed, whether or not it made a line, so the windows see the whole call track; You pieces never are. The pass runs CoreML models on the Neural Engine the English engine uses, so feeding is a meeting turn on the recognizer line like hearing (ADR 0001 D74): refused while anyone holds the recognizer, and taken back by a press, after which the same piece is fed again after the take and lands once (D5). In release builds on an Apple M5 with other builds running (load average 12 to 34), feeding a real 456.9 s standup's 68 call pieces took 4.7 to 7.4 s in all, the longest piece 0.14 to 0.41 s, and a press during a feed had its take's recognizer started 0.11 to 0.25 s later (`MeetingStandupTests`); the same call looped to an hour took 32 to 58 s over 716 pieces, the longest 0.12 to 0.62 s (`RealCallTests`).

### D15. A call line takes the voice that covers most of its span

Where: `Sources/AwaazSpeakers/SpeakerSorting.swift` (SpeakerSorting.speaker(from:to:)), `Sources/Awaaz/Meetings/SpeakerAssignment.swift` (SpeakerAssignment)

A call line's span is its piece's, start to end; the words' own times run late (ADR 0002 D182), so the piece is the surer span. The voice whose spans overlap it the longest wins, the first-numbered on a tie. A line no voice overlaps keeps no speaker and reads Them: on the real standup the 7 such pieces of 68 were noise or near silence (RMS 0.002 to 0.07) that a stand-in recognizer had turned into lines. Only voices that own a line are stored, labelled 1 to N in the order their first lines begin, so Speaker 1 is the first speaker the transcript shows. You lines are never assigned: the You track is the person.

### D16. Voices are sorted once, when the call ends, and the meeting is sorting until then

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.stop())

After the drain (ADR 0017 D13) the meeting is stored with its end as `sorting`, the pass finishes (its last windows and one clustering, D7), the lines are read back from the store and every speaker is replaced in one transaction (ADR 0007 D105), and only then is the meeting `ready`. Lines are stored as they are heard, so sorting needs no line ids held in memory. The coordinator stays stopping until the meeting is ready, so a second meeting cannot start while one is being sorted. Without a pass the meeting goes straight to ready. The pass replaces every speaker (ADR 0007 D105), so it must never run once a person can name one: it runs only while the meeting is recording or sorting, when the Meetings page offers no rename (ADR 0011 D373), and a meeting that is ready is never sorted again, so a name given afterwards stays (`aNameGivenOnceSortedStays`).

### D17. Sorting never holds the recognizer

Where: `Sources/Awaaz/Meetings/MeetingCoordinator+Speakers.swift` (MeetingCoordinator.sortSpeakers(of:with:in:))

The finish runs after the call, when the person may start dictating at once, and its clustering cannot be cut short, so holding the recognizer line for it would keep a press waiting the length of the cluster: in release builds under the same load the finish took 0.20 to 0.43 s after the 456.9 s standup and 0.74 to 3.3 s after an hour of it, and the test process's footprint peaked at 184 to 228 MB over six runs, 70 to 72 MB of it there before the pass. It runs beside a take instead: only its last few windows touch the Neural Engine, and the clustering runs on the CPU.

### D18. A missing or failed pass costs the speakers, never a line

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.start(app:name:), MeetingCoordinator.feedVoices(_:in:)), `Sources/Awaaz/Meetings/MeetingCoordinator+Speakers.swift` (MeetingCoordinator.sortSpeakers(of:with:in:))

A build without the speaker models makes no pass. A pass whose models fail to load, or that throws on a piece, is dropped for the rest of the meeting and logged; one that fails to finish or store is logged. Either way the meeting becomes ready with its call lines unsorted, read as Them, and every line kept. A quit or crash also leaves the call lines unsorted, since the pass and its findings live only in memory (ADR 0017 D14, ADR 0007 D107).

### D19. Real-call tests run only when pointed at a call

Where: `Tests/AwaazTestSupport/CallRecording.swift` (CallRecording.folder), `Tests/AwaazTests/MeetingStandupTests.swift`, `Tests/AwaazSpeakersTests/RealCallTests.swift`

A real call's audio is personal, so it is never committed: the tests read a folder of `.wav` files named by `AWAAZ_CALL_AUDIO`, with a reference `transcript-speakers.md` beside it, and skip without it or without `AWAAZ_SPEAKER_MODELS`. `MeetingStandupTests` plays the call through the real coordinator, cutter and pass with a stand-in recognizer and checks each line's speaker against the reference; `RealCallTests` loops the call to an hour and times the pass. It is the variable the meetings soak reads, which verify.py clears with the models' (ADR 0017 D18, D13).
