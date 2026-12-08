# Pause and resume

During a recorded call the person can pause the recording from the live panel. While paused nothing is written and Mark is off; Resume brings the lines back.

## Sub-features

- `pause` Pause in the panel shows Paused, the item says call paused at once, and Mark turns off.
- `paused-quiet` no lines are written while paused, however long the pause.
- `resume` Resume makes the item say recording again and new lines arrive within 10 s.

## How to get to it (user POV)

- Open the live panel during a call and press Pause; the same button then reads Resume.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- A run launched with `--e2e-meeting --e2e-answers-other-apps --e2e-hold-to-talk` is recording, with the panel open; the person is away.

- **Pause.** Click `Pause`. The panel holds a `Paused` text, the item's accessibility text contains `call paused`, and the `Mark` button is not enabled (`agent-desktop is @<Mark ref> enabled` says false).
- **Quiet.** Run `$H lines <run>`, wait 30 s, run it again. The line counts are the same.
- **Resume.** Click `Resume`. The item says `recording a call` again; `$H lines <run>` within 10 s shows new lines on both sides.
- **Stored.** End the call and run `$H awaaz <run> meetings show last --json`. No line starts inside the paused span.
- **Proof.** Screenshots of the paused panel and item, the two equal `lines` reads, and the read after Resume.
- **Cross-feature.** X1: pause, then open the panel's Awaaz Menu and hold it 10 s (pulse under 5 s, still paused after); X2: a dictation while paused must land and must not reopen the you side; X3: quit while paused, relaunch, and the call is saved ended; X4: sleep while paused; X6: a 30 s pause inside a 10 minute call.

## Gotchas

- Pause closes nothing: the panel stays open, so the next click on the item closes it.
- Lines heard just before Pause can still arrive a moment after it; compare reads that start 4 s after pausing.
- Coverage: `MeetingLive/aCallLivesInTheMenuBarFromStartToEnd` pauses for about 9 s and resumes; `OffscreenUI/MeetingLive/pauseAndResumeChangeTheItemAtOnce` offscreen; `MeetingCoordinatorTests/aTakeWhilePausedDoesNotReopenTheYouTrack` in the coordinator. Not covered live: a long pause, a menu held while paused (X1), dictation while paused in the running app (X2), quit or sleep while paused (X3, X4).
