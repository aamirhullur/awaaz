# Rename a speaker

On an open meeting the person can give a voice a name, from the people line or from one of its turns. Every line of that voice takes the name, copies use it, Undo puts the old name back, and the name stays after a relaunch.

## Sub-features

- `rename-from-people` a name in the people line opens the rename popover.
- `rename-from-turn` a turn's Rename action renames its voice, including You.
- `rename-everywhere` every turn of that voice, the people line and Copy use the new name.
- `rename-undo` Edit, Undo puts the old name back.
- `rename-kept` the name is there after a relaunch.
- `rename-recording` a meeting still recording cannot be renamed.

## How to get to it (user POV)

- Meetings page, open a meeting, click a person in the people line (`meetings.person`).
- Meetings page, a turn's actions, Rename.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- `$H launch rename --open takes --e2e-answers-other-apps`, the Meetings page open on Safari call; the person is away.

- **Open the popover.** Find `meetings.person` with text `Speaker 3` and click it. `meetings.rename` appears with `meetings.rename.field`.
- **Name.** Run `agent-desktop type @<field ref> "Dev"` (replace the field's text), then click `meetings.rename.save` once it is enabled. The popover goes.
- **Everywhere.** `meetings.people` reads `With You, Priya, and Dev`; both of Speaker 3's turns say Dev; no turn says Speaker 3.
- **Second view.** `$H awaaz <run> meetings show last` shows `**Dev**` turns and `With You, Priya, and Dev.`
- **Kept.** `$H stop <run> --keep-root`, then `$H launch rename --root <run> --open takes` (the run's settings come back with it, the Other apps switches included). The meeting still reads `With You, Priya, and Dev`.
- **Proof.** Screenshots of the popover, the renamed meeting, and the meeting after the relaunch; the command output.
- **Cross-feature.** X1: open the popover and leave it 10 s while a call records (run with `--e2e-meeting`, record first; pulse under 5 s, the call keeps gaining lines); X3: rename, quit from the menu, relaunch, the name is kept; X5: rename under load.

## Gotchas

- Use `stop --keep-root` before a relaunch: plain `stop` deletes the data the relaunch needs, and only `--keep-root` saves the run's settings (onboarding done, the Other apps switches) for it to put back.
- Undo needs the key window (see the Meetings page gotchas); it may not be reachable with the app in the background.
- The recording meeting cannot be renamed; rename a fixture meeting while a call records, not the call itself.
- Coverage: `Meetings/renamingASpeakerNamesEveryLineAndKeepsTheNameAfterARelaunch` and `Meetings/youAreRenamedFromATurnAndUndoBringsYouBack`; `MeetingsModelTests` and `OffscreenUI/SpeakerRenameSnapshots/` offscreen. Not covered: the popover held open during a call (X1), rename then quit from the menu (X3), under load (X5).
