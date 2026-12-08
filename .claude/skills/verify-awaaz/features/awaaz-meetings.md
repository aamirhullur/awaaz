# awaaz meetings command

The `awaaz` command in the app bundle lets a person or a script list and read meetings from a terminal while Awaaz runs, as text, Markdown or JSON. It answers only when Settings, General, Other apps, Read takes and meetings is on.

## Sub-features

- `cli-list` meetings list prints one row per meeting: id, start, minutes, state, lines, title.
- `cli-show` meetings show last (or an id) prints the meeting as Markdown with a heading and one paragraph per turn (a turn joins a speaker's lines in a row, so 8 lines can read as 7 paragraphs).
- `cli-json` meetings show ... --json prints the meeting with its lines, tracks, speakers and marks.
- `cli-missing` an unknown id prints a one-line error and exits 1.
- `cli-off` with the switch off it says which switch and exits 3.

## How to get to it (user POV)

- Run `awaaz meetings list` in a terminal, with the command from the app bundle (Contents/Helpers/awaaz).
- Turn the switch on under Settings, General, Other apps.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- `$H launch cli --e2e-answers-other-apps` (windowless; needs no screen, so it can run while the person is at the Mac); `$H doctor <run>` shows the socket.

- **List.** Run `$H awaaz <run> meetings list`. The helper passes the command's exit code through and logs it as `[exit N]` in `evidence/awaaz.txt`. Exit 0 and three rows: the Safari call first, ending `24 min  ready  8 lines  Safari call`, the last row `interrupted`.
- **Show.** Run `$H awaaz <run> meetings show last`. Output starts `# Safari call` and holds `With You, Priya, and Speaker 3.` and `**You** (0:04): Hi both, can you hear me all right?`.
- **JSON.** Run `$H awaaz <run> meetings show last --json`: one object with `id`, `marks` (`[207]`) and 8 `lines`, each with `start`, `end`, `track` (`you` or `them`), `speaker` and `text`; the second line's speaker is Priya. `$H lines <run>` reads the same JSON and prints only the counts (4 per side) and gaps.
- **Missing.** Run `$H awaaz <run> meetings show 00000000-0000-4000-8000-000000000000`. Exit 1 and `Awaaz has no meeting 00000000-0000-4000-8000-000000000000.`
- **Off.** Stop the first run, then `$H launch off` (no flags, so every switch is off) and run `$H awaaz <run> meetings show last`. Exit 3 and `Awaaz is not running, or every switch in its Settings, General, Other apps is off.`
- **Proof.** `evidence/awaaz.txt` holds every command, its output and exit code; `lines-<time>.json` holds the JSON.
- **Cross-feature.** X1: `$H pulse` is this command once a second; run it across any held menu during a call, and a call being recorded lists as `recording`; X3: after a quit mid-call and relaunch, list shows the call ended with its lines; X5: list and show under load answer under 1 s.

## Gotchas

- The socket lives in the run's data folder. Pass the run to `$H awaaz`; a bare `awaaz` looks for the person's Awaaz socket instead.
- The data folder path is kept short on purpose: a Unix socket path has a length limit.
- Proven live on 2026-12-08 with every windowless step above, list, show, JSON, missing and off, by an agent that read only this skill.
- Coverage: `RemoteMeetings/theCommandReadsTheFixtureMeetingsFromTheRunningApp`, `RemoteMeetings/withTheSwitchOffTheCommandNamesIt`; `MeetingsCommandTests` and `CommandTests`. Not covered: the command during a recorded call, while a menu is held (X1), after a quit mid-call (X3), under load (X5).
