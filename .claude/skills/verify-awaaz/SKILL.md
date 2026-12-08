---
name: verify-awaaz
description: Drive the Awaaz E2E app (a throwaway build and data folder, never the person's Awaaz or Awaaz Dev) the way a person does, for minutes, and capture proof. Covers the menu bar, the live meeting panel, the Meetings page, dictation, and the awaaz command. Use to verify any change a person would notice in Awaaz, before calling it done or opening its PR, and to run the feature map's cross-feature journeys (a menu held open mid-call, dictation mid-call, quit and relaunch mid-call, a busy Mac).
---

# Verify Awaaz

Awaaz is a macOS menu bar app: dictation into any app, and calls recorded as text. A change is proven when it is seen working in a running app the way a person uses it. The suites (`script/verify.py tests`, the offscreen AwaazUITests, `script/e2e.sh`) prove scripted moments; this skill adds the person's pace: menus held open, keys pressed mid-call, the app quit, minutes passing. It plugs into the global `verify` skill: write the claims there, prove them here, label them there.

There are two routes to the same E2E app. Use both when a change touches a meeting.

- **Scripted:** `script/e2e.sh --i-am-away --filter <regex>` runs the E2E suites against a fresh E2E build. Fast to repeat, but each test presses its next button within a second. Stop every helper run (`e2e-app.sh stop <run>`) before you start it: when it ends it kills every E2E app built in this worktree and deletes the shared E2E settings.
- **Person-like:** `.claude/skills/verify-awaaz/scripts/e2e-app.sh` launches the same E2E app on a throwaway folder and leaves it running; you drive it with `agent-desktop` and the helper's `keys`, `awaaz`, `lines` and `pulse`, holding states for as long as a person would.

## Consent and isolation

- Never open, quit, signal or read the data of Awaaz or Awaaz Dev, and never run `script/run.sh`, `script/dev-sync.sh` or `script/release.sh` (they refuse without a terminal anyway). The `.claude/settings.json` hook denies any Bash command whose text holds a kill word and the word Awaaz, so stop runs only through `e2e-app.sh stop`.
- The E2E app is bundle `com.razah.awaaz.e2e.dev`, named `Awaaz E2E`, built into `.build-e2e/dist/`. It refuses to start without `--e2e <folder>`, keeps its store in that folder, fakes the microphone, the call audio and the recognizer, and never takes the focus.
- Anything that opens a menu or panel on screen, posts keys, moves the pointer or lands a take (a landing writes the clipboard) runs only while the person is away and has said yes. `e2e-app.sh doctor` prints how long the Mac has had no input; away means 300 s or more. A recent input is a note, not a failure: windowless steps still run. `script/e2e.sh` refuses without `--i-am-away`. When the person is at the Mac, run only what needs no screen: the build, doctor, the `awaaz` command against a windowless app, and the offscreen suites.
- No sound plays: the E2E app's audio is synthetic. Open no browser windows.
- Run heavy builds at low priority (`e2e-app.sh build` uses `nice -n 10`), and under the machine's shared build lock when it has one, for example `lockf -k <lock file> .claude/skills/verify-awaaz/scripts/e2e-app.sh build`.

## Launch

Run every command from the repo root (a worktree is fine; each worktree has its own `.build-e2e`).

```bash
H=.claude/skills/verify-awaaz/scripts/e2e-app.sh
$H build                                   # about 3 to 6 min the first time, seconds when current
$H launch call --e2e-meeting --e2e-answers-other-apps --e2e-hold-to-talk
```

`launch` prints `run:` (the run folder, under `.build-e2e/drives/`), `pid:`, `data:` (a throwaway folder under `$TMPDIR`, short so the socket path fits) and `evidence:`. It is ready when it returns: the app has written its store and seeded the fixture (three meetings: Safari call, FaceTime call, and an interrupted Safari call). App flags pass through:

| Flag | What it gives |
| --- | --- |
| `--e2e-meeting` | A call app named Parley that is always on the microphone; the menu offers Record Parley. Once recording, each side says a line every 3 s. |
| `--e2e-ask-call` | With `--e2e-meeting`: Parley looks like a Google Meet tab, so the ask card appears on its own. |
| `--e2e-hold-to-talk` | The dictation key is hold to talk (the default is tap to toggle). Fresh folder only. |
| `--e2e-heard <words>` | What every dictation hears. |
| `--e2e-answers-other-apps` | Turns on Hear audio files and Read takes and meetings under Settings, General, Other apps, so the socket answers. Fresh folder only. |
| `--e2e-calendar granted` | A fake calendar with an event named Kestrel weekly sync now. |
| `--open takes` | Opens the main window at launch (it opens behind the person's apps). |

One E2E app at a time: `launch` refuses while any Awaaz E2E app runs, from this worktree, another one, or `script/e2e.sh`, because every E2E app shares the settings domain `com.razah.awaaz.e2e.dev` and hears every `keys` post.

Relaunch the same data with `$H launch call --root <run> <flags>`, either after the app quit (from its menu, say) or after `$H stop <run> --keep-root`, which saves the run's settings in the run folder for the relaunch to put back. The app sets its settings from `--e2e-hold-to-talk` and `--e2e-answers-other-apps` only on a fresh folder, so a relaunch keeps the run's own settings whatever flags it gets; for other settings, launch a fresh run. Between a quit and its relaunch, launch no other E2E app: a fresh launch resets the shared settings. Teardown is Cleanup below.

## Doctor

```bash
$H doctor          # the build, the command, the driver, presence
$H doctor <run>    # also: the run's pid alive and unchanged, socket, new watchdog reports
```

Run it before the first drive, after anything surprising, and after every failed drive. It is read-only and prints `doctor: ready` or the problems. If the app's pid is gone, the app ended: a crash, or the app quitting. The E2E app runs no hang watchdog and no crash helper (ADR 0012 D2), so a stall never restarts it; use `pulse` to see one.

## Drive

Confirm the target before any action: `agent-desktop list-apps --app "Awaaz E2E"` must list exactly the pid `launch` printed. Never pass `--app Awaaz` or `--app "Awaaz Dev"`: those are the person's apps. Prefer accessibility identifiers (`--native-id`) and button names over positions.

| Action | Command |
| --- | --- |
| Open the menu bar item (the menu, or the live panel during a call) | `agent-desktop snapshot --app "Awaaz E2E" --surface menu-bar-extras -i`, then `agent-desktop click @<ref of the item>` |
| Choose a menu item | `agent-desktop snapshot --app "Awaaz E2E" --surface menu -i`, then `agent-desktop click @<ref>` (for example Record Parley, Stop Recording, Settings..., the Quit item) |
| Find a window part | `agent-desktop find --app "Awaaz E2E" --native-id meeting.panel` (ids below) |
| Press a button | `agent-desktop find --app "Awaaz E2E" --role button --name Mark`, then `agent-desktop click @<ref>` |
| Close a menu or panel | `agent-desktop press escape` (a real key: away only) |
| Dictation key | `$H keys press`, `$H keys release`, `$H keys tap`, `$H keys escape`: posted to the E2E app only, never the real keyboard; it refuses unless exactly one E2E app runs |
| Ask the app as another app would | `$H awaaz <run> meetings list`, `$H awaaz <run> meetings show last --json`, `$H awaaz <run> status` |
| Lines arriving | `$H lines <run>`: the newest meeting's line count and longest gap per side |
| Main queue answering | `$H pulse <run> <seconds>`: one request a second, each timed and printed, then the slowest; over 5 s is where the installed app's watchdog would restart it. It saves every answer in `evidence/pulse-<time>.txt` |
| A busy Mac | `$H load <seconds>` in the background: one busy process per core, ended when it ends |

Stable handles: `meeting.panel`, `meeting.lines`, `meeting.latest`, `meeting.state`, `meeting.marked`, `meeting.saved`, `meeting.saved.summary`, `meeting.ask`, `meeting.ask.title`, `meeting.ask.always`, `meetings.list`, `meetings.row`, `meetings.title`, `meetings.people`, `meetings.person`, `meetings.turn`, `meetings.rename`, `meetings.rename.field`, `meetings.rename.save`, `meetings.copy`, `meetings.delete`, `meetings.results`, `privacy.exportAll`, `settings.general.otherApps.<kind>`, `settings.general.recentRequests`, `settings.meetings.add`, `sidebar.<page>`. Panel buttons are named Mark, Pause, Resume, End and Awaaz Menu; the ask card's are Keep and Not now; the saved card's is Open. The menu bar item's accessibility text says `recording a call, N minutes` while recording and `call paused` while paused.

The `agent-desktop` rows were written from its help and this app's identifiers, but have not yet been run against the E2E app. The first live run confirms them, and fixes this table where they are wrong. The helper rows were run.

For a scripted pass over one area: `script/e2e.sh --i-am-away --filter 'MeetingLive'` (or `Meetings`, `RemoteMeetings`, `Navigation`). Its verdict counts skipped tests; a skip is not a pass.

## Evidence

Everything goes in the run's `evidence/` folder, which cleanup keeps. `script/e2e.sh` prints its own artifacts folder (`.build-e2e/artifacts/<stamp>/`, with `screens/`, `test.log`, `skipped.tsv`).

- Capture the action and the state after it, not only the end: `agent-desktop screenshot --app "Awaaz E2E" --window-id <id> <run>/evidence/<step>.png` before and after, and look at each one enlarged.
- Check what the person cannot see too: `$H awaaz` keeps a transcript in `evidence/awaaz.txt` (its stderr marked apart, never mixed into the output); `$H lines` saves each read as `lines-<time>.json`; `$H pulse` saves `pulse-<time>.txt`; `$H log <run>` saves the app's log since launch and says whether a stall or hitch was logged.
- A mutation is proven by a second view: a rename seen again after a relaunch, a meeting read back through `awaaz meetings show`.
- Mocks stay where the E2E build already puts them (audio, recognizer, calendar). Never prove a feature through an internal setter or a test-only path when the person's path exists.
- Report each feature ID and the entry point used. A journey that could not run is reported with the command tried and the missing precondition, never as passed through another path.

## Cleanup

```bash
$H stop <run>               # ends only the pids this run started, deletes its throwaway data
$H stop <run> --keep-root   # keeps the data folder and saves the settings, for a look later or a --root relaunch
```

`stop` signals only the pids in the run's `pids` file, and only while they still belong to `.build-e2e/dist/Awaaz E2E.app`. It clears the E2E settings and saved window state unless another E2E app is still running; with `--keep-root` it first saves the settings as `settings.plist` in the run folder, and the next `--root` launch puts them back. It never deletes the evidence folder: check it still holds your files after stopping. `script/e2e.sh` cleans up after itself; it removes per-test data unless `--keep`. Run stop after every failed iteration too.

## Feature map

[features/README.md](features/README.md) lists every mapped feature, each with its entry points, its journeys and what proves them, and its cross-feature cases with what the current tests do and do not cover. A proof that drives one convenient entry point is incomplete when the map lists others.
