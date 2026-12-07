# ADR 0017: Meetings

Status: accepted.

Context: Recording a call as text: the `AwaazMeetings` library (the piece queue and the line merger) and the app's `MeetingCoordinator`, which runs a meeting from its two tracks to stored lines. The tracks and the pause cutter are in ADR 0003 D193 to D206, hearing a piece in ADR 0002 D181 to D184, sharing the recognizer with takes in ADR 0001 D66 and D71 to D73, and the stored meeting in ADR 0007 D102 to D109. No meeting audio is ever stored: pieces live in memory until they are heard. Each decision below carries a pointer, `ADR 0017 Dn`, beside the code it governs.

## Decisions

### D1. One queue holds both tracks' pieces in start order

Where: `Sources/AwaazMeetings/PieceQueue.swift` (PieceQueue)

There is one recognizer and dictation comes first, so pieces from the call and from the microphone wait in one queue and are heard oldest start first, whichever track they came from. Hearing them in the order they were said keeps the transcript filling in from the top, and lets the merger settle a You line as soon as every call piece that could be its source has been heard.

### D2. Past five minutes of audio the oldest pieces are dropped

Where: `Sources/AwaazMeetings/PieceQueue.swift` (PieceQueue.limit)

The queue holds at most 300 s of audio, about 19 MB of 16 kHz floats. It only grows when the recognizer falls behind: a long dictation, a long remote request, or the English engine still loading. Past the limit the oldest pieces are dropped unheard and the coordinator logs the seconds lost, rather than holding a call's audio in memory without bound. Dropping the oldest keeps the newest, which the person is most likely to want while the call goes on.

### D3. A piece a press took back is heard next

Where: `Sources/AwaazMeetings/PieceQueue.swift` (PieceQueue.putBack(_:))

A press cancels the piece in the engine (ADR 0001 D72). That piece goes back to the front of the queue, not to its start place, so it is heard first once the take is done and no line is lost or put out of order.

### D4. A You line that is the call's echo is dropped, on speakers only

Where: `Sources/AwaazMeetings/LineMerger.swift` (LineMerger), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.line(from:of:))

On the Mac's speakers the microphone hears the call too, so the You track would repeat what the other side said. A You line heard while the output plays to speakers (ADR 0003 D105) is held until every call line that could be its source is known, then dropped when it is echo (D5). On headphones nothing is held or dropped: a person can say the same words as the call, and only the speakers make an echo. The route is read when the line is heard, so a switch mid-call takes effect from the next line.

### D5. Echo is most of the words, said in the same span, more quietly

Where: `Sources/AwaazMeetings/LineMerger.swift` (LineMerger.echoOverlap, LineMerger.isEcho(_:of:)), `Tests/AwaazMeetingsTests/LineMergerTests.swift` (LineMergerTests.echoFixtures)

A You line is echo when at least 60% of its words (lowercased, matched once each) are words a call line said within D6's slack of it, and its level is below the loudest of those call lines. The fixtures set the share: an exact echo, one misheard in two of eleven words, one cut at a piece edge and one emitted late are dropped; a reply that repeats four of six call words but louder, a person talking over the call at 5 of 12 words, the same words 30 s later and anything on headphones are kept. A reverberant room that turns half the words to others (7 of 13) is kept and stays a known limit: lowering the share to catch it would drop real replies that quote the call. The level test keeps a person who repeats the call's words louder than its echo would be.

### D6. One second of slack between the tracks

Where: `Sources/AwaazMeetings/LineMerger.swift` (LineMerger.slack)

The two tracks are cut apart, so the same words land in pieces that start and end at different times, and the engine's word times are emission times that run late (ADR 0002 D182). Call words up to 1 s before or after a You line count toward its share, and a held You line waits until the call has been heard 1 s past its end.

### D7. The merger keeps two minutes of call lines

Where: `Sources/AwaazMeetings/LineMerger.swift` (LineMerger.kept)

Only call lines near a You line can make it echo, so call lines that ended more than 120 s before the newest are let go, which keeps an hour-long call's merger small. Two minutes covers the queue falling well behind on the You side without losing a source.

### D8. A line is shaped like a take, without snippets

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.shapedLine(_:dictionary:meeting:))

A line goes through `Shaper.shapedLine` with the person's dictionary and replacements, the ones dictation uses, so names come out the same in both, and with the meeting's names and call window words (D25) where a take has its front window's. Snippets are left out: a trigger said on a call is a word, not a request to paste text. The dictionary applies only where it does for takes (English).

### D9. One meeting at a time, and nothing runs between them

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.nothingRunsBeforeOrAfterAMeeting)

A meeting is started for one call app and runs both tracks, the mic-use watch, the hearing loop and the cutters only while it records. When none records, no track is open, nothing watches the call app and no sleep or task is pending, so the app stays idle between calls (ADR 0012 D62). The call watch's listener on the HAL (D36) is the one thing that waits between calls, and it wakes only on the HAL's own events. All of a meeting's live state is one value, set at start and cleared at stop, so no part can outlive it.

### D10. The meeting ends once the call app has left the microphone and the call has been quiet for 15 s

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.endGrace, MeetingCoordinator.callApp(isUsingMicrophone:), MeetingCoordinator.received(_:from:)), `Sources/AwaazAudio/PauseCutter.swift` (PauseCutter.lastSpeech), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aMutedCallThatKeepsTalkingNeverEnds, MeetingCoordinatorTests.callSpeechInsideTheGraceStartsItOver)

When the call app stops using the microphone, one cancellable sleep on the coordinator's clock starts; if the app takes the microphone back first, the sleep is cancelled and the meeting goes on. Speech on the call track while the sleep runs starts it over, so the meeting ends only once the app has left the microphone and the call has been quiet for the whole 15 s. A call app may let the microphone go while the person is muted (whether Meet in a Chromium browser does is unchecked), and ending on the microphone alone would lose the rest of a call the others are still talking in. When the person leaves the call and the call app goes quiet, the meeting still ends about 15 s after the last thing said. Fifteen seconds covers a call app that drops the microphone to switch devices or rejoin. Speech is the cutter's own judgment, a bucket it judges a voice (ADR 0003 D193) and at least `AudioLevel.speechFloor` (ADR 0003 D199), so silence, quiet room noise and a murmur do not hold a meeting open. Anything louder the call app plays does, such as a video in another tab of the browser a call ran in, since the call track hears the whole app; Stop ends it. The cutter reports speech with its progress, at most once per second of audio (D11), so the end can come up to a second early and costs no timer; each report while the sleep runs cancels it and starts a fresh one. A muted call in which nobody speaks for 15 s still ends. It is never a timer or a loop, so a meeting that is not ending schedules nothing.

### D11. A cutter reports progress at least every second of audio

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.progressStep)

A held You line (D4) settles when the call track has been cut past it. The call cutter reports how far it has settled with its pieces, and also on its own once it has moved a second since the last report, so a silent call side still lets You lines through. The same step paces the reports of speech the meeting's end waits on (D10). The report rides on the audio as it arrives, so it costs no timer.

### D12. The store is held only once unfinished meetings are marked

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.store)

Marking meetings interrupted at launch (ADR 0007 D107) cannot tell a meeting recording now from one a crash left, so the coordinator takes the store only after the marking is done, and a meeting cannot start before it.

### D13. Stop drains the tracks before the meeting ends

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.stop(), MeetingCoordinator.hearPieces(_:), MeetingCoordinator.lose(_:of:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aStopWhileTheEngineLoadsWaitsForItAndHearsEveryPiece)

Stop ends both tracks first, so each cutter gives its last open piece, then waits for every piece queued to be heard and stored and the merger to settle its held lines, and only then saves the end. Speaker work runs independently of the drain and has a five-second deadline (ADR 0016 D16). The hearing loop ends only once both tracks have ended, which each cutter's task reports after its last piece is queued, and the queue is empty. A press during the drain still wins the recognizer; the drain waits for it. An engine still loading at the end is waited for (D16); only when the engine is not loaded and no load runs are the pieces left dropped, logged as an error with their count and seconds. Until 2026-12-04 the loop ended as soon as the tracks had, so a Stop while the engine loaded ended the meeting at once and dropped every piece still queued.

### D14. Quit ends the meeting at once, keeps what was heard and marks it interrupted

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.endAtQuit())

The app has no time to hear the queue or sort the voices at quit, so the coordinator cancels the meeting's tasks, writes the lines the merger still holds and marks the meeting interrupted with its end, synchronously, and logs the seconds left unheard. Its call lines stay unsorted (ADR 0016 D18), and interrupted says so: ready would claim its speakers are settled. During sorting, Quit closes the worker's result stream and stops the coordinator from starting a new completion write. If the assignment transaction is already underway, its atomic commit can leave the meeting ready with all assignments. Otherwise the meeting stays sorting and launch recovery marks it interrupted with the saved lines (ADR 0016 D16, ADR 0007 D107).

### D15. The You track skips the span a dictation key is held

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.dictation(_:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.dictationMidCallNeverReachesTheTranscript)

What a person dictates mid-call is for the app they are typing into, not the transcript. When a take begins, the You cutter skips from the press, turned into host time, until the take's capture stops (ADR 0003 D197). Takes that overlap are counted, so the skip ends with the last. The take still pastes as usual.

### D16. Pieces wait for a free recognizer by watching who holds it

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.hearPieces(_:), MeetingCoordinator.recognizerFree())

A piece refused as busy, or taken back by a press, goes back to the front (D3), and the loop then waits on `Observations` of the take coordinator's recognizer holder until it is nobody, never by polling. While the English engine is still loading, the loop waits for that load (`piecesReady()`, ADR 0002 D181) and then hears the queue. When the engine is not loaded and no load runs, pieces stay queued and are tried again when the next piece or the end arrives (D13). Neither costs a busy loop.

### D17. Each track is cut off the main actor

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.Feed, MeetingCoordinator.cut(_:feed:track:anchor:into:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aMarkCutsTheAudioSentAfterItHoweverItsTasksAreRun, NewestFirst)

Each track's buffers arrive 50 times a second, so each is cut by its own `PauseCutter` in a concurrent task. Only whole pieces and progress reports reach the main actor. The cutter reads one stream: the coordinator yields its skip and keep marks straight into it, and only the audio passes through a forwarding task, so a mark reaches the cutter before every buffer that arrives after it is sent. Marks and audio used to reach the cutter through a forwarding task each, and the runtime may run either first. Audio that reaches the cutter before its keep is dropped under the open skip, so on 2026-12-04 the release gate's Thread Sanitizer run of the whole AwaazTests target lost the line said after Resume; reruns that logged each mark's arrival saw Resume's keep arrive 1.76 s of audio late and marks up to 7.98 s late. The test runs the cutter on an executor that runs the newest ready task first, which ran the audio ahead of the marks every time.

### D18. The soak runs a recorded call through the real pipeline, only when pointed at it

Where: `Tests/AwaazTests/MeetingSoakTests.swift` (CallSoak, MeetingSoakTests), `script/verify.py` (Bundles)

The coordinator tests run on tones and a scripted recognizer, so they cannot show what a real call does to the cutter, the queue and the engine together. `MeetingSoakTests` feeds a recorded call track, at the pace it was spoken, through the real `MeetingCoordinator`, `TakeCoordinator`, `PauseCutter`, `LineMerger`, shaping, store and English engine, with fake tracks and a fake take recognizer. A second `PauseCutter` over the same buffers says which pieces must come out, so a lost, doubled or reordered piece fails by name, and it gives the queue's backlog at each step. It runs only with `AWAAZ_CALL_AUDIO` set to a folder of call audio files (played in name order) and `AWAAZ_ENGLISH_MODELS` set to the English model folder, with `AWAAZ_CALL_REFERENCE` an optional transcript to compare words with, `AWAAZ_SOAK_SPEED` to play faster than real time, and `AWAAZ_SOAK_MINUTES` for the long run's length; verify.py clears the two gates, as it does the speaker models (ADR 0016 D13). No call audio, path or words are in the repo; a run prints only counts and times.

### D19. Pause drops what is said and keeps the meeting

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.pause(), MeetingCoordinator.resume(), MeetingCoordinator.dictation(_:), MeetingCoordinator.callApp(isUsingMicrophone:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.pauseDropsWhatIsSaidWhilePausedAndKeepsTheMeeting, MeetingCoordinatorTests.aTakeWhilePausedDoesNotReopenTheYouTrack, MeetingCoordinatorTests.whilePausedTheEndWaitsForResume)

Pause sends a skip mark at the press, in host time, to both cutters, the way a dictation skips the You track (D15), and Resume sends a keep. The tracks keep running, so what is heard while paused is dropped as it arrives and never kept, Resume cannot fail the way restarting a capture could, and the lines after it belong to the same meeting. A line said before the press is kept even when its hearing ends after it. While a take is held the You track's skip is the take's: pausing or resuming during a take leaves the You marks alone, and a take that ends while paused sends no keep. The minutes go on while paused, since they are the call's length; the call app's window is not read while paused, and Resume reads it again (D25). While paused, the end rule (D10) waits: Awaaz hears nothing, so it cannot tell that the call went quiet, and a person who paused and then muted in an app that lets go of the microphone lost the meeting 15 s later while the other side still talked. Pause cancels a pending end, a release while paused starts none, and Resume starts it if the call app is still off the microphone.

### D20. The minutes wake once a minute, only while a meeting records

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.countMinutes(), MeetingCoordinator.everyMinute(on:_:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.theMinuteCountsOnlyWhileAMeetingRecords), `Tests/AwaazTests/IdleFreeTests.swift` (IdleFreeTests.sleepsInLoops)

The menu bar item shows the minutes since the meeting began (ADR 0011 D375), which no event tells. One task sleeps a minute on the injected clock and counts, started with the meeting and cancelled when it stops or the app quits, so between calls nothing is pending (D9). The same wake reads the call app's window again (D25), so that read adds no wake of its own. A minute is the item's grain, so one wake a minute is the fewest that keeps it true; seconds would wake the app 60 times as often for a number the item does not show. Measured on 2026-12-03 on an idle E2E build between calls, the same before and after this change (the numbers are in the pull request that added it).

### D21. A mark saves the moment and shows its tag for 1.5 s

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.mark(), MeetingCoordinator.tagHold), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.markSavesTheMomentFlagsItsLineAndShowsItsTagForAMoment)

Mark stores the seconds since the meeting began, read from host time at the press like the lines' own times, so a mark lines up with what was being said (ADR 0007 D112). It opens nothing: `markedMinute` holds the minute shown for 1.5 s on the injected clock, long enough to read three words and gone before the next glance, and a second mark starts the hold again. Mark does nothing while paused, starting or finishing, since nothing is being heard. A mark saved after its meeting ended shows no tag.

### D22. The panel's excerpt keeps the newest eight rows in the order said

Where: `Sources/Awaaz/Meetings/MeetingExcerpt.swift` (MeetingExcerpt), `Tests/AwaazTests/MeetingExcerptTests.swift` (MeetingExcerptTests)

What the panel shows is kept on the coordinator as lines are stored, so opening the panel reads nothing from the store. The rows are the newest eight by the time they were said, not the time they were heard, since the two tracks are heard piece by piece out of order. Eight is more than ever fit in the panel's lines (ADR 0011 D378), so a row that leaves the excerpt has already moved out of view; with four, the oldest row faded out in place while the rows under it slid up through it (screen recording, design review, 2026-12-04). A dictation adds one divider at its press, and dictations side by side share it. A mark flags the latest line begun by its time, so a line said before the press and heard after it still gets the flag; a mark older than every row shown is dropped.

### D23. A take that begins during a meeting tells the meeting at its press

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.takeBegins, MeetingCoordinator.dictation(_:)), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.aTakeBeginningMidCallGetsTheKeysBackForItsPaste), `Tests/AwaazTests/TakeFakes.swift` (KeyboardFocus)

`takeBegins` runs on every take's press while a meeting records, paused or not, before the dictation is counted, so the item can close the meeting panel before the take's paste (ADR 0011 D382). The press is the one moment every take passes through well before its paste, which comes only after the release and the words are written. The test stands in for the system's keyboard with KeyboardFocus, which lands each Command-V with whoever holds the keys when it is posted.

### D24. Only an app that can hold a call is offered to record, never a recorder or Awaaz

Where: `Sources/Awaaz/MenuBar/CallApp.swift` (CallApp.users(of:open:name:), CallApp.OpenApp, CallApp.neverCalls, CallApp.neverCallIDs), `Sources/Awaaz/Meetings/CallWatcher.swift` (CallWatcher.saw(_:)), `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor.isAwaaz(_:)), `Tests/AwaazTests/CallAppTests.swift` (CallAppTests)

Processes that are not calls hold a microphone too. On 2026-12-04, with no call running, the menu offered Record com.apple.CoreSpeech Call: macOS's speech daemon (corespeechd, inside CoreSpeech.framework, which listens for Siri) held the microphone, and with no app of that bundle id to name it, the menu showed the id. The owner had also seen Record Granola Call while Granola took notes. The menu now reads the processes on the microphone once as it opens (ADR 0003 D207) and attributes each to an app as a meeting's watch does: a helper as the outermost app bundle around its executable, WebKit as Safari, a process outside any app bundle as the open app with its bundle id (ADR 0003 D208), and any other process left out (ADR 0003 D200). Of those apps it offers each one open with a regular or accessory activation policy, so a softphone that hides its Dock icon is offered and a background-only process is not. A policy cannot tell a call from a recording, so `CallApp.neverCalls` lists by bundle id the apps that hold a microphone to record, take meeting notes, take dictation or clean up the microphone for another app, and never carry a call themselves: Voice Memos, QuickTime Player, Granola, Notion, Otter, Fathom, Loom, Krisp, Audio Hijack, Piezo, Wispr Flow, Superwhisper and MacWhisper. Krisp is the sharpest case: as a noise filter its own process reads the real microphone while Slack uses Krisp's, so without the table the menu would offer Record Krisp Call beside Record Slack Call. They are never offered, and neither is a build of Awaaz (Awaaz, Awaaz Dev and the E2E build, by bundle id), which holds the microphone to dictate. The table is matched without regard to case, as LaunchServices matches bundle ids, so an id whose capitals differ from the table's, as catalogs list MacWhisper's both ways, still counts. The ids of Voice Memos, QuickTime Player, Granola and Notion were read from their bundles on this Mac; the others come from public app catalogs. The table maps bundle id to name, the shape of the call watch's table of call apps, so the two can become one. avconferenced, which holds the microphone for FaceTime and relayed iPhone calls (from the review of PR #107), runs outside any app and is left out: the call track taps only the app's own processes (ADR 0003 D173), so a FaceTime call is offered only while FaceTime itself holds the microphone. This rule is the meetings' own: the Apps page's running list (ADR 0006 D1) keeps to Dock apps. Only the apps on the microphone are named, by their running app's localized name. Reading every open app's bundle id and policy and naming the one on the microphone took about 0.7 ms per opening, against 7 to 13 ms for naming every Dock app from its bundle, with 97 apps open and 8 in the Dock (2026-12-04, while other builds ran). The tests list each process by its executable's path into app bundles written to disk, so the lookup from executable to app runs as it does for a real process.

### D25. A meeting's lines are corrected with the names given for it and the words in the call app's window

Where: `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.Parts.process, MeetingCoordinator.start(app:name:), MeetingCoordinator.know(_:), MeetingCoordinator.readCallWindow(), MeetingCoordinator.useWindow(_:readFor:), MeetingCoordinator.resume(), MeetingCoordinator.hearPieces(_:), MeetingCoordinator.line(from:of:)), `Sources/Awaaz/Meetings/MeetingWords.swift` (MeetingWords), `Sources/Awaaz/Take/LineDictionary.swift` (LineDictionary), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.windowWords(pid:), TakeCoordinator.windowWords(_:pid:), TakeCoordinator.lineDictionary(locale:screen:reusing:), TakeCoordinator.shapedLine(_:dictionary:meeting:)), `Sources/AwaazWriting/ScreenWords.swift` (ScreenWords.known, ScreenWords.init(known:adding:)), `Sources/AwaazWriting/DictionaryMatcher+Keeping.swift` (DictionaryMatcher.correct(_:keeping:)), `Sources/AwaazWriting/EverydayWords.swift` (EverydayWords), `Tests/AwaazTests/MeetingWordsTests.swift` (MeetingWordsTests), `Tests/AwaazWritingTests/ScreenWordsTests.swift` (ScreenWordsTests)

On a real 57-minute standup (2026-12-04), 28 of 70 mentions of people and 20 of 58 work words were written wrong, while a take of the same names gets them right when they are on screen: a line went through the dictionary with no screen words at all (D8). A meeting now holds two things for its whole length, in memory only, and every line goes through the same matcher a take does with them. The first is the names given for the meeting (`know(_:)`), which the calendar fills in a later change and which are empty until then. Each word of them is kept in `ScreenWords.known`, common ones included, as the meeting's roster for a later matcher rule; a word that is not common English is also a screen word wherever it stands and counts as seen once, so an uncommon heard word that sounds like it is fixed (ADR 0008 D41). A common word given as a name is not a screen word: a calendar says Will is on the call, not that "well" was not said, and with common names kept, 4 of 15 everyday lines changed ("well that went well" became "Will that went Will", "the ball" and "the bell" became "the Bill"); window text keeps its own rule for common words (ADR 0008 D73).

The second is the words in the call app's focused window, read with the take's own reader (ADR 0006 D8) by the call app's process, found by its bundle id, not the front app's, since the call often sits behind the app being typed into. A call in a browser is never read: the focused window of a browser is whichever window or tab was last in front, often mail or a doc rather than the call, and its words would correct every line for a minute or more; a browser call's names come from its roster and the calendar through `know(_:)`. Browser means the one browser list takes use for sites (ADR 0005 D13), decided once as the meeting starts, so a browser's web app (com.google.Chrome.app.*, com.microsoft.edgemac.app.*, com.apple.Safari.WebApp.*) and a Chromium browser that is not listed count as browsers and their windows are not read either.

A native call app's focused window can be unrelated to the call too, such as Slack's channel list and messages, so a word taken from the call window never replaces a heard word that is one of the most frequent English words (`EverydayWords`): with Claude in the window, "the cloud costs" stays as heard. A heard word that is not one of them is still fixed, which is how a window naming a meeting's people fixes their misheard names. Only the window's words are held back: a dictionary word or a given name corrects a common heard word as it does without the window (ADR 0008 D45), and a window word that is also a given name counts as given. The matcher is left as it is; the line is corrected, and each span a window word wrote is put back as heard where the gate holds. The list is wordfreq 3.1.1's 5,000 most frequent English entries made only of letters and apostrophes, 4,972 words (https://github.com/rspeer/wordfreq, data CC BY-SA 4.0), the source and license `CommonWords` ships (ADR 0008 D15). Its size is the smallest that made no line wrong and kept every fix, run on 2026-12-04 against five large windows unrelated to the call (two long technical docs of 49 and 50 thousand characters, a made-up design doc of 44 thousand, and two made-up busy Slack channels of 105 and 111 thousand characters, one of them naming the standup's people) with 15 everyday lines, 21 misheard forms of the standup's names, and 40 made-up work-talk lines, 13 of them built on tool names that sound like words. The top 3,000 words lack "cloud" (rank 3,219), so that line still went wrong; the top 5,000, 10,000 and 15,000 made no line wrong and kept all 6 fixes; larger lists hold back names that are themselves on them, keeping 5 fixes with the top 20,000 and with the lowercase words of /usr/share/dict/words (210,773), and 4 with the top 30,000 and with `CommonWords` (29,665). Before and after the gate, with the matcher as shipped:

| Window (characters); each cell is before, after | Everyday lines made wrong, of 15 | Name forms made wrong, of 21 | Name forms fixed, of 21 | Work-talk lines made wrong, of 40 |
|---|---|---|---|---|
| Technical doc (50 thousand) | 0, 0 | 0, 0 | 0, 0 | 1 ("the Claud costs"), 0 |
| Technical doc (49 thousand) | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| Made-up design doc (44 thousand) | 0, 0 | 0, 0 | 0, 0 | 1 ("the Claude costs"), 0 |
| Made-up Slack channel of another team (111 thousand) | 0, 0 | 0, 0 | 0, 0 | 1 ("the Claude costs"), 0 |
| Made-up Slack channel naming the standup's people (105 thousand) | 0, 0 | 0, 0 | 6, 6 | 1 ("the Claude costs"), 0 |

In the design doc and both channels 2 work-talk lines take a tool's own spelling (Redis, Terraform) before and after, since neither heard word is on the list. The list is English, as the matcher is, and a meeting in a language the dictionary skips reads no window (ADR 0008 D110); whether screen words should reach meetings in other languages is an open question for the owner and is not decided here, and in such a meeting this list would hold back nothing.

The read runs off the main actor as the meeting starts, again at each minute's wake (D20) and at Resume, so it adds no wake of its own. It is skipped while one still runs, while the meeting is paused, since pausing stops Awaaz listening and reading the call's window is listening (D19), when Use names on screen is off, and when the meeting's language is not one the dictionary applies to (ADR 0008 D110). A read still running when the meeting is paused is dropped as it lands, so no words read across a pause are used, and Resume reads again. A line heard while a read runs waits for it, as a take's shaping waits for its screen read (ADR 0006 D6), so each line is corrected with the words read before it was stored; the walk's budget and timeouts bound the wait (ADR 0006 D13, D44). A read only ever applies to the call it was made for: Stop waits for one in flight, and one left running by Quit (D14) is dropped.

The words, and the two matchers built from them (without and with the screen words, the first only to count what the second changed), are kept for the meeting and rebuilt only when a read lands, the given names change, Use names on screen flips (it picks between the given names alone and the names with the window), or the dictionary or its learned rules change; every other line reuses them. Measured on 2026-12-04 (median of 50 lines, debug build, 200 dictionary words, 300 window words, 5 given names): rebuilding both matchers for each line, as the first version of this change did, took 8.0 ms of the main actor per line, and rebuilding the plain matcher alone for each line, as lines did before screen words, 2.4 ms; reusing them takes 1.2 ms, and one rebuild 6.3 ms. With the gate (the same test, run again later that day while other builds ran) a reused line takes 0.9 ms against 1.3 ms for the same lines without it, since the screen matcher no longer runs twice for a line, and one rebuild 7.5 ms. The list is read into a set once, off the main actor, by the first window read, so no line pays for it.

Nothing read or given is stored. A read logs how many words it found and how long it took. A line logs only how many words the screen words changed, in Awaaz Dev too: a take's change is logged in full there (ADR 0006 D9), but a line is mostly other people's speech, so its text stays out of the system log. The words and matchers go with the meeting (ADR 0006 D45).

### D33. Call apps are a table, and a browser tab's call service is read from its host

Where: `Sources/AwaazMeetings/CallApps.swift` (CallApps, CallApps.Service, CallApps.calls, CallApps.service(atHost:)), `Sources/AwaazMeetings/CallWatch.swift` (CallWatch.init(ownBundleID:recorders:)), `Tests/AwaazMeetingsTests/CallWatchTests.swift` (CallWatchTests.aCallServiceIsFoundFromItsTabsHost)

Which apps carry calls is data, not conditionals: `CallApps.calls` maps each call app's bundle id to the service its calls carry (Zoom, Teams in both its builds, Slack, FaceTime, Webex). The table of apps that never carry a call stays the Record menu's (D24), and the watch is given it as a value, so the menu and the watch leave out the same apps. A call is named by its service, so a huddle reads Record Slack Huddle, not Record Slack Call, and a Meet call reads Record Google Meet Call in whichever browser it runs. Slack holds the microphone only for a huddle, so Slack on the microphone is a huddle. A browser runs every site as one app, so the service of a call in a browser comes from the host of the tab: meet.google.com for Meet, app.slack.com for a huddle in Slack's web app, teams.microsoft.com, teams.live.com and teams.cloud.microsoft for Teams, zoom.us and its subdomains for Zoom's web client (whose meeting hosts are numbered, as in us06web.zoom.us). A host matches itself or a subdomain, never a longer name that only ends the same way. The service type is the watch's own for now; the calendar's link matcher (in review in another change) keeps its own list of hosts for event links, and whichever lands second folds the two into one.

### D34. A call is asked about once, only a known call, never while a meeting records, and ends 15 s after it leaves the microphone

Where: `Sources/AwaazMeetings/CallWatch.swift` (CallWatch, CallWatch.Call.id, CallWatch.micUsers(_:rules:), CallWatch.graceEnded(_:), CallWatch.quit(_:), CallWatch.meeting(isRunning:), CallWatch.answered(_:)), `Tests/AwaazMeetingsTests/CallWatchTests.swift` (CallWatchTests)

The watch is a value: it takes the apps using a microphone, as the app reads them from InputUse (ADR 0003 D200, which already folds a browser's helpers into the browser and leaves Awaaz's own process out), and the person's rules, and returns what to do: ask, start, take back an ask, wait out a call's end, resume it, or end it. Nothing in it reads hardware, a clock or the screen, so every rule is tested with plain values; the app sleeps the grace and tells the watch when it ran out (D36).

A known call is a call app on the table (D33) or a browser whose tab shows a call service; it is asked about by default. A browser with no call service in front is offered in the Record menu, as before, but never asked about: a browser on the microphone is as often a dictation site, a voice note or a video recorder as a call, and asking about each would teach the person to dismiss the card. An app off the table that holds a microphone, such as a softphone, is offered but not asked about, for the same reason. Awaaz and its other builds (Awaaz Dev, the E2E build), matched by bundle id, are never calls, so a take in one build while the other runs is not a call either; recorders (D24) never are.

A call is asked about once for as long as it lasts. It lasts until its app has been off the microphone for the meeting's own grace (D10, 15 s): leaving starts the grace, taking the microphone back inside it resumes the call with no new ask, so a call app that drops the microphone to switch devices or rejoin is not asked about twice, and a call still going after its meeting was stopped is not asked about again. Once the grace runs out the call is over, its ask goes, and the app's next call is asked about anew. One ask shows at a time, and a call that starts while one shows, or while a meeting is starting or recording, is offered in the menu without an ask or a start, so a second call app never starts a second meeting. An ask is taken back when a meeting starts, when its rule becomes Never, and when its app is still on the microphone under another service.

A call is its app and its service together. A tab that turns into a call later (its service read late) is a new call then, and a browser that moves from a Meet tab to a Zoom tab inside the grace is a new call under Zoom's rule while the Meet call waits out its grace. An app that quits ends its calls at once, without the grace, so a relaunch inside 15 s is a new call and is asked about again.

The watch never stops a meeting: MeetingCoordinator owns a meeting's end (D10), whose grace also restarts on speech the watch cannot hear, so a muted call that others still talk in is not cut short; one owner ends a meeting. The watch's end only decides when a call is over for asking.

### D35. A call's rule is kept by app, or by service for a call in a browser, and missing means Ask

Where: `Sources/AwaazCore/CallRule.swift` (CallRule), `Sources/AwaazCore/Settings.swift` (Settings.callRules), `Sources/AwaazMeetings/CallWatch.swift` (CallWatch.Call.ruleKey), `Tests/AwaazCoreTests/SettingsTests.swift` (SettingsTests.callRulesRoundTrip)

Each call has a rule, Ask, Always or Never, kept in `Settings.callRules`. A call app's rule is kept under its bundle id. A call in a browser is kept under its service (meet, slackHuddle, teams, zoom), so Always for Google Meet holds in any browser and does not make every site in that browser record. A call with no rule is asked about, the person's default from the design ("starting a recording asks each time with Always per app"). The settings decode leniently: a stored rule this build does not know drops the stored rules back to none, which means Ask, never Always.

### D36. The app follows the microphone from launch, reads a browser's tab on events only, applies every result in order, and sleeps the grace

Where: `Sources/Awaaz/Meetings/CallWatcher.swift` (CallWatcher, CallWatcher.Parts, CallWatcher.saw(_:), CallWatcher.landed(_:for:generation:), CallWatcher.startsAllowed(), CallWatcher.stop(), CallWatcher.startGrace(of:)), `Sources/AwaazInsert/LandingFinder.swift` (AccessibilityLandingFinder.tabChanges(in:)), `Sources/Awaaz/App/AppState.swift` (AppState.watchCalls(), AppState.callApps, AppState.openStore()), `Sources/Awaaz/E2E/MeetingFixture.swift` (MeetingFixture.callParts), `Tests/AwaazTests/CallWatcherTests.swift` (CallWatcherTests), `Tests/AwaazTests/CallAppTests.swift` (CallAppTests.aCallAppWithManyHelpersOnTheMicrophoneIsAskedAboutOnce)

So the person never has to remember to press Record, the app follows InputUse (ADR 0003 D200) from launch. The menu's rule for which apps can be calls (D24) is applied to each change instead of once per menu opening, with its table of recorders passed to the watch as a value. Its listener is event driven, on the HAL's process list and each process's input, with no timer or poll (ADR 0012 D62); a take changes Awaaz's own input and wakes it, and InputUse tells nothing when the set of apps did not change. Each change is turned into the watch's values on the main actor: the open apps that can hold a call, named by their running app (D24), each marked a browser through the one browser list (ADR 0005 D13), probed once per app and kept, since an app's bundle does not change while it runs.

A browser's tab is read when the browser takes the microphone, with the take's own reader of a browser's front page (ADR 0005 D234), off the main actor, and its host gives the call service (D33). A read that finds no call is not kept: while the browser holds the microphone with no service known, the tab is read again only on events, when the browser comes to the front (NSWorkspace activation) or its focused window, focused element or a title in it changes (Accessibility notifications), never on a timer, and microphone events alone never read it again. Once a service is found the tab watch stops, so switching tabs mid-call changes nothing. A found service is kept while the call waits out its grace; when the browser takes the microphone again, the tab is read again, and until that read lands the call counts as the same one, so the grace does not run out under a read in flight; a read that lands on another service makes a new call under its rule (D34). Until the Meet extension tells which tab holds a call, a call started from a tab that is not in front is offered but not asked about.

Every HAL event and every read result is applied to the state as it is when it lands, in order. Each tab watch carries a generation, and a read that lands for a generation no longer current (the browser left the microphone, quit, or was watched again) is dropped, so a browser that let go of the microphone during its read never starts Always. A read asked for while one is in flight is run once after it.

The watch's decisions are acted on here: an ask is kept for the ask card to show; Always starts the meeting through `MeetingCoordinator.start(app:name:)`, held until the store has opened and then started only if the call is still on the microphone, and a start that fails tells the watch nothing records, so the next call is not held back; a call off the microphone starts one cancellable sleep of the meeting's grace (D10) on the injected clock, which its return cancels; an app that quits ends its call at once (D34). The watch learns whether a meeting runs by observing the coordinator's phase, so a meeting still starting holds asks back as a recording one does, and one started from the menu does as one started by a rule. The app's closures hold the coordinator and the watcher weakly, and the watcher's stop, also run when it goes away, ends the HAL stream (which removes its listener), removes its notification observers and cancels its sleeps and tab watches. Each change logs only counts (apps on the microphone, calls, known calls) and each decision only its kind, never an app's name, in Awaaz Dev too.
