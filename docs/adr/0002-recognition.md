# ADR 0002: Recognition

Status: accepted.

Context: How speech becomes words: Parakeet Unified on CoreML in AwaazParakeet, Apple's recognizer in AwaazSpeech, and how a take's live and final passes meet. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0002 Dn`, where the comment was.

## Decisions

### D1. English take refused while model prepares

Where: `Sources/Awaaz/App/AppState.swift` (AppState.englishModel)

Whether the English model is loaded, for the menu's status line; nil in a build without it. An English take pressed while it prepares is refused and says so.

### D2. Router joins downloaded model after load

Where: `Sources/Awaaz/App/AppState.swift` (AppState.router)

Routes each take to Unified or Apple's recognizer; a downloaded model joins it once it has loaded.

### D3. Unified hears English, Apple the rest

Where: `Sources/Awaaz/App/AppState.swift` (AppState.init)

A build with Unified's models (both apps, unless built without models) hears English with it, preview and paste from one model, and every other language with Apple's. A build that downloads the model hears English with Apple's until it has loaded.

### D4. Model compile at userInitiated priority

Where: `Sources/Awaaz/App/AppState.swift` (AppState.init), `Sources/Awaaz/App/Quit.swift` (Quit.headless)

User-initiated: the Neural Engine compiles a new model at its client's priority, and a first compile at utility took minutes under load (2026-10-20). `ModelLoadPriorityTests` fails on a task in AppState, Prewarm or AwaazParakeet that loads or warms a model at any other priority; the whole-take load (D84) had none until it did.

### D5. Downloaded model loads behind Apple's recognizer

Where: `Sources/Awaaz/App/AppState.swift` (AppState.loadDownloadedModel)

Loads the model just downloaded, then hands English takes to it. Until it is ready they stay with Apple's recognizer rather than being refused through its first compile, which can take a minute.

### D6. Downloaded model compiles at userInitiated

Where: `Sources/Awaaz/App/AppState.swift` (AppState.loadDownloadedModel)

User-initiated, as at launch: the Neural Engine compiles at its client's priority.

### D7. English download starts at welcome step

Where: `Sources/Awaaz/App/EnglishDownload.swift` (EnglishDownload)

The English model's download, for onboarding and Settings, Models: nothing to do in a build that carries it, else its progress, the model's first load, ready, or failed with a retry. Started at onboarding's welcome step, so it runs while the person grants permissions, or at launch once onboarding is done. `installed` hands the unpacked model to the app, which says when it has loaded.

### D8. Unpacked model kept for load retry

Where: `Sources/Awaaz/App/EnglishDownload.swift` (EnglishDownload.unpacked)

The unpacked model, kept so a retry after a failed load loads it again.

### D9. Apple recognizer not used for English with Parakeet

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.hearsWithApple)

Whether takes in `locale` go to Apple's recognizer, which needs `speech`; AppState keeps it current. False for English once Parakeet is in.

### D10. Engine picked per take, kept to its end

Where: `Sources/Awaaz/Take/LiveEngine.swift` (RoutedRecognizer)

Which engine hears a take live, chosen at each take's start by its language: Parakeet Unified for English when the build carries its models (both apps) or has downloaded them, Apple's SpeechTranscriber for every other take and in a build without them. The engine a take starts on hears it to the end, whatever the next take picks.

### D11. Track the engine whose finish is in flight

Where: `Sources/Awaaz/Take/LiveEngine.swift` (RoutedRecognizer.finishing)

The engine whose finish is still in flight, and which finish it is: a take the coordinator gives up on is cancelled there, or the engine keeps its session open and refuses the next take.

### D12. Apple hears every language but loaded English

Where: `Sources/Awaaz/Take/LiveEngine.swift` (LiveEngine.hearsWithApple)

Whether a take in `locale` goes to Apple's recognizer: every language but English, and English too in a build without Unified's models or before a downloaded one has loaded.

### D13. Unified takes over from the next take

Where: `Sources/Awaaz/Take/LiveEngine.swift` (LiveEngine.use)

Hears English with `unified` from the next take: a downloaded model, once it has loaded.

### D14. No silent fallback to Apple for English

Where: `Sources/Awaaz/Take/LiveEngine.swift` (RoutedRecognizer.start)

An English take refused while Unified's models load stays refused: Apple's recognizer hears English differently, and a quiet swap would surprise.

### D15. Live text keeps updating after release

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.RecognitionRun.liveSoFar)

Everything the live recognizer has heard so far, its volatile tail included; it keeps updating after the release while the recognizer hears the take's last audio.

### D16. Release the recognizer only once its session is up

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.stopCapture)

The recognizer begins its last work now, beside the tail capture still hears. Only once this take's own session is up: before that the recognizer holds the take before.

### D17. Recognition waits for the previous session

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startRecognition)

The take before may still be finishing its live session.

### D18. Refuse takes while models prepare

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startRecognition)

The models are loading or compiling: the take is refused now, with a caption saying so, rather than held open until they are ready.

### D19. Short taps wait for the analyzer

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finishRecognition)

A very short tap releases before the analyzer is up; wait for it either way.

### D20. Dropped take's cancel frees the recognizer

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finishRecognition)

A take dropped before its finish returned had its live session cancelled, and that cancel lets the next take through once the engine has put the session away. The abandoned finish returns as the cancel begins, with the session still open.

### D21. Silent takes wait 1.5s for the finish

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.quietLiveBudget)

How long a take with no voice in it waits for the live recognizer's finish before it ends with nothing heard. A finish takes 0.3 to 1.2 s; one stuck behind a model compile took 20 s with the pill on Writing (2026-10-04).

### D22. Takes with words wait 8s for the finish

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.liveBudget)

How long a take waits for the live recognizer's finish before it settles on the words heard so far. A take with a voice but no words yet waits on, so no speech is lost, until `liveLimit`.

### D23. Live finish fails after 20s

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.liveLimit)

The longest any take waits for the live recognizer's finish; past it the take fails and says so. A finish takes a second or two on a loaded engine; a longer one is stuck.

### D24. Slow live finish settles but keeps running

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.liveFinish)

The live recognizer's finish, or, when it is slow, what the take settles on without it: nothing for a take with no voice in it, the words so far for one with words. Nil when the take ended meanwhile or the recognizer never started. The finish keeps running either way and the next take waits for it.

### D25. Abandon a live finish on cancel

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.end(take:cancelling:))

A live finish still in flight is abandoned, not awaited: a take dropped behind a slow finish once held the recognizer, and so the next press, until that finish returned.

### D26. Cancel recognizer only after it started

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.cancelRecognizer)

Cancels the take's live session once it has started, so a recognizer still starting does not stay open into the next take.

### D27. Settled takes abandon their slow finish

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.end(take:cancelling:))

A take that settled without its slow live finish still holds the recognizer: the finish is abandoned, as a cancelled take's is, and the next take waits only for that. A press right after a quiet tap once started over the finish and failed.

### D28. 200 or no status restarts the file

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader)

A whole body: a server that ignores Range, or a file:// source.

### D29. Unexpected range restarts the download

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader)

A range other than the one asked for: start over from zero.

### D30. Short body is an interruption

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader)

A body that ended short of the pin; one past it stopped above.

### D31. Retry failed model loads at 10 s and 30 s

Where: `Sources/AwaazParakeet/LoadRetry.swift` (LoadRetry)

How a model load that failed is tried again. CoreML can fail to build the encoder's plan while the Mac is busy: both apps restarted on a wake from hibernate, at a load average of 55, failed to load, and the same load took 14 s at the next press (2026-11-06). Without a retry the models stayed unloaded until that press, which was refused while they loaded.

### D32. Retry skips cancelled loads

Where: `Sources/AwaazParakeet/LoadRetry.swift` (run)

Runs `load` until it succeeds or the waits run out, sleeping on `clock` between attempts, and throws the last failure; `failed` hears each failure that is tried again. A cancelled load is not tried again.

### D34. Rolling word keeps key for rematch

Where: `Sources/AwaazParakeet/RollingPass.swift` (Word)

A word of a window: its tokens' text with the punctuation after it, when it was emitted, and its letters alone for finding it again in another window. The meeting-piece path supplies engine confidences and keeps the least sure token's confidence (D182). Dictation uses the default token confidence of 1 and does not use word confidence.

### D35. Pieces before first word start

Where: `Sources/AwaazParakeet/RollingPass.swift` (isWord)

False for the pieces before a window's first word start: no word of their own.

### D36. Empty window carries only its last stretch

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass)

A window that committed nothing past its own context carries only its last stretch, where any word it left uncommitted is.

### D37. Trailing silence padded after each take

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.trailingSilence(for:))

Seconds of silence after the take so the decoder hears its last word out, each 160 ms of it one more encoder step at release. On 99 takes cut where the release now ends them, the fastest encoder kept every word of every take of more than one word with 0.16 s and 0.24 s, and lost the end of a last word with 0.08 s ("work tree" as "work t") and with none ("Merge it" as "Merge"); 0.24 s keeps a margin. The slower encoders hold more look-ahead back for the last window and keep the 0.5 s they were measured with.

### D38. Whole-take pass hears 0.3 s of padding

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.wholeTakeSilence)

Seconds of silence after the audio the whole-take pass hears, for the same reason: with none it dropped a short last word ending right at the release ("Catch me up" as "Catch me", 4 of 8 takes on 2026-10-27), and 0.3 s heard it on all 6 recordings that lost it.

### D39. Session id scopes an abandoned finish

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.Session.id)

Tells the take apart from the next: a finish the coordinator abandoned ends only its own.

### D40. Cancel flag while putting away

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (isCancelled)

Set by `cancel` while the session is still being put away.

### D41. Take holds its own engine reference

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.Session.engine)

The loaded models the take runs on, held by the take so a release or a latency change meanwhile never pulls them from under it. The models are shared by every stream the engine hears (D189); the take's own audio, windows and transcript are its stream, `.take`.

### D42. Fed buffers are chained in order

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.Session.work)

The task that hears the buffers fed so far, one after another, so they reach the engine in the order they came. One task runs at a time: a buffer fed while it runs waits in the session (D179), and one fed after it ran out starts the next, chained behind it, so a failure stays the failure of the whole take.

### D43. Stall detection from last change

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (lastChange)

When the shown words last changed, and how much of the take had been fed then: a long gap with a voice in it is the live words stalling.

### D44. Audio zero is first buffer minus length

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (audioZero)

When the take's first audio was spoken: its first buffer's arrival less its length.

### D45. Word lag spoken to shown

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (wordLags)

For each word shown live, seconds from when it was spoken to when it was first shown, greyed or committed.

### D46. Shown words keyed by 80 ms frame

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (shownWords)

The words already counted in `wordLags`, by their start in 80 ms frames.

### D47. Head start pass begun at release

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (headStart)

The whole-take pass begun at the release, and how many samples it heard.

### D48. Rolling passes are chained

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.Rolling.chain)

The passes so far, chained so each window joins the commit of the one before.

### D49. One rolling pass at a time

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (inFlight)

Whether a pass is running: one at a time.

### D50. Rolling failure falls back at release

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (failed)

Whether a pass failed: the take then falls back to the whole-take pass at release.

### D51. Rolling checks in take seconds

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (checkedAt)

Seconds into the take the cut check last ran, and the last pass began.

### D52. Cancel count for tests

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (cancelCalls)

How many times `cancel` was called, for tests to know one is under way.

### D53. Rolling pass setting

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (usesRollingPass)

Whether a long take is heard whole as it goes (`RollingPass`), so the release hears only its last stretch; the app turns it on from Settings.

### D54. Take starts once engine loaded

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (engine)

The streaming models once `loading` finished, which is when a take may start.

### D55. Whole-take models may be absent

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (wholeLoading)

The whole-take pass's models, loading or loaded; nil in a build without its encoder.

### D56. Whole-take usable once loaded

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (whole)

The whole-take pass once its models are loaded, which is when a take may use it.

### D57. Whole-take toggle for comparison

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (usesWholeTake)

Whether a take's text is the whole-take pass's; off to compare it with streaming alone.

### D58. Whole-take pass waits up to 1500 ms

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.wholeTakeBudget)

How long after capture ends a take waits for the whole-take pass; past it the streaming text is pasted. At 250 ms most takes over 15 s pasted streaming's text, 4.3 percent of words wrong to the pass's 2.8 on real takes (2026-10-18), so a long take waits longer.

### D59. Silent tail thresholds

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (overNoise)

A tail no louder than this many dB over the take's room noise holds no voice, when it is also `underVoice` dB under the take's voice.

### D60. Sure voice level

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (surelyVoice)

A take whose loudest tenth of a second reaches this, in dBFS, held a voice for certain; under `AudioLevel.tapCeiling` it held none.

### D61. Rolling cut check cadence

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (checkForCut)

Every 100 ms of a rolling take: starts a pass once the uncommitted stretch has run `RollingPass.cutAfter` seconds, and again `cutRetry` seconds later when it found no gap to cut at. Nothing starts once the key is released or a pass is running or failed.

### D62. Rolling pass commits up to a gap

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (startRolling)

Hears the window ending at sample `end` whole, after the passes before it, and commits its words up to a gap.

### D63. Rolling pass runs one encoder window

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.startRolling(end:))

One encoder run: a stretch longer than the window is cut in its first window, and the next pass hears on from there.

### D64. Drop rolling passes that outlive their take

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.absorb(_:into:windowStart:end:began:))

Joins what a rolling pass heard to the commit of `take`. A pass that outlived its take, which a cancel does not wait for, is dropped: the session now may be the next take's.

### D65. Rolling debug for replay

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (debug)

Writes `line` to standard error when AWAAZ_ROLLING_DEBUG is set, for a replay: the windows of the rolling pass and what each heard.

### D66. Cancelled session takes no more audio

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.feed(_:))

A cancel waiting for the fed work neither cancels nor waits for work chained after it, which would reach the models after their reset, under the next take.

### D67. Append samples through the session in place

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.feed(_:))

Through the session itself: appending to a copy of it copies the whole take's samples for every buffer, 4 ms each ten minutes into a locked take.

### D68. released() stays async for overload resolution

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.released())

Async as the protocol asks, or a caller holding the actor itself gets the protocol's empty default: Swift prefers an async overload in an async context.

### D69. Quiet tail judged against the take itself

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.isQuiet(_:after:))

Whether `tail`, the audio a take heard after its head start began, holds no voice, so the head start heard every word of `body`. Its loudest tenth of a second is under the speech floor, or close to the room noise under the take and well under its voice: the Mac's microphone in a quiet room sits near the speech floor, where the floor alone called 66 of 120 quiet tails quiet and the take's own levels 90.

### D70. Skip exact-zero frames when measuring noise

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.isQuiet(_:after:))

The take's 20 ms frames, without the exact zeros a microphone waking up delivers.

### D71. Faint takes keep words only if shown live

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.Voice.faint)

As quiet as a tap, or a whisper: its words stand only when streaming showed some live. A whispered sentence at -47 dBFS showed 7 words live; the taps around it showed none.

### D72. Unsure voice keeps words conditionally

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (unsure)

Quiet enough to be a tap in a noisy room: its words stand when streaming showed some live or heard some at its finish.

### D73. A late finish leaves the next take alone

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.owns(_:))

Whether `take` is still the session in use and not cancelled. A finish that outlives its take, cancelled while it waited, must leave the models and the next take's session alone.

### D74. Finish checks take still owned

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (stillOwn)

Throws when `take` was cancelled under its finish.

### D75. Read live words after fed work finishes

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.finish())

Read now: the words shown live land as the fed work finishes, after `current`.

### D76. Head start skips the streaming finish

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer)

The head start heard every word: nothing waits for the streaming finish.

### D77. Unsure take nobody heard live is a tap

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer)

An unsure take nobody heard live is a tap, unless streaming heard words too.

### D78. Abandoned finish does not touch the session

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.finish())

Cancelled while it waited: the cancel puts the session and the models away, and the session here may be the next take's.

### D79. Reset models before the session ends

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.end(_:of:))

Ends `take` with `text`, resetting the models before the session ends, so the next take never shares them with it. A take cancelled meanwhile is left to its cancel.

### D80. Cancel waits on an in-flight put-away

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.cancel)

Already being put away, by its end or a first cancel: only wait for that.

### D81. Finish in flight ends its own interval

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.cancel())

A finish in flight ends the take's interval itself.

### D82. Put a take away exactly once

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.putAway(_:))

Waits for `take`'s fed work and resets the models once, however many ends and cancels ask: a later one only waits for the first. The session ends only after the reset, so a next take never starts on models a reset of this take is still to clear.

### D83. Warm-up adopts the engine itself

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.warmUp())

The engine is taken here, not left to beginLoad's own task: that task resumes after this one, so a take started right after warming up found no engine and was refused as still preparing, one cold start in fifteen (2026-10-29).

### D84. Whole-take models load after streaming ones

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.beginWholeLoad())

Loads the whole-take pass's models once, after the streaming ones: both settle the same folder, and a take waits only for the streaming load. A load that failed is tried again the next time the pass is wanted.

### D85. Whole-take pass beside streaming finish

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (wholeTakePass)

The whole-take pass over `samples`, started now so it runs beside the streaming finish; nil when it is off or not loaded. Its value is nil when it failed or heard nothing.

### D86. Rolling take hears only after its cut

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer)

A rolling take hears only the stretch after its last cut, joined to the words committed before it; one whose pass failed is heard whole.

### D87. Whole take heard in Awaaz windows

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.wholeTakePass(over:))

Heard in windows Awaaz lays out, never FluidAudio's grid (`RollingPass.windowSamples`).

### D88. Budget wait not built on a task group

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.value(of:within:))

`task`'s value, or nil when it takes longer than `budget`; the task runs on either way. Not a task group: one waits for every child, and a child awaiting `task` ignores the cancel, so the budget held nothing back. What is left of `wholeTakeWait` (ADR 0013 D453) since capture ended at `called`, or no limit once the eval has lifted it, so the head start's wait and the wait past the streaming finish share one budget.

### D89. Load models at user-initiated priority

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.beginLoad(_:))

Begins loading `latency`'s models, at user-initiated priority: the Neural Engine compiler runs at its client's priority, and a first compile at utility took 5m39s where the same one took 20 to 30 s at user-initiated (2026-10-20). `engine` is set once they are loaded, unless they were released meanwhile.

### D90. Adopt only the wanted load

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (adopt)

Takes `loaded` as the engine when `task` is still the load the recognizer wants.

### D91. Publish notes word lag by start

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (publish)

Sends the committed transcript and its greyed `tail` to the take when they changed, noting how long after it was spoken each new word (by its start in the audio, in seconds) was first shown.

### D92. Log live versus final drift, counts only

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.logDrift)

Logs how far `final` strays from the words shown live, by `source`, so a word the pill showed and the paste lost can be found afterwards. Counts only, never the words.

### D93. Greyed tail is Dev lab

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (showsTail)

Whether the not yet committed words show greyed after the committed ones: Dev's lab.

### D94. Recycle falls back to fresh load

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (recycle)

Clears what the take left in the loaded models for the next take, or loads them fresh when that fails.

### D95. Model cleanup runs detached

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.release())

Drops the models: after a failed take, or to load another latency's. The cleanup runs on its own: a take that switches latency while the launch warm-up is still compiling another must not wait for that compile to end.

### D96. Buffer owned by caller

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (buffer)

A fresh buffer in the capture format holding `samples`, owned by its caller alone.

### D97. Whole models from settled copy

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (loadWhole)

Loads the whole-take pass's models from the settled copy of `bundled`, off the actor.

### D98. Warm whole-take encoder with one second of silence

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.loadWhole(from:))

The first run specializes the encoder for the Neural Engine and would hold the streaming engine up while it does: on a replay the first take waited 9.6 s (2026-10-08). A second of silence pays that here, at launch or in the prewarm.

### D99. Models from settled copy

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (load)

Loads the models from the settled copy of `bundled`, off the actor.

### D100. Committed text kept outside the results sequence

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer.Committed)

The committed text so far, written by the drain and read by `finish`, so `finish` never depends on a results sequence ending to return what it has.

### D101. Latch for racing tasks

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (Latch)

A one-shot gate for the first of two racing tasks.

### D102. Count inputs fed to the analyzer

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer.Session.fed)

How many inputs reached the analyzer. With none, its results never end, not even after a cancel.

### D103. Three second grace for results to end

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer.drainGrace)

How long `finish` waits for the results to end once the analyzer has finished them; they end within a fraction of a second when they end at all.

### D104. Buffers without sample time are placed after the last

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer.feed(_:))

The analyzer traps on a time without a sample position; such a buffer is placed right after the last one instead.

### D105. Wait for whichever ends first

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer.ended(_:within:))

Whether `drain` completes within `grace`. Waits for the first of the two, never for a drain that does not end.

### D106. Dictation model fetched by the OS once

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer)

The dictation model is a system asset like the transcriber's: fetched by the OS on request, once.

### D107. Unknown asset status treated as not installed

Where: `Sources/AwaazSpeech/SpeechAssetStatus.swift` (SpeechAssetStatus.init)

A status this build does not know is treated as something an install can fix.

### D108. Reserve the speech locale even when installed

Where: `Sources/AwaazSpeech/SpeechAssets.swift` (SpeechAssets.ensureReserved(_:))

Reserves `resolved` for this app when the app has not yet: `status` counts a model macOS already has as installed, but a session on a locale the app never reserved fails with "Cannot use modules with unallocated locales". Awaaz Dev hit it on 2026-10-02: its first launch found the model on the Mac, so the guided take never ran `install`. No download; a no-op once reserved.

### D109. One transcriber configuration for every session

Where: `Sources/AwaazSpeech/SpeechAssets.swift` (SpeechAssets.transcriber(for:fastResults:))

The transcriber configuration every session uses, so asset status matches what `start` needs. `fastResults` false drops the option that trades accuracy for latency, for comparing the two on the same audio.

### D110. Abandoned finish tests use real recognizer

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests)

The real recognizer and engine together, on an encoder and a whole-take pass the test holds: a take the app gives up on while work of it is still running, then the next take on the same models, which must hear only its own audio.

### D111. Whole-take pass needs its folder

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (recognizer)

A recognizer on `encoder` and `whole`, warmed up, with the folder the whole-take pass needs to be wanted; `loads` counts the streaming loads.

### D112. Cancelled finish must not end next session

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.aCancelledFinishLeavesTheNextTakeAlone)

The finish of a cancelled take, still in the encoder when the next take starts, ends without touching that take: the next take keeps its session and finishes on its own voiced audio through the whole finish, with none of the cancelled take's words in its text or its live words, and the models are not dropped and loaded again. Before, the stale finish ended the next take's session, so its finish failed and the press after an Escape during Finalizing showed Recognition failed.

### D113. Audio fed during a cancel is dropped

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.audioFedDuringACancelIsDropped)

Audio that arrives while a cancel waits for the take's fed work is dropped, and starts no rolling pass: before, it chained work the cancel neither cancelled nor waited for, which could put the cancelled take's audio into the models after their reset, under the next take, and ran a rolling pass over the cancelled take.

### D114. Updates end before cancel waits

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.audioFedDuringACancelIsDropped)

The take's updates end as the cancel begins, before it waits for the fed work.

### D115. Second cancel waits, never resets again

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.aSecondCancelWaitsForTheFirstAndResetsNothing)

A second cancel of a take whose models are still being put away waits for that, as the first does, and never resets them again: the next take starts the moment either returns, on models reset once, and hears only its own audio.

### D116. Cancel during finish reset adds none

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.aSecondCancelWaitsForTheFirstAndResetsNothing)

A cancel while a finished take's models are being reset waits for that reset and adds none: before, it reset them again, and the next take, started once the finish let the session go, could lose its audio to that second reset.

### D117. Late rolling pass of cancelled take dropped

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.aCancelledTakesRollingPassLeavesTheNextTakeAlone)

A rolling pass of a cancelled take that lands after the next take started is dropped: before, it set the next take's commit to its own words, and the next take's whole-take pass pasted them as its own.

### D118. Absorb is queued before the readiness call

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.aCancelledTakesRollingPassLeavesTheNextTakeAlone)

The held pass has returned, and its absorb, queued on the recognizer before this call, has run by the time the call comes back: the finish below reads the commit after.

### D119. Reset under a finish leaves next take

Where: `Sources/AwaazParakeet/FluidAudio/LiveUnifiedEngine.swift` (LiveUnifiedEngine.Stream.generation, LiveUnifiedEngine.begin(_:)), `Tests/AwaazParakeetTests/LiveUnifiedEngineTests.swift` (LiveUnifiedEngineTests.aResetUnderAFinishLeavesTheNextTakeAlone)

A finish cancelled while its last window was in the encoder, the engine reset under it for the next take, leaves that take's audio and windows alone: it neither runs the next take's audio as its own final flush nor finishes with the next take's transcript. Each stream gets a new generation when it begins and at each reset, so a window in flight across a reset is dropped, and a reset of one stream drops no other stream's window.

### D120. First window needs 2.08 s of audio

Where: `Tests/AwaazParakeetTests/LiveUnifiedEngineTests.swift` (LiveUnifiedEngineTests)

The next take: more than a first window's chunk and right context (2.08 s).

### D121. Failed model load retried after waits

Where: `Tests/AwaazParakeetTests/LoadRetryTests.swift` (LoadRetryTests.aFailedLoadIsTriedAgainAfterEachWait)

A load that fails while the Mac is busy is tried again after each wait, and the attempt that works is the result.

### D122. Rolling pass seam inside a pause

Where: `Tests/AwaazParakeetTests/RollingPassTests.swift` (RollingPassTests)

"the" was committed at 3.28; the next window emits it at 3.36, inside the pause.

### D123. Seam falls back to time

Where: `Tests/AwaazParakeetTests/RollingPassTests.swift` (RollingPassTests)

Heard differently, the seam falls back to time: a frame past the committed word.

### D124. Rolling window is 187 frames of 1280

Where: `Tests/AwaazParakeetTests/RollingPassTests.swift` (RollingPass.windowSamples)

187 frames of 1280 samples: 640 samples more and the whole-take pass lays out a 2 s fragment as a second window, which `WholeUnifiedEngine` refuses.

### D125. Test words are letters only

Where: `Tests/AwaazParakeetTests/RollingPassTests.swift` (name)

A word of letters only, as the seam finds words by their letters: 0 is "ba", 27 "bbb".

### D126. Fake model hears only whole words

Where: `Tests/AwaazParakeetTests/RollingPassTests.swift` (take)

A take of `count` words, one every `every` seconds, each 0.3 s long, and a model that hears a word only when the window holds all of it.

### D127. Unloaded engines fail at finish

Where: `Tests/AwaazParakeetTests/UnifiedRecognizerLoadTests.swift` (unloaded)

Engines that were never given models: a take on one fails at its finish.

### D128. Loud tone so the take holds a voice

Where: `Tests/AwaazParakeetTests/UnifiedRecognizerLoadTests.swift` (voice)

Half a second of a loud 200 Hz tone, so the take holds a voice.

### D129. Failed take reloads models at once

Where: `Tests/AwaazParakeetTests/UnifiedRecognizerLoadTests.swift` (UnifiedRecognizerLoadTests.aFailedTakeLoadsTheModelsAgain)

A failed take drops its models and loads them again at once, so the next press is not refused as preparing behind a load nothing started.

### D130. Failed whole-take load retried when wanted

Where: `Tests/AwaazParakeetTests/UnifiedRecognizerLoadTests.swift` (UnifiedRecognizerLoadTests.aFailedWholeTakeLoadIsTriedAgain)

A whole-take load that failed is tried again the next time the pass is wanted, instead of leaving it off until the app restarts.

### D131. Speech finish raced against long deadline

Where: `Tests/AwaazTests/AppleSpeechRecognizerTests.swift` (AppleSpeechRecognizerTests)

Live checks against the installed speech model, skipped where it is not installed. A short tap of the hotkey once hung the app for good: the analyzer's results never end when it was fed nothing, so `finish` is raced against a deadline here instead of awaited. The deadline tells a hang from a slow finish, so it is long: a passing finish returns long before it, and a loaded Mac or a sanitizer run can take many seconds over the model's real work.

### D132. Bundled model needs no download

Where: `Tests/AwaazTests/EnglishDownloadTests.swift` (EnglishDownloadTests.aBundledModelNeedsNoDownload)

The bundle's model wins: nothing to download or show, whatever the build says.

### D133. AWAAZ_NO_MODELS uses Apple recognizer

Where: `Tests/AwaazTests/EnglishDownloadTests.swift` (EnglishDownloadTests)

AWAAZ_NO_MODELS=1: Apple's recognizer hears every take, and nothing is fetched.

### D134. Refused English take not sent to Apple

Where: `Tests/AwaazTests/LiveEngineTests.swift` (LiveEngineTests.aRefusedEnglishTakeIsNotHandedToApple)

A take refused while Unified's models load is refused, not handed to Apple: Apple hears English differently, and the app says the model is preparing instead.

### D135. Router supplies the live engine

Where: `Tests/AwaazTests/RoutedRecognizerTests.swift` (RoutedRecognizerTests)

The router the app takes its live engine from, over the real Unified recognizer and engine.

### D136. Cancel during finish reaches Unified

Where: `Tests/AwaazTests/RoutedRecognizerTests.swift` (RoutedRecognizerTests.aCancelDuringTheFinishReachesUnified)

A take cancelled while its finish is in Unified's encoder is cancelled there, though the router already handed the finish on: the next English take then starts on Unified and hears only its own words. Before, the cancel reached no engine, and Unified refused the next take as already running.

### D137. Live text kept over whole-take pass

Where: `Tests/AwaazTests/TakeCoordinatorTests.swift` (TakeCoordinatorTests.theLiveTextIsKeptWhenTheWholeTakePassHeardOtherwise)

A take, 2026-10-26: streaming showed "Avvon", the dictionary made it ayvon in the preview, and the whole-take pass pasted "evan".

### D138. Unified refuses takes while models load

Where: `Tests/AwaazTests/TakeFakes.swift` (refused)

Starts refused so far, as Unified refuses a take while its models load.

### D139. Hanging finish mirrors stuck finalizing

Where: `Tests/AwaazTests/TakeFakes.swift` (finishHangs)

Whether `finish` hangs, as the real analyzer's finalizing can on a long or empty take: it returns only when the test ends it (`endSlowFinishes`), a held cancel begins, or its task is cancelled. It is a suspension, not a delay on real time, so a sanitizer run that is 15 times slower cannot outrun it.

### D140. Fallback words after empty Parakeet take

Where: `Tests/AwaazTests/TakeFakes.swift` (fallback)

Whether every finish says its words came from a fallback engine, as Unified's do when Parakeet v3 heard a take it heard nothing in.

### D141. Refusals before first take

Where: `Tests/AwaazTests/TakeFakes.swift` (refusals)

How many starts are refused with `modelsPreparing` before the first take, as Unified refuses takes while its models load.

### D142. Only a take the recognizer started is fed to it

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump.run), `Tests/AwaazTests/AudioPumpTests.swift` (AudioPumpTests.aTakeTheRecognizerRefusedNeverReachesIt, AudioPumpTests.aCancelledTakeStopsFeedingTheRecognizer)

The microphone opens before the recognizer says whether it starts the take, so a take it refuses (its models are loading, D18, or it is stuck, ADR 0001 D76) and one cancelled part way still have buffers waiting in the stream. The pump passed those on too, and they were dropped only because no session was open. Such a take's turn ends without waiting for its pump, so on a loaded Mac the next take's session could already be open and would hear them. The pump now asks `ready` whether the recognizer started, and gives it nothing when it did not or once the take is cancelled; the samples and the recording are kept as before. `FakeRecognizer` calls any buffer fed outside a session a violation, a refused take's included, which it used to excuse. The flake gate found it in a take refused by a stuck recognizer that came back before the pump ran (2026-12-23).

### D143. Slow finish never ends next session

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer.finish)

The session this finish belongs to: a take dropped during a slow finish is cancelled, and the finish must not end the session the next take opened meanwhile.

### D144. Encoder comes from shared file

Where: `script/fetch-models.sh` (script/fetch-models.sh unified case)

The decoder, joint and vocabulary. The encoder comes from the shared file, script/unified-shared.sh, which holds the whole-take and live functions over one set of weights.

### D145. Single shared encoder for both passes

Where: `script/model-layout.sh` (stage_unified)

The decoder, joint and vocabulary. The encoder is the shared file alone: it holds the whole-take pass and the live words at UnifiedLatency.standard (1.12 s) as two functions over one set of weights, 601 MB (601,077,977 bytes, script/unified-shared.manifest) where the two published encoders were 1.13 GB, and on 3,947 real takes it heard exactly what they did (2026-10-29).

### D146. Shared encoder uses offline encoder name

Where: `script/model-layout.sh` (stage_unified)

The shared encoder under the offline encoder's name, so the whole-take pass loads its default function unchanged; the live engine asks for streaming_70_7_7 by name.

### D147. Prewarm models before first open

Where: `script/release.sh` (script/release.sh prewarm)

Compile the English models before the app opens, so the first takes after a release never meet a Neural Engine compile; the app refuses English takes until the models are ready.

### D148. Prewarm models before Dev opens

Where: `script/run.sh` (script/run.sh prewarm)

Compile the English models before the app opens, so the first takes after a rebuild never meet a Neural Engine compile; the app refuses English takes until the models are ready.

### D149. Shared Unified encoder built locally

Where: `script/unified-shared.sh` (script/unified-shared.sh)

Puts the shared Unified encoder into the model folder so build.sh can bundle it: one int8 CoreML file with two functions, `offline` (the whole-take pass) and `streaming_<latency>` (the live words at UnifiedLatency.standard, 70_7_7 since 2026-10-22; AWAAZ_UNIFIED_LIVE builds another, which fails the manifest check below until its manifest is committed). The two published encoders hold the same weights, so the shared file is 601 MB (601,077,977 bytes in script/unified-shared.manifest) where they are 1.13 GB. Rebuilt on 2026-10-29 (e206176), on 3,947 real takes it heard exactly what they did. It is built here, not downloaded: Hugging Face publishes the encoders only compiled, and a compiled model cannot be merged. script/unified-shared.manifest pins every file's size and SHA-256, and no copy settles in the model folder without matching it. script/unified-shared.sh          checks the model folder's copy, or installs the built one script/unified-shared.sh build    rebuilds it from NVIDIA's checkpoint, then installs it A build needs a workspace (AWAAZ_CONVERT_DIR, default ~/Library/Caches/awaaz/eval/convert) holding .venv (Python 3.11 with coremltools 9.0, nemo_toolkit 3.1.0, torch 2.7.0), third_party/nemo-ckpt/parakeet-unified-en-0.6b.nemo (from nvidia/parakeet-unified-en-0.6b), third_party/mobius-unified/components.py (FluidInference/mobius, commit 55772002, models/stt/parakeet-unified-en-0.6b/coreml) and a 15 s 16 kHz wav to trace with (AWAAZ_TRACE_AUDIO, default audio/yc_15s.wav). It writes about 5 GB into the workspace's build folder. A rebuild whose hashes differ from the manifest stops and prints the new manifest: commit it only after the evaluation shows the new file hears as well.

### D150. Model folder named by digest

Where: `Sources/AwaazParakeet/Download/ModelArchive.swift` (ModelArchive.folderName)

a newer pin never takes an older model for its own, and the name never meets the build's own model folder (Application Support/awaaz/models is Awaaz's data folder on a case-insensitive disk).

### D151. Resumable model download in Application Support

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader)

for a build that does not carry the model (script/build.sh with AWAAZ_BUNDLE_MODELS=0). The bytes go to a part file in the models folder as they arrive, so a dropped connection, a quit or a crash resumes from where it stopped with a Range request rather than from zero. The models folder is in Application Support, never Caches, which macOS purges when the disk runs low. A dropped connection is tried again on its own for as long as the tries get further, and a few times when they do not (D196); no connection at all when it starts, a server error or a second damaged archive ends in `failed`, and `start()` tries again.

### D152. Tokens before first word have no match key

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.words(of:))

The window's words: each starts at a word-start token and carries the tokens up to the next, punctuation included. Tokens before the first word start form a group with no match key, so they cannot be matched or used to choose a seam. An initial window can include the group in its text, and a meeting piece keeps it when its text is nonempty (D182).

### D153. Long slices heard in committing windows

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.hear)

by `hear` (tokens in seconds into the take). Every window but the last commits its words up to a gap, as a rolling pass does, and the next starts `context` before the last committed word, so every word is heard with context and in one window, and none is a fragment.

### D154. Forced cut when no gap exists

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.forcedCut)

The commit of every word after the committed ones that ended `forcedCutMargin` before `end`, for a window with no gap between them to cut at; `commit` itself when none did.

### D155. Clear gap for latest cuts

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.clearGap)

A gap between words a cut takes over a wider one earlier, with `latest`.

### D156. Later window punctuation wins at seam

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.join), `Sources/AwaazParakeet/TrackTake.swift` (TrackTake.segment(_:of:from:to:))

The window that heard `words` heard the committed words before them with what followed, so its punctuation after them wins when it has any; a sentence's first word is capitalised. A meeting track keeps each commit as its own line, so the line before cannot take the later punctuation; its next line only starts with a capital when the line before ended a sentence.

### D157. Seam found by text, then by time

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.keep)

found by the last committed words' text near where they were committed, as the seam between two windows is found, or failing that by time, from `jitter` after the last committed word's emission.

### D158. Late words heard with too little after

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.forcedCutMargin)

they were heard with too little after them.

### D159. Cut after 12 s keeps context in window

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.cutAfter)

so the next window still holds every uncommitted word with context.

### D160. Commit search reach by word count

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.reachOneWord)

How far from where it was committed the last committed word is looked for in the next window, by its text, with one word and with more.

### D161. Jitter fallback when text match fails

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.jitter)

when the committed words are not found in the next window by their text, its words are kept from this long after the last committed word's start.

### D162. Window never longer than one encoder run

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.windowSamples)

FluidAudio hears anything longer on a fixed grid whose last window can be a 2 s fragment with no context, and merges it in where it emitted more tokens. A rolling window of 15.0 s, 640 samples over, did exactly that: "what the response should have been", heard right by the full window, was pasted as "what the this one should have been", the fragment's words (2026-10-22). So no slice handed to the pass is ever longer than this, and the copy of that pass, `WholeUnifiedEngine`, refuses one that is.

### D163. Rolling pass commits by text, cut every 12 s

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass)

every `cutAfter` seconds the last 15 s are heard and the words up to a gap between words committed, so the release hears one encoder window whatever the take's length. Pure, so they are tested without the models. The offline encoder hears a fixed 15 s window for the same cost whatever it holds, so each pass hears the last 15 s and keeps only the words after the last commit, with everything before them as context. The next window finds the committed words again by their text, as the seam between two windows is found, since a word's emission moves a frame or two between windows: cut by time alone, "the" at a pause was kept by both (2026-10-08). A take under `cutAfter` seconds is heard exactly as the whole-take pass hears it. Hearing the take at every pause instead (one seam per phrase) was measured first, on 120 of Real takes against Whisper large v3: 4.4 percent of words wrong to the whole-take pass's 3.9, and no faster, since one window at the release costs the same whatever was heard before; cutting every 12 s got 3.9 percent, the same words on every take under 12 s, and on takes over 20 s a wait after the release of at most 202 ms to the whole-take pass's 349.

### D164. Default latency 1.12 s over 0.64 s

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedLatency.standard)

0.64 s was, on its accuracy over 118 takes (3.5 percent wrong to 3.7 at 1.12 s, 2026-10-03), but its 80 ms of look-ahead hears nothing of many a phrase that follows a pause of a few seconds: the live words stopped mid-speech 512 times in a day, and a 119 s take lost two whole phrases. The same encoder steps with 1.12 s, which looks 0.56 s ahead, kept both, and so did 2.08 s (2026-10-22). The half second more was worth live words that do not drop.

### D165. Latency accuracy on 537 takes

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedLatency)

each is its own streaming encoder, chunk and look-ahead in 80 ms frames. Accuracy on 537 real takes (words missed, all takes and takes of 3 s or less): 4.0 and 12.6 percent at 2.08 s, 4.2 and 12.6 at 1.12 s, 5.5 and 15.4 at 0.64 s, 6.2 and 14.9 at 0.32 s.

### D166. Latency swap loads models between takes

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.setLatency)

Between takes the loaded models are swapped for the new latency's right away.

### D167. Prewarm compiles models at launch

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.warmUp)

so the compile a new model needs happens at launch (or in `--prewarm`, before the app opens), not on a take, and waits for both. A take that starts meanwhile is refused until the streaming models are loaded. Only the models a take uses: Dev's other latencies load when the menu picks one.

### D168. Cancelled finish returns and finds take gone

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.cancel)

the finish is left to return on its own and finds the take gone (`owns`).

### D169. Unified streaming plus whole-take pass

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer)

hearing the take as capture delivers it, so the preview and the pasted text come from one model. On 537 real takes it missed 4.2 percent of words to the shipped pipeline's 5.5, and 12.6 percent on takes of 3 s or less to 27.3. Words are committed `latency` behind the voice, 1.12 s by default; the menu switches it for the next take. At release it pads a little silence (`trailingSilence(for:)`) and finishes the last window, about 60 ms at real time pace whatever the take's length. English only. A take with no voice in it ends with nothing: both passes hear a word or two in a silent take, "Yeah." or "Uh", and that was pasted. How loud a take got (`voice(in:)`) and whether streaming showed words live decide: a whisper is as quiet as a tap, but shows its words. At release the whole take is heard once more, by the same model's full-attention encoder, and that is the take's text: streaming hears each word with the 80 ms after it at the standard latency, the whole-take pass with all the take around it. On 120 real takes (2026-10-07, against Whisper large v3) it got 4.0 percent of words wrong to streaming's 5.0, and wrote "and productionalizing" where streaming wrote "unproductionalizing". It runs beside the streaming finish, and the streaming text stands when the pass is not loaded yet, fails, hears nothing or is not done `wholeTakeBudget` after capture ends. The pass starts at the release, on what was heard by then, while capture still hears the take's tail. When that tail turns out quiet, as it is when the voice stopped before the key did, the early pass heard every word and is the take's text the moment capture ends, with no streaming finish to wait for. Quiet is judged against the take itself (`isQuiet`): on the same 120 takes, cut 190 ms short, that held for 90 of them and got the same 4.0 percent of words wrong. A tail with a voice in it is heard again whole. The "Hear long takes as you go" setting hears a long take whole as it goes instead (`RollingPass`): every 12 s the last 15 s are heard and the words up to a gap committed, so the release hears one window whatever the take's length. On the same 120 takes, released at the last buffer as a settled voice is, it got the same 3.9 percent wrong, the same words on every take under 12 s, and on takes over 20 s waited at most 202 ms after the release to the whole-take pass's 349 (2026-10-08). On by default since 2026-10-27, after weeks of it in Awaaz Dev. The models stay loaded between takes, reset after each, and load again only when the latency changes or a take failed. Loading them for every take, as v3's final pass did, cost 0.2 s when the system kept their compiled form, but macOS purges that cache when the disk runs low, and then the press that loads them waits 8 to 20 s for the Neural Engine to compile the encoder again (2026-10-04, with 16 GB free). Loaded, they cost the app little memory: the weights are mapped from disk. A take starts only on loaded models. One that arrives while they load is refused with `RecognitionError.modelsPreparing`, and the app says so, rather than waiting: ten takes once waited up to six minutes on a first compile of new models (2026-10-20, the pill stuck on Writing, every word lost). `readinessUpdates()` tells the app when the models are ready, and script/run.sh and script/release.sh prewarm them (`--prewarm`) before the app opens, so the wait is seen only after a macOS update or a purge of the compile cache.

### D170. File pass vocabulary goes as contextual strings

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer.transcribe(file:locale:engine:))

`vocabulary` goes to the analyzer as contextual strings, as a live take's dictionary does.

### D171. File pass mirrors live or Dictation engine

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (FilePassEngine)

the SpeechTranscriber every live session uses, with or without its fast results option, or the older DictationTranscriber, with or without its hint for a heavy accent.

### D172. Each buffer converted from its own format

Where: `Sources/AwaazSpeech/AppleSpeechRecognizer.swift` (AppleSpeechRecognizer)

The analyzer format is chosen at `start` from `preferredFormat` when one was given; each fed buffer is then converted from its own format, so a capture format that differs from the preference still works.

### D173. Refuse takes while models prepare

Where: `Sources/AwaazSpeech/RecognitionError.swift` (RecognitionError.modelsPreparing)

a take started now would wait for them, so it is refused instead and the next press tries again.

### D174. Installed includes models macOS already has

Where: `Sources/AwaazSpeech/SpeechAssets.swift` (SpeechAssets.status(locale:))

`AssetInventory` reports `.installed` only for locales this app has reserved, so a model macOS already has (one in `installedLocales`) counts as installed here too; `install` reserves it.

### D175. Release comes while the tail is captured

Where: `Sources/AwaazSpeech/SpeechRecognizing.swift` (SpeechRecognizing.released())

while capture still hears the take's tail, so a recognizer may begin its last work on what it has; `finish` still follows.

### D176. Only Unified early words carry confidence

Where: `Sources/AwaazSpeech/TranscriptUpdate.swift` (TranscriptUpdate.volatileConfidence)

when the engine reports one (Unified's early words); empty otherwise.

### D177. A long stretch is heard in several windows

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.windowStart)

Where a window ending at `end` starts: `window` back, or further when the uncommitted stretch and its context need more (`hear` then hears it in more than one window).

### D178. Live finish wakes only on a change

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.liveFinish)

The wait decides again only when something changes: a live update, the finish, a budget's sleep on the take's clock, or the take's end. Its first wake is queued before it starts, since the finish can end, or the words arrive, before the wait is set up; it once polled every 20 ms of real time while its budgets read the injected clock (#37).

### D179. A buffer's work stops once its take is cancelled

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.feed, UnifiedRecognizer.nextFed(of:), UnifiedRecognizer.hearLive(_:of:on:)), `Tests/AwaazParakeetTests/UnifiedRecognizerWordsTests.swift` (UnifiedRecognizerWordsTests.audioFedAtOnceIsHeardAsAudioFedOneBufferAtATime(sizes:))

`feed` queues each buffer and returns before it is heard, so a file fed at once (`FileFeed`) queues the whole file. Each buffer first had a task of its own, chained behind the last one's: a cancel cancelled only the newest link, a task's cancel does not reach the tasks it awaits, and the put-away waits for the chain, so the whole queue ran before the line moved on: on a 265 s file a Control-C at 2 s ended the request 12.3 s later (2026-11-29). Each link checks that its take still owns the session before its work, so a cancel waits only for the window in flight: the same Control-C now ends the request in 13 to 62 ms and the app is idle again 27 to 82 ms after it. The link captures only the take's id: an earlier try that captured the session held a copy of its samples in every queued link, so each append copied them all, and the 265 s file grew the app to 27 GB.

The links still had to wake one after another to find that out, and a two-hour file (ADR 0001 D69) queues 360,000: with stand-in models at a Mac's pace, a cancel after the last buffer left the next take unable to start for 2.1 s (median of 7, worst 2.8 s, 2026-12-28), where the window in flight takes at most 0.2 s. So one task hears every buffer in turn (D42): `nextFed` checks the take before each one, and a cancelled take's task ends there, however much is queued. The same cancel now frees the recognizer in 0.09 s (worst 0.22 s). What waits is only where each buffer ends in the session's samples, and `nextFed` copies out one buffer when its turn comes. It must copy: a slice kept across an `await` shares the session's samples, and the next append would copy them all again.

### D180. A cancel stops the whole-take pass at its next window

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.cancel, UnifiedRecognizer.finish), `Tests/AwaazTests/FileFeedTests.swift` (FileFeedTests.aCancelDuringFinishStopsTheWholeTakePassTheFinishStarted, FileFeedTests.aFinishThatFailsStopsTheWholeTakePassItsTakeStarted)

A cancelled take's head-start pass would hear the rest of its audio in the background, 4.4 s for a 265 s file, competing with the next take for the whole-take engine. The cancel cancels the head-start pass and the pass the finish starts itself when there was no head start (kept in the session as `finishPass`, since a local in the finish was out of the cancel's reach), and each pass checks before each 15 s window; a window already in the model cannot be stopped, about 210 ms on this Mac (4.4 s for the 21 windows of the 265 s file), and the pass logged its stop 6 to 34 ms after the cancel ended in the runs of 2026-11-29. The cancel does not wait for it, so the person's next take waits for that window only when its own pass reaches the engine. A take that ends normally never meets the cancel: its finish puts the session away before any later cancel could reach it. So the finish itself cancels both passes as it returns or throws: a pass whose text it used has already ended, and one it gave up on (past the time budget, or a finish that failed) would otherwise hear the rest of the take in the background.

### D181. A meeting piece is heard on the loaded whole-take engine, never waiting

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.hear(piece:)), `Sources/AwaazSpeech/RecognitionError.swift` (RecognitionError.pieceTooLong)

A meeting hears each track in windows of up to 15 s around its phrases (D185), each heard as one piece, and dictation always goes first. The streaming session is the take's: a piece heard there would make the next press fail with `alreadyRunning`. So a piece is heard whole on the whole-take engine the take's pass already loaded, and it holds no session. It refuses at once while a take holds the session (`alreadyRunning`), and before the whole-take models are loaded (`modelsPreparing`); otherwise it waits only for its turn on the engine (D191), and refuses then if a take started meanwhile. It never starts a load, so a meeting cannot load models no take asked for, and its caller tries the piece again later. `piecesReady()` lets the caller wait for a load already running, and answers false at once when the engine is not loaded and no load runs, so a meeting's end can wait for an engine still loading without ever waiting on one that will not come (ADR 0017 D13). Because a piece holds no session, a take may start while a piece is in the engine; the take's windows wait for that piece's window (D191), and keeping a new piece from starting while a take or a remote request runs is the caller's job (ADR 0001 D71). Cancellation is checked before other refusals and again when the engine succeeds or throws; a run already in the model cannot be stopped (about 210 ms for a 15 s window, D180), so a cancelled piece throws `CancellationError` as that run returns, and its words are dropped. A piece is heard in one run, so it is at most `RollingPass.windowSamples` long (D162); a longer one is refused with `pieceTooLong` rather than heard on FluidAudio's grid. It is heard with the take pass's 0.3 s of padding after it (D38), less when that would pass one run.

### D182. A piece's words keep emission times inside the piece

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.piece(of:lasting:))

A piece's words are joined from the engine's tokens by the rule the whole-take pass uses (`RollingPass.words(of:)`, D152): a token that starts with a space and is not punctuation begins a word, and punctuation stays on the word before it, then surrounding spaces are trimmed and empty words are dropped. Joining the remaining words with single spaces gives the piece's normalized text. A word's confidence is its least sure token's, punctuation left out (D193), as the live words' is (D176). Its times are the engine's emission times, which can sit a little after the word was spoken, not an alignment. The engine also hears the padding, so a word emitted there, or one whose last part runs into it, is given the piece's end: a meeting places each word by its window's start (D188), and a time past the window's end would put a word where the window heard nothing.

### D183. Piece hearing is a protocol of its own

Where: `Sources/AwaazSpeech/PieceHearing.swift` (PieceHearing)

Only the English engine hears pieces with word times, and Apple's speech has no such call, so hearing a piece is its own protocol rather than a requirement of `SpeechRecognizing`. `UnifiedRecognizer` and the app's router adopt it, and the test recognizer does, so the meeting tests run the real take coordinator with a stand-in engine.

### D184. The router hears pieces on the English engine only

Where: `Sources/Awaaz/Take/LiveEngine.swift` (RoutedRecognizer.hear(piece:))

A meeting's pieces go to the English engine whatever language dictation uses, since only it gives word times. When it is not loaded the router throws `modelsPreparing`, and the meeting keeps its pieces queued until it is (ADR 0017 D16). Its `piecesReady()` asks the English engine, and is false while there is none.

### D185. A meeting track is heard as one long take that never releases

Where: `Sources/AwaazParakeet/TrackTake.swift` (TrackTake), `Tests/AwaazParakeetTests/TrackTakeTests.swift` (TrackTakeTests)

A meeting heard each piece of a track alone, cut at a pause or at 10 s, so every piece started with no context and many ended mid-sentence: on a 57-minute standup the joins showed about 4 times a minute as a capital mid-sentence, a stray period, a piece with no punctuation, or a word said twice at the seam. The rolling pass already hears a long dictation well (D163), so a track is heard the same way, with the speaker's pause standing in for the key's release. Every position is a sample count, so a word that ends exactly at a margin or a cut exactly at a window's end lands on one side only. Each window starts `RollingPass.context` (2 s) before where its phrase's words not yet final start, the later of the committed position (D188) and the phrase's start, and never before the first sample of the phrase's audio after a gap or a skip, so a word the last window left uncommitted is heard whole in the next, with the 2 s before it as context, and the end of the phrase before is heard as context too. The context and the padding (D186) cost recognizer time a short phrase pays most: a 1 s "Yeah." is heard as about 3.3 s of audio. When a phrase ends (ADR 0003 D209), what of it is not final yet is heard in one window once the audio reaches its end, or the track breaks or ends before it (`finish()`), so an end given ahead of the audio never commits audio no window heard, and every word kept turns final. Once the track broke or ended, a window that reaches the end of the audio there is is the phrase's last, so a phrase ended past its audio turns final instead of hearing the same seconds again, and a track that ends before any audio came closes its open phrase at its start. While a phrase goes on, once `cutAfter` seconds of it are not final, the last window is heard and its words are committed up to a gap of at least twice `RollingPass.jitter` (D188) after a word that ends at least `forcedCutMargin` before its end: the latest such gap after a word the engine ended with a period, a question mark or an exclamation mark, before any closing quotes or brackets, when that word ends in the later half of the stretch not yet final, so a line inside a long turn ends at a sentence end when there is one late enough, else at the widest such gap in that later half, else at the widest gap. The widest gap anywhere left most lines waiting: on the recorded standup soak (2026-12-07), 18 of 23 rolling commits took it in the first half of the stretch, so each line's last word waited 6.5 to 11.3 s for the window that made it final, and those lines set the p95 delay of 10.7 s from a line's last word to its storing; the engine, the queue before it and the line merger added at most 0.2, 0.9 and 0.01 s. Taking the widest gap in the later half brought that p95 to 5.5 s and the longest to 6.2 s, cut join defects from 29 to 26, and the engine heard 575 s of windows instead of 695 s, since each commit leaves less to hear again. An early sentence end would commit little and hear the rest again: with a 12 s stretch whose only period came at 1.0 s and a 0.6 s gap at 9.5 s, the line ended at 1.0 s and the next window, 2 s later, heard the 8.5 s after it again. An abbreviation such as "Dr." or "e.g." reads as a sentence end too, so a line can end after one and the next starts with a capital (D156). With no such gap it is tried again once `cutRetry` seconds of audio came after the newest the window was given, so a long turn turns final in steps of 12 s or more. A window given once `cutAfter` plus `cutRetry` (14 s) of the phrase are not final is a part, below, whatever context came before it, so a turn that starts with the call, or after a gap or a skip with no 2 s before it, moves on when one with them does: before, its retry at 14 s was a rolling window with no gap to take, and its first words waited for a part at 16 s (review, 2026-12-07). When the part not final is longer than one window, the window is heard as a part, among its words that end `forcedCutMargin` before its end: its words are committed up to the latest such gap after a sentence end in the later half of the stretch not yet final, else the latest such gap, each only when it moves the next window on; else every one of them when no word after them was heard; else up to the latest two of them that start more than twice `jitter` apart, else the two that start furthest apart (D188); else all of them. With none the part is final up to `jitter` before its first word or the margin, so a phrase the engine hears nothing in, such as music, still moves on and the take holds about two windows of it at most. A part never commits between two words the engine placed at one start, and a first word that starts within `jitter` of the keep floor (D188: the latest of the committed position, 0.6 s before the phrase's start, and the first sample of its audio) and runs past the margin is kept with the words placed at its start, since a commit before it would leave it no room. Each commit is one segment, kept as one line, and a phrase's segments tile it. Phrases are heard oldest first, one window at a time. The take holds the track's audio from where its next window can start, about one window when no phrase waits, and its `unsettled` time is where the oldest phrase's words not yet final begin. The rules are pure, tested on scripted words without the models.

### D186. A phrase's last window leaves room for the take pass's padding

Where: `Sources/AwaazParakeet/TrackTake.swift` (TrackTake.endWindow)

The window that ends a phrase is at most one encoder run less `UnifiedRecognizer.wholeTakeSilence`, so the engine hears it with the 0.3 s of silence after it that keeps a short last word (D38); a full-length window would get none (D181). A word the engine places in that padding is clamped to the window's last sample (D182), so the last window keeps a word placed exactly at its end, and when that is the last word it keeps, its commit reaches through the padding (D188). A rolling window is not at the phrase's end, so it may use the whole run.

### D187. A skip ends a phrase where it starts and breaks the chain

Where: `Sources/AwaazParakeet/TrackTake.swift` (TrackTake.cut(at:)), `Tests/AwaazParakeetTests/TrackTakeTests.swift` (TrackTakeTests.aMarkArrivingWithinThePauseNeverFindsCommittedWordsAfterIt)

A dictation mark can reach the take after audio sent past its press (ADR 0003 D197), so a cut drops the audio from its time, ends a phrase open across it there, forgets one that started after it, and drops words emitted after a phrase's end. The next phrase is heard with no context before it, since the audio across the skip was never kept and joining the two would join two moments. A rolling commit never takes a word within `forcedCutMargin` of its window's end and a phrase's end is heard only after its pause, so a mark that arrives within 0.6 s of its press never finds a committed word after it. A window given before a cut that reaches past the cut is stale: what the engine heard from it may hold words dictated after the press, so it is dropped unread and the shorter window is given again; a cut at or after a window's last sample leaves its result, both compared as sample counts. The take remembers its last 16 cuts, and a window older than those is stale too.

### D188. A word is kept once: the next window keeps what follows the last committed word it finds

Where: `Sources/AwaazParakeet/TrackTake.swift` (TrackTake.heard(_:in:), TrackTake.firstNew(in:from:heardFrom:), TrackTake.align(_:_:)), `Tests/AwaazParakeetTests/TrackTakePropertyTests.swift` (TrackTakePropertyTests), `Tests/AwaazParakeetTests/TrackTakeTests.swift` (TrackTakeTests.twoCloseWordsAPartCommitsBetweenAreKeptOnceWhenTheNextWindowMovesThem(by:), TrackTakeTests.aSoftWordRightAfterAPhrasesLastWordIsKeptByTheNextPhrase, TrackTakeTests.aSoftWordMoreThanAPauseBeforeTheNextPhraseIsLost, TrackTakeTests.aKeptWordTheNextWindowHearsAsTwoPiecesAtOneStartIsNotKeptAgain)

Every sample of a track is committed once, and every word is kept once. The take holds one committed position per track, in samples, and a window never keeps a word the engine placed before 0.6 s before its phrase's start or before the first sample of its phrase's audio after a gap or a skip. Each commit also remembers the last three words it kept and the first three it left, with where it placed them. When the next window's keep floor is that commit's position and the window starts before the committing window's end, it finds those words among its own, in order: a word pairs only with one placed less than `jitter` from it, or up to 0.3 s further on for a word the engine placed in the padding past its window's end (D186, D182), and the pairing with the most pairs wins, then the one whose places moved least. The pairing decides only the words this window placed less than `jitter` from the committed position, where a word could fall on either side: of those it keeps the ones after the last committed word it paired, or with none paired, from the first left word it paired. A word placed at the same start as the last committed word it paired counts as committed too, since no commit splits two words placed at one start: a next window that heard a kept word as two pieces at one start kept the second piece again (review, 2026-12-07). Every word placed further before the position is dropped and every word further after it kept, as by place alone; a window that starts after the committing window's end shares no audio with it and goes by place alone. A time cut alone failed where a part had to commit between two words placed 0.1 s apart, at 12.90 and 13.00 s, so at 12.95 s: a next window that placed both 60 ms earlier lost the second, and one that placed them 60 ms later kept the first again (review, 2026-12-07). It failed too for a soft word right after a phrase's last word that the phrase's last window did not hold whole: the next phrase's window placed it before the position, 0.12 s past that word's end, and lost it.

The position itself still moves only into room the next window can use. A rolling or part commit moves it into a gap of at least twice `RollingPass.jitter` (0.24 s) after the last word kept, halfway to the next word, so a word the next window places up to `jitter` from where this one did (D161) falls on the same side even with no pair found. Any commit stays more than `jitter` after the last kept word's start and `jitter` before the next word's start when those starts are more than twice `jitter` apart, and halfway between them when they are not; a part with no such gap commits at the latest pair of words whose starts are that far apart, else the widest, else after every word that ends by its margin. Less room failed: with each window moving a word by up to 40 ms, committing at gaps of 80 ms lost or doubled a word in 3 of 600 scripted calls, and a commit halfway across the gap, without `jitter` of room from both words' starts, in 55 of 600. Finding the last committed words by their text (D157) lost a real repeat: with three "go"s across a rolling commit, the window after it matched the second and third as the two committed and dropped the third. The pairing goes by place and order, never by letters, and only near the position: in 6,000 scripted calls, breaking ties by letters lost a committed word the next window heard differently in its first 2 s to a later word of the same letters 4 times, and letting the pairing decide words far from the position doubled a word 4 times in runs of one word placed at one start; with neither, none. A phrase's last window commits `jitter` past the end of the last word it keeps, never past the padding after the phrase, and through the padding when the engine placed that word in it (D186, D182), since the next window can place that word up to 0.3 s after the phrase's end. The next phrase keeps words from 0.6 s before its start, the length of the pause that ends a phrase (`PhraseRule.pause`, ADR 0003 D210), so a soft word in the 0.2 s pad at a phrase's end that its last window did not hold whole, or a soft first sound before the next phrase's pad, is kept by the next phrase: in the recorded standup soak (2026-12-05) such a word, placed 0.1 s before the phrase before it ended, was lost before this. Two words placed at one start are never split by a commit. The position never passes the first sample of audio that came after a gap or a skip, whose words no earlier window heard.

The rule is exact when the engine reports every word a window holds whole and no other, so a word it skips in a committing window is lost for good; places words in order, each less than `jitter` from where any other window placed it and a phrase's last word at most 0.3 s after its end; when the words within `jitter` of a commit are not one word said over and over with less than twice `jitter` between their starts, where the pairing can slip by one word; and when a soft word that no window of its phrase held whole starts at most 0.6 s before the next phrase's start. A soft word further back is under the next phrase's keep floor and is lost (`aSoftWordMoreThanAPauseBeforeTheNextPhraseIsLost`, a known issue that fails the day it is kept); with each window placing a word up to half of `jitter` either way, the next phrase must start less than 0.54 s after it, and scripted up to 0.56 s before the next phrase the soft word was lost in 1 of 300 and 8 of 3,000 calls. The property test checks the rule on scripted calls with random chunks, pauses, skips, in-flight windows, repeated words, words at one start, soft words in a phrase's end pad from right after its last word on, words that end a sentence, words heard differently in a window's first 2 s, and placements that each window moves by up to 60 ms either way, so two windows place a word up to just under `jitter` apart. It plays 300 calls for each placing; `AWAAZ_TAKE_SEEDS=3000` plays 3,000. Dictation's rolling pass keeps its own match.

### D189. Streams share one loaded streaming engine

Where: `Sources/AwaazParakeet/FluidAudio/LiveUnifiedEngine.swift` (LiveUnifiedEngine, LiveUnifiedEngine.Stream.decoder, LiveUnifiedEngine.decode(_:frames:from:as:on:)), `Tests/AwaazParakeetTests/LiveUnifiedEngineTests.swift` (LiveUnifiedEngineTests.streamsFedInTurnSendTheEncoderWhatEachSendsAlone), `Tests/AwaazTests/LiveStreamsTests.swift` (LiveStreamsTests.tracksHeardInTurnOnOneEngineGiveEachTheTextItGivesAlone)

A meeting's live words need a streaming stream per speaking track beside dictation's, and a second load of the streaming models would cost a load's memory and time each. So the loaded models (encoder, decoder and joint, tokenizer, mel) are loaded once and shared, and each stream (`LiveStream`: the take, or a track's preview) keeps its own audio, windower, transcript, token timings, and the decoder's LSTM state and last token. The encoder keeps nothing between windows, so only the decoder state moves: each window restores its stream's state into the shared decoder, decodes and saves it back, as `peek` already did, in one stretch on the engine's actor with no suspension, so no other stream's window comes between. Dictation hears on `.take` as before. The test on the real models runs only with `AWAAZ_CALL_AUDIO` and `AWAAZ_ENGLISH_MODELS` set: it hears three 30 s stretches of a recorded call as two previews and a take, a 0.32 s piece of each in turn, and expects each to give exactly the text it gives alone. Red when every stream shared one state, as before this change.

### D190. One encoder run at a time: the take first, previews in turn

Where: `Sources/AwaazParakeet/FluidAudio/LiveUnifiedEngine.swift` (LiveUnifiedEngine.running, LiveUnifiedEngine.waiting, LiveUnifiedEngine.lastPreview, LiveUnifiedEngine.takeTurn(for:), LiveUnifiedEngine.passTurn(), LiveUnifiedEngine.processAvailableWindows(of:isFinal:), LiveUnifiedEngine.peek(of:)), `Tests/AwaazParakeetTests/LiveUnifiedEngineTests.swift` (LiveUnifiedEngineTests.aTakeWaitsForAtMostOnePreviewRunThenGoesFirst, LiveUnifiedEngineTests.aTakesFlushKeepsTheEncoderPastAPreviewWaiting, LiveUnifiedEngineTests.aWindowQueuedAcrossAResetOfItsStreamNeverReachesTheEncoder, LiveUnifiedEngineTests.twoPreviewsTakeTurnsOnTheEncoder, LiveUnifiedEngineTests.thePreviewThatRanLastWaitsBehindTheOtherTrack)

The engine's actor lets another stream's window start while one stream's encoder runs, and nothing shows that CoreML runs two predictions on one loaded model safely or faster. So every encoder run, a window or a peek, waits for its turn: one run at a time, and when a turn ends, a waiting take run goes next, else a preview of the track that did not run last, so two previews alternate and neither starves the other. The take keeps its turn across all the windows of one call, so a take call (a fed piece's windows, a peek, or the flush at the end) waits for at most one preview run (estimate 30 to 60 ms); a preview gives up its turn after each window. The recognizer's release makes two take calls, the trailing silence and then the flush, so a release waits for at most two preview runs. On 2026-12-08, on a 30 s slice of a recorded call with the real models (median of 5 runs after a warm-up), the release took 92 ms alone and 141 ms (worst 230 ms) with two previews fed as fast as the engine took them, while the whole-take pass's last window, which the final text also waits for, took 162 ms alone. So the release stays two calls: one call would save at most one preview run, in a case where previews run beside a take, which nothing does yet. A window waiting for its turn when its stream is reset is dropped when the turn comes, before it reaches the encoder. The whole-take engine's runs, a take's whole-take pass and a meeting's pieces, are not on this line: they take turns of their own, one window at a time (D191).

### D191. The whole-take engine runs one window at a time

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.wholeBusy, UnifiedRecognizer.wholeWaiting, UnifiedRecognizer.onWhole(_:), UnifiedRecognizer.startRolling(end:), UnifiedRecognizer.wholeTakePass(over:), UnifiedRecognizer.finish(), UnifiedRecognizer.hear(piece:)), `Tests/AwaazParakeetTests/UnifiedRecognizerPieceTests.swift` (UnifiedRecognizerPieceTests.aTakesWholeTakePassNeverRunsBesideAPieceInTheEngine, UnifiedRecognizerPieceTests.anUnusedHeadStartNeverRunsBesideTheReleasePass, UnifiedRecognizerPieceTests.aPieceWaitsForATakesWindowStillInTheEngine, UnifiedRecognizerPieceTests.aPieceQueuedBeforeATakeStartsRefusesWhenItsTurnComes, UnifiedRecognizerPieceTests.aRollingStepOfAnEndedTakeNeverReachesTheEngine, UnifiedRecognizerPieceTests.anUnusedHeadStartGivesUpItsTurnsWhenFinishDecides, UnifiedRecognizerPieceTests.aCancelledReleasePassGivesUpItsTurn)

The whole-take engine's actor lets a second window start while the first window's encoder runs, which D190 rules out for the streaming engine for the same reason. Several things send it windows, and before this they could overlap: a meeting's piece, a take's rolling step, its head start and its release pass, a window still in the engine after its take ended (a release pass's window when `finish()` stops waiting at its budget, or a rolling step), and the next take's windows. So every window takes a turn in the recognizer first, in the order they ask; a window already in the model cannot be stopped, so a window waits at most for the one before it (about 160 to 210 ms for a 15 s window, D180) and for any queued ahead of it. Dictation still goes first: a piece that gets its turn while a take holds the session refuses without running (D181), so it costs the take nothing, and no new piece starts during a take. Work whose result nothing will use gives up its turn instead of running: a rolling step of a take that has ended, a release pass window once its finish was cancelled, and a head start the finish will not use, which is now cancelled as the finish decides rather than when it returns. On 2026-12-08, on a 30 s slice of a recorded call with the real models and the rolling pass on, fed at twice real time (median of 5 runs after a warm-up), release to final text took 191 ms alone (207 ms before the turns), 187 ms with two previews fed as fast as a second streaming engine took them (187 ms before), and 205 ms when speech went on after the release so the head start went unused (251 ms before, when its windows ran beside the release pass); the text was the same in every run. So the turns cost the release nothing measurable, and they make the unused head start case faster.

### D192. A take keeps the words it was heard as, with the engine's evidence, or none

Where: `Sources/AwaazCore/HeardWord.swift` (HeardWord, HeardWord.aligned(_:to:)), `Sources/AwaazSpeech/SpeechRecognizing.swift` (SpeechRecognizing.lastFinishWords), `Sources/AwaazSpeech/HeardPiece.swift` (HeardPiece.Word), `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.Heard, RollingPass.hear(from:to:after:window:), RollingPass.heardWords(of:), RollingPass.Commit.heard, RollingPass.Kept.heard), `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.lastFinishWords, UnifiedRecognizer.keep(_:of:), UnifiedRecognizer.finish(), UnifiedRecognizer.end(_:of:words:)), `Sources/Awaaz/Take/LiveEngine.swift` (RoutedRecognizer.lastFinishWords), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finishRecognition(take:), TakeCoordinator.keptWords(of:raw:take:), TakeCoordinator.store(text:raw:context:receipt:take:)), `Tests/AwaazCoreTests/HeardWordTests.swift`, `Tests/AwaazParakeetTests/RollingPassTests.swift`, `Tests/AwaazParakeetTests/UnifiedRecognizerWordsTests.swift`, `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (aTakeStoresTheWordsItWasHeardAsInOrder, aTakeTheFallbackHeardStoresNoWords)

In an analysis of the fixes people made after a paste, the largest group, 31%, were everyday words that sound like the word meant ("sink" for "sync"), and every fixer that guessed from the text around them made more wrong changes than right ones. What can tell those apart is the recognizer's own evidence: which words it was unsure of and what it nearly wrote instead. A take kept only its text, so nothing could be measured or fixed that way. So each take now keeps, beside `rawText`, one `HeardWord` per word: its text, when it was emitted (start and end in seconds from the take's audio, emission times as D182 describes, not an alignment), the lowest token confidence in it, and up to three alternatives (D193). Nothing uses them yet; they are for measuring first.

Tokens group into words as `RollingPass.words(of:)` (D152) groups them, which the meeting pieces already use: a token that starts with a space and is not punctuation begins a word, and every other token, punctuation included, joins the word before it. The pass whose text the finish returns gives the words. The streaming pass keeps every token it drains, the ones it used before only for the word lags (D45) and the last ones after its finish, and the whole-take and rolling passes carry the words they keep in each commit beside its text, so the words come from the same windows as the text. A word's text keeps the engine's punctuation, and `RollingPass.join` (D156) may move a comma or capitalize a word in the text without changing the words.

The words describe `rawText`, the take as heard, never the text that was pasted. When the take is stored they are aligned to `rawText`: split on spaces, each word takes as many parts of the text as it has, and the two must have the same letters and digits ignoring case; the word then takes the text's spelling. The words joined with single spaces must then be `rawText` exactly, which `aligned` checks, so a text with two spaces in a row, a newline or a space at either end keeps none. If they are not the same words in the same order the take keeps none. That is what happens when the live words settled the take (D22) or another pass's text was used, and it is how a take keeps no evidence rather than evidence for other words. A dictionary or snippet change maps back through `ShapedText`: each span of the pasted text has its `heardRange` in `rawText` (ADR 0008 D106), in UTF-16, and the heard words are the ones whose place in `rawText` the range covers, counting each word and one space between words. `DictionaryChange` keeps only the heard string, not its range, so an evaluation that starts from a change today finds it by text; storing the range is a change to that type, not done here.

Apple's recognizer, used for every other language and while a downloaded model loads (D3, D5), is not read for word evidence here, so it keeps none: `lastFinishWords` is nil for any recognizer that does not override it. A take whose finish used a fallback engine's words (ADR 0009 D175) keeps none either. A take that keeps none stores nil, never words with made-up times or confidence, so an evaluation can tell "no evidence" from "sure". Because a nil is silent in the store, each stored take logs which way it went, counts only and never the words: `words kept N`, or `words dropped:` with `fallback`, `none heard` or `mismatch` and the two word counts, and the recognizer logs how many words its finish gave. `UnifiedRecognizerWordsTests` runs a scripted decoder through the real streaming engine and recognizer, tokens drained both while audio is fed and after the finish, and checks the words come out and join into the text.

### D193. Alternatives come from the joint model's own top-k, at no extra model run

Where: `Sources/AwaazParakeet/FluidAudio/UnifiedRnntDecoder.swift` (UnifiedRnntDecoder.Emission.alternatives, UnifiedRnntDecoder.alternatives(ids:logits:emitted:prob:blank:), UnifiedRnntDecoder.alternativesKept, UnifiedRnntDecoder.alternativesRead, UnifiedRnntDecoder.alternativeFloor), `Sources/AwaazParakeet/FluidAudio/Tokenizer.swift` (Tokenizer.alternatives(_:in:)), `Sources/AwaazParakeet/FluidAudio/TokenTiming.swift` (TokenTiming.alternatives), `Sources/AwaazParakeet/FluidAudio/ChunkProcessor.swift` (ChunkProcessor.TokenWindow), `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.Token.isSpelled, RollingPass.Token.spells(_:), RollingPass.Word.alternatives, RollingPass.Word.alternatives(of:after:), RollingPass.words(of:)), `Sources/AwaazCore/HeardWord.swift` (HeardWord.alternatives), `Tests/AwaazParakeetTests/DecoderAlternativesTests.swift`, `Tests/AwaazParakeetTests/RollingPassTests.swift` (aWordKeepsItsWeakestPiecesRunnersUp, punctuationNeverSetsAWordsConfidenceOrRunnersUp, aWordsFirstSpelledTokenSetsItsConfidence, aWordKeepsThreeRunnersUpThatFitItsBoundary)

The joint decision model computes, on every decoder step, the softmax of its 1,025 logits and a sorted top 64 of them, and returns `token_id`, `token_prob`, `top_k_ids` and `top_k_logits` (read from the shipped model's `model.mil`, 2026-12-17). The decoder read only the first two. The runners-up are therefore already computed: reading them is two more feature lookups and at most eight ids and eight logits per emitted token, with no extra model run and no change to the decode. A runner-up's probability is the emitted token's probability times `exp(logit - top logit)`, which is the softmax without its sum. The decoder reads the top eight, leaves out the emitted token and blank (it means "nothing here", not another word), and stops at the first runner-up under 0.01. The tokenizer then leaves out a special entry of the vocabulary such as `<unk>` and a piece with no letter or digit, punctuation or a bare word start, since neither is the word written otherwise, and keeps the rest in order. The word keeps the first 3 only after it has also left out the runners-up that would split or join words (below), so neither a special entry, a comma nor a different split ranked high pushes a real runner-up out. A model export without the top-k outputs gives no alternatives and decodes as before.

These are alternatives per token, at the step the token was emitted. A word's alternatives are taken at its weakest token, the one that sets its confidence, punctuation left out: a comma the engine was unsure of is not a sign the word before it was misheard, so a token with no letter or digit (`RollingPass.Token.isSpelled`, the same test the tokenizer uses for runners-up) sets neither the word's confidence nor its alternatives, and a word that begins with such a token takes both from its first token that has one. Each alternative is the word as heard up to that token, with the runner-up piece in its place. What the decoder would have emitted after a different piece is not known without decoding on from it, so when the weakest token is not the word's last the alternative is a prefix ("pl" + "um" for "plim" heard as "pl" + "im"), not a whole word. A runner-up that would begin a new word where the heard token continued one, or the other way round, is a different split into words, not the same word written otherwise, and is left out. Whole-word alternatives would need a beam search, one decoder and joint run per kept hypothesis per step, about k times the decode cost, and a change to the vendored greedy decoder; that is not done.

### D194. The answer goes out without waiting for live words nobody needs

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.finish, UnifiedRecognizer.stillHears, UnifiedRecognizer.end(_:of:words:), UnifiedRecognizer.putAway(_:), UnifiedRecognizer.untilPutAway(), UnifiedRecognizer.start(locale:vocabulary:), UnifiedRecognizer.value(of:orUntil:), UnifiedRecognizer.feed), `Sources/AwaazSpeech/SpeechRecognizing.swift` (SpeechRecognizing.untilPutAway()), `Sources/Awaaz/Take/LiveEngine.swift` (RoutedRecognizer.untilPutAway(), RoutedRecognizer.cancel()), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finishRecognition(take:)), `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.feed), `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.aSlowLiveModelNeverHoldsBackTheAnswer, AbandonedFinishTests.aLiveModelThatFailsCostsNoWordsAndIsLoadedAgain), `Tests/AwaazTests/RoutedRecognizerTests.swift` (RoutedRecognizerTests.aCancelAfterTheAnswerWaitsForTheEngine), `Tests/AwaazTests/StuckRecognizerTests.swift` (HotkeyTakeTests.aTakeIsTypedBeforeItsEngineIsFreeAndTheNextOneWaitsForIt, HotkeyTakeTests.anEngineNeverFreeAfterItsTakeIsTypedIsFoundStuck, HotkeyTakeTests.aRequestIsAnsweredOnceItsEngineIsFree), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aPhraseWaitsForTheEngineOfATakeAlreadyTyped)

The text a take pastes is the whole-take pass's (D76), and the live words are only shown while the person speaks. The finish still waited for the live model to hear every buffer before it looked at the pass. On a Mac where the live model lagged, a take whose pass was ready 1.8 s after the release pasted 7.4 s after it, and in three first takes of six the live model lagged past the 8 s budget (D22), so the coordinator settled on the live words so far and the end of the sentence was never typed: "First" for "This is the first sentence of the test." (GitHub's Macs, 2026-12-22 and 23). There the first live window of a launch took 6.1 s and the ones after it 0.2 s, while the Mac, with 70 MB of memory free, read 640 MB from a 120 MB/s disk: the model file's own pages, dropped since the load. Hearing a second of silence at launch did not help (first takes 4.7, 6.7 and 8.3 s late with it, 6.2 to 12.2 s without), since the pages were dropped again before the first press, so no warm-up was kept.

So once the take is known to hold a voice (it is clear, or live words were shown), the finish takes whichever ends first. When the pass does, its text is the answer, and the live model stops after the window it is in: a buffer still queued checks `isHeard` and is dropped. When the live words end first, everything goes on as before. A take that is not known to hold a voice still waits for the live words, since they decide whether it was a tap (D71, D72, D75).

The answer does not wait for that last window either: the session is put away behind it. A turn on the recognizer still ends only once its session is put away (ADR 0001 D74 and D76), so `finish` giving its text no longer says the turn is over, and `untilPutAway` does. The take is typed on the text and ends its turn on the put-away, under the put-away deadline the line already keeps, so the next take, a remote request and a meeting's phrases wait in line as before, and an engine that never comes back is found stuck. Without that a phrase due in those seconds was refused as busy by an engine nobody on the line held, and the meeting asked again at once, over and over, until the window ended. A remote request is answered after the put-away, as it was. `start` waits for the put-away too, for a caller with no line, so two takes never share the models (D82).

The answer needs nothing from the live model, so a live model that fails does not cost the take its words: the finish waits for the pass alone, and the put-away loads the failed engine again. A take with no pass to give, whose pass heard nothing, or not known to hold a voice fails on the live model's error as before, and its pass is stopped (D180).

The release pass also starts at once when there is no head start to use, rather than after the live words, so it is more often ready inside its 1.5 s budget.

The same app with the wait and without it, in turn on the same Mac under load (two GitHub Macs, E2E runs 51255821871 and 51255810272, 60 takes each way): the first take of a launch was typed 0.5 to 8.9 s after the release with the wait and 0.7 to 2.5 s without it. The takes after the first had a median of 834 and 860 ms; between rounds the times vary enough that only a slowdown above about 30 percent is ruled out.

### D195. The rolling pass moves on through a pause

Where: `Sources/AwaazParakeet/RollingPass.swift` (RollingPass.goOn(from:after:hearing:), RollingPass.fullWindowStart(after:), RollingPass.hear), `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.Rolling.next, UnifiedRecognizer.checkForCut, UnifiedRecognizer.startRolling(end:), UnifiedRecognizer.absorb), `Tests/AwaazParakeetTests/RollingPauseTests.swift` (RollingPauseTests), `Tests/AwaazParakeetTests/RollingPassTests.swift` (RollingPassTests.fullWindowsHeardAheadOfTheReleaseChangeNothing)

A rolling pass commits only up to a gap between two words it hears. A window starts `context` before the last committed word and is one encoder run long, so once the take runs past its end the window is fixed: with no gap in it to cut at, as when the person stops for about 13 s or more, or says nothing for the first 15 s, the same audio was heard again every `cutRetry` seconds with the same result until the release. Nothing said after the pause was heard as it went, and the release heard all of it at once, a window for every 9 s or so, so past about 7 windows (1.5 s at 210 ms a window, D180) the take gave up on the pass (D58) and pasted the live words.

`hear`, the release's own loop, already knows how to leave such a window: it commits up to the latest gap, or every word that ends before the margin, and goes on 2 s before the last committed word or, with none, 2 s before the window's end. So when a full window has no gap to cut at, the rolling pass takes that same step (`goOn`, one function for both) and keeps where the next window starts (`Rolling.next`). From then on the take is heard in the release's windows, each once, as soon as its audio is there, and the release goes on from the last. The windows, their order and the commits are the ones the release would have made from the same audio, so the text is the release pass's text; only when each window is heard changes. A take with no such window is heard as before.

Counted on scripted words, a 10 minute take with one 20 s pause near its start had 358 whole windows, 289 of them audio already heard and 66 after the release; now it has 69, none twice and 1 after the release. With the real models on GitHub's Macs, which have no Neural Engine, 12 spoken takes with pauses of 13 to 40 s got the same text both ways when the release could wait as long as it liked (368 windows before, 126 now). With the budget, 11 takes of 50 to 150 s at speaking pace waited a median of about 2.0 s for their text and 10 of them pasted the live words; now the median is 0.5 to 0.6 s and all 11 paste the pass's text (run 52210913112, 2026-12-28).

The rolling pass does not go back to its own cuts later in the take: that would hear other windows than the release does, and could change the text.

### D196. A download that gets further keeps its resumes

Where: `Sources/AwaazParakeet/Download/ResumeBudget.swift` (ResumeBudget), `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader.run)

A start used to allow three resumes for the whole archive, however far each one got, so a link that dropped every 5 percent stopped at the Retry button again and again with every byte so far intact. Now a start gives up only after six resumes in a row that together add less than a thousandth of the archive (about 550 KB), and a thousandth more fills them up again. A thousandth, not any byte, so a server that sends a few bytes and hangs up ends in Retry, and the requests of one start have a limit.

Only bytes past the furthest point reached in this start count. A server that ignores the range (D28) or answers with another one (D29) sends the file from zero again, and counting those bytes would let it do so for ever. An archive that failed its checksum (ADR 0014 D18) is fetched once more from zero with a full set of resumes.

The wait before a resume was 2 s every time. It is now 0.5 s after a try that got further, then 1 s, then 2 s for each try after that, so a link that drops often spends its time downloading and a server that hangs up at once still ends in Retry in about 10 s (it took 6 s). Waits that doubled up to 32 s were tried first: the same server then kept the person at a still progress bar, with no Retry, for 63 s (CI run 52324607540). With an archive of the real size that dropped every 2.5 percent, a start a person had to press Retry on 10 times in 64.7 s now finishes alone in 26.4 s (CI run 52347086732).

A server that ignores ranges and drops every body halfway is asked 7 times before Retry, not 4, so it sends 3.5 times the archive instead of twice. GitHub, which holds the pinned archive, answers ranges.

A Mac that is offline when a start begins fails at once as `offline`, and a server error ends the start at once too (D151). Going offline later in the start, after a drop or once bytes have come, uses up a resume like any other drop. It once ended the start: with a first resume after 2 s that let a loss of about a second pass unseen, but after 0.5 s the same loss met `offline` and stopped at Retry with the network already back. Now a loss of up to about 9.5 s, when the last resume is tried, is ridden out. A network that is really gone reaches Retry about 9.5 s after the drop, where it took 2 s with three resumes, and still says there is no connection.

### D197. A download link silent for 30 s is dropped and resumed

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader.silenceLimit, ModelDownloader.fetch)

The request waited URLSession's own 60 s for the next bytes. The limit counts silence, not the transfer's length: any byte starts it again, so a slow link that still sends is not cut. With 30 s and six resumes (D196) the last try starts about 190 s into an outage, and with 60 s and three it started at about 188 s, so an outage the download used to sit through is still sat through, and a dead link reaches Retry in 222 s instead of 249 s (CI run 52347086732). A shorter limit would need more tries for that, and would cut a link that pauses for 25 s.

A link that pauses for more than 30 s at a time and then goes on is now cut and resumed. One that sent 256 KB and paused 40 s, for the first four pauses of every connection, took 495.5 s instead of 160.3 s and was sent 1.375 times the bytes (the same run); when it paused all the way through, the resumes were the faster way, 518.6 s against 641.7 s, though for 1.625 times the bytes (CI run 52324607540, with the waits tried first). At that pace the real archive would take a day either way, so the limit is set for links that went silent and do not come back.

A link that needs 30 to 60 s before the first byte of every request finished with the old limit and does not finish now: every try is cut before its first byte, so a start ends in Retry however often it is pressed. That is accepted: it is slower to answer than any link the download is meant for, and a shorter silence is what notices a dead one.
