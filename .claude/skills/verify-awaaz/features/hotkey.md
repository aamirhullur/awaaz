# Hotkey and takes

A take is the hotkey, the recording, the words heard and where they land. Hold the key to talk, or double tap it to lock the take hands-free: the pill shows a lock badge on its corner and a hint for how to stop, and the next press stops the take and pastes it. Escape ends a held or locked take with nothing kept. Another key while the hotkey's modifiers are held, as for Command C, abandons the take those modifiers started.

## Sub-features

- `take-lock` makes a double tap lock the take. The pill shows its lock badge (`pill.lockBadge`) while the take listens.
- `take-stop` makes the next tap stop a locked take. The badge goes, the take lands, and it is stored and listed on Takes.
- `take-escape` makes Escape on a locked take end it with nothing landed or stored.
- `take-burst` keeps the lock right when keys come faster than the app reads them: a tap, a press another key abandons, then a double tap still lock a take that the next tap stops (the take stranded on 2026-11-11), and an Escape in the same burst as a double tap still ends the take it locked.

## How to get to it (user POV)

- Press the hotkey (Right Option in Awaaz Dev, Fn in Awaaz) in any text field. The menu bar menu's first item names it.
- Settings > Keys changes the key and turns on Tap to start and stop.

## Driving it with the E2E harness

Preconditions:

- Suite `E2E.Hotkey` in `Tests/AwaazE2ETests/HotkeyTests.swift`, which launches with `--e2e-heard "hello there"`, so every take hears those words, and `--e2e-hold-to-talk`, which turns Tap to start and stop off: it is on by default, and then every press locks, so a double tap would start and stop a take.
- The suite opens no window (`withApp(opensWindow: false)`), so it runs with a full-screen app in front, as doctor.sh says. A launch is ready once the app writes `stored-takes.txt` in its throwaway folder: the store's take count, written when the fixture is seeded and the hotkey listens, and again after each stored take (`app.storedTakes`). The fixture holds 9 takes, so one stored take makes 10.
- An E2E run's takes run on stand-ins for the hardware and the rest of the Mac (`TakeCoordinator.Parts.e2e`). `app.keys(...)` posts keys to the launch's hotkey as one burst, over a distributed notification only the E2E app hears. Those keys go through the real `KeyEdgeReader`, and the app's own `HotkeyDecoder` decodes them, as it decodes a real key. The microphone is a 3 s tone (`ToneCapture`), and the recognizer returns the fixed words (`FixedRecognizer`). The focused field is a pretend `E2E Field` app (`E2EOutside`). A paste goes into `landings.txt` in the throwaway folder, one line per take (`LandingLog`, read with `app.landings`), and never posts a key or touches the clipboard. The coordinator, shaping, the store and the pill are the real ones.
- `app.pill` reads the pill through Accessibility while the app stays in the background: its window has the identifier `pill`, with `pill.caption`, `pill.hint` and, on a locked take, `pill.lockBadge`. It is nil while the pill is off screen. The pill joins every Space, a full-screen app's included (`canJoinAllSpaces`, `fullScreenAuxiliary`), and a probe on 2026-11-11 with T3 Code full screen in front saw Accessibility list its window and the window server report it on screen at a floating level, so the pill checks hold under full screen.

- **Lock, stop and land.** Run `drive.sh --i-am-away --filter 'Hotkey/aDoubleTapLocksAndATapStopsAndLands'`. `app.keys(.doubleTap)` makes `app.waitForLock()` see the badge. `app.keys(.tap)` then lands one line containing `hello there` in `app.landings`, the badge goes, and `app.storedTakes` reaches 10, the fixture's 9 and this one. Screenshot: `hotkey-locked` (the pill).
- **Escape.** Use `escapeOnALockedTakeStoresNothing`. After `app.keys(.escape)` on a locked take, the badge and the pill go and nothing lands. The locked take after it is the only line landed, and the store holds 10 takes.
- **The 2026-11-11 burst.** Use `aLockMadeInABurstStillStopsOnTheNextTap`. `app.keys(.tap, .press, .otherKey, .release, .doubleTap)` locks a take. The next `app.keys(.tap)` lands it, and the badge goes.
- **Escape in the same burst.** Use `escapeInTheSameBurstAsTheDoubleTapStoresNothing`. Nothing lands from `app.keys(.doubleTap, .escape)`. The locked take after it is the only line landed, and the store holds 10 takes.
- **Proof.** Cite the landing log and `stored-takes.txt` under `roots/<test>/` (kept with `--keep`) as the second view of each take, and the `hotkey-locked` screenshot after opening it.

## Gotchas

- This proves the take from the key's edges to the store and the pill in the running app. It does not prove the real event tap, the real microphone, the real models, shaping on real speech, or a paste into another app. `HotkeyMonitor` and the paster each have unit tests, and the core take live on a real Mac still needs Awaaz Dev and the person.
- Escape leaves no trace of its own, so each Escape journey ends with a take that does land. When that take is the only line landed and the store holds 10 takes, the Escape was read and stored nothing.
- The journeys do not read the Takes page, which needs the main window on the Space in front. The stored count is read from the store by the app itself, not from what Takes shows; the Takes suite covers the page.
- Keys in one `app.keys` call go 50 ms apart from now. A later call starts after the last key of the one before, so the decoder never reads time going back.
- The pill leaves the screen a moment after a take ends, and `app.pill` is then nil. Read it while the take runs.
- The lock badge says `Locked` to VoiceOver. Before this suite it was hidden from Accessibility.
