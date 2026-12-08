# Record a call from the menu bar

When an app is on the microphone for a call, the menu bar item's menu offers to record it. Recording turns the item into a recording item with the minutes, and the call is kept as text until the person stops it.

## Sub-features

- `record-offer` the menu lists Record <app> for each call app on the microphone.
- `record-start` choosing it starts recording and the item says so, with no window popping up.
- `record-item` the item reads recording a call, N minutes, and its menu shows the call line and Stop Recording.
- `record-stop` Stop Recording (or End in the panel) ends the call and saves it.
- `record-calendar` with calendar access undecided, the menu offers Name Meetings from Calendar...

## How to get to it (user POV)

- Click the Awaaz item in the menu bar while a call app is on the microphone, choose Record Parley.
- Stop from the same menu (Stop Recording) or from the live panel (End).
- Settings, Meetings lists call apps and their rule (ask, always, never).

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- `$H launch record --e2e-meeting --e2e-answers-other-apps --e2e-hold-to-talk` returned a run; `$H doctor <run>` is ready; the person is away.

- **Offer.** Open the item. Run `agent-desktop snapshot --app "Awaaz E2E" --surface menu-bar-extras -i`, click the item's ref, then `agent-desktop snapshot --app "Awaaz E2E" --surface menu -i`. The menu holds `Record Parley`.
- **Start.** Choose it. Run `agent-desktop click @<Record Parley ref>`. Within 5 s the item's accessibility text contains `recording a call, 0 minutes`, and `agent-desktop list-windows --app "Awaaz E2E"` shows no new window.
- **Lines stored.** After 15 s run `$H lines <run>`. The newest meeting is `Parley call`, state `recording`, with at least 4 lines per side and a longest gap under 6 s.
- **Stop.** Open the item's menu and choose `Stop Recording`. The item goes back to plain within 10 s; `$H awaaz <run> meetings list` shows the Parley call first with state `ready` or `sorting`, then `ready`.
- **Proof.** Screenshots of the menu with Record Parley, the recording item, and the plain item after Stop; the `awaaz.txt` transcript.
- **Cross-feature.** X1 with the item's own menu held open 10 s while recording (the menu that shows the call line and Stop Recording); X3 quitting from that menu; X4; X5 around Start and Stop; X6.

## Gotchas

- During a call, clicking the item opens the live panel, not the menu. The menu during a call comes from the panel's Awaaz Menu button.
- The recording item text changes every minute; match `recording a call`, not the minutes.
- `--e2e-meeting` keeps Parley on the microphone for the whole run, so Record Parley is offered again right after Stop.
- Coverage: `MeetingLive/aCallLivesInTheMenuBarFromStartToEnd` starts, marks, pauses, opens the Awaaz Menu for under a second, ends and relaunches; `MenuBar` and `MeetingMenuTests` cover the menu's items. Nothing holds the menu open while recording (X1), quits mid-call (X3), or records under load or for minutes (X5, X6).
