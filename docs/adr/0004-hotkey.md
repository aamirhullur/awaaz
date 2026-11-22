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

Where: `Sources/Awaaz/Hotkey/HotkeyRecorderModel.swift` (HotkeyRecorderModel.resignObserver)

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

Where: `Sources/Awaaz/Take/GlobeKeyUsage.swift` (GlobeKeyUsage.init(storedValue:))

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

The hotkey's modifiers were the start of another shortcut: the take goes.

### D23. Take timings start at the tap's event

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.keyTime(of:))

When the tap saw the key event behind `event`, so a take's timings count the hop from the tap's thread to here; now when no key event came just before, as for a take the menu or a lock's limit starts or ends.

### D24. Lock ends with its take's recording

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.handle)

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

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (startedTake)

Whether the press held now started a take, which another key would abandon.

### D34. An escaped press is no tap

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder)

Escape cancels the take, and a locked take's lock with it. The press it cancelled is no tap, so its release cannot lock the next press.

### D35. Another key abandons the take

Where: `Sources/AwaazHotkey/HotkeyDecoder.swift` (HotkeyDecoder.abandon)

Another key went down while the hotkey's modifiers were held: they were part of some other shortcut, so the take they started goes, its lock with it, and their release is swallowed.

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

The time the callback runs, on the uptime clock: the event's own timestamp is in host ticks, whose length differs between machines.

### D40. Escape tap synced before delivering edge

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (deliver)

Streams `edge`, after the Escape tap follows the key.

### D41. Escape tap is optional

Where: `Sources/AwaazHotkey/HotkeyMonitor.swift` (addEscapeTap)

Starts watching keystrokes for Escape, on the tap thread's run loop, now that the key is down or the app watches them. Without it the take still runs; only Escape is lost.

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

### D46. Next take proves Escape stored nothing

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (escapeOnALockedTakeStoresNothing)

Escape on a locked take ends it with nothing kept. The take after it lands and is stored alone, which says the Escape was read and stored nothing.

### D47. Burst stranded a locked take 2026-11-11

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (Hotkey.aLockMadeInABurstStillStopsOnTheNextTap)

The burst that stranded a locked take no press could stop (2026-11-11): a tap, a press another key abandons, then a double tap, all before the app reads any of it.

### D48. Escape in same burst as double tap

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (escapeInTheSameBurstAsTheDoubleTapStoresNothing)

A double tap and Escape in one burst: the Escape still reaches the take the double tap locked. The take after it lands and is stored alone.

### D49. Escape on a tapped take

Where: `Tests/AwaazE2ETests/HotkeyTests.swift` (escapeOnATappedTakeStoresNothing)

Escape on a take a tap locked ends it with nothing kept. The tapped take after it lands and is stored alone, which says the Escape was read and stored nothing.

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

Where: `Tests/AwaazTests/HotkeyCaptureTests.swift` (rightOption)

Right Option's and Left Command's side bits, as AppKit reports them.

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
