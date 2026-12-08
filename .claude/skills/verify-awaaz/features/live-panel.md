# Live panel

During a recorded call, clicking the menu bar item opens a panel under it with the call's lines as they are heard, and buttons to mark a moment, pause, end, and reach the Awaaz menu. After End, a Saved card hangs under the item for a few seconds.

## Sub-features

- `panel-open` a click on the recording item opens the panel where it rests; a second click or Escape closes it.
- `panel-lines` both sides' lines arrive about every 3 s and the panel follows the newest.
- `panel-latest` scrolling up holds the lines still and shows Latest; Latest goes back to the newest and following resumes.
- `panel-mark` Mark closes the panel and shows a Marked at Nm tag that leaves by itself.
- `panel-pause` Pause and Resume (see [Pause and resume](./pause-resume.md)).
- `panel-menu` Awaaz Menu opens the app's menu (Settings..., the Quit item) during the call.
- `panel-end` End stops the call and shows the Saved card with its length and marks.
- `saved-card` the Saved card opens the meeting with Open, leaves after about 8 s, stays while the pointer is on it, and never takes the focus.

## How to get to it (user POV)

- Click the recording Awaaz item during a call.
- Press Escape or click the item again to close the panel.
- After End, the Saved card hangs under the item.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- A run launched with `--e2e-meeting --e2e-answers-other-apps --e2e-hold-to-talk` is recording (Record Parley, see [Record a call](./record-a-call.md)); the person is away.

- **Open.** Click the item. `agent-desktop find --app "Awaaz E2E" --native-id meeting.panel` finds the panel; it holds `Mark`, `Pause` and `End` buttons and lines from both sides.
- **Lines arrive.** Take `agent-desktop find --app "Awaaz E2E" --native-id meeting.lines` and read its text twice, 10 s apart. The second read has at least 3 more lines.
- **Latest.** Scroll the lines up with `agent-desktop scroll @<lines ref> --direction up --amount 10`. `meeting.latest` appears and the visible lines stay put across 6 s; click it and the newest line is in view.
- **Mark.** Click `Mark`. The panel closes and `meeting.marked` shows `Marked at 0m`, then leaves within 4 s; the item still says recording.
- **Awaaz Menu held.** Reopen the panel, start `$H pulse <run> 15` in the background, click `Awaaz Menu`, leave the menu open 10 s, then `agent-desktop press escape`. Every pulse answer is under 5 s, the item still says recording, and `$H lines <run>` shows no gap over 6 s. This is X1 for this feature.
- **End and Saved.** Reopen the panel, click `End`. `meeting.saved` appears under the item; `meeting.saved.summary` reads `Under a minute, 1 marked`. Click `Open`: the main window shows `meetings.title` and the call's first line, and the card lifts.
- **Proof.** Screenshots of the open panel, the mark tag, the held menu, and the Saved card; the pulse file; `$H lines <run>` before and after the hold.
- **Cross-feature.** X1 (above, and also with Settings opened from the menu and left 10 s), X2 with the panel open, X3 quitting from the panel's menu, X4 with the panel open across the sleep, X5 for the whole journey, X6.

## Gotchas

- The panel and the item's menu are different: during a call the item opens the panel, and the menu is behind Awaaz Menu.
- Opening the panel while a take is running does nothing; wait for the take to land.
- On main as of 2026-12-08, holding the Awaaz Menu open is the bug that restarted the installed app; until its fix lands, expect the held-menu step to fail its pulse. That failure is the journey working.
- The E2E app has no hang watchdog, so a stall never restarts it here. Only pulse and the lines show one.
- Coverage: `MeetingLive/aCallLivesInTheMenuBarFromStartToEnd`, `MeetingLive/aSecondClickAndEscapeCloseThePanel`, `MeetingLive/theLinesScrollBackAndLatestFollowsAgain`, the Saved card tests in `MeetingLive`, and offscreen `OffscreenUI/MeetingLive/` and `MeetingPanelBenchmark`. `PanelMenu/thePanelsMenuHeldOpenPastTheStallLimitLeavesTheAppAnswering` holds the panel's Awaaz Menu open during a call. Not covered: Settings opened from that menu and left open (X1), quitting from the panel's menu (X3), the panel after a wake (X4), under load (X5), or open and closed over minutes (X6).
