# Dictation mid-call

During a recorded call the person can still dictate with the dictation key. The take lands where they are typing, the panel closes as it begins, and the dictated words never enter the meeting; the panel notes the gap as their dictation, not kept.

## Sub-features

- `take-lands` a take during a call lands like any take.
- `take-closes-panel` pressing the key with the panel open closes it, and the item opens no panel mid-take.
- `take-not-kept` the meeting never holds the dictated words, and shows Your dictation, not kept.
- `line-before-stays-whole` the line said just before the press stays one line.

## How to get to it (user POV)

- Hold (or tap, by setting) the dictation key while a call is recording, with or without the panel open.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- `$H launch dictate --e2e-meeting --e2e-answers-other-apps --e2e-hold-to-talk --e2e-heard "hello there"`, recording Parley; the person is away; the clipboard saved with `pbpaste > <run>/evidence/clipboard.txt`.

- **Take with the panel open.** Open the panel, then `$H keys press`. Within 3 s `meeting.panel` is gone. Click the item: after 600 ms there is still no panel. `$H keys release`.
- **Landed.** Within 10 s `<data>/landings.txt` (the `data:` folder `launch` printed) holds `hello there`.
- **Not kept.** Open the panel once the take is stored. It holds `Your dictation, not kept`. End the call; `$H awaaz <run> meetings show last --json` has lines, and none contain `hello there`.
- **Line before stays whole.** In that JSON, the line that ends just before the take's start is one line, not split into a line and a short tail.
- **Proof.** Screenshots of the panel before the press and with the not-kept note; `landings.txt`; the JSON; restore the clipboard with `pbcopy < <run>/evidence/clipboard.txt`.
- **Cross-feature.** X2 is this feature over a minute: three takes, one with the panel open, one with it closed, one while paused. Add X1 (press the key while the panel's Awaaz Menu is held open; the take must land after the menu closes or start at once, and pulse stays under 5 s), X5 (three takes under load), and tap-to-toggle: launch a fresh run (not `--root`: a relaunch keeps hold to talk) without `--e2e-hold-to-talk` and use `$H keys tap` to start and again to stop.

## Gotchas

- A landing writes the real clipboard (the E2E app pastes through it). Save and restore it, and only while the person is away.
- `--e2e-heard` sets what every take hears; pick words that the call fixture never says.
- Without `--e2e-hold-to-talk` a press and release is a tap that starts a take that keeps going until the next tap.
- Coverage: `MeetingLive/aTakeMidCallLandsAndStaysOutOfTheMeeting` (one held take, panel open); `MeetingCoordinatorTests/aPressMidPieceStartsTheTakeAtOnceAndKeepsThePiece` and `MeetingCoordinatorTests/aTakeWhilePausedDoesNotReopenTheYouTrack`; `PhraseCutterTests/aSkipAheadOfTheAudioEndsThePhraseOnlyWhenTheAudioGetsThere` for the split line fixed on 2026-12-08. Not covered live: several takes in one call, a tapped take mid-call, a take while paused, a take while a menu is open, takes under load.
