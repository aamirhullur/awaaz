# Takes

The Takes page is the history: every take by day, newest day first, with an app filter and search. Selecting a take opens it, showing its text, the app it went to, what was heard when that differs, and Copy, Delete, Play (off when no audio was kept) and Paste again (when it did not land).

## Sub-features

- `takes-day` steps through days with previous and next. The day title and its take count update.
- `takes-filter` starts on All apps.
- `takes-search` narrows the list, and the subtitle reads `1 result`.
- `takes-open` selects a take and shows its detail and app.
- `takes-heard` shows What it heard only when the written text differs.
- `takes-copy` puts the take on the clipboard, and the button reads Copied.
- `takes-delete-undo` deletes the open take, and Edit > Undo puts it back.
- `takes-play` is always there, and off for a take without audio.
- `takes-paste-again` is offered on a take that did not land.

## How to get to it (user POV)

- Choose Takes in the sidebar.
- Choose Takes... in the menu bar menu, which opens the window on Takes.
- Choose Fix a Word... in the menu bar menu, which opens Takes with the last take selected.
- Choose All takes on Today (`today.link.takes`).

## Driving it with the E2E harness

Preconditions:

- The fixture: 6 takes today and 3 on earlier days. Today's takes include `Buy oat milk, coffee beans` (Notes), `On my way, see you soon.`, and the missed take `Paste this sentence back where it belongs.`
- Suite `E2E.Takes` in `Tests/AwaazE2ETests/TakesTests.swift`. Use `E2E.Takes.select(app, holding:)` to open a take.

- **Open a take.** Run `drive.sh --i-am-away --filter 'Takes/selectingATakeShowsItsDetail'`. After `app.show(.takes)` and `select(app, holding: "Buy oat milk")`, `takes.detail.app` has the value `Notes`, `takes.detail` contains the text, and `takes.dayTitle` starts with `Today, `.
- **Search.** Use `searchNarrowsTheList`. Entering `oat milk` into `takes.search` leaves 1 listed take and `page.subtitle` reads `1 result`. Clearing it brings back at least 6.
- **Days.** Use `theDayGoesBackAndForward`, which goes through `takes.previousDay` and `takes.nextDay`.
- **Copy.** Use `copyPutsTheTextOnTheClipboard`. Pressing `takes.copy` on `On my way` puts `On my way, see you soon.` on the clipboard, and `takes.copy` reads `Copied`.
- **Delete and undo.** Use `deleteRemovesATakeAndUndoPutsItBack`. Pressing `takes.delete` changes `page.subtitle` to `5 takes, ...` and leaves 8 listed takes. `pressMenuItem(["Edit", "Undo"], identifier: "undo:")` brings it back to `6 takes, ...`. The Edit > Delete path is `editDeleteDeletesTheOpenTake`.
- **Heard and play.** Use `aTakeWrittenAsHeardShowsNoWhatItHeard` (no `takes.heard`) and `playIsThereForATakeWithAudioOnly`, where `takes.play` is on for `Could we move the review` and off for `On my way`.
- **Missed take.** Use `anOpenMissedTakeOffersPasteAgain` (`takes.pasteAgain`).
- **Proof.** Screenshot the window with the take open, and pair it with the asserted `page.subtitle`.

## Gotchas

- The list scrolls to the newest day as it opens, and a selection made in that moment can be lost. `select(app, holding:)` repeats it until the detail shows. Use it instead of setting `AXSelectedRows` once.
- Rows below the window keep an estimated height. `listedTakes` counts rows by height, so it is exact only for the day in view.
- Edit > Undo acts on the key window. A background app may have none, so the undo step skips instead of failing. Report that as skipped, not as verified.
- The Copy and Paste again tests change the real clipboard, then restore it.
