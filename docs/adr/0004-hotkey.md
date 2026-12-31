# ADR 0004: Hotkey

Status: accepted.

Context: How the global hotkey is read from the event tap and turned into presses, holds, locks and taps. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0004 Dn`, where the comment was.

## Decisions

### D1. Dev defaults to Right Option

Where: `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor.defaultSettings)

The settings before anything is stored: Dev starts on Right Option, so Fn stays Awaaz's.

### D2. Dev yields hotkey to running Awaaz

Where: `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor.yieldsHotkey)

Whether this build should ignore a press of `hotkey`: it is Dev, and Awaaz is running on the same key. Read at every press, so changing either app's key takes effect at once. An E2E run never yields: its key is posted by its harness, never pressed.

### D3. Keys reach the app while held or watched

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.watchesKeys)

Whether keystrokes reach the app now: while the key is held, or while the app watches them, as it must for a locked take's Escape.

### D4. Modifiers post flags, combos post system hotkey

Where: `Sources/Awaaz/E2E/PostedHotkey.swift` (PostedHotkey.toggle)

Modifier keys change their flags; a key combo's system hotkey goes down or up.

### D5. HotkeyCapture is pure key recording rules

Where: `Sources/Awaaz/Hotkey/HotkeyCapture.swift` (HotkeyCapture)

What recording a new push-to-talk key has seen: modifier keys held and let go with nothing else make a modifier hotkey of every key that was down at once; an ordinary key pressed with modifiers makes a key combo. Pure: the recorder hands it the window's key events.

### D6. Function keys can be a bare hotkey

Where: `Sources/Awaaz/Hotkey/HotkeyCapture.swift` (HotkeyCapture.functionKeyCodes)

F1 to F20 in order, which can start takes with no modifier: nothing types them.

### D7. flagsChanged needs device bits for sides

Where: `Sources/Awaaz/Hotkey/HotkeyCapture.swift` (HotkeyCapture.flagsChanged)

The modifier flags changed, `flags` with the device bits that tell the sides apart.

### D8. An ordinary key spends the held modifiers

Where: `Sources/Awaaz/Hotkey/HotkeyCapture.swift` (HotkeyCapture.keyDown)

The modifiers held were for this key, not a hotkey of their own.

### D9. Hotkey tap stops while recording a new key

Where: `Sources/Awaaz/Hotkey/HotkeyRecorderModel.swift` (HotkeyRecorderModel)

Records a new push-to-talk key from the window's own key events, for Settings and the key step. The hotkey tap stops while it records, so pressing the old key never starts a take, and every key pressed goes to the recording, not to the window.

### D10. Recording ends when the app resigns active

Where: `Sources/Awaaz/Hotkey/HotkeyRecorderModel.swift` (HotkeyRecorderModel.Recording.resigned)

Ends recording when the app goes to the background, so the hotkey never stays off.

### D11. Key caps follow macOS modifier order

Where: `Sources/Awaaz/Hotkey/KeyCapFace.swift` (Hotkey.faces)

The keys one cap each, in the order macOS prints them.

### D12. Globe key row only for an Fn hotkey

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.showsGlobeKey)

Whether the Globe key row shows and counts: only while the hotkey uses Fn, since macOS acts on a bare Globe press whatever the app does with it.

### D13. Globe key setting must be Do Nothing

Where: `Sources/Awaaz/Take/GlobeKeyUsage.swift` (GlobeKeyUsage)

What macOS does when the Globe key is pressed on its own: System Settings, Keyboard, Press Globe key to. Anything but Do Nothing fires on every release of an Fn take.

### D14. Missing Globe key value is not Do Nothing

Where: `Sources/Awaaz/Take/GlobeKeyUsage.swift` (GlobeKeyUsage.systemDefault)

The key is missing or holds a value this build does not know: the system default, which is not Do Nothing.

### D15. Globe key choice in HIToolbox defaults

Where: `Sources/Awaaz/Take/GlobeKeyUsage.swift` (GlobeKeyUsage.domain)

The defaults domain and key System Settings writes the choice to.

### D16. AppleFnUsageType integer meanings

Where: `Sources/Awaaz/Take/GlobeKeyUsage.swift` (GlobeKeyUsage)

The choice for the stored integer: 0 Do Nothing, 1 Change Input Source, 2 Show Emoji and Symbols, 3 Start Dictation, nil or anything else the system default.

### D17. Toggle lock is never a double tap

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.tapToggles)

Whether a tap starts a hands-free take and the next press ends it, from the next press. A toggle lock is never a double tap's second press, so a take still finishing is never taken for its first tap.

### D18. Lock gesture decoded on the main actor

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.decoder)

The lock gesture, here beside the takes it locks rather than on the tap's thread: a lock kept in both places once ended the wrong take's when an unlock reached the tap late.

### D19. Tap watches keystrokes until edges are read

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.edgesRead)

How many presses and releases the decoder has read from the current tap, which keeps watching keystrokes until it has read them all.

### D20. Decoder outlives the hotkey tap

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startHotkey)

The decoder outlives the tap, so a take locked before a hotkey change keeps its Escape.

### D21. Queued edges of a stopped tap are dropped

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startHotkey)

An edge the stopped tap left queued is no press of the new one.

### D22. Abandon means the modifiers began a shortcut

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator hotkey decoder)

The hotkey's modifiers were the start of another shortcut: the take is cancelled as Escape cancels it, so it is never pasted, and it is saved only when words were already heard (ADR 0001 D83).

### D23. Take timings start at the tap's event

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.keyTime(_:))

When the tap saw the key event behind the press or the release, so a take's timings count the hop from the tap's thread to here; now when no key event came just before, as for a take the menu or a lock's limit starts or ends.

### D24. Lock ends with its take's recording

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.step(_:_:_:), TakeCoordinator.drop(_:), TakeCoordinator.fail(_:_:))

The decoder's lock ends with its take's recording, however that ends. Ended later, as the take was dropped, it could meet the lock of the next toggle press instead.

### D25. AppKit flag for Carbon registration

Where: `Sources/AwaazHotkey/Hotkey+Tap.swift` (eventFlag)

The AppKit flag, for the key combo's Carbon registration.

### D26. Hotkey decoder states carry only what is true

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.State)

Where the gesture is. Each case holds only what is true in it, so a tap's release time cannot outlive the tap's window into a lock, nor a press's time outlive its press.

### D27. Tap then press within lockWindow locks

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (tapped)

The key is up after a tap released at this time; a press within `lockWindow` locks.

### D28. Holding may still be a tap

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (holding)

The key is held for a take that started at this time, which may still be a tap.

### D29. Escaped release still ends take

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (escaped)

The key is held and its take was cancelled with Escape: no tap, but its release is still the take's `.up`.

### D30. Locking press release swallowed

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (locking)

The key is held on the press that locked the take; its release is swallowed.

### D31. Lock ended by app, release swallowed

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (lockEnded)

The key is held on the press that locked, but the app ended that lock; its release is swallowed and another key still abandons.

### D32. Spent press release swallowed

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (spent)

The key is held on a press whose take is over, by stopping a lock, by Escape on a locking press, or by being abandoned; its release is swallowed.

### D33. Started take is abandoned by other keys

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.decode(_:))

Whether the press held now started a take, which another key would abandon.

### D34. An escaped press is no tap

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder)

Escape cancels the take, and a locked take's lock with it. The press it cancelled is no tap, so its release cannot lock the next press.

### D35. Another key abandons the take

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.decode(_:))

Another key went down while the hotkey's modifiers were held: they were part of some other shortcut, so the take they started is cancelled, its lock with it, and their release is swallowed. A key Awaaz posted is never another key (D87).

### D36. Long-lived tap sees modifiers, never keystrokes

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor.hotkeyMask)

What the long-lived tap sees: modifier changes, never keystrokes.

### D37. Unretained tap pointer valid while thread holds self

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor)

The tap lives only while the tap thread holds `self`, so the unretained pointer stays valid for every callback.

### D38. Early Escape watch applies once run loop starts

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor)

A watch asked for before the run loop was here, as for a lock kept across a hotkey change, takes hold now.

### D39. Key edges timed on the uptime clock

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor)

The time the callback runs, on the uptime clock. The event's own timestamp holds no one known unit (D87), and an edge needs only the clock the lock windows measure, which the callback's time is on whatever the timestamp holds.

### D40. Escape tap synced before delivering edge

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (deliver)

Streams `edge`, after the Escape tap follows the key.

### D41. Key tap is optional

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (addKeyTap)

Starts watching keystrokes, on the tap thread's run loop: for Escape now that the key is down or the app watches them, and for the person's keys while a paste is watched. Without it the take still runs and only Escape is lost; a watched paste then sees none of the person's keys, so its edits count as other software's and teach nothing.

### D42. Watch keys while key up for lock

Where: `Sources/AwaazHotkey/KeyEdgeReader.swift` (watched)

Whether the app wants keystrokes with the key up, as a locked take's Escape does.

### D43. Read count guards stale watch request

Where: `Sources/AwaazHotkey/KeyEdgeReader.swift` (read)

How many presses and releases the app had read when it last said whether it watches.

### D44. Only the hotkey's own keys press it

Where: `Sources/AwaazHotkey/KeyEdgeReader.swift` (KeyEdgeReader)

Only a change to one of the hotkey's own keys counts, so a flag another key reports on its own never presses it.

### D45. Tap and double tap gestures

Where: `Tests/AwaazE2ETests/Harness/AppSession+Hotkey.swift` (KeyStep)

What a hand does with the push-to-talk key, as the journeys write it. A tap is a press and its release; a double tap is two taps, whose second press locks the take.

### D46. Escape on a locked take saves it unpasted

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (escapeOnALockedTakeKeepsItUnpasted)

Escape on a locked take whose words are on the pill ends it with nothing pasted and the take saved (ADR 0001 D83). The take after it is the only one that lands.

### D47. Burst stranded a locked take 2026-11-11

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (Hotkey.aLockMadeInABurstStillStopsOnTheNextTap)

The burst that stranded a locked take no press could stop (2026-11-11): a tap, a press another key abandons, then a double tap, all before the app reads any of it.

### D48. Escape in same burst as double tap

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.escapeRightAfterADoubleTapTheAppHasNotReadCancelsTheLockedTake)

A double tap and Escape in one burst: the Escape still reaches the take the double tap locked, which stores nothing, since no word was heard yet.

### D49. Escape on a tapped take

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (escapeOnATappedTakeKeepsItUnpasted)

Escape on a take a tap locked, whose words are on the pill, ends it with nothing pasted and the take saved (ADR 0001 D83). The tapped take after it is the only one that lands.

### D50. Escape then tap burst starts new take

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (Hotkey.aToggledEscapeAndTapInOneBurstStartANewTake)

Escape and a tap in one burst on a tapped take, before the app reads either: the Escape ends that take, and the tap locks a new one, as the key is up and the decoder idle after Escape. The next tap stops and lands the new take, and the pill then goes: had the Escape been lost, the burst's tap would have stopped the first take and the next tap left a new one locked.

### D51. Only another key abandons a locked take

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (Hotkey.anotherKeyOnATappingPressStoresNothing)

Another key while the key is still down on the tap that locked, as for Command C, abandons that take: nothing lands or is stored. With the key up a locked take hears no other key, so this is the only way to abandon one. The tapped take after it lands and is stored alone, and the pill then goes: had the other key been lost, the first take would have stayed locked, its tap would have landed it, and the next tap left a new one locked.

### D52. App ends a lock itself

Where: `Tests/AwaazHotkeyTests/HotkeyDecoderTests.swift` (unlock)

The app ends the lock itself, as it does at the time limit or on a failure.

### D53. Forget a press never released

Where: `Tests/AwaazHotkeyTests/HotkeyDecoderTests.swift` (forget)

The tap stopped, as on a hotkey change, so the press it saw is never released.

### D54. Key combo edges from system hotkey

Where: `Tests/AwaazHotkeyTests/HotkeyDecoderTests.swift` (aKeyComboLocksWithADoubleTapAndEscapeCancels)

A key combo's edges come from its system hotkey, and lock as any key's do.

### D55. Right Option flags as a real event

Where: `Tests/AwaazHotkeyTests/KeyEdgeReaderTests.swift` (KeyEdgeReaderTests.rightOptionDown)

Right Option down as a real event reports it: the generic flag and the right side's bit.

### D56. Keystrokes reach app only when held

Where: `Tests/AwaazHotkeyTests/KeyEdgeReaderTests.swift` (KeyEdgeReaderTests.keystrokesCountOnlyWhileHeldOrWatched)

Ordinary keystrokes reach the app only while the key is held or the app watches them, and the key's own release is the only other key edge with it up.

### D57. Tap hears keys until app reads presses

Where: `Tests/AwaazHotkeyTests/KeyEdgeReaderTests.swift` (KeyEdgeReaderTests.keystrokesCountUntilTheAppHasReadEveryPressAndRelease)

The tap cannot tell a double tap's second press locked a take, so it keeps hearing keystrokes until the app has read every press and release and says whether it watches.

### D58. AppKit side bits for modifiers

Where: `Tests/AwaazTests/HotkeyCaptureTests.swift` (HotkeyCaptureTests.leftCommand)

Left Command's side bits, as AppKit reports them.

### D59. Tap and coordinator tested together

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests)

The hotkey tap and the take coordinator together, as the running app wires them: key events become edges at once and reach the app later, so a burst of keys runs the tap ahead of the app. Each test posts keys the way a hand does and checks what the person sees, the pill and its lock badge, that Escape still reaches a locked take, and that a press always ends one. The tap's and the app's tests each run alone and never saw the two disagree; a burst of Escape and a double tap once left a locked take that no press could stop (2026-11-11).

### D60. Locked take lets Escape through

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (showsLockedTake)

Whether the pill shows a locked take listening, and the tap lets Escape through.

### D61. Double tap release is swallowed

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (doubleTap)

A double tap at `time`: the second press locks, and its release is swallowed.

### D62. App's end of old lock spares new

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.aLockMadeBeforeTheAppReadsEscapeStillStopsOnTheNextPress)

Escape, then a double tap before the app has read the Escape: the app's end of the first lock must not end the second.

### D63. Lock before abandon is read

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (aLockMadeBeforeTheAppReadsAnAbandonStillStopsOnTheNextPress)

Another key while the locking press is held abandons that take; a double tap right after, before the app has read the abandon, locks a new take that the next press stops.

### D64. Lock time limit releases the lock

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.theLockTimeLimitEndsALockedTakeAndTheNextPressStartsANewOne)

The lock's time limit stops the take as a press would, and lets the lock go with it: the next press starts a take of its own instead of stopping one that is over.

### D65. Lock outlives a tap restart

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.aHotkeyChangeDuringALockedTakeStillStopsOnTheNextPress)

A new hotkey restarts the tap during a locked take. The lock is the app's, so it outlives the tap: Escape is still watched, and a press still stops the take.

### D66. Late burst lock still hears Escape

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (escapeEndsATakeLockedThroughABurst)

Escape, then a double tap, in one burst the app reads late: the lock it makes from them still hears the next Escape.

### D67. Tap hears keys until app reads both

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.escapeRightAfterADoubleTapTheAppHasNotReadCancelsTheLockedTake)

A double tap and Escape in one burst the app reads late: the tap cannot know the second press locked, so it keeps hearing keystrokes until the app has read both, and the Escape still cancels the take it locked.

### D68. Dropping escaped take keeps new lock

Where: `Tests/AwaazTests/HotkeyTakeTests.swift` (HotkeyTakeTests.togglingALockMadeBeforeTheAppReadsEscapeStillStopsOnTheNextPress)

Toggling, a press locks at once. Escape and that press in one burst the app reads late: dropping the take Escape ended must not end the lock the press made.

### D69. Modifier keys are sided

Where: `Sources/AwaazCore/Hotkey.swift` (Hotkey.modifierKeys)

Modifier keys alone, all down together. Each key is one side of the keyboard, so Right Option leaves Left Option to the app in front.

### D70. Tap to toggle is on by default

Where: `Sources/AwaazCore/Settings.swift` (Settings.tapsToToggle)

On by default: Awaaz Dev ran it for weeks and it stayed (2026-10-27).

### D71. Key combo registers as a system hotkey

Where: `Sources/AwaazHotkey/Hotkey+Tap.swift` (Hotkey.shortcut)

The system hotkey a key combo registers, which delivers its press and release without the app seeing any other keystroke, and keeps the combo from reaching the app in front.

### D72. Key combos ignore the Fn flag

Where: `Sources/AwaazHotkey/Hotkey+Tap.swift` (Hotkey.Modifier.held(in:))

arrows and function keys report Fn on their own, and a key combo never needs it.

### D73. Stopped tap ends a held take, keeps locks

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.forgetPress())

The tap that saw the key go down stopped, so its release never comes: a take the press holds ends as on a release that is no tap, and a lock it made is kept. Returns what the take should hear.

### D74. Changing toggles keeps a locked take locked

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.toggles)

Changing it keeps a locked take locked: its next press still ends it.

### D75. Lock gesture, toggles, Escape and abandon rules

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder)

a tap is a press released within `tapLimit`, and a press within `lockWindow` of a tap's release locks the take, reported as `.lock` instead of `.down`. While locked the next press is reported as `.up` and its release is swallowed, as is the release of the press that locked. With `toggles` every press that starts a take locks it, so a tap starts and the next press stops. Escape counts while the key is held or a take is locked, and ends the lock. Another key while the hotkey's modifier keys are held means they were the start of some other shortcut, and the take they started is abandoned. Pure: the app keeps one decoder on the main actor, beside the takes it locks, and hands it each edge from the tap.

### D76. Escape watch outlives unread edges

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor.watchKeys)

the app says so after every edge, so a late call is put right by the next, and a lock the app has yet to read keeps its Escape.

### D77. Stop drops the held press and watch

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor.stop)

The key's press, if any, and the app's watch go with it.

### D78. Monitor finishes untrusted, one consumer

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor.edges())

Finishes at once when the process is not trusted for Accessibility or the tap cannot be created; `isActive` is then false. One consumer at a time: a second call finishes the first stream.

### D79. Tap threads, Escape tap lifetime, system combos

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor)

Watches the push-to-talk key through a listen-only CGEvent tap on modifier changes that runs on its own thread, so the main thread never sees the tap, and streams what the key did as edges. Ordinary keystrokes reach the process only while the key is held, the app watches them, or a paste is watched: a second listen-only keyDown tap, for Escape and the person's keys, lives exactly that long. A key combo is registered as a system hotkey instead, whose press and release arrive on the main thread; the modifier tap still runs, for the Escape tap's run loop.

### D80. Key edge times on the uptime clock

Where: `Sources/AwaazHotkey/KeyEdge.swift` (KeyEdge.down)

in seconds on the uptime clock, which the tap and lock windows measure; the tap saw it at `seen`, for the take's timings.

### D81. Lock gesture decoded on the main actor

Where: `Sources/AwaazHotkey/KeyEdge.swift` (KeyEdge)

The lock gesture is decoded from these on the main actor, beside the takes it locks. Which ordinary key went down never crosses.

### D82. Keystrokes count while an edge is unread

Where: `Sources/AwaazHotkey/KeyEdgeReader.swift` (KeyEdgeReader.watchesKeys)

also while the app has yet to read a press or release, which may have locked a take whose Escape it will want.

### D83. Edge reader knows no lock gesture

Where: `Sources/AwaazHotkey/KeyEdgeReader.swift` (KeyEdgeReader)

It knows only whether the key is held and whether the app watches keystrokes, never the lock gesture, which the app decodes from the edges. Modifier keys alone are pressed when the last of them goes down and released when the first comes up. A key combo's press and release come from its system hotkey through `comboKey(isDown:at:seen:)`. Pure: the monitor keeps one reader and hands it each event with the times it arrived.

### D84. Dev copy shortcut adds Shift

Where: `Sources/AwaazHotkey/KeyboardShortcuts.Name+Awaaz.swift` (KeyboardShortcuts.Name.copyLastTake)

Control Option C by default; Control Option Shift C in Awaaz Dev, so one press never copies from both apps.

### D85. Dev shortcuts add Shift, never both apps

Where: `Sources/AwaazHotkey/KeyboardShortcuts.Name+Awaaz.swift` (KeyboardShortcuts.Name.undoLastTake)

Control Option Z by default; Control Option Shift Z in Awaaz Dev, so one press never undoes in both apps.

### D86. Control Option M marks a call, only while one records

Where: `Sources/AwaazHotkey/KeyboardShortcuts.Name+Awaaz.swift` (KeyboardShortcuts.Name.markMeeting), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.allowMark(_:)), `Sources/Awaaz/MenuBar/MeetingPanelContent.swift` (MarkKeys)

Control Option M by default; Control Option Shift M in Awaaz Dev (D85). The shortcut is registered only while a meeting records and is not paused, and released otherwise, so between calls the keys belong to every other app and nothing listens for them. The panel's Mark button shows the keys as set, and the shortcut recorders refuse them.

### D87. Awaaz's keys carry a tag; the key tap records the person's

Where: `Sources/AwaazCore/PersonKeys.swift` (PersonKeys), `Sources/AwaazHotkey/HotkeyMonitor.swift` (HotkeyMonitor.handle, HotkeyMonitor.uptime(of:at:timebase:), HotkeyMonitor.syncKeyTap), `Sources/AwaazInsert/SystemKeyEvents.swift` (SystemKeyEvents.events), `Sources/AwaazInsert/FieldWatcher.swift` (Worker.reschedule)

Every key event Awaaz posts carries `PersonKeys.awaazTag` as its event source user data, and the key tap records each key down without it, autorepeats included, as the person's: when it went down and a count, never which key. A tagged key goes no further: it is no keystroke for the push-to-talk key either, so Awaaz's own paste or undo landing while the person holds the key for their next take is neither Escape nor another key that abandons that take (D35).

When a key went down comes from the event's own timestamp, which holds no one known unit, so it is read both as nanoseconds since startup and as host ticks converted with `mach_timebase_info`, and the reading at or up to ten seconds before the uptime clock's now (`CLOCK_UPTIME_RAW`, the clock the watcher judges by) is the key's time. A tick is 41.67 ns on Apple silicon, so once the Mac has been up longer than about ten seconds, at most one reading lands there. When both do, the earlier is taken, since a key read as earlier than it went down can only lose a lesson; where a tick is a nanosecond the two are the same. A stamp neither reading puts in the window gets no time: the key still counts toward a stale read, but it is no input, which loses a lesson and never teaches a wrong one. Ten seconds is far longer than a callback runs late on a working Mac. Reading both has one cost: a nanosecond stamp from the first 2.4 percent of the uptime reads as a fresh tick one, and no key's callback runs that late. Reading nanoseconds alone, as this decision first did, would make Learn from fixes learn nothing on a Mac whose keys carry ticks. The debug line for each of the person's keys names the unit its stamp held, so a Mac shows which one it uses.

The evidence for both units, read on 2026-12-08. Apple documents `CGEventTimestamp` as nanoseconds since startup, the SDK's CGEventTypes.h calls it "roughly, nanoseconds since startup", and AppKit reads and writes it as nanoseconds (an NSEvent's CGEvent carries nanoseconds, and `NSEvent(cgEvent:)` divides by a billion). A hardware key starts as an IOHIDEvent stamped in host ticks: in IOHIDFamily-2238.120.5, `IOHIDEventService::dispatchKeyboardEvent` takes an `AbsoluteTime` (IOHIDEventService.h line 336), and `IOHIDEvent::getLatency` subtracts the event's stamp from `mach_absolute_time()` (IOHIDEvent.cpp lines 1947 to 1958). WindowServer and HIToolbox, which turn it into a CGEvent, are closed source. Mac Mouse Fix measured both units on Apple silicon at its commit cf5e7eb3: scroll events at a HID tap (Helper/Core/Scroll/Scroll.m line 79) carried ticks (Helper/Utility/EventUtility.m line 150, where the docs say nanoseconds and there is "no idea where the extra (100/2.4) factor comes from"), mouse moves at a session tap carried nanoseconds (Helper/Core/Config/PollingRateMeasurer.swift line 118), and a listen-only tap "totally messes up the timestamps" (the same file, line 71). It now reads HID tap stamps as ticks and session tap stamps as nanoseconds (EventUtility.m lines 218 to 223 at 6ed77b98). Hex, a dictation app, reads its HID tap's key stamps both ways and keeps the recent one, since they "arrive as Mach ticks on Apple Silicon and as nanoseconds on some events" (src/suppression.rs lines 644 to 658 at 07a7d538). An event made in a process with `CGEventCreate` or `CGEventCreateKeyboardEvent` carries 0 until it is posted (macOS 27, Apple silicon), so its unit cannot be seen without posting. None of these measured a key down at a listen-only session tap, which is what this tap is.

The tap is the one place that sees each event and who made it. The session's key counters and times cannot tell: they count Awaaz's posts, and their key down counter skips autorepeats, so every rule built on them misjudged a key held through a paste one way or the other. The key tap also runs while the field watcher watches a paste; the watcher asks through `PersonKeys.watch` from its own thread, and the monitor follows without the main actor. The tap runs on a thread of its own and its callback can run late. A key keeps its own time, so a late callback never moves a key from before Awaaz's write to after it. A key from after the write that the tap has yet to record when the field's change reaches the watcher counts as no key: that edit is other software's, which loses the lesson and never teaches a wrong one.

### D88. A take that ended by itself no longer listens to keys

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.endTake), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.captureChanged(_:take:)), `Tests/AwaazHotkeyTests/HotkeyDecoderTests.swift`, `Tests/AwaazTests/MicrophoneLossTakeTests.swift`

When the last microphone goes away the take ends as if the key had been released (ADR 0001 D81), but the key is still down, and the decoder still took Escape or any other key for a cancel (D34, D35): one keystroke before the text was saved threw the words away. After a real release neither key does anything to a take on its way, so the same holds here: from the moment the take ends by itself until the key comes up, no key says anything about it, its release included. The press is no tap either, so it cannot lock the next one. A locked take has no press to wait for, unless it is still the locking one, and the next press starts a take.
