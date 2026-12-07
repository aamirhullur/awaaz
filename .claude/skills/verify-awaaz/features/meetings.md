# Meetings

The Meetings page lists every recorded call by day, newest first, with its start time, first line, app, length and the people in it; a call still recording sits at the top with a Recording mark and its latest line. Clicking one opens its transcript in place of the list: who was in it, each turn with its speaker and time from the start, a search that lists the matching lines, Copy as Markdown, and Delete with Edit > Undo. An interrupted call says so and keeps its lines. With no meetings the page says to choose Record in the menu bar menu, and that no audio is kept.

## Sub-features

- `meetings-list` shows the meetings by day with Today and Yesterday headings, and `page.subtitle` reads `3 meetings`.
- `meetings-open` opens a meeting: `meetings.title`, `meetings.people` and one `meetings.turn` per turn, with the back chevron `meetings.back` returning to the list.
- `meetings-search` lists the matching lines as `meetings.result`, the subtitle reads `2 results`, and choosing one shows its turn in the transcript.
- `meetings-copy` puts the meeting on the clipboard as Markdown, and the button reads Copied.
- `meetings-delete-undo` deletes the open meeting, and Edit > Undo puts it back and opens it.
- `meetings-interrupted` shows `meetings.note` and the lines heard before the stop.
- `meetings-route` is `AppState.openMeeting(_:)`, which opens the window on a given meeting (tested offscreen in `OffscreenUI.MeetingsFeatures`).

## How to get to it (user POV)

- Choose Meetings in the sidebar.
- A meeting recorded from the menu bar menu shows here as it is heard.

## Driving it with the E2E harness

Preconditions:

- The fixture's three meetings: today's `Safari call` (You, Priya and Speaker 3, 7 turns, first line `Hi both, can you hear me all right?`), yesterday's `FaceTime call` that no speaker pass sorted (You and Them, first line `Morning! Did the parcel arrive?`), and an interrupted Safari call three days back with 3 turns.
- Suite `E2E.Meetings` in `Tests/AwaazE2ETests/MeetingsTests.swift`. Use `E2E.Meetings.open(app, holding:title:)` to open one.

- **List.** Run `drive.sh --i-am-away --filter 'Meetings/theListShowsEachMeetingByDayNewestFirst'`. `page.subtitle` reads `3 meetings`, there are 3 `meetings.row`, the first holds the Safari call's first line and Priya, the last says interrupted.
- **Open.** Use `aMeetingReadsWhoSaidWhatAndWhen`. `meetings.people` reads `With You, Priya, and Speaker 3`, 7 `meetings.turn` show, the first at `0:04` by You, and `meetings.back` returns to `meetings.list`.
- **Search.** Use `searchFindsTheLineInTheMeeting`. Entering `signing` into `meetings.search` lists 2 `meetings.result` and `page.subtitle` reads `2 results`; pressing the one with `this week` clears the search and shows its turn.
- **Copy.** Use `copyAsMarkdownPutsTheMeetingOnTheClipboard`. The clipboard starts with `# Safari call` and holds `**Priya** (0:08): Loud and clear.`; `meetings.copy` reads `Copied`.
- **Delete and undo.** Use `deleteRemovesAMeetingAndUndoPutsItBack`. Deleting the FaceTime call leaves `2 meetings`; Edit > Undo brings back `FaceTime call` with its 5 turns.
- **Interrupted.** Use `anInterruptedMeetingSaysSoAndKeepsItsLines` (`meetings.note`, 3 turns).
- **Named from the calendar.** Run `drive.sh --i-am-away --filter 'CalendarNames/'`. The launch passes `--e2e-calendar undecided` or `denied`, which gives the app a made-up calendar (`MeetingFixture.Schedule`) and never the Mac's. Undecided: the menu offers `Name Meetings from Calendar...`, choosing it allows the made-up calendar and the item is gone, and a Parley call recorded next is saved as `Kestrel weekly sync` on the page and in meetings.json. Denied: no offer, and the call is `Parley call` with no title. The menu is captured as `calendar-offer-*.png` and `calendar-decided-*.png` in the run's artifacts.
- **Proof.** Screenshot the window with a meeting open and pair it with the asserted texts. The Visual suite captures the list as `page-meetings`.

## Gotchas

- A call being recorded cannot be driven here: the E2E build has no call to record. Its place at the top and its growing transcript are proven by `MeetingsModelTests.aCallBeingRecordedSitsAtTheTopAndItsLinesArriveAsTheyAreHeard` with fake tracks, and by the `meetingsRecording` snapshots.
- Edit > Undo acts on the key window. A background app may have none, so the undo step skips instead of failing. Report that as skipped, not as verified.
- The Copy test changes the real clipboard, then restores it.
