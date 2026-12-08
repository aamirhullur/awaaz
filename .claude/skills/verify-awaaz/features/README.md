# Awaaz verification map

This folder is the maintained source for verifying what a person sees and does in Awaaz. Read this index before driving the app, then use the matching feature file as the recipe. The commands come from [the skill](../SKILL.md); `$H` is `.claude/skills/verify-awaaz/scripts/e2e-app.sh`.

## Baseline preconditions

- `$H doctor` prints `doctor: ready`, with a current E2E build and `agent-desktop` on the path.
- Each run starts from `$H launch <name> <flags>` on a fresh throwaway folder, so the store holds only the fixture: three meetings (Safari call with Priya and Speaker 3, 24 min, 8 lines; FaceTime call, 22 lines; an interrupted Safari call, 3 lines) and the fixture's takes.
- Meeting journeys launch with `--e2e-meeting --e2e-answers-other-apps --e2e-hold-to-talk`, so Parley is on the microphone, the socket answers, and `$H keys press` and `$H keys release` hold the dictation key.
- Anything on screen, any key and any landing waits until the person is away and has said yes (the skill's Consent section).
- Never drive an instance this run did not launch, and never the person's Awaaz or Awaaz Dev.

## Driving conventions

- Start every journey from the baseline unless its preconditions say otherwise.
- Find parts by accessibility identifier (`agent-desktop find --app "Awaaz E2E" --native-id <id>`) or button name, never by position.
- Treat every command as literal. Keep quoted names and flags unchanged.
- Hold states for as long as a person would. A journey that says 10 s means 10 s with the state on screen, not a press and an immediate close.
- Restore what a journey changed before the next one, or start a new run.

## Proof and skip reporting

- UI proof is a screenshot before and after the action, looked at enlarged, plus the accessibility text that says the same thing.
- Meeting proof includes a second view: `$H lines <run>` or `$H awaaz <run> meetings show last --json` for what was stored, not only what the panel showed.
- Responsiveness proof is `$H pulse <run> <seconds>` running across the whole held state: every answer under 5 s, and the run's pid unchanged in `$H doctor <run>` afterwards.
- Record the feature ID and the entry point with every artifact.
- Report an unreachable path with the command tried and the unmet precondition. Do not report a skipped entry point as verified through a different path, and do not count a skipped E2E test as a pass.

## Cross-feature journeys

These are what a person does that a scripted test skips. Each feature file says which of them apply to it, what its own end state is, and what the current tests cover. All of them are away-only.

- **X1 Held menu or dialog.** Mid-call, open a menu or dialog (the panel's Awaaz Menu, the menu bar item's menu, the rename popover, Settings) and leave it open 10 s, then close it. Run `$H pulse <run> 15` in the background from just before opening. Proof: every pulse answer under 5 s, `$H lines <run>` after closing shows at least 3 new lines per side and a longest gap under 6 s for the held span, the menu bar item still says recording, and `$H doctor <run>` shows the same pid. Seeded by the 2026-12-08 bug: the panel's menu stopped the main queue for over 5 s and the installed app's hang watchdog restarted it, cutting the meeting in two.
- **X2 Dictation mid-call.** While recording, `$H keys press`, wait 2 s, `$H keys release`; repeat 3 times over a minute, once with the panel open and once while paused. Proof: each take lands (`<data>/landings.txt` gains the heard words), no dictated words appear in `$H awaaz <run> meetings show last --json`, and the line said just before each press stays one line (the 2026-12-08 fix to the phrase cutter, #84). A landing writes the real clipboard: save it first with `pbpaste > <run>/evidence/clipboard.txt` and restore it after with `pbcopy < <run>/evidence/clipboard.txt` (plain text only).
- **X3 Quit and relaunch mid-call.** While recording, choose the Quit item from the menu bar item's menu, wait for the pid to end, then `$H launch <name> --root <run> --e2e-meeting` (the run keeps its settings; launch no other E2E app in between). Proof: the call is in the Meetings page and in `$H awaaz <run> meetings list` with its lines up to the quit, ended (not left recording), and the app is idle, not recording, after the relaunch.
- **X4 Sleep and wake mid-call.** Person-only: it needs a real sleep. With the person's yes, record, put the Mac to sleep for at least 1 min, wake it, and wait 30 s. Proof: the pid is unchanged, `$H log <run>` shows no stall, and lines arrive again within 10 s of the wake. Only the installed app's watchdog excuses a silence across a wake; the E2E app has no watchdog, so check the pulse and the lines.
- **X5 Busy Mac.** Start `$H load 180` in the background, then run the feature's main journey and X1 inside those 3 minutes. Proof: the same as the journey's, with pulse answers under 5 s throughout.
- **X6 Minutes, not seconds.** Record for 10 minutes with the panel opened and closed every minute, one mark, one pause of 30 s and one dictation. Proof: `$H lines <run>` shows no gap over 6 s outside the pause, `$H log <run>` shows no stall, and the saved meeting has the mark.

## What the current tests cover

| Case | Covered by | Not covered |
| --- | --- | --- |
| X1 held menu | `PanelMenu/thePanelsMenuHeldOpenPastTheStallLimitLeavesTheAppAnswering` holds the panel's Awaaz Menu open past the stall limit during a call and asks the running app once a second; `ModalLoopTests` checks offscreen that a menu or modal loop started through `ModalLoop` lets the main queue answer. The E2E app runs no watchdog (ADR 0012 D2), so no E2E run can see a restart. | The menu bar item's own menu, the rename popover and Settings held open during a call |
| X2 dictation mid-call | `MeetingLive/aTakeMidCallLandsAndStaysOutOfTheMeeting` (one held take, panel open); `MeetingCoordinatorTests/aPressMidPieceStartsTheTakeAtOnceAndKeepsThePiece`, `MeetingCoordinatorTests/aTakeWhilePausedDoesNotReopenTheYouTrack`; `PhraseCutterTests/aSkipAheadOfTheAudioEndsThePhraseOnlyWhenTheAudioGetsThere` | Several takes in one call, a tapped take mid-call, a take while paused in the running app, a take while a menu is open |
| X3 quit and relaunch | `MeetingCoordinatorTests/quitEndsTheMeetingAndKeepsTheLinesStillHeld`, `MeetingCoordinatorTests/aMeetingTheAppStoppedInIsInterruptedAtTheNextLaunch`, `MeetingCoordinatorTests/quitMidPhraseKeepsItsWords`, `MeetingSoakTests/aKilledAppLeavesAnInterruptedMeetingWithItsLines`; E2E only shows a fixture-seeded interrupted meeting (`Meetings/anInterruptedMeetingSaysSoAndKeepsItsLines`) | Quitting the running app mid-call and reading the call after a relaunch |
| X4 sleep and wake | `HangWatchdogTests/aSilenceAcrossAWakeWaitsAgainFromTheWake`, `HangWatchdogTests/aWakeIsExcusedOnlyInsideTheSilenceAndOnce` | Capture, lines and the panel after a real wake |
| X5 busy Mac | `script/flake-gate.py` runs the suites a PR changes under load; `MeetingSoakTests` hears real call audio for minutes | The running app under load; no E2E run is loaded |
| X6 minutes | `MeetingSoakTests` (the coordinator, offscreen) | The running app recorded for minutes with the panel and menus used |

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing what the person sees. It then has exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every entry point a person uses.
3. `Driving it with e2e-app.sh and agent-desktop` starts with `Preconditions:` and uses labeled bullets that pair each action with its command and observable result, then the cross-feature journeys that apply.
4. `Gotchas` lists traps that waste or invalidate a run, and which cross-feature cases the current tests cover for this feature.

Keep implementation details out. Name only user paths, stable handles, required state, commands and observable proof.

## Features

- [Record a call from the menu bar](./record-a-call.md): Record Parley, the recording item, Stop Recording.
- [Ask card](./ask-card.md): the card that offers to keep a new call, Keep, Not now, Always, and its 15 s timeout.
- [Live panel](./live-panel.md): the panel under the menu bar item during a call, its lines and Latest, its buttons and its menu, and the Saved card after End.
- [Pause and resume](./pause-resume.md): Pause and Resume in the panel, and what the item and the lines do meanwhile.
- [Dictation mid-call](./dictation-mid-call.md): a take during a recorded call lands where the person is and stays out of the meeting.
- [Meetings page](./meetings-page.md): the list, reading a meeting, search, copy, delete and undo, and an interrupted meeting.
- [Rename a speaker](./rename-speaker.md): naming a voice from the people line or a turn, undo, and the name after a relaunch.
- [awaaz meetings command](./awaaz-meetings.md): listing and reading meetings from a terminal, and the switch-off message.
- [Other apps' requests and their switches](./other-apps.md): the switches under Settings, General, Other apps, recent requests, and what each request gets with its switch on or off.
