# Testing

## The suites

- **Unit tests** (`Tests/<Target>Tests`): Swift Testing, no hardware. Capture, recognition, Accessibility and the pasteboard are faked; deadlines run on `TestClock` from `Tests/AwaazTestSupport`, which moves only when a test moves it. A wait on it that a later step depends on is `try #require(await clock.run ...)`, never `#expect`: a wait that fails under `#expect` lets the test go on to await a sleep the clock never reached, and the test never ends.
- **Parts together** (`HotkeyTakeTests` in `AwaazTests`): the real `TakeCoordinator`, with the `HotkeyDecoder` it owns, reads the key through `PostedHotkey` (Sources/Awaaz/E2E), which makes each key an edge with the real `KeyEdgeReader` the moment a test posts it and hands the app its edges later, as the tap's thread does. A keystroke posted while the key is up and the app watches none is lost, as the real tap never sees it. A burst of keys so runs the tap ahead of the app, and the tests check what the person sees: the pill, its lock badge, that Escape still reaches a locked take, and that a press always stops one. Each half's own tests passed while the tap and the app each kept a lock and disagreed about it (2026-11-11); the lock now lives only in the app.
- **Offscreen UI** (`Tests/AwaazUITests`): every page, Settings tab and sheet is rendered in a window that is never shown, in light and dark, and compared with the images in `__Snapshots__`. Vision reads each page's text and fails a line cut short by an ellipsis. ViewInspector drives the views' controls. The data is `UIWorld`: a throwaway store seeded with `E2EFixture`, with the clock frozen at Tuesday 6 October 2026, 6:30 PM. After a deliberate change to how something looks, run `SNAPSHOT_TESTING_RECORD=all swift test --filter AwaazUITests` and review every image git shows changed before committing it (see Review sheets).
- **Guards** in `AwaazTests` scan the sources: `ConcurrencyEscapesTests` lists every way around the race and isolation checks with why it is sound, and `BlockingCallsTests` every blocking call. A new one fails until it is reviewed there.
- **Layout collisions** (`LayoutCollisionTests` in `AwaazUITests`): reads where each named element of the pill, card, notice and mini pill sits, from the `.layoutProbe` it carries, in every state and both appearances, and fails when two elements overlap by more than half a point, a child leaves its parent, or an element comes within 14 pt of the card's sides or 4 pt of its top or bottom, naming both elements and the overlap in points. A new element drawn on the panel gets a `.layoutProbe("name")` and a place in its state's expected set; a pair meant to stack goes in `LayoutRules.stacked`. Snapshots missed Done sitting on the countdown bar (2026-11-12); this check fails on it.
- **End to end** (`Tests/AwaazE2ETests`): drives the real app through Accessibility. See below.

The test host has no bundle id, so it runs unbundled and never yields its hotkey to a running Awaaz (`AppFlavor.yieldsHotkey`). A test that posts keys still uses Right Control, a key neither Awaaz nor Awaaz Dev ships with, as `HotkeyTakeTests` does, so it never shares a key with a real app.

`swift test` runs the unit and offscreen UI tests in seconds, and never shows a window, posts an event or takes the focus. `swift test --filter <Target>Tests` runs one module.

## Review sheets

Snapshots are 1x and the comparison forgives 0.5% of pixels, so a 2 pt change passes and is hard to see at a normal size; a motion lives between frames and no snapshot holds it. On 2026-11-12 Done sat on the countdown bar, Done stayed solid while the card faded, and two captions overlapped for about 100 ms, and every test passed. These tools make such a change visible to a reviewer. The pictures go to `.build/`, which git ignores.

- **Re-record everything.** `SNAPSHOT_TESTING_RECORD=all` rewrites every reference, and rendering is identical from run to run on one Mac (two full runs wrote the same bytes for all 170 images), so git shows exactly the images whose pixels changed, including changes under the tolerance. `=failed` rewrites only images past the tolerance and leaves the rest out of review. A few renders read this Mac: an app's icon comes from the copy installed here (the Apps page's Chat row shows Slack's), so a re-record on a Mac with another build of that app rewrites those images too. Look at each in its sheet and `git checkout` the ones that changed only for that reason.
- **`script/snapshot-review.sh [<base>] [<head>]`** writes one sheet per snapshot PNG that differs between `<base>` (default `origin/main`) and `<head>` (default the working tree, new untracked images included) to `.build/snapshot-review/`: before, after and diff, each at 3x with nearest neighbour sampling, the changed pixels' box outlined on all three and its size in the title. A new image shows after only. `script/snapshot-review.sh 864b5f2 9f296e0` shows the Done corner fix.
- **`script/motion-strip.sh <recording> [--crop w:h:x:y] [--from <s>] [--to <s>] [--fps <n>] [--scale <n>]`** turns a screen recording into strips of numbered frames, each labelled with its time, in `.build/motion-strip/`. With no `--from` or `--to` it finds where the picture changes (every frame that differs from the last, inside the crop, so a slow fade shows end to end) and writes a strip per burst of change, at the recording's rate up to 60 a second. Crop to the part that moves so the frames stay large. It needs ffmpeg (`brew install ffmpeg`).
- **`Offscreen.frames(of:size:appearance:change:every:for:)`** renders a view offscreen, makes a change, and draws a frame about every 20 ms; `Offscreen.writeStrip` writes them as a strip to `.build/motion-strip/<name>.png`. `MotionStripTests` does it for the pill's Writing to Copied change. Frame times are wall clock, so mid-flight frames vary a little run to run; a test checks only that frames came and that the last one matches the settled render.
- Both scripts and `Offscreen` compose through `Sheet` (`Tests/AwaazUITests/Harness/Sheet.swift`); the scripts compile it with `script/sheet/main.swift` into `.build/sheet-tool/` on first use.

AGENTS.md asks for a design review of these sheets before a PR that changes how a screen looks or moves.

## verify.py

`script/verify.py [tests] [thread] [address]` runs the suite, and the suite under Thread and Address Sanitizer, once per content:

- Each test target's result is kept in `~/Library/Caches/awaaz-verify` under a hash of everything it reads: its tests, the sources it depends on, the package files, the resources, the Xcode in use and `verify.py` itself. A target that passed on the same inputs is not run again.
- The test bundles run straight from the build, in parallel, and the UI suite is split across 4 processes. The sanitized checks leave out the UI and end to end suites.
- A bundle that runs past 5 minutes, or 15 under a sanitizer, is stopped and fails the check, naming the tests that started and never ended.
- Under a sanitizer, its reports fail the check, and so does a process that a signal ended, even when its tests passed. Timing failures there are reported, not counted.
- `--dry-run` says what would run, `--force` runs everything, `--background` runs at background priority for the post-commit hook.

## End to end

`script/e2e.sh --i-am-away` (with `--rebuild`, `--record`, `--keep` or `--filter <regex>`) runs only while you are away from the Mac. It builds `Awaaz E2E.app` (`com.razah.awaaz.e2e.dev`, debug, no models), which runs beside Awaaz and Awaaz Dev and starts only with `--e2e <throwaway folder>`. There it keeps its store, audio, key and settings, and registers no hotkey tap, login item or crash helper.

- Its takes run on stand-ins for the hardware and the rest of the Mac (`TakeCoordinator.Parts.e2e`): `PostedHotkey` hears keys the harness posts over a distributed notification named for the E2E bundle (`app.keys(...)`), and puts them through the real `KeyEdgeReader` into the app's own decoder. The microphone is a tone, the recognizer returns `--e2e-heard <words>`, and the field in front is a pretend app whose pastes append to `landings.txt` in the throwaway folder (`app.landings`), never a key or the clipboard. The app writes its store's take count to `stored-takes.txt` there once it is ready and after each stored take (`app.storedTakes`), so the hotkey journeys open no window and run with a full-screen app in front. Every test that opens the main window skips, before launching, while a full-screen app is in front: Accessibility sees only the Space in front, and macOS shows another app's window on a full-screen Space only above that app. The coordinator, shaping, the store and the pill are the real ones, and the pill's window, caption, hint and lock badge carry Accessibility identifiers (`app.pill`). The real tap, microphone, models and a paste into another app stay outside it.
- The app runs in the background: it never activates, raises a window or moves the focus. The tests drive it only through Accessibility actions and writes on its own elements. The few keys that have no Accessibility equivalent are posted to its process alone.
- The script snapshots the data and settings of Awaaz and Awaaz Dev before and after, and reports any change.
- Screenshots of the real window are compared with `Tests/AwaazE2ETests/References`.
- `Leaks` shows every page twice and runs `leaks` on the app, which only the E2E build is signed to allow.

## Crashes

`script/crashes.sh [--days <n>]` groups the crash reports of Awaaz and Awaaz Dev by cause: the exception and the app's first frames on the crashed thread, with counts, builds and dates. `--new` lists only causes not seen before and posts a notification for them, for a daily run.

## Dictionary replay

`script/dictionary-replay.py` shows every stored take that a change to the dictionary matcher or the rules writes differently. `export` decrypts the installed Awaaz's takes and dictionary into `~/Library/Caches/awaaz-replay`, outside the repo, and deletes the audio. `baseline` replays each take's raw text through the code as it is and saves the result. Run with no command after the change, and it prints each changed take with what was heard, what the baseline wrote and what the code writes now. It builds only the `DictionaryReplay` product (`script/dictionary-replay/main.swift`, AwaazCore and AwaazWriting) at background priority, never `swift test`, which builds the whole package whatever its filter: a rebuild after a matcher change takes about 20 s on one core, and 4,262 takes replay in under a second. Screen words are not stored with a take, so a rule that reads them cannot be replayed, and every learned replacement is replayed, including one the person changed back, which the app no longer uses. `clean` deletes the decrypted takes.

## Screen words

`"dist/Awaaz Dev.app/Contents/MacOS/Awaaz Dev" --read-screen <seconds>` waits, so another app can be brought to the front, reads its front window as a take does, and prints how long the read took, how much text it found and the screen words it keeps. Add `--heard "<text>"` to print that text through the dictionary without and with the screen words, `--screen-out <file>` to save the text read, and `--screen-text <file>` to use a saved text instead of a window. `--replay <file> --screen-text <file>` runs a whole take with that text on screen. Awaaz Dev logs each take's before and after under the app category (`screen words changed`); Awaaz logs only how many words changed.
