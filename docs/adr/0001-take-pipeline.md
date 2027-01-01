# ADR 0001: Take pipeline

Status: accepted.

Context: How a take moves from press to paste: the take's state, `TakeState` in AwaazCore, and `TakeCoordinator`, which wires the modules together on the main actor. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0001 Dn`, where the comment was.

## Decisions

### D1. AudioPump feeds recognizer, samples, m4a, levels

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump)

One take's audio, off the main actor: feeds every captured buffer to the recognizer, keeps the take's 16 kHz mono samples in memory, records the 16 kHz m4a for history when asked, and cuts the level into 80 ms buckets for the trace.

### D2. Press time logs microphone startup latency

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump.pressedAt)

When the hotkey went down, to log how long the microphone took to deliver real audio.

### D3. Levels are RMS per 80 ms bucket

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump.levels)

Receives the RMS of every 80 ms bucket as it completes, oldest first.

### D4. First buffer waits for the recognizer start

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump.run)

Consumes the stream until capture stops and returns the take's samples and the recording, if there is one. The first buffer waits for `ready`, the live recognizer's start, so it hears the take from its first word; the stream holds what comes meanwhile. `ready` also says whether it started (ADR 0002 D142).

### D5. Dev lab holds takes without pasting

Where: `Sources/Awaaz/Take/Delivery.swift` (Delivery.held)

Neither pasted nor copied, because pasting is off in Awaaz Dev's lab: the take is heard and stored beside another dictation app that pastes the same speech, to compare them.

### D6. Paste again returns focus to the previous app

Where: `Sources/Awaaz/Take/FocusReturn.swift` (FocusReturning)

Gives the keyboard focus back to the app that had it before awaaz came to the front, so Paste again, clicked in awaaz's own window, pastes where the person was working.

### D7. Cooperative activation, Awaaz stays behind

Where: `Sources/Awaaz/Take/FocusReturn.swift` (PreviousAppFocus)

The real focus return: remembers the last app other than awaaz to become active, and on Paste again yields awaaz's activation to it, the cooperative activation of macOS 14 and later that an active app may always do. awaaz stays open behind it, the Takes page where it was, rather than hiding, so the next miss is a click away. It listens to the workspace's activation notifications from the coordinator's start: one note per app switch and nothing between, so idle still costs nothing. The same notes tell Paste again that the app came to the front: `AppActivations` starts listening before asking for the activation, so a note that arrives at once is not missed, then waits for that app's note or 600 ms on its clock, whichever comes first, with one look at the frontmost app at the end as the last word. Nothing is checked between notes.

### D8. Wait 120 ms for the field to come back

Where: `Sources/Awaaz/Take/FocusReturn.swift` (PreviousAppFocus.returnFocus)

The app puts its key window's focused field back a moment after it is in front.

### D9. A miss is a take without a receipt

Where: `Sources/Awaaz/Take/MissedTake.swift` (MissedTake)

What "did not land" means for a stored take: its text never went into a field, so the Takes page marks it and offers Paste again. The rule reads only the record: a take did not land when it has no paste receipt and its final text has something in it. A receipt is written only when the Cmd+V was posted into an editable, non-secure field, so its absence covers every take that ended on the clipboard (no field was focused, or the paste failed), in a password field (refused), or held in Awaaz Dev's lab with pasting off; the store does not keep which of these it was. A take the person cancelled is stored and marked as cancelled (D83), and is no miss: it was never meant to land. A take in which nothing was heard never reaches the store; a blank final text is excluded anyway, as there is nothing to paste. Raw and rewrite takes count like any other: they paste the same way. Paste again writes a receipt, so a take it lands stops being a miss. `TakeStore.stats` counts misses by the same rule.

### D10. Take audio held only until stored

Where: `Sources/Awaaz/Take/TakeAudio.swift` (TakeAudio)

One take's audio as the pump hands it back: every sample, for how loud the take got, and the history recording when the take keeps one. Held only until the take is stored or cancelled.

### D11. Whole take kept in memory as samples

Where: `Sources/Awaaz/Take/TakeAudio.swift` (TakeAudio.samples)

The whole take as mono Float32 at `SpeechAudio.sampleRate`, kept whether or not the take keeps a recording; empty when the conversion failed. Ten minutes is under 40 MB.

### D12. Coordinator is the one wiring point

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator, TakeCoordinator.finish(_:), TakeCoordinator.step(_:_:_:)), `Sources/AwaazCore/TakeState.swift` (TakeState)

The only place the modules are wired together. A take is one value, `TakeState`: its step, its context and mode, and its words. A press starts the capture and the recognizer, and from the release on one function, `finish`, runs the take to its end in order: stop the capture, hear it out, shape, insert, store. Every change to the value goes through `step` on the main actor, which logs it and drops one that comes after the take ended; the audio pump, the recognizer and the store work off the main actor, and `finish` checks after each wait that its take still runs, so a cancelled take's stragglers are dropped. It was a state machine that turned events into effects, which the coordinator ran and answered with the next event. After the release only one event could come next, so the order of the steps was written twice.

### D13. Takes queue per shared resource with turns

Where: `Sources/Awaaz/Take/Turn.swift` (Turn, Turn.join(_:))

One take's place in a line of takes that share one resource: it waits for `previous`, and finishing `done` lets the next take through. Finishing it twice is harmless.

### D14. A take holds turns while still finishing

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Turns)

A take's turns at the resources a new press may need while it is still finishing.

### D15. Microphone turn frees when capture stops

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Turns.capture)

The microphone, free once the take's capture stopped.

### D16. Recognizer turn frees on finish or cancel

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Turns.recognizer)

The live recognizer, free once the take's session finished or was cancelled.

### D17. Takes insert in start order

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Turns.insert)

The insertion point: takes insert in the order they were started.

### D18. Late paste stored twice around the save

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.latePaste)

A paste of this take made while it was still running, by a click's drop or a later take that took it along: stored with the take, and again after its save in case the save had already begun.

### D19. Stored levels are one byte per 80 ms

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.levels)

The trace heights of every 80 ms bucket so far, as the store keeps them.

### D20. Capture stop made once by release or cancel

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.CaptureRun.stop)

The capture's stop, made once whether the release or a cancel stops it first.

### D21. Recognizer end made once by finish or cancel

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.RecognitionRun.end)

The live recognizer's finish or cancel, made once for the same reason.

### D22. Stuck deadline is sum of the budgets

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.stuckAfter)

How long after its release a take may still be running before it is dropped, by its own deadline or by the next press: the live recognizer's longest wait, then 30 s for the shaping, the insert and the store with room to spare, the margin it had when it also covered a 20 s writer.

### D23. Lock start leaves finishing take running

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.LockStart.start)

The locked take starts; a take still finishing carries on in the background.

### D24. Lock first tap take is cancelled silently

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.LockStart.replaceTapTake)

The lock's own first tap started a take that is still finishing: it is discarded silently, with nothing saved (D83), and the locked take starts.

### D25. Pause lets the take in flight finish

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.isPaused)

Pause Listening: hotkey downs are ignored, a take in flight still finishes, and the ready microphone closes.

### D26. Lab mode turns pasting off

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.pastes)

Whether a take's text goes into the focused field. Off only in Awaaz Dev's lab, to run it beside another dictation app on the same shortcut without pasting twice: the take is still heard, shown and stored.

### D27. Released takes finish in the background

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.sessions)

Every take not yet stored or cancelled: the current one, and released takes a new press left finishing in the background.

### D28. Takes queue on three lines at press

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator captureLine, insertLine), `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine turns, RecognizerLine.join())

The ends of the lines of takes waiting for the microphone, the live recognizer and the insertion point; a new take joins each at its press.

### D29. Undo Last Take rules

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.undoLastTake)

Removes the last paste when it is provably still there, and shows how that went as a pill. Never while a take is still on its way to its field, which the pill says (D78). Done, or refused by the field, the receipt is spent. While a notice of learned words shows for the newest paste, the press is the notice's.

### D30. A take started meanwhile owns the insertion point

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.pasteAgain)

A take may have started while the focus came back; it owns the insertion point.

### D31. Paste again pill yields to a new take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator paste again)

A take that started while the focus came back owns the pill.

### D32. A carried take joins the next take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyEvent)

A carried take waits through a new one, which joins it at its insert.

### D33. Double tap first take makes way

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.lockDown)

A double tap: the take records hands-free until the next press. The first tap's own take, released a moment ago, is still finishing and makes way.

### D34. Locked take pauses the carry

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator lock)

The first tap's take was dropped, which let a carry go on; the locked take joins it.

### D35. Next press drops a stuck take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyDown)

A take that never ended after its release would block every take after it in line: it is discarded, with nothing saved (D83), and this press starts afresh.

### D36. Each take takes the vocabulary at its press

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator session start)

The vocabulary can change between takes, so each press hands the recognizer the words as they are then.

### D37. Secure fields never rewrite

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.mode)

Raw while the raw mode shortcut is held, rewrite over a selection, otherwise dictate. A secure field never rewrites, so its selection never reaches the writer or the history.

### D38. Failures shown after tasks stop

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.show(_:), TakeCoordinator.fail(_:_:))

Mirrors the take's step into the preview and the menu bar. A failure is shown by `fail` once the take's tasks are stopped, not here.

### D39. Idle preview left to its own hold

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.drop(_:))

Escape hides at once. Nothing heard and a stored take leave the preview to its own hold, which hides it after the brand time.

### D40. Finalizing keeps the volatile tail

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.show(_:))

The volatile tail stays on screen and firms; the final transcript follows.

### D42. Steps of a cancelled take are dropped

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finish(_:))

The take may have been cancelled meanwhile, as a lock does right after cancelling its first tap's take: the steps left are dropped.

### D44. Terminal states hide their own panel

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finish(_:))

A terminal state keeps the panel for its hold and hides it itself; a take finishing in the background has no panel.

### D45. Nothing heard and a stored take end alike

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.rest(_:))

A take in which nothing was heard, one its commands left empty, and a stored take end here, with nothing left to cancel.

### D46. Recognizer gets every buffer from first

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator capture task)

The live recognizer gets every buffer from the first: the stream holds them while it starts, which waits for the take before to finish with it.

### D47. Drain capture before storing

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.stopCapture)

Drain what the tap already handed over, so the recognizer sees every buffer and the recording is closed before the store needs it.

### D48. Await into a local before writing session

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.finishRecognition)

Read before anyone sees the text, while the next take still waits its turn. Awaited into a local first: a write such as `sessions[id]?.flag = await ...` held the session's entry open, when sessions were structs in a dictionary, across the await, and an update landing meanwhile was then written over with a stale copy whose heard words were already freed, a crash when the take ends.

### D49. Takes insert in the order said

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

Pastes the take's text once every take started before it has inserted, so takes land in the order they were said.

### D50. A take joins the carried take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

A take said while another was carried joins it: both go where this one lands, the carried words first. It joins only once its field has been read and it still runs, so a take Escape cancels during that read leaves the carry running, as Escape at any earlier point does (ADR 0005 D254).

### D51. Paste by hand ends the carry card

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator carry end)

A paste by hand put the words where the person wanted them; the card goes.

### D52. Resumed carry shows its caption again

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.end(take:cancelling:))

The pill moved on to the take said over the carry; it says so again.

### D53. Drop rechecks currency after its await

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.drop)

The check above awaited; a click made or a take carried since then has the last word. Nothing below awaits, so the answer holds through the paste.

### D54. Live text stored when the final pass differs

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.liveText)

What the live recognizer last showed, kept when the whole-take pass heard the take otherwise: the preview showed these words, with the dictionary put back, and the paste came from `raw`. Nil when the two agree or nothing was shown live.

### D55. Stored only if not cancelled during save

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator store)

The take may have been cancelled while the save ran (a stuck take dropped).

### D56. Cancel never touches the preview or newer takes

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.end(take:cancelling:))

Stops whatever the take has running and forgets it, letting every take waiting behind it through. Never touches the preview: a failure is shown after this, and Escape hides the panel itself. The microphone and the live recognizer are stopped only if the take still holds them, never under a newer take.

### D57. Each take has its own release deadline

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.stopCapture(take:))

Drops the take if it is still running `releaseDeadline` after its release, with a caption saying so, and lets the next take have the microphone and the recognizer. A take once stayed on Writing for six minutes behind a model compile (2026-10-20) and was dropped only when the next press found it; now it ends on its own.

### D58. When takes past keeping are pruned

Where: `Sources/Awaaz/Take/TakePruner.swift` (TakePruner)

Keep takes for, applied: deletes the takes, and their audio, that started before the setting's window, at launch once the store is open, when the setting changes, after every stored take, and once more when the oldest kept take comes due. Never while a take is in flight; the take's own store runs it again once it lands. The dictionary, what it learned and the profiles are never touched. The same pass drops the pending fixes too old to count as evidence, whatever the setting, so they do not pile up for good. Don't keep leaves the take this launch stored last, so Copy Last Take, Paste again and Fix a word still have it, and deletes it when the next take is stored, at quit, or at the next launch, whichever comes first.

### D59. Prune wake waits at least 60 seconds

Where: `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.leastWait)

The shortest wait for a take coming due, so a clock that moved never spins.

### D60. Commands-only take counts as nothing heard

Where: `Sources/AwaazCore/TakeState.swift` (TakeState.shaped(_:))

Spoken commands can leave nothing, "scratch that" on its own: like nothing heard.

### D61. Take during focus return keeps pill

Where: `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.aTakeStartedWhileTheFocusReturnedKeepsThePill)

A press while the focus was coming back: the copy still happens, the pill stays the new take's.

### D62. A take never waits on engine forever

Where: `Tests/AwaazTests/TakeDeadlineTests.swift` (TakeDeadlineTests)

A take never waits for the engine without end: one pressed while the models load is refused and says so, one whose live finish never comes fails at the live limit, and one still running long after its release is dropped by its own deadline. Each leaves the next press free.

### D63. Quiet tap finish is abandoned

Where: `Tests/AwaazTests/TakeDeadlineTests.swift` (TakeDeadlineTests.aPressRightAfterAQuietTapWithASlowFinishRecords)

A quiet tap ends with nothing heard once its slow finish passes the quiet budget. The next press must neither start over that finish nor wait for it: the finish is abandoned.

### D65. Next take waits for cancel

Where: `Tests/AwaazTests/TakeDeadlineTests.swift` (TakeDeadlineTests.aPressRightAfterAQuietTapWaitsForTheCancel)

The abandoned finish returns as soon as its cancel begins, while the engine still holds the session it is putting away. The next take waits for the cancel, not the finish: let through on the finish, its start met the open session and failed as Recognition failed.

### D66. Takes and remote requests share one recognizer line

Where: `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.RecognizerHolder)

The recognizers allow one session at a time, so a request from another app (`awaaz transcribe`) joins the same recognizer line a take joins, and `RecognizerLine` keeps who holds the recognizer: any take holds it while the take coordinator has one in `sessions`, which the coordinator tells the line through `takesHold`, else a remote request still hearing in the line's `remote`, else nobody; a cancelled request hands it over at once and is put away like an ended take (D75). A meeting's piece holds no session and never holds the recognizer (D71). The holder is worked out from those two, which are observable, so a meeting can wait for it to be nobody without polling (ADR 0017 D16). A remote request or a piece that arrives while anyone holds it is answered busy at once; neither queues behind a take. A remote request is also answered busy while a meeting ends or a cancelled request is still being put away (D75).

### D67. A press takes the recognizer back from a remote request

Where: `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.handOverRemote())

The person holding the key must never get a failed take because of an outside request. A press cancels the remote request, which is answered cancelled at once (D75), and the take goes ahead at once: its capture starts on the press and its recognizer start waits on the line for the request to put its session away, as it waits for an earlier take (D17 of ADR 0002). The recognizer line (`RecognizerLine.handOverRemote`) logs how long the request took to give the recognizer back. A press cancels the same task a client's cancel does, and on a 265 s file that cancel left the app idle 27 to 82 ms later (D179 of ADR 0002, 2026-11-29).

### D68. A remote request releases the line only after its cancel ends

Where: `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.feed)

A cancel that reaches the recognizer after the line moves on lands on the take that started next and kills it. The cancel that a press starts during the finish is awaited before the request lets the line go.

### D69. A remote request hears at most two hours of audio

Where: `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.longest)

The recognizer keeps every sample of a take for its whole-take pass, and the buffers fed ahead of the live engine wait in its queue (D179 of ADR 0002), so a file costs the app about 128 KB of memory per second of audio while it is heard: about 920 MB for two hours, and gigabytes for a day-long file that a hotkey take never reaches. A file whose length says it is longer is answered `tooLong` before the recognizer starts, and one whose length was wrong stops with `tooLong` when the audio fed passes the limit.

### D70. A remote request decodes its file as it feeds it

Where: `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.decode)

The file is read and converted a tenth of a second at a time and each block fed at once, with a cancel check before each block, so the request never holds the decoded file and a press during the decode takes the recognizer back within one block, as D67 promises. Decoding the whole file first held it all in memory and kept a press waiting until the last block was read. A block that fails to read or convert cancels the recognizer and ends the request as unsupported audio; so does a file with frames that yields no samples, where the old sample collector returned an empty array and the request finished with no text.

### D71. A meeting piece waits for the recognizer line and never holds it

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.pieces), `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.hear(piece:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aRemoteRequestGoesAheadWhileAPieceIsHeard)

The meeting hears each piece through `RecognizerLine`, which owns the recognizer line and which the take coordinator holds. A piece is refused busy while a take or a remote request holds the recognizer; otherwise it waits until the recognizer has put away every take that left `sessions` (D74), and then runs without joining the line, so nothing waits behind it. A take or a remote request that starts while a piece is in the engine starts at once: its streaming session runs beside the piece, and only its whole-take runs wait for the piece's one run (ADR 0002 D191). With no piece engine (the English models absent) a piece is answered `.preparing` and stays queued.

### D72. A press never waits for a meeting piece

Where: `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.hear(piece:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aPressMidPieceStartsTheTakeAtOnceAndKeepsThePiece)

Dictation comes first. A press used to cancel the piece in the engine, start the take's session only when that run ended, and hear the piece again after the take. The run cannot be cut short, so the cancel saved nothing and the second hearing cost a whole run. Now the press starts the take at once, the piece's run ends beside it, and its words are kept. Only the take's whole-take pass waits, for at most the rest of that one run (about 210 ms for a 15 s window, ADR 0002 D180), and the meeting's next piece waits for the take to end (D66). The test holds a piece in a stand-in engine, presses, and expects the take's session to start with the piece still held, then the engine to see the take, the held piece and the next piece, with the take's text its own.

### D73. A take tells the meeting when dictation begins and ends

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Dictation, TakeCoordinator.dictating)

A take reports its press instant when it begins and the moment its capture stops when it ends, through one callback the meeting sets while it records and clears at its end. The meeting turns them into host time to cut the dictation out of the You track (ADR 0017 D15). The end is reported after the capture stops, not at the release, so the release tail the take still records is skipped too.

### D74. An ended take has as long to be put away as a take has to end

Where: `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.PutAway, RecognizerLine.putAways, RecognizerLine.puttingAway(_:of:until:), RecognizerLine.allPutAway(), RecognizerLine.hear(piece:), RecognizerLine.PieceOutcome), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.hearPhrases(_:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aStopEndsWhenTheLastTakeIsNeverPutAway, MeetingCoordinatorTests.phrasesWaitOutAStuckRecognizerAndAreHeardOnceItComesBack, MeetingCoordinatorTests.aQuitWhileAPhraseWaitsForAPutAwayNeverReachesTheEngine)

A take leaves `sessions` before the recognizer has put its session away (the cancel, or the finish it waits for, ADR 0002 D20, D25 and D27), and the recognizer refuses a piece while that session is open, so a meeting piece waits for the put-away. A put-away can fail to end when the recognizer itself is stuck, and a piece waiting on it held the meeting's hearing loop, which Stop waits on (ADR 0017 D13), so Stop never ended. So `RecognizerLine` tracks each ended take until the recognizer has put it away, and gives it `releaseDeadline`, the time a take has to end after its release (D57). Past that it logs the take as not put away and the recognizer as stuck, and a piece is answered `.stuck` at once instead of waiting. The meeting treats `.stuck` as no engine to hear with (ADR 0017 D16): its phrases wait for the next audio or the end, so nothing is lost if the recognizer comes back, up to the held-audio limit (ADR 0017 D2), and at the end what is left is dropped and logged with its seconds (ADR 0017 D13). A piece whose wait is cancelled (Quit cancels the meeting's hearing, ADR 0017 D14) is answered busy and never reaches the recognizer, since the put-away it waited for may still run. A put-away that ends after all is logged, and pieces are heard again. The bound is not a guess at how long a put-away takes: it is the limit the app already holds a take to, the stuck take is named in the log, and every second the meeting could not hear is counted. A remote request that is cancelled is put away under the same deadline (D75), and past it a take or request waiting for the recognizer is refused as stuck too (D76).

### D75. A meeting's end goes ahead of a remote request

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hear(audio:locale:shaped:updates:)), `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.endingMeeting(_:), RecognizerLine.meetingsEnding, RecognizerLine.remotesPuttingAway, RecognizerLine.acceptsRemoteRequest, RecognizerLine.RemoteRequest, RecognizerLine.hear(audio:locale:vocabulary:updates:), RecognizerLine.handOverRemote()), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.stop(), MeetingCoordinator.drainAtQuit()), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aStopTakesTheRecognizerBackFromALongRemoteRequest, MeetingCoordinatorTests.aStopEndsWhenTheRemoteRequestItStopsIsNeverPutAway), `Tests/AwaazTests/RemoteTakeTests.swift` (HotkeyTakeTests.aCancelledRemoteRequestIsAnsweredWhileItsRecognizerIsStuck, HotkeyTakeTests.aRequestCancelledInLineNeverTouchesItsFile, HotkeyTakeTests.aRequestWhileACancelledOneIsPutAwayIsBusy), `Sources/Awaaz/App/AppHearing.swift` (AppHearing.status())

A meeting's phrases wait while a remote request holds the recognizer (D66, ADR 0017 D16), and Stop waits for those phrases (ADR 0017 D13), so a long file held Stop for as long as the file took, and a request whose recognizer never came back held Stop for good. The person who clicks Stop expects the meeting to end; a script can wait and ask again (ADR 0015 D13). So from Stop, or the drain at Quit (ADR 0017 D14), until the meeting's last phrase is heard, the meeting goes ahead of remote requests the way a press does (D67): a request that holds the recognizer is cancelled, and a new one is answered busy. A take still goes ahead of the meeting (D72). A cancelled request, whoever cancelled it (a press, a meeting's end or its client), stops holding the recognizer and is answered `cancelled` at once, and the recognizer's put-away of its session is tracked like an ended take's, with the same deadline (D74): the meeting's last phrases wait for it at most that long, and past it they are dropped and logged as with a stuck take. Until that put-away ends a new remote request is answered busy, and `awaaz status` says busy (`acceptsRemoteRequest` decides both), since the new request would otherwise wait behind it on the line with no answer; holding the recognizer is a separate question, so a meeting's piece still goes ahead under the deadline. Before this the client heard nothing until the recognizer had put its request away, so a stuck recognizer left it waiting with no answer. The request's work hears its own copy of the file descriptor and closes it when it ends, since the server closes the client's as soon as the request is answered and the number can then name another file. A request cancelled while it waits in line (behind a take still being put away) skips its file when its turn comes: the copy shares the client's file offset, and the client was already told it was cancelled. A copy that fails for any reason but a bad descriptor (almost always the app out of descriptors) is the app's fault, so it is answered `internal` and logged, not `fileUnreadable`. The request's turn on the line still ends only when the put-away does (D68), so a later take or request waits for it, and once the put-away is past its deadline they are refused as stuck instead (D76).

### D76. A turn waits on a stuck recognizer no longer than its put-away deadline

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startRecognition(vocabulary:take:), TakeCoordinator.hear(audio:locale:shaped:updates:), TakeCoordinator.caption(for:)), `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.recognizerFree(after:), RecognizerLine.recognizerStuck, RecognizerLine.hear(audio:locale:vocabulary:updates:), RecognizerLine.turnsWaitingForRecognizer), `Sources/AwaazCore/TakeFailure.swift` (TakeFailure.recognizerStuck), `Sources/AwaazRemote/Event.swift` (TranscribeFailure.stuck), `Sources/AwaazCommand/Outcome.swift` (Outcome.init(_:), Outcome.message(_:locale:)), `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.statusLine), `Tests/AwaazTests/StuckRecognizerTests.swift` (HotkeyTakeTests.aTakeWhileTheRecognizerIsStuckSaysSoAtOnce, HotkeyTakeTests.aTakeWaitingOnATurnThatGetsStuckSaysSo, HotkeyTakeTests.aRequestWhileTheRecognizerIsStuckIsAnsweredAtOnce, HotkeyTakeTests.aRequestCancelledInLineKeepsItsPlaceBehindAPutAway, HotkeyTakeTests.aRequestInLineWhenTheRecognizerGetsStuckIsToldSo)

The recognizer line (D13, D16) gives the recognizer to one turn at a time: each take and remote request waits for the turn before it to end, and a turn ends only once the recognizer has put its session away. When a put-away never returned, the turn behind it waited for good, and so did every turn behind that. A take waited until its live limit (ADR 0002 D23) and failed with "Recognition failed. Try again", its own put-away then waited on the stuck one and was logged stuck too, a remote request waited with no answer at all, and nothing told the person that only reopening Awaaz would help. `RecognizerLine` already knows when the recognizer is stuck: a put-away past its deadline (D74). So every wait for an earlier turn goes through one function, `recognizerFree(after:)`, which returns when the earlier turn ends or when the recognizer is stuck, whichever comes first, and a turn that finds it stuck never reaches the recognizer. A take fails at once with `recognizerStuck`, whose caption tells the person to quit and reopen Awaaz; a remote request is answered `stuck`; meeting pieces are already answered `.stuck` (D74); and the menu's status line says the speech engine is stuck for as long as it is. A turn let go this way ends its own turn at once, and the turn behind it finds the recognizer still stuck and is refused the same way, so no turn reaches the recognizer while a stuck put-away holds it. The wait runs in a task of its own, so cancelling the turn that waits does not end it: a request cancelled in line keeps its place until the turn ahead ends (D68, D75). When the wait ended with the cancel, the cancelled request ended its turn at once, and a press that cancelled it started its own take while the take ahead was still being put away, two sessions on one recognizer. When the put-away ends after all (D74) the recognizer is no longer stuck, and the next turn is heard. This adds no timeout: a turn waits as long as the turn before it is within the limits the app already holds it to (D57, D74), and no longer. The recognizer cannot be made to give a stuck session back, and loading a second copy of the models beside the stuck one would double their memory, so the fix the person is told is to reopen the app.

### D77. A remote request has as long past its audio's length as a take has past its release

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hear(audio:locale:shaped:updates:)), `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine.hear(audio:locale:vocabulary:updates:), RecognizerLine.handOverRemote(answering:)), `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.hear(audio:with:locale:vocabulary:longest:began:updates:)), `Tests/AwaazTests/RemoteTakeTests.swift` (HotkeyTakeTests.aRequestWhoseRecognizerNeverFinishesIsAnswered, HotkeyTakeTests.aLongFileFinishingPastTheTakesMarginIsHeard, HotkeyTakeTests.aRequestThatWaitedInLineHasItsWholeMarginOnceHeard)

A remote request ended only when its hearing did, or when a press or a meeting's end cancelled it (D67, D75). When the recognizer never finished hearing the file and nobody cancelled it, the client waited for good, and every meeting phrase was answered busy behind it, since the request held the recognizer (D66). A take already has a rule for this: once released it has `releaseDeadline` to end, and past it it is dropped as stuck (D57). A file is heard faster than it plays (a 14-minute file of made-up speech was heard with the real models in 77 s, about 11 times faster than it plays, on an Apple M5 at lowered priority), so the request's release comes no later than the audio's own length after it starts hearing, and a healthy file is never called stuck; the request so gets that length plus the same `releaseDeadline`, counted from when it has the recognizer and has opened its file, the first moment the length is known. Past it the request is cancelled the way a press cancels it (D67), and its client is answered `stuck` at once (D76). Its put-away then has the same deadline as any (D74): if the recognizer gives the session back, the next take or request is heard, and if it does not, the recognizer is stuck and every later turn says so (D76). No new timeout is added: the length bound is the one the file already has (D69 caps it at two hours), and the margin past it is the take's. A request whose hearing ends stops holding the recognizer in the same step as it is answered, so a deadline that wakes in that moment finds it no longer holding the recognizer and does nothing, instead of logging a request that ended as one that did not. The request so lets go of the recognizer before its caller shapes the text and returns, and a new request can be accepted in that gap, which is safe because the recognizer is already free and the turn already ended.

### D78. A take blocks Undo Last Take only until its text lands

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.undoLastTake), `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.undoWaitsCaption), `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.undoPressedAsThePasteLandsUndoesIt, TakeCoordinatorLearningTests.undoPressedWhileATakeIsOnItsWaySaysSoAndKeepsTheText), `Tests/AwaazTests/TakeFakes.swift` (PasteLog.afterNextPaste(_:))

Undo Last Take used to wait until no take was open at all, and said nothing when it would not act. A take is pasted, and its receipt kept, before it is saved to the history, so a press in the moments after the text landed was dropped with only a log line: the person saw their text land, pressed undo, and nothing happened, while the receipt stayed for a later press. For the person a take is done once its text has landed; saving it changes nothing on screen. So only a take still on its way to its field blocks undo: one being recorded, heard, written or pasted (armed through inserting). A take being saved, or ending, does not, and the press undoes its paste at once. A take still on its way does block it: undo selects and deletes text through the Accessibility API while a paste posts Command-V into the same field, and a press then may mean the take on screen or the one about to land, so the press is refused rather than guessed. It is never silent: the pill says "Not undone. A take is still running.", and the receipt is kept, since nothing was tried, so a press once the text lands works. That pill replaces the running take's own until the take's next step (a word heard, the release, the paste); in a hands-free take with nothing said for the pill's 3 seconds, the pill leaves until the next word. Holding the press until the take lands was rejected: a hands-free take can run for minutes, and the press would act long after it was made.

### D79. A session groups its runs and ends in one place

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.CaptureRun, TakeCoordinator.RecognitionRun, TakeCoordinator.Session.jobs, TakeCoordinator.end(take:cancelling:))

A take's capture and recognition each have several tasks and flags that live and end together, and they were loose fields on the session beside everything else. `CaptureRun` and `RecognitionRun` hold them, and `Session.jobs` holds the tasks the session starts for itself: the lock limit, the deadline and the two reads. A take ended through two functions, one for a cancel and one for a finish, that repeated the same teardown in a different order, so a new task had to be added to both by hand. `end(take:cancelling:)` is the one teardown. Both ways stop the lock limit and the deadline, close the live channel, put the recognizer away (0002 D25, D27), forget the session, resume a carry and let learning show a notice. Both then wait for the microphone and the recognizer before they let every turn through and remove the audio file. Only a cancel stops the capture and recognition tasks and logs it; a finish also lets the insert turn through and removes the file at once. `Session.jobs` holds each of its tasks under a `Job`, and either way of ending cancels them all: the lock limit, the deadline and the two reads (0006 D49). The capture task, the recognition task and the microphone opening live in `CaptureRun` and `RecognitionRun` and are cancelled by hand, on a cancel only. A `Session` is a class, so a task that outlives its take still holds it: `isOver` says that the take ended, and every step after a wait checks it.

### D80. The recognizer line has one owner, apart from the take pipeline

Where: `Sources/Awaaz/Take/RecognizerLine.swift` (RecognizerLine), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.line, TakeCoordinator.hear(audio:locale:shaped:updates:)), `Sources/Awaaz/Take/Turn.swift` (Turn)

Takes, other apps' requests and meeting pieces share one recognizer (D66), and the code that hands it between them lived in TakeCoordinator beside the take pipeline, so meetings and remote requests reached into the take coordinator for it. `RecognizerLine` owns who holds the recognizer, the turns waiting for it, putting it away and noticing it is stuck (D74, D76), remote requests (D75, D77) and meeting pieces (D71, D72). The take coordinator creates one line from its parts and tells it when takes hold the recognizer; meetings, the remote door and the menu use that same line. A remote request's text is still shaped by the coordinator, which owns cleanup (0008 D141), after the line has heard it.

### D81. A take whose microphones are gone ends as if released

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.captureChanged, TakeCoordinator.Session.lapse), `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.delivered), `Tests/AwaazTests/MicrophoneLossTakeTests.swift`

When no microphone is left to carry a take on (0003 D225), the capture's stream ends by itself. That was a failure of the take and cancelled it, whatever had been said and even after the release. Now, with audio heard, the capture's end does what the release does, so the words are transcribed, pasted and stored, a hands-free take's lock ends and other audio comes back, and after the release it changes nothing, since the take is already ending. Only a take that heard nothing at all still fails.

The person did not end the take, so the pill says that the microphone went away and what became of the words, and does not claim them all when some went unheard (D82). Such a take with no text field in front is copied and not carried to the next click: the carry's card would take the place of that message.

The capture tells its end the moment it comes. The coordinator used to find out when the take's audio had been read to its end, which waits for the recognizer: while that was still busy with the take before, a key typed after the loss cancelled a take whose microphone was already gone.

### D82. The pill says when words were not heard

Where: `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.Lapse, PreviewPhase.delivered, PreviewPhase.unheard), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.lapse, TakeCoordinator.releaseCapture), `Tests/AwaazTests/PreviewPhaseTests.swift`, `Tests/AwaazTests/MicrophoneLossTakeTests.swift`

A take that no microphone heard for half a second or more (0003 D235) used to end on Inserted, as if everything said were there. It now ends saying that some words were not heard and what became of the rest, for as long as an error shows. It is said at the end and not while it happens: the gap is at most a few seconds after a loss (0003 D234), and the pill already names the new microphone. Like a take that ended by itself (D81), it is copied and not carried to the next click, since the carry's card would take the place of the message.

A take can both end by itself and have missed words, so a `Lapse` holds the two apart, and the text for both says that the microphone went away and that what was heard is inserted. The pill has one line, too short for both sentences in full. With no words at all, only a take that ended by itself blames a microphone that went away: one that fell silent, after a change of its rate or between two microphones, is called silent, and a take that missed nothing just heard nothing.

### D83. A take cancelled after words were heard is saved, never pasted

Where: `Sources/AwaazCore/TakeState.swift` (TakeState.isCancelled, TakeState.escape()), `Sources/AwaazStore/TakeRecord.swift` (TakeRecord.cancelled), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.escape(), TakeCoordinator.letGo(of:), TakeCoordinator.drop(_:), TakeCoordinator.insertIsOver(take:)), `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.isCancelled), `Sources/Awaaz/History/CancelledLabel.swift` (CancelledLabel), `Tests/AwaazCoreTests/TakeStateTests.swift` (TakeStateTests.escapeWhileSpeakingHearsTheTakeOutAndStoresItUnpasted), `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.escapeDuringAHeldTakeKeepsItUnpasted, HotkeyTakeTests.escapeHidesThePillBeforeTheTakeIsSaved, HotkeyTakeTests.anotherKeyMidSentenceKeepsTheTakeUnpasted, HotkeyTakeTests.escapeOverSilenceStoresNothing), `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.aCancelledTakeIsNoMissUntilItIsPastedAgain), `Tests/AwaazE2ETests/HotkeyTests.swift` (Hotkey.storedCancelledTake(_:), Hotkey.waitForWords(_:))

Escape used to throw the take away: nothing was pasted, and nothing was in Takes either, so a sentence cancelled by mistake was lost. Escape now means only "do not paste this". The recording stops as at a release, the recognizer hears the take out, and the take is shaped and saved with its sound, by the same steps as any other take, except that it never reaches the insert. Saving the live words at the moment of Escape instead was rejected: they trail the voice, so the last words would be missing.

The pill goes at once and the take finishes in the background, as a released take does when a new press comes, so the next press does not wait for the person to see it end. It no longer blocks Undo Last Take, since it will not paste (D78). Its press and screen reads stop at Escape as before (ADR 0006 D49), so a take cancelled before those reads end is saved without what they would have found. Escape after the release, while the take is being written or its field is read, keeps it the same way. Escape once the text has landed changes nothing.

Another key pressed with the hotkey's modifiers (ADR 0004 D35) follows the same rule, since it also ends a take in the middle of a sentence. In both cases the take is saved only when words were already heard. A shortcut such as Command C ends its take before any word, so shortcuts do not fill Takes. The two cancels Awaaz makes itself, the first tap of a lock (D24) and a take that never ended (D35), drop it and save nothing.

Takes, Today and its day trace call such a take Cancelled. It is not counted as a take that did not land and has no warning color, because the person chose it. Copy, Fix a word and Paste again work on it, and Paste again gives it a receipt, after which it is a pasted take like any other. The first take that onboarding waits for is one that was not cancelled.
