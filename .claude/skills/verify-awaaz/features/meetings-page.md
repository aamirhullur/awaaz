# Meetings page

The Meetings page in the main window lists every kept call by day, newest first. Opening one reads who said what and when; the person can search, copy it as Markdown, delete it with undo, and see that a call the app stopped in was interrupted.

## Sub-features

- `meetings-list` meetings by day, newest first, a call being recorded at the top with its lines arriving.
- `meetings-read` an open meeting shows its title, the people line, and turns with times; long stretches read as paragraphs.
- `meetings-search` search finds a line and opens the meeting at it.
- `meetings-copy` Copy puts the meeting on the clipboard as Markdown.
- `meetings-delete` Delete removes a meeting and Edit, Undo puts it back; a meeting still recording cannot be deleted.
- `meetings-interrupted` a meeting the app stopped in says so and keeps its lines.

## How to get to it (user POV)

- The sidebar's Meetings row in the main window.
- Open from the Saved card after a call.
- The menu bar item's menu, Takes..., then the sidebar.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- `$H launch page --open takes --e2e-answers-other-apps`; the person is away (the window opens behind their apps).

- **List.** Select the sidebar's Meetings row: `agent-desktop find --app "Awaaz E2E" --native-id sidebar.meetings`, then click the row that holds it. `meetings.list` shows Safari call (24 min) first, then FaceTime call, then the interrupted Safari call.
- **Read.** Click the first `meetings.row`. `meetings.title` reads `Safari call`, `meetings.people` reads `With You, Priya, and Speaker 3`, and the first `meetings.turn` is You at 0:04, `Hi both, can you hear me all right?`.
- **Search.** Type a word from a later line into the page's search field. `meetings.results` lists the line; choosing it scrolls the meeting to that turn.
- **Copy.** Save the clipboard, click `meetings.copy`. `pbpaste` starts with `# Safari call`. Restore the clipboard.
- **Delete and undo.** Click `meetings.delete` on the FaceTime call. It leaves the list and `$H awaaz <run> meetings list` lists two meetings; Edit, Undo brings it back in both.
- **Interrupted.** Open the third meeting. It says it was interrupted and shows its 3 lines.
- **Proof.** Screenshots of the list, the open meeting, the search result, and the list after delete and after undo; the `awaaz.txt` listings as the second view.
- **Cross-feature.** X1: open the delete confirmation or the search field and leave it 10 s during a call (run with `--e2e-meeting`, record, then open the window from the menu's Takes...); the recording call at the top keeps gaining lines; X3: after a quit mid-call, the call is listed ended; X5: open and scroll the FaceTime call under load.

## Gotchas

- Edit, Undo acts on the key window. With the E2E app kept in the background it may have none, so undo can do nothing; the E2E suite skips that case for the same reason. Report it as not reached, not failed.
- Copy and the main window are away-only: copy writes the clipboard and the window shows on screen.
- Coverage: the `Meetings` E2E suite (list, read, search, copy, delete and undo, paragraphs, interrupted from the fixture) and `MeetingsModelTests`, `OffscreenUI/MeetingsFeatures/` offscreen. Not covered: the page while a call records and a dialog is held (X1), a call quit mid-way and read back in the page (X3), the page under load (X5).
