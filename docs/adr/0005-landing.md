# ADR 0005: Landing

Status: accepted.

Context: Where text lands: finding the focused field, pasting, undoing, and watching the field afterwards (AwaazInsert). Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0005 Dn`, where the comment was.

## Decisions

### D1. Dev lab can turn off pasting

Where: `Sources/Awaaz/App/AppState.swift` (AppState.pastesTakes)

Whether takes paste, from the next take: Awaaz Dev's lab turns it off to run beside another dictation app on the same shortcut, where that app pastes and both keep their takes.

### D2. Field watches stop at quit

Where: `Sources/Awaaz/App/AppState.swift` (AppState.quit)

Ends every watch on a pasted field and stops the watcher's thread as the app quits, then lets Don't keep delete the last take.

### D3. Copy is an ordinary clipboard copy

Where: `Sources/Awaaz/App/Clipboard.swift` (Clipboard.copy)

Copies `text` as an ordinary copy, which clipboard managers keep.

### D4. Never hit test over own windows

Where: `Sources/Awaaz/App/OwnWindows.swift` (OwnWindows)

Awaaz's own windows at a point, asked before every Accessibility hit test. The hit test is system wide, and when awaaz's own window is at the point the system answers it inside this process, on the calling thread: off the main thread, where SwiftUI's accessibility then runs main actor code and traps (2026-10-28: Awaaz crashed twice landing a take with the pointer on its own window). So a point one of them covers is never hit tested; there is no box of another app there to find anyway.

### D5. Click-through windows cover nothing

Where: `Sources/Awaaz/App/OwnWindows.swift` (OwnWindows.cover)

Whether a visible awaaz window on this Space that takes the mouse covers `point`, in Accessibility coordinates. A click-through window, the carry ring's, is passed over by the hit test as by a click, so it covers nothing.

### D6. Flip AppKit frames into AX coordinates

Where: `Sources/Awaaz/App/OwnWindows.swift` (OwnWindows.cover(_:frames:primaryHeight:))

Whether any of `frames`, in AppKit screen coordinates (from the bottom left of the primary display), covers `point`, in Accessibility's (from its top left).

### D7. Paste again refocuses the app before Awaaz

Where: `Sources/Awaaz/History/HistoryMissedMarker.swift` (HistoryMissedMarker)

Did not land in the missed color with Paste again beside it, on a take's line in the journal. Paste again gives the focus back to the app before awaaz and pastes the take's text into the field focused there. Its caption, when the text went on the clipboard instead, is `HistoryMissedNote`, under the line.

### D8. Try-it field takes default focus

Where: `Sources/Awaaz/Onboarding/OnboardingTakeStep.swift` (OnboardingTakeStep.body)

The field, not the first button, takes the focus as the window becomes key, so the take has an editable field to land in.

### D9. Password fields get nothing pasted or copied

Where: `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.passwordFieldCaption)

The caption when a take ends in a password field, where nothing is pasted or copied.

### D10. Learned boxes buffer until the store opens

Where: `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel)

The boxes awaaz has learned takes go into, per app, and per site in a browser, kept in the encrypted store. The coordinator records each paste and asks for an app's boxes when nothing has focus; Settings lists them with Forget. Until the store opens, what is learned is kept in memory and written once it does.

### D11. Code editors and terminals never learn a box

Where: `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel.neverLearns)

Code editors, which have many text boxes and no one box a take belongs in.

### D12. Cursor's bundle id is a todesktop id

Where: `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel.codeEditors)

Cursor

### D13. Browsers remember boxes per site

Where: `Sources/AwaazCore/Browsers.swift` (Browsers, Browsers.contains(_:at:)), `Sources/Awaaz/App/Browsers+Running.swift` (Browsers.contains(_:at:), Browsers.contains(_:pid:)), `Sources/Awaaz/Take/Landing.swift` (FrontApp.url), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.memoryKey(for:)), `Sources/AwaazMeetings/CallService.swift` (CallService.runs(in:isBrowser:)), `Tests/AwaazCoreTests/BrowsersTests.swift` (BrowsersTests), `Tests/AwaazTests/LandingTakeTests.swift` (BrowserBoxTests, LandingTakeTests.inAChromiumBrowserOffTheListABoxIsLearnedForTheSite), `Tests/AwaazMeetingsTests/EventMatchTests.swift` (EventMatchTests.aCallInABrowserOffTheListMatchesItsEvent)

Browsers, whose boxes are remembered per site, are the one list in AwaazCore's `Browsers`, which Never mute's note, a meeting's call window read, the calendar match and the call watch read too (ADR 0003 D3, ADR 0017 D25, D27): the Never mute list's browsers, Arc's successor Dia (company.thebrowser.dia) and Chromium (org.chromium.Chromium). A bundle id that starts with one of them counts as its browser, so a browser's helpers (com.google.Chrome.helper.*) and web apps (com.google.Chrome.app.*, com.microsoft.edgemac.app.*, com.apple.Safari.WebApp.*) do too. A browser that is not listed still counts when it is built on Chromium: every Chromium browser ships the loader its installed web apps start from (`app_mode_loader` in its framework's Helpers folder), and Electron apps, which carry the same helpers and crash handler, do not. Read on 2026-12-07 on the owner's Mac: Chrome, Brave, Arc, Dia and an unlisted Chromium browser the owner uses for calls each have it, and Slack and Claude (Electron) do not. So a Chromium fork counts without its bundle id in the repo, and a helper process counts through the outermost app bundle around it. Every caller asks the same question with the app's bundle location: the take with the front app's (`FrontApp.url`), a meeting with its call app's (and the calendar match takes the meeting's answer), the call watch with the app on the microphone's, and the Never mute note with the installed app's. The bundle is read only when the list does not settle it, off the main actor (ADR 0012 D43), and once per bundle: the answer is kept by the bundle's path with its modification date, so dictation, meetings and the watch share one read and an app that is updated in place is read again.

### D14. Terminals and code editors never learn boxes

Where: `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel.neverLearns)

Terminals and code editors never learn a box: a wrong paste costs most there.

### D15. Carry ring never takes clicks or focus

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryOutline)

The ring as a borderless panel above every window, on every Space, that never takes a click or the focus: the click goes through to the box under it.

### D16. Carry ring skips relayout of unchanged box

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryOutline.shown)

The box the ring is around, in AppKit screen coordinates, so an unchanged box is not laid out again.

### D17. Slow apps skip ring refreshes

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryOutline.refresh)

Whether a lookup is still out; a slow app skips refreshes rather than queueing them. A move while one is out is remembered, and the pointer is looked up once more when it returns, so the ring ends on the box the pointer stopped over.

### D18. Ring hit test runs off the main thread

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryOutline.refresh)

Looks up the box under the pointer off the main thread, which keeps the pill and the hotkey however slowly the app under the pointer answers, then moves the ring.

### D19. Carry outline skips Awaaz's own window

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryOutline.refresh)

Awaaz's own window is never hit tested (`OwnWindows`), and has no box to ring.

### D20. Password field delivery refused

Where: `Sources/Awaaz/Take/Delivery.swift` (Delivery.refused)

Neither pasted nor copied, because the focused field is a password field.

### D21. Focus settle before the field is read

Where: `Sources/Awaaz/Take/FocusReturn.swift` (PreviousAppFocus.settle)

How long it then gets to put its focus back before the field is read.

### D22. Pointer read in Quartz event coordinates

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.pointer)

Where the pointer is, in Accessibility coordinates (Quartz event coordinates are theirs: the top left of the primary display).

### D23. Copy Last Take is an ordinary copy

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.copyLastTake)

Puts the newest take's text on the clipboard as an ordinary copy, so clipboard managers keep it, and shows Copied as a pill, or that there is nothing to copy. A take in flight keeps its pill; the copy still happens.

### D24. Failed copy leaves the old clipboard

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.copyLastTake)

The paster put the old clipboard back, so the take is not on it.

### D25. Paste again returns focus then pastes

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.pasteAgain)

Puts a stored take's final text into the field focused now, for a take that did not land: the focus goes back to the app before awaaz, whose window the click brought to the front, then the insertion guard and the paster run as they do for a take, and the paste's receipt is stored with the take so it stops being a miss. Undo Last Take can take it out again. When the focus does not come back, a take is in flight or pasting is off, the text goes on the clipboard instead; a password field gets nothing.

### D26. No copy after a rejected paste

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.pasteAgain)

The paster put the old clipboard back: a copy now would clear it again.

### D27. Landing order with nothing focused

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

Nothing focused, or nothing that takes text: the field under the pointer, then the app's usual box, each only once the app's focus is seen to move into it.

### D28. Receipt names the app at paste time

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

The person may have clicked into another app while holding the key: the receipt names the app the text goes to, which undo and the field watcher check against.

### D29. Rejected paste leaves the old clipboard

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert copy fallback); `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

The paster put the old clipboard back, so the text is not on it.

### D30. Password field takes stay off the clipboard

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert)

Whatever was said into a password field stays off the clipboard too.

### D31. Password fields get nothing pasted or copied

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator landing target)

A password field: nothing is pasted or copied.

### D32. Landed field confirmed by focus in editable

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.land(in:))

Looks for a field in the app in front with nothing focused: the one under the pointer, then the app's usual box. A field counts once the app's focus is seen in an editable element after asking it to move: read at once, again each time the app says its focus changed, and a last time at the deadline, four landing settles after the request, for a web view that moves its focus a few frames later without saying so. It once slept and read the focus up to four times on real time (#39).

### D33. Landing lookups run off the main thread

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.land)

Accessibility answers at the app's pace; the main thread keeps the pill and keys.

### D34. Focused print read off the main thread

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator box memory)

Read off the main thread, as the paste's app answers at its own pace.

### D35. Browser boxes keyed by site

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.memoryKey)

What the app's boxes are remembered under: the app, or in a browser, the app and the site in its front window, so Slack in Arc is not ChatGPT in Arc. A browser page that reports no site is not remembered at all.

### D36. Paused carry resumes when no take runs

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.resumeCarryIfIdle)

Starts a paused carry's clock again once no take is running: the take said over it ended without inserting, so did not join it.

### D37. Takes riding another paste get its receipt

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.markDelivered)

Stores the receipt, and how it landed, on takes that went out with another take's paste or a click's drop, so they stop being misses; a take still running gets them at its own store.

### D38. Drop refuses stale clicks

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.drop)

Pastes a carried take into the field a click at `point` just focused; false while the click was on no text field, left the focus elsewhere, or selected text there, and false when `isCurrent` says a newer click or a new carry came while the click was checked.

### D39. Click on own window drops nothing

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator drop)

A click on awaaz's own window drops nothing, and is never hit tested (`OwnWindows`).

### D40. Latest box description wins

Where: `Sources/AwaazCore/BoxMemory.swift` (BoxMemory.record)

The latest description wins, so a placeholder that changed is kept current.

### D41. Caret bounds trusted within 40 pt of frame

Where: `Sources/AwaazCore/FocusSnapshot.swift` (FocusSnapshot.caretReach)

How far outside the element's frame reported caret bounds may lie and still be believed; some apps report stale or window-relative bounds.

### D42. Password field value is never read

Where: `Sources/AwaazInsert/AccessibilityFieldEditor.swift` (AccessibilityFieldEditor)

A password field's value is the secret itself: never read.

### D43. Describe reports raw facts

Where: `Sources/AwaazInsert/AccessibilityFocusReader.swift` (describe)

What `element` reports about itself, before any judgement.

### D44. Type id check guards unsafeDowncast

Where: `Sources/AwaazInsert/AccessibilityFocusReader.swift` (AccessibilityFocusReader attribute); `Sources/AwaazInsert/AccessibilityFocusReader.swift` (AccessibilityFocusReader.axValue); `Sources/AwaazInsert/AccessibilityFocusReader.swift` (AccessibilityFocusReader.selectedRange); `Sources/AwaazInsert/AccessibilityWatchedField.swift` (AccessibilityWatchedField range); `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder selection)

The type id check above is the invariant the downcast relies on.

### D45. Frame in Accessibility coordinates

Where: `Sources/AwaazInsert/AccessibilityFocusReader.swift` (frame)

The element's position and size, in Accessibility coordinates.

### D46. Caret bounds fall back to the element frame

Where: `Sources/AwaazInsert/AccessibilityFocusReader.swift` (AccessibilityFocusReader.bounds, AccessibilityFocusReader.describe), `Sources/AwaazInsert/FocusReading.swift` (FocusReading.snapshot(locatingCaret:)), `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.theMicrophoneNeverWaitsForTheCaretsPlaceOnScreen)

The bounds of the empty range at `caret`, in Accessibility coordinates. Many text views answer with the insertion point's rectangle; the rest fail and the frame stands in.

Only the pill's exit flight uses that rectangle (D210), so only the reads that aim it ask for it: the read before a paste, a landing's and a drop's. Every caller of `FocusReading.snapshot(locatingCaret:)` says which it is, with no default. The press, the read after the meeting panel gives the keys back, a paste again, an undo and a put back do not ask. They used to, and the press asks on the main thread before the microphone opens: in Safari the answer takes longer the further the caret is into one unbroken text, and Safari goes on working on it after the 0.2 s timeout (D213), so the requests after it wait too. On GitHub's runner (2026-12-26) the read at the press took a median of 113 ms with the caret at the end of 5,000 characters, 371 ms at 10,000 and 1,463 ms at 20,000, and under 6 ms at every size up to 50,000 without that request.

### D47. Field watch observers live on the watcher thread

Where: `Sources/AwaazInsert/AccessibilityWatchSystem.swift` (AccessibilityWatchSystem)

`FieldWatchSystem` over the Accessibility API: the focused element, and one AXObserver per watched app whose run loop source sits on the thread that created this system, which must be the watcher's. It never switches an app's tree on; the focus reader already did at arm time.

### D48. Destroyed elements matched by identity

Where: `Sources/AwaazInsert/AccessibilityWatchSystem.swift` (AccessibilityWatchSystem.notify)

A destroyed element may no longer report its process: match it by identity.

### D49. Unretained observer refcon stays valid

Where: `Sources/AwaazInsert/AccessibilityWatchSystem.swift` (AccessibilityWatchSystem)

The system outlives every observer it registered, so the unretained pointer stays valid.

### D50. Watched field only reads, 0.2 s timeout

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (AccessibilityWatchedField)

`WatchableField` over one AXUIElement held from paste time, every query with the focus reader's 0.2 s messaging timeout. It only reads: it never sets AXEnhancedUserInterface or any other attribute.

### D51. AppKit marked text attribute

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (markedRange)

The marked text range AppKit text views report while an input method composes.

### D52. WebKit and Chromium marked text

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (markedMarkerRange)

WebKit's and Chromium's marked text, as a text marker range.

### D53. Chromium DOM class list

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (classList)

The class names Chromium reports for web content.

### D54. Ancestor depth for class names

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (ancestorDepth)

How many ancestors are checked for a terminal's or code editor's class names.

### D55. Character count falls back to the value length

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (AccessibilityWatchedField.characterCount)

Some elements report a value but no character count.

### D56. Ranged read falls back to cutting the value

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (AccessibilityWatchedField.string)

Without the ranged read, the value is cut down instead; it is under the length cap.

### D57. Only meaningful AX errors throw

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (AccessibilityWatchedField.check)

Throws for a failure that says something: the element is gone, or the app did not answer. An unsupported attribute returns, so the caller can try another way.

### D58. Busy app versus gone process

Where: `Sources/AwaazInsert/AccessibilityWatchedField.swift` (AccessibilityWatchedField.check)

The app is busy, or gone; a process that no longer exists is gone for good.

### D59. Read two UTF-16 units per side

Where: `Sources/AwaazInsert/CaretSurroundings.swift` (reach)

How many UTF-16 units are read on each side: enough for a character outside the basic plane, which takes two.

### D60. Nil surroundings mean plain paste

Where: `Sources/AwaazInsert/CaretSurroundings.swift` (read)

Reads them from `field`. Nil when the field does not say where its caret is or a read fails, so the caller pastes as it would without them.

### D61. Never read an empty range around the caret

Where: `Sources/AwaazInsert/CaretSurroundings.swift` (CaretSurroundings.read)

An empty range is never asked for: some apps fail the read rather than answer "".

### D62. Mouse down point detects drags

Where: `Sources/AwaazInsert/Carrier.swift` (down)

Where the mouse went down, so a mouse-up far from it reads as a drag.

### D63. Carry looks up the paste key per layout

Where: `Sources/AwaazInsert/Carrier.swift` (Carrier)

Looked up once per carry, as the paster does for its own Cmd-V: on Dvorak, Paste is Command with the key that types V, not the ANSI V (2026-11-12).

### D64. Drag distance in points

Where: `Sources/AwaazInsert/Carrier.swift` (dragDistance)

How far the pointer may move between down and up for it to be a click, in points.

### D65. Paste key found like the paster

Where: `Sources/AwaazInsert/Carrier.swift` (pasteKeyCode)

The key that pastes with Command in `layout`, found as the paster finds the key it posts.

### D66. Click retry waits

Where: `Sources/AwaazInsert/Carrier.swift` (retries)

The waits before each look at a click, from the click and then from the last look.

### D67. Click counter for newer clicks

Where: `Sources/AwaazInsert/Carrier.swift` (clicks)

Counts clicks, so a check can tell whether a newer click came while it waited.

### D68. Carry generation guards late attempts

Where: `Sources/AwaazInsert/Carrier.swift` (generation)

Counts carries, so a click's late attempt never lands a take carried after it.

### D69. Field edits in UTF-16 units

Where: `Sources/AwaazInsert/FieldEdit.swift` (FieldEdit)

One contiguous edit to a field's text: `removed` UTF-16 units at `location` replaced by `inserted` units.

### D70. Mark folds and keeps UTF-16 range

Where: `Sources/AwaazInsert/FieldText.swift` (Mark)

One folded, non-whitespace character and the UTF-16 range it came from.

### D71. Field watch engine on one thread, fakeable

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine)

The field watcher's logic, confined to the watcher's thread: reads each paste back, follows the pasted region through edits, and reports what it became once the person is done with it. An element holds a watch for every take pasted into it, the parts of one message dictated in several takes, and they end together, each with its own result. Every read goes through `FieldWatchSystem` and `WatchableField`, so tests drive it with a fake field and a fake clock, one step at a time.

### D72. Fields over 20000 units are never watched

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.lengthCap)

Fields longer than this, in UTF-16 units, are never watched, as the context capture caps the field text it carries.

### D73. Margin of text read around region

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (margin)

How much text on each side of the region is read and kept.

### D74. Lone line break counts as an emptied field

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.blankLength)

A field this short holding only whitespace counts as emptied: an empty ProseMirror or tiptap composer (T3 Code, 2026-10-04) reports a lone line break, never no text.

### D75. Read-back wait without notification

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (readBackWait)

How long the read-back waits for the paste to show up when no value change arrives.

### D76. Idle watch timeout

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (idleTimeout)

How long a watch lasts without an edit while its element has focus.

### D77. Longest watch

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (longest)

The longest a watch lasts, however busy the field.

### D78. Region stable before judging

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (stableFor)

How long the region must be unchanged before a time out judges it.

### D79. Edit is person's only with recent input

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (inputWindow)

An edit counts as the person's only with a key or mouse down this recent.

### D80. Own write window

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (ownWriteWindow)

How long after Awaaz announces a write the field's changes are taken as that write.

### D81. Failed reads limit about two seconds

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (failedReadLimit)

Reads that fail in a row before the watch gives up, about two seconds of polling.

### D82. Web terminals and code editors are never watched

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.unwatchedClasses)

Web class names that mark a terminal or a code editor, which expose only a slice of their text or none of it: xterm.js, Monaco and CodeMirror.

### D83. First four stops carry a result

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (Stop)

Why a watch ended. The first four come with a result.

### D84. Message shared per element

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (message)

Shared by every watch in the same element: the takes of one message.

### D85. Deliver runs on engine thread

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (init)

An engine over the given seams; `deliver` gets each result on the engine's thread.

### D86. Idle lets the poll rest

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (isIdle)

Whether nothing is being read back or watched, so the poll can rest.

### D87. Which pastes are watched and read back

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.begin)

Starts on a paste that just landed at `time`: holds the focused element now and reads it back once the field reports a change, or after half a second. Terminals, code editors, secure fields and another app's element are never watched.

### D88. Next take keeps watches in the focused element

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.takeWillStart)

The next take's hotkey went down: every focused watch gets a last read before that take's paste lands. The watches in the focused element go on, since the take is one more part of the same message; those in any other element end, as do read-backs waiting there.

### D89. Awaaz's own writes move or end regions

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.ownWrite)

Awaaz is about to write into process `pid`'s focused element, or some element when nil. For a moment that field's changes are taken as Awaaz's: one beside a region moves it, as the next take's paste after an earlier one does, and one inside or across it ends it without a result.

### D90. Field watcher polls every 250 ms while watching

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.tick)

The 250 ms poll: finishes read-backs whose wait is over, follows focus and edits in apps that send nothing, and times watches out, an element's all together.

### D91. Element watches time out together

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.timeOut)

Ends an element's watches together: five minutes after the first of them began, or once the element has gone a while without a change and every region in it is quiet. At the limit each ends as its own region stands, so one still changing or being composed has no result.

### D92. New paste joins the element's message

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.completeReadBack)

Earlier takes' watches in the element stay, and this one joins their message. Their own reads take this paste as Awaaz's write: beside a region it moves it, inside one it ends it.

### D93. Refresh reads window only when needed

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (refresh)

Reads the field's length and, when anything may have moved, the window around the region; follows the edit, or ends the watch when the field emptied, went away or lost the region.

### D94. Unmoved length on a poll skips reading

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.refresh)

The app reports its changes; an unmoved length on a poll needs no window read.

### D95. Ambiguous edits resolved from the caret

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.resolve)

Picks where an edit that could sit anywhere in `locations` really was, from the caret: it sits after inserted text and at a deletion. Without a caret, the latest place.

### D96. The person's input after Awaaz's latest write

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (isUserInput)

Whether the person pressed or repeated a key, or pressed the mouse, in the last second and after Awaaz's latest write. Awaaz's own keys never count (ADR 0004 D87), so no slack follows the write: a Cmd+V that lands late under load stays Awaaz's, and a key the person holds through the paste is theirs from its first repeat. A key from before the write explains no change after it, such as the app reformatting the paste.

### D97. End all watches in an element

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (endElement)

Ends the watch and every other watch in its element with the same stop, each with its own result, as when the field emptied on send.

### D98. A watch reports only trusted text

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.end)

Ends the watch, and reports it when `stop` comes with a result and the last-known text can be trusted: not mid-composition, and not older than the person's last keys before the field emptied or went away.

### D99. Worker lives on watcher thread

Where: `Sources/AwaazInsert/FieldWatcher.swift` (Worker)

The parts that live on the watcher thread.

### D100. Poll only while needed

Where: `Sources/AwaazInsert/FieldWatcher.swift` (reschedule)

Runs the poll only while something is read back or watched.

### D101. Watcher worker confined to its thread

Where: `Sources/AwaazInsert/FieldWatcher.swift` (FieldWatcher.Confined)

The worker, set and read only on the watcher thread, which is what makes the unchecked conformance sound.

### D102. Poll interval for silent apps

Where: `Sources/AwaazInsert/FieldWatcher.swift` (pollInterval)

How often the watcher polls apps that send no notifications.

### D103. System made once on watcher thread

Where: `Sources/AwaazInsert/FieldWatcher.swift` (init)

A watcher over the given seams; `system` is called once, on the watcher thread.

### D104. Commands run on watcher thread

Where: `Sources/AwaazInsert/FieldWatcher.swift` (drain)

Runs every queued command, on the watcher thread.

### D105. Watches end on sleep, lock, user switch, quit

Where: `Sources/AwaazInsert/FieldWatcher.swift` (FieldWatcher.observeWorkspace)

Ends watches without a result when the Mac sleeps, its screens sleep or lock, the session switches to another user, or the watched app quits.

### D106. Field window compares spans, not whole fields

Where: `Sources/AwaazInsert/FieldWindow.swift` (FieldWindow)

The last-known text around the watched region: a span of the field, in UTF-16 units, and the field's length when it was read. Comparing it with a fresh read of the same place tells what one edit did without reading the whole field.

### D107. Edit location is ambiguous range

Where: `Sources/AwaazInsert/FieldWindow.swift` (edit)

One edit inside the window, at a location anywhere in `locations` (repeated letters make that ambiguous) removing and inserting the given numbers of units.

### D108. Unresolved loses the region

Where: `Sources/AwaazInsert/FieldWindow.swift` (unresolved)

More than one edit, or one too large to place: the region is lost.

### D109. fieldCount in UTF-16 units

Where: `Sources/AwaazInsert/FieldWindow.swift` (fieldCount)

The field's length in UTF-16 units when the window was read.

### D110. Span wide enough for any edit

Where: `Sources/AwaazInsert/FieldWindow.swift` (span)

The span to read after the field's length became `count`: wide enough to find the window whether an edit moved it, left it, or changed it.

### D111. Window edge edits go through the diff

Where: `Sources/AwaazInsert/FieldWindow.swift` (FieldWindow)

A window that reaches the field's end or start has nothing beyond it there: an edit that seems to be past that edge is at it, and goes through the diff below.

### D112. FocusedElement is raw AX report

Where: `Sources/AwaazInsert/FocusedElement.swift` (FocusedElement)

What the Accessibility API reports about the focused element, before any judgement.

### D113. Frame in AppKit screen coordinates

Where: `Sources/AwaazInsert/FocusedElement.swift` (frame)

The element's frame in AppKit screen coordinates.

### D114. Caret frame in AppKit coordinates

Where: `Sources/AwaazInsert/FocusedElement.swift` (caretFrame)

The insertion point's bounds in AppKit screen coordinates.

### D115. Web area role has no constant

Where: `Sources/AwaazInsert/FocusedElement.swift` (webAreaRole)

Chromium and WebKit content, which has no public role constant.

### D116. Web areas editable by a settable selection

Where: `Sources/AwaazInsert/FocusedElement.swift` (FocusedElement.isEditable)

Editable when the value is settable, the role is a text control, or a web area whose selection is settable (the contenteditable hint). A non-text value is never editable.

### D117. Accessibility to AppKit coordinate flip

Where: `Sources/AwaazInsert/FocusedElement.swift` (FocusedElement.appKitRect)

Converts a rectangle from Accessibility coordinates, whose origin is the top left of the primary display with y growing down, to AppKit screen coordinates, whose origin is its bottom left with y growing up. `primaryHeight` is the primary display's height in points.

### D118. Synthesized shortcuts use the layout's key code

Where: `Sources/AwaazInsert/KeyLayout.swift` (KeyLayout)

A keyboard layout's Unicode key data, asked which virtual key types a character. Apps read a synthesized Cmd+key through the current layout, so on Dvorak Cmd+V is key code 47, not the ANSI V position, 9. The key is looked up with Command held: layouts such as Dvorak - QWERTY Command and the non-Latin ones (Russian, Greek, Hebrew) type a different letter with Command, and that letter is the one the shortcut matches.

### D119. Key code choice for a character

Where: `Sources/AwaazInsert/KeyLayout.swift` (keyCode)

The key code that types `character` with Command held, else with no modifiers; nil when no key of the 128 does. `preferred` wins when it types it too, the lowest code otherwise.

### D120. Layout lookup with dead keys off

Where: `Sources/AwaazInsert/KeyLayout.swift` (character)

What the key types with the given Carbon modifiers (cmdKey and the like), dead keys off.

### D121. Input methods fall back to their ASCII layout

Where: `Sources/AwaazInsert/KeyLayout.swift` (KeyLayout.current)

The layout keys are typed through now. An input method (Japanese, Chinese) has no key data of its own, so it falls back to the ASCII capable layout it types Latin with. Reads the input source state, so main thread only; about 0.03 ms with a full scan.

### D122. Look up layout without selecting it

Where: `Sources/AwaazInsert/KeyLayout.swift` (named)

An installed layout by input source id, such as com.apple.keylayout.Dvorak, without selecting it.

### D123. Nil element for test fields

Where: `Sources/AwaazInsert/LandingFinder.swift` (element)

The element, nil for a test's field.

### D124. Look up to 8 parents for the field

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.parentSteps)

How far up from the element under the pointer a text field is looked for: a web view's hit test lands on a paragraph inside the editor.

### D125. Click on the field checks its frame first

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.click)

Whether a click at `point` that hit `hit` was on the focused field: inside its frame, or on an element within it. The frame comes first: T3 Code's composer hit tests to an element outside its text area below the first line (2026-11-02).

### D126. Front window falls back to main then first

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.frontWindow)

The app's focused window, or its main window, or its first window: an app in front has a focused one, an app behind may only have the others.

### D127. Prefer a standard window over helpers

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.frontWindow)

An app's windows can start with a helper (a web view's), so a standard window first.

### D128. Combo boxes count only when they take text

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.field)

A web view's dropdowns are combo boxes too, with a settable value; Chromium marks an element that takes typed text with an editable ancestor (itself), so only that one counts. A native combo box counts when its value takes text.

### D129. Web pages are searched for fields, not walked

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.textFields)

Every text field in `window`, breadth first, within the walk's bounds. A web page is not walked: it is asked for its text fields in one call, the search VoiceOver's rotor uses, which answers in a millisecond where Gmail's 3,400 elements took seconds to walk. A page that cannot answer is walked like the rest.

### D130. Walk uses a shorter AX timeout

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.textFields)

A shorter timeout than the focus reader's: one stalled element costs the walk little, and the budget is checked again at the next.

### D131. Embedded frames' fields are excluded

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.textFields)

The page's own boxes only: a frame embedded from another site (an ad, a widget) is a page of its own, and its boxes are not this site's.

### D132. Nearest page excludes embedded frames

Where: `Sources/AwaazInsert/LandingFinder.swift` (isInPage)

Whether `element`'s nearest page is `page` itself, not a frame embedded in it.

### D133. Use page's own text field search

Where: `Sources/AwaazInsert/LandingFinder.swift` (searchTextFields)

The text fields of a web page, from its own search; nil when the page cannot search.

### D134. Field search asks for visible only

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinder.searchTextFields)

Only what can be seen: a hidden box never takes a take.

### D135. Paste locations live in memory only

Where: `Sources/AwaazInsert/PasteLocation.swift` (PasteLocation)

A paste proven by reading the field back: the element held from paste time, the range the text really landed in, and a little text on each side. Kept in memory only, for as long as the watch on it runs.

### D136. Context characters per side

Where: `Sources/AwaazInsert/PasteLocation.swift` (contextLength)

How many characters of context are kept on each side.

### D137. Paste range in UTF-16

Where: `Sources/AwaazInsert/PasteLocation.swift` (range)

The pasted text's UTF-16 range in the field.

### D138. Whole value narrowed by watch

Where: `Sources/AwaazInsert/PasteLocation.swift` (value)

The field's whole text at read-back, which the watch narrows to its window.

### D139. Read-back finds paste near anchor

Where: `Sources/AwaazInsert/PasteLocation.swift` (readBack)

Reads `field` back and finds `receipt`'s text in it, within two units of the receipt's anchor or of the caret now. Nil for a secure field, an unreadable one, one over the length cap, or text that is not where it should be.

### D140. Read-back checks length before copying value

Where: `Sources/AwaazInsert/PasteLocation.swift` (PasteLocation.readBack)

The length first, so a long document's value is never copied out.

### D141. Concealed pasteboard items are not restored

Where: `Sources/AwaazInsert/PasteboardContents.swift` (PasteboardContents.restorable)

What goes back on the pasteboard after a paste. Nothing when an item is concealed: put back as a new change, a password manager's secret would outlive its auto-clear. A take awaaz copied is concealed too, but it is no one's secret: the next take's paste wiped it before anyone pressed Cmd+V (2026-11-02). Otherwise everything as it was, images and rich text included, transient markers and all.

### D142. Newline after the caret is not a separator

Where: `Sources/AwaazInsert/PastedText.swift` (PastedText.alreadySeparated)

Whether what follows the caret already stands clear of the pasted text. A new line does not: the caret is at the end of its line, where the next take or typed word follows.

### D143. Rejected pasteboard write restores the previous contents

Where: `Sources/AwaazInsert/Paster.swift` (Paster.write)

Writes `contents`; a rejected write has already cleared the pasteboard, so `previous` is put back before the error is thrown.

### D144. Accessibility tree enabled once per process

Where: `Sources/AwaazInsert/SeenProcesses.swift` (SeenProcesses)

The processes whose accessibility tree has already been switched on, so it happens once each.

### D145. A refused undo is not retried with Delete

Where: `Sources/AwaazInsert/Undoer.swift` (Undoer)

A failed write is not retried with Delete: the app may still apply it late.

### D146. Invalid means element gone

Where: `Sources/AwaazInsert/WatchableField.swift` (invalid)

The element is gone: destroyed, or its app quit.

### D147. Failed read may succeed next

Where: `Sources/AwaazInsert/WatchableField.swift` (failed)

The app did not answer in time or refused; the next read may work.

### D148. WatchableField contract

Where: `Sources/AwaazInsert/WatchableField.swift` (WatchableField)

One text element held from paste time, as the field watcher reads it. Offsets are UTF-16 units. The real one wraps an AXUIElement with the 0.2 s messaging timeout; tests use a fake. Used only on the watcher's thread.

### D149. Selection nil when unknown

Where: `Sources/AwaazInsert/WatchableField.swift` (selection)

The selected range, or the caret as an empty range; nil when the element does not say.

### D150. Field can turn secure

Where: `Sources/AwaazInsert/WatchableField.swift` (isSecure)

Whether the element is a password field now; a field can turn into one.

### D151. Composition only where reported

Where: `Sources/AwaazInsert/WatchableField.swift` (isComposing)

Whether an input method is composing text in the element, where the app reports it.

### D152. Class names reveal terminals in web apps

Where: `Sources/AwaazInsert/WatchableField.swift` (classNames)

The web class names on the element and its nearest ancestors, which give away terminals and code editors inside Electron and browser apps; empty for native elements.

### D153. FieldWatchSystem seam

Where: `Sources/AwaazInsert/WatchableField.swift` (FieldWatchSystem)

The Accessibility surface beyond one element: the focus, and notifications. The real one is `AccessibilityWatchSystem`; tests use a fake. Used only on the watcher's thread.

### D154. Observe nests and may refuse

Where: `Sources/AwaazInsert/WatchableField.swift` (observe)

Starts delivering the element's and its app's notifications to `handler`; false when the app refused them, and the watch polls instead. Calls nest: each needs an `unobserve`.

### D155. InputClock seam

Where: `Sources/AwaazInsert/WatchableField.swift` (InputClock)

The clock and input history the watcher judges by, which follows the person's keys while the watcher asks. The real one reads the uptime clock, the mouse from CGEventSource, and the person's keys from the hotkey tap through `PersonKeys`; tests use a fake.

### D156. now on a monotonic clock

Where: `Sources/AwaazInsert/WatchableField.swift` (now)

Seconds on a monotonic clock.

### D157. Time of the person's latest input

Where: `Sources/AwaazInsert/WatchableField.swift` (lastInput)

When the person last pressed or repeated a key, or pressed the mouse, whichever was later, on the clock of `now`. Awaaz never clicks, so every mouse down in the session is the person's.

### D158. Person's key down counter only increases

Where: `Sources/AwaazInsert/WatchableField.swift` (keyDownCount)

How many key downs the person has made, autorepeats in and Awaaz's own keys out, a counter that only moves forward. A held Delete that clears the field counts each repeat, so its last read is stale; Awaaz's next Cmd+V does not count.

### D159. How edits move or lose the watched region

Where: `Sources/AwaazInsert/WatchedRegion.swift` (WatchedRegion)

Where the pasted text sits in its field, followed through edits: an edit before it shifts it, one inside it counts, one straddling an edge loses it. Typing right against an edge is outside unless a deletion inside reached that edge first, as when the last word is deleted and typed again.

### D160. Replaced whole is target Undo

Where: `Sources/AwaazInsert/WatchedRegion.swift` (replacedWhole)

The unedited region was replaced or removed in one edit, as the target app's own Undo does to a paste.

### D161. Region range in UTF-16

Where: `Sources/AwaazInsert/WatchedRegion.swift` (range)

The region's UTF-16 range in the field.

### D162. Open at start after deletion

Where: `Sources/AwaazInsert/WatchedRegion.swift` (isOpenAtStart)

Whether a deletion inside reached the start, so typing there next is inside.

### D163. Open at end after deletion

Where: `Sources/AwaazInsert/WatchedRegion.swift` (isOpenAtEnd)

Whether a deletion inside reached the end, or typing continued there after one.

### D164. Awaaz's own text against an edge stays outside

Where: `Sources/AwaazInsert/WatchedRegion.swift` (WatchedRegion.apply)

Follows one edit. With `own`, the edit is Awaaz's: text it inserts right against an edge is the next take's paste beside the region, never part of it, even where the person's typing there would be.

### D165. Carry ends on layout's paste key

Where: `Tests/AwaazInsertTests/CarryKeysTests.swift` (CarryKeysTests)

The keys that end a carry: Escape, and Command with the key that pastes in the layout in use, as a paste by hand.

### D166. Only plain Command V ends a carry

Where: `Tests/AwaazInsertTests/CarryKeysTests.swift` (CarryKeysTests.otherKeysDoNot)

V alone types a letter, and Command Shift V pastes and matches style in some apps but not all; only a plain Command V is read as a paste.

### D167. Paste key follows keyboard layout

Where: `Tests/AwaazInsertTests/CarryKeysTests.swift` (CarryKeysTests.thePasteKeyFollowsTheLayout)

On Dvorak, Paste is Command with the key that types V, 47, and Command with 9 is Command K; Dvorak - QWERTY Command keeps Paste on 9.

### D168. Input clock moves only when the test moves it

Where: `Tests/AwaazInsertTests/FakeField.swift` (FakeInputClock)

A clock the test moves, over a real `PersonKeys` that each press records into as the person's, with the time of the last mouse down. The watcher's read-back deadline is on it too, so a test advances past the half second instead of sleeping it.

### D169. Smart space shifts paste end by one

Where: `Tests/AwaazInsertTests/FieldTextTests.swift` (FieldTextTests locate cases)

A smart space the app added before the paste moves its end by one.

### D170. Chromium no-break spaces and curly quotes

Where: `Tests/AwaazInsertTests/FieldTextTests.swift` (FieldTextTests locate cases)

Chromium's no-break spaces and curly quotes.

### D171. En dash and ellipsis match ASCII

Where: `Tests/AwaazInsertTests/FieldTextTests.swift` (FieldTextTests locate cases)

An en dash for a hyphen, an ellipsis for three periods.

### D172. Chromium emoji as replacement character

Where: `Tests/AwaazInsertTests/FieldTextTests.swift` (FieldTextTests locate cases)

An emoji Chromium reports as an object replacement character.

### D173. First change can precede the paste

Where: `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (FieldWatchEngineTests)

The app reports a first change before the paste itself lands.

### D174. Tiptap composer empty leaves line break

Where: `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (FieldWatchEngineTests.aComposerLeftWithALineBreakCountsAsEmptied)

T3 Code's tiptap composer: emptied on send, it still reports a lone line break.

### D175. Same-length edits seen only by window read

Where: `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (FieldWatchEngineTests)

Same length: only the window read sees it.

### D176. A key held from before the paste explains no change after it

Where: `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (FieldWatchEngineTests)

The person's key went down just before the paste and repeats nothing after it, as a held modifier or a key with repeat off does: the app reformatting the paste is other software's.

### D177. Edit with focus elsewhere not extended

Where: `Tests/AwaazInsertTests/FieldWatchEngineTests.swift` (FieldWatchEngineTests)

An edit while focus is elsewhere does not extend the watch, but is not judged mid-word.

### D178. Next take in same field keeps watch

Where: `Tests/AwaazInsertTests/FieldWatcherTests.swift` (FieldWatcherTests)

The next take's hotkey in the same field leaves the watch going; the send ends it.

### D179. Dvorak QWERTY Command keeps shortcut on 9

Where: `Tests/AwaazInsertTests/KeyLayoutTests.swift` (KeyLayoutTests.dvorakQwertyCommandKeepsTheQwertyShortcut)

Dvorak - QWERTY Command types Dvorak but switches to QWERTY while Command is held, so the shortcut stays on 9 though plain V is on 47.

### D180. Non-Latin layouts find V with Command

Where: `Tests/AwaazInsertTests/KeyLayoutTests.swift` (KeyLayoutTests.nonLatinLayoutsFindVWithCommand)

No key types a plain v on Russian, Greek or Hebrew; with Command they type Latin.

### D181. Edits before the paste prove nothing

Where: `Tests/AwaazInsertTests/UndoPolicyTests.swift` (UndoPolicyTests cases)

Typed or deleted before it: the offset moved, so nothing is proven.

### D182. Browser reads trailing space as no-break

Where: `Tests/AwaazInsertTests/UndoPolicyTests.swift` (UndoPolicyTests cases)

A browser reads a trailing space back as a no-break space; only that way round.

### D183. Take elsewhere ends field watches

Where: `Tests/AwaazInsertTests/WatchHarness.swift` (takeStartsElsewhere)

The next take's hotkey goes down with another element focused, which ends every watch in this field.

### D184. System hit test made in one place

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (theSystemHitTestIsMadeOnce)

The system hit test is made in one place, which says why it must never run over awaaz's own windows off the main thread.

### D185. Smart landing with nothing focused

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests)

Smart landing: with nothing focused at release, a take lands under the pointer, in the app's usual box, or waits for a click; a password field gets nothing.

### D186. Receipt names app in front at paste

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.theReceiptNamesTheAppInFrontAtThePaste)

The key went down with Notes in front and came up in another app's field: the receipt is that app's, or undo refuses in the app that holds the text.

### D187. Pointer read once on main thread

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.thePointerIsReadOnceAndLookedUpThere)

The field is looked up at the one point read on the main thread, the point the own window check was asked about.

### D188. Never hit test own window

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aPointerOnAwaazsOwnWindowIsNeverHitTested)

Over awaaz's own window the hit test would be answered in this process, off the main thread, and trap (2026-10-28): it is never made, and the take carries on as if nothing were under the pointer.

### D189. Rejected copy fails the take

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aRejectedCopyEndsTheTakeOnAFailure)

With nothing focused, a copy the pasteboard refused ends the take on a failure, with what was copied before put back: no pill says Cmd-V for text that is not there, and nothing is carried to a click.

### D190. Click off fields drops nothing

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aCheckOvertakenByANewerClickDoesNotPaste)

A click on a title bar or plain text brings back an earlier focus; nothing drops there.

### D191. Drop waits for Electron's late focus

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aClickWhoseFocusArrivesLateStillDrops)

Electron moves the focus a moment after the click: the drop waits for it rather than looking once and giving up.

### D192. Second click while checking is kept

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aClickWhileTheLastIsCheckedIsKept)

A second click while the first is still being checked is the one a person makes when the first seemed to do nothing; it is kept, not thrown away.

### D193. Hand paste ends the carry

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aPasteByHandEndsTheCarry)

The words are on the clipboard while carried: a paste by hand ends the carry, so a later click cannot paste them a second time.

### D194. Card stands aside except on Done

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.theCardStandsAsideAndItsDoneEndsTheCarry)

The real card window, off every screen with a pointer the test moves, while a take is carried: on the card it stands aside and lets clicks through, on Done it takes them, and a click on Done, sent to the window as AppKit would, ends the carry with the words kept.

### D195. Newer click overrides pending check

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aCheckOvertakenByANewerClickDoesNotPaste)

A click into a box, then one on a title bar while the first is still being checked: the second is the person's last word, so the first must not paste when its check comes back yes.

### D196. Replaced carry's check never pastes

Where: `Tests/AwaazTests/LandingTakeTests.swift` (LandingTakeTests.aCheckFromAReplacedCarryDoesNotPaste)

A take said while a click is still being checked replaces the carry with both takes' words; the old check coming back yes must not paste the old words alone, nor end the new carry.

### D197. Browser boxes remembered per site

Where: `Tests/AwaazTests/LandingTakeTests.swift` (BrowserBoxTests)

Boxes in a browser are remembered per site, so Slack in Arc is not ChatGPT in Arc.

### D198. Remembered boxes in encrypted store

Where: `Tests/AwaazTests/LandingTakeTests.swift` (BoxStorageTests)

Remembered boxes live in the encrypted store, and an earlier build's plain preferences move into it once and are cleared.

### D199. Rejected Paste again copies nothing

Where: `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.aRejectedPasteAgainSaysItFailedAndCopiesNothing)

A paste the pasteboard refused leaves what was on it, put back by the paster, alone: no copy clears it again and nothing says the text was copied.

### D200. Refused copy keeps earlier clipboard

Where: `Tests/AwaazTests/MissedTakeTests.swift` (aRejectedPasteAgainCopySaysItFailed)

Without the focus back, a copy the pasteboard refused says so and leaves what was copied before on the clipboard.

### D201. Copy Last Take goes through paster

Where: `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.copyLastTakeCopiesAndARefusedOneSaysSo)

Copy Last Take is an ordinary copy, through the paster, so a refused one puts back what was copied before and says it could not copy instead of Copied.

### D202. Rejected paste ends take on failure

Where: `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests.aRejectedPasteEndsTheTakeOnAFailure)

A take whose paste the pasteboard refused ends on a failure, not on Copied: the clipboard holds what it held before, not the take.

### D203. Hotkey press during focus return

Where: `Tests/AwaazTests/MissedTakeTests.swift` (meanwhile)

Runs while the focus is on its way back, as a hotkey press in that wait would.

### D204. Full pasteboard clears then refuses

Where: `Tests/AwaazTests/TakeFakes.swift` (rejectNextWrite)

Refuses the next write as a full pasteboard does, clearing it first.

### D205. Clicks that leave earlier focus

Where: `Tests/AwaazTests/TakeFakes.swift` (clickInField)

Whether a click lands in the text field it focused; false for a click on a title bar or plain text that leaves an earlier focus where it was.

### D206. A box is trusted only after several pastes

Where: `Sources/AwaazCore/BoxMemory.swift` (BoxMemory)

A box is trusted once it has `trustedAfter` pastes, so one stray paste into a search field teaches nothing.

### D207. A named likeness beats shared classes

Where: `Sources/AwaazCore/BoxPrint.swift` (BoxPrint.closest(in:))

a box named alike wins over one that only shares its classes, so a search field styled like the composer is not taken for it. Nil when none is alike, or when two are alike at the best likeness.

### D208. Box match survives changing names and focus classes

Where: `Sources/AwaazCore/BoxPrint.swift` (BoxPrint.likeness(to:))

A name that changes with the page, such as Slack's "Message #accounts" and "Message #general", still matches on the part that stays; a name that changes outright, such as T3 Code's suggested next prompt in the placeholder (2026-11-09), leaves the classes to decide. Classes an editor adds while it has focus (Tiptap's ProseMirror-focused) do not stop a match.

### D209. Web boxes by DOM id, native by placeholder

Where: `Sources/AwaazCore/BoxPrint.swift` (BoxPrint)

A box in a web view usually has a DOM id or classes; a native one a placeholder or description.

### D210. Insertion point falls back a quarter in

Where: `Sources/AwaazCore/FocusSnapshot.swift` (FocusSnapshot.insertionPoint)

Where inserted text lands on screen: the caret when the element reports bounds for it that sit within reach of its frame, otherwise a quarter of the way in from the frame's left edge, at its vertical centre. Nil when the element reports neither.

### D211. Receipt pid proves the watched field's app

Where: `Sources/AwaazCore/Receipt.swift` (Receipt.pid)

so a watch on the field can prove it holds the same app's element. Nil in receipts stored before it was recorded.

### D212. Field editor queries use 0.2 s timeout

Where: `Sources/AwaazInsert/AccessibilityFieldEditor.swift` (AccessibilityFieldEditor)

every query with the focus reader's 0.2 s messaging timeout. Only the first read looks the focused element up; the undo then selects, watches and deletes in that element, which it carries with its owner (D254).

### D213. Focus reader timeout, AXManualAccessibility for Electron

Where: `Sources/AwaazInsert/AccessibilityFocusReader.swift` (AccessibilityFocusReader)

Every query carries a 0.2 s messaging timeout so a stalled app cannot block the take. `AXTimeoutTests` fails on an application or system-wide element in AwaazInsert or AwaazContext whose first use is not setting it, unconditionally and in the same scope, and on a timeout longer than 0.5 s, given as a literal or as a `messagingTimeout` or `walkTimeout` bound. The first time a process is seen its AXManualAccessibility attribute is set, which switches on the tree in Electron and Chromium apps; other apps ignore the attribute.

### D214. Caret surroundings read just before paste

Where: `Sources/AwaazInsert/CaretSurroundings.swift` (CaretSurroundings)

read just before the paste so the text can be spaced to fit where it lands.

### D215. Attempt checks isCurrent right before paste

Where: `Sources/AwaazInsert/Carrier.swift` (Carrier.start)

after each click, over `retries(settle:)`, `attempt` tries the paste at the click's point and returns whether it landed, which ends the carry. `attempt` must ask its `isCurrent` after its last wait and paste only when it is still true: a newer click, or a carry that replaced this one, makes it false, and nothing awaited may run between that answer and the paste. `missed` hears a click that never landed; `ended` hears the carry end without a drop.

### D216. Click retries cover 0.6 s at 80 ms

Where: `Sources/AwaazInsert/Carrier.swift` (Carrier.retries(settle:))

which at the app's 80 ms covers about 0.6 s after the click.

### D217. Carried clicks latest kept, rechecked later

Where: `Sources/AwaazInsert/Carrier.swift` (Carrier)

the click's field gets the paste. Escape, a paste by hand, `duration` running out, `finish` (the card's Done) or `cancel` (a new take) ends it with the text still on the clipboard. One take is carried at a time; a new carry ends the last. Clicks are checked one at a time, the latest kept: a click made while the last is still being checked replaces it rather than being thrown away. Each click is looked at again over `retries` after it, since an app can move the focus well after the click that asked for it (Electron, a web view, an app the click brought forward). A click that never lands is a miss: the clock starts again and `missed` hears it.

### D218. Carrier only listens, Quartz click points

Where: `Sources/AwaazInsert/Carrier.swift` (CarryEvents)

A global monitor only listens: the click still reaches the app, and the keys still do what they do there. A click is reported with where it was let go, in Quartz coordinates; a drag is no click.

### D219. Ellipsis marks share one range

Where: `Sources/AwaazInsert/FieldText.swift` (FieldText.marks)

The folded characters of `text`, whitespace dropped. An ellipsis gives three periods that share its range.

### D220. U+FFFC is Chromium embedded object stand-in

Where: `Sources/AwaazInsert/FieldText.swift` (FieldText.objectReplacement)

Chromium's stand-in for an embedded object: a mention, an emoji, an image.

### D221. Object replacement matches any pasted character

Where: `Sources/AwaazInsert/FieldText.swift` (FieldText.locate)

An object replacement character in the field matches any one pasted character, since Chromium writes it for an emoji. Leading and trailing whitespace in `pasted` is part of the range where the field has whitespace there too. Nil when nothing matches, or when two different ranges match equally well.

### D222. Which stand-ins the read-back folds

Where: `Sources/AwaazInsert/FieldText.swift` (FieldText.normalized)

no-break and other fixed-width spaces become a space, dash variants a hyphen, curly quotes straight ones and the ellipsis three periods. The object replacement character, which stands in for a mention or an emoji, stays as it is.

### D223. Read-back anchor slack in UTF-16 units

Where: `Sources/AwaazInsert/FieldText.swift` (FieldText.anchorSlack)

How far from the anchor the read-back accepts the pasted text's end, in UTF-16 units.

### D224. Read-back folds stand-ins, counts UTF-16

Where: `Sources/AwaazInsert/FieldText.swift` (FieldText)

whitespace ignored, and the stand-ins Chromium and typographic apps put in place of plain characters folded back. Offsets are UTF-16 units, as Accessibility counts them.

### D225. Read-back can differ from receipt text

Where: `Sources/AwaazInsert/FieldWatchResult.swift` (FieldWatchResult.pasted)

It can differ from the receipt's text in whitespace the app added and in the stand-ins `FieldText.normalized` folds.

### D226. Watch result holds only region, in memory

Where: `Sources/AwaazInsert/FieldWatchResult.swift` (FieldWatchResult)

It carries the region's text before and after, and nothing else from the field; it lives in memory only.

### D227. Paster and undoer report own writes

Where: `Sources/AwaazInsert/FieldWatcher.swift` (FieldWatcher.awaazWillWrite)

The paster and the undoer call it when given the watcher.

### D228. Next press ends watches outside focus

Where: `Sources/AwaazInsert/FieldWatcher.swift` (FieldWatcher.takeWillStart)

before that take's paste lands, the watches in the focused element read their regions once more and go on, and every other watch ends with what its region holds now.

### D229. Watch only if read-back finds the text

Where: `Sources/AwaazInsert/FieldWatcher.swift` (FieldWatcher.watch)

The element focused now is held, read back once the paste shows, and watched only if the text is found where it should be.

### D230. Field watcher runs on its own thread

Where: `Sources/AwaazInsert/FieldWatcher.swift` (FieldWatcher)

Everything runs on its own thread and run loop, like the hotkey tap: one Accessibility call can block for 0.2 s and the main thread never makes one. Calls from the app only queue a command and return. A watch per paste: a message dictated in several takes has one for each take in its element, and they end together when it is sent.

### D231. Secure fields get no clipboard copy

Where: `Sources/AwaazInsert/InsertionDecision.swift` (InsertionDecision.refuse)

and a copy of what was said into it would sit where every clipboard reader could see it.

### D232. Paste follows focus at release

Where: `Sources/AwaazInsert/InsertionPolicy.swift` (InsertionPolicy.decide)

clicking into another field while holding the key is how a person picks where the text lands (2026-10-04). Until then the text went only into the app and kind of element focused at the press, and anywhere else onto the clipboard. A secure element gets nothing, not even a clipboard copy.

### D233. Letter shortcuts follow the current layout

Where: `Sources/AwaazInsert/KeyStroke.swift` (KeyStroke)

A letter shortcut also names its letter, and is posted on whichever key types that letter in the current layout; the key code is then the US position, used when the layout has none.

### D234. Boxes remembered by host in browsers

Where: `Sources/AwaazInsert/LandingFinder.swift` (AccessibilityLandingFinder.site)

what boxes are remembered by there, since one browser shows every site. Nil when it reports none.

### D235. Carried ring drawn around the box frame

Where: `Sources/AwaazInsert/LandingFinder.swift` (AccessibilityLandingFinder.ringFrame)

what a carried take's ring is drawn around. Nil for no box, a password box, or one with no frame.

### D236. Hit test over own windows traps SwiftUI

Where: `Sources/AwaazInsert/LandingFinder.swift` (AccessibilityLandingFinder.element(at:))

Never at a point one of this process's own windows covers, off the main thread: the system answers that hit test in this process, on the calling thread, and the window's SwiftUI accessibility traps there. The app checks first (`OwnWindows`).

### D237. System-wide hit test, Electron menu bar

Where: `Sources/AwaazInsert/LandingFinder.swift` (AccessibilityLandingFinder.field(at:))

The hit test is system wide, so it answers with what is visible there: a window of another app over the point finds nothing. Electron answers an app-level hit test with its menu bar, so the app's own element cannot be asked.

### D238. Window walk bounded in depth, size, time

Where: `Sources/AwaazInsert/LandingFinder.swift` (AccessibilityLandingFinder)

every query with the focus reader's 0.2 s messaging timeout. The walk of a window is bounded in depth, size and time, so a huge web page costs at most `walkBudget`.

### D239. Carried take drops only on fresh focus

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinding.clickFocusedField)

a carried take drops only then, never into a field that kept its focus from before, and never over a selection the click or a drag made.

### D240. Focus moves are read back after asking

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingFinding.focus)

Whether the focus moved is read afterwards, as for any paste.

### D241. Minimum landing box size in points

Where: `Sources/AwaazInsert/LandingFinder.swift` (LandingField.smallest)

a page can hide a box that size or smaller under the pointer, and no one dictates into a box they cannot see.

### D242. Own writes not taken as person edits

Where: `Sources/AwaazInsert/OwnWriteObserving.swift` (OwnWriteObserving)

so a watch on that field does not take the write for the person's own edit: the paster calls it before each Cmd+V, the undoer before it deletes. The field watcher is the real one.

### D243. Takes end in a space, fit to caret

Where: `Sources/AwaazInsert/PastedText.swift` (PastedText.of)

so the next take or the next typed word starts clear of it (2026-10-05). A rewrite replaces a selection exactly, and text already ending in whitespace, such as a spoken new line, gets nothing. `around` fits the text to where it lands, when the field could be read: a space goes in front when the caret sits right after a word or closing punctuation, so a take said after typing does not run into it, and the space after is left out when a space or closing punctuation already follows. With nil the text is spaced as described above.

### D244. Copy failure restores previous contents

Where: `Sources/AwaazInsert/Paster.swift` (Paster.copyAsText)

If the pasteboard refuses it, the previous contents go back, or nothing if they were concealed, and the error is thrown.

### D245. Left takes are transient and concealed

Where: `Sources/AwaazInsert/Paster.swift` (Paster.copy)

marked transient and concealed so clipboard managers skip it, and as a take so a later paste puts it back. Nothing is restored afterwards. If the pasteboard refuses the text, the previous contents go back, or nothing if they were concealed, and the error is thrown.

### D246. Paste context re-read at paste time

Where: `Sources/AwaazInsert/Paster.swift` (Paster.paste)

The context supplies the app and the caret the receipt records; pass it with the focus re-read at paste time. If the key stroke fails the text stays on the pasteboard and the error is thrown. What comes back afterwards is the previous contents, or nothing if they were concealed.

### D247. Pasteboard restored, or cleared if concealed

Where: `Sources/AwaazInsert/Paster.swift` (Paster, Paster.Owed, Paster.contentsToRestore)

the pasteboard holds the text for the duration of a Cmd+V and gets its previous contents back a moment later, or is left cleared when the previous contents were concealed. A take pasted while the one before it still waits to give the contents back (a quarter of a second) finds only that take's text there, so it takes over what is owed and gives it back itself; it used to find a concealed text and leave the pasteboard cleared, losing what the person had copied. Anything the person copies in between is what comes back instead.

### D248. Layout read at each key post

Where: `Sources/AwaazInsert/SystemKeyEvents.swift` (SystemKeyEvents)

A letter shortcut goes on the key that types its letter in the current layout, read at each post. The input source state is read on the main thread only, so posting is main actor in the type: the compiler, not a run time check, keeps every post where the layout can be read.

### D249. Same end offset proves text unchanged

Where: `Sources/AwaazInsert/UndoPolicy.swift` (UndoPolicy.range)

Where the caret is now does not change the answer: if it has not moved the text ends at it, and if it has, typing after the text leaves it at the same offset while anything typed or deleted before it moves it, so the same offset is the proof that the text before it is unchanged. A moved text is never looked for elsewhere. A pasted space read back as a no-break space still matches: browsers' editable fields keep a trailing space that way, and every take ends in one.

### D250. Undo selects range, deletes, Delete fallback

Where: `Sources/AwaazInsert/Undoer.swift` (Undoer)

selects exactly the pasted range, waits until the field shows that selection and checks again that focus has not moved (D253), then deletes it by setting the selected text to nothing, or with one Delete key stroke where that attribute is not settable or the field is web content (D253). Any failed check touches nothing.

### D251. An element's changes heard on the main run loop

Where: `Sources/AwaazInsert/ElementChanges.swift` (ElementChanges)

One element's postings of the notifications it is asked for: an app's focused-element changes for a landing, a field's selection changes for an undo (D253), and an app's focused window, focused element and title changes for a call's tab (ADR 0017 D39). The observer is added before the focus request or the first read, so a change that comes before the wait starts is kept. It is added where the caller runs it: for a landing or an undo inside the caller's request, so off the main thread for another app (D254); for a call's tab on the main actor, as before. Its run loop source then joins the main run loop, where the callback only wakes the stream and asks the app nothing. The callback holds its sink unretained: the watch keeps the sink, and the stream's end keeps the watch until its source has left the main run loop, on the main actor; the callback runs only on that run loop, so none comes after. Only then is the notification removed, again off the main thread for another app, so the observer is never used on two threads at once.

### D252. Carry ring follows pointer events

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryOutline.moves)

The ring looks up the box under the pointer when the pointer moves, drags or scrolls, from global and local event monitors, so nothing runs while the pointer is still (it was a 100 ms timer). A window that moves or a page that scrolls itself under a still pointer leaves the ring where it was until the pointer next moves.

### D253. Delete only a selection the field shows; web content with the Delete key

Where: `Sources/AwaazInsert/Undoer.swift` (Undoer.undo); `Sources/AwaazInsert/Undoer.swift` (Undoer.shows); `Sources/AwaazInsert/Undoer.swift` (Undoer.stillSelects); `Sources/AwaazInsert/FieldElement.swift` (FieldElement); `Sources/AwaazInsert/AccessibilityFieldEditor.swift` (AccessibilityFieldEditor.selections); `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.undoLastTake); `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.putBack)

A settable selected text does not mean the write lands. Chromium reports it settable and answers success to the write without deleting anything: on 2026-11-24 an undo in T3 Code's composer, an Electron text area, left the take selected and logged it as undone (issue #75). So a field that is a web page or sits in one (an AXWebArea at or above it, as in browsers, Electron apps and web views) deletes its confirmed selection with one Delete key stroke, as a person would, and never tries the write. Each undo still makes one deletion attempt, so D145 holds: no write is followed by a Delete. Native fields keep the write, which AppKit applies at once.

A select that answers success has not always landed. Chromium returns success to the selected range write at once and forwards it to the renderer later, without an acknowledgement, while key strokes travel a separate input queue. A Delete posted at once can land before the selection: with the caret after the take's trailing text, it removes that text's last character, then the take is selected and undo reports success. So after the select the undo reads the focused element's selected range back, and deletes only when it is exactly the pasted range. If it is not yet, it waits for that element's selected text changed notifications, heard on the main run loop by an observer added before the first read so no change between them is lost (D251), and reads again at each one, off the main thread for another app (D254). One deadline of 500 ms on the injected clock ends the wait and refuses the undo, touching nothing, and an element that cannot be watched is refused at once unless the first read already matches. Every deletion path waits this way, the write and both Delete paths, since each acts on whatever the selection is when it arrives. The deadline is a guess, not a measurement: it is far longer than one trip to a renderer and short enough that a refused undo still answers the press. Undo is a single press, so the wait is not idle work.

The wait watches one element, but the Delete key goes to whatever has focus when it is posted, and the write to whatever is focused when it is made. Focus can move while the wait runs: an undo started in one field, moved to another, then the first reported the take selected, and the Delete went into the second as a success. So right before deleting, the undo reads the focused field again and deletes only when it is the same element it started on (CFEqual on the two AXUIElements, carried in FieldElement), UndoPolicy still decides to delete the same range, and the field's selected range is exactly that range. A field whose element cannot be named fails this check. Anything else refuses and touches nothing. FieldElement is unchecked Sendable: an AXUIElement is safe to use from any thread, and FieldElement only compares it.

The wait also suspends the press that asked for the undo, and a take or another undo can start in that time, as can the reads off the main thread (D254). Each undo, each put back from a fix notice, and each undo from a fix notice that asks whether its word can be put back, keeps a token from before it awaits; a take's start replaces it, and so does a newer undo, except that a fix notice keeps the key while its own step runs (ADR 0009 D33). The outcome is shown only while the token is still its own, so a late refusal never covers the pill of the take that came after it. A put back whose deletion went through still pastes the word back, so the text is whole; only its pill is dropped. It pastes only while the field it deleted from still has the focus in the app in front; if the focus moved, the word is left on the clipboard and the pill says so (D254).

### D254. Other apps asked off the main thread, Awaaz on it

Where: `Sources/AwaazInsert/AccessibilityRequests.swift` (AccessibilityRequests); `Sources/AwaazCore/AccessibilityStart.swift` (AccessibilityStart.focusedApp); `Sources/AwaazInsert/FieldElement.swift` (FieldElement.pid); `Sources/AwaazInsert/FieldEditing.swift` (FieldEditing.focusedField(for:)); `Sources/AwaazInsert/Undoer.swift` (Undoer.ask); `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.insert, TakeCoordinator.readTarget); `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.putBackShowing)

An app answers each Accessibility request at its own pace, up to the 0.2 s messaging timeout (D213), and a paste or an undo makes a dozen: one that stopped answering held the main thread, the pill and the keys for up to that long per request (issue #4). So each request a paste, a landing, a drop, a paste again, an undo or a put back makes to another app runs off the main thread, on a Dispatch queue through `Blocking.run` rather than a thread of the Swift pool (ADR 0012 D65), and the main actor awaits it. A request to Awaaz's own elements stays on the main actor: the system answers it in this process, on the calling thread, where its SwiftUI traps off the main thread (D236). A caller that cannot name the app keeps the main actor too, as before. So each caller names the app it asks: a paste, landing, drop or paste again the app in front (FrontApp, never Awaaz), and an undo or put back the receipt's process (a put back's is the watched field's, FieldWatchResult.pid), only once that app is seen in front, so nothing is asked off the main thread while Awaaz is in front. An await lets the main actor run anything else meanwhile, Escape included, so nothing checked before a request is trusted after it. The undo carries the element it checked, and its owner, into the select, the wait and the deletion, never looking the focus up again until its last check, and asks each request of that owner: Awaaz coming to the front mid-undo is then never asked off the main thread. Its last check and a deletion through the selected text attribute are one request on that element; the Delete key, which must be posted from the main actor, follows the last check with only the hop back, and the app in front is checked once more there. A take reads its field, then checks that its session still runs right before it pastes, copies or carries, so a take Escape ended delivers nothing; it checks right after its first read too, so a take Escape ended during that read neither asks the app again nor lands in it, and only then joins a carried take (ADR 0001 D50). A put back pastes only into the field its deletion used, and its last read before the Cmd-V compares the focused element with that field, so only the post itself and its trip to the app remain. Each read off the main thread starts from an application element whose process is not Awaaz's, and the focused application is looked up on the main actor before the read leaves it (D255): looking it up off the main thread, as this record first did, is itself answered by Awaaz while one of its windows holds the keys. A paste again or a drop off the main thread reads only the field and names its app from FrontApp, never the context reader, which looks the front app up again. The field watcher, on its own thread, reads the focus of the app NSWorkspace names in front (D255). Right before it pastes, a take, a paste again or a drop checks on the main actor that the app in front is still the one whose field it read; if not, the take goes to the clipboard, the paste again copies, and the drop waits for another click. A field change inside that app during the read is not new: a read on the main thread had the same gap, since the other app's focus moves while Awaaz waits either way, and Cmd-V and the Delete key land wherever the focus is when they arrive. The take's context at hotkey down is still read on the main actor, before the take arms (#4).

### D255. Every Accessibility request starts at AccessibilityStart

Where: `Sources/AwaazCore/AccessibilityStart.swift` (AccessibilityStart); `Sources/AwaazInsert/AccessibilityRequests.swift` (AccessibilityRequests.ask, AccessibilityRequests.askFocused); `Sources/AwaazInsert/Undoer.swift` (Undoer.askFocused); `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.land); `Sources/AwaazInsert/AccessibilityWatchSystem.swift` (AccessibilityWatchSystem.focusedField, AccessibilityWatchSystem.frontmostPID); `Tests/AwaazTests/AccessibilityStartTests.swift` (AccessibilityStartTests)

On 2026-12-14 Awaaz crashed mid meeting, which stopped the recording and left the meeting interrupted. The field watcher's thread asked the system-wide element for the focused application while the meeting panel held the keys. The system answered that request in this process, on the watcher's thread, and AppKit called the panel's main actor code there, where Swift's isolation check traps. NSWorkspace said another app was in front: the panel is nonactivating (ADR 0011 D382), so checking the app in front first would not have helped. Any read of the system-wide element off the main thread could do the same, the reads of D254 included: each looked the focused application up there, and that lookup is itself answered by Awaaz while one of its windows holds the keys.

So no Accessibility element is made anywhere but `AccessibilityStart`, and `AccessibilityStartTests` fails on any other file that makes one. It makes an application element of another app on any thread, and of Awaaz only on the main thread; it asks the system-wide element for the focused application only on the main thread. Off the main thread the focused application is the one `AccessibilityRequests.askFocused` looked up on the main actor just before it left, one request bounded by the 0.2 s timeout (D213), and none outside such a request. Only a request that reads the focus goes through `askFocused`: a paste's, landing's or put back's read of the focused field, the context at a press, the undo's first read and its last check. A request that acts on an element or app it already holds, such as the undo's select, each read of its selection, a landing's focus request or the removal of a watch, goes through `AccessibilityRequests.ask`, which looks nothing up and leaves the read with no focused application. An undo so makes two lookups instead of one per request, about a dozen, each of which held the main thread for up to 0.2 s while the app in front was slow to answer, the stall D254 removed. A lookup that names Awaaz leaves the read with nothing focused, as D254 meant; focus that moves to Awaaz after the lookup leaves the read asking the other app, which answers for itself. Another app's floating panel that holds the keys is still read, since the lookup is the same system-wide one as before.

The field watcher runs no request of its own: it takes the app in front from NSWorkspace, which asks no app anything, and reads that app's focused element. A floating panel over the watched app, Awaaz's or another's, so no longer suspends a watch; the watch reads its field as before, and the field reports that it lost the focus.

The one request off the main thread that still starts at the system-wide element is the hit test at a point (D236, D237), which cannot name its app before it asks. Its callers check on the main actor that no Awaaz window covers the point, and a window would have to appear under the point between that check and the hit test for Awaaz to be asked. A landing makes that check after its await for the remembered box, right before the hit test, not before the await. The check skips Awaaz windows that ignore mouse events: the carry ring around the box under the pointer, and the pill while it stands aside for a drop beneath it. Both are SwiftUI and sit under the pointer at the hit tests of every carry, so the system hit test is taken to pass through windows that ignore mouse events, as mouse events do; no crash report shows otherwise. A CI probe could not settle it on 2026-12-14: a panel shown from the test process never reached the screen on GitHub's runner (Accessibility was trusted there), so the hit test found another process. Apple documents only that the hit test follows window order. Off the main thread a hit on Awaaz is dropped in `AccessibilityStart`, so nothing asks it more; the hit test itself is answered by the window under the point, so that drop does not cover a window that takes mouse events, which the check before it does.

### D256. A window read counts only when the length held

Where: `Sources/AwaazInsert/FieldWatchEngine.swift` (FieldWatchEngine.read, FieldWatchEngine.refresh, FieldWatchEngine.Read)

A refresh reads the field's length, then the window around the region at a span made for that length (D93, D110): two Accessibility requests, and the app goes on between them. When it writes in that gap, the window comes from the new text at the old length's span, and the diff takes the mix for an edit that was never made. On 2026-12-15 `script/release.sh` at 6e360343 hung under the address sanitizer for this reason (ADR 0013 D441): "Oh. " written before the region turned the read of "Hi. Hello there." into "Oh. Hi. Hello th", a 16 unit replacement across the region, so the watch ended without a result, as an own write right after Awaaz's write (D89) and as straddled otherwise. A person meets the same gap: a second take pasted into the same field while the watcher reads, or a key typed while it reads, can end the watch on the take before, so its fix is never learned, or move its region by an edit that was not made, so the text it reports is wrong.

So every read of the field's text in a refresh is followed by a read of its length, and the text counts only when that length is the one the span was made for. When it is not, the refresh changes nothing and ends nothing; the poll after it or the app's notification of the write reads again from the window as it was. One text read is one request, so a read whose length held is one state of the field. The cost is one length request per window read, and none on a poll that skips the window (D94). A write that changes the length and a second that puts it back, both between the two length reads, still pass, since the check sees only the length.

### D257. The app in front stands in when macOS will not name the focused one

Where: `Sources/AwaazInsert/AccessibilityRequests.swift` (AccessibilityRequests.askFocused, AccessibilityRequests.mayHideFocus); `Sources/AwaazContext/SystemAccessibility.swift` (SystemAccessibility.focusedText, SystemAccessibility.appInFront)

macOS 27.3 replaced the Accessibility permission with System & App Protection Override, where a person either lets an app control every app or chooses the apps it may control. With chosen apps the system-wide element answers no focus question, even while a chosen app is in front, so a take reads as having no focused field and stays on the clipboard. An app's own element still answers when that app is chosen. The maintainers of TypeWhisper, an open source dictation app, measured both on 27.3 beta 2 (their issue 2054, 2026-11-29). Nobody has run Awaaz on 27.3 yet.

So on 27.3 and later, when the system-wide element names no focused application, a request that reads the focus asks the app its caller saw in front. That would be wrong while a panel of Awaaz's holds the keys without activating Awaaz (D255): another app is in front, and a paste would go to the panel. AppKit knows that without asking Accessibility, so while Awaaz has a key window there is no stand-in and the take stays on the clipboard. The context of a take, read at the press, asks the app in front the same way. An app the person did not choose refuses the request, which reads as no focused field, and the take stays on the clipboard as before; the pill does not yet say which app to allow. Before 27.3 nothing changes: there the lookup fails only when no app has the focus or the app does not answer in time, and asking the app in front would only wait for it again.

### D258. Which fields keep the lines of a list

Where: `Sources/Awaaz/Take/LineBreaks.swift` (LineBreaks), `Sources/AwaazInsert/FocusReading.swift` (FocusReading.classNames), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.keepsLineBreaks(_:of:))

A line break pasted into a terminal can run the line before it, and a field of one line drops it or swallows the text after it. So a spoken list (0008 D154) gets its lines only in a field known to keep them, and stays on one line everywhere else.

A field keeps lines when all of this holds: it is a text area or an editable page, not a text field or a combo box; the app in front is known and its profile allows lists, which the terminals' profile does not (0006 D17 to D23); and the element's web class names can be read and none is xterm's, the terminal inside VS Code, other Electron apps and web consoles. A code editor whose element has no class names at all draws its own text and its own terminal, and nothing told apart so far says which one has the focus, so it stays on one line: Xcode, Zed and Sublime Text (D11), and every JetBrains app. When the app does not answer in time, the list stays on one line.

A chat box where Return sends is no reason against lines. Awaaz never presses Return: it pastes, and a paste puts the line breaks in the box as text.

The class names are asked for only when a take says a list or a stored list is pasted again, off the main thread like every read of the focused field (D254).

### D259. A web view's caret is found by its text marker

Where: `Sources/AwaazInsert/AccessibilityFocusReader.swift` (AccessibilityFocusReader.locatedCaret, AccessibilityFocusReader.selectionAndMarker, AccessibilityFocusReader.caretBounds), `Tests/AwaazInsertTests/CaretBoundsTests.swift` (CaretBoundsTests)

The read before a paste aims the pill's exit flight (D210), and in Safari its request by text offset (D46) holds the paste: WebKit walks the text from its start to find the offset, once more for each request, and works on past the 0.2 s timeout. WebKit names the same caret with a text marker, `AXSelectedTextMarkerRange`, and answers `AXBoundsForTextMarkerRange` for it at once. Of 264 places tried in Safari on GitHub's runner (2026-12-26) the two rectangles were the same at 261; at the other three, two of them where a line wraps, they were one line apart, since an offset at a wrap names both the end of a line and the start of the next.

The marker is asked for in the same message as the selected range, so an app without markers gets no request more than before. The marker's rectangle counts when nothing is selected, it is shaped like a caret (wider than nothing and taller than wide) and its middle is on a display. Otherwise the request by offset is made as before. When the app does not answer the marker request in time, the request by offset would wait as long again, so there is no caret and the element's frame stands in, as after a timeout before.

Chromium has markers too, and they are left alone: at the end of a rich text box, where most takes go, it answered with the whole box, and its request by offset is quick (under 5 ms at 50,000 characters). The same message asks for `ChromeAXNodeId`, which only Chromium answers.

From about 10,000 characters of unbroken text the request by offset timed out and the pill flew to the frame's stand-in point; it now flies to the caret.
