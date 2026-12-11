# ADR 0006: Context and app profiles

Status: accepted.

Context: What Awaaz knows about the app in front, its window, selection and field text, and the built-in app profiles. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0006 Dn`, where the comment was.

## Decisions

### D1. Running apps means Dock apps only

Where: `Sources/Awaaz/Pages/Apps/AppCatalog.swift` (AppCatalog.runningApps)

The regular apps open now, the Dock's apps, not agents or helpers.

### D2. Profiles model is read at every take

Where: `Sources/Awaaz/Pages/Apps/ProfilesModel.swift` (ProfilesModel)

The profiles: the built-in five as saved over their defaults, then the person's own, edited on the Apps page. Since the writer stage went (#61) no take reads them; D47 says what still does.

### D3. Adding a listed app returns its profile

Where: `Sources/Awaaz/Pages/Apps/ProfilesModel.swift` (ProfilesModel.add(app:name:))

Gives an app a profile of its own and returns its id. An app a profile already lists by its exact id gets that profile's id back instead, since that profile already decides how it reads. Nil when the store is not open.

### D4. New app profile copies its current profile

Where: `Sources/Awaaz/Pages/Apps/ProfilesModel.swift` (ProfilesModel.newProfile(app:name:from:existing:))

A profile for one app, named after it and reading the way `base`, the profile the app falls under today, reads, so adding it changes nothing until it is edited. Its id is the name in lowercase with hyphens, made unique among `existing`.

### D5. Screen words empty until screen read done

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.screen)

The words in the front window as the take started, which shaping adds to `dictionary` for this take; none until `screenRead` is done.

### D6. Shaping waits for the screen read

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.screenRead)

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

### D24. Bundle id com.tinyspeck.slackmacgap verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Slack, verified from Slack's Manage desktop app configurations help article, 2026-09-24; the prefix catches its other builds.

### D25. Bundle id com.apple.MobileSMS verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Messages, verified locally, 2026-09-22

### D26. Bundle id ru.keepcoder.Telegram verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Telegram for macOS, verified from Telegram 12.10's published Info.plist, 2026-09-24

### D27. Bundle id org.telegram.desktop verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Telegram Desktop from the Mac App Store (Telegram Lite), verified from its Mac App Store listing, 2026-09-24

### D28. Bundle id com.tdesktop.Telegram verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Telegram Desktop downloaded from telegram.org, verified from tdesktop's Telegram/CMakeLists.txt, 2026-09-24

### D29. Bundle id com.readdle.SparkDesktop verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Spark, verified from Spark 3.31.1's published Info.plist, 2026-09-24; the prefix catches the Mac App Store build (com.readdle.SparkDesktop.appstore) and Spark Classic (com.readdle.smartemail-Mac), verified from their listings, 2026-09-24.

### D30. Bundle id com.superhuman.electron verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Superhuman, verified from Superhuman 1041.0.61's published Info.plist, 2026-09-24

### D31. Bundle id com.mimestream.Mimestream verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Mimestream, verified from Mimestream 1.10.8's published Info.plist, 2026-09-24

### D32. Bundle id md.obsidian verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Obsidian, verified from Obsidian 1.13.7's published Info.plist, 2026-09-24

### D33. Bundle id com.lukilabs.lukiapp verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Craft, verified from Craft 3.6.8's published Info.plist, 2026-09-24

### D34. Bundle id net.shinyfrog.bear verified

Where: `Sources/AwaazCore/AppProfile.swift` (AppProfile bundle id list)

Bear, verified from its Mac App Store listing, 2026-09-24

### D35. Class list overlap threshold

Where: `Sources/AwaazCore/BoxPrint.swift` (classOverlap)

How much of two class lists must be shared, of all the classes in either.

### D36. Name likeness rule

Where: `Sources/AwaazCore/BoxPrint.swift` (alike)

Two names are alike when they share their first word and the words they share from the start are at least half of the longer one.

### D37. Built-in profile edit is not deletable

Where: `Tests/AwaazTests/ProfilesModelTests.swift` (ProfilesModelTests)

An edit saved over the built-in Terminal: a delete that went through would drop it and Terminal would read as its default again.

### D38. Prefix-only match allows own profile

Where: `Tests/AwaazTests/ProfilesModelTests.swift` (ProfilesModelTests)

Slack Beta falls under Chat by its prefix only, so it may get a profile of its own.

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

### D47. The Apps page shows no setting that changes nothing

Where: `Sources/Awaaz/Pages/Apps/ProfileEditor.swift` (ProfileEditor.body, ProfileEditor.heading(for:)), `Sources/Awaaz/Pages/Apps/AppProfile+Summary.swift` (AppProfile.summary), `Sources/Awaaz/Pages/Apps/ProfileRow.swift` (ProfileRow.body), `Sources/Awaaz/Pages/Apps/AppsPage.swift` (AppsPage.body, AppsPage.addAppMessage, AppsPage.deleteConfirmation(for:)), `Sources/Awaaz/Pages/Apps/ProfileAppsTable.swift` (ProfileAppsTable.addAppMessage), `script/lint-repo.py` (TEST_ONLY_ALLOWED), `Tests/AwaazE2ETests/AppsTests.swift` (Apps.theEditorShowsNoSettingThatChangesNothing(appearance:)), `Tests/AwaazUITests/FeatureTests.swift` (Features.theEditorHasNoSettingThatChangesNothing(profile:))

A profile's tone, edit level, lists setting and extra instruction were read only by `PromptBuilder` and `WriteRequest` in AwaazWriting, which nothing has called since #61 removed the writer stage on 2026-11-22, so the Apps page offered four controls that changed nothing: the edit level slider with its sample take, Tone, Lists when you count things out, and Extra instruction. The maintainer decided on 2026-12-11 to hide them until a rewriting step exists that uses them, so a person never sees a control that does nothing.

The editor now shows what still has an effect: the profile's apps, under a heading that names the profile ("Apps in Terminal", or "Apps" for Everything else), then the Name row and Delete Profile... for a profile the person added. The apps come first so every profile's editor starts the same way. The profile list shows how many apps each profile covers where it showed the edit level, the help tag and VoiceOver say it in words ("1 app", "No apps yet"), and the delete confirmation no longer says the apps go back to "the default level". The level slider, the sample card and the views and tokens only they used were deleted (ADR 0008 D2 to D4 and ADR 0011 D50, D51 and D197 to D200 with them); git history keeps them for a writer that needs them back.

With those settings hidden, the person's profiles change nothing in a take: `TakeCoordinator` holds `ProfilesModel` and never reads it, and the take's box memory (`BoxesModel`) and the field watch (`FieldWatchEngine`) resolve an app against the built-in `[.terminal]` list, not the saved profiles. The one reader left is Takes, whose menu names a take's profile in Open <name> Profile in Apps and opens it here (`HistoryModel.profile(for:)`), so a profile now only groups apps and names their takes. The page says only that: its subtitle reads Group apps into profiles instead of How dictation reads in each app, and the two app choosers no longer say dictation in the app will read the profile's way (`AppsPage.addAppMessage`, `ProfileAppsTable.addAppMessage`, which the sheet snapshot tests now read instead of a copy of the text). Whether the page should stay at all is the maintainer's call.

The data stays: `AppProfile` keeps `tone`, `rewriteLevel`, `allowsLists` and `prompt`, profiles are stored and copied to a new profile with them as before, and a saved profile keeps its values. `PromptBuilder` and `WriteRequest` stay unwired, listed in the lint's `TEST_ONLY_ALLOWED` as hidden until a writer exists (ADR 0014 D130). A writer that reads them should bring the controls back with it.
