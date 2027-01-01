# ADR 0013: Testing

Status: accepted.

Context: Test doubles, the injected clock, the E2E harness, snapshot and UI tests, and why each fixture is shaped as it is. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0013 Dn`, where the comment was.

## Decisions

### D8. UI snapshots compared on the CI runner

Where: `.github/workflows/ci.yml` (ci.yml Tests step)

CI's test job runs AwaazUITests with every other suite, and compares its screenshots with references the runner itself recorded (D425). Until 2026-12-11 the suite was skipped there: the references came from the maintainer's Mac, and the runner draws text and images a pixel apart from it, so only that Mac could pass them, and every view change waited for him to re-record before the next release.

### D9. UI tests render offscreen in NSHostingView

Where: `Package.swift` (AwaazUITests target)

Renders the windows' views offscreen in an NSHostingView, never in a window on screen, and compares them with the images in __Snapshots__; drives the views' buttons with ViewInspector. Part of every `swift test`.

### D10. E2E tests gated by AWAAZ_E2E

Where: `Package.swift` (AwaazE2ETests target)

End-to-end tests that drive the real Awaaz E2E app through Accessibility, in the background: launched without activation, driven only by AX actions and attribute writes on its own elements, and keys posted to its process alone. Every test that launches it is skipped unless AWAAZ_E2E=1, which only `script/e2e.sh --i-am-away` sets; a plain `swift test` runs the harness's own unit tests here and opens no window. AwaazUITests is the everyday UI coverage.

### D11. Clock freeze is a task local

Where: `Sources/Awaaz/App/AppClock.swift` (AppClock)

The moment and calendar the windows' pages read the day from: now and the current calendar, unless a test froze both for the work it runs. The freeze is a task local, so it reaches the views a test renders and the models it builds inside `freeze(at:calendar:_:)`, and nothing else running in the same process, such as another suite's tests.

### D12. E2E build shows as Awaaz

Where: `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor.shown)

The flavor the windows show. Awaaz E2E is a Dev build under its own id; its icon names it, and its windows read as Awaaz's so the E2E suite's titles and references hold.

### D13. Offscreen state touches nothing of the person's

Where: `Sources/Awaaz/App/AppState.swift` (AppState.isOffscreen)

Whether this state only renders views for the offscreen UI tests: no store of the person's, no grants read, no hotkey, no panel.

### D14. E2E run takes no global shortcuts

Where: `Sources/Awaaz/App/AppState.swift` (AppState.init), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.init)

An E2E run's hotkey hears only its harness; it never takes the global shortcuts, and asks for no grant.

### D15. Offscreen AppState starts nothing

Where: `Sources/Awaaz/App/AppState.swift` (AppState.init(offscreen:))

A state for the offscreen UI tests: `settings` kept in `defaults`, the models reading `store`, a Privacy page that names `storeDirectory` and `custody`, the English model's download showing `englishDownload`, and nothing started: no hotkey, shortcut, grant check, preview panel, watchdog or store of the person's. The presence keeps its settings in `defaults` and never changes the activation policy.

### D16. Offscreen renders keep the grants the test set

Where: `Sources/Awaaz/App/AppState.swift` (AppState.refreshPermissions)

Offscreen, the test sets the grants it renders.

### D17. E2E bundle never arms the hotkey

Where: `Sources/Awaaz/App/AppState.swift` (AppState.refreshPermissions)

The E2E bundle has no grants of its own and never arms the hotkey.

### D18. E2E carry run uses private clipboard

Where: `Sources/Awaaz/App/Clipboard.swift` (Clipboard)

Where the window's Copy buttons put a take's text: the person's clipboard, or in an `--e2e-carry` run a clipboard of its own, since that run is driven live on the person's Mac and must never overwrite what they copied (2026-11-12).

### D19. E2E never registers a login item

Where: `Sources/Awaaz/App/LaunchAtLogin.swift` (LaunchAtLogin.setEnabled)

An E2E run only remembers the choice; it never registers a login item.

### D20. Offscreen tests never change activation policy

Where: `Sources/Awaaz/App/Presence.swift` (Presence.appliesPolicy)

Whether the settings move the activation policy; off for the offscreen UI tests, whose process must never become an app with a Dock icon or take the focus.

### D21. E2E windows stay behind and never activate

Where: `Sources/Awaaz/App/Presence.swift` (Presence.bringForward)

An E2E run keeps its windows behind the person's apps and never activates.

### D22. E2E skips the Dock hop

Where: `Sources/Awaaz/App/Presence.swift` (Presence.activateAsRegular)

An E2E run takes its Dock icon without the Dock hop or any activation.

### D23. Ephemeral key only for E2E stores

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.Custody.ephemeral)

A throwaway key in a plain file, for an E2E run's throwaway store only.

### D24. E2E opens window behind, never activates

Where: `Sources/Awaaz/App/WindowFront.swift` (WindowFront.open)

An E2E run opens the window behind whatever the person is using, and never activates.

### D25. LayoutProbe is a preference nothing reads

Where: `Sources/Awaaz/Components/LayoutProbe.swift` (LayoutProbe)

The bounds of the named elements a view draws, for the layout tests that fail when two of them touch or one crowds its card's edge. A preference nothing in the app reads, so the app pays no layout pass, state or timer for it.

### D26. LayoutProbe transforms rather than sets anchor

Where: `Sources/Awaaz/Components/LayoutProbe.swift` (View.layoutProbe)

Transform, not set: a plain anchor preference would drop the marks of the views inside.

### D27. E2E fixture laid out around one moment

Where: `Sources/Awaaz/E2E/E2EFixture.swift` (E2EFixture)

The data an E2E run starts with, laid out around one moment so the app that seeds it and the test that checks it compute the same thing: takes today and on two earlier days in four apps, one of today's that did not land and one with audio, learned and typed replacements, words, snippets and a never learn pair. Today's takes sit at fixed clock times, so screenshots of the same day look the same whatever time the run starts.

### D28. Fixture words: first typed, last from a fix

Where: `Sources/Awaaz/E2E/E2EFixture.swift` (E2EFixture.words)

The words the dictionary has as words: the first typed, the last added by a fix.

### D29. E2E bundle runs only in a throwaway folder

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode)

The end-to-end test launch: the Awaaz E2E bundle (script/build.sh with AWAAZ_FLAVOR=e2e, its own bundle id, so its own defaults domain, grants and instance) started with `--e2e <dir>` by Tests/AwaazE2ETests. Everything it keeps goes under that throwaway folder: the store, the takes' audio and the key, which is a plain file there instead of the Secure Enclave. Its defaults domain is wiped and seeded with the fixture. It never registers the hotkey, the global shortcuts, the login item or the crash helper, never asks for a grant and never touches Awaaz or Awaaz Dev's data. Its takes run on keys the harness posts, a tone, fixed words and a pretend field (`TakeCoordinator.Parts.e2e`), never on the person's keyboard, microphone, clipboard or app in front. Any other bundle ignores the flag, and the E2E bundle refuses to run without it, so a test launch can never land in a real folder.

### D30. E2E bundle id ends in .dev

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.bundleID)

The E2E bundle's id; it ends in `.dev`, so the build is the Dev flavor.

### D31. Fixture moment passed by launch flag

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.nowFlag)

`--e2e-now <seconds since 1970>` is the moment the fixture is laid out around, so the test computes the same fixture the app seeds.

### D32. E2E export writes without a panel

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.exportFlag)

`--e2e-export <absolute folder>` is where Export writes in an E2E run, with no panel.

### D33. E2E hold-to-talk flag for lock journeys

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.holdToTalkFlag)

`--e2e-hold-to-talk` turns Tap to start and stop off in a fresh run, so a tap is a tap and a double tap locks, as the lock gesture's journeys need: it is on by default, and then every press locks.

### D34. E2E carry flag reads real focus read only

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.carryFlag)

`--e2e-carry` lets a live check carry a take and drop it with real clicks: the focus and the click's field are read from the real apps through Accessibility, read only, so a take with nothing focused is carried and a click into a real box drops it. The drop still pastes only into `landingLog`, and nothing moves the focus. Never used by the E2E tests, which keep the pretend field.

### D35. E2E runs never take the focus

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.staysInBackground)

Whether the app must never take the focus or order a window in front of another app's: every E2E run, which the harness drives in the background while the person works. `StaysInBackgroundTests` fails on a call in the app that activates it, raises a window or takes the Dock icon unless the call sits inside an `if !E2EMode.staysInBackground` branch, or after a `guard !E2EMode.staysInBackground else` (or an `if E2EMode.staysInBackground` that returns) in its own or an enclosing scope, or is listed there by its text with why, as a non-activating panel is. Reading the flag elsewhere in the function excuses nothing: a review on 2026-12-07 found an activation ahead of the check passing. The export panel is modal and activates the app, so in E2E it is never shown. A call reached through a helper, such as a closure handed in and called later, is out of a source scan's reach.

### D36. Stored takes file signals E2E readiness

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.storedTakesFile)

Where an E2E run writes how many takes its store holds (`noteStoredTakes`). Its first write says the run is ready, which the harness can read with no window on screen.

### D37. Harness reads take count from a file

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.noteStoredTakes)

Writes how many takes `store` holds to `storedTakesFile`: once the fixture is seeded and the store handed out, while the hotkey already listens, and after each take is stored. Accessibility lists only the windows on the Space in front, so with a full-screen app there the harness cannot read the Takes page, and reads this instead.

### D38. E2E store key kept as a plain file

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.custody)

The key that seals the throwaway store: random, kept in a plain file beside it so a relaunch on the same folder opens it again. Test data only.

### D39. E2E launch preparation runs first in main

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.prepareLaunch)

Run first thing in `main`: refuses an E2E bundle started without a folder, and gives a fresh run (no store yet) an empty defaults domain with the fixture's settings.

### D40. Pin E2E appearance only after AppKit is up

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.applyAppearance)

Pins the appearance `--e2e-appearance` asks for, once AppKit is up.

### D41. E2E never registers a real login item

Where: `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.launchAtLogin)

Whether the login item stands registered in this E2E run: never really, only here.

### D42. E2E outside world reads nothing of the person's

Where: `Sources/Awaaz/E2E/E2EOutside.swift` (E2EOutside)

Everything outside the app as an E2E run's takes see it, so a take reads and changes nothing of the person's: one empty text field, focused in a pretend app in front, which a take pastes into through `LandingLog`; a clipboard that never changes; no other audio to mute; no fixes to watch and no field to undo in. The field belongs to the E2E app's own process, which nothing here reads through Accessibility.

### D43. E2E field refuses Undo Last Take

Where: `Sources/Awaaz/E2E/E2EOutside.swift` (E2EOutside.focusedField)

No field can be edited, so Undo Last Take refuses before it would select or delete.

### D44. Fixed recognizer allows one session at a time

Where: `Sources/Awaaz/E2E/FixedRecognizer.swift` (FixedRecognizer)

The recognizer of an E2E run, which has no models: every take hears `words`, committed as its session starts and returned by `finish`, whatever audio it was fed. One session at a time, as the real ones: a start while one is open throws.

### D45. E2E pastes append to a landing log

Where: `Sources/Awaaz/E2E/LandingLog.swift` (LandingLog)

Where an E2E run's takes land in place of another app: the paste's text goes on a pasteboard of its own, and its Cmd+V appends that text to `file`, one line per paste, a line break in it written as `\n`. So a take never posts a key or touches the person's clipboard. The paster has a separate destination for explicit copies, so both Paste again's fallback and the menu's plain-text Copy go to the clipboard the harness reads and restores. Routing only copies with a take marker dropped ordinary Copy (cebc6a52).

### D46. Posted hotkey runs ahead like the real tap

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey)

The push-to-talk key as `HotkeyMonitor` runs it, with posted keys in place of the event tap: each key goes through a real `KeyEdgeReader` the moment it is posted, and its edge is queued for the app, which decodes it later on the main actor. So the tap runs ahead of the app as it does on its own thread, and a keystroke posted while the key is up and the app watches none is lost, as the real tap never sees it. Tests post keys by calling it; an E2E run's harness posts `PostedKeys` notifications, which it hears only while it delivers edges.

### D47. Key code 8 is C

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.otherKeyCode)

C, the other key a posted `otherKey` presses.

### D48. PostedHotkey can hear the harness's notifications

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.init)

A key for `hotkey`; `listens` hears the E2E harness's `PostedKeys` notifications.

### D49. Posted key times use the uptime clock

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.press)

The hotkey goes down at `time`, in seconds on the uptime clock.

### D50. E2E key notifications deliver immediately

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey)

An app in the background has its distributed notifications held until it is active again, and the E2E app never is.

### D51. Stop forgets press and watch, like new tap

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.stop)

Finishes the stream and forgets the key's press and the app's watch, as a new tap knows neither.

### D52. Posted keys reach the reader only while tapped

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.post)

A key event reaches the reader only while edges are delivered, as only an installed tap sees one.

### D53. One notification carries a whole key burst

Where: `Sources/Awaaz/E2E/PostedKeys.swift` (PostedKeys)

What the end-to-end harness did with the push-to-talk key, in order: one distributed notification carries a whole burst, so its keys reach the app's key reader together and in the order they were posted, as a burst of real keys reaches the tap. Only an E2E run listens.

### D54. otherKey is C after the hotkey modifiers

Where: `Sources/Awaaz/E2E/PostedKeys.swift` (PostedKeys.Key.otherKey)

An ordinary key, C, as a shortcut that starts with the hotkey's modifiers would press.

### D55. Stroke times are uptime seconds

Where: `Sources/Awaaz/E2E/PostedKeys.swift` (PostedKeys.Stroke)

A key at `time`, in seconds on the uptime clock, which the tap and lock windows measure.

### D56. Keys notification named under the E2E bundle id

Where: `Sources/Awaaz/E2E/PostedKeys.swift` (PostedKeys.name)

The notification, under the E2E bundle's id so no other app hears it.

### D57. PostedKeys payload uses property list types

Where: `Sources/Awaaz/E2E/PostedKeys.swift` (PostedKeys.userInfo)

The notification's payload: property list types only, as distributed notifications carry nothing else.

### D58. E2E replaces only the edges of a take

Where: `Sources/Awaaz/E2E/TakeCoordinator+E2E.swift` (TakeCoordinator.Parts.e2e)

The parts of an E2E run in `root`, where every take hears `heard`: keys the harness posts, a tone for a microphone, fixed words for a recognizer, and `E2EOutside` for the rest of the Mac, with pastes landing in `E2EMode.landingLog`. The take in between, its decoder, coordinator, shaping, store and pill, is the real one.

### D59. Carry run uses a private clipboard

Where: `Sources/Awaaz/E2E/TakeCoordinator+E2E.swift` (TakeCoordinator.Parts.e2e)

A carry run copies its takes to a clipboard of its own: a carried take goes on the clipboard, and the person's own was overwritten by one (2026-11-12).

### D60. Carry run lands only by a click

Where: `Sources/Awaaz/E2E/TakeCoordinator+E2E.swift` (ClickOnlyLanding)

Landing for an `--e2e-carry` run: a click's field is checked in the real app, read only, and nothing else is found or focused, so a take lands only by a click and never moves the person's focus.

### D61. Drop checks own window before hit test

Where: `Sources/Awaaz/E2E/TakeCoordinator+E2E.swift` (ClickOnlyLanding.clickFocusedField)

Called only by a drop, which asks `ownWindowCovers(` first, so the hit test never runs over awaaz's own window.

### D62. E2E carry runs use a private clipboard

Where: `Sources/Awaaz/E2E/TakeCoordinator+E2E.swift` (PrivateClipboard)

A clipboard held in memory, for an `--e2e-carry` run, so its takes never reach the person's.

### D63. Tone capture mimics a held key microphone

Where: `Sources/Awaaz/E2E/ToneCapture.swift` (ToneCapture)

The microphone of an E2E run, which never opens a real one: each take gets `seconds` of a 440 Hz tone at once, then the stream stays open until `stop`, as a held key's microphone would. One device, as the real one is: a start while it runs throws.

### D64. Tone amplitude 0.001 is below speech floor

Where: `Sources/Awaaz/E2E/ToneCapture.swift` (ToneCapture.tone)

A tone in tenths of a second, as capture promises it: one format, back to back. An `amplitude` of 0.001 is under the speech floor, a tap's room noise.

### D65. E2E export skips the system panel

Where: `Sources/Awaaz/History/ExportPanel.swift` (ExportPanel.chooseFolder)

Asks for a folder; nil when the person cancels. An E2E run started with `--e2e-export` gets that folder without a panel, so the test drives no system panel.

### D66. Sample onboarding fakes grants

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.isSample)

Opened by `--onboarding-step`: the grants read as granted and Done marks nothing.

### D67. E2E runs keep windows in the background

Where: `Sources/Awaaz/Onboarding/OnboardingWindow.swift` (OnboardingWindow.show)

An E2E run never activates or puts a window over the person's apps.

### D70. Word sheet draft argument for UI tests

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryWordSheet.swift` (DictionaryWordSheet.init)

A sheet for `request`; `draft`, for the offscreen UI tests, starts it with the fields already typed.

### D71. PermissionsModel.show for offscreen UI tests

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.show)

Sets every grant and reading at once, for a state the offscreen UI tests render without asking the system.

### D72. Demo take level is seeded

Where: `Sources/Awaaz/Preview/PreviewDemoTake.swift` (PreviewDemoTake.Level)

A syllable-shaped level: a few bursts per word at the word's time, a noise floor between. Seeded, so every run draws the same trace.

### D73. Snapshot holds carry ring full via future date

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.carryStartedAt)

When the take on the card started being carried, for the ring that counts it down; a snapshot sets it ahead of now to hold the ring full.

### D74. Preview holds and word motion run on injected time

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.wordClock, PreviewModel.clock)

What the holds and the armed delay sleep on, and the time the words' motion starts from: real time in the app, a clock a test moves by hand in the coordinator's tests, and a time long past in the snapshot tests, so every word has settled whenever the render runs and no test waits on real time for the stagger (issue #52). The trace keeps real time: released at a time long past, it scrolls so far that each frame of a motion strip draws several times slower.

### D75. Tests drive the panel off every screen

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.pointer)

Where the pointer is on screen. A test sets it, with `fixedFrame`, to drive the panel off every screen, so a run never shows on or reads the person's.

### D76. Pill has a fixed window identifier

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.identifier)

The panel's window identifier, which Accessibility reports, so the E2E harness finds the pill while the app stays in the background.

### D77. Watchdog time is a plain injected pair

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.Time)

The watchdog's time: the uptime a stall is measured on and the pause between checks. Its thread is outside Swift concurrency, so this is a plain pair of calls rather than a `Clock`. Tests pass their own, so a stall is a moved reading, not seconds of a blocked queue.

### D78. FieldWatching is the seam for fix tests

Where: `Sources/Awaaz/Take/FieldWatching.swift` (FieldWatching)

What learning from fixes asks of the field watcher, one seam so tests drive a whole fix with a fake and never touch Accessibility. `FieldWatcher` is the real one.

### D79. E2E runs never move the focus

Where: `Sources/Awaaz/Take/FocusReturn.swift` (PreviousAppFocus.returnFocus)

An E2E run never moves the focus: the app in front is the person's, not the test's.

### D80. Every system part is a seam in Parts

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts)

The system the coordinator drives, one seam each so tests can drive a whole take with fakes: the microphone, the live recognizer, the focus, the frontmost app, the pasteboard, the paster and the undoer, the field watcher and the raw mode shortcut. The defaults are the real ones.

### D81. Deadlines sleep on an injected clock

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.clock)

The clock the take's deadlines, the error caption's hold and the notice queue's tick sleep on. Tests pass one they move by hand, so a deadline fires when the test says, never because a loaded machine ran the real work slowly.

### D82. Tests feed hotkey events past the gesture

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyEvent)

One event the decoder made from the key; tests call it to skip the gesture.

### D83. ListenCheck exercises the mic path headless

Where: `Sources/Awaaz/Tools/ListenCheck.swift` (ListenCheck)

`--listen <seconds>`: the microphone path end to end, with no hotkey, preview or paste. It opens the microphone a take would use (a Bluetooth headset with its bridge), records for that long, and prints how fast capture started, what the recognizer a take in its language uses heard, and where the recording went when `--listen-save <m4a>` asks for one. `--listen-takes <n>` listens that many times, three seconds apart, each saved with its number: a headset starts differently in a process that has opened it before, as every take but an app's first does. Nothing is stored, so it can run beside the app, on any microphone, AirPods included: `open -n -W --stdout /tmp/listen.txt dist/Awaaz.app --args --listen 5`.

### D84. Check tools wait for loaded models

Where: `Sources/Awaaz/Tools/ListenCheck.swift` (ListenCheck.run)

A take starts only on loaded models: the check waits for them, as the app does.

### D85. Replay runs the whole pipeline on a file

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay)

`--replay <audio file>`: the whole pipeline on a file with no microphone, hotkey or paste. Transcribes with the engine a live take in its language uses, shapes, writes, prints the final text to stdout and stores the take with the audio re-encoded by the same recorder a live take uses, and its level trace, so the pipeline can be checked headlessly and models compared on the same audio. `--replay-app <bundle id>` writes as if into that app, with its profile; `--screen-text <file>` gives the take that file as the text on screen, for its screen words.

### D86. Replay routes English to Unified like a take

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.run)

Runs the pipeline and returns the process exit code. An English file is heard by Unified as a take is, when the build has its models; any other by Apple's recognizer.

### D87. Transcribe prints the raw transcript only

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.transcribe)

`--transcribe <audio file>`: the raw transcript of the file, nothing shaped, written or stored, through the chosen engine, locale and vocabulary hints, for comparing what the writer would receive from the same speech.

### D88. Transcribe list reuses one recognizer

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.transcribeUnifiedList)

`--transcribe-list <file>`: each audio file named in `list`, one path a line, through one Unified recognizer in turn, as the takes of a session reuse its loaded models. Prints one JSON line per file with its path, text and timings: the take's length in seconds, the finish after its last buffer in ms, the wait since its release (with `--release-tail`) and the median lag of its live words, for the hold bench, and which pass's text was pasted (D453).

### D89. Transcribe list flushes each row

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.transcribeUnifiedList)

Each row reaches a file as it is made, so a run cut short keeps its takes.

### D90. Streaming-only flag and first file warm up

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.hear)

`--streaming-only` leaves the whole-take pass out, to compare a take with and without it. A take starts only on loaded models: the first file waits for them, as a session has them.

### D91. Rolling flag mirrors Dev's lab setting

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.hear)

`--rolling` hears a long take whole as it goes, Dev's lab setting.

### D92. Updates file logs every preview update

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.hear)

`--updates <file>`: every preview update as a JSON line, seconds since the first buffer with the committed words and the greyed tail, for tuning the early words.

### D93. Release tail simulates hearing past release

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.hear)

`--release-tail <ms>` lets the key go that long before the audio ends, as a take hears on past its release, and reports the wait from there; `--no-head-start` keeps the recognizer from being told, to compare.

### D94. Files are fed in 20 ms buffers like capture

Where: `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.chunk)

20 ms buffers, as capture delivers them, for replay, transcribe and a remote request alike.

### D95. Realtime flag paces buffers like a mic

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.hear)

`--realtime` paces the buffers as a microphone does, so the finish measured is the one a person waits for after release.

### D96. Release tail 0 releases with the last buffer

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.hear)

`--release-tail 0`: the key goes with the last buffer, as capture ends at the release when the voice settled before it.

### D97. Export takes decrypts like the Takes page

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.exportTakes)

`--export-takes <folder>`: every take decrypted into `folder` as the Takes page's Export writes them, for checking the engines on real speech without the window. Prints the folder written.

### D98. Replay stores audio as a live take does

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.transcode)

Re-encodes the file to the history format with the recorder a live take uses, into `scratch`, cuts its level into the 80 ms buckets a live take stores, and keeps its samples. A failure part way removes the partial recording.

### D99. Read screen check measures the screen read

Where: `Sources/Awaaz/Tools/ScreenCheck.swift` (ScreenCheck)

`--read-screen <seconds>`: waits, so another app can be brought to the front, then reads the front window as a take does and prints how long the read took, how much text it found and the screen words it keeps. With `--heard "<text>"` it also prints that text through the dictionary without and with the screen words, the before and after of one take. `--screen-text <file>` takes the screen's text from a file instead of a window; `--screen-out <file>` saves the text read, to replay it later.

### D100. Capture deadlines read an injected clock

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.clock)

What a stop waits out its tail on and a take waits for its next microphone on (0003 D234), and the host time a press, a stop and the ready microphone's staleness are read at: real time but in tests, where a loaded machine running the test slowly would otherwise pass a deadline or find the ready microphone stale. Both stand still while the Mac sleeps, as the microphones do: on a clock that runs on, a take whose next microphone was opening as the lid closed gave it up at the wake.

### D101. Threaded fake stops by waiting for its thread

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (ThreadedSource)

A microphone that delivers from a thread of its own as fast as it can, and whose stop waits for that thread to exit, as `DeviceInput` waits for its consumer's last buffer.

### D102. Capture fixture pins host time

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.capture(_:now:))

A capture whose devices are `sources` by id, bridged to the built-in microphone for Bluetooth, and authorized; at host time `now` when given, so a test that places audio against the present never finds it gone stale on a loaded machine.

### D103. Keep the stream alive in the refusal test

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aSecondStartWhileRunningIsRefused())

Dropping a take's stream ends the take, so this one is kept until the end.

### D104. Stop tests drive their own clock

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.capture(on:tail:clock:release:))

A capture on `microphone` whose stop waits out `tail` on `clock`, released at host time `release`: the test places its audio against the release and moves the time on itself, so a loaded machine running it slowly never passes the stop's deadline.

### D105. Real HAL test needs runner microphone grant

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (theDefaultInputCapturesInTheTakesFormat)

The real HAL path on the default input, where the test runner holds the microphone grant: a take of half a second streams buffers in the take's format.

### D106. Placeholder and label changes keep the box

Where: `Tests/AwaazCoreTests/BoxMemoryTests.swift` (BoxMemoryTests)

T3 Code shows a suggested next prompt as the placeholder, and the thread's title in the label (2026-11-09): the box is the same, only its words changed.

### D107. Test defaults suites live in the temp folder

Where: `Tests/AwaazTestSupport/TestDefaults.swift` (TestDefaults.init)

A path names a suite in the temporary folder: a plain name left an empty plist in ~/Library/Preferences for every test, removePersistentDomain or not (515 of them by 2026-12-07).

### D108. Raw take driven by hand past shaping

Where: `Tests/AwaazCoreTests/TakeMachineTests.swift` (machine)

A machine driven to `stage` along a dictate or rewrite take; a raw take follows the same path only as far as shaping, and is driven by hand after that.

### D110. Dictionary All tab fixture count

Where: `Tests/AwaazE2ETests/DictionaryTests.swift` (allCount)

The fixture's All tab: four replacements (one typed, three learned) and two words.

### D111. Dictionary row label format

Where: `Tests/AwaazE2ETests/DictionaryTests.swift` (rows)

The rows of the list `list` (`replacements`, `snippets`, `neverLearn`) now, top to bottom, by their labels: "heard, written as written. source".

### D112. Return emulated by pressing primary button

Where: `Tests/AwaazE2ETests/DictionaryTests.swift` (addAWordThroughTheSheet)

A word to simply know: Written as alone, which reads Any spelling. Return is the sheet's primary button, pressed through Accessibility.

### D114. E2E tests run serialized

Where: `Tests/AwaazE2ETests/E2ESuite.swift` (E2E)

Every test that drives the app, one at a time: they share the screen, the pasteboard and the E2E bundle id. Each nested suite is a screen or a feature; each test launches its own app on its own throwaway folder and ends it.

### D115. Accessibility reads go live to the app

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (AXElement)

One element of another app's Accessibility tree. Every read goes to the app, so a value read twice can differ; `snapshot` reads the attributes the queries use at once.

### D116. Short Accessibility messaging timeout

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (AXElement.application(_:))

The application element of `pid`, with a short messaging timeout so a busy app fails a read instead of hanging the test.

### D117. label maps to AXDescription

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (label)

AXDescription, which SwiftUI's accessibilityLabel sets.

### D118. AX frames use top left origin

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (frame)

The frame in screen points, origin at the top left of the main screen.

### D119. SwiftUI custom action name format

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (actions)

The action names, the custom ones as SwiftUI reports them (`Name:Copy` and more lines).

### D120. Snapshot reads attributes in one round trip

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (snapshot)

The attributes a query reads, in one round trip to the app.

### D121. The harness never runs AXRaise

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (AXElement.perform(_:))

Runs an action: AXPress, AXConfirm, AXCancel, AXIncrement and the rest. The harness never runs AXRaise, which would order a window in front of the person's.

### D122. Some press errors mean the press worked

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (AXElement.settledPressErrors)

The errors a press that worked can still return: the action closed or replaced the element (a confirmation's button, a link to another page), or the reply waited past the timeout. The caller waits for the press's effect instead.

### D123. Row selection tolerates settled errors

Where: `Tests/AwaazE2ETests/Harness/AXElement.swift` (AXElement.setSelected(_:))

Selects a row, as a click would. A selection that swaps the page in front can answer with an error though it worked, so the caller waits for its effect.

### D124. AXSnapshot read once for pure queries

Where: `Tests/AwaazE2ETests/Harness/AXQuery.swift` (AXSnapshot)

What one Accessibility element reports, read once, so queries and layout checks are pure.

### D125. label maps to AXDescription

Where: `Tests/AwaazE2ETests/Harness/AXQuery.swift` (label)

AXDescription, the label SwiftUI's accessibilityLabel sets.

### D126. Layout rules use AX coordinates

Where: `Tests/AwaazE2ETests/Harness/AXQuery.swift` (Layout)

The layout rules the screenshots are checked by, on frames in screen points with the origin at the top left, as Accessibility reports them.

### D127. Containment slack for hairlines and shadows

Where: `Tests/AwaazE2ETests/Harness/AXQuery.swift` (contains)

Whether `inner` lies within `outer`, allowing `slack` points for hairlines and shadows.

### D128. Squeezed text heuristic

Where: `Tests/AwaazE2ETests/Harness/AXQuery.swift` (squeezed)

The texts among `texts` broken a few letters to a line: a sliver narrower than `narrowest` points and taller than `lines` lines, inside `content` (text scrolled out of sight has no frame worth judging).

### D129. Key gap inside tap and lock windows

Where: `Tests/AwaazE2ETests/Harness/AppSession+Hotkey.swift` (keyGap)

The gap between two keys of a burst: well inside a tap and a lock window, as a quick hand makes them.

### D130. Key bursts are timed ahead in order

Where: `Tests/AwaazE2ETests/Harness/AppSession+Hotkey.swift` (AppSession.nextKeyTime)

When the next key may go down: a burst's keys are timed ahead of now, and the next burst starts after them, as the decoder reads the times in order.

### D131. Posted keys reach only the E2E app

Where: `Tests/AwaazE2ETests/Harness/AppSession+Hotkey.swift` (AppSession.keys(_:))

Posts `steps` to this launch's hotkey as one burst, a key every `keyGap` from now on the uptime clock, so they reach the app's key reader together and in order, ahead of the app, as a burst of real keys reaches the tap. Only the E2E app listens; nothing reaches the keyboard, the event stream or another app.

### D132. E2E session runs on a throwaway folder

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession)

One launch of Awaaz E2E.app on a throwaway folder: the store, the takes' audio and the key live in `root`, the settings in the E2E bundle's own defaults domain, which the app wipes for a fresh folder. The session tracks its own process id and only ever ends that process.

### D133. Process liveness asked of the kernel

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.isRunning)

Whether the process is alive, asked of the kernel: NSRunningApplication's view of it trails, and once said a live app had ended, which left it running after its test.

### D134. Windowless launches tolerate a full-screen app

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.launch(_:appearance:opensWindow:arguments:))

Launches a fresh app for the test `name`, seeded with the fixture around now, with its window open on Today, or with no window when `opensWindow` is false: such a launch needs no Accessibility view of a window, so it runs with a full-screen app in front, and is ready once the app has written how many takes it holds. `arguments` go to the app after the harness's own.

### D135. Stray cleanup ends only the E2E bundle

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (endStrays)

Ends any E2E app a crashed run left behind: only the E2E bundle, never Awaaz or Dev.

### D136. Launch the E2E app without activating it

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.start(opensWindow:))

Launches the bundle through Launch Services without activating it: its windows open behind the app in front and never take the focus. Nothing in the harness activates it later, raises its windows or brings another app forward.

### D137. E2E app must never take the focus

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.expectInBackground(_:sourceLocation:))

Records an issue when the app under test has the keyboard focus: the run drives it in the background, so the person's app must keep the focus throughout.

### D138. Reopen through Launch Services

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (reopen)

Opens the app again as Finder or Spotlight would, without activating it: Launch Services hands the running instance a reopen event.

### D139. Store readiness signalled by takes file

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (waitForStore)

Waits until the store is open and seeded and the hotkey listens: the app has written how many takes it holds.

### D140. Terminate with SIGTERM then SIGKILL

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (terminate)

Ends the app gracefully, the way Quit would not: a SIGTERM, which the app does not handle, then a SIGKILL if it lingers. Only this session's process is touched.

### D141. Relaunch keeps store and settings

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (relaunch)

Ends the app and starts it again on the same folder, which keeps the store and settings.

### D142. Skip when the window lands on another Space

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.mainWindow(timeout:))

The person went full screen after the launch: the window sits on the desktop Space, where Accessibility cannot see it.

### D143. Window journeys skip behind full-screen apps

Where: `Tests/AwaazE2ETests/Harness/Skip.swift` (Skip.becauseFullScreen(_:))

Why a window journey skips while a full-screen app is in front. It never leaves full screen for the person and never puts its window on their full-screen Space: macOS shows another app's window there only above the full-screen app (tried 2026-11-18).

### D144. Enter text through the field editor

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.enter(_:into:))

Writes `text` into `field` through Accessibility, replacing what it holds, without a key. The field is focused and its whole text selected, then the selection is replaced, which goes through the field editor, so a SwiftUI binding hears it as it hears typing; a field that takes no selected-text write gets its AXValue set instead. Focusing a field makes it the first responder of its window; it does not bring the app in front.

### D145. Menu items pressed through Accessibility

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.pressMenuItem(_:identifier:))

Presses the main menu's item at `path` through Accessibility, as its shortcut would, without bringing the app in front. An item that acts on the key window (Undo, Delete) may do nothing while the app is in the background, so the caller waits for its effect with `waitOrSkip`.

### D146. Background-only steps skip instead of fail

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.waitOrSkip(_:because:timeout:_:))

Waits for `effect`, and when it does not come within `timeout`, cancels the test, which reports it skipped with `reason`, instead of failing it. For steps a background app may not answer: keys posted to its process, and menu items that act on its key window.

### D147. Keys posted to the process only

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.keysToProcess(_:flags:focusing:expecting:timeout:_:))

Posts `keys` to the app's process only (`CGEvent.postToPid`, never the HID or session event tap), after focusing `element` through Accessibility when one is given, and waits for `effect`. A process that is not the active app may drop keys, so the test skips rather than fails when the effect does not come; such tests carry `.keysToProcess`.

### D148. Sheets are searched across the app

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.sheet(_:timeout:))

The sheet `id` (an AwaazSheet's identifier, such as `dictionary.addWord.sheet`), which sits in a sheet window of its own, so it is looked for across the app.

### D149. Return emulated by pressing primary button

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (confirmSheet)

Return on a sheet: presses its primary button `button` once it is on, and waits for the sheet `id` to go.

### D150. Escape emulated by pressing Cancel

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (cancelSheet)

Escape on a sheet, through its Cancel button, `<id>.cancel`; waits for it to go.

### D151. Status menu read without opening

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (statusMenuItems)

The items of the menu bar item's menu, read without opening it.

### D152. Main menu read from AXMenuBar

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.mainMenuItem(_:identifier:))

The main menu's item at `path`, by titles from the menu bar down; the last step also matches `identifier`, the item's action such as `undo:`, when one is given. Read from the app's AXMenuBar, which answers whether or not the app is in front.

### D153. Screenshot waits for two agreeing captures

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (screenshot)

Captures `window` as `<name>-<appearance>.png` in the test's folder, once two captures in a row agree, compares it with the reference (or records it under AWAAZ_E2E_RECORD=1), and returns the full size file. The Privacy capture masks the machine-specific store path using the text's Accessibility frame, and is not compared (D326). The Privacy journey separately checks that the unmasked path names this run's store.

### D154. Wait for window frame and server to agree

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.screenshot(_:window:comparesWithReference:sourceLocation:))

A window that just changed size settles before its frame and the window server's agree.

### D155. withApp contract

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (withApp)

Runs `body` against a fresh app and ends it whatever happens, dumping the window's tree when the body throws, and records an issue when the app ends the test with the focus. `arguments` gives extra launch arguments from the throwaway folder.

### D156. E2E runs drive the app in background

Where: `Tests/AwaazE2ETests/Harness/E2EEnvironment.swift` (E2EEnvironment)

How an end-to-end run is set up, from the environment script/e2e.sh exports. Every test that launches the app carries `.e2e`, so a plain `swift test` skips them and never opens a window. An E2E run drives the app in the background: it is launched without activation and driven only through Accessibility actions and attribute writes on its own elements, and through keys posted to its process alone, never through the keyboard or mouse event stream.

### D157. E2E bundle id only the harness launches

Where: `Tests/AwaazE2ETests/Harness/E2EEnvironment.swift` (E2EEnvironment.bundleID)

The E2E bundle's id, which only this harness launches.

### D158. Process-posted keys may drop, tests skip

Where: `Tests/AwaazE2ETests/Harness/E2EEnvironment.swift` (Tag.keysToProcess)

A test of behaviour that exists only as keys (arrow keys in a list, Return on a row, Escape and Tab in a sheet), posted to the app's process with `CGEvent.postToPid`. It may be flaky: an app in the background can drop such keys, and the test then skips. `KeysToProcessTagTests` fails on an E2E test whose body calls `keysToProcess` without the tag.

### D159. PixelImage pixel format

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (PixelImage)

An image as 8-bit RGBA pixels in sRGB, row by row from the top.

### D160. Screenshots scaled to a fixed width

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (PixelImage.init(_:width:))

`image` drawn at `width` pixels wide, its aspect kept, so screenshots from any display compare and the references stay small.

### D161. Image diff compares small scaled copies

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (ImageDiff)

Compares a screenshot with its reference. Both are scaled to the same small width first, so one pixel of text moving is noise and a page laid out differently is not.

### D162. meanDifference range 0 to 1

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (meanDifference)

The mean difference of every colour channel, 0 for the same image, 1 for black against white.

### D163. Different size fails on its own

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (sameSize)

Whether the two had the same size; a different size is a failure on its own.

### D164. Screenshot tolerance covers run-to-run noise

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (ImageDiff.Tolerance)

How much two screenshots of the same screen may differ: the date line, the blinking caret, the now marker and antialiasing move a little between runs.

### D165. Changed threshold is out of 1

Where: `Tests/AwaazE2ETests/Harness/ImageDiff.swift` (changedThreshold)

How far apart a channel must be for its pixel to count as changed, out of 1.

### D166. Pasteboard restored only if unchanged

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (ClipboardGuard)

The general pasteboard as it was before the app under test copied something, put back afterwards: the pasteboard is the person's, not the test's. The tests only read it; the one write is the restore, and only while the pasteboard still holds what the app copied, so anything the person copied meanwhile stays.

### D167. changeCount moves on every write

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (changeCount)

The pasteboard's change count, which moves on every write.

### D168. Restore pasteboard only if still ours

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (restore)

Puts the saved items back, only while the pasteboard holds `copied`, the text the app under test put there.

### D169. Test keys posted only to the app

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (Keyboard)

Key presses posted straight to one process with `CGEvent.postToPid`, so they reach the app under test and nothing else, whatever is in front. Nothing here posts to the HID or session event tap. A process that is not the active app may drop them (it has no key window), so every test that uses them carries `.keysToProcess` and skips when they do not arrive.

### D170. Front app read from system-wide AX element

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (SystemFocus)

The app with the keyboard focus, asked of Accessibility's system-wide element, which reads the window server live rather than a cached notification.

### D171. No window journey over full-screen apps

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (SystemFocus.fullScreenApp)

The name of the app in front when its focused window is full screen, nil otherwise. Accessibility lists only the windows on the Space in front, and macOS shows another app's window on a full-screen app's Space only above it, on the person's screen, so no window journey can run then.

### D172. Window screenshots via ScreenCaptureKit by id

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (Screenshot)

Window screenshots through ScreenCaptureKit, of one window by its window server id: the window is read whatever covers it, so nothing comes to the front to be captured, and nothing else on the screen is in the picture.

### D173. Window lookup at any level for pill

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (Screenshot.windowID(pid:frame:))

The window server's id for the window of `pid` at `frame`, at any level: the pill floats above the normal windows.

### D174. Detect windows opened on another Space

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (Screenshot.hasWindowOffScreen(pid:))

Whether `pid` has a window the window server knows but is not showing, as it does for a window opened on a desktop Space while a full-screen app's Space is in front.

### D175. E2E waits poll, never fixed sleep

Where: `Tests/AwaazE2ETests/Harness/Wait.swift` (Wait)

Waits on a condition by polling it, never on a fixed sleep: the app answers through Accessibility and the window server, which give no event to wait for from outside. `RealTimeWaitsTests` fails on a sleep or read of the real clock anywhere else in the E2E tests, unless it is listed there with why.

### D176. 50 ms poll interval

Where: `Tests/AwaazE2ETests/Harness/Wait.swift` (poll)

The poll interval: short, so a test runs about as fast as the app does.

### D177. Harness tests run in every swift test

Where: `Tests/AwaazE2ETests/HarnessTests.swift` (AXQueryTests)

The harness's own pieces, which run in every `swift test` without launching anything.

### D178. Hotkey E2E uses real core with fakes

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (Hotkey suite)

The core take in the running app: keys posted to its hotkey, a tone for its microphone, fixed words for its recognizer, and a pretend field it pastes into, whose landing log says what each take would have written. The decoder, the coordinator, shaping, the store and the pill are the real ones. The journeys open no window, so they run with a full-screen app in front: they read the pill, which shows over every Space, the landing log, and the count of stored takes the app writes. Most journeys turn Tap to start and stop off, so a double tap is the lock gesture; the `aTap` and `aToggled` ones keep it on, as it is by default, so a tap locks a take and the next tap stops it.

### D179. Leaks scan only the E2E app

Where: `Tests/AwaazE2ETests/LeaksTests.swift` (Leaks)

No memory leaks after the window has shown every page, twice: `leaks` scans the live app's heap for blocks nothing points to any more. The E2E app is signed to let it attach (script/build.sh); Awaaz and Awaaz Dev are not, and are never scanned, as the scan suspends the app and its watchdog would take that for a freeze.

### D180. leaks exit 1 means leaks found

Where: `Tests/AwaazE2ETests/LeaksTests.swift` (Leaks.everyPageTwiceLeaksNothing)

1 is leaks found; anything else is leaks failing to scan, which is no pass.

### D181. leaks exit status meaning

Where: `Tests/AwaazE2ETests/LeaksTests.swift` (leaks)

Runs `leaks` on `pid`: its exit status, 0 for none and 1 for some, and its report.

### D182. Export uses --e2e-export not panel

Where: `Tests/AwaazE2ETests/PrivacyTests.swift` (Privacy.exportEverythingWritesTheArchive)

Export All writes into the folder `--e2e-export` names, which the app takes in place of its folder panel, so no system panel is shown or driven.

### D183. Cmd-comma emulated through app menu

Where: `Tests/AwaazE2ETests/ShellTests.swift` (opensFromTheAppMenu)

Cmd-comma is the app menu's Settings item, pressed through Accessibility: the main window on the Settings page, its sidebar row selected.

### D185. E2E launch at login only remembered

Where: `Tests/AwaazE2ETests/ShellTests.swift` (Shell launch at login test)

E2E mode only remembers the choice: a real registration would show its error. System Events is not asked for the login items: that would put an Automation consent dialog in front of the person.

### D186. Takes row found by frame

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes.row(_:holding:))

SwiftUI's parent links can name the day header's row for the first take, so the row is the one whose frame holds the text.

### D187. Takes counted by rows not texts

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes.listedTakes(_:))

How many takes the list holds: its rows, less the day headers and the quiet rules between takes. A row scrolled out of sight can lack its text, so the rows are counted, not the texts.

### D188. Day header height threshold

Where: `Tests/AwaazE2ETests/TakesTests.swift` (dayHeaderHeight)

The day headings' rows and the quiet rules are shorter than any take's.

### D189. Filter pop-up not driven in E2E

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes.theFilterStartsOnAllApps)

The filter is a pop-up, whose menu a background app cannot be made to open through Accessibility; what it lists and how it narrows the list are the model's, covered by `MissedTakeTests`. Here: it is there, on All apps, over every take.

### D190. Only the day in view counted

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes list count test)

Rows the list puts back below the window keep an estimated height until they scroll in, so only the day in view can be counted by height here.

### D191. Undo half skips without key window

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes.deleteRemovesATakeAndUndoPutsItBack)

Delete on the open take removes it at once; Undo (Cmd-Z) is the Edit menu's item, pressed through Accessibility. Undo acts on the key window, which an app in the background may not have, so that half skips when the take does not come back.

### D192. Edit Delete test skips if unrouted

Where: `Tests/AwaazE2ETests/TakesTests.swift` (Takes.editDeleteDeletesTheOpenTake)

The Delete key is the Edit menu's Delete, which reaches the list's delete command when the list is the key window's focus, and deletes the open take at once. Skips when an app in the background does not route it there.

### D193. Today fixture words per minute

Where: `Tests/AwaazE2ETests/TodayTests.swift` (Today figures test)

52 words over 66 s of speech is 47 a minute.

### D194. Paste again falls back without AX grant

Where: `Tests/AwaazE2ETests/TodayTests.swift` (Today.pasteAgainFallsBackToTheClipboard)

The E2E bundle has no Accessibility grant of its own (it is a new bundle id, and a grant needs a person in System Settings), so Paste again cannot read a focused field and takes its clipboard fallback: the take's text on the general pasteboard, which the test only reads, and the caption under the take. No other app is opened or brought forward to paste into.

### D195. Automated layout checks of every page

Where: `Tests/AwaazE2ETests/VisualTests.swift` (VisualChecks)

The automated half of "the UI is fine": every primary control of a page sits inside the window, under the toolbar, clear of the traffic lights and of each other, with the label it should have; and every screen is captured and compared with its reference.

### D196. Primary controls visible at every size

Where: `Tests/AwaazE2ETests/VisualTests.swift` (primaryControls)

The controls a page cannot do without, which must be fully visible at any window size.

### D197. Microphone settings captured, not compared

Where: `Tests/AwaazE2ETests/VisualTests.swift` (Visual settings screenshots)

Microphone lists this Mac's inputs, which come and go (AirPods), so its height is the Mac's, not the app's: captured, never compared.

### D198. Fixed throwaway home for E2E app

Where: `Tests/AwaazE2ETests/VisualTests.swift` (Visual launch)

Belt and braces: were the guard ever broken, the app would still only see a throwaway home.

### D199. Fake field uses UTF-16 offsets

Where: `Tests/AwaazInsertTests/FakeField.swift` (FakeField)

A text field in memory, edited by UTF-16 offsets the way Accessibility counts them. Every edit leaves the caret after the inserted text, as typing does.

### D200. Rejected write clears pasteboard first

Where: `Tests/AwaazInsertTests/FakePasteboard.swift` (FakePasteboard.rejectNextWrite)

Rejects one write the way the general pasteboard does: cleared first, then refused.

### D201. Layout tests never change input source

Where: `Tests/AwaazInsertTests/KeyLayoutTests.swift` (KeyLayoutTests)

Real system layouts loaded by input source id; the selected input source is never changed.

### D203. Harness paste mirrors the app's order

Where: `Tests/AwaazInsertTests/WatchHarness.swift` (WatchHarness.paste)

Pastes as Awaaz does: the own write is announced, Cmd+V lands, the watch begins and the field reports the change.

### D204. Send modeled as key down and empty field

Where: `Tests/AwaazInsertTests/WatchHarness.swift` (send)

Enter sends the message: a key down, and the field empties.

### D205. Fake app edits have no key or mouse

Where: `Tests/AwaazInsertTests/WatchHarness.swift` (WatchHarness.appReplaces)

Other software replaces `range` with `text`, with no key or mouse down.

### D206. FakeWhole words show their source take

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (FakeWhole)

A whole-take pass that hears a loud stretch as "alpha" and a quieter one as "bravo", one word a second from 0.1 s, so a word of one take found in another shows where it came from. With `holdsFirst` its first call waits for `gate`. `returned` gets one element as each call returns.

### D207. Cancel count read runs after cancel

Where: `Tests/AwaazParakeetTests/AbandonedFinishTests.swift` (AbandonedFinishTests.cancels(_:in:))

Waits until `recognizer` has seen `count` cancels: each runs on the actor up to its first wait before this read can run there.

### D208. FakeServer answers in process per host

Where: `Tests/AwaazParakeetTests/FakeServer.swift` (FakeServer)

A web server inside the test process: a URLProtocol that answers every request of a session configured with it, from the replies a test registers for a host of its own, so tests run side by side without network.

### D209. FakeServer sends a body in eight pieces, paced by the client when a test needs it

Where: `Tests/AwaazParakeetTests/FakeServer.swift` (FakeServer.startLoading, FakeServer.Pace), `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (pacing)

The body goes out in eight pieces on the loading thread the protocol was started on, not the main thread or a test's. A test that needs the pieces apart (progress between 0 and 1, a part file holding bytes when the connection drops) gives the reply a `Pace`: after each piece the loading thread waits until the test has seen the downloader report progress from it, so the next piece or the failure comes only after the one before was written. The pieces used to be 5 ms apart on the wall clock instead, and under Thread Sanitizer, and once without it on a loaded runner (#18), URLSession handed several to the client as one or dropped the last ones before the failure, so no fraction between 0 and 1 showed and the resume asked from byte 0 (2026-12-07). Every piece is at least an eighth of the body, so each one moves the reported percentage and its wait always ends.

### D210. Fixture packed like package-model.sh

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (packed)

A small model packed as script/package-model.sh packs one, and its pin.

### D211. Random weights make a large archive

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests.packed)

Random, so the archive is as large as the weights and arrives in many pieces.

### D212. Archive tool awaited without blocking

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests.packed)

Waited for without blocking a thread: tests beside this one time real work.

### D213. First download state may be stale

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests.states(of:))

The first is the state before the start, which may be the last run's failure.

### D214. Relaunch tests fake every side effect

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests)

The helper's decisions with the app's ending, the clock and the relaunch faked: no process is spawned and nothing is opened, and the history lives in a throwaway defaults suite.

### D215. Folder lock tests never touch a real store

Where: `Tests/AwaazStoreTests/FolderLockTests.swift` (FolderLockTests)

The store folder made owner only, in a temporary folder: nothing here touches a real one.

### D216. Fixture week starts Monday 29 September 2025

Where: `Tests/AwaazStoreTests/TakeStatsTests.swift` (monday)

Monday 29 September 2025, midnight UTC: the start of a week.

### D217. TestClock written in house

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock)

A clock that moves only when a test moves it, for the coordinator's deadlines, the pill's holds and the microphone's release tail: a sleep on it waits until `advance` or `run` reaches its deadline, so a test never waits on real time for a hold to pass, and a deadline never fires because a loaded machine (or a sanitizer) ran the real work slowly. Written here rather than taken from swift-clocks: its TestClock finds new sleepers only by yielding a fixed number of times, where `run` here waits for a due sleeper on real time, which holds up under a 15 times slower sanitizer run, and it brings two more packages for one small type. `advance` here yields a fixed number of times too (D219), for the same missing API.

### D218. A sleeper checks for a cancel under the lock it registers with

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock.register, TestClock.init), `Tests/AwaazTests/TestClockCancelTests.swift` (TestClockCancelTests)

A cancel sets the task's flag and then runs its handler, which takes the clock's lock to end the sleeper. The sleeper reads the flag inside that same lock, so either it sees the cancel and ends at once, or the handler finds it registered and ends it. It used to read the flag just before taking the lock, and a cancel that landed between the two found no sleeper to end, while the sleeper registered anyway and slept until the test stopped the clock. A take's finish cancels its spare budget sleeps once the transcript is in and then waits for them, so a leaked one held the take in finalizing until the test gave up: under Address Sanitizer on a GitHub runner, `aStalePutBackLeavesANewerTakesPillAlone` (run 48155773861) and `aLearnedRuleIsAnnouncedAfterNoticesGoQuiet` (run 48181520351) each left a take finalizing with one `liveFinish` sleep pending, and in the second a sample showed the pool idle and the take never logged its move to shaping. `TestClock(beforeRegistering:)` runs a closure in that gap, and `TestClockCancelTests` cancels the task there, which leaked the sleeper every time before this and ends it now. The test counts the closure's runs, so a clock that stops calling it fails by name and not only through the sleeper it leaks. `aSleepCancelledBeforeItStartsNeverReachesTheHook` cancels a task before its sleep starts and expects no run: the closure has to stay after the sleep's first check for a cancel (`Task.checkCancellation` as the sleep starts), since a cancel made before that check is ended by it, and the test above would then pass with the check under the lock gone.

### D219. Advance lets main actor run per wake

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock.advance(by:), TestClock.wakeNext, TestClock.init), `Tests/AwaazTests/TestClockAdvanceTests.swift` (TestClockAdvanceTests)

Moves the clock on by `duration`, waking each sleep due on the way in deadline order and letting the main actor run after each, so a sleep a woken task starts within the span is usually woken too. It lets them run by yielding a fixed 20 times, because Swift Concurrency has no public way to learn that every task a wake resumed has suspended again or finished: the executor is opaque, and the only hooks into it (`swift_task_enqueueGlobal_hook`) are private runtime API that changes scheduling for the whole test process (issue #48, closed for this reason). The yields are a courtesy, not a promise: on a loaded runner the woken task can run after `advance` has returned. So a test that checks what a wake did waits for it, with `eventually` on the effect or with `run(until:)`, and reads state right after an `advance` only to check that nothing has happened yet while nothing is due (D408). A source scan cannot hold tests to this: a check that nothing has happened yet reads the same as a check of what a wake did (`#expect(preview.phase == .inserted)` 1 ms before a hold ends, `#expect(preview.phase == .idle)` after it), and of the 88 `advance` calls under Tests/ on 2026-12-09, 42 are followed by a plain read of the first kind or of the clock itself. `TestClock(wakesLate: true)` (D408) holds a suite to it instead.

When nothing more is due by the target, the same lock that found nothing moves the clock to the target. `advance` used to look and move under two separate locks, and a sleep that started between them, due at or before the target, was listed against the old time and then left waiting past its deadline until the clock moved again. `TestClock(afterLastWake:)` runs a closure at that point, and `TestClockAdvanceTests` starts a sleep there that is due at the target, which was left waiting every time before this and now ends at once.

### D220. TestClock.run never jumps during real work

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock.run)

Moves the clock on from one sleep's deadline to the next, at most `budget` in all, until `condition` holds; returns whether it held. When no sleep is due within the budget, the awaited work is real, so it waits on real time, up to `realWorkGiveUp` (D319), for the condition or a new sleep; with `stepping`, it moves the clock on by that step instead, for code that reads the clock while it polls on real time. The clock never jumps while real work could still change what is due.

### D221. Stop ends sleeps to free captures

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock.stop, TestClock.register), `Tests/AwaazTests/TestClockStopTests.swift` (TestClockStopTests)

Ends every sleep still waiting, as cancelled, for a test that is over: a task asleep on a clock no test will move again would hold what it captured, a coordinator and its store, until the process exits. A sleep that starts after `stop` ends the same way at once: `stop` marks the clock stopped under the lock a sleep registers with, and the sleep reads the mark there. Before this, a task that went back to sleep after the test was over, which a sleep ended by `stop` and caught with `try?` can do, was listed on the clock and never woken; `TestClockStopTests` starts a sleep on a stopped clock, which was left waiting every time before this. Code that catches the end of a sleep and sleeps again in a loop, with no other way out and on a clock that no longer moves, now spins instead of waiting forever; on 2026-12-09 the only such loop under Sources/ is `MicrophoneCapture.stop`'s wait for the release tail, and no test that drives it stops its clock.

### D222. Regex made at each use

Where: `Tests/AwaazTests/AwaitInWriteTests.swift` (AwaitInWriteTests.pattern); `Tests/AwaazTests/BlockingCallsTests.swift` (BlockingCallsTests.pattern)

Made at each use: a regex is not Sendable, so a nonisolated suite cannot keep one.

### D223. Source scan skips files and splits fast

Where: `Tests/AwaazTests/AwaitInWriteTests.swift` (AwaitInWriteTests)

A file with no match anywhere is passed over in one search, and lines are split by Foundation: line by line with Swift's own split, the scan took 30 s.

### D224. say awaited without blocking

Where: `Tests/AwaazTests/BluetoothTakeTests.swift` (BluetoothTakeTests.speech(at:))

The sentence spoken by `say`, as mono Float32 at `rate`. `say` runs once and is awaited without blocking a thread, since the final pass's timing tests share the pool.

### D225. Fixture now is 9:41 Sunday 4 October 2026

Where: `Tests/AwaazTests/DictionaryLearnSummaryTests.swift` (now); `Tests/AwaazTests/DictionaryRowsTests.swift` (now)

9:41 on Sunday 4 October 2026, UTC.

### D226. Carry run never touches clipboard

Where: `Tests/AwaazTests/E2ECarryTests.swift` (E2ECarryTests)

An `--e2e-carry` run is driven live on the person's Mac, so nothing it copies or pastes may reach their clipboard, and it lands takes only by a click.

### D227. Copy writes to the given clipboard

Where: `Tests/AwaazTests/E2ECarryTests.swift` (copyWritesAPlainCopyToItsClipboard)

The window's Copy buttons go through `Clipboard`, which writes a plain copy to the clipboard it is given; outside a carry run that is the person's.

### D228. Tuesday fixture spans week edges

Where: `Tests/AwaazTests/E2EModeTests.swift` (E2EModeTests.now)

A Tuesday afternoon, so the week holds today and yesterday but not three days ago.

### D229. Watchdog tested on a private queue

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (HangWatchdogTests)

The watchdog over a private queue standing in for the main one: blocking the real main thread here would stall every other suite running beside it. Its time is a `StepTime` the test moves, so a stall is a reading moved past the limit, not seconds of a blocked queue.

### D230. Fixture at noon avoids midnight

Where: `Tests/AwaazTests/HistoryQuietGapTests.swift` (HistoryQuietGapTests.noon)

Noon of a fixed day, so no pair below crosses midnight.

### D231. Test hotkey shipped by no app

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.hotkey)

A key neither Awaaz nor Awaaz Dev ships with, so the tests never share a key with a real app. The test host runs unbundled, which never yields its key to a running Awaaz.

### D232. Characters stand in for menu font points

Where: `Tests/AwaazTests/LastTakeSummaryTests.swift` (LastTakeSummaryTests.firstLine)

A width in characters stands in for the menu font's points.

### D233. Fake other audio silent by default

Where: `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.Rig); `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.withRig); `Tests/AwaazTests/TakeDeadlineTests.swift` (TakeDeadlineTests.Rig)

Never the Mac's own audio: muting is on by default.

### D234. Test waits until take is stored

Where: `Tests/AwaazTests/OtherAudioTakeTests.swift` (OtherAudioTakeTests)

A test may end once the audio is unmuted, with its take still being written and stored; it waits that out, so the take never outlives it.

### D235. Source scan skips comments, off main

Where: `Tests/AwaazTests/SourceScan.swift` (SourceScan)

Counts lines of code under Sources that match a pattern, by file relative to Sources, for the tests that make every risky call a reviewed one. Comment lines never count. Off the main actor, so a scan never holds up the main actor tests running beside it.

### D236. Source scan uses Foundation line split

Where: `Tests/AwaazTests/SourceScan.swift` (SourceScan.count)

A file with no match anywhere is passed over in one search, and lines are split by Foundation, many times faster than Swift's own split in a debug build.

### D237. Clock holds until take stored

Where: `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.finish)

Waits for the released take to be the `stored`th in the store and for the coordinator to hold no take in flight, then moves the clock through the pill's hold until it goes. The clock stays put until then, so no deadline of the take's can fire while the fakes are still at work. The take is stored before its session ends, and an undo while a take is in flight is ignored: under Thread Sanitizer on 2026-11-24 a test's undo arrived in that gap and never reached the field.

### D238. Deadline tests run behind the router

Where: `Tests/AwaazTests/TakeDeadlineTests.swift` (TakeDeadlineTests.Rig)

Behind the router the app uses, which has its own idea of the engine in use.

### D239. eventually only for real work

Where: `Tests/AwaazTestSupport/Eventually.swift` (eventually)

Polls a condition on the caller's actor until it holds or `realWorkGiveUp` passes (D319); returns whether it held. For waits on real work only: a wait on a deadline or a hold moves a `TestClock`. One copy serves every target, where each had its own shorter give-up (2 s in AwaazInsertTests, 3 s in AwaazAudioTests).

### D240. FakeCapture is one device

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeCapture)

A microphone that hands over `seconds` of a 16 kHz tone at once and then stays open until `stop`, as a held key would. It is one device, as the real one is: a start while it runs throws, and is counted, and every take runs on it whatever device was asked for.

### D241. Amplitude 0.001 is below speech floor

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeCapture.init)

A tone of `seconds` at `amplitude`; 0.001 is under the speech floor, a tap's room noise. A stop reports `device`, with `bridged` as the bridge's share of the take.

### D242. FakeRecognizer strict as the real one

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer)

A live recognizer that commits its take's text as soon as it starts and returns it from `finish`: `live` for every take, or the next of `takes` for each. Strict as the real one is about what the stream promises: a start while a session is open throws, and a buffer fed before a session started, after it finished, or in another format than the session's first is counted. Buffers after a cancel are not: Escape races the pump by design.

### D244. Fake cancel mirrors Unified's reset

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer.holdsCancels)

Whether `cancel` holds an open session until the test calls `endCancels`, as Unified's waits for the fed work and resets the models. Meanwhile a finish in flight throws at once, as Unified's does once it finds its take cancelled, and so does a finish whose own task is cancelled, so a cancelled remote request's cancel is held whichever of the two runs first (ADR 0001 D75); the session stays open, so a start throws. The test ends the hold once the next take is waiting on it, where a cancel that lasted a second of real time let a slow run reach the next take after the cancel had ended, and so never test the wait.

### D246. Slow finishes ended at test end

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer.endSlowFinishes)

Returns every slow finish still waiting, and lets every held cancel go. A take dropped behind one abandons it, as the coordinator does a real stuck finish, and it would otherwise hold the coordinator and its store until the process exits.

### D247. FakeWatcher delivers like the watcher thread

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeWatcher)

A field watcher that watches nothing: it notes what it was asked, and a test hands the coordinator a watch's result through `deliver`, as the watcher thread would.

### D248. Spell checker knows no word

Where: `Tests/AwaazTests/TakeFakes.swift` (KnowingSpellChecker.knows)

No heard word is real English to it, so one fix of an uncommon word is enough.

### D249. Late focus modeled on Electron

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeLanding.focusArrivesOnCheck)

The check, counted from 1, from which a click is in its field: an app that moves the focus a moment after the click, as Electron's do.

### D250. Fixture dates sit at local noon

Where: `Tests/AwaazTests/TakeLineTests.swift` (TakeLineTests.october2)

2 October, noon here, so the line's day reads "2 Oct" in any time zone.

### D251. Locale uses narrow no-break space

Where: `Tests/AwaazTests/TodaySummaryTests.swift` (TodaySummaryTests week test)

The locale puts a narrow no-break space before AM.

### D252. Dictionary benchmark is read by hand

Where: `Tests/AwaazUITests/DictionaryBenchmark.swift` (DictionaryBenchmark)

What the Dictionary page costs with a long list, offscreen: opening it, scrolling it top to bottom and back, and typing a search. Prints its numbers; run it with `AWAAZ_BENCH=1 swift test --filter DictionaryBenchmark` before and after a change. It asserts nothing about cost, which is read and compared by hand.

### D253. Benchmark turns the run loop

Where: `Tests/AwaazUITests/DictionaryBenchmark.swift` (DictionaryBenchmark.turn); `Tests/AwaazUITests/TakesBenchmark.swift` (TakesBenchmark.turn)

One layout pass and one turn of the run loop, so SwiftUI's updates run.

### D254. Benchmark counts instructions not time

Where: `Tests/AwaazUITests/DictionaryBenchmark.swift` (DictionaryBenchmark.cost)

The instructions `body` cost this process: unlike time, a busy Mac does not change it.

### D255. Onboarding snapshot pinned to window size

Where: `Tests/AwaazUITests/EnglishModelSnapshotTests.swift` (EnglishModelSnapshots)

Pinned to the window's size, as OnboardingWindow's hosting view is: unpinned, the view's open height grows the render past it.

### D256. Feature tests drive views with ViewInspector

Where: `Tests/AwaazUITests/FeatureTests.swift` (Features)

The windows' controls driven through their views with ViewInspector, which reads a view's body without rendering it: find a button by identifier or title, tap it, and check what the models and the store did. Nothing that copies to the clipboard, opens a window or a panel, or registers a login item is tapped.

### D257. Dotted names mark drawn children

Where: `Tests/AwaazUITests/Harness/DrawnLayout.swift` (DrawnLayout)

Where the named elements of one render sit, read from their `layoutProbe`s after layout, in the render's points with the origin at the top left: the card and what is drawn on it. A name with a dot is a child of the name before it: `done.esc` is the esc keycap inside Done.

### D258. Overlap allowance is half a point

Where: `Tests/AwaazUITests/Harness/DrawnLayout.swift` (LayoutRules.overlapAllowance)

The thickest overlap that does not count, for two frames that meet in the half point antialiasing blurs. The 2 pt countdown bar that ran under Done (2026-11-12) is well past it.

### D259. Layout noise of 0.01 points

Where: `Tests/AwaazUITests/Harness/DrawnLayout.swift` (noise)

Floating point noise in a laid out frame; the containment and clearance rules hold to it.

### D260. Card edge clearance is 4 pt

Where: `Tests/AwaazUITests/Harness/DrawnLayout.swift` (LayoutRules.edge)

The least room between an element and the card's edge. The sides are the card's own padding, `Brand.Panel.paddingHorizontal`. Top and bottom are 4 pt: the tallest element in the caption row, Done at 22 pt in the 32 pt row, leaves 5, and anything taller or lower than that reads as resting on the edge.

### D261. Read keyboard shortcuts from modifiers

Where: `Tests/AwaazUITests/Harness/Inspection.swift` (InspectableView.keyboardShortcut)

What ViewInspector does not read on its own: the keyboard shortcut a view carries. SwiftUI writes it as an environment value on the button, which ViewInspector keeps with the view's other modifiers.

### D262. Detect searchable via SearchModifier

Where: `Tests/AwaazUITests/Harness/Inspection.swift` (InspectableView.hasSearchable)

Whether this view or any under it carries `.searchable`, the window toolbar's search field: SwiftUI's SearchModifier, which ViewInspector keeps with the view's other modifiers.

### D263. Offscreen renders never show a window

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen)

Renders a SwiftUI view without ever putting a window on screen: the view is hosted in an NSHostingView inside a borderless window that is never ordered in (so Lists, which need a window to lay out their rows, draw, and there is no title bar to offset the content), laid out, given a few turns of the main run loop for its tasks and appear actions, and drawn with `cacheDisplay(in:to:)` into a bitmap at 1x. The window draws as the key window of an active app, as the person sees it (see `ActiveWindow`). Nothing here activates the process, makes a window key in the app's eyes or orders one front, and every render checks that no window of the process is visible afterwards.

### D264. Renders use en_US locale

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (locale)

The locale every render uses, whatever the Mac's, for the parts SwiftUI formats.

### D265. Renders settle for six run loop turns

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.settleTurns)

How many layout passes and run loop turns a render gets before it is drawn: enough for `.task` and `.onAppear` work and the List rows they fill.

### D266. Offscreen root paints the window paper

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.host)

The paper a window's container background paints; a borderless window has none of its own.

### D267. Motion frames are wall clock timed

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.frames)

The view drawn at 1x before `change`, then about every `interval` for `span` after it, so a motion can be read frame by frame. The times are wall clock: a frame lands where the run loop let it, so what one frame shows mid-flight differs from run to run; only the last frame, once the motion has settled, is the same each time.

### D268. Offscreen strips match motion-strip.sh output

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.writeStrip)

Writes `frames` as a strip to `.build/motion-strip/<name>.png` in the package, the format `script/motion-strip.sh` writes, and returns its path.

### D269. Suite never shows a window

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (assertNoVisibleWindow)

Fails the running test if any window of this process is visible: the suite must never put one on screen.

### D270. Stand in for visual effect views

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.standInForMaterials)

`cacheDisplay` cannot draw a visual effect view, which comes out black, so each one is hidden: a selection material, a List's selected row, gets a plain rounded fill in the colour AppKit gives it, the accent while the list has the focus and the quiet grey otherwise; any other material lets what is behind it show.

### D271. Run loop pump is synchronous

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.pump)

One turn of the main run loop, so SwiftUI's tasks and transactions run. Synchronous on purpose: a render is one piece of main actor work.

### D272. Offscreen window draws as key

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (ActiveWindow)

The offscreen window, drawn as the key and main window of an active app, so switches, segmented controls, sliders and the default button show the accent rather than the grey of a window behind another app. AppKit and SwiftUI read that state from `isKeyWindow` and `isMainWindow` and from the key and main notifications, so the window answers yes and is told it became key and main. Neither touches the app: `NSApplication.keyWindow` and `mainWindow` stay nil, the process stays inactive, and nothing is ordered in.

### D273. Draw as key without activating

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (drawAsKey)

Tells the window and its views it is key and main, without asking the app to make it so.

### D274. Review sheets scale with nearest neighbour

Where: `Tests/AwaazUITests/Harness/Sheet.swift` (Sheet)

Review sheets for a person to look at: a snapshot's before, after and diff side by side, and a strip of numbered, timed frames of a motion. Every image is scaled up with nearest neighbour sampling, so a 1 or 2 pixel change is a block a reviewer sees rather than a blur. `script/snapshot-review.sh` and `script/motion-strip.sh` compile this file with `script/sheet/main.swift`; the UI tests' `Offscreen.frames` writes its strips through it.

### D275. Sheet pixel format

Where: `Tests/AwaazUITests/Harness/Sheet.swift` (Pixels)

A picture in 8 bit RGBA, premultiplied, sRGB, rows top to bottom.

### D276. Snapshot references and record workflow

Where: `Tests/AwaazUITests/Harness/Snapshots.swift` (Snapshots)

Compares offscreen renders with the PNGs under `__Snapshots__`, one per test, name and appearance, at 1x. A missing reference is written and the test fails once, so a new screen is looked at before it is kept. To rewrite every reference after a deliberate change, record them on the runner with CI's record-snapshots job and review the sheets it writes (D425), which also show a change under the tolerance. A pixel may drift a little (antialiasing, a font revision); a moved or recoloured element fails. Every comparison goes through `Snapshots.assertImage`, which compares only on the runner (D426) and adds to each failure how to record again.

### D277. The window snapshot is every size in every appearance

Where: `Tests/AwaazUITests/Harness/Snapshots.swift` (assertWindow)

The main window around the page `appState.page` names, at both sizes in both appearances. Until ADR 0006 D48 removed the Apps page it also took a `prepare` closure, run before each render for the profile that page opened on; no other page needs one.

### D278. Truncation read with Vision, not accessibility

Where: `Tests/AwaazUITests/Harness/TextCheck.swift` (TextCheck)

Reads the text of an offscreen render with Vision, on the Mac (GitHub's runner cannot, D427), and finds the lines SwiftUI cut short: a line that ends in an ellipsis and is not one of the titles that end in one by design, such as Export All... An accessibility walk would be the natural probe, but SwiftUI builds no accessibility tree for a view in a window that was never on screen.

### D279. Vision ellipsis reads as dots

Where: `Tests/AwaazUITests/Harness/TextCheck.swift` (TextCheck.isTruncated)

Vision reads an ellipsis as two to four dots; all of them go.

### D280. UIWorld isolates each test app

Where: `Tests/AwaazUITests/Harness/UIWorld.swift` (UIWorld)

One test's app, offscreen: a store in a temporary folder sealed with a key held in memory, seeded with the E2E fixture (takes over three days in four apps, two that did not land, one with audio, learned and typed words, snippets, a never learn pair and a TextEdit profile), a defaults suite of its own, and an `AppState` made with `init(offscreen:)` that starts nothing. The grants, the speech model, the Globe key and the microphones are fixed, so nothing on this Mac shows through. Made and used inside `UIWorld.run`, which freezes the clock.

### D281. Fixture clock fixed on local time

Where: `Tests/AwaazUITests/Harness/UIWorld.swift` (UIWorld.now)

The moment every test runs at: Tuesday 6 October 2026, 6:30 PM on this Mac's clock, so the fixture's takes sit at the same clock times in any time zone.

### D283. Keyboard tests post no key events

Where: `Tests/AwaazUITests/KeyboardTests.swift` (Keyboard)

The keys, offscreen: no key event is posted. Each check reads the shortcut a control carries, or calls the command handler a key would reach (Escape, the arrow keys), as ViewInspector finds them on the view.

### D284. Carry start in the future holds ring

Where: `Tests/AwaazUITests/LandingSnapshotTests.swift` (LandingSnapshots)

Ahead of now, so the carry's ring is held full whenever the render runs.

### D285. Layout collisions catch point shifts

Where: `Tests/AwaazUITests/LayoutCollisionTests.swift` (LayoutCollisions), `Tests/AwaazUITests/AskCardLayoutTests.swift` (AskCardLayout, AskCardLayout.cutShort(_:in:appearance:allowing:)), `Sources/Awaaz/MenuBar/AskCard.swift` (AskCard, AskCard.Ask.alwaysTitle, AskCard.promise, AskCard.neverTitle)

The pill, the card and the notice in every state they are drawn in, light and dark: no two drawn elements touch and none crowds the card's edge, as each element's `layoutProbe` reports its frame. Snapshots let a shift of a point or two through; this fails on it, naming the two elements and where they meet.

The ask card (ADR 0011 D387) is checked the same way in the five cases its snapshot draws, one with a long event name and one with no Always checkbox (a browser call with no service, ADR 0017 D35), light and dark: the icon, the title, the promise line, Always and its label, Never ask, Not now and Keep each sit inside the card's padding, and no two overlap. No label is cut short either, judged from geometry rather than by reading the image: a label is cut short when its whole text, laid out in the same font at its drawn width plus 1 pt with no line limit, needs more than 1 pt more height than it was drawn with. Only the long cases may shorten, as the card is designed to: the title in both, and the Always label where the app's name is long; Never ask, Not now, Keep and the promise line never do. A label measured at no height counts as a fault rather than a pass, and a layout made by hand with Never ask drawn 24 pt wide must be reported cut short, so the measure cannot pass by measuring nothing. This is the geometry check the card's pixel references can retire under (review of PR #130, 2026-12-09). It runs only where AwaazUITests runs, the owner's Mac through `script/release.sh`, until the UI suite runs on GitHub's runners. Its red is still to be proven there: with the card narrowed back to 392 pt and Never ask in place, the Google Meet case should fail, as "Always for Google Meet" needs about 148 pt and the row leaves it about 121, while the long case should pass, as its Always label shortens by design and its buttons still fit (estimated from the fonts' sizes, not measured).

### D286. Carry start in the future holds ring

Where: `Tests/AwaazUITests/LayoutCollisionTests.swift` (LandingSnapshots)

Ahead of now, so a carry's ring is held full whenever the render runs.

### D287. Hand drawn frames reproduce 2026-11-12 bug

Where: `Tests/AwaazUITests/LayoutCollisionTests.swift` (LayoutCollisions.rulesNameWhatTouchedWhat)

The rules on frames drawn by hand, among them the carried card of 2026-11-12, whose 2 pt countdown bar ran under Done's bottom edge.

### D288. Truncation checked in light only

Where: `Tests/AwaazUITests/LayoutTests.swift` (Layout)

"The UI is fine" beyond the pixels: no label is cut short with an ellipsis on any page at the size the window opens at or the smallest it allows, on any Settings tab, or in any sheet. Read from the renders with Vision; light only, as dark lays out the same.

### D289. Unbundled renders draw as Awaaz

Where: `Tests/AwaazUITests/MainWindowSnapshotTests.swift` (MainWindowSnapshots.todayFlavor)

Today in Awaaz Dev and in Awaaz, at the size the window opens at: DEV beside the wordmark in Dev only. The other references render unbundled, which draws as Awaaz.

### D290. Menu bar icons tinted like the bar

Where: `Tests/AwaazUITests/MenuBarSnapshotTests.swift` (MenuBarSnapshots)

The menu bar icon in every status side by side, then Awaaz Dev's idle icon with DEV, in light and dark: the template images drawn in the label's colour, as the menu bar tints them.

### D291. Motion strips check only settled end

Where: `Tests/AwaazUITests/MotionStripTests.swift` (MotionStrips)

Motion a snapshot cannot hold, rendered frame by frame into a strip under .build/motion-strip for a reviewer (2026-11-12: two captions overlapped for about 100 ms during Writing to Copied while every snapshot passed). The frames mid-flight depend on wall-clock timing, so only the settled end is checked.

### D292. Carry start in the future holds ring

Where: `Tests/AwaazUITests/MotionStripTests.swift` (LandingSnapshots)

Ahead of now, so the carry's ring is held full in every frame.

### D293. Offscreen UI tests run serialized

Where: `Tests/AwaazUITests/OffscreenUI.swift` (OffscreenUI)

Every offscreen UI test, one at a time: a render turns the main run loop, and two renders interleaving there would lay each other's views out. The suites are nested in this one.

### D294. Offscreen renders never take focus

Where: `Tests/AwaazUITests/OffscreenUI.swift` (neverShowsAWindowOrTakesFocus)

The process never becomes an app with a Dock icon or a menu bar, never takes the focus, and never shows a window, after a render of the busiest screen in both appearances.

### D295. Render as key window without activation

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (ActiveWindow)

A render draws as the key window of an active app, so controls show their active colours, while the app itself still has no key window.

### D296. Never mute fixture uses Apple apps

Where: `Tests/AwaazUITests/SettingsSnapshotTests.swift` (SettingsSnapshots.microphoneNeverMute)

Microphone with apps that never mute: a system app, a browser with its note, and an app no longer on this Mac. Apple's own apps, so every Mac draws the same icons.

### D297. Sheets rendered on their own

Where: `Tests/AwaazUITests/SheetSnapshotTests.swift` (SheetSnapshots)

Every sheet on its own, at its own width and the height it asks for, in light and dark: a sheet is presented by a window, which an offscreen render has none of, so each is rendered as the page would present it.

### D298. Takes benchmark is read by hand

Where: `Tests/AwaazUITests/TakesBenchmark.swift` (TakesBenchmark)

How long the Takes page takes with a full list, offscreen: opening it, scrolling it top to bottom, opening takes, and the list's own derivations. Prints its numbers; run it with `AWAAZ_BENCH=1 swift test --filter TakesBenchmark` before and after a change. It asserts nothing about time, which depends on the Mac.

### D299. Benchmark counts instructions not time

Where: `Tests/AwaazUITests/TakesBenchmark.swift` (TakesBenchmark.cost)

The instructions `body` cost this process, in millions: unlike time, even CPU time, a busy Mac or a move to an efficiency core does not change it.

### D300. Real transcript check is opt in

Where: `Tests/AwaazWritingTests/DictionaryMatcherTests.swift` (DictionaryMatcherTests real transcripts test)

`AWAAZ_DICTIONARY_CHECK=<folder> AWAAZ_DICTIONARY_WORDS=<file> swift test --filter DictionaryMatcherTests` runs the matcher over real transcripts and prints every change it makes, to judge by eye, with its time per transcript. The folder holds manifest.jsonl, each take's live transcript as `live`, and hyp/*.jsonl, engine transcripts as `text`; the file is a vocabulary as --export-vocabulary writes it. Neither is in the repo: they are the person's own.

### D301. Added or dropped takes are not changes

Where: `script/dictionary-replay.py` (script/dictionary-replay.py compare)

A take exported after the baseline, or one the replay no longer reads, is no change.

### D302. E2E runs only when away, isolated

Where: `script/e2e.sh` (script/e2e.sh)

Runs the end-to-end tests: Tests/AwaazE2ETests drives the real Awaaz E2E app through the Accessibility API, screen by screen, and screenshots every screen in light and dark. Only for when you are away from the Mac: it refuses to run without --i-am-away. The default `swift test` already covers the UI offscreen and never opens a window. The app runs in the background: it is launched without activation, its windows appear on screen behind your apps, and it is driven only through Accessibility actions and attribute writes on its own elements. Nothing posts to the keyboard or mouse event stream, activates an app, raises a window or opens another app. The few behaviours that exist only as keys (arrow keys in a list, Return on a row, Escape and Tab in a sheet) are posted to the app's process alone; those tests are tagged keysToProcess and skip when a background app drops the keys. Export writes to a folder named by --e2e-export instead of showing a panel. It never uses script/run.sh (which ends every Awaaz Dev) and never touches Awaaz, Awaaz Dev, their data or their settings. It builds Awaaz E2E.app (AWAAZ_FLAVOR=e2e, bundle id com.razah.awaaz.e2e.dev, no models, debug) into .build-e2e/dist, so it runs beside a running Awaaz Dev without the two being taken for one app. Every test launches that bundle with --e2e \<throwaway folder>: the store, audio, key and seeded fixture live there, the settings in the E2E bundle's own defaults domain, and the app registers no hotkey, shortcut, login item or crash helper. Each test ends only the process it started. Needs the Accessibility and Screen Recording grants for the terminal it runs in. Usage: script/e2e.sh --i-am-away [--rebuild] [--record] [--keep] [--allow-skips] [--simulate-full-screen \<app>] [--filter \<regex>] --i-am-away  required: you are away, and the app's windows may appear on screen --rebuild    build the app even when .build-e2e/dist is newer than the sources --record     rewrite the reference screenshots in Tests/AwaazE2ETests/References --keep       keep the throwaway folders under the artifacts folder --allow-skips  exit 0 when tests did not run but the rest passed, as before 2026-12-04 --simulate-full-screen \<app>  act as if that app were full screen in front (D334) --filter     run only the tests matching the regex, e.g. --filter Dictionary Prints the artifacts folder at the end: screens/ holds every screenshot.

### D303. E2E snapshots real app data for isolation

Where: `script/e2e.sh` (script/e2e.sh snapshot)

What the run must not change: the real apps' data folders, their settings and the installed app. Snapshotted before and after; the two are compared at the end.

### D304. Record running apps in the isolation snapshot

Where: `script/e2e.sh` (script/e2e.sh snapshot)

Which Awaaz and Awaaz Dev were running, so a change above can be put down to them.

### D305. E2E cleans only its own bundle

Where: `script/e2e.sh` (script/e2e.sh cleanup)

The E2E bundle's own leftovers: any instance a failed test left running (only this bundle, never Awaaz or Awaaz Dev), its settings, window state and, unless kept, the folders.

### D306. Motion strips from screen recordings

Where: `script/motion-strip.sh` (script/motion-strip.sh)

Turns a screen recording into frame strips: numbered frames left to right, top to bottom, each labelled with its time in the recording, so a motion can be read frame by frame. A motion bug lives between frames and no snapshot holds it (2026-11-12: two captions were drawn over each other for about 100 ms during Writing to Copied, and every test passed). With no --from or --to it finds where the picture changes (every frame that differs from the last, inside the crop when one is given) and writes one strip per burst of change; with them, one strip of that span. Frames are taken at the recording's own rate, at most 60 a second, unless --fps. Usage: script/motion-strip.sh \<recording> [--crop w:h:x:y] [--from \<s>] [--to \<s>] [--fps \<n>] [--scale \<n>]   (scale 1 by default: a Retina recording is already 2x) Strips go to .build/motion-strip/, one path printed per strip. Needs ffmpeg.

### D307. Motion strip join and pad windows

Where: `script/motion-strip.sh` (script/motion-strip.sh JOIN PAD)

Bursts closer than this are one; each strip starts and ends this far outside its burst, so the still frames on either side of the change are in it.

### D308. Motion strips split at 48 frames

Where: `script/motion-strip.sh` (script/motion-strip.sh PER_STRIP)

A strip longer than this many frames is split, so each stays readable.

### D309. mpdecimate with tight thresholds finds bursts

Where: `script/motion-strip.sh` (script/motion-strip.sh change detection)

mpdecimate keeps each frame that differs from the last one kept, so a steady fade or spring shows end to end; a scene score only catches cuts and kept one frame of a 0.6 s fade. Its default thresholds skip a faint change in a small area (a 32 pt square fading 24 levels lost both ends), so any changed block counts. It always keeps the first frame, which is not a change.

### D310. copyts keeps recording times

Where: `script/motion-strip.sh` (script/motion-strip.sh frame extraction)

-copyts keeps each frame's time in the recording, which showinfo prints in output order.

### D311. Snapshot review sheets before PR

Where: `script/snapshot-review.sh` (script/snapshot-review.sh)

Writes one review sheet for every snapshot under Tests/AwaazUITests/__Snapshots__ that differs between two versions: before | after | diff, each at 3x with nearest neighbour sampling, the changed pixels' box outlined on all three. A new image shows after only. Snapshots are 1x and the comparison forgives 0.5% of pixels, so a 2 pt change passes the tests and is invisible at a normal size (2026-11-12: Done sat on the countdown bar); the sheets are what a reviewer looks at before the PR opens. Usage: script/snapshot-review.sh [\<base ref>] [\<head ref>] base defaults to origin/main; with no head the working tree is the after side. Sheets go to .build/snapshot-review/, one path printed per sheet.

CI's record-snapshots job runs it on the runner against `origin/main` after it records the references, and uploads the sheets, so a pull request that changes a view is reviewed with them (D425).

### D312. Stopwatch keeps instants inside the clock's type

Where: `Sources/AwaazAudio/Clock+Stopwatch.swift` (Clock.stopwatch())

An injected `any Clock<Duration>` cannot subtract its instants, which it holds only as existentials; this keeps them inside the clock's own type.

### D313. Scripted hotkey tests decoder with takes

Where: `Sources/AwaazHotkey/HotkeyWatching.swift` (HotkeyWatching)

`HotkeyMonitor` is the real one; tests post keys through a scripted one, so the app's decoder and its takes are tested together.

### D314. Two reads prove a whole poll

Where: `Tests/AwaazInsertTests/FieldWatcherTests.swift` (FieldWatcherTests.polledAgain); `Tests/AwaazInsertTests/TapAndWatcherTests.swift` (TapAndWatcherTests.polledAgain)

Each poll of the watcher's thread starts with one count read, and since ADR 0005 D256 reads the count again after each read of the field's text. In these tests' short fields the window covers the whole field, so a poll reads text once, and a poll that began before the test's step makes at most two count reads after it. Three count reads after the step mean one whole poll began after it, and so one pass of the thread's run loop, which runs the commands sent before it: a test waits on the field's reads, not on real time.

### D315. A resume asks from what the part kept

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests.aDroppedConnectionResumesWhereItStopped)

URLSession can drop the last pieces a protocol loaded when the failure follows them at once: under full CPU load, 6 of 400 dropped connections handed the session 1 to 3 pieces fewer than were sent, and none of 400 that finished cleanly did (2026-11-24, #74). So the resume is checked against the part file's size when the second request comes, not against what the fake sent.

### D316. Text is read on the CPU

Where: `Tests/AwaazUITests/Harness/TextCheck.swift` (TextCheck.request)

Left to choose, Vision reads text with a model on the Neural Engine, its first choice of the devices it lists, and a layout check failed once with CoreML's `e5rtError` while other builds ran on the Mac (#68). The Neural Engine is shared with every other process, so the check pins each stage to the CPU, which reads the same lines in about the same time: the six pages took 5 to 8 s against 8 to 10 s (2026-11-24). Pinning does not keep the reader off the Neural Engine's compiler, though, so the same error came back; D399 warms the reader before the UI shards start.

### D317. Click checks held until the test lets them go

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeLanding.holdChecks)

A click check that is still running when the next click comes is held, on the detached thread the coordinator runs it on, until the test calls `releaseChecks`, instead of sleeping a set time. A check that slept 50 ms let a slow run (a sanitizer, a loaded Mac) finish it before the test's next click, so the test raced the check instead of testing a click that overtakes it. `withRig` releases every held check at the end, so no thread is left waiting.

### D318. Real-time waits in sanitized targets are reviewed

Where: `Tests/AwaazTests/RealTimeWaitsTests.swift` (RealTimeWaitsTests)

Lists every sleep and read of the real clock in the test targets the sanitizers run, with why it is sound. A test that waits a set time for something to happen, or for long enough that it would have, fails or passes too early under a sanitizer, which runs 5 to 15 times slower (issue #59); such a wait moves to a `TestClock` or awaits the event instead. A new one fails here until it is moved or reviewed. It reads each file's code with comments and string text taken out, joined across lines, so a sleep split over two lines, `Task<Never, Never>.sleep(nanoseconds:)`, `asyncAfter`, a `Date()` deadline and a semaphore's `wait(timeout:)` are found, and a fixture in a string is not; `RealTimeWaitsTests` holds a case for each form.

### D319. Real work is given up on only after 2 minutes

Where: `Tests/AwaazTestSupport/Eventually.swift` (realWorkGiveUp, DispatchSemaphore.waitForRealWork)

How long `eventually`, `TestClock.run` and a held test fake's `waitForRealWork` wait on real work before they report it never came. A held fake waits for its test's release this long, not a few seconds: two gates that gave up after 4 s let their hold end on 2026-12-07 while a CI runner's main actor was stalled, so the test polling for the hold never saw it and waited out these 2 minutes (`theSortingWriteConsumesTheOriginalDeadline`, `quitDuringAssignmentCanCommitTheWholeMeeting`); a 5 s stall of the main actor after the hold starts reproduces it on any Mac. Only a failing test reaches it, so it is long: a test bundle starts every test at once, and the main actor they share runs the work of all of them, so a wait counts down while other suites' work runs. Under Thread Sanitizer on 2026-11-24, 26 take tests in AwaazTests gave up at 30 s while the main actor was busy for about 50 s at the start of the run, and every one of them passes alone. 2 minutes is more than twice that stall, and short enough that a stuck take test, whose helpers chain three such waits, still ends inside verify.py's 15 minute limit for a sanitized bundle and is named as a failed test rather than a hung bundle (5 minutes did not: 2026-11-24 under Address Sanitizer).

### D320. A cancelled file stops within a window, not at its end

Where: `Tests/AwaazTests/FileFeedTests.swift` (FileFeedTests)

The real `FileFeed` feeds a minute of tone to the real `UnifiedRecognizer`, whose encoder stand-in counts the windows it is asked for and holds the first. The test cancels once the whole file is fed (the whole-take pass has begun, which comes after the last buffer) and the recognizer has seen the cancel, then lets the encoder go, and expects the request to end cancelled after at most 2 windows and the recognizer to start again. The remote tests' stand-in recognizer ended at once, so they proved the order of the hand-over and never its time; on the old code this one counts 106 windows.

### D321. The stand-in recognizer hears pieces by their loudness

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer)

A meeting test needs each piece heard as known words. The stand-in maps a piece to text by its peak, rounded to hundredths, so a test says which words a stretch of tone stands for by its loudness. It can hold pieces in the engine until released, as a real engine run cannot be cut short, and it records an engine log and a violation when a take starts while a piece is in the engine or a piece arrives while a take's session is open, so an overlap of a piece with a take or its whole-take pass fails the test.

### D322. A fake call plays both tracks in time order on a fake host clock

Where: `Tests/AwaazTests/MeetingCoordinatorTests.swift` (HostNow, Voice, FakeCall)

The meeting coordinator turns a press into host time to skip the You track, and the cutters place pieces by host time. The fake call stamps each 20 ms buffer of both tracks on a fake host clock, delivers them in time order, and moves the clock with them, so a press made after playing to 4 s is at 4 s of the call, without waiting in real time. The coordinator asks for the host time of an instant, and the fake answers with the call time now: the test plays no more of the call until a press or a release has been handled, so that is the time it was made. When the coordinator took host time now and subtracted the real time since the press, a press handled late under a loaded `script/verify.py` run landed early on this clock, which stands still, and the dictation test failed.

### D323. The UI world records meetings with fake tracks

Where: `Tests/AwaazUITests/Harness/UIWorld.swift` (UIWorld.callApp)

The menu, the pill and the Privacy page are tested with a meeting really recording, so the UI world builds its app state with fake call and You tracks, a mic-use stand-in that says the call app holds the microphone, and the headphones route. Nothing reads the real process list: which apps use a microphone is a stand-in that says none until a test says otherwise.

### D324. Offscreen journal keys go through the event monitor

Where: `Tests/AwaazUITests/TakesScrollTests.swift` (TakesScrolling.press)

Home and End go through AppKit's local event monitor, then through the hidden window's real responder chain. A hidden window is not NSApplication's key window, so the application dispatch reaches the monitor and the direct window dispatch reaches the table. Neither sends a key outside the test process.

### D325. Fixture meetings

Where: `Sources/Awaaz/E2E/E2EFixture.swift` (E2EFixture.meetings)

Three meetings seeded into every E2E and UI world store through `TakeStore.restore`, the path Undo uses: today's Safari call with You, a named speaker and an unnamed one; yesterday's FaceTime call that no speaker pass sorted; and an interrupted call three days back. The call apps are Apple's, so their icons are on every Mac and the references hold. Line ids are fixed so tests can name them.

### D326. Privacy page captured, not compared

Where: `Tests/AwaazE2ETests/VisualTests.swift` (Visual page screenshots)

The Data fact names the throwaway store, which lives under the checkout, so its height is the checkout's, not the app's: the main checkout's path just fits on one line, and a worktree's wraps to two and moves every row below it (9% of pixels changed on 2026-12-03). A mask cannot hide a wrap. The page is captured and its layout checked; its look is compared offscreen (`privacy.privacy-*` snapshots) and its path by `Privacy.factsArePresentAndPointAtTheThrowawayStore`.

### D327. An E2E launch can record a stand-in call

Where: `Sources/Awaaz/E2E/MeetingFixture.swift` (MeetingFixture), `Sources/Awaaz/App/AppState.swift` (AppState.init), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive)

With `--e2e-meeting`, an E2E launch sees Parley using the microphone and records it from two stand-in tracks that each say a line every 3 s, the call louder than you, stamped in host time like real capture and handed over after they are said. The stand-in recognizer hears loud pieces as their lines and quiet ones as yours, from two scripts in turn, so a test tells a new line from an old one. The lines go on for as long as the meeting records, so a pause has something to drop and a resume something to show. Parley reaches the menu through the same rule and the same read off the main thread as a real app (ADR 0010 D102), with only the process on the microphone and the open app standing in.

### D328. The Meet emulator's clock lives in its server, and the page follows it

Where: `Tests/Emulators/meet/server.mjs` (start, current), `Tests/Emulators/meet/page/page.js`

One clock serves the HTTP controls, the node API and every open page: a test moves it with `POST /__emulator/clock` or `meet.jump`, and each page redraws from the state the server pushes over server-sent events, so what a test asserts and what an extension reads come from the same moment. The page changes the nodes it already drew (a class, an attribute, a tile added or removed) and never draws the call again, because Meet does the same and extensions watch it with a MutationObserver: a full redraw would show every tile leaving and joining. A reset is the one exception: every state carries how many resets came before it, and a page that sees the count change draws a fresh call with the People panel and camera as a fresh load has them, since on 2026-12-04 a People panel opened by one test stayed open after a reset and changed the next test's roster.

Every state anyone sees comes from one place: `current` reads the clock once, sends every change due by that reading in order, each stamped with its own time and a revision one higher than the last, sets the one timer for the first change still ahead, and returns the last state sent. `GET /__emulator/state`, the page's first HTML, a new page's first state, `state()` and every control before it acts go through it, and nothing else builds a state to show. A control then sends its own state at that same reading, and a jump, an advance or a reset at exactly the time it set; setting the timer may read the time source again, so a test that hands out one value per control sees that extra read. Each state is frozen as it is sent, so a caller that sorts or edits the one it was handed cannot change what anyone else reads: before that, sorting `people` for an assertion changed the join order `GET /__emulator/state` returned under the same revision, and setting `time` on a handed state made the next read replay the call from that time under new revisions. So a revision always names one state, no page sees the revision go back (the time goes back only when a jump or a reset sets it back, under a new revision), and a state's `time` is the moment it was sent for, which on a real clock trails `now()` between changes. Before this, readers built the state at the current time and labelled it with the last revision, and each review round on 2026-12-04 found another reader that mixed the two: a stall that skipped both edges of a short span, a click that read 99 ms for its catch-up and 102 ms for its own state and skipped a 1 ms span, a jump to 500 ms on a running clock that sent 530 ms, a new page that saw time go back, a timer left waiting on a change a connect had already sent, and a muted mic shown under the revision of an unmuted one. A seeded test drives random controls, reads, subscriptions and clock steps and checks that a revision names one state and never goes back. Tests wait for the revision a control returns, not a time: a mute at 0 ms and a reset to 0 ms share a time, and a test waiting on the time read the muted mic while the reset was still on its way.

On a real clock the server keeps one timer for the timeline's next change and none after its last, so an idle emulator does nothing. A timer waits at most 2^31 - 1 ms, Node's longest: a longer delay warns and fires after 1 ms, which kept a change 30 days out rescheduling every millisecond; a capped timer that wakes early sends nothing and waits again. A stopped server arms no timer, even when a test keeps the handle and moves the clock. A tile or People row that a jump back restores goes to its place in join order, where a direct render of that moment puts it, not to the end.

### D329. A speaking tile carries every mark Meet readers key on

Where: `Tests/Emulators/meet/page/page.js` (SPEAKING)

Open-source Meet readers read on 2026-12-04 find the speaker by different marks: Vexa's selectors (changed 2026-11-03) by a non-zero `data-audio-level` or the classes `Oaajhc`, `HX2H7`, `wEsLMd`, `OgVli` (`gjg47c` when quiet), the AWS live meeting assistant (2026-11-10) by the class change on the `jscontroller="ES310d"` element, and anarlog (2026-11-19) by a visible ring of 2 px or more on or near the tile. No one Meet build is known to carry all of them, so the emulator sets all of them on one element. A test against the emulator proves a reader reads one of them, not that it is the one Meet uses today.

### D330. The self name sits on the person's own tile and inside it, or inside every tile

Where: `Tests/Emulators/meet/page/page.js` (showTile), `Tests/Emulators/meet/scenario.mjs` (page.selfNameOnEveryTile)

Readers disagree on where `data-self-name` is: meeting-copilot (2026-10-03) reads it on the tile itself, anarlog and DNA (2026-11) inside the tile, and google-meet-pip (2023) found it inside every tile holding the local person's name, while the all-ears probe (2026-08-12) found no reliable self marker. By default the emulator puts it on the own tile and on that tile's name wrapper, which every reader of the first kind reads; `page.selfNameOnEveryTile` puts it inside every tile, to test a reader against the other report. The own tile's label reads You, as the Meet extension's fixtures assume. Neither is checked on a live call.

### D331. The emulator's browser tests reach only this machine

Where: `Tests/Emulators/meet/test/browser.mjs` (browser)

The tests drive a headless Chromium from agent-browser with its own temporary profile, deleted at the end with the session's files, never a person's browser or profile. It runs with `--no-proxy-server`, since a proxy resolves the names it is sent and so would bypass the browser's own resolver, and its host resolver fails every name except 127.0.0.1 and, when asked, maps meet.google.com to the emulator's port, so neither the page nor the browser's own background requests reach another host. The HTTPS test checks the flag on the running browser and that opening another host fails with ERR_NAME_NOT_RESOLVED, not with an error that could come after reaching it, such as a refused cross-origin fetch. The emulator itself always listens on 127.0.0.1 and has no option to listen elsewhere. `MAP * ~NOTFOUND` alone also fails 127.0.0.1 (seen 2026-12-04), hence `EXCLUDE 127.0.0.1`. Every agent-browser command of a session, the cleanup included, carries the same profile and launch flags, not only the first: a review on 2026-12-04 on Linux arm64 with an installed Chromium saw the first `open` succeed and the next command find about:blank, failing the standup and HTTPS tests twice, and passing all of them once every command carried the flags.

### D332. A Meet scenario that could not happen fails when it loads

Where: `Tests/Emulators/meet/scenario.mjs` (check)

An unknown key or id, joining twice, leaving when absent, speaking while muted or absent, muting or leaving mid-sentence, or one person in two spans at once fails at load and names the timeline entry. A lenient reader would play a different call from the one the file describes, and a test would pass on it. `start` checks every scenario object the same way unless `loadScenario` returned it (kept in a private WeakSet, so a copy is checked again), and that result is a copy frozen all the way down, so nothing changes it after the check. An object scenario must be the data a JSON file could hold, read through property descriptors so no getter, trap or method in it runs, and anything else fails naming its field, including nesting deeper than 32 levels (a scenario needs about 4), which otherwise overflowed the stack with a bare RangeError, from an object or a file. Two looser loaders each failed review on 2026-12-04: reading the input directly let an array whose own `map` froze its result leave the participant records open, so a caller renamed a participant after `start`; copying it with `structuredClone` ran getters and quietly dropped settings given as a Date, a Map or a hidden property. A time past 2^53 - 1 ms fails too, naming its field, as does a clock move past it. Actions from the page's buttons are checked against their moment and refused with 409 instead; when the clock jumps back past one, the call replays and an action the timeline has since made impossible is skipped.

### D333. Every skip is recorded with its reason

Where: `Tests/AwaazE2ETests/Harness/Skip.swift` (Skip)

Every E2E test that cancels itself goes through `Skip`, which appends its group, test id and reason to `skipped.tsv` in the run's artifacts folder before cancelling; `SkipTests` fails on a `Test.cancel` anywhere else. The file gives the reasons; whether a test ran comes from the event stream (D335). A skip that cannot be written fails the test instead of cancelling it, so a reason is never silently lost. On 2026-12-04 a full-screen app in front skipped 91 window tests on three PRs, the run printed passed, and each PR said E2E passed.

### D334. A full-screen app is simulated only on request

Where: `Tests/AwaazE2ETests/Harness/SystemBits.swift` (SystemFocus.fullScreenApp), `script/e2e.sh` (script/e2e.sh options)

`script/e2e.sh --simulate-full-screen <app>` sets `AWAAZ_E2E_FULL_SCREEN_APP` for that run, and the harness then acts as if that app were full screen in front, so the skip path can be proven without changing the person's windows or full-screen state; window tests skip before launching anything. The script clears any value inherited from the shell, so a variable left set in a terminal cannot make a later real run skip every window test.

### D335. Whether every test ran comes from the event stream

Where: `script/e2e.sh` (script/e2e.sh verdict), `script/e2e-verdict.py` (e2e-verdict.py)

`swift test` writes Swift Testing's JSON event stream (`--event-stream-output-path`, version 0) to `events.jsonl`, and the verdict reads it alone; the console's result lines play no part. It accepts a stream only when every line parses as JSON, every record's version is exactly the integer 0, the stream is one or more runs that each start with runStarted and end with runEnded (one per test bundle; only declared-test records sit between runs), the last record is a runEnded, every test and case that started ended, and every declared test or suite either started or was skipped. Anything else exits 4 with the reason (a declared test that never ran is named), even with `--allow-skips`. On 2026-12-04 (Swift 6.4) a real filtered run declared only the tests and suites the filter selected, declared and started suites like tests, and gave a disabled suite and each of its tests its own testSkipped; counts and the no-test check therefore use function tests only. A test or case the stream reports skipped (a `.disabled` trait), cancelled or case-cancelled did not run; the text log calls a parameterized test whose cases all cancelled passed. When tests did not run and nothing failed, it prints how many and why (from `skipped.tsv`, or the stream's own comment for one the harness did not record) and exits 4: not 0, so a caller cannot take it for proof, and not 1, so a caller can tell "not run" from "failed". `--allow-skips` turns only that case into 0, and only beside tests that ran. A complete stream in which no function test started exits 3, with or without `--allow-skips`: a filter that matches nothing, or one whose every test was skipped. A failure keeps 1, and a runner ended by a signal counts as a failure (1, not 128 plus the signal). The lines it prints go to `verdict.txt`. Each run gets its own artifacts folder from `mktemp -d`, so two runs started in the same second never share `skipped.tsv`.

### D336. The runner's verdicts have a self-test

Where: `script/e2e-selftest.sh` (e2e-selftest.sh)

Runs `script/e2e.sh` and the build-folder checks of `script/e2e-paths.sh` from a throwaway copy against a stand-in `swift` that writes event streams in Swift Testing's format: all ran, several runs, cases cancelled with no `skipped.tsv`, a disabled test, no test at all, malformed and unfinished streams, a runner killed by a signal, bad options, an inherited or requested full-screen simulation, two runs at once, build folders outside the repo, declared tests that never ran, declarations after the last run or inside one, a run where every test was skipped, empty option values, build folders that hold tracked files or sit in `.git`, a stand-in app in the build folder in use that e2e.sh must stop, and one under a folder whose name matches the build folder only as a regular expression, which they must not stop. It builds only that stand-in and opens no window. The positive and negative process checks go together: either alone passes when process matching finds nothing or everything. Pass another tree as the first argument to run the same checks against older scripts. Run it under the E2E lock, since the runner's cleanup deletes the E2E app's settings.

### D337. E2E can share one build folder

Where: `script/e2e.sh` (script/e2e.sh)

`AWAAZ_SCRATCH_PATH` names the build folder (relative to the repo, or absolute), as it does for `script/build.sh` and `script/verify.py tests`; unset, E2E keeps `.build-e2e`. It must resolve to a folder inside the checkout and not the checkout itself (D338). The E2E app is a debug build with the same compiler flags as `swift test` (its flavor is applied when the bundle is made), so one folder serves all three, and a worktree needs one build instead of three, which matters on a Mac short of disk.

### D338. E2E paths and processes are matched literally

Where: `script/e2e-paths.sh` (e2e_scratch, e2e_pids)

Used by `script/e2e.sh` and `script/check.sh`. The build folder is resolved to its real absolute path, and refused (exit 2) unless it lies inside the checkout, is not the checkout itself, is not in `.git`, and holds no tracked files (so not `Sources`; the path is matched literally, and a folder git cannot read is refused too): `AWAAZ_SCRATCH_PATH=..` once let `cleanup.sh --all-evidence` delete evidence folders outside the repo, and `/` became `//artifacts`. The E2E app's processes are found by comparing each executable path from `ps` with the app's path as a plain string prefix: `pgrep -f` reads the path as a regular expression, so a build folder named `.build[12]` stopped a process under `.build1`.

### D339. A Meet scenario can start before asking to join, and one table says which moves of self each screen allows

Where: `Tests/Emulators/meet/scenario.mjs` (SELF_MOVES, moveSelf, pageAction), `Tests/Emulators/meet/page/page.js` (prejoin)

Meet extensions treat Meet's pre-join screen, "Ready to join?", as a screen outside the call they step into a call from, and until 2026-12-04 the emulator opened on the waiting screen, so that step was tested only on hand-written fixtures. With `self.prejoin` the scenario starts there, as a phase before the waiting screen, and the server owns it like every other phase (D328): the page draws the heading, the join button and the mic and camera buttons with the call's selectors, and its button posts `act?do=join` like Rejoin.

Every move of `self`, from the timeline or posted by the page, goes through one table, `SELF_MOVES`, of (screen, move) to the next screen and who may make it: on pre-join, mute and unmute from either, ask and join from the page only; on the waiting screen, mute and unmute from either, join from the timeline only (someone letting the person in) and leave from the page only (its Leave call button), to a left screen of someone never let in; in the call, mute, unmute and leave from either; on the left screen, join from either (Rejoin), into the call; on the left screen of someone never let in, which draws the same "You left the meeting" and reads `left`, join from the page only, to the waiting screen. A move not in the table is skipped when the timeline has it and refused with 409, sending no state, when it is posted; at load (D332) the timeline is read without the pre-join screen, so a scripted move the table refuses there, such as a leave of `self` before joining, fails naming its entry and saying that only the page's Leave call leaves the waiting screen. Before the table, each rule was its own check, and a review on 2026-12-04 found two shapes Meet never shows: a person who asked at 3 s was sent to "You left the meeting" at 8 s by a scripted leave that belonged to a join at 2 s skipped on the pre-join screen, never having been in the call, and a join posted on the waiting screen let the person in ahead of the host. Only the page posts moves of `self`, and the waiting screen draws no join button, so a posted join there is refused. Round 2 of that review found a third: with one left screen for both, a person who left the waiting screen without being let in was pulled into the call by the next scripted join, which main also did without the pre-join screen; on Meet the host cannot let in someone who has left, and they must ask again, hence the second left screen.

A scripted join of `self` is someone letting them in, so it also decides the pre-join button: when the timeline's next join or leave of `self` is a join, it reads "Ask to join" and moves to the waiting screen until that join; otherwise it reads "Join now" and joins at once, as Meet shows one or the other depending on whether the person needs letting in. A leave coming first means the scenario meant the person in the call until then: reading every later join as being let in made a click at 1 s wait until a rejoin at 6 s, skip the leave at 4 s and drop the person's own speech between, which the load check had accepted. A scripted join at the very moment of the click comes first and is skipped, so the click reads "Join now"; the same holds for Rejoin from the left screen of someone never let in, so a Rejoin at the moment of the only scripted join waits on the waiting screen with no one left to let them in, which Meet also shows. The click is recorded as the move it made, so a rewind replays it the same, and a reset forgets it and returns to the pre-join screen. Scenarios without the flag never reach the new phase; the table changed them only where they had moves Meet does not offer, and neither example scenario had one.

### D340. An E2E launch reads a made-up calendar

Where: `Sources/Awaaz/E2E/MeetingFixture.swift` (MeetingFixture.calendar(arguments:), MeetingFixture.Schedule), `Tests/AwaazE2ETests/CalendarNamesTests.swift` (CalendarNames)

Every E2E launch gets a stand-in calendar instead of EventKit, so the E2E app never reads or asks for the person's own. Its access is denied unless `--e2e-calendar undecided` or `--e2e-calendar granted` says otherwise, so the other journeys see the menu as before. Asking while undecided grants it. Granted, it holds an all-day event and Kestrel weekly sync, which began two minutes before the recording, with made-up people and a room.

### D342. Tests that move the pointer run only while the person is away, and stop when they come back

Where: `Tests/AwaazE2ETests/Harness/Presence.swift` (Presence, Pointer, Pointer.sequence(_:make:refusal:post:), Pointer.moveBackIfAllowed(to:), Pointer.stillAllowed(), Keyboard.press(_:flags:to:)), `Tests/AwaazE2ETests/Harness/Skip.swift` (Skip.unlessThePersonIsAway(), Skip.becausePointerRefused(_:), Skip.reason(_:)), `Tests/AwaazE2ETests/HarnessTests.swift` (PresenceTests, PointerScanTests, PointerScan, Unread), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.realClicksOnTheSavedCardLeaveTheFocusWhereItWas, MeetingLive.theSavedCardLeavesAfterEightSecondsButNotWhileThePointerIsOnIt)

A test that moves the real pointer or clicks takes the pointer from the person, so `--i-am-away` alone does not let it run. Before such a test, `Skip.unlessThePersonIsAway()` starts a listen-only event tap on every kind of session event, unless the harness's first post already started it (D351), then asks the system how long ago the last input was (the session's combined state, D355); unless that is at least 5 minutes, the test skips through `Skip`, saying how many seconds ago. The tap listens to every event type rather than a list of mouse and key types, since a list leaves out some of the person's input (the system-defined, tablet, other-button-drag and gesture events at bits 14, 23, 24, 27 and 29 to 32 were missing from the first list, review 2026-12-07), so any unmarked event of any kind means the person is back. Every event the tests post carries a fixed marker in its `eventSourceUserData`, the pointer's from `Pointer` and the keys' from `Keyboard.press`, and the person's input is told from the tests' by that marker, never by timing. `Pointer` is the only place that posts pointer events. A move or a click makes all its events first and posts none if any cannot be made, then checks once, before its first post, and refuses, cancelling the test through `Skip`, when the 5-minute check never passed, the tap is not running, or an unmarked event arrived since the check; once a click's down has gone out its up always follows, so a refusal never leaves a button held. The move back at the end of a test goes through `Pointer.moveBackIfAllowed`, which does the same check, never throws and records nothing, so a test that already failed keeps its own failure. A tap that cannot be listened with counts as no tap: the tap is made only after `CGPreflightListenEventAccess()` says the process may listen, which never asks, so a run without the grant shows no Input Monitoring prompt and the pointer tests skip, and if the system turns the tap off the person counts as back. Once the person is back the tap is not made again for the rest of the run, so a later test cannot start over on a fresh tap that missed them. Once the check has passed, later tests in the run do not wait another 5 minutes, since the tap has seen every event since and the system's idle time may count the tests' own posts. While any app has secure keyboard entry on (a password field, Terminal's Secure Keyboard Entry, a password manager), macOS hands no key events to taps, so the first check that finds it on stops the pointer tests for the rest of the run, with their own reason. As a second witness, each check compares the system's time of the last input with the time the 5-minute check passed and the last post the tests made: input later than both, by more than 0.25 s after the post, is input the tap never reported, and counts as the person back. The first unmarked event the tap sees after the 5-minute check passed is kept, its type and sending process, and the skip names them (before the check only its time counts, D351), since the every-type tap could also hear an event the system makes from a test's own click; refusing then is the safe side, and the name says which happened. One race cannot be closed: an unmarked event still on its way to the tap can lose to a test's post a few milliseconds later, so the person can get at most the events of one move or click before the tests stop. `PresenceTests` checks each decision with events fed by hand. `PointerScanTests` reads every file under `Tests/`, `script/` and `.claude/`, with or without an extension, skipping only known binary types (images, audio, raw samples), and fails on a file that is not UTF-8 otherwise, on a link, on a compiled AppleScript (`.scpt`, `.scptd`), on a folder it cannot read, and on a way to move the pointer or press keys outside `Presence.swift`: warping the cursor, making or posting an event (Swift, C or PyObjC), Accessibility key posts, AppleScript through System Events, and tools such as cliclick, pyautogui, pynput and Hammerspoon's event tap and mouse; a plain `osascript` notification is allowed. It feeds one sample of each pattern so a pattern that stops matching fails too. On 2026-12-04 a probe for D385 moved the pointer and flashed a panel about a dozen times while the owner was at the Mac, and the first version of this rule told the person's input from the tests' by a 0.5 s window, which let the person's input pass as the test's (review, 2026-12-05).

### D343. E2E runs on GitHub's free hosted Mac

Where: `.github/workflows/e2e.yml` (e2e job), `Tests/AwaazE2ETests/Harness/E2EEnvironment.swift` (E2EEnvironment.onHostedRunner)

The E2E suite runs on the xcode-27 runner, which is free on the public repo, instead of on the owner's Mac, where it competed for the machine, waited for 5 idle minutes and skipped every window test behind a full-screen app. The runner has a logged-in GUI session (user runner, a 1024x768 display at 1x), SIP off, and its image pre-grants Accessibility, Screen Recording and Microphone to `/opt/hca/hosted-compute-agent`, the responsible process of every job step, so the harness can read the app and capture its windows with no grant of its own. Writing extra TCC rows for the E2E bundle changed nothing (2026-12-07: 121 passed, 6 skipped and the same 2 failed with and without them). The default input is Apple Virtual Sound Device, 2 channels at 48 kHz, which delivers silent buffers; the E2E takes and stand-in calls never read it (D327), so no virtual audio driver is installed. `GITHUB_ACTIONS=true` tells the harness it is on the runner.

### D344. Screenshots are taken but not compared on the runner

Where: `Tests/AwaazE2ETests/Harness/AppSession.swift` (AppSession.screenshot), `Tests/AwaazE2ETests/Harness/Skip.swift` (Skip.notCompared), `script/e2e-verdict.py` (uncompared)

The references come from the owner's 2x display. The runner captures at 1x on a 1024x768 display, so every compared screenshot came out a pixel shorter or taller than its reference once scaled (28 issues in Visual on 2026-12-07). A second set recorded on the runner would not be stable either: across two runner machines running the same commit, 17 of 48 screenshots differed in height by 1 px and 3 meeting panels exceeded the tolerance because the stand-in call's lines arrived in a different order. The runner still captures every screenshot into screens/, uploaded with the run, and Visual still runs its layout checks; only the comparison waits for the owner's Mac. The UI snapshots moved the other way (D8, D425): they are drawn offscreen at 1x with fixed data, and 12 runner jobs drew all 272 of them byte for byte the same (2026-12-11), which these screen captures of a live app are not. Each screenshot that would have been compared is written to uncompared.tsv, and verdict.txt says how many were not compared and why, so a green run never reads as a compared one. It does not change the exit status.

Since ADR 0014 D123 only the maintainer runs `script/e2e.sh`, at a terminal, so the comparison runs only then, and a pull request's E2E run never includes it.

### D345. Leaks skips on the runner

Where: `Tests/AwaazE2ETests/LeaksTests.swift` (Leaks.everyPageTwiceLeaksNothing)

On the runner `leaks` reports about 415 leaks, every one inside three retain cycles of the system's own NSXPCConnection to `com.apple.linkd.autoShortcut` (App Intents), none in Awaaz code. It is the same with the app signed ad hoc or with a certificate, and linkd is running there (2026-12-07). Until that is understood the test skips on the runner with that reason, which the verdict lists, and still runs on the owner's Mac.

Since ADR 0014 D123 only the maintainer runs `script/e2e.sh`, at a terminal, so this test runs only then, and a pull request's E2E run never covers it.

### D346. E2E runs on PRs and pushes that touch the app

Where: `.github/workflows/e2e.yml` (on)

The whole suite runs on every pull request labeled `e2e` (ADR 0014 D147) and every push to main that changes the app, its resources, the E2E tests, the package, the scripts that build and run it, or the expected skips. It is free on the public repo and runs beside the CI test job. A smoke subset would save less than it seems: the suite itself took 208 to 344 s of a 10 to 14 minute job (2026-12-07), and building the app and the test target take the rest whatever runs. Pushes to main also save the build the PRs restore. Docs-only and other script changes skip it. A paths filter and a required check do not mix: a PR the filter skips never reports the check, so a branch rule that requires E2E would block it forever; make the check required only after the filter is gone.

### D347. The runner run lists the skips it expects

Where: `.github/e2e-expected-skips.tsv`, `.github/workflows/e2e.yml` (E2E step), `script/e2e-verdict.py` (main), `script/e2e.sh` (--expected-skips)

The harness turns "the effect did not show in time" into a skip, so passing every skip would let a PR that breaks Return, Escape or Undo at a call site that passes today go green. The runner instead passes `--expected-skips` with a checked-in list: one line per test, its id without the file and line, a tab, and the reason group it is expected to skip with. The verdict fails with exit 4 when a test skips that is not on the list, or skips for another reason than the one listed, when a listed test ran, and when a listed test is in no test of the run, so the list stays exactly the tests that cannot run there. `--expected-skips` checks a whole run, so it refuses `--filter`. Six are on it: Leaks (D345) and five that skip on every runner run because the app is driven in the background and never takes the focus, so Undo and Delete find no key window and arrow keys posted to the app's process alone are dropped (D302). Those five run only on a local run. A failure still exits 1, and an unfinished stream still 4. `--expected-skips` and `--allow-skips` do not go together. A list line with no tab, an empty or space-padded test or reason, or a test listed twice is a usage error (exit 2) naming the line, checked before anything is built; Windows line ends read the same as Unix ones.

Since ADR 0014 D123 a local run is one the maintainer starts at a terminal, so the six listed tests run only then, and a pull request's E2E proof leaves them out.

### D348. E2E artifacts upload as one archive

Where: `.github/workflows/e2e.yml` (Pack artifacts step)

The test folders are named after Swift Testing ids such as `everyScreenInBothAppearances(appearance:)-light`, and upload-artifact refuses any path with a colon, so the run folders are uploaded as one tar.gz. Only the run folders, named for their date: SwiftPM keeps its package checkouts in the same artifacts folder (D2), which nearly quadrupled the upload. A job that stopped before any run folder uploads nothing instead of failing the step, and COPYFILE_DISABLE keeps macOS tar from adding `._` metadata files.

### D349. A change to the build scripts rebuilds the E2E app

Where: `script/e2e-paths.sh` (e2e_build_inputs), `script/e2e.sh` (reuse check)

`script/e2e.sh` reuses the built app when nothing it is built from is newer than it. That list was the sources, resources and Package.swift, so a PR changing only `script/build.sh` ran the tests on the app main's cached build made. It now also holds Package.resolved and the scripts the build reads: `script/build.sh`, `script/signing.sh` and `script/model-layout.sh`.

### D350. A newer push cancels an older pull request run, and main runs one at a time

Where: `.github/workflows/ci.yml` (concurrency), `.github/workflows/e2e.yml` (concurrency), `.github/workflows/models.yml` (concurrency)

A new push to a pull request cancels its older run, which no one needs, so a pull request's runs share one group named for its ref and cancel in progress. Pushes to main share one group too, named for main's ref, but never cancel a run in progress: at most one main run goes at a time, and of the pushes that arrive while it runs only the newest waits, since GitHub replaces a waiting run in a group when a newer one queues. The newest run checks every merge before it, as main's tree includes them, and it saves the build cache the next pull requests restore, so a skipped middle run loses neither; what it loses is knowing which of those merges broke main when the newest run fails, which the pull requests' own runs on their merge commits already narrow down. This was chosen over a group per main push when the macOS runner pool was the bottleneck (2026-12-08): only one xcode-27 job ran while 14 waited, and of the day's 4,319 xcode-27 job minutes main pushes took 666 (CI 283, E2E 335, Models 48), of which runs still waiting when a newer push to main queued took 144 (11 CI and 5 E2E runs). The earlier rule, one group per push run, ran every one of them. A manual run gets a group of its own, named for its run id, so it never replaces or waits behind a push; the Models workflow cancelled main runs in progress before, and now follows the same rule. Its scheduled run shares main's group, as it did before: it runs the same job on main's newest tree as a push run does, so either one waiting may replace the other.

### D351. Two witnesses for the person: the event tap from the harness's first post, and the system's idle clock read at every check and post

Where: `Tests/AwaazE2ETests/Harness/Presence.swift` (Presence.listens(mayListen:startTap:sense:), Presence.posts(mayListen:startTap:sense:_:), Presence.sends(_:sense:_:), Presence.check, Presence.refusal, Presence.saw, Pointer.posts(_:), Pointer.send, Pointer.check, Listener.start, Keyboard.press(_:flags:to:)), `Tests/AwaazE2ETests/HarnessTests.swift` (PresenceTests)

D342 first started the tap at the first pointer check and then read the system's time since the last input, a clock the harness's own posts can reset. On the GitHub runner, where nobody is at the Mac, the Escape that closes the saved card panel reset it, and the next pointer check 8 s later read "the person used the Mac 8 s ago" and skipped (run 47855896573, both saved card pointer tests). The next fix, which forgave input within 0.25 s after each own post, let a key the person tapped just after one of the harness's go unseen (review, 2026-12-07). The fix after that trusted the tap alone, on the assumption that the tap hears every input from the person. That assumption is false: while any app has secure keyboard entry on, macOS hands no keys to taps, and macOS can turn a tap off (by timeout or by user input) with the callback never run (review, 2026-12-07). So neither witness is trusted alone, and either one seeing the person refuses.

The tap is the first witness. It starts at whichever comes first, the harness's first key or pointer post or the first pointer check, and the system's time since the last input is read once right after it starts and before anything is posted: that is the person's history. An event it hears is the harness's when it carries the marker or when its sending process is one the harness drives: the test process itself, whose posts can make further events the system sends on without the marker, and each Awaaz E2E app it launches, which posts its own keys to paste a take. Those are told by process, never by time, since the person cannot send from either. Each such event also counts as one of the harness's own posts for the second witness, as it resets the system's idle clock too. Any other event is the person, and the skip names the last one before the check by its type and process. Round 4's run 47863846766 still skipped both saved card pointer tests with "8 s ago": that design read no idle clock at the check, so the 8 s was an event the tap heard right after the harness's Escape, from a process the run did not record. The idle clock is the second witness: at every check, and right before every post, the system's last input is read, and input later than the harness's last post by more than `Presence.postLands` is the person. Before the 5-minute check passes, the person seen by either witness moves their last input, so the check waits 5 minutes from it; after it passes, the person seen by either latches, and no pointer test runs for the rest of the run. Each check and each post also asks the tap itself whether it is on (`CGEvent.tapIsEnabled`) rather than trusting the callback, reads secure keyboard entry, and refuses for the rest of the run on either. The harness never turns a tap on: a new tap starts on, and one macOS turned off stays off. A post made while no tap runs, as without the Input Monitoring grant, leaves the history unknown, so pointer tests refuse for the rest of the run and no tap is made later; the keys still post. A pointer move or click reads, refuses and posts under one hold of the lock, so the person noted between the refusal and the post cannot be missed. The order (start the tap, read the system, record, post) lives in `Presence`, which takes the posts as closures, so the reading cannot move after the post without failing `PresenceTests`.

`Presence.postLands` stays 0.25 s, the allowance D342 already gives a post to reach the idle clock. Measured on the owner's Mac (2026-12-07, a key posted to the measuring process itself, no window, no pointer): a key posted to a process did not reach the HID idle clock in 97 of 100 tries; the 3 hits, at random tries, are most likely the owner typing at the time. Pointer posts could not be measured there, since they move the owner's pointer. Measured on the GitHub runner (run 47865273686, 2026-12-07, each post marked and read against the clock read just before it): a pointer move posted to the HID tap reached the clock in 200 of 200 tries, 0.054 ms to 2.53 ms after the read (median 0.122 ms); a click in 100 of 100, 0.059 ms to 119 ms (median 0.162 ms, one outlier at 119 ms); a key posted to a process in only 21 of 200, 0.372 ms to 46.4 ms (median 1.18 ms). The latest landing, 119 ms, is under half of 0.25 s, so the allowance holds and stays. The same run showed that a new tap is on before anyone turns it on, as this decision assumes.

What remains: input from the person inside the `Presence.postLands` after one of the harness's posts, while the tap cannot hear it (secure keyboard entry on, or the tap off before anyone noticed), is seen by neither witness. Both misses must overlap for the pointer to move, and the second already stops pointer tests at the next check or post.

### D352. The saved card click test puts a small app of its own in front

Where: `script/e2e-front-app.swift`, `script/e2e.sh` (building Awaaz E2E Front.app, AWAAZ_E2E_FRONT_APP, the strays at the end), `Tests/AwaazE2ETests/Harness/FrontStandIn.swift` (FrontStandIn.inFront(field:_:)), `Tests/AwaazE2ETests/Harness/E2EEnvironment.swift` (E2EEnvironment.frontApp), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.realClicksOnTheSavedCardLeaveTheFocusWhereItWas)

#17's test checks that real clicks on the saved card leave the focus with the app in front, and it took the app in front from the owner's Mac. On the GitHub runner no app is in front, so it failed before any click with no app to compare (run 47875251452). The test now puts one of its own in front. The test process itself cannot stand in: made a regular app with a window and activated, it was still not the focused app after 5 s (run 47883762424), since the focused app is read through Accessibility, which the app answers on its main run loop, and the test process runs no AppKit event loop. So `script/e2e.sh` builds Awaaz E2E Front.app next to the E2E app, from `script/e2e-front-app.swift`, signed ad hoc: one small empty window and nothing else, no data and no events. The test opens it in front, waits until the system reports it as the focused app, and the card appears and is clicked while it is in front. When the test ends, failed or not, the app is forced to quit and the app that was in front before is in front again; `script/e2e.sh` kills any copy left after the run and deletes its defaults. It is not TextEdit or any other app of the owner's, which could reopen the owner's documents or touch their iCloud state. This test, the panel take test of D416 and the Escape test of D446 are the only ones that take the focus, against D35; each runs only after the person has been away 5 minutes (D342), so none takes the front from someone using the Mac.

A test that moves the real pointer or clicks takes the pointer from the person, so `--i-am-away` alone does not let it run. Before such a test, `Skip.unlessThePersonIsAway()` starts a listen-only event tap on every kind of session event, then asks the system how long ago the last input was (the session's combined state, D355); unless that is at least 5 minutes, the test skips through `Skip`, saying how many seconds ago. The tap listens to every event type rather than a list of mouse and key types, since a list leaves out some of the person's input (the system-defined, tablet, other-button-drag and gesture events at bits 14, 23, 24, 27 and 29 to 32 were missing from the first list, review 2026-12-07), so any unmarked event of any kind means the person is back. Every event the tests post carries a fixed marker in its `eventSourceUserData`, the pointer's from `Pointer` and the keys' from `Keyboard.press`, and the person's input is told from the tests' by that marker, never by timing. `Pointer` is the only place that posts pointer events. A move or a click makes all its events first and posts none if any cannot be made, then checks once, before its first post, and refuses, cancelling the test through `Skip`, when the 5-minute check never passed, the tap is not running, or an unmarked event arrived since the check; once a click's down has gone out its up always follows, so a refusal never leaves a button held. The move back at the end of a test goes through `Pointer.moveBackIfAllowed`, which does the same check, never throws and records nothing, so a test that already failed keeps its own failure. A tap that cannot be listened with counts as no tap: the tap is made only after `CGPreflightListenEventAccess()` says the process may listen, which never asks, so a run without the grant shows no Input Monitoring prompt and the pointer tests skip, and if the system turns the tap off the person counts as back. Once the person is back the tap is not made again for the rest of the run, so a later test cannot start over on a fresh tap that missed them. Once the check has passed, later tests in the run do not wait another 5 minutes, since the tap has seen every event since and the system's idle time may count the tests' own posts. While any app has secure keyboard entry on (a password field, Terminal's Secure Keyboard Entry, a password manager), macOS hands no key events to taps, so the first check that finds it on stops the pointer tests for the rest of the run, with their own reason. As a second witness, each check compares the system's time of the last input with the time the 5-minute check passed and the last post the tests made: input later than both, by more than 0.25 s after the post, is input the tap never reported, and counts as the person back. The first unmarked event the tap sees is kept, its type and sending process, and the skip names them, since the every-type tap could also hear an event the system makes from a test's own click; refusing then is the safe side, and the name says which happened. One race cannot be closed: an unmarked event still on its way to the tap can lose to a test's post a few milliseconds later, so the person can get at most the events of one move or click before the tests stop. `PresenceTests` checks each decision with events fed by hand. `PointerScanTests` reads every file under `Tests/`, `script/` and `.claude/`, with or without an extension, skipping only known binary types (images, audio, raw samples), and fails on a file that is not UTF-8 otherwise, on a link, on a compiled AppleScript (`.scpt`, `.scptd`), on a folder it cannot read, and on a way to move the pointer or press keys outside `Presence.swift`: warping the cursor, making or posting an event (Swift, C or PyObjC), Accessibility key posts, AppleScript through System Events, and tools such as cliclick, pyautogui, pynput and Hammerspoon's event tap and mouse; a plain `osascript` notification is allowed. It feeds one sample of each pattern so a pattern that stops matching fails too. On 2026-12-04 a probe for D385 moved the pointer and flashed a panel about a dozen times while the owner was at the Mac, and the first version of this rule told the person's input from the tests' by a 0.5 s window, which let the person's input pass as the test's (review, 2026-12-05).

### D353. Source-scan checks read statements, match names by plain word bounds and list what they allow by its text

Where: `Tests/AwaazTests/SourceScan.swift` (regex, name, statements, differences), `Tests/AwaazTests/CommentLexer.swift` (Lexed.text, uncommented)

A check that guards a written rule by reading the source reads code with comments removed, and string text removed unless the rule is about strings, and reads each statement with its continuation lines joined, so `foo(` on one line and `.muted)` on the next, or a TimelineView whose schedule is on its third line, is one statement. Names match with or without a module in front (`Darwin.usleep`, `Swift.print`, `Foundation.URLSession`) and with ASCII word bounds: the default bounds of Swift's Regex follow Unicode and find none between `app.` and `keysToProcess`, so a check found nothing. An allow-list names each allowed statement by file and its exact text with spaces collapsed, never a count: a review on 2026-12-07 got a public log of new text past a count by swapping it in for an old one, and an entry whose text is no longer found fails as stale, so a list cannot keep excusing code that moved. What a scan cannot see is said in each check's message: a call reached through a helper, a closure or another function.

### D354. A main-actor test carries no time limit of its own

Where: `Tests/AwaazTests/MainActorTimeLimitsTests.swift` (MainActorTimeLimitsTests), `Tests/AwaazTests/MeetDoorTests.swift` (MeetDoorTests), `Tests/AwaazTests/MeetingCalendarTests.swift` (MeetingCalendarTests), `Tests/AwaazTests/RemoteDoorTests.swift` (RemoteDoorTests), `Tests/AwaazTests/SystemCalendarTests.swift` (SystemCalendarTests.aHeldCalendarReadHoldsNoPoolThread)

A test's `.timeLimit` counts from when the test is started, including the time it waits for the main actor, which every main-actor test in the bundle shares, so on a slow runner it fails a test for the queue in front of it rather than for anything it does. On 2026-12-08 a GitHub runner failed `theHelperHandsARosterAndSpeakingToTheMeetingWithOnlyNamesFromMeetOn` at its 60 s limit; timed step by step on the same kind of runner, its own work took 19 s, and it was reported at 108 s, about 89 s of it waiting for the main thread. A hang in such a test still fails CI by itself: `eventually` gives up at the real-work limit and names the wait (D319), and a test that never returns holds its bundle past `script/verify.py`'s per-bundle limit of 5 minutes, which stops it, samples its stacks and names the hung bundle (ADR 0014 D86).

The rule is checked: the lint, from `MainActorTimeLimitsTests.reviewed` (ADR 0014 D125), reads every `.timeLimit` in the three test targets whose default isolation is the main actor (AwaazTests, AwaazUITests and AwaazE2ETests), works out from the declaration and the types around it whether the test it governs runs on the main actor, and fails on each one that does unless `MainActorTimeLimitsTests.reviewed` gives a reason; none does. A limit on a test that is `nonisolated`, `@concurrent` or in an actor stays allowed, as do the targets built without a main-actor default, such as the three-minute limits on UnifiedRecognizerPieceTests. Before the scan, limits in CallWatcherTests and AskCardTests outlived this decision and failed under load in the loaded sweep, and the scan also found them on two MeetingWordsTests tests, six MeetingCoordinatorTests tests (three added by #71 and two by #74 while this rule was unchecked), three RemoteTakeTests tests (added by #74) and three MeetingLiveSnapshots tests, among them `latestAndANewLineInOneTurnRestAtTheBottomAndFollow`, which failed in a full UI run and passed alone; all were dropped.

### D356. The code rules are checked

Where: `Tests/AwaazTests/CodeRulesTests.swift` (CodeRulesTests)

No `print` in a library module (anything outside the app target), and no type named for a Manager or Helper and no function with a `get` prefix outside the copied FluidAudio code, which keeps its upstream names. Each fails a test, so the rule holds without a reviewer remembering it.

### D357. Source scans compile each pattern once and read each file once

Where: `Tests/AwaazTests/SourceScan.swift` (regex, statements, code)

Every check reads the source through `SourceScan`, and a check's patterns are computed properties, so a compiled pattern was made again at every use: once per statement of every file. `regex` keeps what it compiled for each thread, since `Regex<AnyRegexOutput>` is not Sendable and cannot be shared across threads, and `statements` and `code` keep each file's result by its text behind a lock, so each file is lexed once per run however many checks read it. Swift Testing runs the whole AwaazTests target at once on the Swift pool, which on a 3-core GitHub runner has 3 threads: on 2026-12-07 the product checks' scans kept those threads busy long enough that about 20 take tests gave up on their 120 s `eventually` with the coordinator still writing, twice in a row, while each scan suite passed alone. The caches cut the scan suites' CPU time from 139 s to 41 s on an M-series Mac, and under `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` the slowest take test went from 116 s to 33 s.

### D358. The E2E stand-in call can be a known call that is asked about

Where: `Sources/Awaaz/E2E/MeetingFixture.swift` (MeetingFixture.callParts, MeetingFixture.askFlag, MeetingFixture.isBrowser), `Sources/Awaaz/App/AppState.swift` (AppState.init)

The stand-in call app is made up, so it is on no call table and is never asked about. With `--e2e-ask-call` the E2E build reports it as a browser on a Meet tab, which the call watch knows, so the ask card's E2E tests see a real ask from the real watch, while every other E2E test keeps a call that is only offered. The meeting is told the same, so a call kept from that ask is a browser call that reads Meet's names (ADR 0017 D45), as a real Meet call is; the call watch and the meeting each decide whether a call is in a browser, and the stand-in answers both alike. Its microphone reports the stand-in as heard taking the microphone (ADR 0003 D220), so the watch reads its tab, as ADR 0017 D48 asks of a browser's call, and the meeting never sees it leave.

### D355. The presence check reads the session's idle clock, not the HID system clock

Where: `Tests/AwaazE2ETests/Harness/Presence.swift` (Pointer.senses)

D342 and D351 read the time since the last input from the HID system state. That clock is also reset by things that are not a person: on the GitHub runner WindowServer took a `UserIsActive` assertion named `com.apple.iohideventsystem.queue.tickle.nxevent` for Dock and for `swiftpm-testing-helper` about once a minute, and each one put the HID clock back to zero with nobody at the Mac, so the 5-minute check never passed and the pointer tests skipped (run 47982576560, 2026-12-08, the clock and `pmset -g assertions` sampled together). The session's combined state, read at the same moments, was not reset by those assertions. So both witnesses now read the session's combined state. The tap, the marker, the 5-minute check, the 0.25 s allowance after a post and the refusal under secure keyboard entry are unchanged. Before this landed, a read-only sampler on the owner's Mac read both clocks once a second for 30 minutes while the owner used it, posting nothing: the person's input reset the session clock 207 times and the HID clock 207 times, on the same sample or one apart, and the two never differed by more than 0.37 s, so the person still moves the clock the guard reads (2026-12-08).

### D390. A take that is never stored names its phase and the clock sleeps it waits on

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock.pending, TestClock.caller), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.takePhases), `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.finish)

On a GitHub runner a released take was never stored and `finish` gave up at its 120 s wait with nothing else running (run 47986136472, `whatAFixLearnedIsKeptOnItsTake`), and a failure there said only that the count was wrong. The take may have gone down a path that sleeps on the test clock, which `finish` does not move until the take is stored (D237), but stalling the pool or the main actor for 3 to 5 s at four points of a take on the owner's Mac never left it stuck, so the next failure has to say where it stopped. When the wait for the stored take gives up, the failure now names the phase of each take still in flight and every sleep pending on the test clock, with how far off it is and the function that started it. Each sleep keeps its call stack's return addresses, which cost little, and they are turned into names only when a failure asks; the name is the Swift runtime's demangled name of the first frame outside the system libraries, the clock protocol and `TestClock`.

### D391. Only TestDefaults opens a settings suite in tests, and it deletes the suite's plist

Where: `Tests/AwaazTestSupport/TestDefaults.swift` (TestDefaults), `Tests/AwaazTests/TestSettingsTests.swift` (TestSettingsTests.onlyTestDefaultsOpensASettingsSuite)

Moving suites to the temporary folder (D107) moved the leftovers there: by 2026-12-08 the temporary folder held over 13,000 `awaaz-*` and `HotkeyTests` plists, because `removePersistentDomain` empties a suite's plist but leaves the file, at a path or a plain name alike, and some tests never removed the domain at all. Each test site had its own name and its own cleanup or none, so a new test copied whichever it saw. `TestDefaults` is the one way a test gets a suite: a `UserDefaults` subclass named in the temporary folder that removes the domain, flushes it and deletes the plist when the last holder lets go, so a test holds it in its world or suite and writes no `defer`. Releasing is not enough alone: an `AppState` built in a test can outlive the test until the process ends, and one run of the changed suites left 192 plists that way, so the suites still open at exit are removed then too. `TestSettingsTests` fails on `UserDefaults(suiteName:)` anywhere under Tests/ outside `TestDefaults`, checks that a released suite's plist is gone, and runs the test bundle again as a child that holds a suite until it exits, to check the exit pass removes it.

### D392. A loaded sweep runs every test target ten times at once on GitHub

Where: `.github/workflows/sweep.yml`, `script/verify.py` (TIME_LIMITS, AWAAZ_TESTS_LIMIT)

Flaky tests were found one at a time, each when it happened to fail a pull request, and fixed one at a time (eight in one day, 2026-12-08). The sweep finds them all at once: ten jobs on GitHub's Mac runners each run every test target but the UI snapshots with `script/verify.py tests --force`, while two busy processes per core run for the whole run, three rounds in each job, so any test that assumes how fast the machine is fails now rather than at random. It runs on a push to a `sweep/` branch or by hand, and keeps each job's logs. Its per-bundle limit is 15 minutes instead of 5 (`AWAAZ_TESTS_LIMIT`), so a bundle slowed by the load still reports every failure in it instead of being stopped; a real hang still ends at that limit with the stacks of the stuck process.

### D393. A pull request's new or changed test suites run ten times under load before it lands

Where: `script/flake-gate.py` (suites_of, users, changed_suites, HOGS_PER_CORE), `.github/workflows/ci.yml` (test job, Changed suites ten times under load step)

A flaky test used to land green and fail later on someone else's pull request, where it had to be found and fixed on its own. On every pull request the last step of CI's test job finds the suites the Swift files under `Tests/` the pull request adds or changes run in, uses the build the tests just ran from, and runs only those suites ten times, at most 16 tests at once as every bundle `script/verify.py` runs (D395), while two busy processes per core keep the runner loaded; any failure in any round fails the pull request and prints its issues. A pull request that changes no test file runs no rounds. The UI snapshot and end-to-end targets are left out: the UI suites draw on the main thread for minutes, and CI's test job already compares them once on every pull request (D8), while the end-to-end tests need the built app; the sweep covers the UI suites under load. When the pull request changes a shared test file (a changed test file with no test in it, such as a fake, a rig or a fixture), the gate runs the suites that can reach it (D456). When it cannot tell which those are, as for anything in `Tests/AwaazTestSupport`, it runs every test target but the UI snapshots three times under the same load, two to five minutes a round (140 to 278 s in the width 16 sweep at two per core, run 48045340416), so the build and three rounds fit the job's time (D433). Otherwise it runs only the changed suites, which adds minutes, not the whole run again. The suites are read from each file's code, its strings, comments and regex literals left out (a file holding code samples in strings named suites that do not exist): every type named `...Tests` the file declares, and every one it extends with something of its own, a test or a helper, so tests added in an extension of another file's suite count. An extension that only nests suites, as each remote test file does with `extension SocketTests { struct CommandTests {...} }`, asks for the nested suites alone: asking for the outer one ran all twelve of its suites for a change to one, and a gate run for a change to `CommandTests` failed on a flaky `MeetFloodTests` it never touched (2026-12-08). What that leaves out is a helper one suite keeps for others, as `CommandTests.Command`, so the suites of other test files that name a changed suite run too, one step only. A file whose braces the reader cannot balance is taken as shared. The reader follows the rules of the repo's own Swift lexer (`Tests/AwaazTests/CommentLexer.swift`), and every Swift file in the repo balanced under it on 2026-12-08. The load is the heaviest one main passes ten runs out of ten (`HOGS_PER_CORE`). At first that was one busy process per core: two per core failed 8 of 10 runs on takes that miss their first step (the sweep's mechanism A), and a gate at a load main fails would block every pull request that touches a take test. Capping how many tests run at once (D395) fixed A: the sweep at two per core then had no failure but a comment-rule violation in 30 rounds, so the gate runs at two per core.

### D394. A remote test reads each reply before it sends the next request

Where: `Tests/AwaazRemoteTests/FileDescriptorTests.swift` (FileDescriptorTests.aFileSentWithAnythingButATranscribeIsClosed), `Tests/AwaazRemoteTests/FakeHearing.swift` (FakeHearing.statusGate)

Replies to requests sent back to back on one connection can come in either order (ADR 0015 D16): the server answers a status from a task of its own once the app has said how it is, and rejects an unreadable line at once. The test that a file sent with any request but a transcribe is closed sent a status, a bad line and a cancel back to back, each with a file, and then read the status reply first; on a loaded runner the rejection went out before the status, and both reads failed (GitHub CI and the flake sweep, 2026-12-08). Waiting for each file to close did not order them, since the server closes a status's file before it asks the app. The fake app now holds its status answer until the test lets it go, which made the old order fail every run, and the test reads each answered request's reply before it sends the next line (its cancel, which nothing runs for, is answered by nothing), so the order of the replies no longer matters and the file is shown closed before the app has answered.

### D395. Every test bundle runs at most 16 tests at once, and a probe proves the cap holds

Where: `script/verify.py` (TEST_WIDTH, width_environment, Bundles.environment), `script/flake-gate.py` (Rounds, runner_self_test), `Tests/AwaazTests/TestWidthTests.swift` (TestWidthTests)

Swift Testing starts every test of a bundle at once unless told otherwise, so AwaazTests started about 900 tests together on a 3-core runner. Every wall-clock budget a test has then pays for all the others' work as well as its own: on the loaded sweep (D392) at two busy processes per core, 8 of 10 jobs failed on takes whose first step missed `eventually`'s 120 s (mechanism A), and on plain CI an AwaazTests run stalled past 5 minutes with 464 tests in flight. Polling less often did not help: with `eventually` backing off from 5 ms to 100 ms the same load failed 10 of 10. Capping the bundle at 16 tests at once with `SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH` left no failure but a comment-rule violation in 30 rounds at the same load (run 48045340416): every round failed `everyCommentIsAnAllowedKind` on a comment in the sweep branch's own `script/flake-gate.py`, which main does not have, and no other test failed, so no take failed. The width was measured: on plain CI the tests took 112 s at width 8, 111 s at 16, 91 s at 32 and 69 s uncapped after the build (AwaazTests 81, 87, 66 and 64 s), but width 32 at two per core failed 3 of 9 jobs, so 16 is the fastest width shown to hold under load; it costs about 40 s of a CI run against no cap. `script/verify.py` is the one owner of the width (`TEST_WIDTH`, `width_environment`): it sets the variable for every bundle it runs, CI and the sweep run tests through it, and the flake gate's filtered rounds run each bundle through the same `Bundles` (ADR 0014 D124), so at the same width. The variable is experimental, so a toolchain may drop it without a word; `verify.py` also passes the width it asked for as `AWAAZ_TEST_WIDTH`, and `TestWidthTests` runs 128 cases that each hold their slot until more of them than that width run together, and fails if they ever do. With the cap removed it failed every time on a Mac (26 at once against 16, and 42 against 32 in three runs of three); with the cap it passes. Run outside `verify.py`, where nothing asks for a width, the probe is skipped.

### D396. On the GitHub runner the idle clock is no witness for the person

Where: `Tests/AwaazE2ETests/Harness/Presence.swift` (Presence.idle), `Tests/AwaazE2ETests/Harness/E2EEnvironment.swift` (E2EEnvironment.onHostedRunner)

D355 moved both presence witnesses from the HID clock to the session's combined clock, because WindowServer's tickle assertions reset the HID clock on the runner about once a minute. The session clock is not quiet there either. On main's E2E run 48057364958 (2026-12-08) all 173 tests passed, but the three MeetingLive pointer tests skipped with "the person used the Mac 285 s ago": the session clock had been reset during the job's setup, about 134 s before the first E2E test and with no event the tap saw, so the 5-minute check had not passed when the pointer tests came up. On #57's own run the same tests ran. Whether they run depended on how long the build took after an unknown reset, which nobody sits at the runner to cause. So on a GitHub-hosted runner the idle clock is not read. That runner is recognized by `GITHUB_ACTIONS` being `true` and `RUNNER_ENVIRONMENT` being `github-hosted` together (`E2EEnvironment.onHostedRunner`), not by `GITHUB_ACTIONS` alone, which is also set on a self-hosted runner, under `act` and in a local repro such as `GITHUB_ACTIONS=true script/e2e.sh --i-am-away`, where a person may be at the Mac and the 5-minute wait must hold (D342). There `Presence.idle` reports it as never reset, the 5-minute check passes and the idle clock never takes a post for the person. The event tap is unchanged there: an event from another process after the first post still refuses the pointer, and the skip names that event's type and process, so a pointer test that does not run on the runner says what it saw. Off the runner, on a Mac someone uses, nothing changes: both witnesses, the 5-minute check, the marker, the 0.25 s allowance and the refusal under secure keyboard entry stay as D342, D351 and D355 set them.

### D397. A test that re-runs the testing helper puts the sanitizer runtime back

Where: `Tests/AwaazTestSupport/TestingHelper.swift` (TestingHelper.run(filter:adding:), TestingHelper.environment(adding:)), `Tests/AwaazTests/TestSettingsTests.swift` (TestSettingsTests.aSuiteHeldUntilExitIsRemovedThen), `script/verify.py` (Bundles.environment(name)), `Tests/AwaazTests/TestingHelperTests.swift` (TestingHelperTests.anExitTestRunsItsBody)

A test that needs a fresh process, as one checking what happens at exit, re-runs the testing helper that runs it on one test, through `TestingHelper.run`, which names the child's death and its stderr when it fails. A sanitized bundle runs with its sanitizer's runtime inserted through `DYLD_INSERT_LIBRARIES` (ADR 0014 D91), and the runtime removes itself from that variable once loaded, so children do not inherit it (its `strip_env` option, on by default on Apple platforms: the runtime's own option text reads "Whether to remove the sanitizer from DYLD_INSERT_LIBRARIES to avoid passing it to children on Apple platforms. Default is true.", in `libclang_rt.tsan_osx_dynamic.dylib` from Xcode 27, and the option is one of the common flags in LLVM compiler-rt's `sanitizer_common/sanitizer_flags.inc`). A helper re-run with the test's own environment therefore started without the runtime and aborted at once ("Interceptors are not working ... loaded too late"), status 6, under both sanitizers in every run, which stopped a release on 2026-12-08; the child's stderr went to /dev/null, so the cause was hidden. `TestingHelper` puts back the sanitizer runtimes the test process has loaded, found among its loaded images, rather than turning `strip_env` off, which would insert the sanitizer into every tool a test starts.

An exit test (`#expect(processExitsWith:)`) starts its child from Swift Testing, not through `TestingHelper`, with the test process's environment, so under a sanitizer that child aborted the same way: on 2026-12-28 five crash tests of the store failed under Thread Sanitizer with `.signal(SIGABRT)` where their bodies end on SIGKILL (run 52351828603). Swift Testing puts the path in `XCTestBundleInjectPath` into an exit test child's `DYLD_INSERT_LIBRARIES`, as it does for a library XCTest inserted, and takes the variable out of that child (`ExitTest.swift` in swift-testing; the string is in Xcode 27's `Testing.framework`). `script/verify.py` therefore names the sanitizer runtimes there too. Only exit test children read the variable, so no other tool a test starts gets the sanitizer.

### D398. Key tap tests feed the real tap code on the real uptime clock

Where: `Tests/AwaazInsertTests/TapAndWatcherTests.swift` (TapAndWatcherTests), `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor.TapEvent, HotkeyMonitor.untappedEdges)

The real monitor records each key at its own timestamp on the real uptime clock, on a thread of its own as the tap does, while the real watcher judges on the test's clock. That clock starts at the real uptime and only moves forward, so a key stamped as the test runs is after the write and inside the input window, and one stamped before the clock's start is before the write, however slow the run. Awaaz's own keys are stamped as the test runs too, as posting would stamp them, so an untagged one would count as the person's. A test that checks the edges the tap code makes for the take reads them from `HotkeyMonitor.untappedEdges`, which streams what `handle` delivers with no tap installed, since a tap needs Accessibility and a run loop that no test has. The tap's callback reads each event into a `HotkeyMonitor.TapEvent` (its type, key code, flags, autorepeat, source user data and timestamp) and the monitor decides on that value alone, so these tests hand it values and never make a key event, which only `Presence.swift` may do (D342). Awaaz's own Cmd+V and Delete still come from `SystemKeyEvents`, the app's real code, and reach the monitor through the same reading the callback does, and so does a person's key, a Delete from `SystemKeyEvents` with its tag cleared and its timestamp set, so the time the reading takes from a real event is checked.

### D401. An E2E call can be one awaaz cannot hear, and settings are never opened

Where: `Sources/Awaaz/E2E/MeetingFixture.swift` (MeetingFixture.unheardFlag, MeetingFixture.openedLog(in:)), `Sources/Awaaz/App/AppState.swift` (AppState.init), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aCallAwaazCannotHearSaysSoInThePanelAndMenu)

With `--e2e-meeting-unheard` the stand-in call track says nothing, only exact zeros, and the grant check answers denied, as a Mac with System Audio Recording off for awaaz does. An E2E launch never opens a URL: each one it would open is appended to `opened.txt` in its throwaway folder, so a test can choose the line and read where it would go without System Settings coming up on the screen.

### D399. The text reader is warmed in a process of its own before the UI shards start

Where: `script/verify.py` (warm_text_reader, warm_failure, verify, Bundles.run), `Tests/AwaazUITests/TextCheckWarmUp.swift` (TextCheckWarmUp), `Tests/AwaazTests/VerifyScriptTests.swift` (VerifyScriptTests.warmUp)

Vision's accurate text reader runs a Neural Engine model through Core ML even when every stage is pinned to the CPU (D316): with each stage on the CPU, `.accurate` still talked to the Neural Engine daemon and left three compiled bundles in `~/Library/Caches/<process>/com.apple.e5rt.e5bundlecache` (2026-12-08). When that cache is cold, the first read in a process waits on a compile, and the compile can end in `e5rtError(... create_precompiled_compute_operation ..., 13)`: on 2026-12-08 a single test process, with no other one running, failed `aLongLineShowsInFull` that way the moment its 14 s compile finished, and on 2026-12-07 `noLabelIsCutShortOnAPage` failed the same way in two eval runs. A process that starts after a failed compile finds the model compiled and reads normally (six of six after a failed run). So verify.py reads text once in a process of its own before the UI shards start, filtered to `warmsTheTextReader`; on GitHub's runner, where the accurate reader cannot compile at all, it skips the warm-up with the text checks (D427). That test is skipped unless `AWAAZ_WARM_TEXT_READER` is set and writes `TextCheckWarmUp: the text reader read a line` once it has read, and verify.py counts the warm-up done only on an exit status of 0 with that line in its log, so a warm-up that read nothing, skipped or filtered to no test, fails rather than passes. The fast reader would need no model, but on the 276 snapshot references it read 9,342 of the accurate reader's 17,043 words and missed one cut line, so the checks keep the accurate reader.

Only a warm-up whose log names `create_precompiled_compute_operation`, the compile that fails, is tried once more, in a new process. Any other failure, or that compile failing twice, fails AwaazUITests alone, saying what each try did (hung past the time limit, ran no test, crashed, failed with its exit status and the tests it names, or read nothing) and where its log is; the UI shards do not start, and the other targets run as usual. The warm-up runs after the build and before every other bundle, so a run with the UI tests in it waits for it: seconds once the model is compiled, at most two tries of the time limit (300 s each for `tests`) when it hangs. `VerifyScriptTests` drives the rule with a stand-in bundle runner over canned logs, and checks that verify.py's key, test name and line are the ones `TextCheckWarmUp.swift` uses. That the warm-up keeps the shards from a cold compile is inferred, not shown: the failure is not reproduced in a test, since a cold cache needs the test process's `com.apple.e5rt.e5bundlecache` removed first, and the cause rests on the logs above and on a run of six fresh processes at once that failed four (2026-12-08), which later runs of the same kind did not repeat. The check that would show it removes that cache and then runs verify.py with the UI tests: the warm-up should meet the compile, and none of the four shards should log an e5rtError.

### D400. A remote test waits for the app to take a Meet signal, not for a status reply

Where: `Tests/AwaazRemoteTests/FakeHearing.swift` (FakeHearing.entered), `Tests/AwaazRemoteTests/MeetFloodTests.swift` (MeetFloodTests), `Tests/AwaazRemoteTests/MeetSwitchTests.swift` (MeetSwitchTests.aSignalHandedOverAfterAQuickOffAndOnNeverReachesTheApp, MeetSwitchTests.aCheckThatAnswersAllowedAfterTheSwitchWentOffKeepsTheCallRefused)

A Meet connection's signals go into a queue the moment their lines are read, and a task of the connection's own takes them out: it first asks whether Names from Meet is on (ADR 0015 D29), then hands each signal to the app in turn, and a signal counts against the backlog (ADR 0015 D21) until it is handed over. A status reply only says the server has read every line sent before it, since lines on one connection are read in order; it says nothing about how far that task has got. Three tests took it as proof that the first signal was already in the app's hands. On a loaded machine the task had not run yet: the flood test's fifth signal overflowed a backlog it should have fitted, the connection closed, and the test waited out its 60 s limit for a signal that never came (the flake gate, 2026-12-08); the switch test turned the switch off before the task had its answer, so by D29 the call was never heard and the roster it waited for never came (the flake gate on #82, 2026-12-08). The fake app now says when it takes a signal (`entered`, before its own gate), and the tests wait for that. The flood tests also hold the switch's answer until the status reply has come, which is the order that failed, so they take it every run instead of only under load. What the switch test met by chance, an answer that comes back after the switch went off, is checked on the permit itself: it stays refused, owes no `left`, and is closed when the switch comes back on. The switch test still asks for a status reply after its two lines, before it waits for `entered`: the reply proves the second signal is in the queue before the switch goes off, which is what the test is about, and `entered` proves the first was handed over.

### D402. Delete question arguments for UI tests

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.init), `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage.init)

As D69 and D70: `deletingSelection`, for the offscreen UI tests, starts History asking whether to delete the selected takes, and `removingAllLearned` starts the Dictionary asking whether to remove that many learned words. Each builds the same question value the page's own button builds, so the sheet the tests open reads the count it was asked with.

### D403. The E2E build can report what macOS shows of its audio grant

Where: `Sources/Awaaz/E2E/ProbeLaunch.swift` (ProbeLaunch), `script/probe-system-audio.sh`

macOS keeps System Audio Recording per app, so a probe of the grant has to run as an app the owner can switch off without touching Awaaz or Awaaz Dev. The E2E build, launched by `open` so it is its own responsible process, with `--e2e-probe-system-audio <report>`, runs `SystemAudioProbe` (ADR 0003 D218), writes the report and quits before it opens a store, a window or a menu. Its grant is signed to its own bundle id, so a rebuild keeps the owner's switch. On a Mac where the Awaaz E2E grant was never decided, the first run brings up the macOS consent prompt for System Audio Recording, so the owner runs it, never an agent.

### D405. Every child process a test starts goes through ChildProcess, which keeps its stderr for the failure message

Where: `Tests/AwaazTestSupport/ChildProcess.swift` (ChildProcess, ChildProcess.reportSoFar, ChildProcess.write(_:), ChildProcess.finished(), ChildProcess.finished(within:killingAfter:)), `Tests/AwaazTests/ChildProcessTests.swift` (ChildProcessTests.onlyChildProcessStartsAProcess, ChildProcessTests.aWriteToAChildThatIsGoneFailsWithItsReport), `Tests/AwaazTests/TestingHelperTests.swift` (TestingHelperTests.pausesUntilTheDeadlineStopsIt)

The sanitized helper's abort (D397) stayed hidden because its stderr went to /dev/null, and on 2026-12-08 sixteen places under Tests/ still started a `Process` by hand, each its own way: two sent stderr to /dev/null, six left it in the run's log away from the failure (one of them never checked the child's status), and four read their pipes only after the child ended, which stalls a child that writes more than a pipe holds. `ChildProcess` is the one way a test starts a process: it writes the child's output and stderr to files in a scratch folder it removes when the child ends, waits through the termination handler without blocking a thread, and returns how the child ended (an exit status or a signal), its output and its stderr, with a `report` that a failing `#require` or `#expect` prints. A tool whose log interleaves both streams asks for stderr in the output, and a long running child is stopped with `stop()`. A child that reads input gets a pipe the test writes to only through `write(_:)` and `closeInput()`, whose write end is set to `F_SETNOSIGPIPE`: the test runner does not ignore SIGPIPE, so a write to a child that has died, as a helper that ends after handing over its frames, would otherwise kill the whole test process on signal 13 with no issue and no report, where it now throws EPIPE, which `write(_:)` turns into an error carrying `reportSoFar`, so only that test fails and it says why. A test that can fail before it waits for its child, as one that requires something the child should have done, puts `reportSoFar` in that failure's message: how the child ended if it has, or else its stderr so far, read from the file at that moment and kept once the scratch folder is gone. A child that may not end on its own is waited for with `finished(within:)`, which stops it past the deadline and says so in its report, so the test always gets the report and never leaves the child running; `TestingHelper.run` waits for its child this way. Every stop sends SIGTERM and then SIGKILL to a child still running 5 seconds later (`sigkillAfterSigterm`), so one that ignores SIGTERM cannot hold the wait forever; that grace is a reviewed real-time wait (D318), since it only decides how a child that ignores the stop dies and no test result waits on it. Waiting is cancellable: a test past its `.timeLimit` is cancelled, and `finished()` stops the child when its task is cancelled and still returns the report, where waiting on the result alone ignored cancellation and kept the run going until the CI job's own timeout. The testing helper's deadline test pauses its child, and that child first sets a 120 s alarm on itself, so a broken deadline still leaves no paused child behind. Output a grandchild writes after the direct child has exited is cut off, since the files are read as soon as the child ends, where the pipes they replace were read until every process holding them had closed them. `ChildProcessTests` fails on `Process()`, `Process.init(`, `Process.run(`, `Process.launchedProcess(` or a `Process` typed variable set to `.init(`, with or without a module in front (D353), anywhere under Tests/ outside `ChildProcess`.

### D404. A screen words take waits for its audio and its stored take, not for a clock

Where: `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer.waitUntilFed), `Tests/AwaazTests/ScreenWordsTakeTests.swift` (ScreenWordsTakeTests.take)

Each screen words test presses the key, waits until the take's ten buffers are fed, lets go, and waits for the take to be stored. All three waits polled with `eventually`, so they counted real time, while every step between the press and the tenth buffer waits its turn on the main actor that all the bundle's tests share. On the flake gate for #82 (run 48180683659, 2026-12-08), a round of every test target at one busy process per core held that work past `eventually`'s 2 minutes (D319) in all three tests at once, and the rest of each test then passed, so the take was slow, not wrong: the sweep's mechanism A (D393), which the sweep had already seen in this suite. `FakeRecognizer.waitUntilFed` now returns when `feed` has been called that many times, resumed from inside `feed`, and the test takes the stored take from the coordinator's own `stored` (ADR 0007 D26), which runs once the take is saved and its session is over, so `hasTakeInFlight` is checked once rather than polled. Nothing in the test counts time, so a starved runner makes it slower, not red. A take that never feeds or is never stored now holds its test instead of failing it after 2 minutes; `script/verify.py` stops the bundle at its time limit with the stacks of the stuck process (ADR 0014 D86), which show the wait it is in.

### D407. A test names the sleep it waits for by its deadline, never by a count of sleepers taken before

Where: `Tests/AwaazTests/SleeperCountTests.swift` (SleeperCountTests), `Tests/AwaazTestSupport/TestClock.swift` (TestClock.deadlines), `Tests/AwaazTests/MeetingWordsTests.swift` (MeetingWordsTests.aLineHeardWhileTheWindowIsReadAgainIsCorrectedWithTheWordsReadBefore, MeetingWordsTests.theCallWindowIsReadAgainEachMinute, MeetingWordsTests.aPausedMeetingDoesNotReadTheCallWindow), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests), `Tests/AwaazTests/MeetingHearingTests.swift` (MeetingHearingTests)

On the flake gate for #104 (run 48220569047, 2026-12-09), `aLineHeardWhileTheWindowIsReadAgainIsCorrectedWithTheWordsReadBefore` failed 1 round in 10: after the minute's wake the call window's second read never started. The test moved the clock on once the window had counted the first read and the clock held one sleeper more than before the call. Neither says the first read has landed: the reader returns on a Dispatch thread and the read lands on the main actor after it, and a minute's wake that comes while a read still runs skips its read (ADR 0017 D25), so the next read was due a minute later than the test ever moved the clock. A window that holds the first read until after the wake gives the old test that order on every run, with no load. The test now waits until `readsCallWindow` is false before it moves the clock, and holds the first read on purpose, so every run takes the path a loaded runner took once. Neither the test nor the minute's read changed in #104, and no call audio had played when the clock moved, so the check of a silent call (ADR 0017 D46) had set no sleep yet: the same failure could happen on main.

The count was the second fault. The meeting rig's clock carries the minute's wake, the end grace, the tag hold, the quit drain, the take's own sleeps and, since #104, the check of a silent call, which comes and goes within a call. A count taken before and compared after says that some sleep came, not which, so a wait can pass on another sleep and move the clock before the one it means is set, whose deadline is then counted from after the jump. Each such wait now names the sleep by its deadline in `deadlines`, the clock's now plus the duration the code sleeps for, as `MeetingCalendarTests` already did, and a check that nothing is pending compares with zero. `SleeperCountTests` fails on any `.sleeping`, `.deadlines.count` or `.pending.count` under Tests/ that is not compared with a number, which catches a count taken before in the forms the tests use; a count written as the number first (`0 == clock.sleeping`) is flagged too and should be turned around. Zero, and a fixed count on a clock that one part owns alone, stay; the scan cannot tell who owns a clock, so the fixed counts left on the shared meeting clock (MeetingSpeakersTests, after Stop) hold only because Stop cancels every other sleep first. A read that has been counted has not landed: the reader counts it on its own thread and the words reach the main actor later, so a test that needs a read's words waits until `readsCallWindow` is false, as every MeetingWordsTests test that reads the window now does.

### D406. A take test hears what the person was told from the announcements

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.Announcements, HotkeyTakeTests.withRig), `Tests/AwaazTests/StuckRecognizerTests.swift` (aTakeWhileTheRecognizerIsStuckSaysSoAtOnce, aTakeWaitingOnATurnThatGetsStuckSaysSo)

The hotkey take rig's preview runs on the real clock, so an error caption leaves after its 3 s hold (`Brand.Timing.errorHold`) whether or not a test polling for it has looked yet. Under Address Sanitizer on a GitHub runner a take that waited on a stuck turn was refused and showed "The speech engine is stuck", and `aTakeWaitingOnATurnThatGetsStuckSaysSo` still gave up after 120 s without seeing the caption (run 48181520351), and on plain CI the same test failed the same way on another pull request's test job (run 48216733416). The rig now keeps every line the preview announces, which the preview says once for each caption it shows and which stays, and the two stuck tests wait for the caption there, so a slow poll can no longer miss it. The rig also stops posting those lines to VoiceOver on the machine running the tests. The rig's preview stays on the real clock: only what the stuck tests wait on changes.

### D410. The landing and missed take rigs hold the pill on a clock no test moves

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.withRig), `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.withRig)

Both rigs built their `PreviewModel` on the real clock, so every caption the pill showed left after its own hold whether or not the test had looked yet: a missed click's caption after 1.5 s (`PreviewPhase.carryMissedHold`), the landed and clipboard captions after 2.5 s, an error after 3 s, a carry after 11 s. Their tests read those captions after waits on real work: ten poll for one with `eventually` (six for a missed click, one for an error in each suite, two for the carry after an escape), and nine read one plainly after waiting for the take to be stored or pasted, where the landed caption is set as storing starts. More act on a carry the test started before such a wait, which a carry that ran out turns into no change or another one: a Done, the carry card's Done, the setting going off, an escape and a paste by hand, each read in the same turn as its action, and the poll for the carry card before the card's Done. On a loaded runner, whose main actor runs every test's work in turn (D319), the hold can end before the test looks: the poll then waits out its 2 minutes for a caption that has come and gone, and the plain read finds the pill idle. Each rig now gives its preview a `TestClock` that no test moves, so a caption stays until the take's own code changes it, and a read, polled or plain, sees what the take showed. The announcements D406 keeps would have caught the polls only: the pill's state also decides what the take does next, since a click's miss and a drop's landed caption are shown only while the pill is carrying (`TakeCoordinator.carry`, `TakeCoordinator.drop`), so a carry pill that left on its own turned the next miss or drop into no caption at all. The hotkey take rig keeps its preview on the real clock: its tests need the pill shown, and an empty armed or listening pill shows only after `Brand.Timing.armedShowDelay` on the preview's own clock (`PreviewModel.scheduleShow`), which a clock nothing moves never reaches; what its tests read stays put (the lock badge while a take is locked) or is heard through the announcements (D406). The landing rig also gives a carry an hour (`TakeCoordinator.Parts.carryDuration`), since `Carrier` counts its 10 s on the real clock and a carry that ended on its own would stop hearing the clicks its tests send next; no landing test checks that a carry runs out. No test in either suite checks that a hold ends: PreviewModelHoldTests does that, on clocks of its own. Both rigs also stop posting the preview's lines to VoiceOver, as the hotkey rig does (D406): when a test ends and its clock stops, every hold still waiting ends at once and the pill says its next line. On 2026-12-09 every `eventually` under Tests/ that reads a pill phase, a card or a notice was read for the same fault: the rest run on a `TestClock` that only their own test moves, so a hold ends at the same step on every run and never by how long the runner took, or wait for a state that stays until the test changes it (a meeting's phase while a fake holds it, the lock badge while a take is locked).

### D408. A clock can hold a woken sleep until the advance that woke it returns

Where: `Tests/AwaazTestSupport/TestClock.swift` (TestClock.init, TestClock.returnAfterAdvancing, TestClock.advance(by:)), `Tests/AwaazTests/PreviewModelHoldTests.swift` (PreviewModelHoldTests.lateClock)

`advance` yields 20 times after each wake (D219), which usually lets the woken task run before `advance` returns, but nothing makes it run: on the flake gate for #109 (run 48229434522, round 4 of 10, 2026-12-09) `insertedHoldsShorterOnlyWhenTheCardFlies` read `preview.phase` right after the advance that ended the hold and found the pill not yet idle, because the hold's task had not run yet. A test that reads what a woken task did, right after the advance, passes only when the machine is idle enough. `TestClock(wakesLate: true)` makes such a read fail every time: a sleep it wakes during an `advance` returns only once that advance has returned, which is what a loaded runner does at random. A check of what a wake did then has to wait for it (`eventually` on the effect, or `run(until:)`), while a check that nothing happened yet, made while nothing is due, stays a plain read. Every clock in PreviewModelHoldTests wakes late, so a read there that does not wait fails on its first run instead of once in a while. The mode suits a suite whose woken tasks start no sleep that is due within the same advance: such a sleep starts only after the advance has moved the clock to its target, so it would be due later than the code asks.

The six tests in PreviewModelHoldTests that check a hold's end read the pill right after the advance that ended it, which the late clock fails every time; they now wait for the pill with `eventually`. No other read right after an `advance` under Tests/ checks what a wake did: each of the 42 left checks that nothing has happened yet, or reads the clock itself (D219).

### D409. A test that moves the clock past a timer first waits for the timer to start

Where: `Tests/AwaazTests/StuckRecognizerTests.swift` (HotkeyTakeTests.aTakeWaitingOnATurnThatGetsStuckSaysSo, HotkeyTakeTests.putAwayTimer, HotkeyTakeTests.Gate), `Tests/AwaazTestSupport/TestClock.swift` (TestClock.init, TestClock.started), `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.withRig)

`aTakeWaitingOnATurnThatGetsStuckSaysSo` ends a take the recognizer never puts away, moves the clock 45 s on, starts a second take, and then lets the clock run at most 6 s more for the put-away to pass its 50 s deadline (`TakeCoordinator.stuckAfter`). The put-away's timer is a task of its own (`RecognizerLine.puttingAway`), and the test moved the clock as soon as the first take had ended, which does not mean that task has started its sleep yet: when it starts after the move, its 50 s count from the new time, the 6 s never reach it, and the test gives up after 2 minutes. `TestClock(startsLate:)` is handed the name of the function that starts each sleep, as `pending` names it (D390), and a sleep starts only when that closure returns, counting its length from then. The test holds the put-away's timer that way until the first take has ended, which is the order a loaded runner can take, so the old test failed it every time. The test now waits until `pending` lists a sleep set by `RecognizerLine.puttingAway` before it moves the clock.

### D411. A test that checks a margin has not passed first waits for the margin's own deadline

Where: `Tests/AwaazTests/RemoteTakeTests.swift` (HotkeyTakeTests.aLongFileFinishingPastTheTakesMarginIsHeard, HotkeyTakeTests.aRequestThatWaitedInLineHasItsWholeMarginOnceHeard), `Tests/AwaazTests/PreviewModelHoldTests.swift` (aSecondCopiedRestartsTheHoldAndAnnouncesAgain, aNoticeWaitsWhileThePointerIsOnTheCard, aNoticeShownUnderThePointerWaitsForItToGo), `Tests/AwaazTests/SavedCardTests.swift` (aCancelledHoldNeverEnds)

A remote request gets a margin of its file's length plus `stuckAfter` (ADR 0001 D77), from a task in `RecognizerLine.hear` that waits for the file to be opened and then sleeps that long. The two tests moved the clock as soon as the file was fed and then checked that the request was still unanswered, but a fed file does not mean the margin's sleep has started: when it starts after the move, it counts from the new time, and the check that nothing has happened yet passes whatever the margin is. Held that way with `TestClock(startsLate:)` (D409), both old tests passed with a margin of `stuckAfter` alone counted from the request, which is the bug each of them is there to catch. Each test now reads the clock once the file is fed and waits until `deadlines` holds a sleep due exactly the file's length plus `stuckAfter` from then, before it moves the clock. That wait is also the check: a margin of another length, or one that started while the request waited in line and the clock moved, is never due at that instant, and the test gives up. The tests do not hold the margin with `startsLate` as D409's test holds its timer, because a held sleep counts its length from its release, so a margin started too early would look right once released after the line; the red branches hold it instead. The second test's first move, made while the request waits in line, is checked only through the margin's length: a margin wrongly started in line that registered after that move would be due at the same instant as a right one. Today's code cannot start one there, since the length is known only once the file opens.

A sweep of every `advance` under Tests/ (2026-12-09: 101 moves, about 41 with no clock wait just before) found two more checks that a sleep started after the move makes pass whatever the code does, both where correct code starts no sleep at all: `PreviewModelHoldTests.aNoticeShownUnderThePointerWaitsForItToGo` and `SavedCardTests.aCancelledHoldNeverEnds`. In each, a wrong hold would start from a main actor task queued just before the move, and that task always runs after the move: the tests' `advance` runs on their main actor, and its first wake moves `now` before its first yield. Each now checks after the move that nothing sleeps, as `aCardShownUnderThePointerWaitsForItToLeave` already did. The same hold suite's other reads that nothing has ended yet, made right after a move on the late clock of D408, now also check that the move woke nothing: the late clock resumes a woken sleep only as the advance returns, so the read alone runs before a hold that ran out too soon could act. The rest wake a sleep the test has already waited for, wake a sleep due at a fixed instant counted before the move (`SpeakerWorker.Deadline`, the meeting calendar's bound from the press), check that nothing happens where correct code starts no sleep and nothing is queued to start one, move a counter the code reads rather than a clock it sleeps on (the field watch and hang watchdog fakes), wake no sleep a checked effect hangs on (TakeCoordinatorLearningTests' 300 ms moves, whose notices are polled; the 600 s moves after a stop in MeetingCoordinatorTests and MeetingWordsTests, where the minute loop sleeps again in the same job), or are the call-spoke check in MeetingCoordinatorTests, which waits on `deadlines` since D407. AskCardTests' answer check and the first move above miss a fault only when two happen at once or a timer is set implausibly short, and stay as they are. The clock does not catch the class itself: a `sleep(for:)` reaches it as `sleep(until:)` at an instant already counted from its time, so it cannot tell a length that starts late from a fixed deadline, and a mode that started every sleep late would fail correct tests whose deadline is fixed. A report-only check could flag a sleep whose task read `now` after an advance made its last move, but it would see main actor tasks queued before the move every time, starts that pass through the thread pool only by chance, and never a sleep that starts after the advance returns or one correct code never starts, which the checks that nothing sleeps cover; it is not built.

### D412. A write to a child that has ended fails from its recorded end, not from the pipe

Where: `Tests/AwaazTestSupport/ChildProcess.swift` (ChildProcess.write(_:), ChildProcess.closeInput()), `Tests/AwaazTests/ChildProcessTests.swift` (ChildProcessTests.aWriteToAChildThatIsGoneFailsWhileAnotherProcessStillHoldsItsInput, ChildProcessTests.aChildHoldsNoFileOfTheTestProcessButItsOwnThree, ChildProcessTests.aWriteToARunningChildThatClosedItsInputFailsOnTheBrokenPipe)

On the flake gate for #124 (run 48353543453, 2026-12-09), in round 1 of 3, `aWriteToAChildThatIsGoneFailsWithItsReport` waited for its child to exit 5, then wrote to it, and the write succeeded. That round's test process had stalled: every ChildProcessTests test finished at about 138 s. `write(_:)` (D405) learned that the child was gone only from EPIPE, and a pipe gives EPIPE only once no process anywhere holds its read end, so anything else still holding it took the write into the pipe's buffer. The first guess, a sibling child that inherited the read end, cannot happen: Foundation's `Process` spawns with `posix_spawn` under the kernel's close-on-exec default and maps only the child's three standard files, so a child holds none of the test process's other files, pending pipes included. `aChildHoldsNoFileOfTheTestProcessButItsOwnThree` lists every file from 3 to 255 that a shell child holds while another child's pipe is open and the test process holds a file at 200 or above that stays open at launch, and finds only the child's own file 9, which shows the listing sees a file when one is there. What held the read end in that round is not known. A holder is not always a bug either: a child that leaves a background process with its stdin, as a shell does with `cmd <&3 &`, is gone while its pipe still has a reader. `aWriteToAChildThatIsGoneFailsWhileAnotherProcessStillHoldsItsInput` starts such a child, and before this change its write succeeded on every run. `write(_:)` now first reads the end that the termination handler recorded, which is always set by the time `finished()` returns, and throws `WriteFailed` with the cause "the child has ended" and the child's report, whoever still holds the pipe. A write before the end is recorded still goes to the pipe and fails on EPIPE as D405 says; `aWriteToARunningChildThatClosedItsInputFailsOnTheBrokenPipe` keeps that path, and the `F_SETNOSIGPIPE` guard with it, under test with a child that closes its input and stays running. `closeInput()` is not refused, so a test can still close the input of a child that has ended, which is how a background holder such as the test's own `cat` sees its input end.

### D416. A take pressed while the meeting panel holds the keys gives way before it reads the app in front, checked with a stand-in app in front

Where: `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aTakeWithThePanelOpenGivesWayBeforeReadingTheAppInFront, MeetingLive.withCall(_:opensWindow:unheard:readsFocus:_:), MeetingLive.focusedField(of:), MeetingLive.store(of:)), `Tests/AwaazE2ETests/Harness/FrontStandIn.swift` (FrontStandIn.inFront(field:_:), FrontStandIn.bundleID), `script/e2e-front-app.swift` (the `--field` argument), `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.readsFocusFlag, E2EMode.readsFocus), `Sources/Awaaz/E2E/TakeCoordinator+E2E.swift` (TakeCoordinator.Parts.e2e(root:heard:carries:readsFocus:)), `Tests/AwaazTests/E2ECarryTests.swift` (E2ECarryTests.aReadsFocusRunReadsTheAppInFrontThroughAccessibility), `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.pressReadLog(in:), E2EMode.notePressRead(_:in:)), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.notePressRead), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.FocusTimeline, MeetingLive.pressReads(of:), MeetingLive.pressReadLines(of:))

A take reads what the person is typing in when its key goes down: the app in front, its window, the focused field and its selection (ADR 0006 D42). The meeting panel is a nonactivating panel that holds the keys while it is open (ADR 0011 D382), and a press made then is read only once the panel has given way (ADR 0006 D46). An E2E run's takes read a pretend field (D42), so no test saw what the read does while the panel is open. This test follows its steps. It puts the stand-in app of D352 in front with one text field whose words are selected (`--field`), starts a call with no main window, which is how the panel is usually Awaaz's only window, opens the panel, waits until it holds the keys, and presses and releases the key. The app runs with `--e2e-reads-focus`, which keeps the E2E run's posted keys, tone, fixed words and landing log but gives the take the real focus reader and the real context reader, so the press reads the stand-in through Accessibility as it would read any app; nothing is typed into the stand-in, since pastes still go to the landing log. The E2E bundle has no Accessibility grant (D194; run 48484568821 had the app write that it was not trusted), and an untrusted process gets nothing from another app's elements, so on the runner Awaaz cannot read the stand-in's window title, selection or field, nor land text there, whatever the take does. The runner is not given the grant, which would mean writing the system's privacy database. So the test checks what an app without the grant can show, from the take in the store and the press notes below: the press gives way, and the panel is ordered out before the key is released; after giving way Awaaz names the stand-in as the app in front; the finished transcript waits for that read; and the take is stored with the stand-in's bundle ID. The code before ADR 0006 D46 read the press at once, while Awaaz was the active app and the panel held the keys, so it writes no give-way and names no stand-in. The read with the grant, a rewrite of the selected words with the stand-in's window title and a landing, is left to the unit tests of ADR 0006 D46 and a live check on the owner's Mac after install. The test opens the app's store beside it with the run's own key to read the take. On failure the message names the app Accessibility reported as focused while the panel held the keys and once the take was stored, and says whether the stand-in then had a focused field, so a failure tells a read made too early from keys that never came back. It also carries two timelines. The app, in a `--e2e-reads-focus` run only, writes each step of the press read to `press-reads.txt` in the run's folder: whether Awaaz was active, what its key window was (none, the meeting panel or another window), whether the press gave way, when an app other than Awaaz came to front and when its focus came back, and what was read. The test samples the focused app and the stand-in's field while it waits. A note of what Awaaz got asking the app in front by pid and whether it was trusted ran in run 48484568821 and was then removed, since its answer is D194's. Run 48477415052 settled the cause of D46's second failure from the press notes alone, and the test's checks now read them, so they stay; outside that flag the app writes nothing. Like D352's test it takes the focus, so it runs only once the person has been away 5 minutes (D342). The store is read only, opened with `sweepsAudio` off so it removes nothing of the app's.

### D419. A changed source scan runs in the flake gate's first round only

Where: `script/flake-gate.py` (SCAN_TYPES, UNSAFE, with_interpolations, source_scan, scan_suites, changed_suites, suites_asked, gate, scans_self_test)

A pull request that changes how the source-scan registries are read (ADR 0014 D125) touches every registry suite, and the flake gate (D393) then ran 14 suites ten times under load. Each round took 210 to 241 s, so the build (144 s) and seven rounds used the job's 30 minutes and it was cancelled in round 8, twice (runs 48469442071 and the one before it, 2026-12-10), with no round failed. Twelve of those suites only read the repo's files and match patterns in them, so every round answers the same question about the same files: ten rounds under load find nothing one round does not. The gate now runs such a suite in the first round only, with every other suite asked for, and runs the rest every round; when only scans are asked for, it stops after the first round. One round still runs them under load, so D95's rule that every suite asked for reports a result still holds for them. A suite counts as a scan only from its own code, never from a name or a marker it declares, and the check is an allow-list where it can be. Every file that declares or extends it imports nothing but Foundation and Testing, so it reaches neither the app nor the rigs in AwaazTestSupport; every type those files declare or extend is a `nonisolated` struct or enum, off the main actor the AwaazTests target defaults to, never a class or an actor; and every type their code names is one they declare, one of a short list (`SCAN_TYPES`: Swift's value types and Regex, FileManager and URL for reading files, Testing's own names, and the repo's scan helpers SourceScan, CommentLexer and CommentRule), or another suite that is a scan too. So a clock, queue, dispatch source or wall time, lock or condition, thread, task, process, URL session, Data, notification center or ProcessInfo fails the check by its type name, whatever new name it comes under. The calls are too many to list as allowed (207 names in the 18 scans, most of them the suites' own helpers), so those are a deny-list: no `async` or `await`, no stored `static var` or global `var` (a computed one is fine), no `nonisolated(unsafe)`, `@unchecked` or `lazy`, no time limit or confirmation, no C clock, sleep, lock, thread, dispatch, process, environment or random call (`clock_gettime`, `mach_absolute_time`, `time(`, `sleep`, `pthread_`, `os_unfair_lock`, `system`, `posix_spawn`, `getenv`, `random`), no file write or temporary directory, and no `URL(string:`, the way to the network through a type that is allowed. These checks read the code with its strings and comments blanked, but the code inside a string's interpolation `\( )` kept, so `"\(Date())"` is a clock read. One file that fails this makes the whole suite timed, so a scan extended elsewhere with an async test runs every round. A file may name another suite for its helpers only when that suite is a scan too: the set of scans shrinks until none names a suite outside it. The checks cover the suite's own files; what a scan calls in another file that declares no suite is not traced, as the gate traces nothing past one step (D393); a change to a shared helper such as SourceScan.swift, a file with no suite, still runs every target three times. On that pull request the rule left ModalLoopTests (the main actor, tasks and the clock, and the app) and a test that waited on a child process to run ten times. Across the repo 18 suites count as scans, each a check that reads source: the registry suites, CommentRuleTests, CommentLexerTests, SourceScanTests, AXTimeoutTests, AwaitInWriteTests and SleeperCountTests. Each suite's own time could not be read from the cancelled run, which uploads no logs, or from a whole run, whose suite times count the wait for a slot among 16.

### D415. A harness open returns what is already open, and a wait targets the test's own event, never a place in a fixture that counts across meetings

Where: `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.openPanel(_:), MeetingLive.windowID(of:in:), MeetingLive.panelClosed(_:window:), MeetingLive.lineTimeout, MeetingLive.openingThePanelWhileItIsOpenKeepsItOpen, MeetingLive.aCallAwaazCannotHearSaysSoInThePanelAndMenu, MeetingLive.aSecondClickAndEscapeCloseThePanel, MeetingLive.aClosingPanelLeavesAccessibilityAsItStartsToFade, MeetingLive.aMeetingStartedByHandFromTheMenuRecordsEverythingAndEnds, MeetingLive.aCallLivesInTheMenuBarFromStartToEnd, MeetingLive.aTakeMidCallLandsAndStaysOutOfTheMeeting, MeetingLive.theLinesScrollBackAndLatestFollowsAgain, MeetingLive.endWithAMark(_:), MeetingLive.lineFromThem(in:), MeetingLive.theSavedCardLeavesAfterEightSecondsButNotWhileThePointerIsOnIt), `Tests/AwaazE2ETests/Harness/SystemBits.swift` (Screenshot.onScreenWindows(pid:), Screenshot.matches(_:_:)), `Tests/AwaazE2ETests/MeetNamesLiveTests.swift` (MeetingLive.aMeetCallShowsWhoSaidEachLineLiveAndInTheSavedMeeting), `Tests/AwaazE2ETests/PanelMenuTests.swift` (PanelMenu.thePanelsMenuHeldOpenPastTheStallLimitLeavesTheAppAnswering), `Tests/AwaazE2ETests/CalendarNamesTests.swift` (CalendarNames.recordAndEnd(_:)), `Tests/AwaazTests/StaysInBackgroundTests.swift` (StaysInBackgroundTests.reviewed)

On #126's E2E run 48408151060 (2026-12-09), `aCallAwaazCannotHearSaysSoInThePanelAndMenu` timed out waiting for the panel's Awaaz Menu button, a failure in none of the 60 runs before it. A click on the item opens the meeting panel and a second click closes it (ADR 0011 D378), and `openPanel` clicked whatever the panel's state. The test presses the panel's line that opens System Settings. In the app, Settings takes the keys and the panel closes as it loses them, but in an E2E run the stand-in only writes down what it would open (D401), so the panel stayed open and the test's next `openPanel` closed it. A closing panel still holds `meeting.panel` for its fade, 0.11 s (`Brand.Meeting.fadeOutSeconds`, 0.15 s with reduced motion), so the wait found it at once, and the test passed only when its press on Awaaz Menu landed before the fade ended. `openPanel` now returns a panel that is already open and clicks the item only when none is. The app says which panels are open: a closing panel leaves Accessibility as its fade starts (ADR 0011 D377), so a panel the harness finds is an open one and the check needs no wait. Counting a panel as open only when it was still there 1 s later was tried first and dropped, since it waits for long enough instead of for an event (D318), and a runner that held the fade past 1 s would bring the flake back. `openingThePanelWhileItIsOpenKeepsItOpen` opens the panel twice and expects the same panel, still listed once it holds the keys; before the change the second open closed it. It then closes the panel and waits for the close, as below. Every other caller opens the panel while it is closed: at the start of a call, after Mark or Awaaz Menu closed it, or after the test closed it and waited for it to go, so none relied on the toggle. `aSecondClickAndEscapeCloseThePanel` still clicks the item itself to test the second click. `CalendarNames.openMenu` is left as it is: Accessibility lists the status menu's items whether or not the menu is open (`MenuBar.menuHasEveryItem` reads them without opening it), so a test cannot tell an open menu from a closed one, and no caller opens it while it is open.

On #128's E2E run 48408155493 (2026-12-09), `theSavedCardLeavesAfterEightSecondsButNotWhileThePointerIsOnIt` timed out after 20 s waiting for "Offline mode ships for every plan on Monday." in its second meeting, a failure in none of the 40 runs before it. The stand-in recognizer (D327) counts the lines it has said over the whole app run and starts again after the sixth, one line every 3 s, so in a second meeting their first line comes back only when the count reaches a multiple of six again. `endWithAMark` waited for that line, so the second meeting's wait depended on how many lines the first had used up. In 35 passing runs the test took 55.6 to 57.7 s, which leaves about 15 to 18 s of the 20 s for that wait, and that run's runner was slow (its tests took a median 8% longer than in earlier runs) and went past it. What the helper needs is a line to mark in this meeting, so it now waits for any of their lines in the panel, which shows only this meeting's lines; the first comes about 3 s after the start. `CalendarNames.recordAndEnd` made the same wait and now makes the same check. `endWithAMark` also waited for the mark tag to leave without first seeing it come, and the tag shows only once the panel has gone, so that wait passed at once; it now waits for a lasting sign that the mark landed, as the paragraph on the mark tag below says. The other waits for a named line (`aCallLivesInTheMenuBarFromStartToEnd`, `aTakeMidCallLandsAndStaysOutOfTheMeeting`, `aMeetingStartedByHandFromTheMenuRecordsEverythingAndEnds`, the Saved card tests' check of the meeting Open shows, `theLinesScrollBackAndLatestFollowsAgain` and `aMeetCallShowsWhoSaidEachLineLiveAndInTheSavedMeeting`) are in the first meeting of their app run, where the count starts at zero, so the line they name is that meeting's own and comes at a fixed time, about 3 s after the start. Each of those that waited with the default 5 s, as `CalendarNames.recordAndEnd` did, now waits `MeetingLive.lineTimeout`, the 20 s `endWithAMark` had, so a runner that stalls for 2 s no longer runs out of time.

On #132's E2E run 48423645569 (2026-12-09), three tests failed the harness's end check that the app stayed in the background (`AppSession.expectInBackground(_:sourceLocation:)`, D137): `openingThePanelWhileItIsOpenKeepsItOpen`, `aClosingPanelLeavesAccessibilityAsItStartsToFade` and `theLinesScrollBackAndLatestFollowsAgain`. A panel close ends at two events. The panel leaves Accessibility as its fade starts (ADR 0011 D377), but it holds the keys until the fade ends and it is ordered out. All three tests run with no main window (`opensWindow: false`), so the panel was Awaaz's only window, and there the focused application the check reads (`SystemFocus.frontPID`) stays Awaaz for those 0.11 s. In the same run `aSecondClickAndEscapeCloseThePanel`, which has the main window open, also ended as its panel left Accessibility, mid-fade, and passed the check, so with the main window open the app in front is reported as focused while the panel holds the keys (ADR 0011 D382). A wait for the panel to leave Accessibility now came true at the start of the fade, and a test that ended on it ended mid-fade. A test that closes the panel ends only once the close is over: each test waits on `panelClosed` after its last close and after a close by Mark, whether by a click on the item, Escape, End, Mark or the panel's Awaaz Menu, and `openingThePanelWhileItIsOpenKeepsItOpen` closes its panel before it ends. A take takes the panel away at once with no fade (ADR 0011 D382), so that close needs no wait of its own. Handing the keys back as the fade starts was not done: AppKit gives a panel no supported way to stop being key while it stays on screen, and the window is a tenth of a second.

So the focus alone may not say a close is over: in that run it seemed to have left Awaaz mid-fade with the main window open. `MeetingLive.panelClosed(_:window:)` is true only when three things hold, in every session: no window holds `meeting.panel` in Accessibility, the panel's own window is no longer in the window server's list of windows on screen for the app (`Screenshot.onScreenWindows(pid:)`; a window still fading out stays in that list until `orderOut` takes it away), and the focused application is no longer Awaaz. A test reads the panel's window server id with `MeetingLive.windowID(of:in:)` while the panel is open, matching its Accessibility frame against the windows on screen and taking the id only when one window matches, since a fading panel leaves Accessibility before it leaves the screen. No test proves the screen clause; it is a guard. A test that closed a panel with the main window open by a click on the item and expected the window off the screen once the wait on `panelClosed` returned was tried and dropped: on #132's E2E run 48467022911 (2026-12-09), on a branch whose `panelClosed` had no screen clause, it passed. The click starts the fade inside the press, and the wait checks at once and then every 50 ms, so it checked at least twice inside the 0.11 s fade and never found the focus off Awaaz there. So the panel, key through its fade, kept the focus on Awaaz until `orderOut` with the main window open too, and the reading of the earlier run above was likely wrong. The clause matters only when the focus leaves Awaaz before the panel leaves the screen: another app takes the keys, the panel closes as it resigns them (ADR 0011 D378) and fades for 0.11 s with the focus already gone. A test can make that happen only by launching the stand-in front app (D352), whose launch takes an unknown time against that 0.11 s, so it would catch the fade only some of the time, and no session on the runner shows it on demand. `aSecondClickAndEscapeCloseThePanel` now expects only the window gone inside the Escape it sends, whose 3 s budget skips the test when the keys have no effect (D147), and waits for the close on its own, so a slow close fails the test instead of skipping it.

A mark tag lives 1.5 s from the moment the mark is stored (`MeetingCoordinator.tagHold`), so a wait to see it misses it whenever the runner stalls for longer than that. `endWithAMark` and `aCallLivesInTheMenuBarFromStartToEnd` waited for the tag; they now wait for the panel Mark closes to be closed, open it again and wait for the line it flags, whose label ends in ", marked" and stays for the rest of the meeting. The E2E run no longer checks the tag's text or takes its screenshot; the tag's look stays in `MeetingLiveSnapshots` and its time in `MeetingCoordinatorTests`. The tests open the panel again while the tag may still show, as a person may.

`openPanelOnceTheTakeIsStored` clicked the item up to five times while a take held the panel back (ADR 0011 D382), giving each click 1 s. A click accepted late, or answered with an error `AXElement.press()` counts as done (D122), was followed by a second click that closed the panel the first had opened. It is gone. `aTakeMidCallLandsAndStaysOutOfTheMeeting` now waits for the count of stored takes (D36) to grow by one and then opens the panel once with `openPanel`. The app writes that count in the same main-actor turn in which it clears the take (`TakeCoordinator`, `end(take:cancelling:)` and then `stored`), so once the count has grown no take is in flight and the click opens the panel.

Two rules follow. A harness helper that opens something a click toggles returns what is already open and clicks only when it is closed, so no test closes what it meant to open. A wait names the event the test means, such as a line from them in this meeting, and names a fixture's line only where the fixture's state at that point belongs to the test, never a place in a fixture whose count runs across meetings or tests.

### D420. A failed E2E test keeps the app's own notes and log, and a test opens the app's store only once the app has quit

Where: `Tests/AwaazE2ETests/Harness/AppSession+Evidence.swift` (AppSession.keepEvidence, AppSession.logLimit, AppSession.logStart(_:)), `Tests/AwaazE2ETests/Harness/AppSession.swift` (withApp(_:appearance:opensWindow:root:arguments:_:)), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aTakeWithThePanelOpenGivesWayBeforeReadingTheAppInFront, MeetingLive.store(of:))

On E2E run 48632361264 attempt 1 (2026-12-10, branch feat/live-speaker-names, head 3aaa852), `aTakeWithThePanelOpenGivesWayBeforeReadingTheAppInFront` (D416) timed out after 10 s waiting for its take in the store, and the rerun passed in 6.3 s; no other run among the last 100 E2E runs failed on it after D416 landed. The press gave way, since the panel was gone and the keys released inside the 4.9 s before the wait, and at the failure the status menu showed the call recording and no new last take. Nothing else was left to read. The test printed its focus timeline and the app's press notes only in the checks after the take was stored, so the timeout carried neither, and `script/e2e.sh` deletes every app's run folder (`roots/`) at the end of a run, with its `press-reads.txt` and landing log, while the app's own log, which names each step of a take (`context read`, `capture stopped`, `audio complete`, `ready to insert`, `pasted`, a failure), was never collected. A reading of the take's path from the press to the store with the panel open found no step that can wait 10 s: the read after the panel gives way is bounded by two 2 s waits (ADR 0006 D46), took about 2.2 s in runs 48481898621 and 48484568821, and the transcript waits only for it; a take whose recognizer returns nothing ends without a row, but the E2E recognizer always returns its fixed words. The cause is not known.

So the evidence that would name it is now kept. When a test inside `withApp` throws, after the app is ended, the harness copies every `.txt` file the app wrote in its run folder (press notes, landings, stored takes, the opened log) into the test's artifact folder under `app/`, and writes `app/app.log`: `log show` from a second before the session's launch, for the E2E app's process name, with info and debug lines, stopped after 60 s, the time the system's log tool may need to search the runner's whole store. Every launch in the session, relaunches included, shares the process name, and an E2E run's data is the fixture's made-up data, so the uploaded log holds nothing of a person's; values the app marks private read as `<private>` there. A test that fails by an issue and not a thrown error keeps nothing more, since those print what they saw. The take wait of D416's test now throws its timeline and the app's press notes with the timeout. The next failure says which step the take stopped at. A test that skips by `Test.cancel` throws too, so it keeps the same folder; that costs a few seconds (a skipped test in E2E run 48731661349 ended 5.7 s after it started) and is left, since the app's log also says why the skip came.

The next failure named it. In E2E run 48731661349 (2026-12-11, #144's own run) the test failed the same way, and the kept `app/app.log` shows the take reach the store and fail there: `take ... store failed: ... SQLite error 5: database is locked - while executing COMMIT TRANSACTION`, then `storing to failed` and the take cancelled, and two `meeting ... lines not stored` with the same error. The press notes show the read had finished (`read: app com.razah.awaaz.e2e.front`), so every step before the store worked. The database was locked by the test itself: to find the take, D416's test opened the app's store in its own process (`MeetingLive.store(of:)`, a second `TakeStore` on the same file) and read it every 50 ms while the app ran. `TakeStore` opens one GRDB `DatabaseQueue` in SQLite's default rollback journal, where a commit needs every reader gone, and GRDB's default busy mode fails at once rather than wait; a test read that held its shared lock at the moment of the app's commit made the commit fail, and the take was dropped. While the app runs it holds one store, and its one queue runs one statement at a time, so the second reader was the wrong decision, not the app's busy handling. The test now waits for the take through the count the app writes after each take it stores (D37), as the test before it in the file does, and opens the store only after the app has quit, to check the stored take's app; `store(of:)` refuses while the app runs. No other E2E test opens the store.

### D421. Tests that read the whole source tree take turns, so one thread of the shared pool stays free

Where: `Tests/AwaazTests/ScanTurns.swift` (ScanTurns, ScanTurns.shared, ScanTurns.run(_:), ScanTurn, Trait.scan), `Tests/AwaazTests/ScanTurnsTests.swift` (ScanTurnsTests), the suites and tests marked `.scan`

On Sweep run 48500500277 (2026-12-10, 2 busy processes per core beside the tests), shards 4, 5 and 6 failed AwaazTests: in shard 6, `aChildPastItsDeadlineIsStoppedAndSaysSo` and `aChildThatIgnoresTheStopIsKilledAfterTheGrace` passed their 60 s time limits while waiting on deadlines of 100 ms, `aChildPastItsDeadlineIsStoppedAndCountsAsFailed` and `aFilterThatMatchesNoTestCountsAsFailed` did the same in shard 5, and `aProcessLeftRunningWhenTheCommandEndsIsStoppedAndNamed` in shard 4. On #140's flake gate run 48612523534 (2026-12-10) round 2, five ChildProcessTests tests passed their 60 s limits at the same moment. Each test's own work there is a shell child that exits at once or a wait of 100 ms. Swift Testing starts every test of a target together, so a test's time is counted from the start of the run, and AwaazTests' ~1,300 tests share the Swift concurrency pool, one thread per core (3 on the runner) for every nonisolated test and task. Shard 6's round 2 log shows the stall: tests finished steadily until 111 s, then no test finished at all until 188.2 s, when the deadline tests failed together with trivial ones such as `aFailedChildsStderrIsInItsReport` (no limit, 188.2 s) and with tests that read every source file and match patterns in them: `onlyChildProcessStartsAProcess` (188.18 s), `nothingButTheModelDownloadReachesTheNetwork` (188.18 s), and then the comment rules and the registry parity test at 198 s. Those scans are synchronous and CPU bound, 1 to 14 s each on an idle runner (run 48488775648) and about three times that beside the busy processes, and nothing in them yields, so while three of them ran every other test waited for a thread for 77 s, deadline tasks and time limits included. The registry parity test, since deleted (ADR 0014 D125), ran its 23 scans in a task group, so it alone could fill the pool; the stall of ADR 0013 D412 (#124's gate, every ChildProcessTests test finishing at about 138 s) came before it, from the scan suites alone.

The time limits are not the fault, and were not raised: the stall held every test, those with no limit too, and a test that waits on real time is right to fail when it cannot run for a minute. What was wrong is that the scans could take every thread. A test that reads the whole tree is now marked `.scan`, a Swift Testing trait whose scope waits for one of `ScanTurns.shared`'s turns before the test runs and hands it back when it ends, thrown errors included. There are as many turns as cores less one, at least one, so on the runner two scans run at once and one thread is always left for every other test. A test waiting for its turn is suspended, not blocking a thread. The 16 suites that read the tree and nothing else carry it on the suite, so on each test; the tests that read the tree in nonisolated suites that do other things carry it on the test (`ChildProcessTests.onlyChildProcessStartsAProcess`, `TestSettingsTests.onlyTestDefaultsOpensASettingsSuite`); and the four that sat in main-actor suites moved to nonisolated suites of their own (`MeetDoorScanTests`, `ModalLoopScanTests`), since a turn does nothing for a test that walks on the main thread: it would still hold every main-actor test while it walks. The suites of D419 stay source scans by its check, since `.scan` names no type.

`ScanTurnsTests.everyTestThatWalksTheTreeTakesATurnOffTheMainActor` checks each test in Tests/AwaazTests, not each file. A function walks the tree when its code (comments and strings left out) calls `SourceScan.files`, `SourceScan.testFiles`, `SourceScan.count` or `CommentRule.scan`, or lists `root`, `sources` or `tests` with an enumerator, `contentsOfDirectory` or `subpaths`, or when it calls a function that walks, in any file, followed through `Self.`, bare calls in the same type and `Type.name` calls. A test that walks fails unless its own `@Test` or an enclosing `@Suite` carries `.scan`, or it takes turns itself with `ScanTurns.shared.run`; a `.scan` test fails when it runs on the main actor. A helper with no test is not judged, and an enumerator over a test's own folder, as `MeetingCoordinatorTests.files(in:)` walks a store folder, is not a walk of the tree. It cannot see: a walk through a closure kept in a variable or passed in, a call through a protocol, an instance of another type (`x.found()` is read as the caller's own type) or a type alias, an attribute whose arguments span lines before the `.scan`, and a path to the tree built some other way than from `SourceScan`'s roots.

Swift Testing applies a suite's recursive traits to each test inside it without removing repeats, so a `.scan` test in a `.scan` suite, or nested `.scan` suites, would take two turns, one inside the other: with one turn that waits on itself forever, and with two, two such tests can each hold one and wait on the other. `ScanTurns` keeps the turns a task holds in a task local, and a turn asked for inside a turn of the same `ScanTurns` goes straight through; tasks started inside a turn inherit it and run in it. The other tests check that no more than the width run at once, that a throw hands the turn back, that a turn inside a turn finishes at width 1, that four times as many waiters as cores all wait at once at width 1 while the pool still runs other work, which is the claim that a waiter holds no thread, and that the shared width leaves a core free. A test cancelled while it waits keeps waiting for its turn and then runs; a cancelled run ends the process anyway, so the wait is not made cancellable.

### D422. A test that checks a call's spoken length freezes the app clock, so a slow runner cannot lengthen the call

Where: `Tests/AwaazTests/SavedCardTests.swift` (SavedCardsTests.theEndOfACallSettlesTheItemThenHangsTheCardAndAnnouncesIt), `Sources/Awaaz/App/AppClock.swift` (AppClock.freeze(at:calendar:_:))

On #140's flake gate (run 48612523534, 2026-12-10), in round 2 of 3, `theEndOfACallSettlesTheItemThenHangsTheCardAndAnnouncesIt` heard "Meeting saved, 1 minute." where it expected "under a minute". A saved meeting's length is its stored end less its start, and `MeetingCoordinator` takes both from `AppClock.now`, the wall clock unless a test freezes it (D11). The test starts a fake call, plays 4 seconds of it and stops it, so the length it heard was the real time between `start()` and `stop()`, which is short only when the runner is. That round was one of the stalls D421 describes, in which source scans held every thread of the shared pool: five ChildProcessTests tests in it ran past their 60 s limits at the same moment, and this test's call outlasted a minute. The app is right to time a meeting by the wall clock; the test was wrong to check a length it did not set. It now runs under `AppClock.freeze`, so the start and the end are the same instant whatever the runner does, and it checks that the stored start and end are equal, which fails if either read ever leaves the frozen clock. A red run (CI run 48763249503, 2026-12-11) stopped the unfrozen test's call under an app clock 61 s later and failed it, and only it, with the same "Meeting saved, 1 minute." The other tests that check a length after a real call are end-to-end tests of the running app (`MeetingLive.theSavedCardOpensTheMeetingAndNeverTakesTheKeys` with "Under a minute, 1 marked", and the "recording a call, 0 minutes" waits), whose clock a test cannot freeze; they are left as they are, and fail the same way only if a call there lasts a minute.

### D423. A child is started only under a lock, and every file opened for it is closed at launch to the others, so no child holds another's input

Where: `Tests/AwaazTestSupport/ChildProcess.swift` (ChildProcess.init, ChildProcess.launching, ChildProcess.keptFromChildren(_:)), `Tests/AwaazTests/ChildProcessTests.swift` (ChildProcessTests.noChildStartedBesideAnotherHoldsItsInputOpen, ChildProcessTests.holders(of:), ChildProcessTests.aWriteToARunningChildThatClosedItsInputFailsOnTheBrokenPipe)

D412 left open what kept a write to a closed input from failing, and ruled out a sibling child that inherited the pipe's read end. A throwaway stress measured it (Sweep run 48762946628, 2026-12-11, 4 runners with two busy processes per core, AwaazTests run twice on each). Beside the whole suite, three loops started a shell child that closes its input, waited for it to say so, and wrote to it, while two more tasks started `/usr/bin/true` children as fast as they could. Each time a write went through, the stress listed at once, through libproc and not a child process, every process that held the pipe's read end. Of 82,088 writes, 3,974 went through. The test process never held the read end itself, not right after `run()` nor at the write (0 of 82,088 each). Most holders were gone before the listing (3,817), the others were children of the test process: 130 not yet past their launch (still named after the test binary), and 14 shells and 9 `true` processes, all started through `ChildProcess`, that held the read end as a file of their own past launch. So Foundation's `Process` does hand a child some files of the test process: a stable file stays out (D412's test shows that), but a pipe made while a sibling is being started can reach that sibling, which keeps it until it exits. D412's broken-pipe failures were this.

`ChildProcess` now makes its pipe and opens its output files under one lock, marks each of them close-on-exec before the lock is let go, and starts the child under the same lock. Every child in the tests is started through it (D405), so no child is ever started while a file made for another is still open to children, and a child started later loses those files at launch. The child's own input, output and errors are mapped onto 0, 1 and 2 at launch, which close-on-exec does not touch. The lock is held only for the launch itself, so children start one at a time, each a few milliseconds. The same stress on this code (Sweep run 48768776686, the same 4 loaded runners, AwaazTests twice on each) made 73,480 writes to a closed input beside 102,408 `true` children, and none went through. `noChildStartedBesideAnotherHoldsItsInputOpen` runs the stress in small, 120 writes beside three tasks starting `true`, and fails naming the holders if any write goes through. It fails only under load: on main's `ChildProcess` it passed on CI's idle test job (run 48768632831), and failed in 2 of 8 rounds of a loaded Sweep (run 48769633593, 2 of 120 writes each, one holder a child of the test process not yet past its launch), the only test that failed there; the flake gate runs a changed suite under load. The broken-pipe test names the holders the same way, at the moment of the write, instead of through lsof, which ran too late to see one.

### D424. A test waits for the speaker worker to end, since it ends on a utility thread the test does not wait on

Where: `Tests/AwaazTests/MeetingLiveNamesTests.swift` (MeetingLiveNamesTests.anInviteeAloneNamesTheSavedLinesWithNoSortAndNoMarks), `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker.init, SpeakerWorker.isRunning)

`anInviteeAloneNamesTheSavedLinesWithNoSortAndNoMarks` failed three times under load (Sweep runs 48762946628 twice, on main, and 48768776686 once, on #153's change) at `#expect(!call.meetings.hasRunningSpeakerWorker)`, with the flag already false when the failure was printed. A meeting always starts a `SpeakerWorker`. Its task loads the voice sorter through `Blocking.run` at utility QoS, and when there is none, as in this test, it returns at once and clears `isRunning` back on the main actor. Nothing the test waits on (the event read, three lines shown) waits for that, so the test read the flag at an instant the worker had not yet reached: on a runner whose cores are busy, utility work comes last. The worker is right to end on its own; the test was wrong to read once what is true only later. The test now holds the worker's voice load on a gate until its lines are shown, which is what a starved utility thread does, then lets it go and waits for the worker to end (`eventually`, D239), so the late end is what every run sees. Its red run (CI run 48777777558, 2026-12-11, an idle runner) held the load the same way and kept the old single read, and failed at that read, the same line and the only failure. No other test reads the worker's running flag outside `eventually`, and the other running flags the tests read (the fake call and microphone tracks) are set by the coordinator's own awaited start and stop. Since D431 the tests run the worker at user-initiated QoS, and the gate still stands in for a late worker.

### D425. UI snapshot references are recorded on GitHub's runner, by a CI job an agent starts

Where: `.github/workflows/ci.yml` (record-snapshots), `script/snapshot-record.sh`, `script/snapshot-pull.sh`, `Tests/AwaazUITests/Harness/Snapshots.swift` (Snapshots.recordAgain), `Tests/AwaazUITests/Harness/Runner.swift` (Runner), `.github/workflows/ci.yml` (Snapshot failures step), `script/verify.py` (test_issues), `AGENTS.md`

The references came from the maintainer's Mac, which only that Mac could match (D8), so a pull request that changed a view left its references stale, and the next `script/release.sh` failed until he re-recorded them by hand (#156 hid four Apps settings and left `appsDefault`, `appsAddedProfile` and two sheets stale or missing). GitHub's `xcode-27` runner draws them the same on every run: on 2026-12-11, 12 jobs on Apple M1 (Virtual), VirtualMac2,1, macOS 27.0.1 26A434, each recorded all 272 references, and every one came out byte for byte the same in all 12 jobs (runs 48885574480 and 48885578588), none the same as the Mac's. So the runner records the references and compares them.

`gh workflow run CI --ref <branch> -f record_snapshots=true` skips CI's test job and runs its record-snapshots job instead, which builds the branch on the runner, runs AwaazUITests with `SNAPSHOT_TESTING_RECORD=all` through `script/snapshot-record.sh`, which fails only when the run did not finish and lists any test that failed for a reason other than recording, runs `script/snapshot-review.sh` against `origin/main` (or the `snapshot_base` input) for the review sheets (D311), and uploads the references (`snapshots`), the sheets (`snapshot-review`) and the log. `script/snapshot-pull.sh <run-id>` checks that the run succeeded on the checkout's HEAD, copies the references into `__Snapshots__` and the sheets into `.build/snapshot-review`, and prints each sheet; the agent looks at every sheet and commits the PNGs. It is a job of CI rather than a workflow of its own because GitHub dispatches only a workflow whose file is on the default branch (a new one answered `HTTP 404: workflow snapshots.yml not found on the default branch`, 2026-12-11), and CI's dispatch already exists, so a branch can change the job and run it before it lands. The job does not push them itself: a push made with the workflow's `GITHUB_TOKEN` starts no other workflow, so CI would never compare that commit, and it would put a commit nobody looked at on the branch. Recording every reference rather than only the failed ones rewrites an unchanged screen byte for byte, so git shows only what changed. A reference no test writes any more stays until it is deleted by hand, as before.

A failed comparison on CI ends with how to record again, with the branch filled in from `GITHUB_HEAD_REF` or `GITHUB_REF_NAME`, and CI uploads what the runner drew as `snapshot-failures` (`SNAPSHOT_ARTIFACTS`). Swift Testing prints a message of many paragraphs with a line of two spaces between them, and verify.py's report of a failed test used to end each issue at the first such line, so the job's log showed only `Snapshot "renamePopover-light" does not match reference.` and the hint stayed in the uploaded log (red proof run 48900127469); the report now goes on past a blank indented line and leaves it out. When GitHub updates the runner's image and it draws differently, every pull request that runs the UI suite fails that way, and one record run on one branch fixes it for all; verify.py's key holds the macOS build (ADR 0014 D131), so the first run on a new image compares again rather than reusing an old pass.

### D426. Snapshots are compared only on GitHub's runner; the Mac draws them without comparing

Where: `Tests/AwaazUITests/Harness/Snapshots.swift` (Snapshots.compared, Snapshots.assertImage), `script/release.sh` (snapshot note)

The Mac draws a pixel apart from the runner, so comparing its drawing with the runner's references would fail every `script/release.sh` (D8). Where `GITHUB_ACTIONS` is not `true`, `Snapshots.assertImage` draws the screen and returns without comparing or writing, so release.sh still runs every UI test, with its layout, keyboard and text checks and the drawing itself, and never fails on a pixel or waits for a re-record. A looser tolerance on the Mac was not taken: the comparison already forgives 0.5% of pixels (D311), and a tolerance loose enough to pass the Mac's drawing would also pass a moved element. Recording on the Mac cannot happen either: `SNAPSHOT_TESTING_RECORD` there writes nothing.

### D427. The text checks are skipped on GitHub's runner, which cannot compile Vision's accurate reader

Where: `Tests/AwaazUITests/Harness/TextCheck.swift` (Trait.readsText), `Tests/AwaazUITests/LayoutTests.swift` (Layout), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (aLongLineShowsInFull), `script/verify.py` (READS_TEXT, verify), `Tests/AwaazTests/VerifyScriptTests.swift` (VerifyScriptTests.onTheRunnerTheUIShardsStartWithNoWarmUp)

On the runner the text reader's warm-up (D399) failed in 0.24 s with `.nilError` (run 48884205794). A probe on two runner jobs (run 48894370956, Apple M1 (Virtual), macOS 27.0.1 26A434, 2026-12-11) found why. `supportedComputeStageDevices` lists the paravirtual GPU and the CPU without an error, but every `.accurate` read fails: pinned to the CPU (D316), left to choose, with `usesCPUOnly`, and at revisions 1, 2 and 3, three times each. The older request returns failure with no error, which Swift reports as `_GenericObjCError.nilError`; the same read through the newer `RecognizeTextRequest` names the cause, `e5rtError("e5rt_e5_compiler_compile call failed", 11)`: Core ML cannot compile the accurate reader's model on the virtual Mac. `.fast` reads with every setting, in 0.03 to 0.6 s, but it read the Apps page's cut title, whose ellipsis is what the checks look for, as "aFV", and on the Mac it missed one cut line in the 276 references (D399). So no setting makes the checks hold on the runner. The checks that read text (`aCutLabelIsSeen`, the four `noLabelIsCutShort` tests and `aLongLineShowsInFull`) carry `.readsText`, which skips them where `GITHUB_ACTIONS` is `true` and says why, and verify.py starts the UI shards there without the warm-up. `script/release.sh` still runs them on the Mac, warm-up first. `textIsReadOnTheCPU` reads no image and runs everywhere.

### D428. A test that samples live motion by the clock does not count on how fast the machine draws

Where: `Tests/AwaazUITests/Harness/Runner.swift` (Trait.drawsInTime), `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.frames), `Tests/AwaazUITests/MotionStripTests.swift` (thePillWidensBeforeItGrowsTaller, writingToCopied), `Tests/AwaazUITests/PlaybackMotionTests.swift` (aCutOffTakeStopsTheTimeline, aPausedTakeReadsAndDrawsNothingNew), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (PanelMotion frames)

`Offscreen.frames` draws a frame, waits the interval, and draws again until the span is over, so how many frames land depends on how long each draw takes. GitHub's runner draws slowly. When CI first ran the UI suite (D8), `thePillWidensBeforeItGrowsTaller` landed 2 frames inside the pill's growth into the card, which takes about 280 ms (ADR 0011 D390), where it needs 3 to see the width run ahead of the height. It did the same in the record run, so it fails every time there (runs 48895349874 and 48896924109). Nothing in the harness makes a draw faster or a live SwiftUI animation slower, so that test carries `.drawsInTime`, which skips it where `GITHUB_ACTIONS` is `true` and says why. `script/release.sh` still runs it on the Mac. `aCutOffTakeStopsTheTimeline` asked for at least 5 frames in 400 ms only to show that the strip ran, and under the record run's unthrottled load it got fewer. Its point is that playback stops and the timeline's ticks stay at zero, which no frame count shows. It now checks that the strip spans the full 400 ms after the cut-off instead, which holds at any drawing speed. `writingToCopied` asked for 10 frames in 600 ms for the same reason, and got fewer in 1 of 10 loaded sweep jobs (run 48899211071). Its point is that the last frame matches the settled render, so it now checks that the strip spans the full 600 ms. `aPausedTakeReadsAndDrawsNothingNew` (5 frames in 600 ms) and `latestAppearsAsThePersonScrollsUp` (3 frames in 400 ms) counted frames the same way, so they check the span too. Checks that compare a share of the frames, such as how many moved, stay as they are, since they do not depend on how many frames land. A span check holds only if the sampler's last frame lands past the span, and it did not: `Offscreen.frames` stamped each frame with the time before drawing it, then stopped on the clock read after the draw, so under load the last frame was stamped up to one draw short (585 ms of 600 and 386 ms of 400 in 3 of 10 loaded sweep jobs, run 48901937301). It now stops on the last frame's own stamp, so the strip always ends with a frame taken at or past the span, whatever a draw costs. The meeting panel's own sampler stops the same way. D443 later drew the pill's growth at pinned moments instead, so that test runs on the runner and `.drawsInTime` is gone.

### D429. The scroller test forgives the scroller's own strip, never the lines

Where: `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (theLinesKeepTheirWrapWhateverScrollerTheMacShows)

The test switches the meeting panel's scroll view to a legacy scroller, waits for a still frame, and compared every pixel with the frame before. On GitHub's runner it failed once with 586 changed pixels (run 48898186040) and passed on the run before (run 48896924109). The likely cause is the overlay knob that AppKit shows when the scroller style changes: `still` returns when two draws 0.5 s apart match, which can happen while the knob is steadily shown, before it fades, depending on how fast the machine draws. The test's claim is that no line rewraps or moves, so it now fails when any pixel left of the scroller's strip (the scroll view's right edge minus a legacy scroller's width) changes, and it names the changed pixels and their box. The knob explanation is inferred from the size and the timing, not seen: the sheet the test writes stays in the runner's `.build`.

### D430. A take test ends only when its coordinator and its store are gone

Where: `Tests/AwaazTestSupport/Leftovers.swift` (Leftovers), `Tests/AwaazTests/RigLifetimeTests.swift` (RigLifetimeTests), `Tests/AwaazTests/MeetingsModelTests.swift` (MeetingsModelTests.withMeetings), the rigs of `LandingTakeTests`, `MissedTakeTests`, `OtherAudioTakeTests`, `TakeDeadlineTests`, `HotkeyTakeTests`, `TakeCoordinatorLearningTests`, `ScreenWordsTakeTests` and `E2ETakeTests`, `Tests/AwaazTests/SavedCardTests.swift` (SavedCardTests.aCallReportsItsSavedMeetingOnceItIsReady)

On #161's flake gate (run 48918101344, 2026-12-12) round 1 of 10 ran LandingTakeTests, every test passed, and the test process then died of SIGSEGV. Its crash report shows two threads at once. One was in `exit`, running the process's exit handlers (`__cxa_finalize_ranges`, with `TestDefaults.sweep` on top). The other, the main thread, was finishing an unstructured main actor task (`completeTaskWithClosure`) whose closure held the last reference to a `TakeCoordinator`; its release freed `FixLearning`, which freed the `TakeStore`, whose `DatabaseQueue` closed the database and crashed inside SQLCipher (`sqlite3Close`, `sqlite3FreeCodecArg`, `sqlcipher_internal_free`). The GRDB build the app uses (DuckDuckGo GRDB.swift 3.0.0, SQLCipher 4.7.0) registers `sqlcipher_atexit` with `atexit` and `sqlcipher_fini` as a `__mod_term_func` (read from the binary's symbols and load commands), and both tear SQLCipher's own state down as the process exits, so a database that closes or is used while `exit` runs touches freed memory.

`TakeCoordinator` starts many unstructured tasks that hold it strongly until the work they wait on ends: putting a take away (D234 waited only for the take in flight), clearing an error after `Brand.Timing.errorHold`, performing a take's next effects. In the app it lives as long as the process, so those tasks never free it. A test drops it as its rig returns, and the coordinator, with the store it was given, lives on until its last task ends, which under load can be after the last test, while the process exits. Which task it was in that round the report cannot say: the closure is compiler generated.

So each rig that makes a `TakeCoordinator` builds it, the store and everything else inside a `do` block, makes `Leftovers(coordinator, store)` there, and after the block waits with `eventually` until both are released, naming the ones still alive when it gives up. The block's defers stop the test clock and release the fakes' held calls first, so the work they hold can end. The wait is what the rig owes for the work it started: the coordinator offers no handle on its tasks, and its release is the one sign that every one has ended. Closing the store at the end of the rig instead was not done: it would leave the coordinator's tasks running into the next test and the exit, and a later write would fail on a closed store rather than show the leak. Two tests made a cycle that kept their coordinator from ever being freed, and now hold the other side weakly: `MissedTakeTests.aTakeStartedWhileTheFocusReturnedKeepsThePill` set a fake's closure that held its own rig's coordinator, and `SavedCardTests.aCallReportsItsSavedMeetingOnceItIsReady` set the meeting coordinator's `saved` closure holding that meeting coordinator, which holds the take coordinator (both arguments failed the wait on #163's first run, 48922269401, naming TakeCoordinator and TakeStore; every other take test passed it).

`RigLifetimeTests` reads every test file and fails when a file makes more `TakeCoordinator`s than it makes `Leftovers`, so a new rig cannot skip the wait. `MeetingCoordinator`, which also holds a store and starts unstructured tasks, is not covered yet.

The Meetings page's tests wait the same way for their model and store (`MeetingsModelTests.withMeetings`): on #45's flake gate (run 51891341957, 2026-12-26) one round of ten died the same death, from a test that cancelled the task following the call and did not wait for its end.

### D431. Tests run the speaker worker at user-initiated QoS, since a test bundle serves its own utility work last

Where: `Sources/Awaaz/Meetings/SpeakerWorker.swift` (SpeakerWorker.qos), `Tests/AwaazTests/SpeakerWorkerTests.swift` (SpeakerWorkerTests)

In Sweep run 48804051714 (2026-12-11, a branch that added a test keeping three tasks busy on the Swift pool for 180 s), 5 of its 8 rounds failed a speaker test when `eventually` gave up after 2 minutes (D319): `twoMinutesOfCallArrivingWhileTheModelsLoadAreAllSorted` waited for the fake voice load to start, the four `MeetingLiveNamesTests` waited for live labels or for the worker to end, and `stuckWorkerTimesOutWithoutHoldingTheMeeting` waited for the worker's cancel. Each waits on work the worker does at utility QoS: its task, the voice load through `Blocking.run`, and the cancel it sends to a global queue. The work was late, not stuck: the load the first test held started only after the test had given up, and reported 2 minutes later that nobody released it (`FakeVoices.startUp`). The kernel starts a thread for a global queue's work only while fewer of the process's threads at that QoS or above are running than it has cores (XNU's `workq_constrained_allowance`). A probe on the runner measured it (Sweep run 48922169723, its probe job, 2026-12-11, 3 cores, 6 `yes` processes beside it, 10 tries per lane): with only the other processes busy, work sent to the utility global queue started in at most 5 ms and a utility task in at most 15 ms; with the probe also keeping one thread busy at user-initiated, as a busy recognizer would, both still started within 15 ms; with the probe keeping a Swift pool thread busy at default QoS on every core, as a test bundle that runs every test at once does, the utility global queue started nothing within 20 s, twice, while a utility task and user-initiated queue work still started within 3 ms. So the worker's task runs, but its voice load and its cancel wait for as long as the bundle's own tests keep every core busy, which has no bound, and a longer give-up would only move the failure.

The app keeps the worker at utility (ADR 0016 D14): speaker work must not delay the transcript (ADR 0016 D17), and a person's busy Mac is busy with other apps, which the kernel does not count against Awaaz's own threads, as the probe's first two cases show. That is measured on the runner, not in the app on a Mac. Tests now run it at user-initiated, the QoS `Blocking.run` gives every other fake, through `MeetingCoordinator.Parts.speakerQoS` and `SpeakerWorker.init(qos:)`; nothing else in the worker changes. Every test that starts a meeting starts a worker through `withCall` or `withSoak`, and both set it. `SpeakerWorkerTests` passes it to each worker, and its sort no longer waits for the held load to start: it offers every piece while the load is held, started or not, so the voices still meet the pieces only after the whole burst is in, and then awaits the worker's own result on a `TestClock` that never reaches the deadline, with no wall-clock wait. The other utility work in Sources is not this pattern: `FieldWatcher` runs on a thread of its own, which no queue admits, and no test waits on `UnifiedRecognizer`'s cleanup task.

Under the load that found it (the 180 s stress test of run 48804051714 added to AwaazTests, 6 jobs of 2 rounds, 6 `yes` processes beside each), main failed a speaker test in 4 of 12 rounds (Sweep run 48922169723): 15 test failures in `SpeakerWorkerTests` and `MeetingSpeakersTests`, each waiting on the worker's load, adds or cancel, and 10 held fake loads that started only after their tests had given up. With this change, 0 of 12 rounds failed one (Sweep run 48926091551), and every round ran all 1329 tests, the only failure being the stress test's own report.

Since ADR 0016 D30 the app runs the worker at user-initiated too, from the one constant `SpeakerWorker.qos`, so `MeetingCoordinator.Parts.speakerQoS` and `SpeakerWorker.init(qos:)` are gone and the tests run the app's own QoS.

### D432. A meeting test ends only when its meeting coordinator is gone

Where: `Tests/AwaazTestSupport/Leftovers.swift` (Waits), `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.Rig.wait(for:), HotkeyTakeTests.withRig), `Tests/AwaazTests/MeetingCoordinatorTests.swift` (MeetingCoordinatorTests.withCall, MeetingCoordinatorTests.aMeetingTheAppStoppedInIsInterruptedAtTheNextLaunch), `Tests/AwaazTests/MeetingSoakTests.swift` (MeetingSoakTests.withSoak), `Tests/AwaazTests/MeetingSpeakersTests.swift` (MeetingSpeakersTests.aNameGivenOnceSortedStays), `Tests/AwaazTests/RigLifetimeTests.swift` (RigLifetimeTests)

`MeetingCoordinator` holds a store and starts unstructured tasks, as `TakeCoordinator` does (D430), and D430 left it out. Every test that makes one does so inside a take rig (`HotkeyTakeTests.withRig`), which already waited for its take coordinator and store; a meeting coordinator holds both strongly, so that wait covered it only as long as it kept them, never by name, and not at all for a second store a test opens beside the rig's.

The take rig now keeps a list of further `Leftovers` (`Waits`), and `Rig.wait(for:)` adds to it. Each rig or test that makes a `MeetingCoordinator`, the rigs of `MeetingCoordinatorTests` and `MeetingSoakTests` and the coordinators the relaunch tests make, passes it there, with any store it opened. The rig waits for all of them in its one wait after its block, so the order D430 set holds: its defers stop the test clock and the hotkey first, and the meeting tasks sleeping on that clock end. A failure names each object still alive. Waiting inside the meeting rig instead was not done: it would wait while the clock still ran, and a task asleep on it would never end.

`RigLifetimeTests` now checks each `TakeCoordinator` and `MeetingCoordinator` a test file makes, not a count per file: the coordinator must be bound with `let` or `var`, and the rest of the block it is made in must call `Leftovers` with that name as an argument (`Leftovers(meetings)`, not `Leftovers(call.meetings)`). D430's count of constructions against `Leftovers` calls let one `Leftovers` stand in for another: on #167's red run (48934514622, 2026-12-12), with `withCall`'s registration dropped, MeetingCoordinatorTests still made two coordinators and called `Leftovers` twice, one of them the lifetime test's `Leftovers(call.meetings)`, and the scan passed. Dropping any one of the 14 registrations in the test tree now fails it, checked by removing each in turn with a port of the scan. `AppState(offscreen:)`, which builds both coordinators, is not covered: eight tests and the UI harness make one, and the scan does not count them.

### D433. The flake gate shares the test job, which has 75 minutes

Where: `.github/workflows/ci.yml` (test job)

The gate (D393) had a job of its own, so each pull request asked GitHub for two hosted Macs for CI, built the same code twice (the gate's own build took 88 to 349 s in 12 runs, 2026-12-22 to 24) and was held up when either Mac never came. In those days 101 of 246 settled `xcode-27` jobs were never taken (ADR 0014 D133). CI took 11 minutes at the median when every job got a Mac and 44 when one did not. The gate is now the last step of the test job: one Mac, one build. A pull request whose tests fail hears so without waiting for the gate, which runs once they pass.

The price is that the two no longer run side by side. A pull request that changes a shared file waits for the tests and then the rounds, which is why this came after D456 cut those rounds down.

The job has 75 minutes, for the tests and the largest gate. The gate's own job first had 30, and was cancelled with no round failed on 2026-12-10, twice, for the registry scans (D419), and on 2026-12-14 for a change that asked for 25 suites, in round 10 (run 49379450902). A cancelled gate tells nothing about flakiness and still blocks the pull request, and cutting rounds or suites to fit the clock would weaken the check. A round that hangs is still stopped at 15 minutes (`ROUND_LIMIT`) with the stacks of its process, so the longer job does not hide a hang.

### D434. An app's coordinators, pruner and store are gone once the app is

Where: `Sources/Awaaz/App/AppState.swift` (AppState.wirePruner), `Tests/AwaazTests/AppStateLifetimeTests.swift` (AppStateLifetimeTests), `Tests/AwaazTests/RigLifetimeTests.swift` (RigLifetimeTests.isWaited), `Tests/AwaazTests/RemoteDoorTests.swift`, `Tests/AwaazTests/OtherAppsTests.swift` (OtherAppsTests.World.run), `Tests/AwaazTests/CallWatcherTests.swift` (CallWatcherTests.App.run, CallWatcherTests.droppingTheAppRemovesItsMicrophoneListener), `Tests/AwaazTests/MeetDoorTests.swift` (MeetDoorTests.withApp), `Tests/AwaazTests/QuitTests.swift` (QuitTests.World.run), `Tests/AwaazTests/MeetingReadTests.swift` (MeetingReadTests.World.run), `Tests/AwaazUITests/Harness/UIWorld.swift` (UIWorld.run, UIWorld.wait(for:)), `Tests/AwaazUITests/FeatureTests.swift`

`AppState.wirePruner` gave the take coordinator a `stored` closure that held the pruner, and gave the pruner an `isTakeInFlight` closure that held the take coordinator, so each kept the other alive. The app drops neither, so nothing showed in it, but a test that let its `AppState(offscreen:)` go freed the app and its meeting coordinator and left the take coordinator, the pruner, the history and the store alive until the process exited, the state D430 guards against. D432 left `AppState` out of the lifetime check for that reason.

The pruner is the side that depends on the other: it must not prune while a take is in flight (ADR 0007 D30), so it asks the coordinator, and it holds the coordinator strongly. `stored` is the coordinator's notice to whoever listens, and a source does not keep its listener alive, so it now holds the pruner weakly, as it already held the coordinator itself. While the app lives the app holds the pruner, so a stored take reaches it as before; once the app is gone a take that a coordinator task still stores prunes nothing, and so starts no new work on the store as the process exits. Clearing either closure when the app goes was not done: the app never goes in use, and a teardown step is one more thing each owner must remember.

`anAppsCoordinatorsPrunerAndStoreAreGoneOnceItIs` makes an app with a store, lets it go, and waits until the app, both coordinators, the pruner and the store are released; it failed on main naming the take coordinator, the pruner and the store. `aStoredTakeStillReachesThePruner` checks that the weak hold still hands a stored take to the pruner.

`RigLifetimeTests` now counts each `AppState(...)` a test file makes along with the coordinators, and requires the `Leftovers` in its block to name the app's `.coordinator`: the app being gone says nothing about its take coordinator, which is the one main left behind, while the coordinator being gone means the app, the meeting coordinator and the pruner, which each hold it, are gone too. Each rig that makes an app now waits for it after its block, as D430's rigs do: `MeetDoorTests.withApp`, `QuitTests.World.run`, `MeetingReadTests.World.run`, `CallWatcherTests.App.run`, the two tests of `RemoteDoorTests` and `CallWatcherTests` that make one inline, this record's own tests, and `UIWorld.run`, which every screenshot and view test goes through, with `UIWorld.wait(for:)` for the two apps `FeatureTests` relaunches.

An app made with a `remoteFolder` was at first let off, which left out the four tests of `OtherAppsTests`: such an app kept a `RemoteDoor` (`AppState.remoteDoor`), whose `RemoteServer` kept its `AppHearing` (`RemoteServer.hearing`), which kept the app (`AppHearing.app`), so that app was never freed. Since the hearing holds the app weakly (ADR 0010 D107), there is no let-off: such an app is counted like any other, and `OtherAppsTests.World.run` closes the door before it waits, so its socket is stopped before the app goes.

### D435. A calendar bound test waits on the code's own signals, not on a real-time poll

Where: `Tests/AwaazTests/MeetingCalendarTests.swift` (endWaitsAtMostThreeSecondsForTheCalendar, cancellingEndStopsItsWaitForTheCalendar), `Tests/AwaazTests/FakeCalendar.swift` (untilWaiting, untilAnswered), `Tests/AwaazTestSupport/TestClock.swift` (untilSleeping)

`endWaitsAtMostThreeSecondsForTheCalendar` failed once, at `#expect(ended)` after 376 s, on the loaded sweep (Sweep run 48922169723, job tests (2), 2026-12-12). The 3 s bound never counted real time: `MeetingCoordinator.stop` takes it from the injected clock (ADR 0017 D26), and the test moves a `TestClock`. What counted real time was every step around it: the test polled the calendar's hold, the stopping phase, the tracks, the timeout's sleep, the end and the late answer with `eventually`, each given up after 120 s (D319), and after the bound the end writes to the store and comes back to the main actor. That sweep branch added a stress test that kept the main actor and three cooperative threads busy for 180 s (374 s measured in the same job) on top of two busy processes per core, so the end took longer than the poll's 120 s and finished after it gave up; other jobs of the run failed `eventually` waits in the speaker and window suites the same way. On sweeps without that stress test the test still took 130 to 344 s (runs 48738583560 and 48768776686), so one slow step was near the limit: the sweep's mechanism A (D393) again. Both tests now wait on signals the code gives. `FakeCalendar.untilWaiting` resumes from inside `events` once the read is held. `TestClock.untilSleeping(until:)` resumes from the sleep's registration once a sleep with that deadline starts, which in `stop` comes after the tracks are stopped and right before the calendar wait. The test then awaits End itself and `FakeCalendar.untilAnswered`. The checks between are single reads, since nothing can change them while the clock stands still and the calendar is held. Nothing in either test counts time, so a starved runner makes them slower, not red; an End that never returns now holds its test until `script/verify.py` stops the bundle with the stacks of the stuck process (ADR 0014 D86), as in D404. The cancelled End now also shows it ended with the clock still before its bound, which the old fallback of releasing the calendar and moving the clock could not. The red run (CI run 49412756344) kept the old tests on main's code and held the store's writer from just before the bound until their poll gave up, as a starved runner does: both failed at `#expect(ended)`.

### D436. The UI tests draw scroll bars as a trackpad shows them

Where: `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.trackpadScrollers), `Tests/AwaazUITests/Harness/UIWorld.swift` (UIWorld.init), `Tests/AwaazUITests/OffscreenUI.swift` (aPageThatScrollsIsDrawnAsATrackpadShowsIt)

GitHub's runner has no trackpad, so with Show scroll bars left at Automatically macOS prefers legacy scrollers there, and a SwiftUI `ScrollView` whose page is taller than the window gives a legacy scroller's 17 px strip on its right. The references D425 recorded on it show the window's pages narrower than a trackpad user sees them whenever their content scrolls: the General settings page at both sizes, and Keys and Microphone at the minimum size, have a 57 px right margin where every page that fits has 40 px (measured on the references of 2026-12-12). No scroll bar is drawn in the strip, so the sheets did not show it. The harness set every `NSScrollView` it found to overlay as it settled a view (ADR 0011 D384), which did not help: SwiftUI lays a scroll view's page out for the style AppKit prefers, not the style the scroll view holds.

So the harness asks AppKit itself for overlay scrollers, in the test process only. `Offscreen.trackpadScrollers`, which `Offscreen.host` and `UIWorld.init` call before they make a view, sets `AppleShowScrollBars` to `WhenScrolling` in the process's argument domain, as `-AppleShowScrollBars WhenScrolling` on the command line would. That domain lives in memory and comes first in the search, so nothing is written to disk, the app's own defaults (`com.razah.awaaz`) and the global domain are not touched, and the setting holds whatever the machine's own is. AppKit keeps the preferred style it worked out (`NSScrollerStyleRecommender`) and works it out again only when the `AppleShowScrollBarsSettingChanged` distributed notification comes, as when the setting changes in System Settings (strings of AppKit in the dyld shared cache, macOS 27). A test that made a scroll view before the harness ran would leave the old answer in place, and tests run in any order, so when AppKit still prefers legacy the harness posts that notification and runs the main run loop, up to 1 s, until AppKit prefers overlay. Posting it makes every app in the session read the setting again; each reads its own, unchanged, and on a Mac whose setting already gives overlay nothing is posted. The app itself is unchanged: a person still sees the scrollers their Mac's setting and pointing device ask for.

`aPageThatScrollsIsDrawnAsATrackpadShowsIt` draws a red page taller than its 300 by 200 pt scroll view through the harness and fails unless AppKit prefers overlay and the red covers every pixel of the middle row. The per-view pin of ADR 0011 D384 is gone: with overlay preferred, every scroll view starts as overlay, and the meeting lines still take overlay back on their own. On the runner the test passed and 52 of 262 references changed (run 49424818016, 2026-12-14): every page that scrolls got its 17 px back and some lines rewrapped into it, and the meeting panel's lines no longer show the scroller's knob at rest, as a trackpad hides it until the lines move. Every Settings tab now has the 40 px right margin.

### D437. The busy cores speaker check runs alone in a child process

Where: `Tests/AwaazTests/SpeakerWorkerTests.swift` (SpeakerWorkerTests.theFirstVoicesArriveWhileEveryCoreIsBusyAtDefaultQoS, SpeakerWorkerTests.runsTheBusyCoresCheck)

ADR 0016 D30's check fills every core's admission at default QoS with one global queue spinner per core, and waits until all of them spin before it offers the worker a piece. It ran inside the test bundle, beside every other test at once. On #182's CI run 49424446159 (attempt 1, 2026-12-15) it failed that wait after 154 s: `eventually { busy.spinning == busy.count }` gave up at 2 minutes, and the bundle of 1345 tests ran 164 s, its source scans (`everyTestThatWalksTheTreeTakesATurnOffTheMainActor` and the rest) still running at 144 s. The kernel starts a thread for global queue work only while fewer of the process's own threads at that QoS or above are running than it has cores (D431), and every other test's pool thread at default or user-initiated counts against the spinners. Each spinner that starts keeps its thread until the test ends, so the last one starts only in a moment when no other test of the bundle holds a thread, and on a busy bundle that moment can take longer than the give-up. The spinners also held most of the bundle's own default work back for as long as they ran.

The check now runs in a child process of its own, through `TestingHelper.run` (ADR 0012 D70): the parent test re-runs the test bundle on `runsTheBusyCoresCheck` alone, which does what the test did before and writes a marker once it is done, and the parent expects the child to succeed and the marker in its output. In the child no other test holds a thread, so the spinners all start, and the parent bundle's tests are never held behind them. The child keeps the check's QoS and its global queue spinners, so a worker at utility or default still waits behind them as it did on D30's red run. Spinners on threads of their own (`Thread` with a QoS) were not taken: the kernel's admission counts only the process's work queue threads (XNU's `workq_constrained_allowance`, as D431 reads it), so such spinners would leave the default lane open and the check would pass for a worker at default QoS, which is what it exists to catch: in CI run 49435536627, with the worker at utility, the child process check failed while a variant with plain threads passed.

### D438. The UI world draws app icons from a fixed made-up set, never the machine's apps

Where: `Sources/Awaaz/Window/AppIconLookup.swift` (AppIcons, EnvironmentValues.appIcons), `Sources/Awaaz/History/TakeAppIcon.swift`, `Sources/Awaaz/Pages/Settings/LandingSettings.swift`, `Sources/Awaaz/Pages/Settings/NeverMuteList.swift`, `Sources/Awaaz/Pages/Settings/SettingsMeetingsSection.swift`, `Sources/Awaaz/MenuBar/AskCards.swift`, `Tests/AwaazUITests/Harness/DrawnAppIcons.swift` (DrawnAppIcons), `Tests/AwaazUITests/Harness/UIWorld.swift` (UIWorld.environment), `Tests/AwaazUITests/DrawnAppIconTests.swift` (DrawnAppIconTests)

The seeded takes and meetings (D27) name real apps by bundle id: Mail, Messages, TextEdit, Notes, Safari and FaceTime. Every view that shows an app's icon asked `AppIconLookup` (ADR 0011 D316), which asks `NSWorkspace` for the installed app and its Finder icon, so the Today, Takes, Meetings and settings references held whatever icons the machine recording them had installed for those ids: the runner's macOS 27 copies of Apple's apps (D425), drawn from a source a Mac with another build, or a runner image with other apps, draws differently or not at all. A reference has to show the app's own drawing, not the machine's.

Icons now reach the views through one source, `AppIcons`, in the SwiftUI environment. Its default, `.workspace`, is the same `AppIconLookup` call as before, so the app shows the same icons from the same cache, and the views that hid the icon of an app not on this Mac still do. `UIWorld.environment` puts `DrawnAppIcons.source` there instead: six made-up icons, a coloured tile with a white mark, drawn into a 64 px bitmap from fixed numbers, one for each real app the seeded data names, and no icon for any other id, which shows the same placeholder an app that is not installed shows. `AskCards` takes its default from `AppIcons.workspace` too, so the app has one place it gets an app icon. `theSnapshotWorldNeverAsksTheMacForAnAppIcon` draws the Today, Takes and Meetings pages and the Microphone and Meetings settings through the world, checks that the world's source was asked for every id in its set, and that `AppIconLookup`'s cache, which holds every id the machine was asked for, holds none of the ids the world was asked for. The live meeting panel's icon, which `AwaazStatusItem` takes from the running app, is not covered: every snapshot of the panel passes no icon. Which apps the settings call installed (the "Not on this Mac" note, the call rules' names) still comes from the machine; every Mac and the runner have Safari and FaceTime, and the made-up ids no Mac has.

Since D439 the spinners are sent at default QoS enforced, and the child's main thread is pinned at user-interactive, so the check runs the same on the runner and on a Mac.

### D439. The busy cores spinners run at default QoS whoever sends them

Where: `Tests/AwaazTests/SpeakerWorkerTests.swift` (SpeakerWorkerTests.BusyCores, SpeakerWorkerTests.runsTheBusyCoresCheck)

`script/release.sh` on the maintainer's Mac (10 cores: 4 performance, 6 efficiency) failed D437's child in all three passes, tests and both sanitizers: every spinner started, then `eventually { heard.first }` gave up at 2 minutes. It had never passed there, while the runner (3 cores) passed it on every run. The same log shows `runsTheBusyCoresCheck` passing inside the bundle after 31.8 s, but there it is the guard returning, since only the child has `AWAAZ_SPEAKER_BUSY_CORES_CHILD`; the 31.8 s is its wait for the main actor, and it ran no check.

The spinners did not run at default QoS on the Mac. `DispatchQueue.global(qos: .default)` is libdispatch's fallback root queue: `com.apple.root.default-qos` has `DISPATCH_PRIORITY_FLAG_FALLBACK` and no QoS of its own (libdispatch `init.c`), so a block sent to it with no QoS of its own runs at the QoS of the thread that sent it, capped at user-initiated (`_dispatch_continuation_priority_set`, `_dispatch_root_queue_push_needs_override` in `queue.c`, `_dispatch_priority_compute_propagated`), and at default only when that thread has none. The check sends them from the main thread, as its suite is on the main actor. A process's main thread starts at user-interactive when the process comes from an app, and the app type passes to every child (XNU `task_compute_main_thread_qos` for `TASK_APPTYPE_APP_DEFAULT`, `task_policy_create`), which a test run from a terminal app is; under a launchd service, as the runner's agent is, it starts at default. So on the Mac the ten spinners ran at user-initiated, the worker's own QoS (ADR 0016 D30). The kernel starts a thread for global queue work only while fewer of the process's work queue threads at that QoS or above are running than `wq_max_parallelism` allows (`workq_constrained_allowance`, D431), and the Edge scheduler allows every core at both default and user-initiated (`sched_edge_qos_max_parallelism`), so ten spinners at user-initiated left the worker's `Blocking.run` no thread until they stopped. The split between performance and efficiency cores plays no part. That is the check's premise failing, not the app: D30 asks for the first voices while every core is busy at default, and no worker at user-initiated can start while its own process holds every core at user-initiated, by the kernel's design. Other apps' threads never count against Awaaz (D431's probe), and the app sends no work of its own to the default queue: its global queue work goes through `Blocking.run` and `SpeakerWorker.cancel`, both at an explicit QoS. Read in xnu-12377 and libdispatch-1542, the newest published; the Mac runs Darwin 27, whose sources are not out.

`BusyCores` now sends each spinner with `async(qos:flags:)` at its QoS with `.enforceQoS`: a block that carries a QoS is pushed at that QoS (`_dispatch_continuation_init_slow`), so the fallback queue no longer takes the sender's. Each spinner reads `qos_class_self()`, and the check requires that none ran at another QoS once all spin, so a host where the premise fails says so at once instead of at `heard.first` 2 minutes later. The child pins its main thread at user-interactive (`pthread_set_qos_class_self_np`) before it starts them, as an app's main thread is and as the Mac's was, so the runner runs the check a Mac runs and CI guards this fix: with the pin and without `.enforceQoS`, the runner failed as the Mac did (CI run 49466968725, branch probe/busy-cores-red).

What the check proves is unchanged on every machine: a worker at user-initiated gives its first voices while every core spins at default, and a worker at default or utility still waits behind the spinners, since default admission counts default and above. On the runner the spinners ran at default before and still do. On the Mac the check asked for more than D30 claims, a worker that starts while its own process fills every core at its own QoS; only a worker above user-initiated could pass that, and user-interactive is for work a person is waiting on at the frame, which D30 did not take for model loads. Not measured: the main thread's QoS in the Mac's child, inferred from XNU's source and from the runner failing the same way once pinned; the maintainer's next `script/release.sh` is the check on the Mac.

### D440. The busy cores spinners are sent from a thread at their own QoS

Where: `Tests/AwaazTests/SpeakerWorkerTests.swift` (SpeakerWorkerTests.BusyCores)

`script/release.sh` on the maintainer's Mac at 083c615f, the first run with D439, passed D437's child in the plain test pass and failed it under both sanitizers: D439's own check found all 10 spinners at another QoS 0.05 s after they started. Both sanitizers intercept `dispatch_async` and pass the block on through `dispatch_async_f` with a function of their own (compiler-rt `tsan_libdispatch.cpp`, `DISPATCH_INTERCEPT_ASYNC_B`, and the `dispatch_async` interceptor in `asan_mac.cpp`), so the QoS and `.enforceQoS` that `async(qos:flags:)` puts on the block never reach libdispatch, and the fallback queue runs it at the sender's QoS again (D439): the child's main thread, pinned at user-interactive, capped at user-initiated. The runner showed none of this because its sanitizer workflow had not run since D439.

`BusyCores` now sets the sending thread to the spinners' QoS while it sends them and puts the thread's own QoS back afterwards, so the QoS the fallback queue propagates is the spinners' own whether or not a sanitizer drops the block's. D439's block QoS and its check that every spinner runs at its QoS stay, so a host where either fails still says so at once.

### D441. The fake field writes between a length read and the next read

Where: `Tests/AwaazInsertTests/FakeField.swift` (FakeField.replaceAfterNextCount); `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (FieldWatchEngineOwnWriteTests.aWriteBetweenTheLengthAndTheWindowReadsKeepsTheWatch)

`script/release.sh` on the maintainer's Mac at 6e360343 failed `FieldWatcherTests.anOwnWriteMovesTheWatchAcrossThreads` under the address sanitizer: after 120.9 s its `polledAgain` (D314) found the watcher had stopped reading the field, while the same test passed in the plain and thread sanitizer passes. The test writes "Oh. " into the field on the main thread right after it sees a poll's length read, so its write can land between that read and the window read the poll makes next, on the watcher's thread. The window then read a span made for the old length out of the new text, the watch took it as an edit across its region and ended without a result, and with no watch left the watcher stopped polling (ADR 0005 D100). The slower sanitized threads widen that gap.

That timing cannot be made to happen on demand from outside, so the fake field writes it itself: `replaceAfterNextCount` makes the next length read return the old length and then apply the write, before any other read. The engine test sets it up and polls, once right after an own write and once with no write of Awaaz's, since an app or a person writing between the reads tears them the same way. Before ADR 0005 D256 both cases ended the watch without a result.

### D442. Test settings suites flush every write

Where: `Tests/AwaazTestSupport/TestDefaults.swift` (TestDefaults.set)

`RelaunchWatchTests.relaunchesOlderThanTwoMinutesNoLongerCount` failed once on the loaded sweep (D392) at width 32 and two busy processes per core (run 48055181185): after the watch saved four times, the test read back only the first save. The test reads through the same suite object it wrote, which is its own suite (D391), so neither a cleaner suite nor reading the code's own state could help: the relaunch watch keeps no state between runs and reads its history from the suite each time. A standalone program with no Awaaz code, writing and reading path-named suites the way the test does from 32 threads at two busy processes per core, read an older value right after its own write: 5 of 11,348 rounds on 2026-12-08 and 4 of 44,193 in two runs of 400 s (run 49601121875), in reads inside a round as well as the last one, so the watch's own reads in a test can go stale too. The same program with a subclass that calls `synchronize()` after each `set` saw 0 of 10,438 and 0 of 28,802, where the plain rate predicts about 6.

`TestDefaults` now calls `synchronize()` after every `set(_:forKey:)`. Every typed setter, `setValue` and `removeObject` reach that method on a subclass, so every write in every test lands before the next read, and no test retries or waits for a value. It costs time under load: in 400 s the flushing program finished about a third fewer rounds. The app is unchanged: its relaunch watch reads once and writes once per process, so it never reads its own write back.

### D443. The pill's growth is sampled at pinned moments, not on the clock

Where: `Tests/AwaazUITests/MotionStripTests.swift` (thePillWidensBeforeItGrowsTaller, PinnedGrowth, PinnedTime), `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.settled)

`thePillWidensBeforeItGrowsTaller` (ADR 0011 D390) filmed the pill growing into the card with `Offscreen.frames` every 8 ms and needed 3 frames inside the roughly 280 ms growth, so how many it saw depended on how fast the machine drew. It landed too few on GitHub's runner, so it carried `.drawsInTime` and ran only in `script/release.sh` (D428), and on the maintainer's Mac on 2026-12-15, with release.sh's four UI shards drawing at once, it landed 0 and failed the release, though nothing it draws had changed since a release that passed the same day. It was the only check of D390 and it ran nowhere in CI.

It now draws the growth at chosen moments, 28, 84, 140, 196 and 252 ms in, a tenth to nine tenths of the 280 ms. `PinnedTime` is a `CustomAnimation` that hands the animation it wraps a fixed time instead of the time SwiftUI gives it, so once the change starts the view holds the frame of that moment and every draw after shows the same one, whether the first draw comes 5 ms or 500 ms later. `Offscreen.settled` makes the change, then draws until the mark it is given (here the card's white surface) has differed from the first frame and held for 3 draws in a row, giving up after 400 turns. The card it is compared with is drawn the same way with no animation at all. At each moment the width's share of the way from pill to card must be at least the height's less 0.03, and at one moment or more it must lead by more than 0.04. Worked out from the two critically damped springs (ADR 0011 D390), the width leads by about 0.05, 0.10, 0.07, 0.04 and 0.015 at the five moments, and on the runner it led by 0.06, 0.10, 0.06, 0.03 and 0.02 (run 49662776355, each side within 0.02 of its spring). With the width given the height's animation, no moment led by more than 0.04 and the test failed (run 49662771566). The test no longer counts frames, so it carries no trait, and `.drawsInTime` is gone with it: no other test used it.

The card's height moves twice when the pill becomes the card: first toward a text block of height 0, then again a frame later when the text block reports its height (`PreviewModel.textHeight`). In the app the second move is the same spring and merges with the first, so the height runs as one spring from pill to card. Pinned, both moves were evaluated at the same moment and added up, so the height ran ahead of any one spring, and the first version of this test, which also took its settled card from a pin at 3 s that drew a surface of 110 by 35 pt where the settled card's is 480 by 63, passed with the width given the height's animation (red run 49658041834, values read in 49660814673). The test now draws the settled card first, with no animation, reads the text block's height from it, and sets that height in the same change as the transcript, so the height makes the one move the merged springs make in the app; it fails if the text block moves the height again.

`PinnedGrowth` places PreviewView as PreviewRoot does and gives it the same animations, each wrapped in `PinnedTime`: panelGrow for the swap and the text height, and `Growth.panel(opening:reduceMotion:)` as the transaction's panelGrowth. It cannot use PreviewRoot itself, which sets panelGrowth inside its own body, after any transaction from outside, and changing PreviewRoot only so a test can pin its clock would add a seam the app never uses. So the test checks the opening Growth table and PreviewView's wiring of each side to its own animation, which is where the width leads; PreviewRoot's one line that puts the table in the transaction is not checked by it.

### D444. Replay and the screen check clean text as a take does

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.rules(in:), Replay.text(_:rules:locale:screen:), Replay.run), `Sources/Awaaz/Tools/ScreenCheck.swift` (ScreenCheck.run, ScreenCheck.corrected(_:screen:rules:locale:)), `Tests/AwaazTests/ReplayTextTests.swift` (TakeCoordinatorLearningTests.replayCleansAHeardSentenceAsALiveTakeDoes(reverted:), ScreenCheckTextTests)

Replay is how a take's text is checked headlessly, so it cleans the heard text with the same `TextRules` a live take uses (0008 D141): the learned rules still in reach (0009 D38), not every replacement, and the replacements' spoken sides and the snippet triggers held. It built its own matcher before, from every replacement, so a learned rule the person had reverted still corrected near misses in replay and never in a take. Outside English, replay's Apple file pass is given the dictionary words a live take gives the recognizer. The screen check prints the before and after of a take's screen words the same way, in the app's language. Both tools read the rules through `Replay.rules(in:)`, so a test of it tests their wiring. `replayCleansAHeardSentenceAsALiveTakeDoes` runs one heard sentence, with the learned rule in reach and reverted, through a live take and through `Replay.rules(in:)` and `Replay.text`, and expects the same text. Learned rules reach the take's matcher after a read off the main actor (0009 D38), so a live take that started before it finished would miss the rule in reach and still match a replay that ran without it; the test learns a second rule that is never reverted and waits until it is in the matcher, which proves the read has finished, before it speaks. `ScreenCheckTextTests` checks `ScreenCheck.corrected` without a screen or a store: a learned rule corrects only in reach, a snippet trigger keeps its letters, and outside English the heard text stays.

### D445. A take's audio file is removed at its end, after its capture on a cancel

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aFinishedTakeRemovesItsAudioFile, LandingTakeTests.escapeKeepsTheSoundInTheStoreAndRemovesTheFile, LandingTakeTests.aReplacedTakeKeepsItsAudioFileUntilTheCaptureReturns), `Tests/AwaazTests/TakeFakes.swift` (FakeRecognizer.holdFeed(number:), FakeRecognizer.releaseFeed())

A take writes its audio into the store's scratch folder while it runs, and `end(take:cancelling:)` (0001 D79) removes that file: at once for a take that finished, and on a cancel only once the capture task has returned, since the task may still be writing to it. The first two tests save audio, see the file while the take runs, and see it gone after the take is stored and after Escape, which keeps the sound in the store (0001 D83). The third holds the capture task inside the recognizer's feed of its last buffer with `FakeRecognizer.holdFeed(number:)`, replaces the take with a locked one, as a double tap does, and waits for the locked take to be stored and ended: it pastes only once the replaced one has let its turns through, which its teardown does just before it waits for the capture task, so the replaced take's file must still be there then, and once the feed is released it must be gone. A check made right after the replacing could pass while the file was removed too early, a moment later; the second take is the point the teardown has passed.

### D446. Escape while a press waits for the keys reads nothing once an app comes to the front, checked end to end

Where: `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.escapeWhileAPressWaitsForTheKeysReadsNothingOnceAnAppComesToTheFront), `Tests/AwaazE2ETests/Harness/Skip.swift` (Skip.becauseAnAppIsInFront(_:))

What a person does: with the meeting panel open they press the dictation key, change their mind and press Escape, and then click into another app. Nothing of the take may be read from that app or land in it (ADR 0006 D49). The test opens the panel so the press gives way (ADR 0006 D46), with no app in front, so the press read waits for one to come to the front. It posts the press, Escape and the release in one burst, 50 ms apart (D129), well inside the read's 2 s wait, and waits for the read's "press read stopped, the take is over" note. Then it brings the stand-in app of D416 to the front with words selected in its field and waits out the press read's whole wait and a second more, and expects the words still selected, no note of the app in front, the keys back or a read, and no new stored take. A build without D49 never writes the stop note, and reads the stand-in once it is in front. The wait is a sleep, since what it shows is that nothing happens. On the owner's Mac an app is usually in front, and the press would read it at once instead of waiting, so the test skips when one is; the GitHub runner has none (D35's note on #17). Like D416's test, it puts the stand-in in front, so it runs only once the person has been away (D342).

### D447. The cleanup eval transcribes public speech by hand only

Where: `.github/workflows/cleanup-eval.yml` (on)

Cleanup (removing fillers and stutters, dropping restarts, applying spoken self-corrections) had been judged on a single speaker's takes, which say little about how often people in general make self-corrections, and speakers make fewer of them while the app cannot handle them. The cleanup eval runs public speech from many speakers through the app's own recognizer on the `xcode-27` runner and uploads one JSON per clip: the clip id, the recognizer's text, what `--transcribe-list` printed for it (D88) and the dataset's verbatim reference. The candidates that clean the text, their targets and their scores live outside this repo and read that artifact; nothing here judges cleanup. It starts only by hand (`gh workflow run cleanup-eval.yml --ref <branch>`), with no schedule, until it is known what a run costs in time and Mac slots. A pull request that changes the workflow file starts it, but its first job runs only on a manual dispatch and the second needs the first, so that run does nothing: GitHub dispatches a workflow only once main carries it or it has run, so without that trigger a branch could not run it before it merged. Each manual run gets its own concurrency group, as other manual runs do (D350). The artifact holds transcripts of public data only, which every dataset's license allows with attribution (`script/cleanup-eval/attribution.txt`, copied into the artifact), and it is kept 3 days, since anyone can download an artifact of a public repo. No take, volunteer recording or other private audio may ever be added to the manifest.

### D448. Clips are named by a manifest and fetched on Linux

Where: `script/cleanup-eval/clips.py` (manifest, fetch); `script/cleanup-eval/manifest.jsonl`; `.github/workflows/cleanup-eval.yml` (clips job)

The manifest names 1,000 clips by dataset, pinned revision, parquet file and row, and for joined clips the source times of each utterance; it holds no audio and no reference text. `clips.py manifest` builds it from the text columns alone (HTTP range reads), so it runs anywhere without downloading the audio: EdAcc (300 single utterances of 20 to 65 words, spread over 9 accent groups and at most 5 per speaker), AMI headset audio (150 runs of one speaker's utterances, 8 to 25 s, at most 5 per meeting), Earnings-22 (150 runs from 25 calls chosen across its language regions) and dictation-speech (400 rows of its Kokoro test collections, which its card says no training clip uses: 160 self-corrections, 45 restatements, 45 spoken editing commands, 100 disfluent and 50 plain). Each real-speech subset is half clips with a filler, a repeat or a correction cue in the reference and half without, so cuts on clean speech can be counted. The order is a salted hash, so the same inputs give the same manifest. AMI's and EdAcc's Hugging Face copies drop the hyphen that marks a cut-off word, so restart fragments are counted only where Earnings-22 writes them. The Linux job reads only the row groups that hold the manifest's rows, joins a run's utterances with 0.3 s of silence, writes 16 kHz mono WAV and keeps them in the Actions cache under the manifest's hash, never in an artifact, so a rerun with the same manifest fetches nothing.

### D449. Transcripts are cached by manifest, model pin and recognizer code

Where: `.github/workflows/cleanup-eval.yml` (transcribe job, Keys and Restore transcripts steps)

Each shard's transcripts (D454) are cached under its shard number and the shard count, the model's pinned SHA-256, the Swift toolchain's version, a hash of the code a transcription runs (AwaazCore, AwaazParakeet, AwaazSpeech, AwaazAudio, Replay.swift, FileFeed.swift, EnglishModels.swift, AppState.swift where `--transcribe-list` is read, Package.swift and Package.resolved) and the hashes of the manifest, `clips.py` and this workflow, whose Transcribe step holds the recognizer's flags. When all of them match, the shard restores its transcripts and skips the build, the model and the recognizer, so a rerun after a change to a cleanup candidate costs a minute. The build restores main's test build (ADR 0014 D3) and builds only the `Awaaz` product in debug, the same build the tests use, and never saves it.

### D450. The eval installs the pinned model the way the app downloads it

Where: `.github/workflows/cleanup-eval.yml` (Restore model and Fetch model steps)

The job runs the unbundled build (ADR 0010 D3), which finds the English model only in its downloads folder (`EnglishModels.locate`). The step downloads the archive `PinnedModel.swift` names, checks its SHA-256, unpacks it with `aa extract` into the folder named after the digest and writes the `.archive-sha256` marker that `ModelDownloader.installed` reads, which is what the app's own download leaves. So the eval hears with the model a release build downloads, not a model fetched another way, and the model cache is keyed by that pin.

### D451. The artifact is one JSON per clip

Where: `script/cleanup-eval/clips.py` (collect)

`collect` runs in the merge job (D454) and joins each `--transcribe-list` line to its clip by file name and writes `<clip id>.json` with `text`, the other fields the line carried under `heard`, the clip's manifest row and the reference; for dictation-speech also its intended text, annotations, and the passage's source and source URL, which credit its author as its license asks. It copies every field the line carries, so per-word data a later `--transcribe-list` prints reaches the artifact with no change here. Each shard's transcribe step fails unless every clip of its share got a line, as `transcribeUnifiedList` stops at the first file it cannot hear, and `collect` fails unless it wrote every clip, so restored transcripts that do not match the clips fail too. It also fails unless every clip's text came from a whole-take pass (D453).

### D452. The listen probe keeps what the whole-take pass computed of each word

Where: `Sources/AwaazParakeet/ListenProbe.swift`; `Sources/AwaazParakeet/FluidAudio/WholeUnifiedEngine.swift` (listen); `Sources/AwaazParakeet/FluidAudio/UnifiedRnntDecoder.swift` (readsTopK); `Sources/AwaazParakeet/UnifiedRecognizer.swift` (setListening, fileListened); `Sources/Awaaz/Tools/ListenProbeFile.swift`; `.github/workflows/cleanup-eval.yml` (Listen features); `script/cleanup-eval/clips.py` (listen, join-listen)

Cleanup today rereads the finished words. The speech model has already heard them, and what it computes per moment of audio may carry what text throws away: the pause before a self-correction, a cut-off word, the fall of a sentence's end. Before anything cleans up from those numbers, a probe asks whether they hold such clues in a form a small classifier can read. It is a measurement and changes nothing a take does.

With `--transcribe-list ... --listen-probe <folder>`, and only then, the whole-take pass hears each window through `WholeUnifiedEngine.listen`, which returns the same text and timings as `transcribeWithTimings` and also, per word, numbers the pass already computed: the encoder output averaged over the word's frames and over the gap after it (or the one frame after the word when there is no gap), the frames of the word and its gap, the least sure token's probability, the most spread token's top-k entropy (the joint's `top_k_logits`, which it computes on every step; the decoder reads them for every emission's runners-up (ADR 0002 D193) and works out their spread only for the probe), and the loudness of the word's samples and its gap. No model runs again. The decoder state was left out: it summarizes the words already emitted, which the text already gives. Pitch was left out: the pass computes none, and adding a pitch tracker is new work, not reuse. `UnifiedRecognizer` keeps each pass's windows, with the clip label it held when the pass started and each window's start in the clip, until `finish()` knows which pass's text it pastes (D453). Then it hands the sink that pass's windows and drops every other pass's: a head start that was not used, a pass cancelled part way, or a pass whose text lost to the streaming text writes nothing, so a clip's features come from exactly the pass whose text was pasted and never from both a head start and a final pass. A clip that pasted streaming text or nothing has no features. Windows of one pass still overlap, so a word near a seam is written twice, once per window, as `window` tells. The rolling pass is off in the eval. `ListenProbeFile` writes `words.jsonl` (one line per word of every window, with its row), `vectors.f16` (per row the word's mean then the gap's, as little-endian float16) and `meta.json` (dimension, frame length and counts).

Each shard of the transcribe job (D454) writes its own folder in the run that makes its `heard.jsonl`, caches the two together, so a cached rerun restores the features too, and uploads them in its shard artifact. The merge job joins the folders with `clips.py join-listen`: clips in manifest order, each clip's rows kept with their vectors and numbered from 0 again, and it fails when a clip has features in two shards. `clips.py listen` checks the three files agree and name only manifest clips, and given `heard.jsonl` it fails when a clip has features but pasted no whole-take text, or pasted whole-take text and has no features, and the folder is uploaded as its own artifact, `cleanup-eval-listen`, kept 3 days like the transcripts and holding numbers computed from public clips only, with the attribution file beside them. Per word it is 4 bytes per encoder channel: with a 1,024-wide encoder and about 50,000 words across the 4.7 hours (windows overlap, so a word near a seam is written twice), about 200 MB, and about 130 MB if the export's encoder output is 640 wide.

The scoring lives outside this repo, as for D447. Its verdict rule was fixed before any result: on real speech only (EdAcc, AMI, Earnings-22; the synthetic dictation-speech clips carry no real hesitation and are reported apart), with the same logistic regression trained under cross-validation grouped by speaker, the classifier given the speech model's numbers must beat the one given text only on average precision for fillers or for sentence ends, with the lower end of the 95 percent speaker-clustered bootstrap interval of the paired difference above zero, and must not cut a larger share of kept words on clean clips. A label with fewer than 30 real examples cannot decide it.

### D453. The eval waits for the whole-take pass and records which pass was pasted

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.wholeTakeWait, waitForWholeTake, lastPasted, PastedPass); `Sources/Awaaz/Tools/Replay.swift` (Replay.hear, Replay.transcribeUnifiedList); `script/cleanup-eval/clips.py` (collect); `.github/workflows/cleanup-eval.yml` (Transcribe step)

The eval should score the text a normal Mac pastes, the same way on every runner. A take waits for the whole-take pass at most 1500 ms after capture ends (ADR 0002 D58) and pastes the streaming text past it. On the `xcode-27` runner, a virtual M1 where Core ML runs on the CPU, the streaming pass alone took a median of about 6.8 s after the last buffer, so the budget was spent before the whole-take pass started. In run 50328615149 (2026-12-18) `finish_ms` was over 1500 for 999 of 1,000 clips, and the listen probe (D452) wrote features for only 262 clips, as the pass was cancelled before it finished. So most transcripts were the streaming text, and which text a clip got depended on how loaded the runner was.

`--whole-take-wait` makes `finish()` wait for the whole-take pass as long as it runs: `wholeTakeWait` is the recognizer's own budget, `wholeTakeBudget` unless the tool calls `waitForWholeTake()`, which sets it to nil, and `value(of:within:)` with no budget waits for the pass alone. The app never calls it, so a take still waits 1500 ms; a test checks both. The head start's wait and the wait past the streaming finish share the same budget, as before.

`lastPasted` says which pass's text the last take pasted: `head start` (the pass started at release, ADR 0002 D76), `whole take`, `streaming`, or `quiet` when no voice and no live words left nothing to paste (ADR 0002 D75). `--transcribe-list` prints it as `pass`. `collect` counts the passes and fails when any clip's pass is `streaming` or missing; `quiet` passes, since nothing was pasted and the level gate decides it the same way on every runner. A clip whose whole-take pass heard nothing falls back to the streaming text in the app too, and fails the eval rather than being scored as whole-take text.

### D454. The eval transcribes in five shards

Where: `.github/workflows/cleanup-eval.yml` (transcribe job matrix, Shard record, Shard and merge job); `script/cleanup-eval/clips.py` (pace, merge)

One job heard the 1,000 clips (4.7 hours of audio) in 108 and 113 minutes of its Transcribe step (runs 50328610564 and 50328615149), about 8.8 clips a minute and a real-time factor of 0.40, nearly all of it the streaming pass's finish, with the whole-take pass cancelled. Waiting for that pass (D453) adds its time, not measured yet; taking it as costing about what the streaming pass does gives about 220 minutes in one job, past the 150-minute limit. So the transcribe job is a matrix of 5 shards, about 45 minutes each by that estimate and under an hour if the pass costs up to 1.5 times the streaming pass. 5 is the macOS jobs a public repo runs at once, so a run holds every Mac slot for about an hour and other CI waits; with 4 shards each would take about 55 minutes and leave one slot. Shard k of n takes every nth line of the sorted clip list from line k, so each shard gets a spread of datasets and lengths. Each shard caches its own transcripts under a key with its number and the count (D449), prints its clips per minute and real-time factor (`clips.py pace`), and uploads `heard.jsonl`, its stderr log and `run.json` (shard, model pin, runner, cached) as `cleanup-eval-shard-<k>` even when it fails or times out, since the tool flushes each line (D89). The Transcribe step stops at 95 minutes so the upload still runs inside the job's 110. The merge job runs on Linux once every shard succeeds: `clips.py merge` puts the shards' lines in manifest order and fails on a clip heard twice, `collect` (D451) writes the artifact, and `run.json` lists every shard and fails if they heard different models.

### D455. A seeded meeting that asks for two names comes only with a flag

Where: `Sources/Awaaz/E2E/E2EFixture.swift` (E2EFixture.asksNamesFlag, E2EFixture.askingMeeting(startedAt:)), `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.seedIfFresh(_:)), `Tests/AwaazE2ETests/MeetingsTests.swift`, `Tests/AwaazTests/E2EModeTests.swift`

No model runs in an end-to-end call, so its voices are never told apart and the end sort has nobody to ask about (ADR 0017 D72). `--e2e-asks-names` seeds one more meeting whose two unnamed voices already carry a clue (ADR 0007 D120), long enough that one of the lines they point at is far below the first screen. It is behind a flag so that the counts and pictures the other tests hold stay as they are. What it cannot show is a clue found in a real call: `TalkNamingTests` runs the end sort on a real store for that.

### D456. A changed fake runs the suites that can reach it, not every target

Where: `script/flake-gate.py` (SHARED_ROUNDS, UNTRACED, DECLARATION, CALLED_UNNAMED, app_types, declared_names, unfiltered_test, reached, reached_from, suites_asked, gate, reached_self_test)

A change to one shared test file ran every test target three times, 20 to 25 minutes a pull request, where the rounds of changed suites took 2 to 95 s (12 gate logs from 2026-12-22 to 24, 7 of them for a shared file, mostly `TakeFakes.swift` and `FakeCalendar.swift`). Most of those tests could not see the file: a test target cannot use another target's files, and inside AwaazTests most suites use neither fake.

The gate now follows names. From the changed file it takes what another file can name: its outermost types, functions and values, the types of the test target it extends, and any type from outside it extends with the members it adds. Every file of the same target that uses one of those names is reached, what that file declares is followed in turn, a suite's file included, and so on until no file is added. The suites found run three rounds, as every target did, and a suite the pull request itself changes still runs ten. Names are matched as words, string interpolations included, so a chance match only adds a suite.

It must never drop a suite in silence, so wherever a use need not name what it uses the gate runs every target as before: anything in `Tests/AwaazTestSupport`, which every target imports; an operator, a macro, a suite trait, `@objc` or an underscored attribute; a conformance, an initializer, a subscript or a member Swift calls by itself added to a type from outside; any extension of a type that Sources does not declare as a struct, class, enum or actor, since a protocol's extension gives a type a method no one names; several values bound in one declaration; a test outside a suite named `...Tests`; and braces that do not balance. One such file anywhere on the way is enough, and so is one changed file that reaches no suite, even beside others that do. What it cannot see is a change that reaches a suite with no name at all, such as a file that alters state of the whole test process as it loads; no shared file does that today, and the test job still runs every suite once on each pull request.

### D457. The tests that caught a real mistake are marked, and stay

Where: `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.theLinesScrollBackAndLatestFollowsAgain, MeetingLive.aClosingPanelLeavesAccessibilityAsItStartsToFade, MeetingLive.theSavedCardOpensTheMeetingAndNeverTakesTheKeys), `Tests/AwaazE2ETests/TakesTests.swift` (Takes.theDayGoesBackAndForward), `Tests/AwaazE2ETests/TodayTests.swift` (Today.missedTakeShowsTheMarkerAndPasteAgain), `Tests/AwaazTests/AskCardTests.swift` (AskCardTests.theNextAskWaitsForTheMenuItsAnswerOpenedToClose), `Tests/AwaazTests/CallAppTests.swift` (CallAppTests.onlyAnAppThatCanHoldACallIsOffered), `Tests/AwaazTests/CallWatcherTests.swift` (CallWatcherTests.alwaysStartsTheMeetingWithoutAsking, CallWatcherTests.aBrowserTabIsReadOnceForManyMicrophoneEvents, CallWatcherTests.aBrowserThatLeavesTheMicrophoneDuringItsTabReadDoesNotStartAlways, CallWatcherTests.anAlwaysStartWaitsForTheStore, CallWatcherTests.aHeldStartWhoseCallEndedNeverStartsAndTheNextCallIsAsked, CallWatcherTests.aHeldStartInItsGraceStartsWhenTheStoreOpens, CallWatcherTests.aHeldStartWhoseRuleIsNoLongerAlwaysNeverStarts), `Tests/AwaazTests/MeetingStandupTests.swift` (MeetingStandupTests.aRealCallsLinesTakeTheReferenceSpeakers), `Tests/AwaazTests/MeetingWordsTests.swift` (MeetingWordsTests.theWindowReadIsOffTheMainActorAndNeverHoldsUpAPress), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive.scrolledUpTheLinesStayPutUntilThePersonComesBack, MeetingLive.latestFromTheTopOfALongMixedCallRestsAtTheBottomAndFollows, MeetingLive.latestAndANewLineInOneTurnRestAtTheBottomAndFollow), `Tests/AwaazTests/VerifyScriptTests.swift` (VerifyScriptTests.aStoppedRunLetsTheLockGoOnlyOnceItsCommandHasEnded), `Tests/AwaazTests/MeetingExcerptTests.swift` (MeetingExcerptNamingTests.aRowAnOpenTurnOverlapsTakesNoNameFromEndedTurnsUntilItEnds), `Tests/AwaazInsertTests/FieldWatcherTests.swift` (FieldWatcherTests.anOwnWriteMovesTheWatchAcrossThreads), `Tests/AwaazRemoteTests/CommandTests.swift` (CommandTests.aLiveLineStaysOnOneRow)

On 2026-12-24 every failure in the 30 days before was read: 793 CI runs that finished, 495 end-to-end runs, and the test runs of 187 agent sessions on the maintainer's Mac. A test counts as good only when it failed on a mistake in the app or its scripts, and the mistake was then fixed in that code. A test that failed because the runner was slow, because it was still being written, because the behaviour had changed on purpose, or because someone broke the code to prove it could fail does not count. Of the 341 tests with enough evidence to judge, 23 passed that bar; 72 had failed only as flakes and 148 only beside another failure or a stall. The other tests are not worthless for that: most guard code nobody has broken since.

Each of the 23 carries this record's pointer. Nothing enforces it: whoever deletes or rewrites one reads this first, takes its name out here and says why in the same change. What they caught, in groups: the call watcher took the first microphone report it read as already seen, so Always never started and a browser's tab was never read (seven tests in CallWatcherTests); the live panel stopped following, or rested short of the newest line (three snapshot tests and one end-to-end test); an ask covered the menu it had opened; apps that cannot hold a call were offered; the window read blocked a thread of the shared pool; a full speaker backlog threw away the whole pass; a write between two reads ended the field watch; a line with hidden characters overflowed the terminal; a script released its lock before its command had ended.

### D458. Regress uses the app before and after a change on one Mac, as a person does

Where: `.github/workflows/regress.yml`; `script/regress/collect.py`; `script/regress/hand.swift`; `script/regress/stage.swift`; `script/regress/report.py`; `Tests/AwaazE2ETests/HarnessTests.swift` (PointerScan.exempt)

The suites check what someone thought to write down. A change that cuts thousands of lines, or moves a page, can break what no test holds: whether real speech through a real key lands in another app, how long that takes, and how a page looks that has no reference. Until now that was looked at by hand, once.

Regress builds two commits and uses both on the same Mac, so nothing it compares depends on another day's runner. It has four parts. The walk starts each app as a person does, with no end-to-end flags: setup with a real model download, takes spoken through a virtual microphone and typed into TextEdit, every page, a meeting, a quit, a crash, and the changed app opening the data the one before it left. Screens draws every page with made-up data and compares each pixel. Speed takes the two apps by turns. Words hears the same recordings with both. The report calls a finding broken, different, unknown or already: the last did not work before the change either, and for the same reason.

`hand.swift` stays running and answers one JSON line for each it is given: it reads windows through Accessibility, posts keys and pointer moves, and times what follows. `stage.swift` is a small app for the places TextEdit lacks, a window with nothing focused and a password field. Both apps are built in one folder, one after the other, so the second build compiles only what differs.

What differs between two pictures of the same app is noise, so the app before is drawn twice and those pixels are left out. A number counts as slower only when it is a sixth higher, more than a person can miss, and nearly every sample is above every sample from before, with the worst quarter of each side left out. Numbers that are far apart and still overlap are unknown, and so is everything the run planned to see and did not: silence never reads as a pass. The app before also hears the recordings twice, since its own cuts depend on timing.

The keys and the pointer are real, which D342 forbids outside its harness, because a scripted press hid that a port of this app never heard a key (2026-12-30). So `hand.swift` is the one other file the pointer scan lets pass, and it refuses to run outside GitHub's runners.

A check that has never failed proves little, so a run with `faults`, or a pull request with the label `regress-faults`, breaks the changed app in one way of each kind (`FAULTS` in `collect.py`) and fails unless the report finds them all.

It cannot show what a virtual Mac lacks: the speed of the Neural Engine, a real microphone, the Accessibility switch of System Settings, which wants a password, and other people on a call. It takes over an hour of a Mac, so it runs only when asked for.
