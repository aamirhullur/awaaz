# ADR 0006: Context and app profiles

Status: accepted.

Context: What Awaaz knows about the app in front, its window, selection and field text, and the built-in terminal profile. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0006 Dn`, where the comment was.

## Decisions

### D5. Screen words empty until screen read done

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.screen)

The words in the front window as the take started, which shaping adds to `dictionary` for this take; none until `screenRead` is done.

### D6. Shaping waits for the screen read

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.SessionTasks.Kind.screenRead)

Reads `screen`; shaping waits for it. Nil when screen words are off or the take has no dictionary.

### D7. No screen words beside a password field

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyDown)

Never beside a password field: what is around it may be as private.

### D8. Screen words live only for one take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.readScreen)

Reads the words in the front window off the main thread and adds them to the take's dictionary for this take only. Nothing read is kept past the take.

### D9. Screen word changes logged in full only in Dev

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.logScreenWords)

Logs what the screen words changed in the take, the text corrected without them and with them, so a wrong change can be traced: the text in Awaaz Dev, which logs field text for learning too, only how many words changed in Awaaz, which keeps what is said private.

### D11. Secure fields skip text and clipboard

Where: `Sources/AwaazContext/ContextCapture.swift` (ContextCapture)

A password field's selection and value are the secret, and the clipboard beside one is likely the password just pasted into it.

### D12. Secure field rechecked when reading text

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility)

Checked here too, for when the focus reader could not say: a secure field's text is the secret itself.

### D13. Window text walk bounded to 0.25 s

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility.walkBudget)

Bounds on the walk of a window for its text, so a huge web page or a terminal's long scrollback costs at most `walkBudget`.

### D14. Element text keeps its last 20000 characters

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility.elementLimit)

The most characters one element gives, the end of it kept: a terminal's scrollback is one text area, and its latest lines are what is on screen.

### D15. Children pushed reversed for document order

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility walk)

Reversed onto the stack, so the first child is walked first.

### D16. Type id check guards unsafeDowncast

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility element attribute)

The type id check above is the invariant the downcast relies on.

### D17. Bundle id com.apple.Terminal verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

verified locally, 2026-09-22

### D18. Bundle id com.googlecode.iterm2 verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

iTerm2, verified from iTerm2 3.7.3's published Info.plist, 2026-09-24

### D19. Bundle id com.cmuxterm.app verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

verified locally from CMUX_BUNDLE_ID and cmux.app, 2026-09-22

### D20. Bundle id dev.warp.Warp-Stable verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Warp, verified from Warp's Known issues help article, 2026-10-04; the prefix catches its Preview build.

### D21. Bundle id net.kovidgoyal.kitty verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

kitty, verified from kitty's setup.py, 2026-10-04; the prefix catches its quick access terminal (net.kovidgoyal.kitty-quick-access).

### D22. Bundle id org.alacritty verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Alacritty, verified from Alacritty's published Info.plist, 2026-10-04

### D23. Bundle id com.github.wez.wezterm verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

WezTerm, verified from WezTerm's published Info.plist, 2026-10-04

### D35. Class list overlap threshold

Where: `Sources/AwaazCore/BoxPrint.swift` (classOverlap)

How much of two class lists must be shared, of all the classes in either.

### D36. Name likeness rule

Where: `Sources/AwaazCore/BoxPrint.swift` (alike)

Two names are alike when they share their first word and the words they share from the start are at least half of the longer one.

### D39. Screen words fix sound-alikes

Where: `Tests/AwaazTests/ScreenWordsTakeTests.swift` (ScreenWordsTakeTests)

A take reads the names in the front window at the press and writes them over the sound-alike words it heard; the stored transcript stays as heard, and off reads nothing.

### D40. Window text read stays off the main thread

Where: `Sources/AwaazContext/AccessibilityReading.swift` (AccessibilityReading.windowText(pid:))

It may take a few hundred milliseconds, so never on the main thread.

### D41. Clipboard change count marked at arm

Where: `Sources/AwaazContext/ClipboardWatcher.swift` (ClipboardWatcher)

the mark is a change count taken when a take is armed and compared once when the context is captured.

### D42. Secure focus reads no text at all

Where: `Sources/AwaazContext/ContextCapture.swift` (ContextCapture.snapshot(clipboardSince:))

A secure focus yields no selection, field text or clipboard: none of them is even read.

### D43. Window text joins siblings, skips own windows

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility.windowText(pid:))

Texts with the same parent, such as the runs of one paragraph split by a link, are joined by a space, others by a line break. Never this app's own windows: the system answers that walk inside this process, on the calling thread (2026-10-28, the hit test crash).

### D44. 0.2 s timeout keeps stalled apps from blocking

Where: `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility)

so a stalled app cannot block the take.

### D45. Screen words are never kept past the take or the meeting

Where: `Sources/AwaazCore/Settings.swift` (Settings.usesScreenWords)

Nothing read is kept past the take, or, for a meeting, past the meeting, and then only in memory (ADR 0017 D25).

### D46. A press made while the meeting panel is open is read once the panel has given the keys back

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyDown(locked:), TakeCoordinator.readOnceTheKeysAreBack(take:rawShortcutHeld:), TakeCoordinator.settled(hearing:within:_:), TakeCoordinator.settledFocus(in:hearing:within:where:), TakeCoordinator.keysBackLimit, TakeCoordinator.Parts.pressGivesWay, TakeCoordinator.Parts.frontChanges), `Sources/Awaaz/App/OwnWindows.swift` (OwnWindows.pressGivesWay(), OwnWindows.pressGivesWay(panelOpen:keyWindow:), OwnWindows.keyWindow, OwnWindows.KeyWindow), `Sources/Awaaz/Take/FrontChanges.swift` (FrontChanges.stream()), `Sources/AwaazCore/TakeEvent.swift` (TakeEvent.contextRead), `Sources/AwaazCore/TakeMachine.swift` (TakeMachine.handle(_:)), `Tests/AwaazTests/PressGivesWayTests.swift` (PressGivesWayTests), `Tests/AwaazCoreTests/TakeMachineTests.swift` (TakeMachineTests.aLaterPressReadReplacesTheContext(stage:), TakeMachineTests.aLatePressReadChangesNothing(stage:)), `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aPressWhileAwaazsPanelHoldsTheKeysReadsTheFieldOnceTheyAreBack, LandingTakeTests.aPressWhileAwaazIsStillInFrontReadsTheAppThatComesBack), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aTakeWithThePanelOpenGivesWayBeforeReadingTheAppInFront)

A take reads the app in front, its window, the focus, the selection and the field text when its key goes down (D42). The meeting panel is a nonactivating panel that holds the keys while it is open (ADR 0011 D378), and it gave way to the take only after that read (ADR 0011 D382). While the panel is open there is no field to read: in E2E run 48443204016 (2026-12-09, ADR 0013 D416), with a stand-in app in front whose field had words selected, Accessibility named Awaaz as the focused application, and the take was stored as a dictation with no window title and did not land. Reading the app in front past the panel does not help either: run 48467903504 (2026-12-10) asked the stand-in itself for its focused element and window, and it had none to report while the panel was open. That approach is gone.

The second attempt gave way first and read once the keys were back, but only when Awaaz held a key window without being the active app, which is what a nonactivating panel would do. Run 48473022526 failed the same three checks, and run 48477415052 (2026-12-10), with the E2E press notes of ADR 0013 D416, showed why: at the press Awaaz was the active app, so that condition was false and the press was read at once from Awaaz. Ordering the panel out then deactivated Awaaz within 10 ms, no app was focused for about 0.4 s, and the stand-in had the keys and its field back 0.7 s after the press. The app was launched in the background, so the test's opening of the panel, an Accessibility press on the status item, is what made it active; whether a person's click on the item does the same was not measured, so the condition no longer depends on it. Now the press gives way when the meeting panel is open and Awaaz's key window is that panel or none (`OwnWindows.pressGivesWay(panelOpen:keyWindow:)`), active or not. A press while any other Awaaz window is key, such as the main window's text field the person is typing in, is read at once from Awaaz as before; so is a press with no panel open.

On that path the panel is ordered out before anything is read, and the take starts at once with an empty context, so recording does not wait. A task then waits for an app other than Awaaz to be in front, woken by the workspace's activation notices (`FrontChanges`), and then for that app to report a focused element, woken by its focus changes, and reads the context there, off the main thread. Each wait ends on its event; `keysBackLimit`, 2 s for each, only caps a wait whose event never comes, about three times the 0.7 s the loaded runner took. If no other app comes to front, the take reads Awaaz as before. The take's mode is chosen from that read and handed to the take machine (`contextRead`), which replaces the context and mode while the take is armed, recording or finalizing, and ignores it later. The finished transcript waits for that read before it is shaped, so the shaping, the paste and the stored take all use it; the screen words (D7) are read after it too, so a password field found there still stops them. Only a take released before the keys are back waits, and only until they are.

Run 48481898621 (2026-12-10) showed the give-way working: Awaaz stopped being active 5 ms after the press, and the stand-in was in front 194 ms after it. Yet the read from inside Awaaz found nothing for the next 2 s: no focused element of the stand-in, then no window title and no focus, while the test process, sampling the same moments, saw the stand-in focused with its field 255 ms after it came to front. The two reads differ in who asks, not in what: the window title is read from the stand-in's own application element by pid (`SystemAccessibility.windowTitle(pid:)`), the same element and attribute the test reads, and it failed in Awaaz only. The E2E bundle has no Accessibility grant (ADR 0013 D194: a new bundle id, signed ad hoc on the runner, and a grant needs a person in System Settings), and Accessibility answers a process that is not trusted about its own elements only. The test process runs under the runner's granted shell, so it can read the stand-in. So on the runner no code in Awaaz can read the stand-in's field, by the system-wide element or by pid, and the E2E checks of mode, window title and landing cannot pass there; run 48467903504's finding above, that the stand-in had no focused element or window while the panel was open, was read by the same untrusted app and says nothing about the panel. Only the test process's reads stand: while the panel held the keys the focused application was Awaaz. The read path was left as it is, since nothing in these runs shows it wrong for a trusted app: the system-wide focused application it asks is the one the test saw become the stand-in, and the wait checks once at the start, on each focus change and once more at its cap. Run 48484568821 (2026-12-10) confirmed it: the E2E app, asked after the wait, wrote that it was not trusted for Accessibility and got no focused window from the stand-in by pid. The runner is not given the grant, since that would mean writing the system's privacy database. So the E2E test (ADR 0013 D416) checks only what an app without the grant can show: the press gives way and the panel is ordered out, Awaaz then names the stand-in as the app in front, the transcript waits for the read, and the take is stored with the stand-in's bundle ID. The read with the grant, a rewrite of the selected words with the window title and a landing in the field, is covered by `PressGivesWayTests` and `LandingTakeTests.aPressWhileAwaazsPanelHoldsTheKeysReadsTheFieldOnceTheyAreBack` with fakes, and by a live check on the owner's Mac after install: with a call running, select words in another app's text field, open the meeting panel from the menu bar item, press the dictation key, speak and release; the take rewrites those words in that app.

### D48. The Apps page was removed, and the profiles it saved stay unread

Where: `Sources/Awaaz/Window/Page.swift` (Page.top), `Sources/AwaazStore/Migrations.swift` (v1, app_profiles), `script/lint-repo.py` (TEST_ONLY_ALLOWED)

The Apps page let a person group apps into profiles, and no take read them. The writer stage, the one reader of a profile's tone, edit level, lists setting and extra instruction, went in #61 (2026-11-22), and on 2026-12-11 the page hid those four controls since they changed nothing. What was left changed nothing either: `TakeCoordinator` held `ProfilesModel` and never read it, the box memory (`BoxesModel`) and the field watch (`FieldWatchEngine`) tell a terminal by the built-in `AppProfile.terminal` alone, and the page's one other link, Open <name> Profile in Apps in a take's menu in Takes, only led back to the page. A page that does nothing makes a person think it controls something, so the maintainer decided on 2026-12-11 to remove it. If per-app style is wanted later, it is built end to end then: a step that reads a profile, with the controls that set it.

Removed with the page: its sidebar row (`Page.apps`), its app chooser and delete sheets, `ProfilesModel`, the Takes menu item and `AppState.appsProfileID`, the unused `ProfilesModel` in `TakeCoordinator`, the store's profile reads and writes, the E2E fixture's saved profile, and the built-in Chat, Mail and Docs profiles and `AppProfile.defaults`, which only the page used. The records of the removed code went with it: D1 to D4, D24 to D34 (the Chat, Mail and Docs bundle ids), D37, D38 and D47, which this record replaces, ADR 0010 D9, ADR 0011 D47 to D49, D56, D195 and D201, and ADR 0013 D68, D69, D109 and D282. The app picker that Settings uses for Never mute and call rules stays, as `AppPicker` and `AppName`.

What stays: `AppProfile` with `.terminal` and `.default`, and `AppProfileResolver`, which the box memory and the field watch use to tell a terminal. A profile keeps `tone`, `rewriteLevel`, `allowsLists` and `prompt`, which only `PromptBuilder` reads; only `ModelWriter` uses that (ADR 0020 D11), and it stays unwired until the writer step lands, listed in the lint's `TEST_ONLY_ALLOWED` (ADR 0014 D130).

The profiles a person saved are not deleted. They are rows of the `app_profiles` table (an id and the profile as JSON) in the encrypted store, `awaaz.sqlite` in the app's data folder under Application Support. The app no longer reads or writes the table, and no migration drops it or its rows: that would delete the person's data for nothing, and a later step that wants profiles can read them back. Export All never wrote profiles, so it is unchanged. A window last left on Apps opens on Today, since `Page.load` falls back to Today for a page it does not know (`PageTests`).

### D49. A take that ends stops its press and screen reads

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.SessionTasks.Kind.stoppedBy, TakeCoordinator.end(take:cancelling:), TakeCoordinator.readOnceTheKeysAreBack(take:rawShortcutHeld:), TakeCoordinator.readScreen(take:), TakeCoordinator.readStopped(_:), TakeCoordinator.settled(hearing:within:_:)), `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.escapeWhileThePressWaitsForTheKeysStopsItsReads, LandingTakeTests.aScreenReadNotYetStartedNeverRunsAfterEscape), `Tests/AwaazTests/TakeFakes.swift` (MovableAccessibility.reads)

A take that ends, by Escape, an abandon, a failure or a finish, cancels its press read (D46) and its screen read (D6), and each checks for that before its next Accessibility read, and the wait for the keys or the focus to settle (0005 D32) makes no last read once it is cancelled. They used to run to the end and drop their result when the take was gone: a press made while the panel held the keys kept waiting up to two seconds for them to come back and then read the field, the window title and the window's text for a take nobody would paste. A read already inside one Accessibility call still runs to its end, since that call cannot be stopped from outside (ADR 0012 D65); what the end stops is every read after it. A take that pasted has already waited for both reads, since the transcript waits for the press read and shaping for the screen read, so its end finds them done. A take that heard nothing ends without shaping, while its screen read may still run; it ends it too, so one rule covers every end. A read that stops writes "press read stopped, the take is over" or "screen read stopped, the take is over" to the press read notes (0013 D416).

`escapeWhileThePressWaitsForTheKeysStopsItsReads` presses while the panel holds the keys and nothing is focused, so the press read waits in the focus settle, presses Escape, and waits for the read's stop note, which is the last thing the read does; it then expects no focus read and no context read after Escape. `aScreenReadNotYetStartedNeverRunsAfterEscape` presses Escape from the press read's note of its context read, the step just before it starts the screen read, so the cancel is queued on the main actor ahead of the screen read and reaches it before it runs; the screen read's stop note ends the test, and the window's text was never read. No test shows the end of a take that heard nothing stopping its screen read: that read starts on the main actor before the take can end, and once inside its one Accessibility call it runs to its end either way, so the cancel changes nothing a test can see today; it keeps the rule whole for a read made of more than one call.

